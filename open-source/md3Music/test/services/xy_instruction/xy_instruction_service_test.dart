import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/data/models/playlist.dart';
import 'package:md3music/data/models/playlist_edit_snapshot.dart';
import 'package:md3music/data/repositories/local_playlist_repository.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_models.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'xy_instruction_test_helpers.dart';

void main() {
  final repo = LocalPlaylistRepository.instance;
  final service = XyPlaylistInstructionService();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    repo.invalidateCache();
    LocalPlaylistRepository.accountResolver = () => Playlist.guestAccount;
    LocalPlaylistRepository.showOtherAccounts = false;
    await repo.clear();
    repo.invalidateCache();
  });

  Future<void> seedPlaylists() async {
    final a = await repo.create('歌单A');
    await repo.addSong(a.id, testSong('1', title: '晴天', sourceTag: 'lx:kg:kg'));
    await repo.addSong(a.id, testSong('2', title: '夜曲', sourceTag: 'lx:kg:kg'));
    await repo.addSong(a.id, testSong('1', title: '晴天', sourceTag: 'lx:kg:kg'));
    final b = await repo.create('歌单B');
    await repo.addSong(b.id, testSong('1', title: '晴天', sourceTag: 'lx:kg:kg'));
    await repo.addSong(b.id, testSong('3', title: '稻香', sourceTag: 'lx:kg:kg'));
  }

  test('预览 merge+dedupe 不修改歌单，确认执行创建新歌单，撤销可恢复', () async {
    await seedPlaylists();
    const input = '''
{
  "version": 1,
  "intent": "merge_playlists",
  "ops": [
    {"op": "merge", "sources": ["歌单A", "歌单B"], "target": "合并结果", "dedupe": true}
  ]
}
''';
    final preview = await service.preview(input);
    expect(preview.parseResult.ok, isTrue);
    expect(preview.plan, isNotNull);
    expect(preview.plan!.canApply, isTrue);
    expect(preview.plan!.changes.single.after.songCount, 3);

    final before = await repo.loadAll();
    expect(before.map((p) => p.name), isNot(contains('合并结果')));

    final result = await service.apply(preview.plan!);
    expect(result.changes, hasLength(1));
    final after = await repo.loadAll();
    expect(after.map((p) => p.name), contains('合并结果'));
    final merged = after.firstWhere((p) => p.name == '合并结果');
    expect(merged.songs.map((s) => s.title), ['晴天', '夜曲', '稻香']);

    await service.undo(result);
    final undone = await repo.loadAll();
    expect(undone.map((p) => p.name), isNot(contains('合并结果')));
    expect(undone.firstWhere((p) => p.name == '歌单A').songCount, 2);
  });

  test('快照变化后确认执行报冲突，不产生半成品', () async {
    await seedPlaylists();
    final preview = await service.preview('''
{"version":1,"intent":"merge_playlists","ops":[{"op":"merge","sources":["歌单A"],"target":"新歌单","dedupe":true}]}
''');
    expect(preview.plan!.canApply, isTrue);

    final a = (await repo.loadAll()).firstWhere((p) => p.name == '歌单A');
    await repo.rename(a.id, '歌单A-已改');

    expect(
      () => service.apply(preview.plan!),
      throwsA(isA<PlaylistEditConflictException>()),
    );
    final all = await repo.loadAll();
    expect(all.map((p) => p.name), isNot(contains('新歌单')));
  });

  test('解析失败时 preview 返回错误且无 plan', () async {
    final preview = await service.preview('bad json');
    expect(preview.parseResult.ok, isFalse);
    expect(preview.plan, isNull);
  });

  test('规则文档与歌单摘要包含版本/操作/歌单名，不包含敏感字段', () async {
    await seedPlaylists();
    final prompt = await service.buildPrompt();
    expect(prompt, contains('"version"'));
    expect(prompt, contains('merge'));
    expect(prompt, contains('歌单A'));
    expect(prompt, contains('歌单B'));
    expect(prompt, isNot(contains('token')));
    expect(prompt, isNot(contains('Cookie')));
    expect(prompt, isNot(contains('http://')));
  });

  test('其他账号歌单对当前账号不可见且批量写入不覆盖它', () async {
    LocalPlaylistRepository.accountResolver = () => 'kg:user1';
    final other = await repo.create('其他账号歌单');
    await repo.addSong(other.id, testSong('o1'));

    LocalPlaylistRepository.accountResolver = () => Playlist.guestAccount;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    final mine = await repo.create('我的歌单');
    await repo.addSong(mine.id, testSong('m1'));

    final preview = await service.preview(
      '{"version":1,"intent":"merge_playlists","ops":[{"op":"merge","sources":["我的歌单"],"target":"我的新歌单","dedupe":true}]}',
    );
    expect(preview.plan!.canApply, isTrue);
    await service.apply(preview.plan!);

    final all = await repo.loadAllIncludingOthers();
    expect(all.map((p) => p.name), contains('其他账号歌单'));
    final otherAfter = all.firstWhere((p) => p.name == '其他账号歌单');
    expect(otherAfter.songs.map((s) => s.id), ['o1']);
    final snap = await repo.captureEditSnapshot();
    expect(snap.playlists.map((p) => p.name), isNot(contains('其他账号歌单')));
  });

  test('排序与重命名通过 DSL 执行，虚拟歌单被拒绝', () async {
    final p = await repo.create('待整理');
    await repo.addSong(p.id, testSong('1', title: 'B'));
    await repo.addSong(p.id, testSong('2', title: 'A'));
    final preview = await service.preview('''
{"version":1,"intent":"tidy","ops":[
  {"op":"sort","playlist":"待整理","by":"title","order":"asc"},
  {"op":"rename","playlist":"待整理","newName":"已整理"}
]}
''');
    expect(preview.plan!.canApply, isTrue);
    await service.apply(preview.plan!);
    final after = (await repo.loadAll()).firstWhere((q) => q.name == '已整理');
    expect(after.songs.map((s) => s.title), ['A', 'B']);

    final bad = await service.preview(
      '{"version":1,"intent":"x","ops":[{"op":"rename","playlist":"我喜欢","newName":"X"}]}',
    );
    expect(bad.plan!.ok, isFalse);
  });

  test('删除歌单预览、执行与撤销恢复', () async {
    await seedPlaylists();
    final preview = await service.preview('''
{"version":1,"intent":"delete_playlist","ops":[{"op":"delete","playlist":"歌单B"}]}
''');
    expect(preview.plan!.canApply, isTrue);
    expect(preview.plan!.changes.single.kind, XyDiffKind.delete);
    final result = await service.apply(preview.plan!);
    expect((await repo.loadAll()).map((p) => p.name), isNot(contains('歌单B')));
    await service.undo(result);
    final restored = (await repo.loadAll()).firstWhere((p) => p.name == '歌单B');
    expect(restored.songs.map((s) => s.title), ['晴天', '稻香']);
  });

  test('append/remove_songs/extract 链路执行与撤销', () async {
    await seedPlaylists();
    final preview = await service.preview('''
{"version":1,"intent":"clean","ops":[
  {"op":"append","playlist":"歌单A","sources":["歌单B"],"where":{"title_contains":"稻香"}},
  {"op":"remove_songs","playlist":"歌单A","where":{"title_contains":"夜曲"}},
  {"op":"extract","source":"歌单A","target":"晴天合集","where":{"title_contains":"晴天"}}
]}
''');
    expect(
      preview.plan!.ok,
      isTrue,
      reason: preview.plan!.errors.map((e) => e.message).join('; '),
    );
    final result = await service.apply(preview.plan!);
    final all = await repo.loadAll();
    final a = all.firstWhere((p) => p.name == '歌单A');
    expect(a.songs.map((s) => s.title), ['晴天', '稻香']);
    final extracted = all.firstWhere((p) => p.name == '晴天合集');
    expect(extracted.songs.map((s) => s.title), ['晴天']);
    await service.undo(result);
    final undone = await repo.loadAll();
    expect(undone.map((p) => p.name), isNot(contains('晴天合集')));
    final aUndo = undone.firstWhere((p) => p.name == '歌单A');
    expect(aUndo.songs.map((s) => s.title), ['晴天', '夜曲']);
  });
}
