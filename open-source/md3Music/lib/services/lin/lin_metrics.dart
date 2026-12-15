import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// [XY] v0.1.10：取链耗时与成功率指标。
///
/// ## 为什么需要
///
/// 项目有「健康度」（源×平台可用与否的滑动平均），但没有**耗时**这一维：
/// 用户感知的「点了半天才响」完全不可量化，改优也就没有基线可比。
///
/// 有了 P50/P90 与成功率，才能回答三个具体问题：
///
/// 1. 这次改动让取链更快还是更慢？
/// 2. 慢在哪个源×平台？
/// 3. 「可用源 13/34」里，那 13 个平均多快？
///
/// ## 设计取舍
///
/// - **只留最近 200 次**：手机内存宝贵，且分位数对近期样本更敏感（源质量会漂移）。
/// - **纯内存、不落盘**：这是诊断指标，不是业务数据；重启清零反而避免「一周前的慢」污染当下判断。
/// - **记录不加锁**：Dart 单线程事件循环，`record` 是同步的，不会与读取交错。
///
/// ## 可逆性
///
/// 删除本文件 + 移除 `resolveFor` 里的一行 `record` 即恢复。
class LinMetrics {
  LinMetrics._();
  static final LinMetrics instance = LinMetrics._();

  /// [XY] v0.2.4：播放成功率/耗时样本变更通知。
  /// 音源页的「取链成功率」和健康仪表盘监听它，播放后不再等下一次健康巡检才刷新。
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static const int capacity = 200;

  /// 单次取链尝试。
  final List<_ResolveSample> _samples = <_ResolveSample>[];

  void record({
    required String source,
    required String platform,
    required bool ok,
    required int elapsedMs,
  }) {
    if (elapsedMs < 0) return;
    _samples.add(_ResolveSample(
      source: source,
      platform: platform,
      ok: ok,
      elapsedMs: elapsedMs,
    ));
    // 环形：超出就丢最旧的（保留最近 capacity 条）
    final overflow = _samples.length - capacity;
    if (overflow > 0) _samples.removeRange(0, overflow);
    revision.value++;
  }

  int get sampleCount => _samples.length;

  /// 整体快照：样本数 / 成功率 / P50 / P90 / 最慢的源×平台。
  LinMetricsSnapshot snapshot() {
    if (_samples.isEmpty) return LinMetricsSnapshot.empty;
    final all = _samples.map((s) => s.elapsedMs).toList()..sort();
    final okCount = _samples.where((s) => s.ok).length;

    // 按源×平台聚合（只统计成功样本的耗时，失败样本耗时无意义）
    final agg = <String, List<int>>{};
    for (final s in _samples) {
      if (!s.ok) continue;
      agg.putIfAbsent('${s.source}/${s.platform}', () => <int>[]).add(s.elapsedMs);
    }
    final byKey = <String, int>{};
    agg.forEach((k, v) {
      v.sort();
      byKey[k] = _percentile(v, 0.5);
    });
    final slowest = byKey.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return LinMetricsSnapshot(
      sampleCount: _samples.length,
      okRate: okCount / _samples.length,
      p50: _percentile(all, 0.5),
      p90: _percentile(all, 0.9),
      slowest: slowest.take(3).map((e) => MapEntry(e.key, e.value)).toList(),
    );
  }

  void reset() {
    _samples.clear();
    revision.value++;
  }

  static int _percentile(List<int> sortedAsc, double p) {
    if (sortedAsc.isEmpty) return 0;
    final idx = ((sortedAsc.length - 1) * p).round();
    return sortedAsc[math.min(idx, sortedAsc.length - 1)];
  }
}

/// 一次取链尝试的样本。
class _ResolveSample {
  const _ResolveSample({
    required this.source,
    required this.platform,
    required this.ok,
    required this.elapsedMs,
  });

  final String source;
  final String platform;
  final bool ok;
  final int elapsedMs;
}

/// [LinMetrics.snapshot] 的返回值（不可变，便于 UI 直接展示）。
class LinMetricsSnapshot {
  const LinMetricsSnapshot({
    required this.sampleCount,
    required this.okRate,
    required this.p50,
    required this.p90,
    required this.slowest,
  });

  static const LinMetricsSnapshot empty = LinMetricsSnapshot(
    sampleCount: 0,
    okRate: 0,
    p50: 0,
    p90: 0,
    slowest: <MapEntry<String, int>>[],
  );

  final int sampleCount;
  final double okRate;
  final int p50;
  final int p90;
  /// 最慢的几个「源/平台」（P50 毫秒），降序。
  final List<MapEntry<String, int>> slowest;

  bool get isEmpty => sampleCount == 0;

  String get okRateLabel => (okRate * 100).toStringAsFixed(0) + '%';
}