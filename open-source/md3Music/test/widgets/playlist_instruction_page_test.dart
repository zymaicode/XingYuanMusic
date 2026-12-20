import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:md3music/data/models/playlist.dart';
import 'package:md3music/data/repositories/local_playlist_repository.dart';
import 'package:md3music/modules/user/playlist_instruction_page.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/xy_instruction/xy_instruction_test_helpers.dart';

void main() {
  testWidgets('AI 指令页：生成预览、确认执行、撤销', (tester) async {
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
    await tester.enterText(find.byType(TextField), input);
    await tester.tap(find.text('生成预览'));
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
  });
}
