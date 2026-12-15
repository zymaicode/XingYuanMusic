import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:md3music/widgets/lin_source_visualization.dart';

void main() {
  Future<void> pumpGauge(
    WidgetTester tester, {
    required bool complete,
    required bool hasData,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LinHealthGauge(
            score: 19,
            label: '健康分',
            grade: complete ? '● 需关注' : '● 探测中',
            hasData: hasData,
            complete: complete,
            online: 6,
            combos: 29,
            probed: complete ? 29 : 10,
            available: 3,
            playbackRate: 1.0,
            playbackSamples: 2,
          ),
        ),
      ),
    );
  }

  testWidgets('巡检未完成时不显示半成品低分', (tester) async {
    await pumpGauge(tester, complete: false, hasData: true);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('6 源在线 · 29 个源×平台'), findsOneWidget);
    expect(find.text('已探测 10/29 · 3 个可用'), findsOneWidget);
    expect(find.text('近 2 次播放成功率 100%'), findsOneWidget);
    expect(find.text('19'), findsNothing);
  });

  testWidgets('巡检完成后显示健康分与真实覆盖', (tester) async {
    await pumpGauge(tester, complete: true, hasData: true);
    expect(find.text('19'), findsOneWidget);
    expect(find.text('6 源在线 · 29 个源×平台'), findsOneWidget);
    expect(find.text('已探测 29/29 · 3 个可用'), findsOneWidget);
    expect(find.text('● 需关注'), findsOneWidget);
  });
}
