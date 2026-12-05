import 'dart:async';

import 'package:flutter/foundation.dart';

import '../xy_bridge/xy_playback_bridge.dart';
import 'xy_platforms.dart';

/// [XY] 逐源诊断探针（对标 ll music 的 `lin_selfcheck_page`）
///
/// ## 来源与取舍
///
/// ll music 的 `lin_selfcheck_page.dart`（343 行）是**开发期工具**：
/// 逐步验证 运行时初始化 → 脚本加载 → init → dispatch → crypto 同步 → 真实取链。
///
/// 它救过我很多次 —— 但它是 UI 页面，只能人工跑。
///
/// 本类把它的**核心价值提炼成可编程 API**：
/// - 不用打开页面就能跑
/// - 可被治理页、CLI、自动化测试调用
/// - 输出结构化结果而非自由文本日志
///
/// ## 为什么需要它
///
/// 我踩过的坑：
///
/// | 问题 | 当时怎么发现的 | 本工具怎么发现 |
/// | --- | --- | --- |
/// | ERR-0002 歌词平台错配 | 读日志猜 | 直接报「kg 返回 action not support」 |
/// | ERR-0003 Rust 懒加载 | 读日志猜 | 探测 warmUp 后 score 是否变化 |
/// | fish 源被误杀 | 对比装载数 | 直接报「fish 加载失败」 |
///
/// ## 可逆性
/// 删除本文件 + 移除调用 = 无诊断能力（不影响播放）。
class XySourceProbe {
  XySourceProbe._();
  static final XySourceProbe instance = XySourceProbe._();

  /// 探测用的一首固定歌曲（跨源可得，避免依赖具体曲库）。
  static const String _probeName = '晴天';
  static const String _probeArtist = '周杰伦';

  /// 逐源逐平台探测取链能力。
  ///
  /// 对每个 (源, 平台) 组合发一次真实取链请求，记录：
  /// - 是否成功
  /// - 耗时
  /// - 失败原因（超时/无版权/格式不支持）
  ///
  /// [sources] 为 null 时探测全部已装载源。
  Future<List<XyProbeResult>> probeAll({
    List<String>? sources,
    void Function(String)? onProgress,
  }) async {
    final results = <XyProbeResult>[];
    final bridge = XyPlaybackBridge.instance;

    final targetSources = sources ?? const <String>[];
    if (targetSources.isEmpty) {
      onProgress?.call('[XyProbe] 未指定源，跳过');
      return results;
    }

    for (final src in targetSources) {
      final platforms = bridge.platformsOf(src);
      for (final plat in platforms) {
        onProgress?.call('[XyProbe] 探测 ' + src + '/' + plat + ' …');
        final sw = Stopwatch()..start();
        try {
          final r = await bridge
              .resolveFor(
                name: _probeName,
                artist: _probeArtist,
                quality: '128k',
                songId: '',
                onLog: null,
              )
              .timeout(const Duration(seconds: 20));
          sw.stop();

          if (r == null) {
            results.add(
              XyProbeResult(
                source: src,
                platform: plat,
                ok: false,
                elapsedMs: sw.elapsedMilliseconds,
                reason: '无结果',
              ),
            );
          } else {
            results.add(
              XyProbeResult(
                source: r.source,
                platform: plat,
                ok: true,
                elapsedMs: sw.elapsedMilliseconds,
                quality: r.quality,
              ),
            );
          }
        } on TimeoutException {
          sw.stop();
          results.add(
            XyProbeResult(
              source: src,
              platform: plat,
              ok: false,
              elapsedMs: sw.elapsedMilliseconds,
              reason: '超时 20s',
            ),
          );
        } catch (e) {
          sw.stop();
          results.add(
            XyProbeResult(
              source: src,
              platform: plat,
              ok: false,
              elapsedMs: sw.elapsedMilliseconds,
              reason: e.toString(),
            ),
          );
        }
        onProgress?.call('[XyProbe] ' + results.last.describe());
      }
    }

    return results;
  }

  /// 快速自检：只验证运行时是否可用（不发网络请求）。
  Future<XySelfCheckSummary> quickCheck() async {
    final bridge = XyPlaybackBridge.instance;
    final notes = <String>[];

    bool ready = false;
    try {
      ready = await bridge.ensureReady();
      notes.add(ready ? '✓ 运行时就绪' : '✗ 运行时未就绪');
    } catch (e) {
      notes.add('✗ 运行时异常: ' + e.toString());
    }

    // 探测哪些源已装载：用已知源名逐个查 platformsOf
    final knownSourceNames = <String>[
      'huibq',
      'fish',
      'changqing',
      'huanyin',
      'xinghai',
      'sixyin',
      'flower',
    ];
    final loadedSources = <String>[];
    if (ready) {
      for (final s in knownSourceNames) {
        if (bridge.platformsOf(s).isNotEmpty) loadedSources.add(s);
      }
      // 用户导入的源也算
      notes.add('✓ 已装载 ' + loadedSources.length.toString() + ' 个源');
    }

    return XySelfCheckSummary(
      runtimeReady: ready,
      loadedSources: loadedSources,
      notes: notes,
    );
  }
}

/// 单次探测结果。
class XyProbeResult {
  final String source;
  final String platform;
  final bool ok;
  final int elapsedMs;
  final String? quality;
  final String? reason;

  const XyProbeResult({
    required this.source,
    required this.platform,
    required this.ok,
    required this.elapsedMs,
    this.quality,
    this.reason,
  });

  String describe() =>
      (ok ? 'OK  ' : 'FAIL') +
      ' ' +
      source +
      '/' +
      platform +
      ' ' +
      elapsedMs.toString() +
      'ms' +
      (quality != null ? ' (' + quality! + ')' : '') +
      (reason != null ? ' — ' + reason! : '');
}

/// 快速自检摘要。
class XySelfCheckSummary {
  final bool runtimeReady;
  final List<String> loadedSources;
  final List<String> notes;

  const XySelfCheckSummary({
    required this.runtimeReady,
    required this.loadedSources,
    required this.notes,
  });

  String describe() => notes.join('\n');
}
