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
