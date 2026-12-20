import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_models.dart';
import 'package:md3music/services/xy_instruction/xy_instruction_parser.dart';

void main() {
  const parser = XyInstructionParser();

  test('解析 Markdown 代码围栏与前后说明文字', () {
    const raw = '''
请把歌单合并一下：
```json
{
  "version": 1,
  "intent": "merge_playlists",
  "ops": [
    {"op": "merge", "sources": ["歌单A", "歌单B"], "target": "合并结果", "dedupe": true}
  ]
}
```
''';
    final r = parser.parse(raw);
    expect(r.ok, isTrue, reason: r.issues.map((e) => e.message).join('; '));
    expect(r.document!.intent, 'merge_playlists');
    expect(r.document!.ops, hasLength(1));
    final op = r.document!.ops.first as XyMergeOp;
    expect(op.sources, <String>['歌单A', '歌单B']);
    expect(op.target, '合并结果');
    expect(op.dedupe, isTrue);
  });

  test('解析 dedupe / rename / sort 操作', () {
    const raw = '''
{
  "version": 1,
  "intent": "tidy",
  "ops": [
    {"op": "dedupe", "playlist": "A"},
    {"op": "rename", "playlist": "B", "newName": "B2"},
    {"op": "sort", "playlist": "C", "by": "title", "order": "desc"}
  ]
}
''';
    final r = parser.parse(raw);
    expect(r.ok, isTrue, reason: r.issues.map((e) => e.message).join('; '));
    expect(r.document!.ops, hasLength(3));
    expect(r.document!.ops[0], isA<XyDedupeOp>());
    expect((r.document!.ops[1] as XyRenameOp).newName, 'B2');
    final sort = r.document!.ops[2] as XySortOp;
    expect(sort.field, XySortField.title);
    expect(sort.descending, isTrue);
  });

  test('非法 JSON、版本、未知 op 与字段错误清晰返回', () {
    expect(parser.parse('not json').ok, isFalse);
    final version = parser.parse('{"version":2,"intent":"x","ops":[]}');
    expect(version.ok, isFalse);
    expect(version.issues.any((e) => e.path.contains('version')), isTrue);

    final unknown = parser.parse(
      '{"version":1,"intent":"x","ops":[{"op":"delete_all"}]}',
    );
    expect(unknown.ok, isFalse);
    expect(unknown.issues.any((e) => e.opIndex == 0), isTrue);

    final extra = parser.parse(
      '{"version":1,"intent":"x","ops":[{"op":"rename","playlist":"A","newName":"B","extra":1}]}',
    );
    expect(extra.ok, isTrue);

    final missing = parser.parse(
      '{"version":1,"intent":"x","ops":[{"op":"merge","sources":[],"target":"T"}]}',
    );
    expect(missing.ok, isFalse);
  });

  test('兼容网页 AI 常见变体：字符串版本、顶层 target、字符串布尔、单来源与附加字段', () {
    final r = parser.parse('''
```json
{
  "version": "1",
  "intent": "merge_playlists",
  "target": "合并结果",
  "explanation": "这是解释字段，不应导致失败",
  "ops": [
    {"op": "merge", "sources": "歌单A", "dedupe": "true", "note": "附加说明"}
  ]
}
```
''');
    expect(r.ok, isTrue, reason: r.issues.map((e) => e.message).join('; '));
    final merge = r.document!.ops.single as XyMergeOp;
    expect(merge.sources, <String>['歌单A']);
    expect(merge.target, '合并结果');
    expect(merge.dedupe, isTrue);
  });

  test('拒绝空 ops、非布尔 dedupe 和非法 sort 字段', () {
    expect(parser.parse('{"version":1,"intent":"x","ops":[]}').ok, isFalse);
    expect(
      parser
          .parse(
            '{"version":1,"intent":"x","ops":[{"op":"merge","sources":["A"],"target":"T","dedupe":"yes"}]}',
          )
          .ok,
      isFalse,
    );
    expect(
      parser
          .parse(
            '{"version":1,"intent":"x","ops":[{"op":"sort","playlist":"A","by":"year"}]}',
          )
          .ok,
      isFalse,
    );
  });

  test(
    '解析 create/delete/append/remove_songs/extract/reverse/shuffle 与 where 筛选',
    () {
      const raw = '''
{
  "version": 1,
  "intent": "full_feature",
  "ops": [
    {"op": "create", "target": "新歌单", "description": "说明"},
    {"op": "delete", "playlist": "旧歌单"},
    {"op": "append", "playlist": "目标", "sources": ["来源A", "来源B"], "where": {"title_contains": "Live", "min_duration": 60, "max_duration": 300}, "dedupe": false, "limit": 10},
    {"op": "remove_songs", "playlist": "目标", "where": {"artist_equals": "周杰伦", "source_tag_prefix": "yd:"}, "limit": 5},
    {"op": "extract", "source": "目标", "target": "筛选结果", "where": {"album_contains": "叶惠美", "source_tag": "lx:kg:kg"}},
    {"op": "reverse", "playlist": "目标"},
    {"op": "shuffle", "playlist": "目标", "seed": 42}
  ]
}
''';
      final r = parser.parse(raw);
      expect(r.ok, isTrue, reason: r.issues.map((e) => e.message).join('; '));
      expect(r.document!.ops, hasLength(7));
      expect(r.document!.ops[0], isA<XyCreateOp>());
      expect((r.document!.ops[0] as XyCreateOp).description, '说明');
      expect(r.document!.ops[1], isA<XyDeleteOp>());
      final append = r.document!.ops[2] as XyAppendOp;
      expect(append.sources, <String>['来源A', '来源B']);
      expect(append.where!.titleContains, 'Live');
      expect(append.where!.minDurationSec, 60);
      expect(append.where!.maxDurationSec, 300);
      expect(append.dedupe, isFalse);
      expect(append.limit, 10);
      final remove = r.document!.ops[3] as XyRemoveSongsOp;
      expect(remove.where.artistEquals, '周杰伦');
      expect(remove.where.sourceTagPrefix, 'yd:');
      expect(remove.limit, 5);
      final extract = r.document!.ops[4] as XyExtractOp;
      expect(extract.where!.albumContains, '叶惠美');
      expect(extract.where!.sourceTag, 'lx:kg:kg');
      expect(r.document!.ops[5], isA<XyReverseOp>());
      expect((r.document!.ops[6] as XyShuffleOp).seed, 42);
    },
  );

  test('健壮性：拒绝重复/超量来源、空筛选、非法时长、控制字符与超限输入', () {
    expect(
      parser
          .parse(
            '{"version":1,"intent":"x","ops":[{"op":"merge","sources":["A","A"],"target":"T"}]}',
          )
          .ok,
      isFalse,
    );
    final many = List.generate(21, (i) => '"P$i"').join(',');
    expect(
      parser
          .parse(
            '{"version":1,"intent":"x","ops":[{"op":"merge","sources":[$many],"target":"T"}]}',
          )
          .ok,
      isFalse,
    );
    expect(
      parser
          .parse(
            '{"version":1,"intent":"x","ops":[{"op":"remove_songs","playlist":"A","where":{}}]}',
          )
          .ok,
      isFalse,
    );
    expect(
      parser
          .parse(
            '{"version":1,"intent":"x","ops":[{"op":"remove_songs","playlist":"A","where":{"min_duration":300,"max_duration":100}}]}',
          )
          .ok,
      isFalse,
    );
    expect(
      parser
          .parse(
            '{"version":1,"intent":"x","ops":[{"op":"append","playlist":"A","sources":["B","B"]}]}',
          )
          .ok,
      isFalse,
    );
    expect(
      parser
          .parse(
            '{"version":1,"intent":"x","ops":[{"op":"sort","playlist":"A","by":"title","order":"random"}]}',
          )
          .ok,
      isFalse,
    );

    final tooLong = List.filled(kXyInstructionMaxRawLength + 1, 'a').join();
    final longResult = parser.parse(tooLong);
    expect(longResult.ok, isFalse);
    expect(longResult.issues.first.message, contains('256 KB'));

    final deep =
        '{"version":1,"intent":"x","ops":[{"op":"rename","playlist":"A","newName":"B","extra":${List.filled(40, '[').join()}${List.filled(40, ']').join()}}]}';
    final deepResult = parser.parse(deep);
    expect(deepResult.ok, isFalse);
    expect(deepResult.issues.first.message, contains('嵌套层级'));

    const control =
        r'{"version":1,"intent":"x","ops":[{"op":"rename","playlist":"AB","newName":"C"}]}';
    expect(parser.parse(control).ok, isFalse);
  });

  test('兼容 op 名称大小写与首尾空格', () {
    final r = parser.parse(
      '{"version":1,"intent":"x","ops":[{"op":" Merge ","sources":["A"],"target":"T"}]}',
    );
    expect(r.ok, isTrue, reason: r.issues.map((e) => e.message).join('; '));
    expect(r.document!.ops.single, isA<XyMergeOp>());
  });

  test('畸形输入只返回错误，不抛出异常', () {
    const inputs = <String>[
      '',
      '   ',
      '{',
      '}',
      '[]',
      'null',
      '{"version":1}',
      '{"version":1,"intent":"x"}',
      '{"version":1,"intent":"x","ops":null}',
      '{"version":1,"intent":"x","ops":[null]}',
      '{"version":1,"intent":"x","ops":[{"op":123}]}',
      '{"version":1,"intent":"x","ops":[{"op":"sort","playlist":"A","by":123}]}',
      '{"version":1,"intent":"x","ops":[{"op":"append","playlist":"A","sources":{}}]}',
      '{"version":1,"intent":"x","ops":[{"op":"remove_songs","playlist":"A","where":[]}]}',
      '{"version":1,"intent":"x","ops":[{"op":"shuffle","playlist":"A","seed":-1}]}',
      '{"version":1,"intent":"x","ops":[{"op":"merge","sources":"","target":"T"}]}',
      '{"version":1,"intent":"x","ops":[{"op":"create","target":"A\u0000B"}]}',
      '{"version":1,"intent":"x","ops":[{"op":"merge","sources":["A"],"target":"T","dedupe":[]}]}',
      '说明文字 {"broken": [1,2,} 后面还有说明',
    ];
    for (final input in inputs) {
      late XyParseResult r;
      expect(() => r = parser.parse(input), returnsNormally, reason: input);
      expect(r.ok, isFalse, reason: input);
    }
  });
}
