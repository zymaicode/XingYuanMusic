import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_models.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_engine.dart';
import 'xy_instruction_test_helpers.dart';

XyInstructionDocument _doc(List<XyInstructionOp> ops) =>
    XyInstructionDocument(version: 1, intent: 'test', ops: ops);

void main() {
  const engine = XyInstructionEngine();

  test('merge 新建歌单并按 id+sourceTag 精确去重，保留首次顺序', () {
    final kg = testSong('1', title: '晴天', sourceTag: 'lx:kg:kg');
    final lin = testSong(
      '1',
      title: '晴天',
      sourceTag: 'yd:MiguMusicClient:migu',
    );
    final other = testSong('2', title: '夜曲');
    final snap = testSnapshot([
      testPlaylist('local:a', 'A', [kg, other]),
      testPlaylist('local:b', 'B', [kg, lin]),
    ]);
    final plan = engine.plan(
      document: _doc([
        const XyMergeOp(sources: ['A', 'B'], target: '合并结果', dedupe: true),
      ]),
      snapshot: snap,
      idFactory: (_) => 'local:new-1',
    );
    expect(plan.canApply, isTrue);
    expect(plan.changes, hasLength(1));
    final diff = plan.changes.single;
    expect(diff.kind, XyDiffKind.create);
    expect(diff.before, isNull);
    expect(diff.after.id, 'local:new-1');
    expect(diff.after.name, '合并结果');
    expect(diff.after.songCount, 3);
    expect(diff.after.songs.map((s) => s.title), ['晴天', '夜曲', '晴天']);
    expect(diff.after.songs[0].sourceTag, 'lx:kg:kg');
    expect(diff.after.songs[2].sourceTag, 'yd:MiguMusicClient:migu');
    expect(diff.after.ownerAccount, snap.currentAccount);
    expect(plan.upserts, hasLength(1));
  });

  test('merge dedupe=false 保留重复；目标重名或来源不存在时报错', () {
    final s1 = testSong('1');
    final snap = testSnapshot([
      testPlaylist('local:a', 'A', [s1]),
      testPlaylist('local:b', 'B', [s1]),
      testPlaylist('local:c', '已存在', const []),
    ]);
    final keep = engine.plan(
      document: _doc([
        const XyMergeOp(sources: ['A', 'B'], target: '新歌单', dedupe: false),
      ]),
      snapshot: snap,
      idFactory: (_) => 'local:new',
    );
    expect(keep.changes.single.after.songs, hasLength(2));

    final exists = engine.plan(
      document: _doc([
        const XyMergeOp(sources: ['A'], target: '已存在', dedupe: true),
      ]),
      snapshot: snap,
      idFactory: (_) => 'local:new',
    );
    expect(exists.ok, isFalse);
    expect(exists.canApply, isFalse);

    final missing = engine.plan(
      document: _doc([
        const XyMergeOp(sources: ['不存在'], target: '新歌单', dedupe: true),
      ]),
      snapshot: snap,
      idFactory: (_) => 'local:new',
    );
    expect(missing.ok, isFalse);
  });

  test('dedupe 原地去重且保留首次出现；没有变化时无 diff', () {
    final a = testSong('1', title: 'A');
    final b = testSong('2', title: 'B');
    final snap = testSnapshot([
      testPlaylist('local:x', 'X', [a, b, a]),
      testPlaylist('local:y', 'Y', [a, b]),
    ]);
    final plan = engine.plan(
      document: _doc([const XyDedupeOp(playlist: 'X')]),
      snapshot: snap,
    );
    expect(plan.changes, hasLength(1));
    expect(plan.changes.single.kind, XyDiffKind.update);
    expect(plan.changes.single.after.songs, hasLength(2));
    expect(plan.changes.single.before!.songs, hasLength(3));
    expect(plan.changes.single.removedSongs, hasLength(1));

    final noop = engine.plan(
      document: _doc([const XyDedupeOp(playlist: 'Y')]),
      snapshot: snap,
    );
    expect(noop.ok, isTrue);
    expect(noop.changes, isEmpty);
    expect(noop.canApply, isFalse);
  });

  test('rename 与 sort；保护虚拟歌单与重名报错', () {
    final a = testSong('1', title: 'B', duration: const Duration(seconds: 100));
    final b = testSong('2', title: 'A', duration: const Duration(seconds: 300));
    final c = testSong('3', title: 'C', duration: const Duration(seconds: 200));
    final snap = testSnapshot([
      testPlaylist('local:x', 'X', [a, b, c]),
      testPlaylist('local:y', 'Y', const []),
      testPlaylist('sys:favorite', '我喜欢', const []),
    ]);
    final rename = engine.plan(
      document: _doc([const XyRenameOp(playlist: 'X', newName: 'X2')]),
      snapshot: snap,
    );
    expect(rename.changes.single.kind, XyDiffKind.rename);
    expect(rename.changes.single.after.name, 'X2');

    final conflict = engine.plan(
      document: _doc([const XyRenameOp(playlist: 'X', newName: 'Y')]),
      snapshot: snap,
    );
    expect(conflict.ok, isFalse);

    final protected = engine.plan(
      document: _doc([const XyRenameOp(playlist: '我喜欢', newName: '新名字')]),
      snapshot: snap,
    );
    expect(protected.ok, isFalse);

    final sort = engine.plan(
      document: _doc([
        const XySortOp(
          playlist: 'X',
          field: XySortField.title,
          descending: false,
        ),
      ]),
      snapshot: snap,
    );
    expect(sort.changes.single.after.songs.map((s) => s.title), [
      'A',
      'B',
      'C',
    ]);

    final sortDuration = engine.plan(
      document: _doc([
        const XySortOp(
          playlist: 'X',
          field: XySortField.duration,
          descending: true,
        ),
      ]),
      snapshot: snap,
    );
    expect(sortDuration.changes.single.after.songs.map((s) => s.id), [
      '2',
      '3',
      '1',
    ]);
  });

  test('歌单重名冲突与后续 op 引用新建歌单', () {
    final s1 = testSong('1');
    final dupSnap = testSnapshot([
      testPlaylist('local:a', 'A', [s1]),
      testPlaylist('local:a2', 'A', [s1]),
    ]);
    final dup = engine.plan(
      document: _doc([
        const XyMergeOp(sources: ['A'], target: 'T', dedupe: true),
      ]),
      snapshot: dupSnap,
      idFactory: (_) => 'local:new',
    );
    expect(dup.ok, isFalse);

    final snap = testSnapshot([
      testPlaylist('local:a', 'A', [s1]),
    ]);
    final chain = engine.plan(
      document: _doc([
        const XyMergeOp(sources: ['A'], target: '临时', dedupe: true),
        const XyRenameOp(playlist: '临时', newName: '最终'),
      ]),
      snapshot: snap,
      idFactory: (_) => 'local:new',
    );
    expect(chain.ok, isTrue);
    expect(chain.changes, hasLength(1));
    expect(chain.changes.single.kind, XyDiffKind.create);
    expect(chain.changes.single.after.name, '最终');
  });

  test('create/append/remove_songs/extract/reverse/shuffle/delete 组合执行', () {
    final s1 = testSong(
      '1',
      title: '晴天',
      artist: '周杰伦',
      album: '叶惠美',
      sourceTag: 'lx:kg:kg',
      duration: const Duration(seconds: 269),
    );
    final s2 = testSong(
      '2',
      title: '晴天 (Live)',
      artist: '周杰伦',
      album: '演唱会',
      sourceTag: 'yd:QQMusicClient:qq',
      duration: const Duration(seconds: 280),
    );
    final s3 = testSong(
      '3',
      title: '夜曲',
      artist: '周杰伦',
      album: '十一月的萧邦',
      sourceTag: 'lx:kg:kg',
      duration: const Duration(seconds: 226),
    );
    final s4 = testSong(
      '4',
      title: '稻香',
      artist: '周杰伦',
      album: '魔杰座',
      sourceTag: 'lx:kg:kg',
      duration: const Duration(seconds: 223),
    );
    final snap = testSnapshot([
      testPlaylist('local:a', 'A', [s1, s2, s3]),
      testPlaylist('local:b', 'B', [s3, s4]),
    ]);
    var seq = 0;
    final plan = engine.plan(
      document: _doc([
        const XyCreateOp(target: '临时空歌单', description: '说明'),
        const XyAppendOp(
          playlist: 'A',
          sources: ['B'],
          where: XySongFilter(titleContains: '稻'),
        ),
        const XyRemoveSongsOp(
          playlist: 'A',
          where: XySongFilter(titleContains: 'live'),
        ),
        const XyExtractOp(
          source: 'A',
          target: '晴天合集',
          where: XySongFilter(artistEquals: '周杰伦'),
        ),
        const XyReverseOp(playlist: 'A'),
        const XyShuffleOp(playlist: 'A', seed: 42),
        const XyDeleteOp(playlist: 'B'),
      ]),
      snapshot: snap,
      idFactory: (_) => 'local:new-${++seq}',
    );
    expect(
      plan.ok,
      isTrue,
      reason: plan.errors.map((e) => e.message).join('; '),
    );
    final a = plan.changes.firstWhere((c) => c.after.name == 'A');
    final expected = <dynamic>[s4, s3, s1]..shuffle(Random(42));
    expect(
      a.after.songs.map((s) => s.id).toList(),
      expected.map((s) => s.id).toList(),
    );
    final extracted = plan.changes.firstWhere((c) => c.after.name == '晴天合集');
    expect(extracted.kind, XyDiffKind.create);
    expect(extracted.after.songs.map((s) => s.id), ['1', '3', '4']);
    final createdEmpty = plan.changes.firstWhere(
      (c) => c.after.name == '临时空歌单',
    );
    expect(createdEmpty.after.description, '说明');
    expect(createdEmpty.after.songCount, 0);
    final deleted = plan.changes.firstWhere((c) => c.kind == XyDiffKind.delete);
    expect(deleted.before!.name, 'B');
    expect(deleted.afterCount, 0);
    expect(plan.upserts.map((p) => p.name), isNot(contains('B')));
    expect(plan.resultingPlaylists.map((p) => p.name), isNot(contains('B')));
  });

  test('筛选条件大小写/来源/时长匹配与 no-op 警告', () {
    final a = testSong(
      '1',
      title: 'Hello World',
      artist: 'Artist A',
      album: 'Album X',
      sourceTag: 'yd:QQMusicClient:qq',
      duration: const Duration(seconds: 240),
    );
    final b = testSong(
      '2',
      title: 'Other',
      artist: 'Artist B',
      album: 'Album Y',
      sourceTag: 'lx:kg:kg',
      duration: const Duration(seconds: 90),
    );
    final snap = testSnapshot([
      testPlaylist('local:a', 'A', [a, b]),
    ]);
    final match = engine.plan(
      document: _doc([
        const XyExtractOp(
          source: 'A',
          target: '筛选',
          where: XySongFilter(
            titleContains: 'hello',
            artistContains: 'artist a',
            albumEquals: 'album x',
            sourceTag: 'yd:QQMusicClient:qq',
            minDurationSec: 200,
            maxDurationSec: 300,
          ),
        ),
      ]),
      snapshot: snap,
      idFactory: (_) => 'local:new',
    );
    expect(match.ok, isTrue);
    expect(match.changes.single.after.songs.map((s) => s.id), ['1']);
    final noMatch = engine.plan(
      document: _doc([
        const XyRemoveSongsOp(
          playlist: 'A',
          where: XySongFilter(titleContains: '不存在'),
        ),
      ]),
      snapshot: snap,
    );
    expect(noMatch.ok, isTrue);
    expect(noMatch.changes, isEmpty);
    expect(noMatch.warnings, isNotEmpty);
  });

  test('source_tag 与摘要一致：空 sourceTag 归一为 kugou', () {
    final kg = testSong('1', title: '默认来源', sourceTag: null);
    final snap = testSnapshot([
      testPlaylist('local:a', 'A', [kg]),
    ]);
    final plan = engine.plan(
      document: _doc([
        const XyExtractOp(
          source: 'A',
          target: '酷狗来源',
          where: XySongFilter(sourceTag: 'kugou'),
        ),
      ]),
      snapshot: snap,
      idFactory: (_) => 'local:new',
    );
    expect(
      plan.ok,
      isTrue,
      reason: plan.errors.map((e) => e.message).join('; '),
    );
    expect(plan.changes.single.after.songs.single.id, '1');
  });

  test('引擎直接调用边界：空 where、空来源与非法 limit', () {
    final s = testSong('1');
    final snap = testSnapshot([
      testPlaylist('local:a', 'A', [s]),
    ]);
    expect(
      engine
          .plan(
            document: _doc([
              const XyRemoveSongsOp(playlist: 'A', where: XySongFilter()),
            ]),
            snapshot: snap,
          )
          .ok,
      isFalse,
    );
    expect(
      engine
          .plan(
            document: _doc([const XyMergeOp(sources: [], target: 'T')]),
            snapshot: snap,
            idFactory: (_) => 'local:n',
          )
          .ok,
      isFalse,
    );
    expect(
      engine
          .plan(
            document: _doc([
              const XyAppendOp(playlist: 'A', sources: ['A'], limit: 0),
            ]),
            snapshot: snap,
          )
          .ok,
      isFalse,
    );
  });

  test('引擎健壮性：重复来源、自追加、删除受保护歌单、空提取与超限来源', () {
    final s = testSong('1');
    final snap = testSnapshot([
      testPlaylist('local:a', 'A', [s]),
      testPlaylist('sys:favorite', '我喜欢', [s]),
    ]);
    expect(
      engine
          .plan(
            document: _doc([
              const XyMergeOp(sources: ['A', 'A'], target: 'T'),
            ]),
            snapshot: snap,
            idFactory: (_) => 'local:n',
          )
          .ok,
      isFalse,
    );
    expect(
      engine
          .plan(
            document: _doc([
              const XyAppendOp(playlist: 'A', sources: ['A']),
            ]),
            snapshot: snap,
          )
          .ok,
      isFalse,
    );
    expect(
      engine
          .plan(
            document: _doc([const XyDeleteOp(playlist: '我喜欢')]),
            snapshot: snap,
          )
          .ok,
      isFalse,
    );
    expect(
      engine
          .plan(
            document: _doc([
              const XyExtractOp(
                source: 'A',
                target: 'T',
                where: XySongFilter(titleContains: '无'),
              ),
            ]),
            snapshot: snap,
            idFactory: (_) => 'local:n',
          )
          .ok,
      isFalse,
    );
    final tooMany = List.generate(21, (i) => 'P$i');
    expect(
      engine
          .plan(
            document: _doc([XyMergeOp(sources: tooMany, target: 'T')]),
            snapshot: snap,
            idFactory: (_) => 'local:n',
          )
          .ok,
      isFalse,
    );
  });
}
