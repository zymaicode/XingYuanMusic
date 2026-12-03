import 'dart:convert';

import 'package:flutter/foundation.dart';

/// [XY] 音源健康度矩阵
///
/// ## 为什么是「矩阵」而不是「每源一个分」
///
/// 实测数据（2026-12-03）：fish 源在 mg 平台只要 285ms，但 kg 平台要 21s。
/// 单看「fish 健康度」毫无意义 —— 必须按 (源 × 平台) 打分。
///
/// ## 评分模型
///
/// 每个格子记录：成功次数、失败次数、累计延迟、最后失败时间。
/// 综合分 = 成功率(70%) + 延迟分(30%)，再乘上新鲜度衰减。
///
/// ## 毒源标记
///
/// 某些源会永久卡死（changqing 实测卡了 98s+）。这类源必须硬隔离，
/// 一旦标记为 poisoned，**永久跳过**，不再尝试。
class XyHealthMatrix {
  XyHealthMatrix._();
  static final XyHealthMatrix instance = XyHealthMatrix._();

  /// 格子键：'源|平台'，如 'fish|kg'
  final Map<String, _Cell> _cells = <String, _Cell>{};

  /// 毒源集合（永久跳过）
  final Set<String> _poisoned = <String>{};

  static const int _maxSamples = 20;

  String _key(String source, String platform) => '$source|$platform';

  /// 连续超时多少次自动毒化。
  ///
  /// 为什么是 3：单次超时可能只是网络抖动；连续 3 次说明这个源确实不能用。
  static const int poisonAfterTimeouts = 3;

  /// 记录一次成功。
  void recordOk(String source, String platform, {required int latencyMs}) {
    final c = _cells.putIfAbsent(_key(source, platform), () => _Cell());
    c.consecutiveTimeouts = 0;
    c.ok++;
    c.latencies.add(latencyMs);
    while (c.latencies.length > _maxSamples) {
      c.latencies.removeAt(0);
    }
    c.lastTouch = DateTime.now();
  }

  /// 记录一次失败。[poison] 为 true 时把整个源标记为毒源。
  void recordFail(
    String source,
    String platform, {
    String? reason,
    bool poison = false,
  }) {
    final c = _cells.putIfAbsent(_key(source, platform), () => _Cell());
    c.fail++;
    c.lastFail = DateTime.now();
    c.lastFailReason = reason;
    c.lastTouch = DateTime.now();

    // 连续超时计数：达到阈值自动毒化整个源
    if (reason == 'timeout') {
      c.consecutiveTimeouts++;
      if (c.consecutiveTimeouts >= poisonAfterTimeouts) {
        _poisoned.add(source);
        debugPrint('[XyHealth] ' +
            source +
            ' 连续超时 ' +
            c.consecutiveTimeouts.toString() +
            ' 次，已标记为毒源');
      }
    } else {
      c.consecutiveTimeouts = 0;
    }

    if (poison) _poisoned.add(source);
  }

  /// 该源是否已被标记为毒源。
  bool isPoisoned(String source) => _poisoned.contains(source);

  /// 清空毒源标记（手动恢复）。
  void clearPoison(String source) => _poisoned.remove(source);

  /// 取某格子的健康分（0.0 ~ 1.0）。无数据返回 0.5（中性）。
  double score(String source, String platform) {
    if (isPoisoned(source)) return 0;
    final c = _cells[_key(source, platform)];
    if (c == null || c.total == 0) return 0.5;

    // 成功率（权重 0.7）
    final successRate = c.ok / c.total;

    // 延迟分（权重 0.3）：<1s 满分，>10s 归零，中间线性
    final avg = c.avgLatencyMs;
    final latencyScore = avg <= 0
        ? 0.5
        : (1.0 - ((avg - 1000) / 9000)).clamp(0.0, 1.0);

    var s = successRate * 0.7 + latencyScore * 0.3;

    // 新鲜度衰减：最近失败 5 分钟内打 8 折
    final lf = c.lastFail;
    if (lf != null && DateTime.now().difference(lf).inMinutes < 5) {
      s *= 0.8;
    }

    return s.clamp(0.0, 1.0);
  }

  /// 对某平台，按健康分降序返回可用源列表。
  List<String> rankSources(String platform, List<String> candidates) {
    final list = candidates.where((s) => !isPoisoned(s)).toList();
    list.sort((a, b) => score(b, platform).compareTo(score(a, platform)));
    return list;
  }

  /// 导出快照（调试/持久化用）。
  Map<String, dynamic> export() => {
    'cells': _cells.map((k, v) => MapEntry(k, v.toJson())),
    'poisoned': _poisoned.toList(),
  };

  /// 从快照恢复。
  void restore(Map<String, dynamic> json) {
    try {
      _cells.clear();
      _poisoned.clear();
      final cells = json['cells'] as Map?;
      if (cells != null) {
        for (final e in cells.entries) {
          _cells[e.key.toString()] = _Cell.fromJson(
            Map<String, dynamic>.from(e.value as Map),
          );
        }
      }
      final p = json['poisoned'] as List?;
      if (p != null) _poisoned.addAll(p.map((e) => e.toString()));
    } catch (e) {
      debugPrint('[XyHealth] restore 失败: $e');
    }
  }

  /// 文本快照（写日志用）。
  String dump() {
    final sb = StringBuffer();
    if (_poisoned.isNotEmpty) {
      sb.writeln('毒源: ${_poisoned.join(", ")}');
    }
    final keys = _cells.keys.toList()..sort();
    for (final k in keys) {
      final c = _cells[k]!;
      sb.writeln(
        '$k  ${(score(k.split("|")[0], k.split("|")[1]) * 100).toStringAsFixed(0)}%'
        '  ok=${c.ok} fail=${c.fail} avg=${c.avgLatencyMs}ms',
      );
    }
    return sb.toString();
  }
}

class _Cell {
  int ok = 0;
  int fail = 0;
  /// 连续超时次数：成功会重置，达阈值自动毒化
  int consecutiveTimeouts = 0;
  final List<int> latencies = <int>[];
  DateTime? lastFail;
  DateTime? lastTouch;
  String? lastFailReason;

  int get total => ok + fail;

  int get avgLatencyMs {
    if (latencies.isEmpty) return 0;
    return latencies.reduce((a, b) => a + b) ~/ latencies.length;
  }

  Map<String, dynamic> toJson() => {
    'ok': ok,
    'fail': fail,
    'latencies': latencies,
    'lastFail': lastFail?.toIso8601String(),
    'lastFailReason': lastFailReason,
    'consecutiveTimeouts': consecutiveTimeouts,
  };

  static _Cell fromJson(Map<String, dynamic> j) {
    final c = _Cell();
    c.ok = (j['ok'] as num?)?.toInt() ?? 0;
    c.fail = (j['fail'] as num?)?.toInt() ?? 0;
    final l = j['latencies'] as List?;
    if (l != null) c.latencies.addAll(l.map((e) => (e as num).toInt()));
    final lf = j['lastFail'] as String?;
    if (lf != null) c.lastFail = DateTime.tryParse(lf);
    c.lastFailReason = j['lastFailReason'] as String?;
    c.consecutiveTimeouts =
        (j['consecutiveTimeouts'] as num?)?.toInt() ?? 0;
    return c;
  }
}
