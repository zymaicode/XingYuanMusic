import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'xy_rust_governance.dart';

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

  /// [XY] Rust 治理层实例（null 表示未加载，回退 Dart 实现）
  ///
  /// 惰性加载、只尝试一次、失败静默降级。
  static XyRustGovernance? _rust;
  static bool _rustTried = false;

  /// 运行时 kill switch：--dart-define=XY_RUST_GOV=false 可关闭
  static const bool _rustEnabled = bool.fromEnvironment(
    'XY_RUST_GOV',
    defaultValue: true,
  );

  /// 获取 Rust 实例（首次调用时尝试加载）。
  static XyRustGovernance? get rust {
    if (!_rustEnabled) return null;
    if (!_rustTried) {
      _rustTried = true;
      _rust = XyRustGovernance.load();
      debugPrint(
        _rust != null
            ? '[XyGov] Rust 治理层已加载 v' + _rust!.version
            : '[XyGov] Rust 未加载，使用 Dart 实现',
      );
    }
    return _rust;
  }

  /// 主动探活 Rust（启动时调用一次）。
  ///
  /// ## 为什么需要这个
  ///
  /// 原来只在 score() 里惰性加载，但 score() 在无数据时提前返回 0.5，
  /// **从不触碰 Rust**。首次装 App 或清空健康度后，Rust 永远不加载，
  /// 直到用户播放足够多首歌才有数据。
  ///
  /// 这是真实的架构缺陷 —— Rust 加载时机不该依赖业务数据积累。
  static void warmUp() {
    final r = rust;
    if (r != null) {
      debugPrint('[XyGov] Rust 探活完成，评分将走 Rust');
    }
  }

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

  /// 熔断冷却时长（参考 ll music：3 次失败 / 10 分钟）
  static const Duration cooldownDuration = Duration(minutes: 10);

  /// 记录一次成功。
  void recordOk(String source, String platform, {required int latencyMs}) {
    final c = _cells.putIfAbsent(_key(source, platform), () => _Cell());
    c.consecutiveTimeouts = 0;
    c.openUntil = null;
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

    // 连续超时计数：达阈值进入冷却（参考 ll music 的 3 次/10 分钟策略）
    // 用「冷却」而非「永久毒化」——源可能恢复，永久标记会让用户永远少一个源。
    if (reason == 'timeout') {
      c.consecutiveTimeouts++;
      if (c.consecutiveTimeouts >= poisonAfterTimeouts) {
        c.openUntil = DateTime.now().add(cooldownDuration);
        debugPrint(
          '[XyHealth] ' +
              source +
              '|' +
              platform +
              ' 连续超时 ' +
              c.consecutiveTimeouts.toString() +
              ' 次，冷却 ' +
              cooldownDuration.inMinutes.toString() +
              ' 分钟',
        );
      }
    } else {
      c.consecutiveTimeouts = 0;
    }

    if (poison) _poisoned.add(source);
  }

  /// 该源是否已被标记为毒源（永久，手动清除才恢复）。
  bool isPoisoned(String source) => _poisoned.contains(source);

  /// (源, 平台) 是否处于熔断冷却中。
  ///
  /// 与 [isPoisoned] 的区别：熔断是临时的（10 分钟后自动恢复），
  /// 毒源是永久的（需手动清除）。
  bool isCooling(String source, String platform) {
    final c = _cells[_key(source, platform)];
    if (c?.openUntil == null) return false;
    if (DateTime.now().isBefore(c!.openUntil!)) return true;
    // 冷却已过期，清除
    c.openUntil = null;
    return false;
  }

  /// 清空毒源标记（手动恢复）。
  void clearPoison(String source) => _poisoned.remove(source);

  /// 取某格子的健康分（0.0 ~ 1.0）。无数据返回 0.5（中性）。
  double score(String source, String platform) {
    if (isPoisoned(source)) return 0;
    if (isCooling(source, platform)) return 0;

    final c = _cells[_key(source, platform)];
    if (c == null || c.total == 0) return 0.5;

    // [XY] 优先走 Rust（纯函数，无状态；失败则回退 Dart）
    //
    // 时间戳必须由 Dart 侧传，两边同一时刻才能逐字节一致（ADR-003）。
    final r = XyHealthMatrix.rust;
    if (r != null) {
      try {
        return r.healthScore(
          ok: c.ok,
          fail: c.fail,
          avgLatencyMs: c.avgLatencyMs,
          lastFailMs: c.lastFail?.millisecondsSinceEpoch,
          isPoisoned: false, // 已在上面提前返回
          isCooling: false, // 已在上面提前返回
          nowMs: DateTime.now().millisecondsSinceEpoch,
        );
      } catch (e) {
        debugPrint('[XyGov] Rust 评分失败，回退 Dart: ' + e.toString());
      }
    }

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

  /// 熔断到期时间；null 表示未熔断
  DateTime? openUntil;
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
    c.consecutiveTimeouts = (j['consecutiveTimeouts'] as num?)?.toInt() ?? 0;
    return c;
  }
}
