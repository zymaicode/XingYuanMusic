import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_engine.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_models.dart';

import 'xy_instruction_test_helpers.dart';

XyInstructionDocument _doc(List<XyInstructionOp> ops) =>
    XyInstructionDocument(version: 1, intent: 'test', ops: ops);

void main() {
  const engine = XyInstructionEngine();

  test('筛选器支持否定条件、来源集合与 any OR 组', () {
    final s1 = testSong(
      '1',
      title: '晴天',
      artist: '周杰伦',
      album: '叶惠美',
      sourceTag: 'lx:kg:kg',
    );
    final s2 = testSong(
      '2',
      title: '晴天 Live',
      artist: '林俊杰',
      album: '现场',
      sourceTag: 'yd:MiguMusicClient:migu',
    );
    final s3 = testSong(
      '3',
      title: '夜曲',
      artist: '周杰伦',
      album: '十一月的萧邦',
      sourceTag: 'kugou',
    );
    final snap = testSnapshot([
      testPlaylist('local:x', 'X', [s1, s2, s3]),
    ]);
    final filter = const XySongFilter(
      titleNotContains: 'Live',
      sourceTagIn: ['lx:kg:kg', 'kugou'],
      any: [
        XySongFilter(artistContains: '周杰伦'),
        XySongFilter(albumContains: '现场'),
      ],
    );
    expect(filter.matches(s1), isTrue);
    expect(filter.matches(s2), isFalse);
    expect(filter.matches(s3), isTrue);

    final plan = engine.plan(
      document: _doc([
        const XyKeepSongsOp(
          playlist: 'X',
          where: XySongFilter(
            any: [
              XySongFilter(artistContains: '林俊杰'),
              XySongFilter(albumContains: '现场'),
            ],
          ),
        ),
      ]),
      snapshot: snap,
    );
    expect(plan.ok, isTrue);
    expect(plan.changes.single.after.songs.map((s) => s.id), ['2']);
  });

  test('inspect 查询歌单统计/筛选/限制与收藏列表', () {
    final a = testSong(
      '1',
      title: '晴天',
      artist: '周杰伦',
      duration: const Duration(seconds: 100),
      sourceTag: 'lx:kg:kg',
    );
    final b = testSong(
      '2',
      title: '夜曲',
      artist: '周杰伦',
      duration: const Duration(seconds: 200),
      sourceTag: 'kugou',
    );
    final c = testSong(
      '1',
      title: '晴天',
      artist: '周杰伦',
      duration: const Duration(seconds: 100),
      sourceTag: 'lx:kg:kg',
    );
    final snap = testSnapshot(
      [
        testPlaylist('local:a', 'A', [a, b, c]),
        testPlaylist('local:b', 'B', [a]),
      ],
      favoriteSongs: [b, a],
    );
    final playlists = engine.plan(
      document: _doc([const XyInspectOp()]),
      snapshot: snap,
    );
    expect(playlists.ok, isTrue);
    expect(playlists.hasChanges, isFalse);
    final pl = playlists.inspections.single;
    expect(pl.scope, 'playlists');
    expect(pl.playlists, hasLength(2));
    expect(pl.playlists[0].name, 'A');
    expect(pl.playlists[0].songCount, 3);
    expect(pl.playlists[0].duplicateCount, 1);
    expect(pl.playlists[0].sourceTags['lx:kg:kg'], 2);
    expect(pl.playlists[0].totalDurationSec, 400);

    final one = engine.plan(
      document: _doc([
        const XyInspectOp(
          scope: 'playlist',
          playlist: 'A',
          where: XySongFilter(artistContains: '周杰伦'),
          limit: 1,
        ),
      ]),
      snapshot: snap,
    );
    final r = one.inspections.single;
    expect(r.scope, 'playlist');
    expect(r.playlistName, 'A');
    expect(r.matchedCount, 3);
    expect(r.songs, hasLength(1));
    expect(r.truncated, isTrue);
    expect(r.totalDurationSec, 400);

    final fav = engine
        .plan(
          document: _doc([const XyInspectOp(scope: 'favorites', limit: 1)]),
          snapshot: snap,
        )
        .inspections
        .single;
    expect(fav.scope, 'favorites');
    expect(fav.playlistName, '我喜欢');
    expect(fav.matchedCount, 2);
    expect(fav.songs, hasLength(1));
    expect(fav.truncated, isTrue);
  });

  test('keep_songs 保留匹配并可限制数量，无匹配时报错', () {
    final a = testSong('1', title: '晴天');
    final b = testSong('2', title: '夜曲');
    final c = testSong('3', title: '晴天 Live');
    final snap = testSnapshot([
      testPlaylist('local:x', 'X', [a, b, c]),
    ]);
    final plan = engine.plan(
      document: _doc([
        const XyKeepSongsOp(
          playlist: 'X',
          where: XySongFilter(titleContains: '晴天'),
          limit: 1,
        ),
      ]),
      snapshot: snap,
    );
    expect(plan.ok, isTrue);
    expect(plan.changes.single.after.songs.map((s) => s.id), ['1']);

    final noMatch = engine.plan(
      document: _doc([
        const XyKeepSongsOp(
          playlist: 'X',
          where: XySongFilter(titleContains: '不存在'),
        ),
      ]),
      snapshot: snap,
    );
    expect(noMatch.ok, isFalse);
  });

  test('clear / trim / move / restore_order', () {
    final a = testSong('1', title: 'A');
    final b = testSong('2', title: 'B');
    final c = testSong('3', title: 'C');
    final d = testSong('4', title: 'D');
    final snap = testSnapshot([
      testPlaylist('local:x', 'X', [a, b, c]),
      testPlaylist('local:y', 'Y', [d]),
    ]);
    final clear = engine.plan(
      document: _doc([const XyClearOp(playlist: 'X')]),
      snapshot: snap,
    );
    expect(clear.changes.single.after.songCount, 0);

    final trimStart = engine.plan(
      document: _doc([const XyTrimOp(playlist: 'X', keep: 2)]),
      snapshot: snap,
    );
    expect(trimStart.changes.single.after.songs.map((s) => s.id), ['1', '2']);

    final trimEnd = engine.plan(
      document: _doc([const XyTrimOp(playlist: 'X', keep: 2, from: 'end')]),
      snapshot: snap,
    );
    expect(trimEnd.changes.single.after.songs.map((s) => s.id), ['2', '3']);

    final move = engine.plan(
      document: _doc([
        const XyMoveOp(
          playlist: 'X',
          where: XySongFilter(titleEquals: 'C'),
          position: 1,
        ),
      ]),
      snapshot: snap,
    );
    expect(move.changes.single.after.songs.map((s) => s.id), ['3', '1', '2']);

    final restore = engine.plan(
      document: _doc([
        const XyReverseOp(playlist: 'X'),
        const XyAppendOp(playlist: 'X', sources: ['Y']),
        const XyRestoreOrderOp(playlist: 'X'),
      ]),
      snapshot: snap,
    );
    expect(
      restore.ok,
      isTrue,
      reason: restore.errors.map((e) => e.message).join('; '),
    );
    expect(restore.changes.last.after.songs.map((s) => s.id), [
      '1',
      '2',
      '3',
      '4',
    ]);
  });

  test('split 按歌手拆分并自动生成不重名歌单', () {
    final a = testSong('1', title: 'A1', artist: '歌手甲');
    final b = testSong('2', title: 'B1', artist: '歌手乙');
    final c = testSong('3', title: 'A2', artist: '歌手甲');
    final snap = testSnapshot([
      testPlaylist('local:x', 'X', [a, b, c]),
      testPlaylist('local:existing', 'X · 歌手甲', const []),
    ]);
    var i = 0;
    final plan = engine.plan(
      document: _doc([const XySplitOp(playlist: 'X', by: 'artist')]),
      snapshot: snap,
      idFactory: (_) => 'local:new:${i++}',
    );
    expect(plan.ok, isTrue);
    expect(plan.changes, hasLength(2));
    expect(plan.changes[0].after.name, 'X · 歌手甲 (2)');
    expect(plan.changes[0].after.songCount, 2);
    expect(plan.changes[1].after.name, 'X · 歌手乙');
    expect(plan.changes[1].after.songCount, 1);
  });

  test('export 输出 M3U 与 JSON 且不产生变更', () {
    final a = testSong('1', title: '晴天', artist: '周杰伦', album: '叶惠美');
    final snap = testSnapshot([
      testPlaylist('local:x', 'X', [a]),
    ]);
    final m3u = engine.plan(
      document: _doc([const XyExportOp(playlist: 'X')]),
      snapshot: snap,
    );
    expect(m3u.hasChanges, isFalse);
    expect(m3u.inspections.single.exportText, contains('#EXTM3U'));
    expect(m3u.inspections.single.exportText, contains('周杰伦 - 晴天'));

    final json = engine.plan(
      document: _doc([const XyExportOp(playlist: 'X', format: 'json')]),
      snapshot: snap,
    );
    final decoded =
        jsonDecode(json.inspections.single.exportText!) as Map<String, dynamic>;
    expect(decoded['name'], 'X');
    expect((decoded['songs'] as List).single['title'], '晴天');
  });

  test('favorite_add / favorite_remove 仅修改收藏并支持撤销前状态', () {
    final fav = testSong('9', title: '旧收藏');
    final a = testSong('1', title: '晴天');
    final b = testSong('2', title: '夜曲');
    final snap = testSnapshot(
      [
        testPlaylist('local:x', 'X', [a, b]),
      ],
      favoriteSongs: [fav],
    );
    final add = engine.plan(
      document: _doc([
        const XyFavoriteAddOp(
          sources: ['X'],
          where: XySongFilter(titleContains: '晴天'),
        ),
      ]),
      snapshot: snap,
    );
    expect(add.ok, isTrue);
    expect(add.canApply, isTrue);
    expect(add.changes, isEmpty);
    expect(add.favoritesChanged, isTrue);
    expect(add.favoriteSongsAfter.map((s) => s.id), ['1', '9']);

    final remove = engine.plan(
      document: _doc([
        const XyFavoriteRemoveOp(where: XySongFilter(titleContains: '旧')),
      ]),
      snapshot: snap,
    );
    expect(remove.favoritesChanged, isTrue);
    expect(remove.favoriteSongsAfter.map((s) => s.id), isEmpty);
  });

  test('identity 跨来源去重：同版本合并，Live 版本保留', () {
    final studio1 = testSong(
      '1',
      title: '晴天',
      artist: '周杰伦',
      sourceTag: 'lx:kg:kg',
    );
    final studio2 = testSong(
      '2',
      title: '晴天',
      artist: '周杰伦',
      sourceTag: 'yd:MiguMusicClient:migu',
    );
    final live = testSong(
      '3',
      title: '晴天 (Live)',
      artist: '周杰伦',
      sourceTag: 'kugou',
    );
    final snap = testSnapshot([
      testPlaylist('local:a', 'A', [studio1, live]),
      testPlaylist('local:b', 'B', [studio2]),
    ]);
    final exact = engine.plan(
      document: _doc([
        const XyMergeOp(sources: ['A', 'B'], target: 'M', dedupe: true),
      ]),
      snapshot: snap,
      idFactory: (_) => 'local:new',
    );
    expect(exact.changes.single.after.songCount, 3);

    final identity = engine.plan(
      document: _doc([
        const XyMergeOp(
          sources: ['A', 'B'],
          target: 'M',
          dedupe: true,
          match: 'identity',
        ),
      ]),
      snapshot: snap,
      idFactory: (_) => 'local:new',
    );
    expect(identity.changes.single.after.songs.map((s) => s.id), ['1', '3']);
  });

  test('多字段排序按主键与次键排序', () {
    final a = testSong(
      '1',
      title: 'B',
      artist: 'A',
      duration: const Duration(seconds: 100),
    );
    final b = testSong(
      '2',
      title: 'A',
      artist: 'A',
      duration: const Duration(seconds: 300),
    );
    final c = testSong(
      '3',
      title: 'C',
      artist: 'B',
      duration: const Duration(seconds: 200),
    );
    final snap = testSnapshot([
      testPlaylist('local:x', 'X', [a, b, c]),
    ]);
    final plan = engine.plan(
      document: _doc([
        const XySortOp(
          playlist: 'X',
          field: XySortField.artist,
          keys: [
            XySortKey(field: XySortField.artist),
            XySortKey(field: XySortField.duration, descending: true),
          ],
        ),
      ]),
      snapshot: snap,
    );
    expect(plan.changes.single.after.songs.map((s) => s.id), ['2', '1', '3']);
  });
}
