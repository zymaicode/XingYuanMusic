// [Luolin] T-039 数据生命周期（TRD §19）。
//
// 现状：各处的 TTL 是**分散**实现的——候选池 24h、健康历史只留 12 条、
// 审计 200 条、outbox 完成即删、黑名单 7 天。缺的是一个**统一清扫入口**：
// 没有它，这些规则只在「对应模块被访问时」才生效，长期不用就一直在盘上躺着。
//
// 本文件提供：
//   · `sweep()`：一次把该清的都清掉，返回报告（可单测、可打日志）；
//   · `startDaily()`：每日一次 + 启动一次（错开启动高峰）；
//   · 容量红线 `storageBudgetBytes`（50MB）：超了就打告警日志，供后续做强制压缩。
//
// 铁律 10（可逆）：删本文件 + 移除 startDaily 调用即回到「各模块各自管」。
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/repositories/candidate_pool.dart';
import '../cloud/cloud_outbox.dart';
import '../cloud/member_account_policy.dart';
import 'lin_source_audit.dart';
import 'lin_source_blocklist.dart';

class LinLifecycleReport {
  int candidatesPruned = 0;
  int blocksPurged = 0;
  int outboxCompacted = 0;
  int ownBytes = 0;
  bool overBudget = false;
  /// [Luolin] T-039 强化：本次实际执行的压缩级别（0=未压缩）。
  int compactLevel = 0;
  /// 压缩总计裁掉的条目数。
  int compactedEntries = 0;
  /// 压缩后体积。
  int ownBytesAfter = 0;
  bool get didAnything =>
      candidatesPruned + blocksPurged + outboxCompacted + compactedEntries > 0;

  @override
  String toString() => 'Lifecycle(候选-$candidatesPruned 黑名单-$blocksPurged '
      'outbox-$outboxCompacted 占用=${(ownBytes / 1024).toStringAsFixed(1)}KB '
      '超限=$overBudget 压缩级=$compactLevel 裁掉=$compactedEntries '
      '压缩后=${(ownBytesAfter / 1024).toStringAsFixed(1)}KB)';
}

class LinDataLifecycle {
  LinDataLifecycle._();
  static final LinDataLifecycle instance = LinDataLifecycle._();

  /// 本项目自有持久化的总预算（TRD §19 提到 50MB 上限）。
  static const int storageBudgetBytes = 50 * 1024 * 1024;

  /// 本项目会写入 SharedPreferences 的键（只统计这些，不碰宿主其它数据）。
  static const List<String> ownKeys = <String>[
    'lin_source_audit',
    'lin_source_blocklist',
    'lin_source_registry',
    'cloud_outbox',
    'lin_source_registry',
    'health_history',
    'member_account_hints',
    'unplayable_declined',
  ];

  Timer? _timer;
  bool _sweeping = false;

  /// 一次清扫。失败不抛（生命周期是旁路，不能影响主流程）。
  /// [budgetBytes] 仅供单测注入小预算（默认 storageBudgetBytes）。
  Future<LinLifecycleReport> sweep({DateTime? now, int? budgetBytes}) async {
    final budget = budgetBytes ?? storageBudgetBytes;
    final report = LinLifecycleReport();
    if (_sweeping) return report;
    _sweeping = true;
    try {
      // ① 候选池：过期直链/超限条目（内存态，可重建）
      try {
        report.candidatesPruned = CandidatePool.instance.prune();
      } catch (e) { debugPrint('[Lifecycle] 候选池清理失败: $e'); }

      // ② 歌曲×源黑名单：到期/长期未更新
      try {
        report.blocksPurged = await LinSourceBlocklist.instance.purgeExpired(now: now);
      } catch (e) { debugPrint('[Lifecycle] 黑名单清理失败: $e'); }

      // ③ 云操作队列：完成项 + 超期永久失败项
      try {
        report.outboxCompacted = await CloudOutbox.instance.compact(now: now);
      } catch (e) { debugPrint('[Lifecycle] outbox 清理失败: $e'); }

      // ④ 自有键体积
      report.ownBytes = await _measureOwnBytes();
      report.ownBytesAfter = report.ownBytes;
      report.overBudget = report.ownBytes > budget;

      // ⑤ 超预算 → 分级压缩（只裁**可重建/可再得**的数据，不碰用户资产 R-5）
      if (report.overBudget) {
        debugPrint('[Lifecycle] ⚠️ 自有存储 ' +
            (report.ownBytes / 1048576).toStringAsFixed(1) + 'MB 超预算 ' +
            (storageBudgetBytes ~/ 1048576).toString() + 'MB，开始压缩');
        await _compact(report, now: now, budget: budget);
        report.ownBytesAfter = await _measureOwnBytes();
        report.overBudget = report.ownBytesAfter > budget;
      }

      debugPrint('[Lifecycle] $report');
      // 审计留痕：清扫属于数据变更，便于排查「为什么某条数据没了」
      if (report.didAnything) {
        unawaited(LinSourceAudit.log(
          LinAuditAction.delete,
          sourceId: 'lifecycle',
          name: '数据生命周期清扫',
          detail: report.toString(),
        ));
      }
      return report;
    } finally {
      _sweeping = false;
    }
  }

  Future<int> _measureOwnBytes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var bytes = 0;
      for (final k in ownKeys.toSet()) {
        // 用 prefs.get() 按实际类型取：对 StringList 键调用 getString 会抛 TypeError，
        // 旧实现正是因此把整段统计吞进 catch —— ownBytes 恒为 0，超预算永远不触发。
        final raw = prefs.get(k);
        if (raw is String) {
          bytes += raw.length;
        } else if (raw is List) {
          for (final s in raw) {
            if (s is String) bytes += s.length;
          }
        }
      }
      return bytes;
    } catch (e) {
      debugPrint('[Lifecycle] 体积统计失败: $e');
      return 0;
    }
  }

  /// [Luolin] T-039 强化：分级压缩。
  ///
  /// **绝不触碰**（用户资产，红线 R-5）：
  ///   · lin_source_registry —— 用户导入的音源，丢了要重新导入；
  ///   · cloud_outbox 的待处理项 —— 那是用户还没落地的操作意图；
  ///   · 任何歌单/收藏数据（不在 ownKeys 里）。
  /// 可裁的只有：审计日志、歌曲×源黑名单、成员归属提示、已完成的 outbox 项。
  Future<void> _compact(LinLifecycleReport report,
      {DateTime? now, required int budget}) async {
    var removed = 0;
    // 级别 1：温和（保留最近的一半）
    try { removed += await LinSourceAudit.trimTo(100); } catch (e) { debugPrint('[Lifecycle] 审计裁剪失败: $e'); }
    try { removed += await LinSourceBlocklist.instance.trimTo(200); } catch (e) { debugPrint('[Lifecycle] 黑名单裁剪失败: $e'); }
    try { removed += await MemberAccountStore.trimTo(200); } catch (e) { debugPrint('[Lifecycle] 归属裁剪失败: $e'); }
    try { removed += await CloudOutbox.instance.compact(now: now); } catch (e) { debugPrint('[Lifecycle] 队列压缩失败: $e'); }
    report.compactLevel = 1;
    report.compactedEntries = removed;
    var bytes = await _measureOwnBytes();
    debugPrint('[Lifecycle] 级别1 后 ' + (bytes / 1024).toStringAsFixed(1) + 'KB（裁 ' + removed.toString() + '）');
    if (bytes <= budget) return;

    // 级别 2：激进（只留最小可排查量）
    var removed2 = 0;
    try { removed2 += await LinSourceAudit.trimTo(20); } catch (e) { debugPrint('[Lifecycle] 审计深裁失败: $e'); }
    try { removed2 += await LinSourceBlocklist.instance.trimTo(50); } catch (e) { debugPrint('[Lifecycle] 黑名单深裁失败: $e'); }
    try { removed2 += await MemberAccountStore.trimTo(50); } catch (e) { debugPrint('[Lifecycle] 归属深裁失败: $e'); }
    report.compactLevel = 2;
    report.compactedEntries = removed + removed2;
    bytes = await _measureOwnBytes();
    debugPrint('[Lifecycle] 级别2 后 ' + (bytes / 1024).toStringAsFixed(1) + 'KB（再裁 ' + removed2.toString() + '）');
    if (bytes > budget) {
      debugPrint('[Lifecycle] ⚠️ 压缩后仍超预算：其余是用户资产（导入源/队列），不自动删');
    }
  }

  /// 启动一次（延迟，避开启动峰值）+ 每日一次。
  void startDaily({Duration initialDelay = const Duration(seconds: 25)}) {
    _timer?.cancel();
    Future<void>.delayed(initialDelay, () => unawaited(sweep()));
    _timer = Timer.periodic(const Duration(days: 1), (_) => unawaited(sweep()));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}