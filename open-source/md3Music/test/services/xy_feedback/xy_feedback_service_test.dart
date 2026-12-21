import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_feedback/xy_feedback_service.dart';

class _FeedbackAdapter implements HttpClientAdapter {
  _FeedbackAdapter(this.responder);
  final ResponseBody Function(RequestOptions options) responder;
  RequestOptions? last;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    last = options;
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(_FeedbackAdapter adapter) {
  final dio = Dio(BaseOptions(validateStatus: (_) => true));
  dio.httpClientAdapter = adapter;
  return dio;
}

void main() {
  test('账户尾号与识别码组成', () {
    expect(XyFeedbackService.accountTailOf('kg:123456789'), '6789');
    expect(XyFeedbackService.accountTailOf('kg:1234'), '1234');
    expect(XyFeedbackService.accountTailOf('local:guest'), 'guest');
    expect(XyFeedbackService.accountTailOf(''), 'guest');
    expect(XyFeedbackService.accountTailOf('abc'), 'abc');
  });

  test('buildIdentity 包含账户尾号、Android 标识与反馈编号', () async {
    final service = XyFeedbackService(
      dio: Dio(),
      accountResolver: () => 'kg:123456789',
      identityLoader: () async => <String, dynamic>{
        'androidId': '0123456789abcdef',
        'manufacturer': 'Google',
        'model': 'Pixel 9',
        'release': '15',
        'sdkInt': 35,
      },
      installIdLoader: () async => 'install123',
      now: () => DateTime(2026, 12, 21),
      random: Random(1),
    );
    final identity = await service.buildIdentity();
    expect(identity.accountTail, '6789');
    expect(identity.accountLabel, 'A6789');
    expect(identity.androidId, '0123456789abcdef');
    expect(identity.deviceLabel, '0123456789abcdef');
    expect(identity.feedbackNo, startsWith('FB20261221-'));
    expect(identity.identifier, startsWith('A6789-01234567-FB20261221-'));
    expect(identity.platform, isNotEmpty);

    final anonymous = await service.buildIdentity(includeIdentity: false);
    expect(anonymous.accountTail, isEmpty);
    expect(anonymous.androidId, isEmpty);
    expect(anonymous.installId, isEmpty);
    expect(anonymous.accountLabel, '匿名');
    expect(anonymous.deviceLabel, '不附带');
    expect(anonymous.identifier, startsWith('ANON-FB20261221-'));
  });

  test('submit 发送识别字段与反馈内容，解析工单号', () async {
    late Map<String, dynamic> sent;
    final adapter = _FeedbackAdapter((options) {
      sent = Map<String, dynamic>.from(options.data as Map);
      return ResponseBody.fromString(
        jsonEncode(<String, dynamic>{
          'ok': true,
          'feedback_no': sent['feedback_no'],
          'ticket_no': sent['feedback_no'],
          'identifier': 'A6789-01234567-${sent['feedback_no']}',
        }),
        200,
        headers: <String, List<String>>{
          Headers.contentTypeHeader: <String>['application/json'],
        },
      );
    });
    final service = XyFeedbackService(
      dio: _dio(adapter),
      accountResolver: () => 'kg:123456789',
      identityLoader: () async => <String, dynamic>{
        'androidId': '0123456789abcdef',
        'manufacturer': 'Google',
        'model': 'Pixel 9',
        'release': '15',
        'sdkInt': 35,
      },
      installIdLoader: () async => 'install123',
      now: () => DateTime(2026, 12, 21),
      random: Random(1),
    );
    final identity = await service.buildIdentity();
    final result = await service.submit(
      type: XyFeedbackType.improvementSuggestion,
      title: ' 增加反馈入口 ',
      content: '  希望增加一个反馈入口，方便提交建议。  ',
      contact: ' user@example.com ',
      identity: identity,
    );
    expect(sent['type'], 'improvement_suggestion');
    expect(sent['title'], '增加反馈入口');
    expect(sent['content'], '希望增加一个反馈入口，方便提交建议。');
    expect(sent['contact'], 'user@example.com');
    expect(sent['include_identity'], true);
    expect(sent['account_tail'], '6789');
    expect(sent['android_id'], '0123456789abcdef');
    expect(sent['install_id'], 'install123');
    expect(sent['feedback_no'], identity.feedbackNo);
    expect(adapter.last!.headers['X-Xy-Token'], isNotEmpty);
    expect(result.ticketNo, identity.feedbackNo);
    expect(result.identifier, contains('A6789-01234567-'));
  });

  test('submit 校验内容长度与错误状态映射', () async {
    final adapter = _FeedbackAdapter(
      (_) => ResponseBody.fromString(
        jsonEncode(<String, dynamic>{'ok': false, 'err': 'rate'}),
        429,
      ),
    );
    final service = XyFeedbackService(
      dio: _dio(adapter),
      accountResolver: () => 'local:guest',
      identityLoader: () async => null,
      installIdLoader: () async => 'install123',
      now: () => DateTime(2026, 12, 21),
      random: Random(1),
    );
    final identity = await service.buildIdentity();
    await expectLater(
      service.submit(
        type: XyFeedbackType.featureFeedback,
        title: '',
        content: '短',
        identity: identity,
      ),
      throwsA(
        isA<XyFeedbackException>().having(
          (e) => e.message,
          'message',
          contains('至少需要 5 个字'),
        ),
      ),
    );
    await expectLater(
      service.submit(
        type: XyFeedbackType.featureFeedback,
        title: '',
        content: '这是一段足够长的反馈内容',
        identity: identity,
      ),
      throwsA(
        isA<XyFeedbackException>().having(
          (e) => e.message,
          'message',
          contains('频繁'),
        ),
      ),
    );
  });
}
