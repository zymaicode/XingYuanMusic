import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/models/song.dart';
import '../../core/config/remote_config.dart';
import 'lin_runtime.dart';
import 'luolin_source_service.dart';
import '../../data/repositories/candidate_pool.dart';

/// [Luolin] 双源并列搜索（决策 R35 / PRD §4.1 / TRD §23）。
///
/// 职责：把「落雪音源池」的搜索结果转成 [Song]，供搜索页**并列**追加到酷狗结果之后。
///
/// 三条红线：
///  - **不去重、不合并**：同一首歌两源都有 → 两条都保留（方案 A，这是 Feature 不是 Bug）
///  - **不伪装来源**：每条必须带 `sourceTag`，UI 如实标注（R-3/R-5）
///  - **不替用户决定**：这里只提供候选，点哪条由用户决定（R-4）
///
/// 铁律 10（可逆性）：删除本文件 + 撤销 search_page 的一处调用即回到原状。
class LuolinSearchService {
  LuolinSearchService._();
  static final LuolinSearchService instance = LuolinSearchService._();

  /// 落雪源可参与搜索的平台（与 musicSdk 的 search 能力对齐）。
  /// 注意：用户导入的落雪脚本**只提供取链**，不提供搜索 —— 因此这里只用内置搜索能力。
  static const List<String> _platforms = ['kg', 'kw', 'tx', 'mg'];

  /// 单平台搜索预算。
  ///
  /// 为什么是 6s 而不是 1.5s：首次搜索要冷启动 WebView + 载入 304KB bundle
  /// + 依赖打桩（真机实测冷启动 ~1.5s），1.5s 预算会导致**首次搜索必定超时**。
  /// 关键点是**不阻塞酷狗首屏**（并发 + 晚到追加），因此预算可以放宽。
  /// [XY] v0.1.35：可远程调（超时太长会拖慢取链前的搜索阶段）。
  static Duration get _budget =>
      RemoteConfig.instance.getDuration('fetch.searchBudgetMs');

  /// 结果上限（与酷狗首屏对齐，避免列表过长）。
  static int get _limit => RemoteConfig.instance.getInt('fetch.searchLimit');

  /// 最近一次搜索诊断（不做持久化，仅日志/面板用）。
  final Map<String, String> lastErrors = <String, String>{};
  final Map<String, int> lastLatencyMs = <String, int>{};

  /// 并发搜索多个落雪平台，合并成一条 Song 列表（保持平台顺序，稳定可预测）。
  ///
  /// 返回空列表表示：落雪源关闭 / 无可用平台 / 全部失败 —— **不影响酷狗结果**。
  Future<List<Song>> searchAll(String keyword) async {
    lastErrors.clear();
    lastLatencyMs.clear();

    if (!LuolinSourceService.instance.enabled) {
      debugPrint('[LinSearch] 落雪源已关闭，跳过并列搜索');
      return const <Song>[];
    }
    if (keyword.trim().isEmpty) return const <Song>[];

    final sw = Stopwatch()..start();
    final futures = <Future<List<Song>>>[];
    for (final platform in _platforms) {
      futures.add(_searchOne(platform, keyword));
    }

    // 各平台独立失败互不影响（Future.wait 关闭 eagerError，收集全部结果）
    final chunks = await Future.wait(futures, eagerError: false);
    final out = <Song>[];
    for (final c in chunks) {
      out.addAll(c);
    }
    debugPrint('[LinSearch] "$keyword" => ${out.length} 条，耗时 ${sw.elapsedMilliseconds}ms'
        '（各平台: ${lastLatencyMs.entries.map((e) => "${e.key}=${e.value}ms").join(", ")}）');
    // [Luolin] T-094 候选池接入：把同 Recording 的多平台副本归入池（只建池，不切换，R-2）。
    // 一首作 base，其余同身份+同 variant 的作为候选；跨 variant(Live/翻唱) 不会混入。
    if (out.length > 1) {
      final pool = CandidatePool.instance;
      // 只在前 20 条内两两归池（O(n²) 但纯内存、n≤20），同身份+同variant才入池。
      final head = out.length > 20 ? out.sublist(0, 20) : out;
      for (var i = 0; i < head.length; i++) {
        for (var j = i + 1; j < head.length; j++) { pool.add(head[i], head[j]); }
      }
    }
    return out;
  }

  /// [Luolin] T-056「全源搜索」的真实语义：**只重试上次搜索失败的平台**，
  /// 与新结果合并去重后返回。用户看到「少了两个平台」时给它一次机会。
  /// 为什么不是「强制绕过限速」：搜索链路本就不走脚本冷却门控，那样做是假动作。
  Future<List<Song>> retryFailed(String keyword) async {
    if (!LuolinSourceService.instance.enabled) return const <Song>[];
    final failed = lastErrors.keys.toList();
    if (failed.isEmpty) return const <Song>[];
    debugPrint('[LinSearch] 重试失败平台: ${failed.join(',')}');
    final chunks = await Future.wait(
        failed.map((p) => _searchOne(p, keyword)), eagerError: false);
    final out = <Song>[];
    for (final c in chunks) { out.addAll(c); }
    return out;
  }

  Future<List<Song>> _searchOne(String platform, String keyword) async {
    final sw = Stopwatch()..start();
    try {
      final res = await LinRuntime.instance
          .search(platform, keyword, page: 1, limit: _limit)
          .timeout(_budget);
      lastLatencyMs[platform] = sw.elapsedMilliseconds;

      if (res['ok'] != true) {
        lastErrors[platform] = res['error']?.toString() ?? '未知错误';
        debugPrint('[LinSearch] $platform 失败: ${lastErrors[platform]}');
        return const <Song>[];
      }
      final data = res['data'];
      final list = (data is Map) ? data['list'] : (res['list']);
      if (list is! List) return const <Song>[];

      final songs = <Song>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final s = _toSong(Map<String, dynamic>.from(raw), platform);
        if (s != null) songs.add(s);
      }
      return songs;
    } on TimeoutException {
      lastLatencyMs[platform] = sw.elapsedMilliseconds;
      lastErrors[platform] = '超时（${_budget.inMilliseconds}ms）';
      debugPrint('[LinSearch] $platform 超时');
      return const <Song>[];
    } catch (e) {
      lastLatencyMs[platform] = sw.elapsedMilliseconds;
      lastErrors[platform] = e.toString();
      debugPrint('[LinSearch] $platform 异常: $e');
      return const <Song>[];
    }
  }

  /// musicSdk 搜索结果 → Song。
  ///
  /// musicSdk 各平台字段已归一（`name` / `singer` / `albumName` / `interval` / `_interval`
  /// / `hash` / `songmid` / `albumAudioId` / `types`），可直接映射。
  static Song? _toSong(Map<String, dynamic> raw, String platform) {
    final name = (raw['name'] ?? '').toString().trim();
    if (name.isEmpty) return null;

    final id = (raw['hash'] ?? raw['songmid'] ?? '').toString();
    if (id.isEmpty) return null;

    final interval = raw['_interval'];
    final seconds = interval is num ? interval.toInt() : 0;

    return Song(
      id: id,
      title: name,
      artist: (raw['singer'] ?? '').toString(),
      album: (raw['albumName'] ?? '').toString(),
      duration: Duration(seconds: seconds),
      isOnline: true,
      albumId: raw['albumId']?.toString(),
      albumAudioId: raw['albumAudioId']?.toString(),
      artworkUri: raw['img']?.toString(),
      // 关键：标记来源，供 UI 如实标注 + 播放时按该源取链
      sourceTag: 'lin:$platform:$platform',
      // 取链元数据：musicSdk 归一结构含 hash/songmid/albumAudioId/types/_types，
      // 脚本按逐音质 hash 取链。原样存入，禁止从 Song 展示字段反推（R-2/R-3）。
      linMusicInfo: Map<String, dynamic>.from(raw),
    );
  }

  /// [Luolin] 歌单搜索结果（落雪 songList.search 归一）。
  static List<Map<String, dynamic>> parsePlaylists(Map<String, dynamic> res) {
    final data = res['data'];
    if (res['ok'] != true || data is! Map) return const [];
    final list = data['list'];
    if (list is! List) return const [];
    return list.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
  }

  /// [Luolin] 并发搜各平台歌单，返回归一化 map 列表（带 source 字段）。
  Future<List<Map<String, dynamic>>> searchPlaylists(String keyword) async {
    if (!LuolinSourceService.instance.enabled || keyword.trim().isEmpty)
      return const [];
    final sw = Stopwatch()..start();
    final futures = _platforms.map((p) async {
      try {
        final res = await LinRuntime.instance.searchPlaylists(p, keyword)
            .timeout(_budget);
        return parsePlaylists(res);
      } catch (_) {
        return <Map<String, dynamic>>[];
      }
    });
    final chunks = await Future.wait(futures);
    final out = <Map<String, dynamic>>[];
    for (final c in chunks) { out.addAll(c); }
    debugPrint('[LinSearch] 歌单 "$keyword" => ${out.length} 条，耗时 ${sw.elapsedMilliseconds}ms');
    return out;
  }
}
