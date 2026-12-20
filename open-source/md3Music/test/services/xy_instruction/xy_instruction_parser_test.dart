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
    expect(extra.ok, isFalse);

    final missing = parser.parse(
      '{"version":1,"intent":"x","ops":[{"op":"merge","sources":[],"target":"T"}]}',
    );
    expect(missing.ok, isFalse);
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
}
