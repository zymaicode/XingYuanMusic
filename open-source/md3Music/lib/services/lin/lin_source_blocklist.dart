// [Luolin] T-062 歌曲×源负反馈（blacklist）。
//
// 解决什么问题：某首歌在某个源上**每次都失败**（版权限制/该曲目该源没有可用直链），
// 但健康度是**按源聚合**的，不会因为单曲失败而降低 —— 于是每次播放都先试它、每次都白等。
// 本表按 (songId, scriptId) 记失败次数，达到阈值后在一段时间内**优先排除**该组合。
//
// 与健康度的区别（重要）：健康度回答「这个源整体行不行」；本表回答「这首歌在这个源行不行」。
// 二者互不覆盖：某源整体健康度很好，仍可能对个别冷门曲目无解。
//
// 兜底：黑名单只影响**候选排序/过滤**，不影响其它源；到期自动失效（默认 7 天），
// 成功一次即清除（源恢复后不该永久背锅）。
// 铁律 10（可逆）：删本文件 + 移除调用即回到「无负反馈」原状。
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LinBlockEntry {
  final String songId;
  final String scriptId;
  final int fails;
  final DateTime updatedAt;
  /// 早于此刻视为不再屏蔽；null 表示尚未达到阈值。
  final DateTime? blockedUntil;
  const LinBlockEntry({
    required this.songId,
    required this.scriptId,
    required this.fails,
    required this.updatedAt,
    this.blockedUntil,
  });

  bool isBlockedAt(DateTime t) => blockedUntil != null && blockedUntil!.isAfter(t);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'song': songId, 'script': scriptId, 'fails': fails,
    'at': updatedAt.millisecondsSinceEpoch,
    if (blockedUntil != null) 'until': blockedUntil!.millisecondsSinceEpoch,
  };

  static LinBlockEntry? fromJson(Map<String, dynamic> j) {
    try {
      return LinBlockEntry(
        songId: j['song'].toString(),
        scriptId: j['script'].toString(),
        fails: (j['fails'] is num) ? (j['fails'] as num).toInt() : 0,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
            (j['at'] is num) ? (j['at'] as num).toInt() : 0),
        blockedUntil: j['until'] is num
            ? DateTime.fromMillisecondsSinceEpoch((j['until'] as num).toInt())
            : null,
      );
    } catch (_) {
      return null;
    }
  }
}

class LinSourceBlocklist {
  LinSourceBlocklist._();
  static final LinSourceBlocklist instance = LinSourceBlocklist._();

  static const String _key = 'lin_source_blocklist';
  /// 连续失败多少次开始屏蔽。
  static const int threshold = 3;
  /// 屏蔽时长（到期后重新给机会，避免源修好了还永久背锅）。
  static const Duration blockTtl = Duration(days: 7);
  /// 条目上限（防止长期使用无限增长）。
  static const int maxEntries = 500;

  final Map<String, LinBlockEntry> _map = <String, LinBlockEntry>{};
  bool _loaded = false;

  static String _keyOf(String songId, String scriptId) => '$songId|$scriptId';

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_key) ?? const <String>[];
      final now = DateTime.now();
      for (final s in raw) {
        try {
          final e = LinBlockEntry.fromJson(jsonDecode(s) as Map<String, dynamic>);
          if (e == null) continue;
          // 加载时顺手清理过期条目（到期就不再屏蔽，也没必要留着占位）
          if (e.blockedUntil != null && !e.blockedUntil!.isAfter(now)) continue;
          _map[_keyOf(e.songId, e.scriptId)] = e;
        } catch (_) {}
      }
      debugPrint('[LinBlock] 载入 ${_map.length} 条');
    } catch (e) {
      debugPrint('[LinBlock] 载入失败(忽略): $e');
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      var list = _map.values.toList();
      if (list.length > maxEntries) {
        list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        list = list.take(maxEntries).toList();
        _map
          ..clear()
          ..addEntries(list.map((e) => MapEntry(_keyOf(e.songId, e.scriptId), e)));
      }
      await prefs.setStringList(
          _key, list.map((e) => jsonEncode(e.toJson())).toList());
    } catch (e) {
      debugPrint('[LinBlock] 持久化失败(忽略): $e');
    }
  }

  /// 记一次失败；达到阈值则进入屏蔽期。
  Future<void> recordFailure(String songId, String scriptId, {DateTime? now}) async {
    if (songId.isEmpty || scriptId.isEmpty) return;
    await load();
    final t = now ?? DateTime.now();
    final k = _keyOf(songId, scriptId);
    final prev = _map[k];
    final fails = (prev?.fails ?? 0) + 1;
    DateTime? until = prev?.blockedUntil;
    if (fails >= threshold && (until == null || !until.isAfter(t))) {
      until = t.add(blockTtl);
      debugPrint('[LinBlock] 屏蔽 $scriptId 对 $songId（连续失败 $fails 次）');
    }
    _map[k] = LinBlockEntry(
      songId: songId, scriptId: scriptId, fails: fails,
      updatedAt: t, blockedUntil: until,
    );
    await _persist();
  }

  /// 成功一次即清除（源恢复后不该继续背锅）。
  Future<void> recordSuccess(String songId, String scriptId) async {
    if (songId.isEmpty || scriptId.isEmpty) return;
    await load();
    final k = _keyOf(songId, scriptId);
    if (_map.remove(k) != null) await _persist();
  }

  /// 当前被屏蔽的源集合（用于过滤候选）。
  Future<Set<String>> blockedScripts(String songId, {DateTime? now}) async {
    if (songId.isEmpty) return const <String>{};
    await load();
    final t = now ?? DateTime.now();
    return _map.values
        .where((e) => e.songId == songId && e.isBlockedAt(t))
        .map((e) => e.scriptId)
        .toSet();
  }

  /// [Luolin] T-039 生命周期：清掉已过屏蔽期/长期未更新的条目，返回清除数。
  Future<int> purgeExpired({DateTime? now}) async {
    await load();
    final t = now ?? DateTime.now();
    final stale = <String>[];
    _map.forEach((k, e) {
      final expired = e.blockedUntil != null && !e.blockedUntil!.isAfter(t);
      // 未达阈值但 30 天没再失败过：也一并清掉（否则噪声条目长期堆积）
      final cold = e.blockedUntil == null &&
          t.difference(e.updatedAt) > const Duration(days: 30);
      if (expired || cold) stale.add(k);
    });
    for (final k in stale) { _map.remove(k); }
    if (stale.isNotEmpty) await _persist();
    return stale.length;
  }

  /// [Luolin] T-039 强化：容量超限时裁到指定条数（保留最近更新的）。返回裁掉多少条。
  Future<int> trimTo(int keep) async {
    await load();
    if (_map.length <= keep) return 0;
    final sorted = _map.entries.toList()
      ..sort((a, b) => b.value.updatedAt.compareTo(a.value.updatedAt));
    _map
      ..clear()
      ..addEntries(sorted.take(keep));
    await _persist();
    final removed = sorted.length - _map.length;
    debugPrint('[LinBlock] 裁剪 ' + removed.toString() + ' 条（保留 ' + keep.toString() + '）');
    return removed;
  }

  @visibleForTesting
  Future<void> debugReset() async {
    _map.clear();
    _loaded = true;
    await _persist();
  }
}