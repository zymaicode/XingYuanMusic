import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/services/xy_event.dart';
import '../musicdl_models.dart';
import 'musicdl_source.dart';
import 'kuwo_crypto.dart';

/// 酷我音乐 Dart 原生源（musicdl KuwoMusicClient 协议移植）。
///
/// 搜索走酷我搜索列表接口；取链走 mobi convert_url2，查询参数用
/// [KuwoCrypto.encryptQuery] 加密。质量按实际返回格式标注（flac / mp3）。
class KuwoSource implements MusicDlSource {
  KuwoSource({Dio? dio})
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

  final Dio _dio;

  @override
  String get sourceId => 'KuwoMusicClient';

  @override
  String get platform => 'kuwo';

  @override
  Future<List<MusicDlTrack>> search(String keyword, {int limit = 10}) async {
    final resp = await _dio.get<dynamic>(
      'http://www.kuwo.cn/search/searchMusicBykeyWord',
      queryParameters: <String, dynamic>{
        'vipver': '1',
        'client': 'kt',
        'ft': 'music',
        'cluster': '0',
        'strategy': '2012',
        'encoding': 'utf8',
        'rformat': 'json',
        'mobi': '1',
        'issubtitle': '1',
        'show_copyright_off': '1',
        'pn': '0',
        'rn': '${limit.clamp(1, 10)}',
        'all': keyword,
      },
      options: Options(headers: <String, dynamic>{'User-Agent': _ua}),
    );
    if (resp.statusCode != 200) return <MusicDlTrack>[];
    final root = _asMap(_decode(resp.data));
    final rows = _asList(root['abslist']);
    final out = <MusicDlTrack>[];
    for (final raw in rows) {
      final item = _asMap(raw);
      final rid = _asString(item['MUSICRID'] ?? item['musicrid']).replaceFirst('MUSIC_', '');
      final title = _asString(item['SONGNAME'] ?? item['name'] ?? item['songName']);
      if (rid.isEmpty || title.isEmpty) continue;
      final cover = _asString(item['hts_MVPIC'] ?? item['albumpic'] ?? item['pic']);
      out.add(
        MusicDlTrack(
          source: sourceId,
          platform: platform,
          identifier: rid,
          title: title,
          artist: _asString(item['ARTIST'] ?? item['artist']),
          album: _asString(item['ALBUM'] ?? item['album']),
          durationSec: _intValue(item['DURATION'] ?? item['duration']),
          coverUrl: cover.isEmpty ? null : _https(cover),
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
    final rid = track.identifier.trim().replaceFirst('MUSIC_', '');
    if (rid.isEmpty) return null;
    for (final fmt in _qualityOrder(quality)) {
      final sw = Stopwatch()..start();
      try {
        final query =
            'user=0&corp=kuwo&source=kwplayer_ar_5.1.0.0_B_jiakong_vh.apk'
            '&p2p=1&type=convert_url2&sig=0&format=$fmt&rid=$rid';
        final enc = KuwoCrypto.encryptQuery(query);
        final resp = await _dio.get<dynamic>(
          'http://mobi.kuwo.cn/mobi.s?f=kuwo&q=$enc',
          options: Options(
            headers: <String, dynamic>{'user-agent': 'okhttp/3.10.0'},
            responseType: ResponseType.plain,
          ),
        );
        if (resp.statusCode != 200) {
          _logFail(quality, fmt, 'http_${resp.statusCode}', sw.elapsedMilliseconds);
          continue;
        }
        final text = resp.data?.toString() ?? '';
        final match = RegExp(r'http[^\s$"]+').firstMatch(text);
        final rawUrl = match?.group(0) ?? '';
        if (rawUrl.isEmpty) {
          _logFail(quality, fmt, 'no_url', sw.elapsedMilliseconds);
          continue;
        }
        final url = _https(rawUrl);
        final actual = fmt == 'flac' || url.toLowerCase().contains('.flac')
            ? 'flac'
            : 'mp3';
        XyEvent.log('musicdl.fetch.attempt', {
          'engine': 'native_dart',
          'src': sourceId,
          'plat': platform,
          'req': quality,
          'rate': fmt,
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
          'rate': fmt,
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'err': e.runtimeType.toString(),
        });
      }
    }
    return null;
  }

  List<String> _qualityOrder(String quality) {
    final q = quality.toLowerCase();
    if (q.isEmpty || q.contains('auto') || q.contains('flac') || q.contains('high') || q.contains('viper')) {
      return const <String>['flac', 'mp3'];
    }
    return const <String>['mp3'];
  }

  void _logFail(String quality, String fmt, String stage, int ms) {
    XyEvent.log('musicdl.fetch.attempt', {
      'engine': 'native_dart',
      'src': sourceId,
      'plat': platform,
      'req': quality,
      'rate': fmt,
      'ok': false,
      'ms': ms,
      'stage': stage,
    });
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

  int _intValue(dynamic value) {
    if (value is num) return value.round();
    final s = _asString(value);
    final m = RegExp(r'\d+').firstMatch(s);
    return m == null ? 0 : int.tryParse(m.group(0)!) ?? 0;
  }
}
