import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import 'xy_playback_bridge.dart';

/// [XY] 歌词桥接层
///
/// ## 落雪歌词协议（core/init/userApi/index.ts:116）
///
/// ```ts
/// data: { source, action: 'lyric', info: { type, musicInfo } }
/// ```
///
/// 返回：
///   { lyric: '...LRC 文本...' }  或  { lyric: null }
///
/// ## 与 md3Music 的接口
///
/// md3Music 需要 LRC 格式（`[mm:ss.xx]歌词`），落雪返回的就是 LRC，
/// 无需转换，直接透传。
///
/// ## 可逆性
/// 删除本文件 + 移除调用点 = 回到纯酷狗歌词。
class XyLyricBridge {
  XyLyricBridge._();
  static final XyLyricBridge instance = XyLyricBridge._();

  /// 给定歌曲，取 LRC 歌词文本。
  ///
  /// 返回 null 表示落雪源拿不到（调用方应回退）。
  Future<String?> fetchLrc({
    required String name,
    required String artist,
    int? durationSec,
    void Function(String)? onLog,
  }) async {
    final bridge = XyPlaybackBridge.instance;
    if (!await bridge.ensureReady()) {
      onLog?.call('[XyLyric] 无可用源');
      return null;
    }

    final rt = LinRuntime.instance;
    final sources = bridge.loadedSources;
    if (sources.isEmpty) {
      onLog?.call('[XyLyric] 未装载任何源');
      return null;
    }

    // 用「歌名 歌手」搜索，拿 musicInfo（歌词接口需要完整实体）
    final keyword = '$name $artist';
    for (final src in sources) {
      try {
        final sr = await rt
            .search('kg', keyword, page: 1, limit: 3)
            .timeout(
              const Duration(seconds: 15),
              onTimeout: () => <String, dynamic>{'ok': false},
            );
        final list = (sr['data']?['list'] as List?) ?? [];
        if (list.isEmpty) continue;

        // 找歌名最匹配的一条
        final normTarget = name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
        Map? hit;
        for (final s in list) {
          if (s is! Map) continue;
          final n = (s['name'] ?? '').toString().toLowerCase().replaceAll(
            RegExp(r'\s+'),
            '',
          );
          if (n == normTarget || n.contains(normTarget)) {
            hit = s;
            break;
          }
        }
        hit ??= list.first is Map ? list.first as Map : null;
        if (hit == null) continue;

        final r = await rt
            .dispatch(src, {
              'source': 'kg',
              'action': 'lyric',
              'info': {'type': '128k', 'musicInfo': hit},
            })
            .timeout(
              const Duration(seconds: 15),
              onTimeout: () => <String, dynamic>{'ok': false},
            );

        if (r['ok'] != true) {
          onLog?.call('[XyLyric] $src 返回失败: ${r['error']}');
          continue;
        }

        // 落雪返回 { result: { lyric: '...' } }
        final res = r['result'] as Map?;
        final lyric = (res?['lyric'] ?? r['lyric'])?.toString();
        if (lyric == null || lyric.isEmpty || lyric == 'null') {
          onLog?.call('[XyLyric] $src 无歌词');
          continue;
        }

        onLog?.call('[XyLyric] $src 命中，${lyric.length} 字符');
        return lyric;
      } catch (e) {
        onLog?.call('[XyLyric] $src 异常: $e');
      }
    }

    return null;
  }
}
