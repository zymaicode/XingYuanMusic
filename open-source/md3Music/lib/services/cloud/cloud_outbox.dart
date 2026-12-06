// [Luolin] T-015 云操作队列（local-first outbox）—— 存储与队列语义。
//
// 队列语义（TRD §7.4）：
//   · **折叠**：同 (account,listId,songId) 的待处理 add/remove 互相抵消（净效果为零就都不发）；
//   · **账号隔离**：只消费当前账号的 op，避免把 A 的操作写到 B 的歌单（TRD §18.2-4）；
//   · **退避/刹车**：策略见 CloudOutboxPolicy（1s/5s/30s/5m/30m，上限 6 次，403 永久失败）；
//   · 完成即出队（保留 failed_permanent 供 UI 提示，最多保留 30 天）。
//
// 存储：SharedPreferences 单键 JSON 列表，上限 200 条（超限丢最旧的 done/failed）。
// 铁律 10（可逆）：删本文件 + 移除 enqueue/runner 调用即回到「失败即丢」原状。
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_outbox_policy.dart';

class CloudOutbox {
  CloudOutbox._();
  static final CloudOutbox instance = CloudOutbox._();

  static const String _key = 'cloud_outbox';
  static const int maxEntries = 200;

  List<CloudOp> _ops = <CloudOp>[];
  bool _loaded = false;

  /// AUTH/RISK 触发的全局暂停（账号态问题解决前不消费）。
  bool paused = false;

  /// 只读快照（调试/UI 用）。
  List<CloudOp> get ops => List.unmodifiable(_ops);

  Future<void> load() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_key) ?? const <String>[];
      final list = <CloudOp>[];
      for (final s in raw) {
        try {
          final op = CloudOp.fromJson(jsonDecode(s) as Map<String, dynamic>);
          if (op != null) list.add(op);
        } catch (_) {}
      }
      _ops = _prune(list);
      _loaded = true;
      debugPrint('[Outbox] 载入 ${_ops.length} 条');
    } catch (e) {
      debugPrint('[Outbox] 载入失败(忽略): $e');
      _loaded = true;
    }
  }

  List<CloudOp> _prune(List<CloudOp> list) {
    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    final kept = list.where((o) {
      if (o.status == CloudOpStatus.done) return false; // 完成即出队
      if (o.status == CloudOpStatus.failedPermanent && o.createdAt.isBefore(cutoff)) {
        return false;
      }
      return true;
    }).toList();
    if (kept.length > maxEntries) return kept.sublist(kept.length - maxEntries);
    return kept;
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, _ops.map((o) => jsonEncode(o.toJson())).toList());
    } catch (e) {
      debugPrint('[Outbox] 持久化失败(忽略): $e');
    }
  }

  /// 入队（含折叠）。返回 true 表示队列发生了变化。
  Future<bool> enqueue({
    required String accountId,
    required CloudOpKind kind,
    required String listId,
    required String songId,
    String? payload,
    List<String> fileIds = const <String>[],
    DateTime? now,
  }) async {
    await load();
    final t = now ?? DateTime.now();
    bool sameKey(CloudOp o) =>
        o.accountId == accountId && o.listId == listId && o.songId == songId;
    // 只对「尚未生效」的 op 折叠（pending 才算未生效）
    final pendingIdx = _ops.indexWhere(
        (o) => sameKey(o) && o.status == CloudOpStatus.pending);
    if (pendingIdx >= 0) {
      final existing = _ops[pendingIdx];
      if (existing.kind == kind) {
        // 同向重复：已在队列，不再叠加（幂等）
        debugPrint('[Outbox] 已在队列，忽略重复: \${kind.name} \$songId');
        return false;
      }
      // 反向：净效果为零，双双撤销
      _ops.removeAt(pendingIdx);
      await _persist();
      debugPrint('[Outbox] 折叠抵消: \${existing.kind.name} + \${kind.name} \$songId');
      return true;
    }
    final op = CloudOp(
      id: '\${t.microsecondsSinceEpoch}_\${_ops.length}',
      accountId: accountId,
      kind: kind,
      listId: listId,
      songId: songId,
      payload: payload,
      fileIds: fileIds,
      createdAt: t,
      nextAttemptAt: t,
    );
    _ops = _prune(<CloudOp>[..._ops, op]);
    await _persist();
    debugPrint('[Outbox] 入队 \${kind.label} \$songId (共 \${_ops.length})');
    return true;
  }

  /// 当前账号下「到点了、可尝试」的操作。
  Future<List<CloudOp>> due({required String accountId, DateTime? now}) async {
    await load();
    if (paused) return const <CloudOp>[];
    final t = now ?? DateTime.now();
    return _ops
        .where((o) =>
            o.accountId == accountId &&
            o.status == CloudOpStatus.pending &&
            !o.nextAttemptAt.isAfter(t))
        .toList();
  }

  Future<int> pendingCount({required String accountId}) async {
    await load();
    return _ops
        .where((o) => o.accountId == accountId && o.status == CloudOpStatus.pending)
        .length;
  }

  Future<int> failedCount({required String accountId}) async {
    await load();
    return _ops
        .where((o) => o.accountId == accountId && o.status == CloudOpStatus.failedPermanent)
        .length;
  }

  Future<void> markSuccess(String id) async {
    await load();
    _ops.removeWhere((o) => o.id == id);
    await _persist();
  }

  /// 记一次失败：按策略安排下次重试或标记永久失败。
  Future<void> markFailure(
    String id, {
    int? httpStatus,
    String? failKind,
    String? error,
    DateTime? now,
  }) async {
    await load();
    final t = now ?? DateTime.now();
    final idx = _ops.indexWhere((o) => o.id == id);
    if (idx < 0) return;
    final op = _ops[idx];
    final attempts = op.attempts + 1;
    final permanent = CloudOutboxPolicy.isPermanent(
        httpStatus: httpStatus, failKind: failKind);
    if (CloudOutboxPolicy.shouldPauseQueue(httpStatus: httpStatus, failKind: failKind)) {
      paused = true;
      debugPrint('[Outbox] 账号态异常，暂停队列');
    }
    final next = permanent ? null : CloudOutboxPolicy.nextAttemptAfter(attempts, t);
    _ops[idx] = op.copyWith(
      attempts: attempts,
      status: next == null ? CloudOpStatus.failedPermanent : CloudOpStatus.pending,
      nextAttemptAt: next ?? op.nextAttemptAt,
      lastError: error ?? op.lastError,
    );
    await _persist();
    final nextLabel = next == null ? '永久失败' : '下次 \$next';
    debugPrint('[Outbox] 第 \$attempts 次失败 \${op.kind.label} \${op.songId} -> \$nextLabel');
  }

  /// 用户手动重试：把所有 failed_permanent 且属于该账号的操作重置为 pending。
  Future<int> retryAllFailed({required String accountId, DateTime? now}) async {
    await load();
    final t = now ?? DateTime.now();
    var n = 0;
    for (var i = 0; i < _ops.length; i++) {
      final o = _ops[i];
      if (o.accountId != accountId || o.status != CloudOpStatus.failedPermanent) continue;
      _ops[i] = o.copyWith(
          attempts: 0, status: CloudOpStatus.pending, nextAttemptAt: t, lastError: '');
      n++;
    }
    if (n > 0) {
      paused = false;
      await _persist();
    }
    return n;
  }

  /// [Luolin] T-039 生命周期：清掉完成项与超过保留期的永久失败项，返回清除数。
  Future<int> compact({DateTime? now}) async {
    await load();
    final t = now ?? DateTime.now();
    final before = _ops.length;
    _ops = _prune(_ops);
    // _prune 已按 30 天清永久失败；这里再兜底一次完成项
    _ops.removeWhere((o) => o.status == CloudOpStatus.done);
    final removed = before - _ops.length;
    if (removed > 0) await _persist();
    if (t.isBefore(DateTime(2000))) { /* 保留参数语义，便于测试注入 */ }
    return removed;
  }

  @visibleForTesting
  Future<void> debugReset() async {
    _ops = <CloudOp>[];
    _loaded = true;
    paused = false;
    await _persist();
  }
}