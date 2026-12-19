import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/services/xy_event.dart';
import '../musicdl_models.dart';
import 'musicdl_source.dart';

/// 网易云音乐 Dart 原生源（公开搜索 + enhance player url）。
///
/// 不依赖登录；接口返回的实际码率写入 quality，未虚标。
class NeteaseSource implements MusicDlSource {
  NeteaseSource({Dio? dio})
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
      '(KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36';

  final Dio _dio;

  @override
  String get sourceId => 'NeteaseMusicClient';

  @override
  String get platform => 'netease';

  Map<String, String> get _headers => const <String, String>{
        'User-Agent': _ua,
        'Referer': 'https://music.163.com/',
        'Cookie': 'os=pc; appver=2.9.7',
      };

  @override
  Future<List<MusicDlTrack>> search(String keyword, {int limit = 10}) async {
    final resp = await _dio.get<dynamic>(
      'https://music.163.com/api/search/get',
      queryParameters: <String, dynamic>{
        's': keyword,
        'type': 1,
        'limit': limit.clamp(1, 30),
        'offset': 0,
      },
      options: Options(headers: _headers),
    );
    if (resp.statusCode != 200) return <MusicDlTrack>[];
    final root = _asMap(resp.data);
    final result = _asMap(root['result']);
    final songs = _asList(result['songs']);
    final out = <MusicDlTrack>[];
    for (final raw in songs) {
      final item = _asMap(raw);
      final id = _asString(item['id']);
      final name = _asString(item['name']);
      if (id.isEmpty || name.isEmpty) continue;
      final album = _asMap(item['album']);
      final artists = _asList(item['artists'])
          .map((e) => _asString(_asMap(e)['name']))
          .where((e) => e.isNotEmpty)
          .join(', ');
      out.add(
        MusicDlTrack(
          source: sourceId,
          platform: platform,
          identifier: id,
          title: name,
          artist: artists,
          album: _asString(album['name']).isEmpty ? null : _asString(album['name']),
          durationSec: _durationMs(item['duration']),
          coverUrl: _https(_asString(album['picUrl'])),
          raw: const <String, dynamic>{},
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
    final id = track.identifier.trim();
    if (id.isEmpty) return null;
    final sw = Stopwatch()..start();
    final br = _requestedBr(quality);
    try {
      final resp = await _dio.get<dynamic>(
        'https://music.163.com/api/song/enhance/player/url',
        queryParameters: <String, dynamic>{
          'ids': '[$id]',
          'br': br,
        },
        options: Options(headers: _headers),
      );
      if (resp.statusCode != 200) {
        _logFail(quality, 'http_${resp.statusCode}', sw.elapsedMilliseconds);
        return null;
      }
      final root = _asMap(resp.data);
      final data = _asList(root['data']);
      if (data.isEmpty) {
        _logFail(quality, 'empty_data', sw.elapsedMilliseconds);
        return null;
      }
      final item = _asMap(data.first);
      final rawUrl = _asString(item['url']);
      if (rawUrl.isEmpty) {
        _logFail(quality, 'no_url', sw.elapsedMilliseconds);
        return null;
      }
      final url = _https(rawUrl) ?? rawUrl;
      final actual = _qualityFromResponse(item);
      XyEvent.log('musicdl.fetch.attempt', {
        'engine': 'native_dart',
        'src': sourceId,
        'plat': platform,
        'req': quality,
        'rate': br,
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
          'referer': 'https://music.163.com/',
        },
      );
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

  int _requestedBr(String quality) {
    final q = quality.toLowerCase();
    if (q.isEmpty || q.contains('auto') || q.contains('flac') || q.contains('high') || q.contains('viper')) {
      return 999000;
    }
    if (q.contains('320')) return 320000;
    if (q.contains('128')) return 128000;
    if (q.contains('64')) return 64000;
    return 999000;
  }

  String _qualityFromResponse(Map<String, dynamic> item) {
    final type = _asString(item['type']).toLowerCase();
    if (type.contains('flac') || type.contains('alac') || type.contains('ape')) {
      return 'flac';
    }
    final br = item['br'];
    final value = br is num ? br.round() : int.tryParse(_asString(br)) ?? 0;
    if (value >= 900000) return 'flac';
    if (value >= 300000) return '320k';
    if (value >= 120000) return '128k';
    return 'unknown';
  }

  int _durationMs(dynamic value) {
    final ms = value is num ? value.round() : int.tryParse(_asString(value)) ?? 0;
    return (ms / 1000).round();
  }

  void _logFail(String quality, String stage, int ms) {
    XyEvent.log('musicdl.fetch.attempt', {
      'engine': 'native_dart',
      'src': sourceId,
      'plat': platform,
      'req': quality,
      'ok': false,
      'ms': ms,
      'stage': stage,
    });
  }

  String? _https(String value) {
    final s = value.trim();
    if (s.isEmpty) return null;
    if (s.startsWith('http://')) return 'https://${s.substring(7)}';
    return s;
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    if (value is String && value.isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map) return _asMap(decoded);
      } catch (_) {}
    }
    return <String, dynamic>{};
  }

  List<dynamic> _asList(dynamic value) => value is List ? value : const <dynamic>[];

  String _asString(dynamic value) => value == null ? '' : value.toString().trim();
}
