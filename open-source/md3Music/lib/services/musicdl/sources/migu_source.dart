import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/services/xy_event.dart';
import '../musicdl_models.dart';
import 'musicdl_source.dart';

/// 咪咕音乐 Dart 原生源（musicdl MiguMusicClient 的协议移植）。
///
/// 只做 search + listen-url 取链；响应解密逻辑来自 musicdl 的 MiguMusicClient。
class MiguSource implements MusicDlSource {
  MiguSource({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              sendTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 12),
              validateStatus: (_) => true,
            ),
          );

  static const String _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36';
  static final List<int> _key = utf8.encode('Jk8qzuePiJ1qE3mDYhLQ3T73DtDoAhLP');

  final Dio _dio;

  @override
  String get sourceId => 'MiguMusicClient';

  @override
  String get platform => 'migu';

  @override
  Future<List<MusicDlTrack>> search(String keyword, {int limit = 10}) async {
    final switchJson = jsonEncode(<String, int>{
      'song': 1,
      'album': 0,
      'singer': 0,
      'tagSong': 1,
      'mvSong': 0,
      'bestShow': 1,
    });
    final resp = await _dio.get<dynamic>(
      'https://c.musicapp.migu.cn/v1.0/content/search_all.do',
      queryParameters: <String, dynamic>{
        'text': keyword,
        'pageNo': 1,
        'pageSize': limit.clamp(1, 30),
        'isCopyright': 1,
        'sort': 1,
        'searchSwitch': switchJson,
      },
      options: Options(headers: _headers()),
    );
    if (resp.statusCode != 200) return <MusicDlTrack>[];
    final root = _asMap(resp.data);
    final data = _asMap(root['songResultData']);
    final list = _asList(data['result'] ?? data['results']);
    final out = <MusicDlTrack>[];
    for (final raw in list) {
      final item = _asMap(raw);
      final contentId = _asString(item['contentId']);
      final copyrightId = _asString(item['copyrightId']);
      final name = _asString(item['name'] ?? item['songName']);
      if (contentId.isEmpty || copyrightId.isEmpty || name.isEmpty) continue;
      final singers = _artists(item['singers'] ?? item['singerList']);
      final albums = _albums(item['albums'] ?? item['album']);
      var cover = _asString(item['img1'] ?? item['img2'] ?? item['img3']);
      final imgItems = _asList(item['imgItems']);
      if (cover.isEmpty && imgItems.isNotEmpty) {
        cover = _asString(_asMap(imgItems.last)['img']);
      }
      out.add(
        MusicDlTrack(
          source: sourceId,
          platform: platform,
          identifier: contentId,
          title: name,
          artist: singers,
          album: albums,
          durationSec: _duration(item['duration'] ?? item['durationSec']),
          coverUrl: cover.isEmpty ? null : cover,
          raw: <String, dynamic>{
            'contentId': contentId,
            'copyrightId': copyrightId,
            // [云渡] 参照 musicdl MiguMusicClient：保留搜索返回的 lyricUrl，播放/歌词直接取原平台 LRC。
            'lyricUrl': item['lyricUrl'],
            'rateFormats': item['rateFormats'],
            'newRateFormats': item['newRateFormats'],
            'audioFormats': item['audioFormats'],
          },
        ),
      );
    }
    return out;
  }

  @override
  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  }) async {
    final raw = track.raw;
    final contentId = _asString(raw['contentId'] ?? track.identifier);
    final copyrightId = _asString(raw['copyrightId']);
    if (contentId.isEmpty) return null;

    final formats = _collectFormats(raw);
    final ordered = _orderFormats(formats, quality);
    for (final format in ordered) {
      final formatType = _asString(format['formatType']);
      final resourceType = _asString(format['resourceType']);
      if (formatType.isEmpty || resourceType.isEmpty || formatType == 'Z3D') {
        continue;
      }
      final sw = Stopwatch()..start();
      try {
        final resp = await _dio.get<List<int>>(
          'https://c.musicapp.migu.cn/strategy/listen-url/h5/v2.4',
          queryParameters: <String, dynamic>{
            'contentId': contentId,
            'copyrightId': copyrightId,
            'resourceType': resourceType,
            'netType': '01',
            'toneFlag': formatType,
            'scene': '',
            'lowerQualityContentId': contentId,
          },
          options: Options(
            responseType: ResponseType.bytes,
            headers: _parseHeaders(),
          ),
        );
        if (resp.statusCode != 200) {
          XyEvent.log('musicdl.fetch.attempt', {
            'engine': 'native_dart',
            'src': sourceId,
            'plat': platform,
            'req': quality,
            'fmt': formatType,
            'ok': false,
            'ms': sw.elapsedMilliseconds,
            'stage': 'http_${resp.statusCode}',
          });
          continue;
        }
        final bytes = resp.data;
        if (bytes == null || bytes.isEmpty) continue;
        final body = _decrypt(bytes, resp.headers.value('signature'));
        final data = _asMap(body['data']);
        // [云渡] 参照 musicdl：搜索结果的 duration 为空，实际时长在 listen-url 响应的
        // data.song.duration（秒）；回填给播放器与歌词匹配，避免用 0 选错歌词版本。
        final actualDuration = _durationValue(_asMap(data['song'])['duration']);
        var url = _asString(data['url']);
        if (!url.startsWith('http://') && !url.startsWith('https://')) {
          XyEvent.log('musicdl.fetch.attempt', {
            'engine': 'native_dart',
            'src': sourceId,
            'plat': platform,
            'req': quality,
            'fmt': formatType,
            'ok': false,
            'ms': sw.elapsedMilliseconds,
            'stage': 'no_url',
          });
          continue;
        }
        final actual = _qualityForFormat(formatType, url);
        XyEvent.log('musicdl.fetch.attempt', {
          'engine': 'native_dart',
          'src': sourceId,
          'plat': platform,
          'req': quality,
          'fmt': formatType,
          'got': actual,
          'ok': true,
          'ms': sw.elapsedMilliseconds,
        });
        return MusicDlResolveResult(
          url: url,
          quality: actual,
          source: sourceId,
          platform: platform,
          headers: <String, dynamic>{'user-agent': _ua},
          durationSec: actualDuration > 0 ? actualDuration : null,
        );
      } catch (e) {
        XyEvent.log('musicdl.fetch.attempt', {
          'engine': 'native_dart',
          'src': sourceId,
          'plat': platform,
          'req': quality,
          'fmt': formatType,
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'err': e.runtimeType.toString(),
        });
      }
    }
    return null;
  }

  List<Map<String, dynamic>> _collectFormats(Map<String, dynamic> raw) {
    final out = <Map<String, dynamic>>[];
    for (final key in const ['rateFormats', 'newRateFormats', 'audioFormats']) {
      for (final item in _asList(raw[key])) {
        final m = _asMap(item);
        if (m.isNotEmpty) out.add(m);
      }
    }
    return out;
  }

  List<Map<String, dynamic>> _orderFormats(
    List<Map<String, dynamic>> formats,
    String quality,
  ) {
    final q = quality.toLowerCase();
    List<String> wanted;
    if (q.isEmpty ||
        q.contains('auto') ||
        q.contains('flac') ||
        q.contains('high') ||
        q.contains('viper')) {
      wanted = const ['SQ', 'ZQ', 'ZQ24', 'ZQ32', 'HQ', 'PQ', 'LQ'];
    } else if (q.contains('320')) {
      wanted = const ['HQ', 'SQ', 'PQ', 'LQ'];
    } else if (q.contains('128')) {
      wanted = const ['PQ', 'LQ', 'HQ'];
    } else {
      wanted = const ['LQ', 'PQ', 'HQ', 'SQ'];
    }
    final sorted = <Map<String, dynamic>>[];
    for (final type in wanted) {
      for (final f in formats) {
        if (_asString(f['formatType']).toUpperCase() == type) {
          sorted.add(f);
        }
      }
    }
    // 未识别的格式追加在末尾，避免丢掉新格式。
    for (final f in formats) {
      if (!sorted.contains(f)) sorted.add(f);
    }
    return sorted;
  }

  Map<String, dynamic> _decrypt(List<int> bytes, String? signature) {
    final raw = Uint8List.fromList(bytes);
    final magic =
        raw.length >= 3 && raw[0] == 0xAB && raw[1] == 0xCD && raw[2] == 0x01;
    if (!magic && signature != '1') {
      return _asMap(jsonDecode(utf8.decode(raw)));
    }
    if (raw.length < 4) return <String, dynamic>{};
    final seed = raw[3];
    final plain = Uint8List(raw.length - 4);
    for (var i = 0; i < plain.length; i++) {
      plain[i] = (raw[i + 4] + seed - _key[i % _key.length]) & 0xFF;
    }
    return _asMap(jsonDecode(utf8.decode(plain)));
  }

  Map<String, String> _headers() => const <String, String>{
    'User-Agent': _ua,
    'Accept': 'application/json, text/plain, */*',
    'Origin': 'https://h5.nf.migu.cn',
    'Referer': 'https://h5.nf.migu.cn/',
    'ua': 'Android_migu',
    'version': '6.8.8',
    'channel': '014021I',
    'subchannel': '014021I',
  };

  Map<String, String> _parseHeaders() => <String, String>{
    ..._headers(),
    'Content-Type': 'application/json;charset=UTF-8',
    'birth': 'h5page',
    'signature': '1',
  };

  String _artists(dynamic value) {
    final list = _asList(value);
    final names = <String>[];
    for (final item in list) {
      final m = _asMap(item);
      final name = _asString(m['name'] ?? m['singerName']);
      if (name.isNotEmpty) names.add(name);
    }
    return names.join(', ');
  }

  String? _albums(dynamic value) {
    final list = _asList(value);
    final names = <String>[];
    for (final item in list) {
      final m = _asMap(item);
      final name = _asString(m['name'] ?? m['albumName']);
      if (name.isNotEmpty) names.add(name);
    }
    return names.isEmpty ? null : names.join(', ');
  }

  int _durationValue(dynamic value) {
    if (value is num) return value.round();
    if (value is String) {
      final n = double.tryParse(value.trim());
      if (n != null) return n.round();
    }
    return 0;
  }

  int _duration(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) {
      final s = value.trim();
      if (s.contains(':')) {
        final parts = s.split(':').map((e) => int.tryParse(e) ?? 0).toList();
        if (parts.length == 2) return parts[0] * 60 + parts[1];
        if (parts.length == 3)
          return parts[0] * 3600 + parts[1] * 60 + parts[2];
      }
      return int.tryParse(s) ?? 0;
    }
    return 0;
  }

  String _qualityForFormat(String formatType, String url) {
    final f = formatType.toUpperCase();
    if (f == 'SQ' || f == 'ZQ' || f == 'ZQ24' || f == 'ZQ32') return 'flac';
    if (f == 'HQ') return '320k';
    if (f == 'PQ') return '128k';
    if (f == 'LQ') return '64k';
    return url.toLowerCase().contains('.flac') ? 'flac' : '128k';
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    return const <String, dynamic>{};
  }

  List<dynamic> _asList(dynamic value) {
    return value is List ? value : const <dynamic>[];
  }

  String _asString(dynamic value) {
    if (value == null) return '';
    return value.toString().trim();
  }
}
