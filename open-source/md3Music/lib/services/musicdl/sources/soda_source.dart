import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/services/xy_event.dart';
import '../musicdl_models.dart';
import 'musicdl_source.dart';

/// 汽水音乐 Dart 原生源。
///
/// 匿名搜索走联想接口 /luna/sug，取候选 track id 后用 H5 详情接口
/// /luna/h5/track_v2（device_platform=web）补全元数据并取实际音频档位。
/// 只返回整曲可播的结果；试听片段不冒充整曲，交由桥接层继续匹配其他源。
class SodaSource implements MusicDlSource {
  SodaSource({Dio? dio})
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

  static const String _pcUa = 'LunaPC/3.7.0(official)';
  static const String _webUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36';

  static const int _detailCacheMax = 64;
  static const Duration _detailCacheTtl = Duration(minutes: 8);

  final Dio _dio;
  final Map<String, _CachedSodaDetail> _detailCache =
      <String, _CachedSodaDetail>{};

  @override
  String get sourceId => 'SodaMusicClient';

  @override
  String get platform => 'soda';

  @override
  Future<List<MusicDlTrack>> search(String keyword, {int limit = 10}) async {
    final q = keyword.trim();
    if (q.isEmpty || limit <= 0) return <MusicDlTrack>[];
    try {
      final resp = await _dio.get<dynamic>(
        'https://api.qishui.com/luna/sug',
        queryParameters: <String, dynamic>{
          'aid': '386088',
          'app_name': 'luna_pc',
          'region': 'cn',
          'geo_region': 'cn',
          'os_region': 'cn',
          'device_platform': 'windows',
          'device_type': 'Windows',
          'version_name': '3.7.0',
          'version_code': '3.7.0',
          'channel': 'official',
          'q': q,
          'sug_scene': 'search_sug',
          'sug_search_id': '',
        },
        options: Options(
          headers: <String, dynamic>{
            'User-Agent': _pcUa,
            'Accept': 'application/json',
            'X-Luna-Is-Local-User': '0',
          },
        ),
      );
      if (resp.statusCode != 200) return <MusicDlTrack>[];
      final root = _asMap(_decode(resp.data));
      final ids = <String>[];
      final seen = <String>{};
      for (final raw in _asList(root['sugs'])) {
        final sug = _asMap(raw);
        if (_asString(sug['content_type']) != 'track') continue;
        final entity = _asMap(sug['entity']);
        final track = _asMap(entity['track']);
        final id = _asString(track['id']);
        if (id.isEmpty || !seen.add(id)) continue;
        ids.add(id);
        if (ids.length >= 10) break;
      }
      if (ids.isEmpty) return <MusicDlTrack>[];

      final details = await Future.wait(ids.map(_fetchDetail));
      final out = <MusicDlTrack>[];
      for (final detail in details) {
        if (detail == null || !detail.fullLength) continue;
        out.add(detail.track);
        if (out.length >= limit) break;
      }
      return out;
    } catch (e) {
      XyEvent.log('musicdl.source.search', {
        'engine': 'native_dart',
        'src': sourceId,
        'plat': platform,
        'ok': false,
        'err': e.runtimeType.toString(),
      });
      return <MusicDlTrack>[];
    }
  }

  @override
  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  }) async {
    final id = track.identifier.trim();
    if (id.isEmpty) return null;
    final sw = Stopwatch()..start();
    try {
      final detail = await _fetchDetail(id);
      if (detail == null) {
        _logFail(quality, 'detail_empty', sw.elapsedMilliseconds);
        return null;
      }
      if (!detail.fullLength) {
        _logFail(quality, 'preview_only', sw.elapsedMilliseconds);
        return null;
      }
      final tier = _pickTier(detail.tiers, quality);
      if (tier == null || tier.url.isEmpty) {
        _logFail(quality, 'no_url', sw.elapsedMilliseconds);
        return null;
      }
      final actual = _qualityFromBitrate(tier.bitrate, tier.url);
      XyEvent.log('musicdl.fetch.attempt', {
        'engine': 'native_dart',
        'src': sourceId,
        'plat': platform,
        'req': quality,
        'got': actual,
        'ok': true,
        'ms': sw.elapsedMilliseconds,
      });
      return MusicDlResolveResult(
        url: _https(tier.url),
        quality: actual,
        source: sourceId,
        platform: platform,
        headers: <String, dynamic>{
          'user-agent': _webUa,
          'referer': 'https://music.douyin.com/',
        },
        expiresAtMs: detail.expiresAtMs,
      );
    } catch (e) {
      XyEvent.log('musicdl.fetch.attempt', {
        'engine': 'native_dart',
        'src': sourceId,
        'plat': platform,
        'req': quality,
        'ok': false,
        'err': e.runtimeType.toString(),
        'ms': sw.elapsedMilliseconds,
      });
      return null;
    }
  }

  Future<_SodaDetail?> _fetchDetail(String id) async {
    final cached = _readCachedDetail(id);
    if (cached != null) return cached;
    try {
      final resp = await _dio.get<dynamic>(
        'https://api.qishui.com/luna/h5/track_v2',
        queryParameters: <String, dynamic>{
          'track_id': id,
          'device_platform': 'web',
        },
        options: Options(
          headers: <String, dynamic>{
            'User-Agent': _webUa,
            'Accept': 'application/json',
            'Referer': 'https://music.douyin.com/',
          },
        ),
      );
      if (resp.statusCode != 200) return null;
      final root = _asMap(_decode(resp.data));
      final track = _asMap(root['track']);
      if (track.isEmpty) return null;

      final trackId = _asString(track['id']).isEmpty
          ? id
          : _asString(track['id']);
      final name = _asString(track['name']);
      if (name.isEmpty) return null;

      final artists = _asList(track['artists'])
          .map((e) => _asString(_asMap(e)['name']))
          .where((e) => e.isNotEmpty)
          .join(' / ');
      final album = _asMap(track['album']);
      final albumName = _asString(album['name']);
      final durationMs = _intValue(track['duration']);

      final trackPlayer = _asMap(root['track_player']);
      final videoModel = _decode(trackPlayer['video_model']);
      final vm = _asMap(videoModel);
      final videoDurationSec = _doubleValue(vm['video_duration']);
      final fullLength =
          durationMs > 0 &&
          videoDurationSec > 0 &&
          videoDurationSec * 1000 >= durationMs - 1500;

      final tiers = <_SodaTier>[];
      for (final raw in _asList(vm['video_list'])) {
        final item = _asMap(raw);
        var url = _firstUrl(item['main_url']);
        if (url.isEmpty) url = _firstUrl(item['backup_url']);
        if (url.isEmpty) continue;
        final meta = _asMap(item['video_meta']);
        tiers.add(
          _SodaTier(
            url: _https(url),
            bitrate: _intValue(meta['bitrate'] ?? meta['real_bitrate']),
            quality: _asString(meta['quality']),
          ),
        );
      }
      tiers.sort((a, b) => b.bitrate.compareTo(a.bitrate));
      final topQuality = tiers.isEmpty
          ? null
          : _qualityFromBitrate(tiers.first.bitrate, tiers.first.url);

      final coverUrl = _coverUrl(album);
      final expireAt = _intValue(root['expire_at']);
      final trackModel = MusicDlTrack(
        source: sourceId,
        platform: platform,
        identifier: trackId,
        title: name,
        artist: artists,
        album: albumName.isEmpty ? null : albumName,
        durationSec: durationMs > 0 ? (durationMs / 1000).round() : 0,
        coverUrl: coverUrl,
        quality: topQuality,
        raw: <String, dynamic>{'track_id': trackId, 'full_length': fullLength},
      );

      final detail = _SodaDetail(
        track: trackModel,
        tiers: tiers,
        expiresAtMs: expireAt > 0 ? expireAt * 1000 : null,
        fullLength: fullLength,
      );
      _cacheDetail(id, detail);
      return detail;
    } catch (_) {
      return null;
    }
  }

  _SodaDetail? _readCachedDetail(String id) {
    final entry = _detailCache[id];
    if (entry == null) return null;
    final now = DateTime.now();
    if (now.difference(entry.at) > _detailCacheTtl) {
      _detailCache.remove(id);
      return null;
    }
    final expiresAtMs = entry.detail.expiresAtMs;
    if (expiresAtMs != null &&
        expiresAtMs <= now.millisecondsSinceEpoch + 30000) {
      _detailCache.remove(id);
      return null;
    }
    return entry.detail;
  }

  void _cacheDetail(String id, _SodaDetail detail) {
    if (_detailCache.length >= _detailCacheMax &&
        !_detailCache.containsKey(id)) {
      _detailCache.remove(_detailCache.keys.first);
    }
    _detailCache[id] = _CachedSodaDetail(detail: detail, at: DateTime.now());
  }

  _SodaTier? _pickTier(List<_SodaTier> tiers, String quality) {
    if (tiers.isEmpty) return null;
    final q = quality.toLowerCase();
    if (q.isEmpty ||
        q.contains('auto') ||
        q.contains('flac') ||
        q.contains('lossless') ||
        q.contains('high') ||
        q.contains('viper')) {
      return tiers.first;
    }
    final target = q.contains('320')
        ? 320000
        : q.contains('128')
        ? 128000
        : q.contains('64')
        ? 64000
        : 0;
    if (target <= 0) return tiers.first;
    _SodaTier? closest;
    var bestDelta = 1 << 60;
    for (final tier in tiers) {
      final delta = (tier.bitrate - target).abs();
      if (delta < bestDelta ||
          (delta == bestDelta &&
              closest != null &&
              tier.bitrate > closest.bitrate)) {
        bestDelta = delta;
        closest = tier;
      }
    }
    return closest ?? tiers.first;
  }

  String? _coverUrl(Map<String, dynamic> album) {
    final cover = _asMap(album['url_cover']);
    final urls = _asList(cover['urls']);
    final base = urls.isEmpty ? '' : _asString(urls.first);
    final uri = _asString(cover['uri']);
    if (base.isNotEmpty && uri.isNotEmpty) {
      return '${base.replaceFirst(RegExp(r'/+$'), '')}/${uri.replaceFirst(RegExp(r'^/+'), '')}';
    }
    for (final key in const <String>['cover_url', 'coverUrl', 'url_cover']) {
      final value = _asString(album[key]);
      if (value.isNotEmpty) return value;
    }
    return null;
  }

  String _qualityFromBitrate(int bitrate, String url) {
    // [XY] 查询串与高码率都不能证明编码为 FLAC。
    final path = Uri.tryParse(url)?.path.toLowerCase();
    var bps = bitrate;
    if (bps > 0 && bps < 1000) bps *= 1000;
    if (path?.endsWith('.flac') == true) return 'flac';
    if (bps >= 900000) return 'unknown';
    if (bps >= 300000) return '320k';
    if (bps >= 120000) return '128k';
    if (bps >= 60000) return '64k';
    return 'unknown';
  }

  String _https(String value) {
    final s = value.trim();
    if (s.startsWith('http://')) return 'https://${s.substring(7)}';
    return s;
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

  void _logFail(String req, String stage, int ms) {
    XyEvent.log('musicdl.fetch.attempt', {
      'engine': 'native_dart',
      'src': sourceId,
      'plat': platform,
      'req': req,
      'ok': false,
      'stage': stage,
      'ms': ms,
    });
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

  int _intValue(dynamic value) {
    if (value is num) return value.round();
    final match = RegExp(r'\d+').firstMatch(value?.toString() ?? '');
    return match == null ? 0 : int.tryParse(match.group(0)!) ?? 0;
  }

  double _doubleValue(dynamic value) {
    if (value is num) return value.toDouble();
    final parsed = double.tryParse(value?.toString() ?? '');
    return parsed ?? 0;
  }
}

class _CachedSodaDetail {
  const _CachedSodaDetail({required this.detail, required this.at});

  final _SodaDetail detail;
  final DateTime at;
}

class _SodaDetail {
  const _SodaDetail({
    required this.track,
    required this.tiers,
    required this.fullLength,
    this.expiresAtMs,
  });

  final MusicDlTrack track;
  final List<_SodaTier> tiers;
  final bool fullLength;
  final int? expiresAtMs;
}

class _SodaTier {
  const _SodaTier({
    required this.url,
    required this.bitrate,
    required this.quality,
  });

  final String url;
  final int bitrate;
  final String quality;
}
