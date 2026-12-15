// [Luolin] 智能调度器（2026-11-29）：把 TRD §7.2 的探测预算优先级落地。
// 优先级 = 健康度 × 新鲜度 × 失败惩罚 × 冷却衰减，纯 Dart 可单测（铁律10可逆）。
import 'package:flutter/foundation.dart';

import '../../core/services/xy_event.dart';

/// 单个源的调度评分输入（由 LuolinSourceService 的健康度快照组装）。
class DispatchCandidate {
  final String id;
  final double successRate;      // 0~1，历史成功率
  final int consecutiveFails;    // 连续失败次数
  final DateTime? lastOkAt;      // 上次成功时刻
  final bool circuitOpen;        // 是否熔断中
  final int totalAttempts;       // 总尝试次数（样本量）

  const DispatchCandidate({
    required this.id, required this.successRate, required this.consecutiveFails,
    this.lastOkAt, required this.circuitOpen, required this.totalAttempts,
  });
}

/// 一次调度决策（供可视化与诊断）。
class DispatchDecision {
  final String platform;
  final DateTime at;
  final List<(String id, double score)> ranked; // 全部候选按分排序
  final String chosenId;
  final String reason;

  const DispatchDecision({
    required this.platform, required this.at, required this.ranked,
    required this.chosenId, required this.reason,
  });
}

/// 智能调度器：给候选源打分排序，记录决策历史。单例。
class LinDispatchScheduler {
  LinDispatchScheduler._();
  static final LinDispatchScheduler instance = LinDispatchScheduler._();

  /// [XY] v0.2.4：调度历史变更通知，治理页不再只能手动刷新。
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static const _maxHistory = 30;
  final List<DispatchDecision> _history = <DispatchDecision>[];
  List<DispatchDecision> get history => List.unmodifiable(_history);

  /// 计算单个源的调度分（0~100）。
  /// 健康度主导；连续失败按指数惩罚；超过24h未成功衰减；熔断源直接0。
  static double score(DispatchCandidate c, {DateTime? now}) {
    if (c.circuitOpen) return 0.0;
    final t = now ?? DateTime.now();
    // 贝叶斯平滑：样本少时向 0.7 收敛（新源不被一次失败误杀，也不被一次成功捧杀）
    const prior = 3.0;
    final smoothed = (c.successRate * c.totalAttempts + 0.7 * prior) / (c.totalAttempts + prior);
    var s = smoothed * 70.0; // 健康度占 70 分
    // 连续失败惩罚：每次 *0.55（1次→0.55, 2次→0.30, 3次多半已熔断）
    for (var i = 0; i < c.consecutiveFails; i++) { s *= 0.55; }
    // 新鲜度：24h 内线性衰减到 0.85，超过24h 再到 0.6
    if (c.lastOkAt != null) {
      final age = t.difference(c.lastOkAt!);
      if (age > const Duration(hours: 24)) s *= 0.6;
      else if (age > const Duration(hours: 1)) s *= 0.85;
    } else {
      s *= 0.7; // 从未成功过
    }
    return s.clamp(0.0, 100.0);
  }

  /// 对候选源打分排序 + 记录决策，返回按分降序的 (id, score) 列表。
  List<(String id, double score)> rank(
    String platform, List<DispatchCandidate> candidates, {DateTime? now}) {
    final t = now ?? DateTime.now();
    final ranked = candidates.map((c) => (c.id, score(c, now: t))).toList()
      ..sort((a, b) => b.$2.compareTo(a.$2));
    // [XY] v0.1.49：被剔除的候选（分数≤0）也要记 —— 它们是「为什么这个源没参与」
    // 的唯一解释。不加这条，日志里只能看到参与者，看不到被排除者。
    final dropped = ranked.where((e) => e.$2 <= 0).map((e) => e.$1).toList();
    ranked.removeWhere((e) => e.$2 <= 0);
    if (ranked.isNotEmpty) {
      final top = ranked.first;
      _history.insert(0, DispatchDecision(
        platform: platform, at: t, ranked: ranked, chosenId: top.$1,
        reason: '健康度优先' + (top.$2 < 50 ? '（候选普遍偏弱，仍择优尝试）' : ''),
      ));
      if (_history.length > _maxHistory) _history.removeRange(_maxHistory, _history.length);
      revision.value++;
      // 调度决策埋点：一次取链的候选池全貌
      XyEvent.log('gov.rank', {
        'plat': platform,
        'cand': candidates.length,
        'kept': ranked.length,
        'drop': dropped.length,
        if (dropped.isNotEmpty) 'dropIds': dropped.take(4).join(','),
        'top': top.$1,
        'topScore': top.$2.round(),
        // 前 4 名的分数，用来判断「主力源是否真的领先」
        'scores': ranked.take(4).map((e) => '${e.$1}:${e.$2.round()}').join('|'),
      });
    } else if (candidates.isNotEmpty) {
      // 全部被剔除 = 所有源都在熔断/冷却 → 这是「无源可用」的直接证据
      XyEvent.log('gov.rank', {
        'plat': platform,
        'cand': candidates.length,
        'kept': 0,
        'drop': dropped.length,
        'allDropped': true,
      });
    }
    return ranked;
  }

  void clearHistory() {
    _history.clear();
    revision.value++;
  }
}