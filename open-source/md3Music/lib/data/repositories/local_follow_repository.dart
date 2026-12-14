import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// [XY] v0.1.22：关注歌手的**本地存储**。
///
/// ## 为什么新建
///
/// v0.1.21 把 `followArtist` / `unfollowArtist` 置空了（不再往酷狗写），
/// 于是「关注」这个动作彻底失效 —— 点了没反应。但关注歌手属于**星缘自己的用户数据**，
/// 不能因为断了云端就丢掉这个能力，所以在本机存一份。
///
/// ## 口径
///
/// 键带账号（`kg:<uid>` / `local:guest`），换账号看到各自的关注列表 ——
/// 与歌单、收藏的隔离口径一致。
class LocalFollowRepository {
  LocalFollowRepository._();
  static final LocalFollowRepository instance = LocalFollowRepository._();

  static String _key(String account) => 'xy_followed_artists_$account';

  /// 由宿主注入当前账号（与 LocalPlaylistRepository 同源口径）。
  static String Function() accountResolver = () => 'local:guest';

  static String get _account => accountResolver();

  Future<Set<String>> followedIds() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_key(_account)) ?? const <String>[]).toSet();
  }

  // ─────────────────────────────────────────────────────────────
  // [XY] v0.1.54：详情快照
  //
  // ## 为什么需要（这就是「收藏歌手后我的收藏页看不到」的根因之一）
  //
  // 上面只存了 artistId。而「我的收藏 → 歌手」页要展示**名字和头像**，
  // 拿一堆裸 id 根本渲染不出来。
  //
  // 所以关注时把展示所需的字段一起存下来。读取时直接用快照，零网络请求。
  //
  // ## 与 id 集合的关系
  //
  // **id 集合仍是唯一真值**（`followedIds` 判断是否关注）。快照只是「展示缓存」，
  // 可缺失：老数据只有 id 时，页面用「未知歌手」占位，不崩、不丢。
  // ─────────────────────────────────────────────────────────────

  static String _detailKey(String account) => 'xy_followed_artist_details_$account';

  /// 保存/更新一个歌手的展示快照（id 为准，快照可覆盖）。
  Future<void> saveDetail(String artistId, Map<String, Object?> detail) async {
    if (artistId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_detailKey(_account)) ?? const <String>[];
    final byId = <String, String>{};
    for (final s in raw) {
      try {
        final m = jsonDecode(s) as Map<String, dynamic>;
        final id = (m['id'] ?? '').toString();
        if (id.isNotEmpty) byId[id] = s;
      } catch (_) {}
    }
    byId[artistId] = jsonEncode({'id': artistId, ...detail});
    await prefs.setStringList(_detailKey(_account), byId.values.toList());
  }

  /// 读取所有歌手的展示快照（按当前账号）。
  ///
  /// 只返回**仍在关注列表里**的条目 —— 取消关注后快照可能残留，
  /// 用 id 集合过滤保证「收藏页 == 真正关注的」。
  Future<List<Map<String, dynamic>>> details() async {
    final prefs = await SharedPreferences.getInstance();
    final ids = await followedIds();
    if (ids.isEmpty) return const [];
    final raw = prefs.getStringList(_detailKey(_account)) ?? const <String>[];
    final out = <Map<String, dynamic>>[];
    for (final s in raw) {
      try {
        final m = jsonDecode(s) as Map<String, dynamic>;
        if (ids.contains((m['id'] ?? '').toString())) out.add(m);
      } catch (_) {}
    }
    // 有 id 但没快照的（老数据）补一条占位，保证数量与 id 集合一致
    final known = out.map((e) => (e['id'] ?? '').toString()).toSet();
    for (final id in ids) {
      if (!known.contains(id)) {
        out.add({'id': id, 'name': '', 'avatar': '', 'missing': true});
      }
    }
    return out;
  }

  /// 取消关注时连带清掉快照。
  Future<void> clearDetail(String artistId) async {
    if (artistId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_detailKey(_account)) ?? const <String>[];
    final kept = <String>[];
    for (final s in raw) {
      try {
        final m = jsonDecode(s) as Map<String, dynamic>;
        if ((m['id'] ?? '').toString() == artistId) continue;
      } catch (_) {}
      kept.add(s);
    }
    await prefs.setStringList(_detailKey(_account), kept);
  }

  Future<bool> isFollowing(String artistId) async {
    if (artistId.isEmpty) return false;
    return (await followedIds()).contains(artistId);
  }

  /// 切换关注状态，返回切换后的状态。
  Future<bool> toggle(String artistId) async {
    if (artistId.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    final ids = await followedIds();
    final nowFollowing = !ids.contains(artistId);
    if (nowFollowing) {
      ids.add(artistId);
    } else {
      ids.remove(artistId);
    }
    await prefs.setStringList(_key(_account), ids.toList());
    return nowFollowing;
  }
}
