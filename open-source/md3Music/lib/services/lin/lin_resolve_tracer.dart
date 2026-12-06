// [Luolin] F-017 取链诊断解释（可解释性）
// 记录每次洛林取链的结构化trace：走哪条源、各阶段耗时、失败尝试。
// 复用 md3 diagnostic 的'不阻塞主流程/静默失败'风格，但按歌曲结构化。
// 铁律10可逆：独立服务，删除即无诊断（不影响取链）。

import 'package:flutter/foundation.dart';

import 'lin_stream_kind.dart';
import 'luolin_source_service.dart';

/// 一次尝试（成功或失败）的记录
class LinTraceAttempt {
  final String scriptId;
  final String platform;
  final String quality;
  final bool ok;
  final int elapsedMs;
  final String? failKind;
  final String? failDetail;
  const LinTraceAttempt({required this.scriptId, required this.platform,
    required this.quality, required this.ok, required this.elapsedMs,
    this.failKind, this.failDetail});
}

/// 一次完整取链诊断
class LinResolveTrace {
  final String songId;
  final String title;
  final DateTime at;
  final List<LinTraceAttempt> attempts;
  final String? finalScriptId;
  final String? finalUrl;
  final bool switchedSource;
  final int totalMs;
  /// [Luolin] T-057：本条的流类型（HLS 不可下载/不支持精确 seek，诊断里要说清）。
  final LinStreamKind streamKind;
  const LinResolveTrace({required this.songId, required this.title,
    required this.at, required this.attempts, this.finalScriptId,
    this.finalUrl, required this.switchedSource, required this.totalMs,
    this.streamKind = LinStreamKind.file});

  bool get ok => finalUrl != null && finalUrl!.isNotEmpty;
  List<LinTraceAttempt> get failures => attempts.where((a) => !a.ok).toList();
}

class LinResolveTracer {
  LinResolveTracer._();
  static final LinResolveTracer instance = LinResolveTracer._();

  static const _maxTraces = 50; // 环形缓冲，只留最近50次
  final Map<String, LinResolveTrace> _bySong = <String, LinResolveTrace>{};
  final List<LinResolveTrace> _recent = <LinResolveTrace>[];

  /// 记录一次取链结果（取链成功后调用，失败尝试由 [addFailure] 累积）。
  void record({
    required String songId, required String title,
    required List<LinTraceAttempt> attempts,
    required LinResolveResult result, required bool switchedSource,
    required int totalMs,
  }) {
    final trace = LinResolveTrace(
      songId: songId, title: title, at: DateTime.now(),
      attempts: List.unmodifiable(attempts),
      finalScriptId: result.ok ? result.scriptId : null,
      finalUrl: result.url, switchedSource: switchedSource, totalMs: totalMs,
      streamKind: result.streamKind,
    );
    _bySong[songId] = trace;
    _recent.insert(0, trace);
    if (_recent.length > _maxTraces) _recent.removeLast();
    if (_bySong.length > _maxTraces) _bySong.remove(_recent.last.songId);
  }

  /// 某歌曲最近一次诊断（供播放页详情）。
  LinResolveTrace? of(String songId) => _bySong[songId];

  List<LinResolveTrace> get recent => List.unmodifiable(_recent);

  void clear() { _bySong.clear(); _recent.clear(); }
}