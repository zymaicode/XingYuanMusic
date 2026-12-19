import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../../../core/services/xy_event.dart';
import '../musicdl_models.dart';
import 'musicdl_source.dart';

/// 酷狗音乐 Dart 原生源（musicdl KugouMusicClient 协议移植）。
///
/// 搜索走 songsearch 公共搜索；取链优先走签名 /v5/url，失败时回落
/// getSongInfo。只返回真实可取链的结果，音质按返回 bitRate 标注。
class KugouSource implements MusicDlSource {
  KugouSource({Dio? dio})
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
      '(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';
  static const String _mobileUa =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1';
  static const String _appId = '3116';
  static const String _clientVer = '11440';
  static const String _signKeySecret = '185672dd44712f60bb1736df5a377e82';
  static const String _signatureSecret = 'LnT6xpN3khm36zse0QzvmgTZ3waWdRSA';

  final Dio _dio;
  final Random _random = Random();

  @override
  String get sourceId => 'KugouMusicClient';

  @override
  String get platform => 'kugou';

  String _deviceMid() {
    final seed = StringBuffer();
    for (var i = 0; i < 32; i++) {
      seed.write(_random.nextInt(16).toRadixString(16));
    }
    return BigInt.parse(md5.convert(utf8.encode(seed.toString())).toString(), radix: 16).toString();
  }

  @override
  Future<List<MusicDlTrack>> search(String keyword, {int limit = 10}) async {
    final resp = await _dio.get<dynamic>(
      'https://songsearch.kugou.com/song_search_v2',
      queryParameters: <String, dynamic>{
        'format': 'json',
        'keyword': keyword,
        'platform': 'WebFilter',
        'page': 1,
        'pagesize': limit.clamp(1, 30),
      },
      options: Options(headers: <String, dynamic>{'User-Agent': _ua}),
    );
    if (resp.statusCode != 200) return <MusicDlTrack>[];
    final root = _asMap(_decode(resp.data));
    final data = _asMap(root['data']);
    final lists = _asList(data['lists']);
    final out = <MusicDlTrack>[];
    for (final raw in lists) {
      final item = _asMap(raw);
      final hash = _asString(item['FileHash'] ?? item['hash']);
      final title = _asString(
        item['SongName'] ?? item['songname'] ?? item['OriSongName'] ?? item['FileName'],
      );
      if (hash.isEmpty || title.isEmpty) continue;
      out.add(
        MusicDlTrack(
          source: sourceId,
          platform: platform,
          identifier: hash,
          title: title,
          artist: _asString(item['SingerName'] ?? item['singername']),
          album: _asString(item['AlbumName'] ?? item['album_name']),
          durationSec: _intValue(item['Duration'] ?? item['duration']),
          coverUrl: _asString(item['Image'] ?? item['cover_url']).isEmpty
              ? null
              : _https(_asString(item['Image'] ?? item['cover_url'])),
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
    final hash = track.identifier.trim().toLowerCase();
    if (hash.isEmpty) return null;
    for (final q in _qualityOrder(quality)) {
      try {
        final result = await _resolveV5(hash, q, quality);
        if (result != null) return result;
      } catch (e) {
        XyEvent.log('musicdl.fetch.attempt', {
          'engine': 'native_dart',
          'src': sourceId,
          'plat': platform,
          'req': quality,
          'rate': q,
          'ok': false,
          'err': e.runtimeType.toString(),
        });
      }
    }
    try {
      return await _resolvePlayInfo(hash, quality);
    } catch (e) {
      XyEvent.log('musicdl.fetch.attempt', {
        'engine': 'native_dart',
        'src': sourceId,
        'plat': platform,
        'req': quality,
        'ok': false,
        'err': e.runtimeType.toString(),
      });
      return null;
    }
  }

  Future<MusicDlResolveResult?> _resolveV5(
    String hash,
    String qualityKey,
    String requestedQuality,
  ) async {
    final sw = Stopwatch()..start();
    final mid = _deviceMid();
    final clienttime = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final params = <String, dynamic>{
      'dfid': '-',
      'mid': mid,
      'uuid': '-',
      'appid': _appId,
      'clientver': _clientVer,
      'clienttime': clienttime,
      'album_id': 0,
      'area_code': 1,
      'hash': hash,
      'ssa_flag': 'is_fromtrack',
      'version': 11436,
      'page_id': 967177915,
      'quality': qualityKey,
      'album_audio_id': 0,
      'behavior': 'play',
      'pid': 411,
      'cmd': 26,
      'pidversion': 3001,
      'IsFreePart': 0,
      'ppage_id': '356753938,823673182,967485191',
      'cdnBackup': 1,
      'kcard': 0,
      'module': '',
    };
    params['key'] = md5
        .convert(utf8.encode(hash + _signKeySecret + _appId + mid + '0'))
        .toString();
    final sortedKeys = params.keys.toList()..sort();
    final signBuffer = StringBuffer();
    for (final k in sortedKeys) {
      signBuffer.write(k);
      signBuffer.write('=');
      signBuffer.write(params[k]);
    }
    params['signature'] = md5
        .convert(utf8.encode(_signatureSecret + signBuffer.toString() + _signatureSecret))
        .toString();
    final resp = await _dio.get<dynamic>(
      'https://gateway.kugou.com/v5/url',
      queryParameters: params,
      options: Options(
        headers: <String, dynamic>{
          'User-Agent':
              'Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi',
          'dfid': '-',
          'clienttime': '$clienttime',
          'mid': mid,
          'kg-rc': '1',
          'kg-thash': '5d816a0',
          'kg-rec': '1',
          'kg-rf': 'B9EDA08A64250DEFFBCADDEE00F8F25F',
          'x-router': 'trackercdn.kugou.com',
        },
      ),
    );
    if (resp.statusCode != 200) {
      _logFail(requestedQuality, qualityKey, 'http_${resp.statusCode}', sw.elapsedMilliseconds);
      return null;
    }
    final root = _asMap(_decode(resp.data));
    final rawUrl = _firstUrl(root['url'] ?? root['backupUrl'] ?? root['backup_url']);
    if (rawUrl.isEmpty) {
      _logFail(requestedQuality, qualityKey, 'no_url', sw.elapsedMilliseconds);
      return null;
    }
    final actual = _qualityFromBitrate(
      root['bitRate'],
      root['fileName']?.toString() ?? root['extName']?.toString() ?? '',
      rawUrl,
    );
    final url = _https(rawUrl);
    XyEvent.log('musicdl.fetch.attempt', {
      'engine': 'native_dart',
      'src': sourceId,
      'plat': platform,
      'req': requestedQuality,
      'rate': qualityKey,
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

  Future<MusicDlResolveResult?> _resolvePlayInfo(
    String hash,
    String requestedQuality,
  ) async {
    final sw = Stopwatch()..start();
    final resp = await _dio.get<dynamic>(
      'https://m.kugou.com/app/i/getSongInfo.php',
      queryParameters: <String, String>{'cmd': 'playInfo', 'hash': hash},
      options: Options(headers: <String, dynamic>{'User-Agent': _mobileUa}),
    );
    if (resp.statusCode != 200) {
      XyEvent.log('musicdl.fetch.attempt', {
        'engine': 'native_dart',
        'src': sourceId,
        'plat': platform,
        'req': requestedQuality,
        'ok': false,
        'stage': 'http_${resp.statusCode}',
        'ms': sw.elapsedMilliseconds,
      });
      return null;
    }
    final root = _asMap(_decode(resp.data));
    final rawUrl = _firstUrl(root['url'] ?? root['play_url']);
    if (rawUrl.isEmpty) {
      XyEvent.log('musicdl.fetch.attempt', {
        'engine': 'native_dart',
        'src': sourceId,
        'plat': platform,
        'req': requestedQuality,
        'ok': false,
        'stage': 'no_url',
        'ms': sw.elapsedMilliseconds,
      });
      return null;
    }
    final actual = _qualityFromBitrate(
      root['bitRate'],
      root['extName']?.toString() ?? '',
      rawUrl,
    );
    final url = _https(rawUrl);
    XyEvent.log('musicdl.fetch.attempt', {
      'engine': 'native_dart',
      'src': sourceId,
      'plat': platform,
      'req': requestedQuality,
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

  List<String> _qualityOrder(String quality) {
    final q = quality.toLowerCase();
    if (q.isEmpty || q.contains('auto') || q.contains('flac') || q.contains('high') || q.contains('viper')) {
      return const <String>['flac', 'high', '320', '128'];
    }
    if (q.contains('320')) return const <String>['320', '128'];
    return const <String>['128'];
  }

  String _firstUrl(dynamic value) {
    if (value is List) {
      for (final v in value) {
        final s = _asString(v);
        if (s.startsWith('http://') || s.startsWith('https://')) return s;
      }
      return '';
    }
    final s = _asString(value);
    return s.startsWith('http://') || s.startsWith('https://') ? s : '';
  }

  String _qualityFromBitrate(dynamic bitrate, String name, String url) {
    final lower = (name + ' ' + url).toLowerCase();
    var bps = 0;
    if (bitrate is num) {
      bps = bitrate.round();
    } else {
      bps = int.tryParse(bitrate?.toString() ?? '') ?? 0;
    }
    if (bps > 0 && bps < 1000) bps *= 1000;
    if (lower.contains('.flac') || bps >= 900000) return 'flac';
    if (bps >= 300000) return '320k';
    if (bps >= 120000) return '128k';
    if (bps >= 60000) return '64k';
    if (lower.contains('.flac')) return 'flac';
    return 'unknown';
  }

  void _logFail(String req, String rate, String stage, int ms) {
    XyEvent.log('musicdl.fetch.attempt', {
      'engine': 'native_dart',
      'src': sourceId,
      'plat': platform,
      'req': req,
      'rate': rate,
      'ok': false,
      'stage': stage,
      'ms': ms,
    });
  }

  int _intValue(dynamic value) {
    if (value is num) return value.round();
    final m = RegExp(r'\d+').firstMatch(value?.toString() ?? '');
    return m == null ? 0 : int.tryParse(m.group(0)!) ?? 0;
  }

  String _https(String value) {
    final s = value.trim();
    if (s.startsWith('http://')) return 'https://${s.substring(7)}';
    return s;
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

  List<dynamic> _asList(dynamic value) => value is List ? value : const <dynamic>[];

  String _asString(dynamic value) => value == null ? '' : value.toString().trim();
}
