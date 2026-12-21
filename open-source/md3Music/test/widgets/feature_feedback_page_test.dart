import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:md3music/modules/settings/feature_feedback_page.dart';
import 'package:md3music/services/xy_feedback/xy_feedback_service.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.onRequest);
  final void Function(RequestOptions options) onRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    onRequest(options);
    final data = Map<String, dynamic>.from(options.data as Map);
    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{
        'ok': true,
        'feedback_no': data['feedback_no'],
        'ticket_no': data['feedback_no'],
        'identifier': 'A6789-01234567-${data['feedback_no']}',
      }),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

XyFeedbackService _service(_Adapter adapter) {
  final dio = Dio(BaseOptions(validateStatus: (_) => true));
  dio.httpClientAdapter = adapter;
  return XyFeedbackService(
    dio: dio,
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
}

void main() {
  testWidgets('反馈页展示识别信息、提交建议并返回反馈编号', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    RequestOptions? request;
    final service = _service(_Adapter((options) => request = options));
    await tester.pumpWidget(
      MaterialApp(home: FeatureFeedbackPage(service: service)),
    );
    await tester.pumpAndSettle();

    expect(find.text('功能反馈与改进建议'), findsOneWidget);
    expect(find.text('功能反馈'), findsOneWidget);
    expect(find.text('改进建议'), findsOneWidget);
    expect(find.textContaining('账户识别码'), findsOneWidget);
    expect(find.textContaining('A6789-01234567-FB20261221-'), findsWidgets);

    await tester.tap(find.text('改进建议'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('feedback-title')),
      '增加反馈入口',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('feedback-content')),
      '希望增加反馈入口，方便提交功能建议。',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('feedback-contact')),
      'user@example.com',
    );
    final submit = find.byKey(const ValueKey<String>('feedback-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(request, isNotNull);
    final data = Map<String, dynamic>.from(request!.data as Map);
    expect(data['type'], 'improvement_suggestion');
    expect(data['account_tail'], '6789');
    expect(data['android_id'], '0123456789abcdef');
    expect(data['include_identity'], true);
    expect(data['content'], '希望增加反馈入口，方便提交功能建议。');
    expect(find.textContaining('反馈已提交'), findsWidgets);
    expect(find.textContaining('反馈编号：FB20261221-'), findsOneWidget);
    expect(find.textContaining('账户识别码：A6789-01234567-'), findsOneWidget);
  });

  testWidgets('关闭识别信息后匿名提交，不附带账户与设备标识', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    RequestOptions? request;
    final service = _service(_Adapter((options) => request = options));
    await tester.pumpWidget(
      MaterialApp(home: FeatureFeedbackPage(service: service)),
    );
    await tester.pumpAndSettle();

    final toggle = find.byKey(
      const ValueKey<String>('feedback-include-identity'),
    );
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text('匿名'), findsOneWidget);
    expect(find.textContaining('ANON-FB20261221-'), findsWidgets);

    await tester.enterText(
      find.byKey(const ValueKey<String>('feedback-content')),
      '这是一条匿名提交的改进建议。',
    );
    final submit = find.byKey(const ValueKey<String>('feedback-submit'));
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();

    final data = Map<String, dynamic>.from(request!.data as Map);
    expect(data['include_identity'], false);
    expect(data['account_tail'], '');
    expect(data['android_id'], '');
    expect(data['install_id'], '');
    expect(find.textContaining('反馈已提交'), findsWidgets);
  });
}
