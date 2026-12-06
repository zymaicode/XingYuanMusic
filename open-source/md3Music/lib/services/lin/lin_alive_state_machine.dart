// [Luolin] 保活状态机（T-012 / PRD F-004 / TRD §7.1b）
//
// 每条落雪歌曲成员的存活等级：A稳定/B需关注/C已失联/D待确认。
// 输入=取链结果+候选池，输出=等级+迁移事件。
// 红线：任何迁移都**不删除成员、不自动换源**（R-2/R-4/R-5）——状态只驱动UI标注与引导。
// 纯 Dart 逻辑、可单测、可逆（删除本文件+移除调用即回到原状）。

import 'dart:async';

import '../../data/models/song.dart';
import '../../data/repositories/candidate_pool.dart';

enum LinAliveLevel { a, b, c, d }

extension LinAliveLabel on LinAliveLevel {
  String get label => switch (this) {
    LinAliveLevel.a => '稳定',
    LinAliveLevel.b => '需关注',
    LinAliveLevel.c => '已失联',
    LinAliveLevel.d => '待确认',
  };
}

class AliveTransition {
  final String songId;
  final LinAliveLevel? from;
  final LinAliveLevel to;
  final String reason;
  const AliveTransition(this.songId, this.from, this.to, this.reason);
}

class LinAliveStateMachine {
  LinAliveStateMachine._();
  static final LinAliveStateMachine instance = LinAliveStateMachine._();

  final Map<String, LinAliveLevel> _levels = <String, LinAliveLevel>{};
  final Map<String, DateTime> _lastProbeAt = <String, DateTime>{};
  final StreamController<AliveTransition> _events =
      StreamController<AliveTransition>.broadcast();
  Stream<AliveTransition> get events => _events.stream;

  static const _cCoolDown = Duration(minutes: 10);

  LinAliveLevel levelOf(String songId) => _levels[songId] ?? LinAliveLevel.a;

  /// C 级成员的探活冷却：10min 内不重复探测。
  bool canProbe(String songId) {
    if (levelOf(songId) != LinAliveLevel.c) return true;
    final last = _lastProbeAt[songId];
    return last == null || DateTime.now().difference(last) > _cCoolDown;
  }

  void _markProbed(String songId) => _lastProbeAt[songId] = DateTime.now();

  /// 根据一次取链结果 + 候选池，评估并迁移该成员等级。
  /// [resolveOk] 当前源是否取链成功；[candidatePool] 复用全局候选池。
  AliveTransition evaluate(Song song, {required bool resolveOk}) {
    final id = song.id;
    final from = _levels[id];
    final pool = CandidatePool.instance;
    // 候选池同 Recording 的副本数（variant 已被 CandidatePool 隔离）。
    final candidates = pool.candidatesOf(song);
    final verified = candidates.length; // 池内条目均已过入池评分(≥60)
    final strong = candidates.where((c) => c.score >= 80).length;

    LinAliveLevel to;
    String reason;
    if (resolveOk) {
      // 取链成功：候选≥2 → A；否则 B（虽能播但缺冗余）。
      if (verified >= 2) { to = LinAliveLevel.a; reason = '可播且候选$verified'; }
      else { to = LinAliveLevel.b; reason = '可播但候选不足($verified)'; }
    } else {
      // 取链失败：看候选池有无可播实体。
      if (strong >= 1) { to = LinAliveLevel.b; reason = '本源失败但候选池有$strong个强候选'; }
      else if (verified >= 1) { to = LinAliveLevel.d; reason = '仅有$verified个弱候选(60~79)待确认'; }
      else { to = LinAliveLevel.c; reason = '全源无可播实体，灰化保留'; }
      _markProbed(id);
    }

    _levels[id] = to;
    final t = AliveTransition(id, from, to, reason);
    if (!_events.isClosed) _events.add(t);
    return t;
  }

  /// 巡检/用户重试主动恢复：用新的取链结果触发一次评估。
  AliveTransition recheck(Song song, {required bool resolveOk}) =>
      evaluate(song, resolveOk: resolveOk);

  /// 记住用户 L3 绑定（最高置信度）：直接视为 A 稳定。
  void markL3Bound(String songId) {
    final from = _levels[songId];
    _levels[songId] = LinAliveLevel.a;
    if (!_events.isClosed) {
      _events.add(AliveTransition(songId, from, LinAliveLevel.a, 'L3用户绑定'));
    }
  }

  /// 从持久化恢复等级（不发事件、不覆盖探测冷却）。
  void restore(String songId, LinAliveLevel level) { _levels[songId] = level; }

  void remove(String songId) { _levels.remove(songId); _lastProbeAt.remove(songId); }
  void clear() { _levels.clear(); _lastProbeAt.clear(); }
  int get size => _levels.length;

  /// 各等级成员数（供全源面板展示保活分布）。
  Map<LinAliveLevel, int> get levelCounts {
    final out = <LinAliveLevel, int>{};
    for (final lv in _levels.values) out[lv] = (out[lv] ?? 0) + 1;
    return out;
  }
}