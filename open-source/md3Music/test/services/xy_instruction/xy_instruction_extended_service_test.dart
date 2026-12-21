import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/data/models/playlist.dart';
import 'package:md3music/data/repositories/favorites_repository.dart';
import 'package:md3music/data/repositories/local_playlist_repository.dart';
import 'package:md3music/data/models/playlist_edit_snapshot.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'xy_instruction_test_helpers.dart';

void main() {
  final repo = LocalPlaylistRepository.instance;
  final service = XyPlaylistInstructionService();
  final favorites = FavoritesRepository();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    repo.invalidateCache();
    LocalPlaylistRepository.accountResolver = () => Playlist.guestAccount;
    LocalPlaylistRepository.showOtherAccounts = false;
    await repo.clear();
    repo.invalidateCache();
  });

  Future<void> seed() async {
    final a = await repo.create('歌单A');
    for (var i = 0; i < 7; i++) {
      await repo.addSong(a.id, testSong('$i', title: '歌曲$i', artist: '歌手'));
    }
    final b = await repo.create('歌单B');
    await repo.addSong(b.id, testSong('b1', title: '晴天', artist: '周杰伦'));
    await repo.addSong(b.id, testSong('b2', title: '夜曲', artist: '周杰伦'));
  }

  test('favorite_add / favorite_remove 执行、撤销并记录历史', () async {
    await seed();
    await favorites.addFavorite(testSong('old', title: '旧收藏'));
    final preview = await service.preview('''
{"version":1,"intent":"fav","ops":[
  {"op":"favorite_add","sources":["歌单B"],"where":{"title_contains":"晴天"}}
]}
''');
    expect(preview.plan, isNotNull);
    expect(preview.plan!.favoritesChanged, isTrue);
    expect(preview.plan!.canApply, isTrue);
    expect(preview.plan!.changes, isEmpty);
    final result = await service.apply(preview.plan!);
    expect(result.undo.previousFavorites, isNotNull);
    expect((await favorites.getFavorites()).map((s) => s.title), ['晴天', '旧收藏']);

    final history = await service.loadUndoHistory();
    expect(history, hasLength(1));
    await service.undo(history.first);
    expect((await favorites.getFavorites()).map((s) => s.title), ['旧收藏']);
    expect(await service.loadUndoHistory(), isEmpty);

    final remove = await service.preview('''
{"version":1,"intent":"fav2","ops":[
  {"op":"favorite_remove","where":{"title_contains":"旧"}}
]}
''');
    expect(remove.plan!.canApply, isTrue);
    await service.apply(remove.plan!);
    expect(await favorites.getFavorites(), isEmpty);
  });

  test('撤销历史跨服务实例持久化并支持恢复上一批', () async {
    await seed();
    final preview = await service.preview('''
{"version":1,"intent":"create","ops":[{"op":"create","target":"历史歌单"}]}
''');
    expect(preview.plan!.canApply, isTrue);
    await service.apply(preview.plan!);
    expect((await repo.loadAll()).map((p) => p.name), contains('历史歌单'));

    final other = XyPlaylistInstructionService();
    final history = await other.loadUndoHistory();
    expect(history, hasLength(1));
    await other.undo(history.first);
    expect((await repo.loadAll()).map((p) => p.name), isNot(contains('历史歌单')));
    expect(await other.loadUndoHistory(), isEmpty);
  });

  test('只读 inspect 预览不产生可执行计划，并返回查询结果', () async {
    await seed();
    final preview = await service.preview('''
{"version":1,"intent":"check","ops":[{"op":"inspect","scope":"playlist","playlist":"歌单B","where":{"artist_contains":"周杰伦"}}]}
''');
    expect(preview.plan, isNotNull);
    expect(preview.plan!.canApply, isFalse);
    expect(preview.plan!.changes, isEmpty);
    final inspect = preview.plan!.inspections.single;
    expect(inspect.scope, 'playlist');
    expect(inspect.matchedCount, 2);
    expect(inspect.songs.map((s) => s.title), ['晴天', '夜曲']);
    expect(
      () => service.apply(preview.plan!),
      throwsA(isA<PlaylistEditValidationException>()),
    );
  });

  test('导出 M3U/JSON 与导入清单、撤销导入', () async {
    await seed();
    final m3u = await service.exportPlaylistText('歌单B', format: 'm3u');
    expect(m3u, contains('#EXTM3U'));
    expect(m3u, contains('周杰伦 - 晴天'));
    final jsonText = await service.exportPlaylistText('歌单B', format: 'json');
    final decoded = jsonDecode(jsonText) as Map<String, dynamic>;
    expect(decoded['name'], '歌单B');
    expect((decoded['songs'] as List), hasLength(2));

    final result = await service.importPlaylistFromText(
      '#EXTM3U\n#EXTINF:200,周杰伦 - 晴天\nhttps://example.com/a.mp3\n',
      name: '导入歌单',
    );
    final all = await repo.loadAll();
    final imported = all.firstWhere((p) => p.name == '导入歌单');
    expect(imported.songs.single.title, '晴天');
    expect(imported.songs.single.artist, '周杰伦');
    expect(imported.songs.single.isOnline, isTrue);

    await service.undo(result);
    expect((await repo.loadAll()).map((p) => p.name), isNot(contains('导入歌单')));

    final fromJson = await service.importPlaylistFromText(
      jsonText,
      name: 'JSON 导入',
    );
    final all2 = await repo.loadAll();
    final jsonImported = all2.firstWhere((p) => p.name == 'JSON 导入');
    expect(jsonImported.songs.map((s) => s.title), ['晴天', '夜曲']);
    await service.undo(fromJson);
  });

  test('完整歌单上下文包含全部歌曲，摘要模式仅含前 5 首', () async {
    await seed();
    final summary = await service.buildPrompt(includeContext: true);
    expect(summary, contains('"songsComplete": false'));
    expect(summary, contains('歌曲4'));
    expect(summary, isNot(contains('歌曲6')));
    final full = await service.buildPrompt(
      includeContext: true,
      includeAllSongs: true,
    );
    expect(full, contains('"songsComplete": true'));
    expect(full, contains('歌曲6'));
    expect(full, contains('完整歌单内容'));
    expect(full, contains('查看 / 检查 / 统计 / 列表类请求'));
    expect(full, contains('favorite_add'));
  });
}
