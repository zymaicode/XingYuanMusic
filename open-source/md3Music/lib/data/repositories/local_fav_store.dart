import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// [XY] v0.1.22：通用的「本地收藏 ID 集合」。
///
/// 用于专辑收藏这类**属于星缘自己的用户数据**。v0.1.21 把酷狗侧的写接口置空后，
/// 这些动作会彻底失效；它们不该失效 —— 只是不该写到酷狗去。
///
/// 键按 `类型 + 账号` 隔离：`xy_local_fav_<kind>_<account>`，与歌单/收藏同口径。
class LocalFavStore {
  LocalFavStore._();
  static final LocalFavStore instance = LocalFavStore._();

  /// 由宿主注入当前账号（与 LocalPlaylistRepository 同源口径）。
  static String Function() accountResolver = () => 'local:guest';

  static String _key(String kind) => 'xy_local_fav_${kind}_${accountResolver()}';

  Future<Set<String>> ids(String kind) async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_key(kind)) ?? const <String>[]).toSet();
  }

  Future<bool> contains(String kind, String id) async {
    if (id.isEmpty) return false;
    return (await ids(kind)).contains(id);
  }

  // ─────────────────────────────────────────────────────────────
  // [XY] v0.1.54：详情快照（同 LocalFollowRepository 的理由）
  //
  // 「我的收藏 → 专辑」页要展示专辑名与封面，裸 id 渲染不出来。
  // id 集合仍是唯一真值，快照只是展示缓存，可缺失。
  // ─────────────────────────────────────────────────────────────

  static String _detailKey(String kind) =>
      'xy_local_fav_${kind}_details_${accountResolver()}';

  Future<void> saveDetail(
    String kind,
    String id,
    Map<String, Object?> detail,
  ) async {
    if (id.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final raw =
        prefs.getStringList(_detailKey(kind)) ?? const <String>[];
    final byId = <String, String>{};
    for (final s in raw) {
      try {
        final m = jsonDecode(s) as Map<String, dynamic>;
        final k = (m['id'] ?? '').toString();
        if (k.isNotEmpty) byId[k] = s;
      } catch (_) {}
    }
    byId[id] = jsonEncode({'id': id, ...detail});
    await prefs.setStringList(_detailKey(kind), byId.values.toList());
  }

  Future<List<Map<String, dynamic>>> details(String kind) async {
    final prefs = await SharedPreferences.getInstance();
    final ids = await this.ids(kind);
    if (ids.isEmpty) return const [];
    final raw =
        prefs.getStringList(_detailKey(kind)) ?? const <String>[];
    final out = <Map<String, dynamic>>[];
    for (final s in raw) {
      try {
        final m = jsonDecode(s) as Map<String, dynamic>;
        if (ids.contains((m['id'] ?? '').toString())) out.add(m);
      } catch (_) {}
    }
    final known = out.map((e) => (e['id'] ?? '').toString()).toSet();
    for (final id in ids) {
      if (!known.contains(id)) {
        out.add({'id': id, 'name': '', 'cover': '', 'missing': true});
      }
    }
    return out;
  }

  Future<void> clearDetail(String kind, String id) async {
    if (id.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final raw =
        prefs.getStringList(_detailKey(kind)) ?? const <String>[];
    final kept = <String>[];
    for (final s in raw) {
      try {
        final m = jsonDecode(s) as Map<String, dynamic>;
        if ((m['id'] ?? '').toString() == id) continue;
      } catch (_) {}
      kept.add(s);
    }
    await prefs.setStringList(_detailKey(kind), kept);
  }

  /// 切换收藏状态，返回切换后是否已收藏。
  Future<bool> toggle(String kind, String id) async {
    if (id.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    final set = await ids(kind);
    final nowOn = !set.contains(id);
    if (nowOn) {
      set.add(id);
    } else {
      set.remove(id);
    }
    await prefs.setStringList(_key(kind), set.toList());
    return nowOn;
  }
}
