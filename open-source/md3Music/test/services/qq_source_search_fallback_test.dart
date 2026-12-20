import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/musicdl/sources/qq_source.dart';

class _FakeQQAdapter implements HttpClientAdapter {
  _FakeQQAdapter({this.primaryWorks = false, this.smartboxStatus = 200});

  final bool primaryWorks;
  final int smartboxStatus;
  int musicuCalls = 0;
  int smartboxCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri.toString();
    if (uri.contains('u.y.qq.com')) {
      musicuCalls++;
      const moduleKey =
          'music.search.SearchCgiService.DoSearchForQQMusicMobile';
      final module = primaryWorks
          ? <String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{
                'body': <String, dynamic>{
                  'item_song': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'mid': 'primary-mid-1',
                      'name': '晴天',
                      'singer': <Map<String, dynamic>>[
                        <String, dynamic>{'name': '周杰伦'},
                      ],
                      'album': <String, dynamic>{'name': '叶惠美'},
                      'interval': 269,
                    },
                  ],
                },
              },
            }
          : <String, dynamic>{'code': 2001, 'data': <String, dynamic>{}};
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{'code': 0, moduleKey: module}),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );
    }
    if (uri.contains('smartbox_new.fcg')) {
      smartboxCalls++;
      final body = smartboxStatus == 200
          ? jsonEncode(<String, dynamic>{
              'code': 0,
              'data': <String, dynamic>{
                'song': <String, dynamic>{
                  'itemlist': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'mid': 'mid00000000001',
                      'name': '晴天',
                      'singer': '周杰伦',
                    },
                    <String, dynamic>{
                      'mid': 'mid00000000002',
                      'name': '夜曲',
                      'singer': '周杰伦',
                    },
                  ],
                },
              },
            })
          : 'failed';
      return ResponseBody.fromString(
        body,
        smartboxStatus,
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

Dio _dioWith(HttpClientAdapter adapter) {
  final dio = Dio(BaseOptions(validateStatus: (_) => true));
  dio.httpClientAdapter = adapter;
  return dio;
}

void main() {
  test('musicu 返回 2001 时回退 QQ 智能框搜索并保留 songmid', () async {
    final adapter = _FakeQQAdapter();
    final source = QQSource(dio: _dioWith(adapter));
    final tracks = await source.search('晴天', limit: 5);
    expect(adapter.musicuCalls, 1);
    expect(adapter.smartboxCalls, 1);
    expect(tracks, hasLength(2));
    expect(tracks.first.source, 'QQMusicClient');
    expect(tracks.first.platform, 'qq');
    expect(tracks.first.identifier, 'mid00000000001');
    expect(tracks.first.title, '晴天');
    expect(tracks.first.artist, '周杰伦');
    expect(tracks.first.raw['provider'], 'qq_smartbox');
  });

  test('主搜索正常时不触发智能框回退', () async {
    final adapter = _FakeQQAdapter(primaryWorks: true);
    final source = QQSource(dio: _dioWith(adapter));
    final tracks = await source.search('晴天', limit: 5);
    expect(adapter.musicuCalls, 1);
    expect(adapter.smartboxCalls, 0);
    expect(tracks, hasLength(1));
    expect(tracks.first.identifier, 'primary-mid-1');
    expect(tracks.first.album, '叶惠美');
    expect(tracks.first.durationSec, 269);
  });

  test('智能框接口失败时返回空列表而不抛出异常', () async {
    final adapter = _FakeQQAdapter(smartboxStatus: 500);
    final source = QQSource(dio: _dioWith(adapter));
    final tracks = await source.search('晴天', limit: 5);
    expect(adapter.smartboxCalls, 1);
    expect(tracks, isEmpty);
  });
}
