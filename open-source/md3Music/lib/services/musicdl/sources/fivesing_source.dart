import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/services/xy_event.dart';
import '../musicdl_models.dart';
import 'musicdl_source.dart';

/// 5sing Dart 原生源（musicdl FiveSingMusicClient 的协议移植）。
class FiveSingSource implements MusicDlSource {
  FiveSingSource({Dio? dio})
      : _dio = dio ??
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
      '(KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36';
  static const String _referer = 'https://5sing.kugou.com/';

  final Dio _dio;

  @override
  String get sourceId => 'FiveSingMusicClient';

  @override
  String get platform => 'fivesing';

  @override
  Future<List<MusicDlTrack>> search(String keyword, {int limit = 10}) async {
    final resp = await _dio.get<dynamic>(
      'http://search.5sing.kugou.com/home/json',
      queryParameters: <String, dynamic>{
        'keyword': keyword,
        'sort': '1',
        'page': '1',
        'filter': '0',
        'type': '0',
      },
      options: Options(headers: _headers()),
    );
    if (resp.statusCode != 200) return <MusicDlTrack>[];
    final root = _asMap(_decode(resp.data));
    final list = _asList(root['list']);
    final out = <MusicDlTrack>[];
    for (final raw in list) {
      final item = _asMap(raw);
      final songId = _asString(item['songId'] ?? item['id']);
      final type = _asString(item['typeEname'] ?? item['type']);
      final title = _cleanText(_asString(item['songName'] ?? item['title']));
      if (songId.isEmpty || type.isEmpty || title.isEmpty) continue;
      out.add(
        MusicDlTrack(
          source: sourceId,
          platform: platform,
          identifier: songId,
          title: title,
          artist: _cleanText(_asString(item['singer'] ?? item['nickName'])),
          album: null,
          durationSec: 0,
          coverUrl: null,
          raw: <String, dynamic>{
            'songId': songId,
            'typeEname': type,
          },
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
    final raw = track.raw;
    final songId = _asString(raw['songId'] ?? track.identifier);
    final type = _asString(raw['typeEname']);
    if (songId.isEmpty || type.isEmpty) return null;
    final sw = Stopwatch()..start();
    try {
      final resp = await _dio.get<dynamic>(
        'http://mobileapi.5sing.kugou.com/song/getSongUrl',
        queryParameters: <String, String>{'songid': songId, 'songtype': type},
        options: Options(headers: _headers()),
      );
      if (resp.statusCode != 200) {
        XyEvent.log('musicdl.fetch.attempt', {
          'engine': 'native_dart',
          'src': sourceId,
          'plat': platform,
          'req': quality,
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'stage': 'http_${resp.statusCode}',
        });
        return null;
      }
      final body = _asMap(_decode(resp.data));
      final data = _asMap(body['data']);
      for (final q in _qualityOrder(quality)) {
        for (final key in <String>['${q}url', '${q}url_backup']) {
          final url = _asString(data[key]);
          if (!url.startsWith('http://') && !url.startsWith('https://')) {
            continue;
          }
          final ext = _asString(data['${q}ext']);
          final actual = _qualityFor(q, ext, url);
          XyEvent.log('musicdl.fetch.attempt', {
            'engine': 'native_dart',
            'src': sourceId,
            'plat': platform,
            'req': quality,
            'rate': q,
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
          );
        }
      }
      XyEvent.log('musicdl.fetch.attempt', {
        'engine': 'native_dart',
        'src': sourceId,
        'plat': platform,
        'req': quality,
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'stage': 'no_url',
      });
      return null;
    } catch (e) {
      XyEvent.log('musicdl.fetch.attempt', {
        'engine': 'native_dart',
        'src': sourceId,
        'plat': platform,
        'req': quality,
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'err': e.runtimeType.toString(),
      });
      return null;
    }
  }

  List<String> _qualityOrder(String quality) {
    final q = quality.toLowerCase();
    if (q.isEmpty || q.contains('auto') || q.contains('flac') || q.contains('high') || q.contains('viper')) {
      return const <String>['sq', 'hq', 'lq'];
    }
    if (q.contains('320')) return const <String>['hq', 'sq', 'lq'];
    if (q.contains('128')) return const <String>['lq', 'hq'];
    return const <String>['sq', 'hq', 'lq'];
  }

  String _qualityFor(String rate, String ext, String url) {
    if (rate == 'sq' || ext.toLowerCase() == 'flac' || url.toLowerCase().contains('.flac')) {
      return 'flac';
    }
    if (rate == 'hq') return '320k';
    if (rate == 'lq') return '128k';
    return ext.isEmpty ? 'unknown' : ext;
  }

  String _cleanText(String value) {
    return value
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .trim();
  }

  Map<String, String> _headers() => const <String, String>{
        'user-agent': _ua,
        'referer': _referer,
      };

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

  List<dynamic> _asList(dynamic value) => value is List ? value : const <dynamic>[];

  String _asString(dynamic value) => value == null ? '' : value.toString().trim();
}
