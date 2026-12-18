import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../../core/services/xy_event.dart';
import '../musicdl_models.dart';
import 'musicdl_source.dart';

/// 千千音乐 Dart 原生源（musicdl QianqianMusicClient 的协议移植）。
///
/// 第一阶段只做 search + resolve；不复制 musicdl 的 UI / 下载器 / 文件元数据流程。
class QianqianSource implements MusicDlSource {
  QianqianSource({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 8),
                sendTimeout: const Duration(seconds: 8),
                receiveTimeout: const Duration(seconds: 12),
                validateStatus: (_) => true,
              ),
            );

  static const String _appId = '16073360';
  static const String _secret = '0b50b02fd0d73a9c4c8c3a781c30845f';
  static const String _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36';

  final Dio _dio;

  @override
  String get sourceId => 'QianqianMusicClient';

  @override
  String get platform => 'qianqian';

  @override
  Future<List<MusicDlTrack>> search(String keyword, {int limit = 10}) async {
    final params = _signParams(<String, dynamic>{
      'word': keyword,
      'type': '1',
      'pageNo': '1',
      'pageSize': '${limit.clamp(1, 30)}',
      'appid': _appId,
    });
    final resp = await _dio.get<dynamic>(
      'https://music.91q.com/v1/search',
      queryParameters: params,
      options: Options(headers: _headers()),
    );
    if (resp.statusCode != 200) return <MusicDlTrack>[];
    final body = _asMap(_decode(resp.data));
    final data = _asMap(body['data']);
    final rawList = _asList(data['typeTrack'] ?? data['track'] ?? data['tracks']);
    final out = <MusicDlTrack>[];
    for (final raw in rawList) {
      final item = _asMap(raw);
      final id = _asString(item['TSID'] ?? item['tsid'] ?? item['id']);
      if (id.isEmpty) continue;
      final title = _asString(item['title'] ?? item['songName']);
      if (title.isEmpty) continue;
      final artists = _artists(item['artist'] ?? item['singer']);
      out.add(
        MusicDlTrack(
          source: sourceId,
          platform: platform,
          identifier: id,
          title: title,
          artist: artists,
          album: _asString(item['albumTitle'] ?? item['albumName']),
          coverUrl: _asString(item['pic'] ?? item['cover']),
          // 搜索接口没有稳定时长；解析 tracklink 时再补。
          durationSec: 0,
          raw: <String, dynamic>{
            'TSID': id,
            'title': title,
            'lyric': _asString(item['lyric']),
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
    if (track.identifier.isEmpty) return null;
    final rates = _ratesForQuality(quality);
    for (final rate in rates) {
      final sw = Stopwatch()..start();
      try {
        final params = _signParams(<String, dynamic>{
          'TSID': track.identifier,
          'appid': _appId,
          'rate': rate,
        });
        final resp = await _dio.get<dynamic>(
          'https://music.91q.com/v1/song/tracklink',
          queryParameters: params,
          options: Options(headers: _headers()),
        );
        if (resp.statusCode != 200) {
          XyEvent.log('musicdl.fetch.attempt', {
            'engine': 'native_dart',
            'src': sourceId,
            'plat': platform,
            'req': quality,
            'rate': rate,
            'ok': false,
            'ms': sw.elapsedMilliseconds,
            'stage': 'http_${resp.statusCode}',
          });
          continue;
        }
        final body = _asMap(_decode(resp.data));
        final data = _asMap(body['data']);
        var url = _asString(data['path']);
        if (url.isEmpty) {
          final trail = _asMap(data['trail_audio_info']);
          url = _asString(trail['path']);
        }
        if (!url.startsWith('http://') && !url.startsWith('https://')) {
          XyEvent.log('musicdl.fetch.attempt', {
            'engine': 'native_dart',
            'src': sourceId,
            'plat': platform,
            'req': quality,
            'rate': rate,
            'ok': false,
            'ms': sw.elapsedMilliseconds,
            'stage': 'no_url',
          });
          continue;
        }
        final actual = _qualityForRate(rate, url);
        XyEvent.log('musicdl.fetch.attempt', {
          'engine': 'native_dart',
          'src': sourceId,
          'plat': platform,
          'req': quality,
          'rate': rate,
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
      } catch (e) {
        XyEvent.log('musicdl.fetch.attempt', {
          'engine': 'native_dart',
          'src': sourceId,
          'plat': platform,
          'req': quality,
          'rate': rate,
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'err': e.runtimeType.toString(),
        });
      }
    }
    return null;
  }

  Map<String, dynamic> _signParams(Map<String, dynamic> input) {
    final params = Map<String, dynamic>.from(input);
    params['timestamp'] =
        (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final keys = params.keys.toList()..sort();
    final plain = keys.map((k) => '$k=${params[k]}').join('&');
    params['sign'] = md5.convert(utf8.encode('$plain$_secret')).toString();
    return params;
  }

  Map<String, String> _headers() => const <String, String>{
        'accept': '*/*',
        'accept-language': 'zh-CN,zh;q=0.9,en-US;q=0.8,en;q=0.7',
        'referer': 'https://music.91q.com/player',
        'from': 'web',
        'user-agent': _ua,
      };

  List<String> _ratesForQuality(String quality) {
    final q = quality.toLowerCase();
    if (q.contains('flac') || q.contains('high') || q.contains('viper')) {
      return const <String>['3000', '320', '128', '64'];
    }
    if (q.contains('320')) return const <String>['320', '128', '64'];
    if (q.contains('128')) return const <String>['128', '64'];
    return const <String>['3000', '320', '128', '64'];
  }

  String _qualityForRate(String rate, String url) {
    final lower = url.toLowerCase();
    if (rate == '3000' || lower.contains('.flac')) return 'flac';
    if (rate == '320') return '320k';
    if (rate == '128') return '128k';
    return '64k';
  }

  String _artists(dynamic value) {
    if (value is List) {
      final names = <String>[];
      for (final item in value) {
        if (item is Map) {
          final name = _asString(item['name'] ?? item['singerName']);
          if (name.isNotEmpty) names.add(name);
        } else {
          final name = _asString(item);
          if (name.isNotEmpty) names.add(name);
        }
      }
      return names.join(', ');
    }
    return _asString(value);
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
