import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import '../kugou_api/kugou_models.dart';
import '../xy_governance/xy_platforms.dart';
import 'xy_playback_bridge.dart';
import 'xy_search_bridge.dart';

/// [XY] 歌单桥接层 —— **当前未启用（能力储备）**
///
/// ## 状态：已实现但未接入
///
/// 本模块**未被任何地方调用**。原因不是遗漏，是架构不兼容。
///
/// ### 为什么不接入
///
/// md3Music 的 `Playlist` 模型字段全部对应**酷狗体系**：
///
/// ```
/// listCreateUserid / listCreateListid / listCreateGid /
/// subscribedListId / totalVer / isPri / sort
/// ```
///
/// 而落雪的 `getPlaylist(platform, id)` 需要**自己平台的歌单 ID**
/// （kw/tx/wy/mg 各自），与酷狗 ID 完全不通用。
///
/// 三条路都不通：
///
/// | 方案 | 问题 |
/// | --- | --- |
/// | 用落雪歌单替换 | 用户收藏全部失效 |
/// | 双体系并存 | UI 要改造（违反零改动） |
/// | 歌名反查 | 匹配率低，且不是用户收藏的那个 |
///
/// ### 保留的意义
///
/// 如果将来要支持「跨平台歌单搜索」（用户主动搜歌单，而非解析自己的收藏），
/// 本模块可以直接用。届时只需在 UI 加一个入口，不需重写。
///
/// ### 能力边界（实测）
///
/// | 能力 | 落雪支持 | 说明 |
/// | --- | --- | --- |
/// | 解析歌单 | ✅ | bundle getPlaylist |
/// | 搜索歌单 | ✅ | bundle searchPlaylist |
/// | 榜单 | ❌ | bundle 未暴露 getLeaderboard |
///
/// ## 可逆性
/// 删除本文件 = 移除未启用代码。无其他文件依赖它（已验证）。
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
