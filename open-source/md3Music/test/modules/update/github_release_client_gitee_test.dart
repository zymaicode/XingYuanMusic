import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/modules/update/github_release_client.dart';

class _GiteeAdapter implements HttpClientAdapter {
  _GiteeAdapter({this.headWorks = true});
  final bool headWorks;
  int headCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final uri = options.uri.toString();
    if (uri.contains('gitee.com/api/v5/repos/')) {
      return ResponseBody.fromString(
        jsonEncode(<String, Object?>{
          'tag_name': 'v9.9.9',
          'body': 'test release',
          'assets': <Map<String, Object?>>[
            <String, Object?>{
              'name': 'XingYuanMusic-v9.9.9-lite.apk',
              'browser_download_url':
                  'https://gitee.com/zymaicode/XingYuanMusic/releases/download/v9.9.9/XingYuanMusic-v9.9.9-lite.apk',
            },
          ],
        }),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );
    }
    if (uri.contains('gitee.com/zymaicode/XingYuanMusic/releases/download/') &&
        options.method == 'HEAD') {
      headCalls++;
      if (!headWorks) return ResponseBody.fromString('', 500);
      return ResponseBody.fromString(
        '',
        200,
        headers: <String, List<String>>{
          Headers.contentLengthHeader: <String>['12345678'],
        },
      );
    }
    return ResponseBody.fromString('', 500);
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(_GiteeAdapter adapter) {
  final dio = Dio(BaseOptions(validateStatus: (_) => true));
  dio.httpClientAdapter = adapter;
  return dio;
}

void main() {
  test('Gitee 兜底资产缺少 size 时通过 HEAD 补全 APK 大小', () async {
    final adapter = _GiteeAdapter();
    final client = GithubReleaseClient(dio: _dio(adapter));
    final release = await client.fetchLatest();
    expect(release, isNotNull);
    expect(release!.version, '9.9.9');
    expect(release.androidApkSize, 12345678);
    expect(
      release.androidApkUrl,
      contains('github.com/zymaicode/XingYuanMusic'),
    );
    expect(adapter.headCalls, 1);
  });

  test('HEAD 失败时不阻断 Gitee 兜底，大小保持未知', () async {
    final adapter = _GiteeAdapter(headWorks: false);
    final client = GithubReleaseClient(dio: _dio(adapter));
    final release = await client.fetchLatest();
    expect(release, isNotNull);
    expect(release!.androidApkSize, isNull);
    expect(adapter.headCalls, 1);
  });
}
