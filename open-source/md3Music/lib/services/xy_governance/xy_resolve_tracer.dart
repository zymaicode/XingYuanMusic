import 'package:flutter/foundation.dart';

/// [XY] 取链追踪（可解释性）
///
/// 参考 ll music 的 `lin_resolve_tracer.dart`。
///
/// ## 解决什么问题
///
/// 用户反馈「这首歌唱不出来」时，我们只能看到：
///
/// ```
/// 候选 29 个，按健康度排序:
///   huibq/kw  91%
///   ...
/// 批次 1：并发尝试 3 个
///   FAIL huibq/kw  timeout
///   OK fish/kw  609ms
/// ```
///
/// 日志是线性的，一首歌的完整决策链路被其他歌的日志淹没。
///
/// **追踪器按歌曲聚合，一首歌一条记录。**
///
/// ## 记录什么
///
/// | 项 | 用途 |
/// | --- | --- |
/// | 每次尝试（源/平台/成功/耗时/失败原因） | 看清试过哪些 |
/// | 最终命中的源与 URL | 确认结果 |
/// | 总耗时 | 性能诊断 |
/// | 是否降级 | 音质问题定位 |
///
/// ## 容量
///
/// 环形缓冲，只留最近 50 次。
///
/// ## 可逆性
/// 删除本文件 + 移除调用点 = 无诊断（不影响取链）。
class XyResolveTracer {
  XyResolveTracer._();
  static final XyResolveTracer instance = XyResolveTracer._();

  static const int _maxTraces = 50;

  final Map<String, XyTrace> _bySong = <String, XyTrace>{};
  final List<XyTrace> _recent = <XyTrace>[];

  /// 记录一次完整取链。
  void record({
    required String songId,
    required String title,
    required List<XyTraceAttempt> attempts,
    String? finalSource,
    String? finalPlatform,
    String? finalUrl,
    String? finalQuality,
    required int totalMs,
    bool degraded = false,
  }) {
    final trace = XyTrace(
      songId: songId,
      title: title,
      at: DateTime.now(),
      attempts: List.unmodifiable(attempts),
      finalSource: finalSource,
      finalPlatform: finalPlatform,
      finalUrl: finalUrl,
      finalQuality: finalQuality,
      totalMs: totalMs,
      degraded: degraded,
    );

    if (songId.isNotEmpty) _bySong[songId] = trace;
    _recent.insert(0, trace);
    if (_recent.length > _maxTraces) {
      final removed = _recent.removeLast();
      if (removed.songId.isNotEmpty && _bySong[removed.songId] == removed) {
        _bySong.remove(removed.songId);
      }
    }

    if (kDebugMode) {
      debugPrint(
        '[XyTrace] ' +
            (title.isEmpty ? songId : title) +
            ' -> ' +
            (finalUrl == null
                ? '失败'
                : (finalSource ?? '') +
                      '/' +
                      (finalPlatform ?? '') +
                      ' ' +
                      totalMs.toString() +
                      'ms' +
                      (degraded ? ' (降级)' : '')),
      );
    }
  }

  /// 某歌曲最近一次追踪。
  XyTrace? of(String songId) => _bySong[songId];

  /// 最近的全部追踪（供治理页展示）。
  List<XyTrace> get recent => List.unmodifiable(_recent);

  /// 失败的追踪（诊断用）。
  List<XyTrace> get failures =>
      _recent.where((t) => !t.ok).toList(growable: false);

  /// 生成人类可读的诊断摘要。
  String summarize(String songId) {
    final t = of(songId);
    if (t == null) return '无追踪记录';

    final sb = StringBuffer();
    sb.writeln('歌曲: ' + (t.title.isEmpty ? songId : t.title));
    sb.writeln(
      '结果: ' +
          (t.ok
              ? (t.finalSource ?? '') +
                    '/' +
                    (t.finalPlatform ?? '') +
                    (t.degraded ? '（降级）' : '')
              : '失败'),
    );
    sb.writeln('耗时: ' + t.totalMs.toString() + 'ms');
    sb.writeln('尝试: ' + t.attempts.length.toString() + ' 次');
    for (final a in t.attempts) {
      sb.writeln(
        '  ' +
            (a.ok ? 'OK  ' : 'FAIL') +
            ' ' +
            a.source +
            '/' +
            a.platform +
            ' ' +
            a.elapsedMs.toString() +
            'ms' +
            (a.reason == null ? '' : ' ' + a.reason!),
      );
    }
    return sb.toString();
  }

  void clear() {
    _bySong.clear();
    _recent.clear();
  }
}

/// 一次尝试的记录。
class XyTraceAttempt {
  final String source;
  final String platform;
  final bool ok;
  final int elapsedMs;
  final String? reason;

  const XyTraceAttempt({
    required this.source,
    required this.platform,
    required this.ok,
    required this.elapsedMs,
    this.reason,
  });
}

/// 一次完整取链的追踪。
class XyTrace {
  final String songId;
  final String title;
  final DateTime at;
  final List<XyTraceAttempt> attempts;
  final String? finalSource;
  final String? finalPlatform;
  final String? finalUrl;
  final String? finalQuality;
  final int totalMs;
  final bool degraded;

  const XyTrace({
    required this.songId,
    required this.title,
    required this.at,
    required this.attempts,
    this.finalSource,
    this.finalPlatform,
    this.finalUrl,
    this.finalQuality,
    required this.totalMs,
    this.degraded = false,
  });

  bool get ok => finalUrl != null && finalUrl!.isNotEmpty;

  List<XyTraceAttempt> get failures =>
      attempts.where((a) => !a.ok).toList(growable: false);
}
