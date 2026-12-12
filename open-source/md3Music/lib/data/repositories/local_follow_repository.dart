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
