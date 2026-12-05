import 'dart:async';

import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import 'xy_candidate_pool.dart';
import 'xy_governance_store.dart';
import 'xy_format_guard.dart';
import 'xy_health_matrix.dart';
import 'xy_resolve_tracer.dart';
import 'xy_source_blocklist.dart';
import 'xy_url_probe.dart';

/// [XY] 智能调度器
///
/// ## 职责
///
/// 给定 (歌曲, 音质)，按健康度排序依次尝试取址，成功即返回。
/// 全程对用户无感 —— 失败自动换源，不弹任何提示。
///
/// ## 关键设计
///
/// 1. **按健康度排序**，不是固定顺序
/// 2. **毒源永久跳过**（changqing 会卡死，必须硬隔离）
/// 3. **每源独立超时**，不连坐
/// 4. **失败即降权**，下次自动排后面
/// 5. **不静默替换歌曲版本**（红线 R-2）：只用同一个候选组内的成员
class XyScheduler {
  XyScheduler._();
  static final XyScheduler instance = XyScheduler._();

  final XyHealthMatrix _health = XyHealthMatrix.instance;

  /// 每源取址超时（实测 fish 的 kg 需要 21s，给 25s 余量）
  static const Duration perSourceTimeout = Duration(seconds: 25);

  /// 取址结果
  XyResolveResult? _last;
  XyResolveResult? get lastResult => _last;

  /// 对一组同曲候选依次尝试取址。
  ///
  /// [group] 来自 XyCandidatePool 的合并结果。
  /// [quality] 音质，如 '320k' / 'flac'。
  /// [onLog] 诊断日志回调。
  Future<XyResolveResult> resolve({
    required XySongGroup group,

    /// [XY] 歌曲标识，用于歌曲×源负反馈（黑名单）。
    ///
    /// 传空字符串表示不启用负反馈（如预取场景没有 songId）。
    String songId = '',

    /// 歌曲标题，用于追踪记录展示。
    String title = '',
    required String quality,
    void Function(String)? onLog,
  }) async {
    final attemptLog = <String>[];
    void log(String s) {
      attemptLog.add(s);
      onLog?.call(s);
    }

    // [XY] 追踪记录：按歌曲聚合，便于诊断「为什么取不到地址」
    final traceAttempts = <XyTraceAttempt>[];

    // 1. 按健康分排序（同分时按原始顺序）
    final ranked = group.ranked((c) {
      return _health.score(c.source, c.platform);
    });

    log('候选 ${ranked.length} 个，按健康度排序:');
    for (final c in ranked) {
      final s = _health.score(c.source, c.platform);
      log('  ${c.source}/${c.platform}  ${(s * 100).toStringAsFixed(0)}%');
    }

    final rt = LinRuntime.instance;
    final sw = Stopwatch()..start();

    // 2. 并发抢答（参考 ll music 的 T-022 实现）
    //
    // 为什么并发：候选有 15 个，串行最坏要等 15×25s。
    // 并发抢答让最快的源先返回，其余在途结果直接丢弃。
    //
    // 策略：按健康度分 4 个一批，一批内并发，首个成功者胜出。
    // 批次串行保证「健康度高的先有机会」，批内并发保证速度。
    // batchSize 在 usable 构建后计算
    // [XY] 歌曲×源负反馈：这首歌在这个源上反复失败过就先不试
    //
    // 原因：健康度按源聚合，感知不到「单曲维度」的失败。
    // 冷门歌在某源无版权 → 每次播放都先试它 → 每次白等 12~25s。
    final blockedSources = songId.isEmpty
        ? const <String>{}
        : await XySourceBlocklist.instance.blockedSources(songId);
    if (blockedSources.isNotEmpty) {
      log('  负反馈屏蔽: ' + blockedSources.join(', '));
    }

    final usable = <XyCandidate>[];
    for (final cand in ranked) {
      if (_health.isPoisoned(cand.source)) {
        log('  跳过毒源: ' + cand.source);
        continue;
      }
      if (_health.isCooling(cand.source, cand.platform)) {
        log('  熔断冷却: ' + cand.source + '/' + cand.platform);
        continue;
      }
      // [XY] 设备解码能力守卫：跳过本机明确解不了的格式
      //
      // 不跳过的后果：取到 24bit → 解码失败 → 记为该源失败
      // → 连续 3 次熔断一个本来好用的源 → 之后所有歌都少一个源
      if (XyFormatGuard.instance.shouldSkip(quality)) {
        log(
          '  跳过（本机解不了 ' + quality + '）: ' + cand.source + '/' + cand.platform,
        );
        continue;
      }

      // [XY] 跳过被这首歌负反馈屏蔽的源
      if (blockedSources.contains(cand.source)) {
        log('  跳过（本曲在此源失败过）: ' + cand.source);
        continue;
      }

      usable.add(cand);
    }

    if (usable.isEmpty) {
      sw.stop();
      log('无可用候选（全部毒源或冷却中）');
      return _last = XyResolveResult(
        url: null,
        quality: quality,
        source: '',
        platform: '',
        elapsedMs: sw.elapsedMilliseconds,
        attemptLog: attemptLog,
        failure: '无可用候选',
      );
    }

    final int batchSize = _computeBatchSize(usable);
    log(
      '动态批次大小: ' +
          batchSize.toString() +
          '（候选 ' +
          usable.length.toString() +
          ' 个）',
    );

    // 按批处理
    for (var i = 0; i < usable.length; i += batchSize) {
      final batch = usable.sublist(
        i,
        (i + batchSize > usable.length) ? usable.length : i + batchSize,
      );
      log(
        '批次 ' +
            (i ~/ batchSize + 1).toString() +
            '：并发尝试 ' +
            batch.length.toString() +
            ' 个',
      );

      final winner = Completer<XyResolveResult?>();
      var settled = false;

      // 并发发起本批请求
      for (final cand in batch) {
        unawaited(() async {
          final t0 = DateTime.now().millisecondsSinceEpoch;
          try {
            final r = await rt
                .dispatch(cand.source, {
                  'source': cand.platform,
                  'action': 'musicUrl',
                  'info': {'type': quality, 'musicInfo': cand.raw},
                })
                .timeout(perSourceTimeout);

            final elapsed = DateTime.now().millisecondsSinceEpoch - t0;
            final ok = r['ok'] == true;
            final url =
                (r['result']?['data']?['url'] as String?) ??
                (r['data']?['url'] as String?);

            if (ok && url != null && url.isNotEmpty) {
              // [XY] 内容级探测：改为异步后台执行（性能优化）
              //
              // 同步探测会让每次取址多花 2.5 秒（实测 529ms -> 3034ms）。
              // 用户不该为「健康度准确性」买单。
              //
              // 改为：先返回 URL 给播放器（用户零等待），
              //      后台探测，失败则修正健康度（下次不会被优先选中）。
              //
              // 代价：死链要等一次播放失败才会被降权（延迟一个播放周期）。
              // 收益：用户感知零成本。
              unawaited(() async {
                try {
                  final probed = await XyUrlProbe.instance.probe(url);
                  if (probed == false) {
                    _health.recordFail(
                      cand.source,
                      cand.platform,
                      reason: 'url_dead',
                    );
                    XyGovernanceStore.instance.markDirty();
                    log(
                      '  DEAD ' +
                          cand.source +
                          '/' +
                          cand.platform +
                          ' (后台探测失败，已降权)',
                    );
                  }
                } catch (_) {
                  // 后台任务异常不影响主流程
                }
              }());
              // [XY] 成功：清除该组合的黑名单
              if (songId.isNotEmpty) {
                unawaited(
                  XySourceBlocklist.instance.recordSuccess(songId, cand.source),
                );
              }
              traceAttempts.add(
                XyTraceAttempt(
                  source: cand.source,
                  platform: cand.platform,
                  ok: true,
                  elapsedMs: elapsed,
                ),
              );
              _health.recordOk(cand.source, cand.platform, latencyMs: elapsed);
              XyGovernanceStore.instance.markDirty();
              log(
                '  OK ' +
                    cand.source +
                    '/' +
                    cand.platform +
                    '  ' +
                    elapsed.toString() +
                    'ms',
              );
              if (!settled) {
                settled = true;
                sw.stop();
                winner.complete(
                  XyResolveResult(
                    url: url,
                    quality: (r['result']?['data']?['type'] ?? quality)
                        .toString(),
                    source: cand.source,
                    platform: cand.platform,
                    elapsedMs: sw.elapsedMilliseconds,
                    attemptLog: attemptLog,
                  ),
                );
              }
              // [XY] 记录追踪（按歌曲聚合，便于诊断）
              XyResolveTracer.instance.record(
                songId: songId,
                title: title,
                attempts: traceAttempts,
                finalSource: cand.source,
                finalPlatform: cand.platform,
                finalUrl: url,
                finalQuality: (r['result']?['data']?['type'] ?? quality)
                    .toString(),
                totalMs: sw.elapsedMilliseconds,
                degraded: false, // 降级判定由 xy_playback_bridge 层处理
              );
              return;
            }

            final err = (r['error'] ?? 'no url').toString();
            _health.recordFail(cand.source, cand.platform, reason: err);
            XyGovernanceStore.instance.markDirty();
            log('  FAIL ' + cand.source + '/' + cand.platform + '  ' + err);
          } on TimeoutException {
            _health.recordFail(cand.source, cand.platform, reason: 'timeout');
            XyGovernanceStore.instance.markDirty();
            log('  TIMEOUT ' + cand.source + '/' + cand.platform);
          } catch (e) {
            _health.recordFail(
              cand.source,
              cand.platform,
              reason: e.toString(),
            );
            XyGovernanceStore.instance.markDirty();
            log(
              '  ERROR ' +
                  cand.source +
                  '/' +
                  cand.platform +
                  '  ' +
                  e.toString(),
            );
          }
        }());
      }

      // 等本批首个成功，或全部失败
      final result = await winner.future.timeout(
        perSourceTimeout + const Duration(seconds: 2),
        onTimeout: () => null,
      );
      if (result != null) {
        return _last = result;
      }
      log('  本批全部失败，继续下一批');
    }

    sw.stop();
    log('全部候选失败');
    return _last = XyResolveResult(
      url: null,
      quality: quality,
      source: '',
      platform: '',
      elapsedMs: sw.elapsedMilliseconds,
      attemptLog: attemptLog,
      failure: '所有候选均失败',
    );
  }

  /// [XY] 动态批大小（C 阶段优化）
  ///
  /// ## 为什么要动态
  ///
  /// 固定 4 有几个问题：
  ///
  /// | 场景 | 固定 4 的问题 |
  /// | --- | --- |
  /// | 只有 2 个候选 | 批大小 4 无意义，1 批就够 |
  /// | 有 19 个候选 | 要 5 批串行，最坏 5×25s |
  /// | 全是低分源 | 大量并发只是浪费，反正都慢 |
  /// | 有高分源 | 应该小批快试，别等慢的 |
  ///
  /// ## 策略
  ///
  /// ```
  /// 候选数 <= 2        -> 全部并发（无意义分批）
  /// 有强源（分 >= 0.8）-> 批 3（快速试强源）
  /// 中等待（0.5~0.8）   -> 批 5（平衡）
  /// 全弱（< 0.5）       -> 批 8（要么都慢，不如多试）
  /// 候选数 <= 8        -> 全部并发（不值得分批）
  /// ```
  int _computeBatchSize(List<XyCandidate> usable) {
    final n = usable.length;
    if (n <= 2) return n; // 全并发
    if (n <= 8) return n; // 不值得分批

    // 取前 4 个的平均分作为「这批候选的质量画像」
    final top = usable.take(4).toList();
    var sum = 0.0;
    for (final c in top) {
      sum += _health.score(c.source, c.platform);
    }
    final avg = sum / top.length;

    if (avg >= 0.8) return 3; // 有强源，小批快试
    if (avg >= 0.5) return 5; // 中等，平衡
    return 8; // 全弱，多试几个
  }

  /// 健康度快照（调试用）。
  String healthDump() => _health.dump();
}

/// 取址结果。
class XyResolveResult {
  final String? url;
  final String quality;
  final String source;
  final String platform;
  final int elapsedMs;
  final List<String> attemptLog;
  final String? failure;

  const XyResolveResult({
    required this.url,
    required this.quality,
    required this.source,
    required this.platform,
    required this.elapsedMs,
    required this.attemptLog,
    this.failure,
  });

  bool get ok => url != null && url!.isNotEmpty;

  @override
  String toString() => ok
      ? 'OK $source/$platform ($quality) ${elapsedMs}ms'
      : 'FAIL ($failure) ${elapsedMs}ms';
}
