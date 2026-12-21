import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_models.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_parser.dart';

void main() {
  const parser = XyInstructionParser();

  test('解析新操作、筛选扩展与多字段排序', () {
    const raw = r'''
{
  "version": 1,
  "intent": "advanced",
  "ops": [
    {"op": "inspect", "scope": "playlist", "playlist": "A", "where": {"title_contains": "晴", "any": [{"artist_contains": "周"}, {"artist_contains": "林"}]}, "limit": 10},
    {"op": "list"},
    {"op": "keep_songs", "playlist": "A", "where": {"source_tag_in": ["kugou", "lx:kg:kg"], "title_not_contains": "Live"}},
    {"op": "clear", "playlist": "A"},
    {"op": "move", "playlist": "A", "where": {"title_equals": "晴天"}, "position": 2},
    {"op": "restore_order", "playlist": "A"},
    {"op": "trim", "playlist": "A", "keep": 5, "from": "end"},
    {"op": "split", "playlist": "A", "by": "artist", "targetPrefix": "分组-"},
    {"op": "export", "playlist": "A", "format": "json"},
    {"op": "favorite_add", "sources": "A", "where": {"artist_not_contains": "翻唱"}, "limit": 3},
    {"op": "favorite_remove", "where": {"album_not_contains": "伴奏"}},
    {"op": "sort", "playlist": "A", "fields": [{"by": "artist", "order": "asc"}, {"by": "duration", "order": "desc"}]},
    {"op": "merge", "sources": ["A", "B"], "target": "M", "match": "identity"},
    {"op": "dedupe", "playlist": "A", "match": "title_artist"}
  ]
}
''';
    final r = parser.parse(raw);
    expect(r.ok, isTrue, reason: r.issues.map((e) => e.message).join('; '));
    expect(r.document!.ops, hasLength(14));
    final inspect = r.document!.ops[0] as XyInspectOp;
    expect(inspect.scope, 'playlist');
    expect(inspect.playlist, 'A');
    expect(inspect.limit, 10);
    expect(inspect.where!.any, hasLength(2));
    expect((r.document!.ops[1] as XyInspectOp).scope, 'playlists');
    final keep = r.document!.ops[2] as XyKeepSongsOp;
    expect(keep.where.sourceTagIn, ['kugou', 'lx:kg:kg']);
    expect(keep.where.titleNotContains, 'Live');
    expect(r.document!.ops[3], isA<XyClearOp>());
    final move = r.document!.ops[4] as XyMoveOp;
    expect(move.position, 2);
    expect(r.document!.ops[5], isA<XyRestoreOrderOp>());
    final trim = r.document!.ops[6] as XyTrimOp;
    expect(trim.keep, 5);
    expect(trim.from, 'end');
    final split = r.document!.ops[7] as XySplitOp;
    expect(split.by, 'artist');
    expect(split.targetPrefix, '分组-');
    expect((r.document!.ops[8] as XyExportOp).format, 'json');
    final favAdd = r.document!.ops[9] as XyFavoriteAddOp;
    expect(favAdd.sources, ['A']);
    expect(favAdd.limit, 3);
    expect(r.document!.ops[10], isA<XyFavoriteRemoveOp>());
    final sort = r.document!.ops[11] as XySortOp;
    expect(sort.keys, hasLength(2));
    expect(sort.keys[0].field, XySortField.artist);
    expect(sort.keys[1].descending, isTrue);
    expect((r.document!.ops[12] as XyMergeOp).match, 'identity');
    expect((r.document!.ops[13] as XyDedupeOp).match, 'identity');
  });

  test('新操作与筛选器的非法输入被拒绝', () {
    final cases = <String>[
      '{"version":1,"intent":"x","ops":[{"op":"inspect","scope":"bad"}]}',
      '{"version":1,"intent":"x","ops":[{"op":"inspect","scope":"playlists","where":{"title_contains":"x"}}]}',
      '{"version":1,"intent":"x","ops":[{"op":"inspect","scope":"playlist"}]}',
      '{"version":1,"intent":"x","ops":[{"op":"keep_songs","playlist":"A"}]}',
      '{"version":1,"intent":"x","ops":[{"op":"move","playlist":"A","where":{"title_contains":"x"},"position":0}]}',
      '{"version":1,"intent":"x","ops":[{"op":"trim","playlist":"A","keep":-1}]}',
      '{"version":1,"intent":"x","ops":[{"op":"trim","playlist":"A","keep":1,"from":"middle"}]}',
      '{"version":1,"intent":"x","ops":[{"op":"split","playlist":"A","by":"title"}]}',
      '{"version":1,"intent":"x","ops":[{"op":"export","playlist":"A","format":"xml"}]}',
      '{"version":1,"intent":"x","ops":[{"op":"favorite_add"}]}',
      '{"version":1,"intent":"x","ops":[{"op":"favorite_remove"}]}',
      '{"version":1,"intent":"x","ops":[{"op":"dedupe","playlist":"A","match":"fuzzy"}]}',
      '{"version":1,"intent":"x","ops":[{"op":"sort","playlist":"A","fields":[]}]}',
      '{"version":1,"intent":"x","ops":[{"op":"sort","playlist":"A","fields":[{"by":"bad"}]}]}',
      '{"version":1,"intent":"x","ops":[{"op":"keep_songs","playlist":"A","where":{"any":[]}}]}',
      '{"version":1,"intent":"x","ops":[{"op":"keep_songs","playlist":"A","where":{"any":[{"title_contains":"x","any":[{"artist_contains":"y"}]}]}}]}',
      '{"version":1,"intent":"x","ops":[{"op":"keep_songs","playlist":"A","where":{"source_tag_in":[]}}]}',
    ];
    for (final raw in cases) {
      final r = parser.parse(raw);
      expect(r.ok, isFalse, reason: raw);
    }
  });
}
