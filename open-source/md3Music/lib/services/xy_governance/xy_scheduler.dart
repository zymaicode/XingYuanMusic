import 'dart:async';

import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import 'xy_candidate_pool.dart';
import 'xy_governance_store.dart';
import 'xy_health_matrix.dart';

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
    required String quality,
    void Function(String)? onLog,
  }) async {
    final attemptLog = <String>[];
    void log(String s) {
      attemptLog.add(s);
      onLog?.call(s);
    }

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
    const int batchSize = 4;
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
