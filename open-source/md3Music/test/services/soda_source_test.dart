import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/musicdl/musicdl_models.dart';
import 'package:md3music/services/musicdl/sources/soda_source.dart';

class _SodaAdapter implements HttpClientAdapter {
  int h5Requests = 0;
  String fullUrl = 'https://cdn.example/full.m4a';
  int bitrate = 129000;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.uri.path.endsWith('/luna/sug')) {
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'sugs': <Map<String, dynamic>>[
            <String, dynamic>{
              'content_type': 'track',
              'suggestion': '整曲',
              'entity': <String, dynamic>{
                'track': <String, dynamic>{'id': '1111111111111111111'},
              },
            },
            <String, dynamic>{
              'content_type': 'album',
              'suggestion': '合集',
              'entity': <String, dynamic>{
                'album': <String, dynamic>{'id': '999'},
              },
            },
            <String, dynamic>{
              'content_type': 'track',
              'suggestion': '试听',
              'entity': <String, dynamic>{
                'track': <String, dynamic>{'id': '2222222222222222222'},
              },
            },
            <String, dynamic>{
              'content_type': 'track',
              'suggestion': '重复',
              'entity': <String, dynamic>{
                'track': <String, dynamic>{'id': '1111111111111111111'},
              },
            },
          ],
        }),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );
    }
    if (options.uri.path.endsWith('/luna/h5/track_v2')) {
      h5Requests++;
      final id = options.uri.queryParameters['track_id'];
      final preview = id == '2222222222222222222';
      final duration = preview ? 240000 : 200000;
      final videoDuration = preview ? 30.0 : 200.001;
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'track': <String, dynamic>{
            'id': id,
            'name': preview ? '试听曲' : '整曲测试',
            'duration': duration,
            'artists': <Map<String, dynamic>>[
              <String, dynamic>{'name': '歌手甲'},
              <String, dynamic>{'name': '歌手乙'},
            ],
            'album': <String, dynamic>{
              'name': '测试专辑',
              'url_cover': <String, dynamic>{
                'urls': <String>['https://img.example/'],
                'uri': 'cover.jpg',
              },
            },
          },
          'track_player': <String, dynamic>{
            'video_model': jsonEncode(<String, dynamic>{
              'video_duration': videoDuration,
              'video_list': <Map<String, dynamic>>[
                <String, dynamic>{
                  'main_url': preview
                      ? 'https://cdn.example/preview.m4a'
                      : fullUrl,
                  'video_meta': <String, dynamic>{
                    'quality': 'highest',
                    'bitrate': bitrate,
                  },
                },
                <String, dynamic>{
                  'main_url': preview
                      ? 'https://cdn.example/preview-low.m4a'
                      : 'https://cdn.example/full-low.m4a',
                  'video_meta': <String, dynamic>{
                    'quality': 'medium',
                    'bitrate': 65000,
                  },
                },
              ],
            }),
          },
          'expire_at': 1799999999,
        }),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );
    }
    return ResponseBody.fromString('{}', 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late SodaSource source;
  late _SodaAdapter adapter;

  setUp(() {
    adapter = _SodaAdapter();
    final dio = Dio(BaseOptions(validateStatus: (_) => true))
      ..httpClientAdapter = adapter;
    source = SodaSource(dio: dio);
  });

  for (final sample in [
    ('audio.m4a', 960000, 'unknown'),
    ('audio.m4a?name=test.flac', 129000, '128k'),
    ('audio.FLAC?expires=10', 960000, 'flac'),
  ]) {
    test('Soda checks the media path for ${sample.$1}', () async {
      adapter.fullUrl = 'https://cdn.example/${sample.$1}';
      adapter.bitrate = sample.$2;
      final track = (await source.search('整曲 歌手', limit: 10)).single;
      expect(track.quality, sample.$3);
      expect(
        (await source.resolve(track, quality: 'flac'))?.quality,
        sample.$3,
      );
    });
  }

  test('soda source filters preview and maps full track metadata', () async {
    final tracks = await source.search('整曲 歌手', limit: 10);
    expect(tracks, hasLength(1));
    final t = tracks.single;
    expect(t.source, 'SodaMusicClient');
    expect(t.platform, 'soda');
    expect(t.identifier, '1111111111111111111');
    expect(t.title, '整曲测试');
    expect(t.artist, '歌手甲 / 歌手乙');
    expect(t.album, '测试专辑');
    expect(t.durationSec, 200);
    expect(t.coverUrl, 'https://img.example/cover.jpg');
    expect(t.quality, '128k');
  });

  test(
    'soda source resolves full track and rejects preview-only track',
    () async {
      final full = await source.resolve(
        const MusicDlTrack(
          source: 'SodaMusicClient',
          platform: 'soda',
          identifier: '1111111111111111111',
          title: '整曲测试',
          artist: '歌手甲',
        ),
        quality: '128k',
      );
      expect(full, isNotNull);
      expect(full!.url, 'https://cdn.example/full.m4a');
      expect(full.quality, '128k');
      expect(full.source, 'SodaMusicClient');
      expect(full.platform, 'soda');
      expect(full.expiresAtMs, 1799999999000);

      final preview = await source.resolve(
        const MusicDlTrack(
          source: 'SodaMusicClient',
          platform: 'soda',
          identifier: '2222222222222222222',
          title: '试听曲',
          artist: '歌手甲',
        ),
        quality: 'flac',
      );
      expect(preview, isNull);
    },
  );

  test('soda source reuses detail cache between search and resolve', () async {
    await source.search('整曲 歌手', limit: 10);
    expect(adapter.h5Requests, 2);
    final full = await source.resolve(
      const MusicDlTrack(
        source: 'SodaMusicClient',
        platform: 'soda',
        identifier: '1111111111111111111',
        title: '整曲测试',
        artist: '歌手甲',
      ),
      quality: '128k',
    );
    expect(full, isNotNull);
    final preview = await source.resolve(
      const MusicDlTrack(
        source: 'SodaMusicClient',
        platform: 'soda',
        identifier: '2222222222222222222',
        title: '试听曲',
        artist: '歌手甲',
      ),
      quality: 'flac',
    );
    expect(preview, isNull);
    expect(adapter.h5Requests, 2);
  });
}
