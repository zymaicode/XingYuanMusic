// [Luolin] 智能导入解析服务（T-030 / PRD F-021）
// 输入第三方分享文本 → 平台识别 → 抽ID → WebView调落雪songList → 归一曲目。
// 复用 LinRuntime.getPlaylist（桥接见 runtime.html __linSongList）。不改 vendor 源码（铁律8）。
// 铁律10可逆：独立服务，删除即回到原状。

import 'dart:async';

import 'package:flutter/foundation.dart';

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

  Future<List<ImportCandidate>> probeKugou(List<Song> songs) async {
    final out = <ImportCandidate>[];
    final api = KugouApiClient();
    for (final song in songs) {
      var hasKugou = false;
      try {
        final keyword = '${song.title} ${song.artist}'.trim();
        final res = await api.search(keyword, page: 1, pagesize: 5).timeout(_timeout);
        final list = res?.songs ?? const [];
        String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[\s\p{P}\p{S}]', unicode: true), '');
        final tt = norm(song.displayName);
        final ta = norm(song.artist);
        for (final k in list) {
          final kt = norm(k.songName ?? '');
          final ka = norm(k.artistName ?? '');
          final titleClose = kt == tt || (tt.isNotEmpty && kt.contains(tt)) || (kt.isNotEmpty && tt.contains(kt));
          final artistClose = ta.isEmpty || ka.isEmpty || ka.contains(ta) || ta.contains(ka);
          if (titleClose && artistClose) { hasKugou = true; break; }
        }
      } catch (e) {
        debugPrint('[LinImport] 酷狗探测失败 ${song.id}: $e');
      }
      out.add(ImportCandidate(song, hasKugou));
      await Future.delayed(const Duration(milliseconds: 150));
    }
    debugPrint('[LinImport] 酷狗探测 ${out.length} 首，有源 ${out.where((c) => c.hasKugou).length} 首');
    return out;
  }

  static Duration _parseInterval(dynamic v) {
    if (v is num) return Duration(seconds: v.toInt());
    final m = RegExp(r'^(\d+):(\d+)$').firstMatch(v?.toString() ?? '');
    if (m != null) return Duration(minutes: int.parse(m.group(1)!), seconds: int.parse(m.group(2)!));
    return Duration.zero;
  }
}