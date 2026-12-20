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
}
