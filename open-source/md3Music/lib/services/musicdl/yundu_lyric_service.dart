import 'dart:convert';

import 'package:dio/dio.dart';

import '../../core/services/xy_event.dart';
import '../../data/models/song.dart';
import '../../providers/kugou_provider.dart';
import '../kugou_api/kugou_models.dart';
import '../lin/lin_runtime.dart';
import 'musicdl_models.dart';

class YunduLyricResult {
  const YunduLyricResult({required this.text, this.translation, this.roma});

  final String text;
  final String? translation;
  final String? roma;
}

/// 云渡歌曲的歌词适配。
///
/// 云渡搜索结果不携带落雪取链元数据，也没有可用的酷狗 hash；旧链路拿曲目
/// 自身 ID（QQ mid / 酷狗 Hash / 咪咕 contentId 等）当酷狗 hash 查歌词，
/// 导致部分歌词查不到，或搜到其他版本造成时间轴漂移。
///
/// 现在的顺序：
/// 1. 曲目内联歌词（若有）；
/// 2. 原始平台内置 musicSdk 歌词（用云渡曲目的真实平台标识，同版本）；
/// 3. 按歌名 + 歌手 + 时长搜索酷狗歌词候选，由 LyricCandidateRanker
///    选版本/时长最接近的一条；明显错版本宁可返回空，不用错歌词。
class YunduLyricService {
  YunduLyricService._();

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
      validateStatus: (_) => true,
      followRedirects: true,
    ),
  );

  static const String _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36';
  static const String _mobileUa =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 16_6 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 '
      'Mobile/15E148 Safari/604.1';

  static const Map<String, String> _platformMap = <String, String>{
    'kugou': 'kg',
    'kuwo': 'kw',
    'qq': 'tx',
    'netease': 'wy',
    'migu': 'mg',
  };

  static bool isYunduSong(Song song) {
    return song.yunduTrack != null ||
        (song.sourceTag?.startsWith('yd:') ?? false);
  }

  static Future<YunduLyricResult?> fetch(
    Song song,
    KugouProvider kugou, {
    void Function(KugouLyric lyric)? onProgress,
  }) async {
    final raw = song.yunduTrack;
    if (raw != null) {
      try {
        final track = MusicDlTrack.fromJson(raw);
        final inline = track.lyric;
        if (inline != null && inline.trim().isNotEmpty) {
          _logLyric(song, 'inline', true);
          return YunduLyricResult(text: inline);
        }
      } catch (_) {
        // 旧队列或异常数据：继续走原始平台/歌名 + 歌手 + 时长匹配。
      }
    }

    // [云渡] 参照原 musicdl 的播放解析：咪咕/5sing 在取链时直接取源歌词，
    // 不依赖歌名+时长去酷狗歌词库猜版本。
    final miguLyric = await _fetchMiguDirectLyric(song);
    if (miguLyric != null) return miguLyric;
    final fiveSingLyric = await _fetchFiveSingDirectLyric(song);
    if (fiveSingLyric != null) return fiveSingLyric;

    final source = _originalSource(song);
    if (source != null) {
      final exact = await _fetchOriginalPlatform(song, source);
      if (exact != null) return exact;
    }

    final artist = _validArtist(song.artist) ? song.artist.trim() : '';
    final query = artist.isEmpty ? song.title : '${song.title} $artist';
    final res = await kugou.getLyricResult(
      '',
      songName: query,
      title: song.title,
      artist: artist,
      durationMs: song.duration.inMilliseconds > 0
          ? song.duration.inMilliseconds
          : null,
      localIdentity: 'yd:${song.id}:${song.duration.inSeconds}',
      fmt: 'lrc',
      onProgress: onProgress,
    );
    final lyric = res.lyric;
    if (lyric == null) {
      XyEvent.log('musicdl.lyric', {
        'src': 'kugou_match',
        'song': _songKey(song.id),
        'ok': false,
      });
      return null;
    }
    final text =
        lyric.displayKrcLyric ?? lyric.displayLrcLyric ?? lyric.displayLyric;
    if (text.trim().isEmpty) return null;
    XyEvent.log('musicdl.lyric', {
      'src': 'kugou_match',
      'song': _songKey(song.id),
      'ok': true,
    });
    return YunduLyricResult(
      text: text,
      translation: lyric.translatedContent,
      roma: lyric.romaContent,
    );
  }

  static ({String platform, Map<String, dynamic> info})? _originalSource(
    Song song,
  ) {
    final tag = song.sourceTag ?? '';
    if (!tag.startsWith('yd:')) return null;
    final parts = tag.split(':');
    final rawPlatform = parts.length >= 3 ? parts.last : '';
    final platform = _platformMap[rawPlatform];
    if (platform == null) return null;
    final raw = song.yunduTrack;
    var id = '';
    String? copyrightId;
    if (raw != null) {
      id = (raw['identifier'] ?? '').toString();
      final detail = raw['raw'];
      if (detail is Map) {
        copyrightId = (detail['copyrightId'] ?? '').toString();
      }
    }
    if (id.isEmpty) id = song.id;
    final info = <String, dynamic>{
      'songmid': id,
      'hash': id,
      'name': song.title,
      'singer': song.artist,
      '_interval': song.duration.inSeconds,
    };
    if (platform == 'mg') {
      info['contentId'] = id;
      info['copyrightId'] = (copyrightId != null && copyrightId.isNotEmpty)
          ? copyrightId
          : id;
    } else if (platform == 'kg') {
      info['audioId'] = id;
      info['source'] = 'kg';
    }
    return (platform: platform, info: info);
  }

  static Future<YunduLyricResult?> _fetchOriginalPlatform(
    Song song,
    ({String platform, Map<String, dynamic> info}) source,
  ) async {
    try {
      final res = await LinRuntime.instance.getLyric(
        source.platform,
        source.info,
      );
      if (res['ok'] == true) {
        final data = res['data'];
        if (data is Map) {
          final text = _text(data['lyric'] ?? data['lrc']);
          if (text != null) {
            XyEvent.log('musicdl.lyric', {
              'src': 'platform',
              'platform': source.platform,
              'song': _songKey(song.id),
              'ok': true,
            });
            return YunduLyricResult(
              text: text,
              translation: _text(data['tlyric'] ?? data['translation']),
              roma: _text(data['rlyric'] ?? data['roma']),
            );
          }
        }
      }
    } catch (_) {
      // 原始平台歌词失败后走酷狗候选匹配兜底。
    }
    XyEvent.log('musicdl.lyric', {
      'src': 'platform',
      'platform': source.platform,
      'song': _songKey(song.id),
      'ok': false,
    });
    return null;
  }

  static String _rawPlatform(Song song) {
    final tag = song.sourceTag ?? '';
    if (!tag.startsWith('yd:')) return '';
    final parts = tag.split(':');
    return parts.length >= 3 ? parts.last : '';
  }

  static Map<String, dynamic> _trackRawMap(Song song) {
    final track = song.yunduTrack;
    final raw = track?['raw'];
    if (raw is Map) return raw.map((k, v) => MapEntry(k.toString(), v));
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return decoded.map((k, v) => MapEntry(k.toString(), v));
        }
      } catch (_) {}
    }
    return const <String, dynamic>{};
  }

  static Map<String, dynamic> _mapOf(dynamic value) {
    if (value is Map) return value.map((k, v) => MapEntry(k.toString(), v));
    if (value is String && value.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is Map) {
          return decoded.map((k, v) => MapEntry(k.toString(), v));
        }
      } catch (_) {}
    }
    return const <String, dynamic>{};
  }

  static void _logLyric(Song song, String src, bool ok) {
    XyEvent.log('musicdl.lyric', {
      'src': src,
      'song': _songKey(song.id),
      'ok': ok,
    });
  }

  /// 咪咕：search 结果自带 `lyricUrl`（无则查 listen 接口取 `lrcUrl`），
  /// 直接下载 LRC。对应 musicdl MiguMusicClient._parsewithofficialapiv1。
  static Future<YunduLyricResult?> _fetchMiguDirectLyric(Song song) async {
    if (_rawPlatform(song) != 'migu') return null;
    final track = song.yunduTrack;
    final raw = _trackRawMap(song);
    final contentId = (raw['contentId'] ?? track?['identifier'] ?? song.id)
        .toString();
    final copyrightId = (raw['copyrightId'] ?? '').toString();
    var lyricUrl = (raw['lyricUrl'] ?? '').toString().trim();
    try {
      if (lyricUrl.isEmpty) {
        final resp = await _dio.get<dynamic>(
          'https://app.c.nf.migu.cn/MIGUM3.0/strategy/pc/listen/v1.0',
          queryParameters: <String, dynamic>{
            'scene': '',
            'netType': '01',
            'resourceType': '2',
            'copyrightId': copyrightId,
            'contentId': contentId,
            'toneFlag': 'PQ',
          },
          options: Options(
            headers: <String, String>{
              'User-Agent': _mobileUa,
              'Referer': 'https://y.migu.cn/',
            },
          ),
        );
        if (resp.statusCode == 200) {
          final root = _mapOf(resp.data);
          final data = _mapOf(root['data']);
          lyricUrl = (data['lrcUrl'] ?? '').toString().trim();
        }
      }
      if (lyricUrl.isEmpty) {
        _logLyric(song, 'migu_direct', false);
        return null;
      }
      final resp = await _dio.get<String>(
        lyricUrl,
        options: Options(
          responseType: ResponseType.plain,
          headers: <String, String>{
            'User-Agent': _desktopUa,
            'Referer': 'https://y.migu.cn/',
          },
        ),
      );
      final text = (resp.data ?? '').toString().trim();
      if (text.isEmpty || text == 'null') {
        _logLyric(song, 'migu_direct', false);
        return null;
      }
      _logLyric(song, 'migu_direct', true);
      return YunduLyricResult(text: text);
    } catch (_) {
      _logLyric(song, 'migu_direct', false);
      return null;
    }
  }

  /// 5sing：newget 返回 `data.dynamicWords` LRC。对应 musicdl FiveSingMusicClient。
  static Future<YunduLyricResult?> _fetchFiveSingDirectLyric(Song song) async {
    if (_rawPlatform(song) != 'fivesing') return null;
    final track = song.yunduTrack;
    final raw = _trackRawMap(song);
    final songId = (raw['songId'] ?? track?['identifier'] ?? song.id)
        .toString();
    final type = (raw['typeEname'] ?? '').toString();
    if (songId.isEmpty || type.isEmpty) {
      _logLyric(song, 'fivesing_direct', false);
      return null;
    }
    try {
      final resp = await _dio.get<dynamic>(
        'http://mobileapi.5sing.kugou.com/song/newget',
        queryParameters: <String, String>{
          'songid': songId,
          'songtype': type,
          'songfields': '',
          'userfields': '',
        },
        options: Options(
          headers: <String, String>{
            'User-Agent': _desktopUa,
            'Referer': 'https://5sing.kugou.com/',
          },
        ),
      );
      if (resp.statusCode == 200) {
        final root = _mapOf(resp.data);
        final data = _mapOf(root['data']);
        final text = (data['dynamicWords'] ?? '').toString().trim();
        if (text.isNotEmpty && text != 'null') {
          _logLyric(song, 'fivesing_direct', true);
          return YunduLyricResult(text: text);
        }
      }
    } catch (_) {}
    _logLyric(song, 'fivesing_direct', false);
    return null;
  }

  static String? _text(dynamic value) {
    if (value == null) return null;
    final text = value.toString().trim();
    if (text.isEmpty || text == 'null') return null;
    return text;
  }

  static String _songKey(String id) => id.length > 8 ? id.substring(0, 8) : id;

  static bool _validArtist(String value) {
    final v = value.trim();
    return v.isNotEmpty && v != '未知艺术家' && v != '未知歌手' && v != '未知';
  }
}
