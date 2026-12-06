// [Luolin] T-027 / F-018 换源位置连续性校准（治歌词漂移）。
//
// 漂移的真正来源：同一 Recording 的不同源，音频**起点**不同（片头静音/前奏被裁）。
// 换源时播放器把 position seek 到同一数值，但新源实际发声点已偏移，歌词就慢慢错位。
//
// 本模块不猜、不解码音频，只用**位置连续性**测量：
//   换源瞬间记下 expected（换源那一刻的播放位置），之后取新源最初的稳定 position 样本；
//   Δ = 首个稳定样本 - expected，即新源起点的实际偏移。
//
// 采纳闸门（缺一不可，宁可漏判也不能误判）：
//   ① 至少 [minSamples] 个样本互相一致（±[consistencyMs]）；
//   ② |Δ| 在 [minDeltaMs, maxDeltaMs] 内（太小是噪声，太大八成是 seek 没生效）；
//   ③ 只当**同一 Recording 跨源切换**时启用（调用方保证）。
//
// 铁律 10（可逆）：删本文件 + 移除两处调用即回到「只靠用户手动调整」。
import 'package:flutter/foundation.dart';

/// 一次换源后的校准窗口。
class LyricOffsetCalibration {
  LyricOffsetCalibration({required this.expectedMs});

  /// 换源那一刻的播放位置（ms）。
  final int expectedMs;

  static const int minSamples = 2;
  static const int consistencyMs = 120;
  static const int minDeltaMs = 100;
  static const int maxDeltaMs = 2000;

  final List<int> _samples = <int>[];
  bool _done = false;

  bool get done => _done;
  List<int> get samples => List.unmodifiable(_samples);

  /// 喂一个位置样本；返回建议的偏移（ms），null 表示还不够/不采纳。
  int? feed(int positionMs) {
    if (_done) return null;
    _samples.add(positionMs);
    if (_samples.length < minSamples) return null;
    // 取最后 minSamples 个样本判断一致性
    final tail = _samples.sublist(_samples.length - minSamples);
    final first = tail.first;
    for (final s in tail) {
      if ((s - first).abs() > consistencyMs) return null; // 还在跳，不算稳定
    }
    final delta = first - expectedMs;
    _done = true;
    if (delta.abs() < minDeltaMs) {
      debugPrint('[LyricOffset] Δ=' + delta.toString() + 'ms 太小，视为无偏移');
      return null;
    }
    if (delta.abs() > maxDeltaMs) {
      debugPrint('[LyricOffset] Δ=' + delta.toString() + 'ms 过大，疑似 seek 未生效，放弃');
      return null;
    }
    debugPrint('[LyricOffset] 校准得到偏移 ' + delta.toString() + 'ms');
    return delta;
  }

  void cancel() => _done = true;
}