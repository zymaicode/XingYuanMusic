import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import '../xy_governance/xy_platforms.dart';
import 'xy_playback_bridge.dart';
import '../lin/luolin_search_service.dart';
import '../lin/luolin_source_service.dart';
import '../../data/models/song.dart';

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
    /// 酷狗音频 hash（= 在线歌曲的 song.id）。
    ///
    /// 传给落雪内置 kg musicSdk 用：它的 `getLyric` 需要 hash 精确检索，
    /// 光有歌名会匹配到翻唱版本。
    String? kgHash,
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
    final primed = await _primeForLyric(name, artist, onLog);
    if (primed != null) {
      // ===== 优先 A：落雪内置 musicSdk（lx-music 原生路径）=====
      //
      // lx 的歌词就是 `musicSdk[platform].getLyric(songInfo)`：
      // 直连平台歌词接口，kg 的 KRC 经 decodeKrc 解码。
      // 这条路不依赖脚本缓存，比脚本的 lyric action 可靠得多。
      final builtin = await _dispatchBuiltinLyric(
        rt,
        primed.platform,
        kgHash: kgHash,
        name: name,
        durationSec: durationSec,
        fallbackInfo: primed.musicInfo,
        onLog: onLog,
      );
      if (builtin != null) return builtin;

      // ===== 次选 B：音源脚本自己的 lyric action =====
      final scriptLyric = await _dispatchLyric(
        rt,
        primed.scriptId,
        primed.platform,
        primed.musicInfo,
        onLog,
      );
      if (scriptLyric != null) return scriptLyric;
    }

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
  /// 为取歌词而做的一次「取链预热」。
  ///
  /// ## 为什么必须预热
  ///
  /// 落雪脚本的 `lyric` action 是**被动**的（以 xinghai.js 为例）：
  ///
  /// ```js
  /// // musicUrl 成功时顺带写缓存
  /// extraCache.set(id, { lyric: result.lyric, cover: result.cover });
  ///
  /// // lyric action 只读缓存，自己不发请求
  /// const cached = extraCache.get(id);
  /// if (action === 'lyric') return cached?.lyric ? {...} : null;
  /// ```
  ///
  /// 所以必须先让**同一个脚本**成功执行一次 musicUrl 填充 extraCache。
  ///
  /// ## 返回同一次 resolve 的完整结果（关键）
  ///
  /// 曾经这里只 `return`（丢弃结果），调用方自己用 `tag.split(':')` 拼 scriptId，
  /// 结果拼成了 `builtin:kg`（平台名当脚本名），dispatch 必然 `handler not loaded`。
  ///
  /// 现在改为返回 [LinResolveResult]，预热与 dispatch 共用同一个 scriptId，
  /// 从结构上消除拼错的可能。
  Future<_LyricPrime?> _primeForLyric(
    String name,
    String artist,
    void Function(String)? onLog,
  ) async {
    try {
      final searchRes = await LuolinSearchService.instance.searchAll(
        artist.isEmpty ? name : name + ' ' + artist,
      );
      if (searchRes.isEmpty) return null;
      final target = _normalize(name);
      // 优先「同名」候选，再退回任意候选
      final ordered = <Song>[];
      for (final c in searchRes) {
        if (_normalize(c.title) == target) ordered.add(c);
      }
      for (final c in searchRes) {
        if (!ordered.contains(c)) ordered.add(c);
      }
      for (final cand in ordered) {
        final tag = cand.sourceTag ?? '';
        final parts = tag.split(':');
        if (parts.length < 3) continue;
        final platform = parts[2];
        final info = cand.linMusicInfo;
        if (info == null || info.isEmpty) continue;
        final r = await LuolinSourceService.instance.resolve(
          platform: platform,
          musicInfo: info,
          quality: '128k',
        );
        if (r.url == null || r.url!.isEmpty) continue;
        onLog?.call(
          '[XyLyric] 预热成功 ' + r.scriptId + '/' + platform,
        );
        return _LyricPrime(
          scriptId: r.scriptId,
          platform: platform,
          musicInfo: Map<String, dynamic>.from(info),
        );
      }
    } catch (e) {
      onLog?.call('[XyLyric] 预热异常: ' + e.toString());
    }
    return null;
  }

  /// 走落雪**内置 musicSdk** 取歌词（lx-music 原生路径）。
  ///
  /// ## 为什么这条路最可靠
  ///
  /// lx 的歌词就是 `musicSdk[platform].getLyric(songInfo)`：
  ///
  /// ```
  /// kg: lyrics.kugou.com/search → /download → decodeKrc(KRC)
  /// kw: mlyric.kuwo.cn
  /// tx: u.y.qq.com
  /// wy: music.163.com
  /// mg: app.c.nf.migu.cn
  /// ```
  ///
  /// 它直连平台歌词接口，**不依赖音源脚本的 extraCache**，
  /// 所以不会出现脚本那种「预热了也返回 null」。
  ///
  /// ## kg 需要 hash
  ///
  /// 光有歌名会匹配到翻唱。`kgHash` 传在线歌曲的 `song.id`（酷狗文件 hash），
  /// 能精确命中同一条音频对应的歌词，这也是「歌词与歌曲统一性」的保证。
  Future<String?> _dispatchBuiltinLyric(
    LinRuntime rt,
    String platform, {
    String? kgHash,
    required String name,
    int? durationSec,
    required Map<String, dynamic> fallbackInfo,
    void Function(String)? onLog,
  }) async {
    try {
      Map<String, dynamic> info;
      if (platform == 'kg' && kgHash != null && kgHash.isNotEmpty) {
        info = <String, dynamic>{
          'hash': kgHash,
          'name': name,
          '_interval': durationSec ?? 0,
          'source': 'kg',
        };
        // 脚本侧可能带了 songmid/audioId 等别名，补齐但不覆盖 hash
        for (final e in fallbackInfo.entries) {
          info.putIfAbsent(e.key, () => e.value);
        }
      } else {
        info = Map<String, dynamic>.from(fallbackInfo);
        info.putIfAbsent('name', () => name);
        if (durationSec != null) info.putIfAbsent('_interval', () => durationSec);
      }

      onLog?.call('[XyLyric] 内置 ' + platform + ' 请求中');
      final res = await rt.getLyric(platform, info);
      if (res['ok'] != true) {
        onLog?.call(
          '[XyLyric] 内置 ' + platform + ' 失败: ' + (res['error'] ?? '').toString(),
        );
        return null;
      }
      final data = res['data'];
      if (data is! Map) {
        onLog?.call('[XyLyric] 内置 ' + platform + ' 返回结构异常');
        return null;
      }
      final lyric = data['lyric']?.toString();
      if (lyric == null || lyric.isEmpty || lyric == 'null') {
        onLog?.call('[XyLyric] 内置 ' + platform + ' 无词');
        return null;
      }
      onLog?.call(
        '[XyLyric] 内置 ' + platform + ' 命中 ' + lyric.length.toString() + ' 字符',
      );
      return lyric;
    } catch (e) {
      onLog?.call('[XyLyric] 内置 ' + platform + ' 异常: ' + e.toString());
      return null;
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

/// 一次歌词预热的结果（scriptId / platform / musicInfo 三者同源）。
class _LyricPrime {
  final String scriptId;
  final String platform;
  final Map<String, dynamic> musicInfo;

  const _LyricPrime({
    required this.scriptId,
    required this.platform,
    required this.musicInfo,
  });
}
