import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import '../../../core/services/xy_event.dart';
import '../musicdl_models.dart';
import 'musicdl_source.dart';

/// QQ 音乐 Dart 原生源（musicdl QQMusicClient 协议移植）。
///
/// 搜索走 QQ musicu 搜索接口；取链走公开的 vkeys 解析接口，
/// 并按返回 kbps / 文件后缀标注真实音质。
class QQSource implements MusicDlSource {
  QQSource({Dio? dio})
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
      '(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';
  static const String _searchModule =
      'music.search.SearchCgiService.DoSearchForQQMusicMobile';

  final Dio _dio;
  final Random _random = Random();
  int _searchCounter = 0;

  @override
  String get sourceId => 'QQMusicClient';

  @override
  String get platform => 'qq';

  Map<String, String> get _headers => const <String, String>{
    'User-Agent': _ua,
    'Referer': 'https://y.qq.com/',
    'Origin': 'https://y.qq.com/',
  };

  String _randomSearchId() {
    final a = (_random.nextInt(20) + 1) * 18014398509481984;
    final b = _random.nextInt(4194304) * 4294967296;
    final now = DateTime.now().millisecondsSinceEpoch % (24 * 60 * 60 * 1000);
    _searchCounter++;
    return (a + b + now + _searchCounter).toString();
  }

  @override
  Future<List<MusicDlTrack>> search(String keyword, {int limit = 10}) async {
    try {
      final out = await _searchOnce(keyword, limit: limit);
      if (out.isNotEmpty) return out;
    } catch (_) {}
    // [XY] v0.5.1：QQ musicu 搜索常返回 module code 2001（空结果）。
    // 回退到 QQ 智能框公开搜索接口，至少返回带 songmid 的候选供取链。
    final fallback = await _searchSmartbox(keyword, limit: limit);
    if (fallback.isNotEmpty) return fallback;
    try {
      return await _searchOnce(keyword, limit: limit);
    } catch (_) {
      return <MusicDlTrack>[];
    }
  }

  Future<List<MusicDlTrack>> _searchSmartbox(
    String keyword, {
    required int limit,
  }) async {
    final sw = Stopwatch()..start();
    try {
      final resp = await _dio.get<dynamic>(
        'https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg',
        queryParameters: <String, dynamic>{'key': keyword, 'format': 'json'},
        options: Options(headers: _headers),
      );
      if (resp.statusCode != 200) {
        XyEvent.log('musicdl.qq.fallback', <String, dynamic>{
          'ok': false,
          'stage': 'http_${resp.statusCode}',
          'ms': sw.elapsedMilliseconds,
        });
        return <MusicDlTrack>[];
      }
      final root = _asMap(_decode(resp.data));
      final data = _asMap(root['data']);
      final song = _asMap(data['song']);
      final items = _asList(song['itemlist']);
      final out = <MusicDlTrack>[];
      final seen = <String>{};
      for (final raw in items) {
        final item = _asMap(raw);
        final mid = _asString(item['mid'] ?? item['id']);
        final title = _asString(item['name'] ?? item['title']);
        if (mid.isEmpty || title.isEmpty || !seen.add(mid)) continue;
        out.add(
          MusicDlTrack(
            source: sourceId,
            platform: platform,
            identifier: mid,
            title: title,
            artist: _artists(item['singer'] ?? item['singerName']),
            album: null,
            durationSec: 0,
            coverUrl: null,
            raw: const <String, dynamic>{'provider': 'qq_smartbox'},
          ),
        );
        if (out.length >= limit) break;
      }
      XyEvent.log('musicdl.qq.fallback', <String, dynamic>{
        'ok': out.isNotEmpty,
        'n': out.length,
        'ms': sw.elapsedMilliseconds,
      });
      return out;
    } catch (e) {
      XyEvent.log('musicdl.qq.fallback', <String, dynamic>{
        'ok': false,
        'err': e.runtimeType.toString(),
        'ms': sw.elapsedMilliseconds,
      });
      return <MusicDlTrack>[];
    }
  }

  Future<List<MusicDlTrack>> _searchOnce(
    String keyword, {
    required int limit,
  }) async {
    final payload = <String, dynamic>{
      'comm': <String, dynamic>{
        'cv': 13020508,
        'v': 13020508,
        'QIMEI36': '6c9d3cd110abca9b16311cee10001e717614',
        'ct': '11',
        'tmeAppID': 'qqmusic',
        'format': 'json',
        'inCharset': 'utf-8',
        'outCharset': 'utf-8',
        'uid': '3931641530',
      },
      _searchModule: <String, dynamic>{
        'module': 'music.search.SearchCgiService',
        'method': 'DoSearchForQQMusicMobile',
        'param': <String, dynamic>{
          'searchid': _randomSearchId(),
          'query': keyword,
          'search_type': 0,
          'num_per_page': limit.clamp(1, 30),
          'page_num': 1,
          'highlight': 1,
          'grp': 1,
        },
      },
    };
    final resp = await _dio.post<dynamic>(
      'https://u.y.qq.com/cgi-bin/musicu.fcg',
      data: jsonEncode(payload),
      options: Options(
        headers: _headers,
        contentType: 'application/json; charset=utf-8',
      ),
    );
    if (resp.statusCode != 200) return <MusicDlTrack>[];
    final root = _asMap(_decode(resp.data));
    final module = _asMap(root[_searchModule]);
    final data = _asMap(module['data']);
    final body = _asMap(data['body']);
    final items = _asList(body['item_song'] ?? body['song'] ?? body['list']);
    final out = <MusicDlTrack>[];
    for (final raw in items) {
      final item = _asMap(raw);
      final mid = _asString(item['mid'] ?? item['songmid']);
      final title = _asString(
        item['name'] ?? item['title'] ?? item['songname'],
      );
      if (mid.isEmpty || title.isEmpty) continue;
      final album = _asMap(item['album']);
      final coverMid = _asString(album['mid'] ?? item['albummid']);
      out.add(
        MusicDlTrack(
          source: sourceId,
          platform: platform,
          identifier: mid,
          title: title,
          artist: _artists(item['singer'] ?? item['singerlist']),
          album: _asString(
            album['name'] ?? album['title'] ?? item['albumname'],
          ),
          durationSec: _intValue(item['interval'] ?? item['duration']),
          coverUrl: coverMid.isEmpty
              ? null
              : 'https://y.gtimg.cn/music/photo_new/T002R300x300M000$coverMid.jpg',
          raw: const <String, dynamic>{},
        ),
      );
      if (out.length >= limit) break;
    }
    return out;
  }

  @override
  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  }) async {
    final mid = track.identifier.trim();
    if (mid.isEmpty) return null;
    for (final q in _qualityOrder(quality)) {
      final sw = Stopwatch()..start();
      try {
        final resp = await _dio.get<dynamic>(
          'https://api.vkeys.cn/music/tencent/song/link',
          queryParameters: <String, dynamic>{'mid': mid, 'quality': q},
          options: Options(headers: <String, dynamic>{'User-Agent': _ua}),
        );
        if (resp.statusCode != 200) {
          _logFail(
            quality,
            q,
            'http_${resp.statusCode}',
            sw.elapsedMilliseconds,
          );
          continue;
        }
        final root = _asMap(_decode(resp.data));
        final code = root['code'];
        if (code != null && code.toString() != '0') {
          _logFail(quality, q, 'api_$code', sw.elapsedMilliseconds);
          continue;
        }
        final data = _asMap(root['data']);
        final rawUrl = _asString(data['url']);
        if (!rawUrl.startsWith('http://') && !rawUrl.startsWith('https://')) {
          _logFail(quality, q, 'no_url', sw.elapsedMilliseconds);
          continue;
        }
        final url = _https(rawUrl);
        final actual = _qualityFromKbps(data['kbps'], url);
        XyEvent.log('musicdl.fetch.attempt', {
          'engine': 'native_dart',
          'src': sourceId,
          'plat': platform,
          'req': quality,
          'rate': 'vkeys_$q',
          'got': actual,
          'ok': true,
          'ms': sw.elapsedMilliseconds,
        });
        return MusicDlResolveResult(
          url: url,
          quality: actual,
          source: sourceId,
          platform: platform,
          headers: <String, dynamic>{
            'user-agent': _ua,
            'referer': 'https://y.qq.com/',
          },
        );
      } catch (e) {
        XyEvent.log('musicdl.fetch.attempt', {
          'engine': 'native_dart',
          'src': sourceId,
          'plat': platform,
          'req': quality,
          'rate': 'vkeys_$q',
          'ok': false,
          'err': e.runtimeType.toString(),
        });
      }
    }
    return null;
  }

  List<int> _qualityOrder(String quality) {
    final q = quality.toLowerCase();
    if (q.isEmpty ||
        q.contains('auto') ||
        q.contains('flac') ||
        q.contains('high') ||
        q.contains('viper')) {
      return const <int>[10, 8, 4];
    }
    if (q.contains('320')) return const <int>[8, 4];
    if (q.contains('128')) return const <int>[4, 8];
    return const <int>[10, 8, 4];
  }

  String _artists(dynamic value) {
    if (value is List) {
      final names = <String>[];
      for (final raw in value) {
        if (raw is Map) {
          final name = _asString(raw['name'] ?? raw['title']);
          if (name.isNotEmpty) names.add(name);
        } else {
          final name = _asString(raw);
          if (name.isNotEmpty) names.add(name);
        }
      }
      return names.join(', ');
    }
    return _asString(value);
  }

  String _qualityFromKbps(dynamic value, String url) {
    final lower = url.toLowerCase();
    final raw = value?.toString().toLowerCase() ?? '';
    final m = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(raw);
    final kbps = m == null ? 0.0 : double.tryParse(m.group(1)!) ?? 0;
    if (lower.contains('.flac') || kbps >= 1000) return 'flac';
    if (kbps >= 300) return '320k';
    if (kbps >= 120) return '128k';
    if (kbps >= 60) return '64k';
    return 'unknown';
  }

  void _logFail(String req, int rate, String stage, int ms) {
    XyEvent.log('musicdl.fetch.attempt', {
      'engine': 'native_dart',
      'src': sourceId,
      'plat': platform,
      'req': req,
      'rate': 'vkeys_$rate',
      'ok': false,
      'stage': stage,
      'ms': ms,
    });
  }

  String _https(String value) {
    final s = value.trim();
    if (s.startsWith('http://')) return 'https://${s.substring(7)}';
    return s;
  }

  int _intValue(dynamic value) {
    if (value is num) return value.round();
    final m = RegExp(r'\d+').firstMatch(value?.toString() ?? '');
    return m == null ? 0 : int.tryParse(m.group(0)!) ?? 0;
  }

  dynamic _decode(dynamic data) {
    if (data is String && data.isNotEmpty) {
      try {
        return jsonDecode(data);
      } catch (_) {
        return data;
      }
    }
    return data;
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    return <String, dynamic>{};
  }

  List<dynamic> _asList(dynamic value) =>
      value is List ? value : const <dynamic>[];

  String _asString(dynamic value) =>
      value == null ? '' : value.toString().trim();
}
