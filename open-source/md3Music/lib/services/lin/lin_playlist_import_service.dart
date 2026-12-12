// [Luolin] 智能导入解析服务（T-030 / PRD F-021）
// 输入第三方分享文本 → 平台识别 → 抽ID → WebView调落雪songList → 归一曲目。
// 复用 LinRuntime.getPlaylist（桥接见 runtime.html __linSongList）。不改 vendor 源码（铁律8）。
// 铁律10可逆：独立服务，删除即回到原状。

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/services/xy_event.dart';
import '../../data/models/song.dart';
import '../kugou_api/kugou_api_client.dart';
import 'lin_runtime.dart';

/// 归一后的第三方歌单（供导入预览）
class ImportedPlaylist {
  final String platform;
  final String id;
  final String name;
  final String? author;
  final String? coverUrl;
  final int total;
  final List<Song> songs;
  const ImportedPlaylist({
    required this.platform, required this.id, required this.name,
    this.author, this.coverUrl, required this.total, required this.songs,
  });
}

/// 导入候选：一首歌 + 源选择状态
class ImportCandidate {
  final Song song;
  final bool hasKugou;
  String selectedSource;
  ImportCandidate(this.song, this.hasKugou)
      : selectedSource = hasKugou ? 'kugou' : 'lin';
}

class LinPlaylistImportResult {
  final ImportedPlaylist? playlist;
  final String? error;
  const LinPlaylistImportResult.ok(this.playlist) : error = null;
  const LinPlaylistImportResult.fail(this.error) : playlist = null;
  bool get ok => playlist != null;
}

class LinPlaylistImportService {
  LinPlaylistImportService._();
  static final LinPlaylistImportService instance = LinPlaylistImportService._();

  static const _timeout = Duration(seconds: 20);

  static String? detectPlatform(String text) {
    final s = text.toLowerCase();
    if (RegExp(r'y\.qq\.com|i\.y\.qq\.com|qq\.com/.*playlist|/playlist/\d+').hasMatch(s)) return 'tx';
    if (RegExp(r'music\.163\.com|163\.com').hasMatch(s)) return 'wy';
    if (RegExp(r'kuwo\.cn|kwmusic').hasMatch(s)) return 'kw';
    if (RegExp(r'kugou\.com|kugou').hasMatch(s)) return 'kg';
    if (RegExp(r'migu\.cn|migu').hasMatch(s)) return 'mg';
    return null;
  }

  static String? extractUrl(String text) {
    final m = RegExp(r'https?://[^\s\u4e00-\u9fa5，。！？"]+').firstMatch(text);
    return m?.group(0);
  }

  static String? extractId(String platform, String text) {
    final pats = <String, List<RegExp>>{
      'tx': [RegExp(r'/playlist/(\d+)'), RegExp(r'[?&]id=(\d+)')],
      'wy': [RegExp(r'[?&]id=(\d+)'), RegExp(r'/playlist/(\d+)')],
      'kw': [RegExp(r'/playlist(?:_detail)?/(\d+)')],
      'kg': [RegExp(r'[?&]id=(\d+)'), RegExp(r'/(\d+)\.html')],
    };
    for (final re in (pats[platform] ?? const <RegExp>[])) {
      final m = re.firstMatch(text);
      if (m != null) return m.group(1);
    }
    return null;
  }

  Future<LinPlaylistImportResult> parse(String shareText, {List<String> platforms = const ['kg','kw','tx','wy']}) async {
    final platform = detectPlatform(shareText);
    if (platform == null) {
      return const LinPlaylistImportResult.fail('无法识别平台（支持QQ音乐/网易云/酷我/酷狗分享链接）');
    }
    if (!platforms.contains(platform)) return LinPlaylistImportResult.fail('暂不支持 $platform 歌单解析');
    final url = extractUrl(shareText);
    final id = extractId(platform, url ?? shareText);
    if (id == null) return LinPlaylistImportResult.fail('未能从链接抽出 $platform 歌单ID');
    try {
      final res = await LinRuntime.instance.getPlaylist(platform, id).timeout(_timeout);
      if (res['ok'] != true) return LinPlaylistImportResult.fail('解析失败: ${res['error'] ?? '未知错误'}');
      final data = res['data'];
      if (data is! Map) return const LinPlaylistImportResult.fail('返回数据格式异常');
      final rawList = (data['list'] as List?) ?? const [];
      // [XY] v0.1.29：埋点 —— 记录落雪返回的真实结构。
      //
      // ## 为什么需要
      //
      // 用户报「导入 QQ 音乐歌单显示成功，但列表里没有」。实测链路是：
      // `data['info']` 有歌单名（所以判定解析成功）→ `data['list']` 为空
      // → 候选空 → 导入静默返回。日志里完全没有迹象。
      //
      // 这里把 data 的 key 与 list 长度都记下来，下次就能判断是
      // 「落雪返回了空 list」还是「字段名变了（比如 songs 而不是 list）」。
      XyEvent.log('import.parse', {
        'plat': platform,
        'ok': true,
        'keys': (data.keys.map((k) => k.toString()).join(',')).length > 120
            ? '${data.keys.map((k) => k.toString()).join(',').substring(0, 120)}…'
            : data.keys.map((k) => k.toString()).join(','),
        'raw': rawList.length,
        'hasInfo': data['info'] is Map,
      });
      final songs = <Song>[];
      for (final item in rawList) {
        if (item is! Map) continue;
        songs.add(Song(
          id: (item['hash'] ?? item['songmid'] ?? item['id'] ?? '').toString(),
          title: (item['name'] ?? '').toString(),
          artist: (item['singer'] ?? '').toString(),
          album: (item['albumName'] ?? item['album'] ?? '').toString(),
          duration: _parseInterval(item['_interval'] ?? item['interval']),
          isOnline: true,
          artworkUri: item['img']?.toString(),
          sourceTag: 'lin:$platform:$platform',
          linMusicInfo: Map<String, dynamic>.from(item),
        ));
      }
      final info = data['info'];
      final name = (info is Map ? (info['name'] ?? info['title']) : null)?.toString() ?? '导入歌单';
      debugPrint('[LinImport] $platform/$id => $name ${songs.length} 首');
      // [XY] v0.1.29：解析到 0 首就是**失败**，不能返回 ok。
      //
      // 原来不管列表空不空都返回 ok（因为 info 有歌单名），于是 UI 显示
      // 「解析成功」、点导入又静默 return —— 用户看到的就是「成功了但没歌单」。
      if (songs.isEmpty) {
        return LinPlaylistImportResult.fail(
          '解析到 0 首歌曲（该平台歌单可能需要登录，或接口返回结构变化）',
        );
      }
      return LinPlaylistImportResult.ok(ImportedPlaylist(
        platform: platform, id: id, name: name,
        author: info is Map ? info['author']?.toString() : null,
        coverUrl: info is Map ? info['img']?.toString() : null,
        total: songs.length, songs: songs,
      ));
    } catch (e) {
      debugPrint('[LinImport] 解析异常: $e');
      return LinPlaylistImportResult.fail('解析失败: $e');
    }
  }

  /// 逐首探测酷狗有无同源。
  ///
  /// ## v0.1.29：从「串行 + 150ms 延迟」改成「限流并发」
  ///
  /// 原实现是 `for` 循环里 `await search` 再 `Future.delayed(150ms)`：
  /// 50 首的歌单至少要 7.5 秒纯等待，加上每首搜索本身约 250ms，
  /// 实测一次导入让播放请求的 totalMs 涨到 48 秒（日志实证）。
  ///
  /// 现在 4 路并发 + 全程只保留一次性的小间隔，50 首约 4~5 秒。
  /// 并发上限定 4：与候选池抢答一致，再多容易触发源站限流。
  Future<List<ImportCandidate>> probeKugou(List<Song> songs) async {
    if (songs.isEmpty) return const [];
    final api = KugouApiClient();
    final out = List<ImportCandidate?>.filled(songs.length, null);
    final sw = Stopwatch()..start();
    const concurrency = 4;

    Future<void> probeOne(int i) async {
      final song = songs[i];
      var hasKugou = false;
      try {
        final keyword = '${song.title} ${song.artist}'.trim();
        final res =
            await api.search(keyword, page: 1, pagesize: 5).timeout(_timeout);
        final list = res?.songs ?? const [];
        String norm(String s) => s
            .toLowerCase()
            .replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '');
        final tt = norm(song.displayName);
        final ta = norm(song.artist);
        for (final k in list) {
          final kt = norm(k.songName ?? '');
          final ka = norm(k.artistName ?? '');
          final titleClose = kt == tt ||
              (tt.isNotEmpty && kt.contains(tt)) ||
              (kt.isNotEmpty && tt.contains(kt));
          final artistClose =
              ta.isEmpty || ka.isEmpty || ka.contains(ta) || ta.contains(ka);
          if (titleClose && artistClose) {
            hasKugou = true;
            break;
          }
        }
      } catch (e) {
        debugPrint('[LinImport] 酷狗探测失败 ${song.id}: $e');
      }
      out[i] = ImportCandidate(song, hasKugou);
    }

    for (var i = 0; i < songs.length; i += concurrency) {
      final batch = <Future<void>>[];
      for (var j = i; j < i + concurrency && j < songs.length; j++) {
        batch.add(probeOne(j));
      }
      await Future.wait(batch);
    }
    sw.stop();
    final result = out.whereType<ImportCandidate>().toList();
    debugPrint('[LinImport] 酷狗探测 ${result.length} 首，有源 ${result.where((c) => c.hasKugou).length} 首，耗时 ${sw.elapsedMilliseconds}ms');
    XyEvent.log('import.probe', {
      'n': result.length,
      'hit': result.where((c) => c.hasKugou).length,
      'ms': sw.elapsedMilliseconds,
    });
    return result;
  }

  static Duration _parseInterval(dynamic v) {
    if (v is num) return Duration(seconds: v.toInt());
    final m = RegExp(r'^(\d+):(\d+)$').firstMatch(v?.toString() ?? '');
    if (m != null) return Duration(minutes: int.parse(m.group(1)!), seconds: int.parse(m.group(2)!));
    return Duration.zero;
  }
}