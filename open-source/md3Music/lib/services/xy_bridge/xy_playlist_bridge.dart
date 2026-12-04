import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import '../kugou_api/kugou_models.dart';
import '../xy_governance/xy_platforms.dart';
import 'xy_playback_bridge.dart';
import 'xy_search_bridge.dart';

/// [XY] 歌单桥接层
///
/// ## 能力边界（实测）
///
/// | 能力 | 落雪支持 | 说明 |
/// | --- | --- | --- |
/// | 搜索歌曲 | ✅ | 走 user_api 脚本，已接入 |
/// | 取播放地址 | ✅ | 走 user_api 脚本，已接入 |
/// | 取歌词 | ✅ | 走 user_api 脚本，已接入 |
/// | **解析歌单** | ✅ | 走 bundle 的 getPlaylist |
/// | **搜索歌单** | ✅ | 走 bundle 的 searchPlaylist |
/// | **榜单** | ❌ | bundle 未暴露 getLeaderboard，不可用 |
///
/// 榜单不可用是上游限制，不是我们的遗漏。
///
/// ## 可逆性
/// 删除本文件 + 移除调用点 = 回到纯酷狗歌单。
class XyPlaylistBridge {
  XyPlaylistBridge._();
  static final XyPlaylistBridge instance = XyPlaylistBridge._();

  /// 解析歌单（按平台 + 歌单 id）。
  ///
  /// 返回歌曲列表；null 表示失败。
  Future<List<KugouSongDetail>?> fetchPlaylist(
    String platform,
    String playlistId, {
    void Function(String)? onLog,
  }) async {
    if (!await XyPlaybackBridge.instance.ensureReady()) {
      onLog?.call('[XyPlaylist] 无可用源');
      return null;
    }
    if (!XyPlatforms.isValid(platform)) {
      onLog?.call('[XyPlaylist] 非法平台: ' + platform);
      return null;
    }

    try {
      final r = await LinRuntime.instance
          .getPlaylist(platform, playlistId)
          .timeout(
            const Duration(seconds: 25),
            onTimeout: () => <String, dynamic>{'ok': false, 'error': 'timeout'},
          );
      if (r['ok'] != true) {
        onLog?.call('[XyPlaylist] 失败: ' + (r['error'] ?? 'unknown').toString());
        return null;
      }

      final data = r['data'];
      List? songs;
      if (data is Map) {
        songs = data['list'] as List? ?? data['songs'] as List?;
      } else if (data is List) {
        songs = data;
      }
      if (songs == null || songs.isEmpty) {
        onLog?.call('[XyPlaylist] 无歌曲');
        return null;
      }

      final out = <KugouSongDetail>[];
      for (final s in songs) {
        if (s is! Map) continue;
        final d = XySearchBridge.toSongDetail(s);
        if (d != null) out.add(d);
      }
      onLog?.call(
        '[XyPlaylist] ' + platform + ' 解析 ' + out.length.toString() + ' 首',
      );
      return out.isEmpty ? null : out;
    } catch (e) {
      onLog?.call('[XyPlaylist] 异常: ' + e.toString());
      return null;
    }
  }

  /// 搜索歌单（按关键词）。
  ///
  /// 返回原始结果（结构由各平台决定），调用方自行渲染。
  Future<List<Map<String, dynamic>>?> searchPlaylists(
    String platform,
    String keyword, {
    int page = 1,
    int limit = 20,
    void Function(String)? onLog,
  }) async {
    if (!await XyPlaybackBridge.instance.ensureReady()) return null;
    if (!XyPlatforms.isValid(platform)) return null;

    try {
      final r = await LinRuntime.instance
          .playlistSearch(platform, keyword, page: page, limit: limit)
          .timeout(
            const Duration(seconds: 25),
            onTimeout: () => <String, dynamic>{'ok': false, 'error': 'timeout'},
          );
      if (r['ok'] != true) {
        onLog?.call('[XyPlaylist] 搜索失败: ' + (r['error'] ?? '').toString());
        return null;
      }
      final data = r['data'];
      List? list;
      if (data is Map) list = data['list'] as List?;
      if (data is List) list = data;
      if (list == null) return null;

      final out = <Map<String, dynamic>>[];
      for (final p in list) {
        if (p is Map) out.add(Map<String, dynamic>.from(p));
      }
      onLog?.call('[XyPlaylist] 搜索到 ' + out.length.toString() + ' 个歌单');
      return out;
    } catch (e) {
      onLog?.call('[XyPlaylist] 搜索异常: ' + e.toString());
      return null;
    }
  }
}
