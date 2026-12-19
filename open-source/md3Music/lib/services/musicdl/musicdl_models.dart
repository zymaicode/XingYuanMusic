import 'dart:convert';

/// musicdl 引擎的统一歌曲结果。
///
/// 两种引擎（远程服务、逐源 Dart）都只通过这一模型交互，
/// 避免业务层感知具体实现。
class MusicDlTrack {
  final String source;
  final String platform;
  final String identifier;
  final String title;
  final String artist;
  final String? album;
  final int durationSec;
  final String? coverUrl;
  final String? lyric;
  final String? quality;
  final String? ext;
  final String? protocol;
  final String? downloadUrl;
  final Map<String, dynamic> headers;
  final Map<String, dynamic> cookies;
  final Map<String, dynamic> raw;

  const MusicDlTrack({
    required this.source,
    required this.platform,
    required this.identifier,
    required this.title,
    required this.artist,
    this.album,
    this.durationSec = 0,
    this.coverUrl,
    this.lyric,
    this.quality,
    this.ext,
    this.protocol = 'HTTP',
    this.downloadUrl,
    this.headers = const <String, dynamic>{},
    this.cookies = const <String, dynamic>{},
    this.raw = const <String, dynamic>{},
  });

  factory MusicDlTrack.fromJson(Map<String, dynamic> json) {
    final source = _string(json['source'], 'unknown');
    return MusicDlTrack(
      source: source,
      platform: _string(json['platform'], platformFromSource(source)),
      identifier: _string(json['identifier'] ?? json['id']),
      title: _string(json['title'] ?? json['songName'] ?? json['song_name']),
      artist: _string(json['artist'] ?? json['singers']),
      album: _nullableString(json['album']),
      durationSec: _intValue(
        json['durationSec'] ?? json['duration_s'] ?? json['duration'],
      ),
      coverUrl: _nullableString(json['coverUrl'] ?? json['cover_url']),
      lyric: _nullableString(json['lyric']),
      quality: _nullableString(json['quality']),
      ext: _nullableString(json['ext']),
      protocol: _string(json['protocol'], 'HTTP'),
      downloadUrl: _nullableString(json['downloadUrl'] ?? json['download_url']),
      headers: _stringMap(json['headers'] ?? json['default_download_headers']),
      cookies: _stringMap(json['cookies'] ?? json['default_download_cookies']),
      raw: _map(json['raw'] ?? json['raw_data']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'source': source,
    'platform': platform,
    'identifier': identifier,
    'title': title,
    'artist': artist,
    'album': album,
    'durationSec': durationSec,
    'coverUrl': coverUrl,
    'lyric': lyric,
    'quality': quality,
    'ext': ext,
    'protocol': protocol,
    'downloadUrl': downloadUrl,
    'headers': headers,
    'cookies': cookies,
    'raw': raw,
  };

  static String platformFromSource(String source) {
    const known = <String, String>{
      'QianqianMusicClient': 'qianqian',
      'MiguMusicClient': 'migu',
      'KugouMusicClient': 'kugou',
      'QQMusicClient': 'qq',
      'NeteaseMusicClient': 'netease',
      'KuwoMusicClient': 'kuwo',
      'SodaMusicClient': 'soda',
      'FiveSingMusicClient': 'fivesing',
      'StreetVoiceMusicClient': 'streetvoice',
      'BilibiliMusicClient': 'bilibili',
      'AppleMusicClient': 'apple',
      'SpotifyMusicClient': 'spotify',
    };
    return known[source] ?? source.replaceAll('MusicClient', '').toLowerCase();
  }
}

/// 通用取链结果。
class MusicDlResolveResult {
  final String url;
  final String quality;
  final String source;
  final String platform;
  final Map<String, dynamic> headers;
  final Map<String, dynamic> cookies;
  final int? expiresAtMs;

  /// 取链响应里的实际曲目时长（秒）；部分源搜索结果是空，需要用播放解析回填。
  final int? durationSec;
  final Map<String, dynamic> raw;

  const MusicDlResolveResult({
    required this.url,
    required this.quality,
    required this.source,
    required this.platform,
    this.headers = const <String, dynamic>{},
    this.cookies = const <String, dynamic>{},
    this.expiresAtMs,
    this.durationSec,
    this.raw = const <String, dynamic>{},
  });

  factory MusicDlResolveResult.fromJson(Map<String, dynamic> json) {
    return MusicDlResolveResult(
      url: _string(json['url'] ?? json['downloadUrl'] ?? json['download_url']),
      quality: _string(json['quality'], 'unknown'),
      source: _string(json['source']),
      platform: _string(
        json['platform'],
        platformFromSourceName(_string(json['source'])),
      ),
      headers: _stringMap(json['headers']),
      cookies: _stringMap(json['cookies']),
      expiresAtMs: json['expiresAtMs'] == null
          ? null
          : _intValue(json['expiresAtMs']),
      durationSec: json['durationSec'] == null
          ? null
          : _intValue(json['durationSec']),
      raw: _map(json['raw']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'url': url,
    'quality': quality,
    'source': source,
    'platform': platform,
    'headers': headers,
    'cookies': cookies,
    'expiresAtMs': expiresAtMs,
    'durationSec': durationSec,
    'raw': raw,
  };
}

String platformFromSourceName(String source) =>
    MusicDlTrack.platformFromSource(source);

Map<String, dynamic> _map(dynamic value) {
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v));
  }
  if (value is String && value.isNotEmpty) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map) return _map(decoded);
    } catch (_) {}
  }
  return <String, dynamic>{};
}

Map<String, dynamic> _stringMap(dynamic value) {
  if (value is Map) {
    return value.map((k, v) => MapEntry(k.toString(), v.toString()));
  }
  return <String, dynamic>{};
}

String _string(dynamic value, [String fallback = '']) {
  if (value == null) return fallback;
  final s = value.toString().trim();
  return s.isEmpty ? fallback : s;
}

String? _nullableString(dynamic value) {
  final s = _string(value);
  return s.isEmpty ? null : s;
}

int _intValue(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.round();
  if (value is String) {
    final n = num.tryParse(value);
    if (n != null) return n.round();
  }
  return 0;
}
