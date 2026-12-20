import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:md3music/data/models/playlist.dart';
import 'package:md3music/data/repositories/local_playlist_repository.dart';
import 'package:md3music/modules/user/playlist_instruction_page.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_service.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_telemetry.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/xy_instruction/xy_instruction_test_helpers.dart';

void main() {
  testWidgets('AI 指令页：生成预览、确认执行、撤销', (tester) async {
    final events = <Map<String, Object?>>[];
    XyInstructionTelemetry.setDebugSink((name, fields) {
      events.add(<String, Object?>{'name': name, 'fields': fields});
    });
    addTearDown(() => XyInstructionTelemetry.setDebugSink(null));
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final repo = LocalPlaylistRepository.instance;
    repo.invalidateCache();
    LocalPlaylistRepository.accountResolver = () => Playlist.guestAccount;
    await repo.clear();
    repo.invalidateCache();
    final p = await repo.create('歌单A');
    await repo.addSong(p.id, testSong('1', title: '晴天'));

    await tester.pumpWidget(
      MaterialApp(
        home: PlaylistInstructionPage(service: XyPlaylistInstructionService()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('AI 指令'), findsOneWidget);
    expect(find.textContaining('当前可操作的本地歌单'), findsOneWidget);

    const input =
        '{"version":1,"intent":"merge_playlists","ops":[{"op":"merge","sources":["歌单A"],"target":"合并结果","dedupe":true}]}';
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), input);
    final generate = find.text('生成预览');
    await tester.ensureVisible(generate);
    await tester.tap(generate);
    await tester.pumpAndSettle();

    expect(find.textContaining('新建歌单'), findsOneWidget);
    expect(find.text('合并结果'), findsOneWidget);
    expect(
      (await repo.loadAll()).any((p) => p.name == '合并结果'),
      isFalse,
      reason: '预览阶段不能写入仓储',
    );

    final confirm = find.textContaining('确认执行');
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect((await repo.loadAll()).any((p) => p.name == '合并结果'), isTrue);
    expect(find.textContaining('已执行'), findsWidgets);

    final undo = find.text('撤销本次变更');
    await tester.ensureVisible(undo);
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect((await repo.loadAll()).any((p) => p.name == '合并结果'), isFalse);

    final actions = events
        .where((e) => e['name'] == 'playlist.instruction.action')
        .map((e) => (e['fields']! as Map<String, Object?>)['act'])
        .toList();
    expect(
      actions,
      containsAll(<String>[
        'page_open',
        'refresh_playlists',
        'preview',
        'apply',
        'undo',
      ]),
    );
  });

  testWidgets('没有普通本地歌单时给出明确引导，并可打开使用说明', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final repo = LocalPlaylistRepository.instance;
    repo.invalidateCache();
    LocalPlaylistRepository.accountResolver = () => Playlist.guestAccount;
    await repo.clear();
    repo.invalidateCache();

    await tester.pumpWidget(
      MaterialApp(
        home: PlaylistInstructionPage(service: XyPlaylistInstructionService()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('还没有可用于 AI 指令的普通本地歌单'), findsOneWidget);

    await tester.tap(find.text('使用说明'));
    await tester.pumpAndSettle();
    expect(find.text('AI 指令使用说明'), findsOneWidget);
    expect(find.textContaining('支持的指令'), findsOneWidget);
    expect(find.textContaining('在网页 AI 里补充你的需求'), findsOneWidget);
  });
}
