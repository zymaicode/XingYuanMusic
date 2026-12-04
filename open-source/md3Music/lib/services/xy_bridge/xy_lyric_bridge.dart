import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import '../xy_governance/xy_platforms.dart';
import 'xy_playback_bridge.dart';

/// [XY] 歌词桥接层
///
/// ## 落雪歌词协议（lx-music-mobile/src/core/init/userApi/index.ts:116）
///
/// ```ts
/// data: { source, action: 'lyric', info: { type, musicInfo } }
/// ```
///
/// 关键约束（踩坑记录）：
///
/// 1. **`source` 必须与 `musicInfo` 来自同一平台**
///    - `musicInfo` 是该平台搜索返回的原始对象
///    - 用 kg 的 musicInfo 调 kw 的源会返回 `action not support`
///
/// 2. **每个源支持的平台不同**
///    - huanyin 不支持 kg（实测）
///    - 必须按 (源 × 它支持的平台) 逐个试
///
/// 3. **必须先搜索拿到 musicInfo 再取歌词**
///    - 不能只传歌名，源需要完整实体（hash/albumId 等）
///
/// ## 与 md3Music 的接口
///
/// md3Music 需要 LRC 格式（`[mm:ss.xx]歌词`），落雪返回的就是 LRC，直接透传。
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

    final keyword = artist.isEmpty ? name : name + ' ' + artist;
    final normTarget = _normalize(name);

    // 按 (源 × 该源支持的平台) 逐个试
    for (final src in sources) {
      final platforms = bridge.platformsOf(src);
      for (final pf in platforms) {
        try {
          final sr = await rt
              .search(pf, keyword, page: 1, limit: 3)
              .timeout(
                const Duration(seconds: 12),
                onTimeout: () => <String, dynamic>{'ok': false},
              );
          final list = (sr['data']?['list'] as List?) ?? [];
          if (list.isEmpty) continue;

          // 找歌名最匹配的一条（musicInfo 必须来自该平台）
          Map? hit;
          for (final s in list) {
            if (s is! Map) continue;
            if (_normalize((s['name'] ?? '').toString()) == normTarget) {
              hit = s;
              break;
            }
          }
          hit ??= list.first is Map ? list.first as Map : null;
          if (hit == null) continue;

          final r = await rt
              .dispatch(src, {
                'source': pf,
                'action': 'lyric',
                'info': {'type': '128k', 'musicInfo': hit},
              })
              .timeout(
                const Duration(seconds: 12),
                onTimeout: () => <String, dynamic>{'ok': false},
              );

          if (r['ok'] != true) {
            onLog?.call(
              '[XyLyric] ' +
                  src +
                  '/' +
                  pf +
                  ' 失败: ' +
                  (r['error'] ?? '').toString(),
            );
            continue;
          }

          // 落雪返回 { result: { lyric: '...' } }
          final res = r['result'] as Map?;
          var lyric = (res?['lyric'] ?? r['lyric'])?.toString();
          if (lyric == null || lyric.isEmpty || lyric == 'null') {
            onLog?.call('[XyLyric] ' + src + '/' + pf + ' 无歌词');
            continue;
          }

          onLog?.call(
            '[XyLyric] ' +
                src +
                '/' +
                pf +
                ' 命中，' +
                lyric.length.toString() +
                ' 字符',
          );
          return lyric;
        } catch (e) {
          onLog?.call('[XyLyric] ' + src + '/' + pf + ' 异常: ' + e.toString());
        }
      }
    }

    onLog?.call('[XyLyric] 所有源均无歌词');
    return null;
  }

  /// 归一化歌名（去括号、去空白、小写），用于匹配。
  String _normalize(String s) {
    return s
        .toLowerCase()
        .replaceAll(RegExp(r'[（(\[【].*?[)）\]】]'), '')
        .replaceAll(RegExp(r'\s+'), '');
  }
}
