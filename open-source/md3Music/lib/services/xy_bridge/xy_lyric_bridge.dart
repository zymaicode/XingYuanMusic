import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import '../xy_governance/xy_platforms.dart';
import 'xy_playback_bridge.dart';
import '../lin/luolin_search_service.dart';
import '../lin/luolin_source_service.dart';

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
  /// 取歌词。
  ///
  /// ## 两条路径（2026-12-09 重构）
  ///
  /// **路径 A（快）**：调用方传入 [musicInfo] + [platform] + [scriptId]，
  /// 直接用播放时已拿到的元数据 dispatch，**零搜索**。
  ///
  /// **路径 B（慢，兜底）**：无 musicInfo 时才搜索。
  ///
  /// ## 为什么原来很慢
  ///
  /// 原实现对「每个源 × 每个平台」都 `rt.search()` 一次：
  /// 8 源 × 5 平台 = 最坏 40 次搜索，耗时 3~5 秒，而且搜索结果缺字段
  /// 会触发脚本内部 `Cannot read properties of null`。
  ///
  /// 现在：有 musicInfo 就直连；没有则每个源只试它声明的第一个平台。
  Future<String?> fetchLrc({
    required String name,
    required String artist,
    int? durationSec,
    /// 播放时已拿到的取链元数据（首选走这条路径）。
    Map<String, dynamic>? musicInfo,
    /// musicInfo 所属平台（如 kg/kw/tx/mg）。
    String? platform,
    /// musicInfo 所属源 ID（如 builtin:fish）。
    String? scriptId,
    void Function(String)? onLog,
  }) async {
    final bridge = XyPlaybackBridge.instance;
    if (!await bridge.ensureReady()) {
      onLog?.call('[XyLyric] 无可用源');
      return null;
    }

    final rt = LinRuntime.instance;

    // [XY] ## 关键：落雪源的 lyric 是「被动」action
    //
    // 以 xinghai 为例（脚本原文）：
    //
    // ```js
    // // musicUrl 成功时顺带写缓存：
    // extraCache.set(id, { lyric: result.lyric, cover: result.cover });
    //
    // // lyric action 只读缓存，自己不发请求：
    // const cached = extraCache.get(id);
    // if (action === 'lyric') return cached?.lyric ? {...} : null;
    // ```
    //
    // 所以单独请求 lyric 永远是 null —— 必须**先用同一脚本取链**填充缓存。
    await _primeCacheByResolve(rt, name, artist, onLog);

    // [XY] 优先从 bridge 缓存取（播放时搜索已拿到，零搜索）
    if (scriptId == null || scriptId.isEmpty) {
      final cachedInfo = bridge.musicInfoOf(name, artist);
      if (cachedInfo != null) {
        final cachedLyric = await _dispatchLyric(
          rt,
          cachedInfo.scriptId,
          cachedInfo.platform,
          cachedInfo.musicInfo,
          onLog,
        );
        if (cachedLyric != null) return cachedLyric;
      }
    }

    // ===== 路径 A：有 musicInfo 直连（零搜索）=====
    if (musicInfo != null &&
        musicInfo.isNotEmpty &&
        platform != null &&
        platform.isNotEmpty &&
        scriptId != null &&
        scriptId.isNotEmpty) {
      final r = await _dispatchLyric(rt, scriptId, platform, musicInfo, onLog);
      if (r != null) return r;
      onLog?.call('[XyLyric] 直连失败，回退到搜索路径');
    }

    // ===== 路径 B：搜索兜底 =====
    final sources = bridge.loadedSources;
    if (sources.isEmpty) {
      onLog?.call('[XyLyric] 未装载任何源');
      return null;
    }

    final keyword = artist.isEmpty ? name : name + ' ' + artist;
    final normTarget = _normalize(name);

    for (final src in sources) {
      final platforms = bridge.platformsOf(src);
      if (platforms.isEmpty) continue;
      // [XY] 每个源只试第一个平台：减少搜索次数（原来 8×5=40 次）
      final pf = platforms.first;
      try {
        final sr = await rt
            .search(pf, keyword, page: 1, limit: 3)
            .timeout(
              const Duration(seconds: 12),
              onTimeout: () => <String, dynamic>{'ok': false},
            );
        final list = (sr['data']?['list'] as List?) ?? [];
        if (list.isEmpty) continue;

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

        final lyric = await _dispatchLyric(
          rt,
          src,
          pf,
          Map<String, dynamic>.from(hit),
          onLog,
        );
        if (lyric != null) return lyric;
      } catch (e) {
        onLog?.call('[XyLyric] ' + src + '/' + pf + ' 异常: ' + e.toString());
      }
    }

    onLog?.call('[XyLyric] 所有源均无歌词');
    return null;
  }

  /// 对单个 (源, 平台, musicInfo) 发一次 lyric dispatch。
  /// 返回歌词文本；失败返回 null。
  /// 预热落雪源的内部缓存。
  ///
  /// 落雪脚本的 `lyric` action 只读 `extraCache`（由 musicUrl 写入），
  /// 不会自己发请求。所以取歌词前必须先用同一脚本成功取一次链。
  ///
  /// 这里只取 128k（最低音质，最快），目的是填缓存而非播放。
  Future<void> _primeCacheByResolve(
    LinRuntime rt,
    String name,
    String artist,
    void Function(String)? onLog,
  ) async {
    try {
      final bridge = XyPlaybackBridge.instance;
      final searchRes = await LuolinSearchService.instance.searchAll(
        artist.isEmpty ? name : name + ' ' + artist,
      );
      if (searchRes.isEmpty) return;
      final target = _normalize(name);
      for (final cand in searchRes) {
        if (_normalize(cand.title) != target) continue;
        final tag = cand.sourceTag ?? '';
        final parts = tag.split(':');
        if (parts.length < 3) continue;
        final platform = parts[2];
        final info = cand.linMusicInfo;
        if (info == null || info.isEmpty) continue;
        // 用 LuolinSourceService 取链（它会走脚本的 musicUrl，填充 extraCache）
        final r = await LuolinSourceService.instance.resolve(
          platform: platform,
          musicInfo: info,
          quality: '128k',
        );
        if (r.url != null && r.url!.isNotEmpty) {
          onLog?.call('[XyLyric] 预热缓存成功 ' + r.scriptId + '/' + platform);
          return;
        }
      }
    } catch (e) {
      onLog?.call('[XyLyric] 预热缓存异常: ' + e.toString());
    }
  }

  Future<String?> _dispatchLyric(
    LinRuntime rt,
    String src,
    String pf,
    Map<String, dynamic> musicInfo,
    void Function(String)? onLog,
  ) async {
    try {
      final r = await rt
          .dispatch(src, {
            'source': pf,
            'action': 'lyric',
            'info': {'type': '128k', 'musicInfo': musicInfo},
          })
          .timeout(
            const Duration(seconds: 12),
            onTimeout: () => <String, dynamic>{'ok': false},
          );

      if (r['ok'] != true) {
        onLog?.call(
          '[XyLyric] ' + src + '/' + pf + ' 失败: ' + (r['error'] ?? '').toString(),
        );
        return null;
      }

      final res = r['result'] as Map?;
      final lyric = (res?['lyric'] ?? r['lyric'])?.toString();
      if (lyric == null || lyric.isEmpty || lyric == 'null') {
        onLog?.call('[XyLyric] ' + src + '/' + pf + ' 无歌词');
        return null;
      }

      onLog?.call(
        '[XyLyric] ' + src + '/' + pf + ' 命中，' + lyric.length.toString() + ' 字符',
      );
      return lyric;
    } catch (e) {
      onLog?.call('[XyLyric] ' + src + '/' + pf + ' 异常: ' + e.toString());
      return null;
    }
  }

  /// 归一化歌名（去括号、去空白、小写），用于匹配。
  String _normalize(String s) {
    return s
        .toLowerCase()
        .replaceAll(RegExp(r'[（(\[【].*?[)）\]】]'), '')
        .replaceAll(RegExp(r'\s+'), '');
  }
}
