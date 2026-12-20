import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/services/xy_event.dart';
import '../musicdl_engine.dart';
import '../musicdl_models.dart';

/// 服务端 musicdl 通用引擎的 HTTP 客户端。
///
/// 协议：
///   POST /search  {"keyword":"...", "sources":[...], "limit":10}
///   POST /resolve {"track": {...}, "quality":"flac"}
class RemoteMusicDlEngine implements MusicDlEngine, MusicDlMetadataResolver {
  RemoteMusicDlEngine({
    required String baseUrl,
    this.token = '',
    Dio? dio,
  })  : _baseUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 8),
                sendTimeout: const Duration(seconds: 8),
                receiveTimeout: const Duration(seconds: 35),
                validateStatus: (_) => true,
              ),
            );

  final String _baseUrl;
  final String token;
  final Dio _dio;

  @override
  String get id => 'remote';

  @override
  bool get isAvailable => _baseUrl.isNotEmpty;

  Map<String, dynamic>? get _headers => token.isEmpty
      ? null
      : <String, dynamic>{'Authorization': 'Bearer $token'};

  @override
  Future<List<String>> sources() async {
    if (!isAvailable) return <String>[];
    try {
      final resp = await _dio.get<dynamic>(
        '$_baseUrl/sources',
        options: Options(headers: _headers),
      );
      if (resp.statusCode != 200) return <String>[];
      final map = _asMap(resp.data);
      final list = map['sources'] ?? map['data'];
      if (list is List) {
        return list.map((e) => e.toString()).toList(growable: false);
      }
    } catch (e) {
      XyEvent.log('musicdl.remote.sources', {
        'ok': false,
        'stage': _errorStage(e),
        'err': e.runtimeType.toString(),
      });
    }
    return <String>[];
  }

  @override
  Future<List<MusicDlTrack>> search(
    String keyword, {
    List<String>? sources,
    int limit = 10,
  }) async {
    if (!isAvailable) return <MusicDlTrack>[];
    final sw = Stopwatch()..start();
    try {
      final resp = await _dio.post<dynamic>(
        '$_baseUrl/search',
        data: <String, dynamic>{
          'keyword': keyword,
          if (sources != null && sources.isNotEmpty) 'sources': sources,
          'limit': limit,
        },
        options: Options(headers: _headers),
      );
      if (resp.statusCode != 200) {
        XyEvent.log('musicdl.remote.search', {
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'stage': 'http_${resp.statusCode}',
          'status': resp.statusCode,
        });
        return <MusicDlTrack>[];
      }
      final map = _asMap(resp.data);
      final list = map['results'] ?? map['data'] ?? <dynamic>[];
      final out = <MusicDlTrack>[];
      if (list is List) {
        for (final item in list) {
          final m = _asMap(item);
          if (m.isNotEmpty) {
            final track = MusicDlTrack.fromJson(m);
            if (track.identifier.isNotEmpty) out.add(track);
          }
        }
      }
      XyEvent.log('musicdl.remote.search', {
        'ok': out.isNotEmpty,
        'n': out.length,
        'ms': sw.elapsedMilliseconds,
      });
      return out;
    } catch (e) {
      XyEvent.log('musicdl.remote.search', {
        'ok': false,
        'stage': _errorStage(e),
        'err': e.runtimeType.toString(),
        'ms': sw.elapsedMilliseconds,
      });
      return <MusicDlTrack>[];
    }
  }

  @override
  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  }) async {
    if (!isAvailable) return null;
    final sw = Stopwatch()..start();
    try {
      final resp = await _dio.post<dynamic>(
        '$_baseUrl/resolve',
        data: <String, dynamic>{
          'track': track.toJson(),
          'quality': quality,
        },
        options: Options(headers: _headers),
      );
      if (resp.statusCode != 200) {
        XyEvent.log('musicdl.remote.resolve', {
          'ok': false,
          'src': track.source,
          'plat': track.platform,
          'ms': sw.elapsedMilliseconds,
          'stage': 'http_${resp.statusCode}',
          'status': resp.statusCode,
        });
        return null;
      }
      final map = _asMap(resp.data);
      final resultMap = _asMap(map['result'] ?? map['data']);
      if (resultMap.isEmpty) {
        XyEvent.log('musicdl.remote.resolve', {
          'ok': false,
          'src': track.source,
          'plat': track.platform,
          'ms': sw.elapsedMilliseconds,
          'stage': 'empty_result',
        });
        return null;
      }
      final result = MusicDlResolveResult.fromJson(resultMap);
      if (result.url.isEmpty) return null;
      XyEvent.log('musicdl.remote.resolve', {
        'ok': true,
        'src': track.source,
        'plat': track.platform,
        'q': quality,
        'gotQ': result.quality,
        'ms': sw.elapsedMilliseconds,
      });
      return result;
    } catch (e) {
      XyEvent.log('musicdl.remote.resolve', {
        'ok': false,
        'src': track.source,
        'plat': track.platform,
        'stage': _errorStage(e),
        'err': e.runtimeType.toString(),
        'ms': sw.elapsedMilliseconds,
      });
      return null;
    }
  }

  /// 一次请求完成服务端搜索、匹配与取链，减少设备到服务端的第二次 RTT。
  @override
  Future<MusicDlResolveResult?> resolveByMetadata({
    required String name,
    required String artist,
    int? durationSec,
    required String quality,
    String songId = '',
  }) async {
    if (!isAvailable) return null;
    final sw = Stopwatch()..start();
    try {
      final resp = await _dio.post<dynamic>(
        '$_baseUrl/resolve_song',
        data: <String, dynamic>{
          'name': name,
          'artist': artist,
          'durationSec': durationSec ?? 0,
          'quality': quality,
        },
        options: Options(headers: _headers),
      );
      if (resp.statusCode != 200) {
        XyEvent.log('musicdl.remote.resolve_song', {
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'stage': 'http_${resp.statusCode}',
        });
        return null;
      }
      final map = _asMap(resp.data);
      final resultMap = _asMap(map['result'] ?? map['data']);
      if (resultMap.isEmpty) {
        XyEvent.log('musicdl.remote.resolve_song', {
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'stage': 'empty_result',
        });
        return null;
      }
      final result = MusicDlResolveResult.fromJson(resultMap);
      if (result.url.isEmpty) return null;
      return result;
    } catch (e) {
      XyEvent.log('musicdl.remote.resolve_song', {
        'ok': false,
        'stage': _errorStage(e),
        'err': e.runtimeType.toString(),
        'ms': sw.elapsedMilliseconds,
      });
      return null;
    }
  }

  @override
  Future<void> dispose() async {}

  static String _errorStage(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status != null) return 'http_$status';
      return error.type.name;
    }
    return 'exception';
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
}
