import 'package:material_ui/material_ui.dart';

/// [XY] v0.1.3：更新说明的轻量 Markdown 渲染。
///
/// ## 为什么不用 flutter_markdown
///
/// 1) 它在新版 Flutter 上已停止维护，加依赖有兼容风险；
/// 2) Release 正文只会用到极小的子集：标题、表格、列表、行内代码、粗体；
/// 3) 更新面板是系统门槛最高的 UI（用户只在升级时看一眼），不值得为它引一整套解析器。
///
/// ## 支持范围（够用即止）
///
/// | 语法 | 渲染 |
/// | --- | --- |
/// | `#` / `##` / `###` | 三级标题 |
/// | `\| a \| b \|` 连续行 | 真表格（跳过 `\|---\|` 分隔行） |
/// | `- ` / `* ` | 圆点列表 |
/// | `1. ` / `1、` / `1)` | 编号列表（v0.2.0：更新摘要用） |
/// | `**粗体**` | 加粗 |
/// | `` `代码` `` | 等宽字体 |
/// | 其余 | 普通段落 |
///
/// 未支持的语法按纯文本显示，不会崩。
class UpdateNotesView extends StatelessWidget {
  const UpdateNotesView({super.key, required this.markdown, this.maxHeight});

  final String markdown;
  final double? maxHeight;

  @override
  Widget build(BuildContext context) {
    final blocks = _parse(markdown);
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < blocks.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: _buildBlock(context, blocks[i]),
          ),
      ],
    );
    if (maxHeight == null) return content;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight!),
      child: SingleChildScrollView(child: content),
    );
  }

  Widget _buildBlock(BuildContext context, _Block block) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    switch (block.kind) {
      case _BlockKind.h1:
      case _BlockKind.h2:
      case _BlockKind.h3:
        final style = switch (block.kind) {
          _BlockKind.h1 => tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          _BlockKind.h2 => tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
          _ => tt.labelLarge?.copyWith(fontWeight: FontWeight.w700),
        };
        return Text(block.text, style: style);
      case _BlockKind.table:
        return _buildTable(context, block.rows!);
      case _BlockKind.bullet:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('• ', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            Expanded(child: _richText(context, block.text)),
          ],
        );
      case _BlockKind.numbered:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 20,
              child: Text(
                '${block.number ?? 1}.',
                style: tt.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(child: _richText(context, block.text)),
          ],
        );
      case _BlockKind.paragraph:
        return _richText(context, block.text);
    }
  }

  Widget _richText(BuildContext context, String source) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final spans = <TextSpan>[];
    var i = 0;
    var bold = false;
    var code = false;
    final buf = StringBuffer();

    void flush() {
      if (buf.isEmpty) return;
      spans.add(TextSpan(
        text: buf.toString(),
        style: tt.bodySmall?.copyWith(
          color: cs.onSurfaceVariant,
          fontWeight: bold ? FontWeight.w700 : null,
          fontFamily: code ? 'monospace' : null,
          backgroundColor: code ? cs.surfaceContainerHighest : null,
        ),
      ));
      buf.clear();
    }

    while (i < source.length) {
      final ch = source[i];
      if (source.startsWith('**', i)) {
        flush();
        bold = !bold;
        i += 2;
        continue;
      }
      if (ch == '`') {
        flush();
        code = !code;
        i += 1;
        continue;
      }
      buf.write(ch);
      i += 1;
    }
    flush();
    return RichText(
      text: TextSpan(children: spans),
      softWrap: true,
    );
  }

  Widget _buildTable(BuildContext context, List<List<String>> rows) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final columns = rows.first.length;
    return Table(
      border: TableBorder.all(color: cs.outlineVariant, width: 0.5),
      columnWidths: {
        for (var c = 0; c < columns; c++)
          c: c == 0 ? const IntrinsicColumnWidth() : const FlexColumnWidth(),
      },
      children: [
        for (var r = 0; r < rows.length; r++)
          TableRow(
            decoration: r == 0
                ? BoxDecoration(color: cs.surfaceContainerHighest)
                : null,
            children: [
              for (var c = 0; c < columns; c++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Text(
                    c < rows[r].length ? _stripInline(rows[r][c]) : '',
                    style: tt.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: r == 0 ? FontWeight.w700 : null,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  /// 表格单元格里去掉行内标记（反引号/粗体），保留纯文本。
  static String _stripInline(String s) => s
      .replaceAll(RegExp(r'\*\*'), '')
      .replaceAll('`', '')
      .trim();

  /// 解析成块。按行扫描，识别标题 / 表格 / 列表 / 段落。
  static List<_Block> _parse(String source) {
    final lines = source.replaceAll('\r\n', '\n').split('\n');
    final out = <_Block>[];
    var i = 0;
    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        i++;
        continue;
      }
      // [XY] v0.1.6：列表项续行。
      //
      // CHANGELOG 里一条改动常常写两行（第二行缩进两个空格续写）。
      // 不合并的话，第二行会被当成独立段落顶格显示，真机上看是这样的：
      //   · 修：直链缓存从来没生效过 —— 三处取链调
      //   用都漏传 songId，缓存表永远为空，
      // 中间断行又没缩进，读起来像两句不相干的话。
      if (out.isNotEmpty &&
          (out.last.kind == _BlockKind.bullet ||
              out.last.kind == _BlockKind.numbered) &&
          line.startsWith('  ')) {
        final prev = out.removeLast();
        out.add(_Block(
          kind: prev.kind,
          number: prev.number,
          text: prev.text + ' ' + trimmed,
        ));
        i++;
        continue;
      }
      // [XY] v0.1.7：水平线（`---` / `***` / `___`）跳过。
      // 不处理的话它会当成段落，面板上出现一条孤零零的「—」，像排版事故。
      if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed)) {
        i++;
        continue;
      }
      // 表格：连续的 | 开头行
      if (trimmed.startsWith('|')) {
        final rows = <List<String>>[];
        while (i < lines.length && lines[i].trim().startsWith('|')) {
          final t = lines[i].trim();
          final cells = t
              .split('|')
              .skip(1)
              .toList();
          if (cells.isNotEmpty && cells.last.trim().isEmpty) cells.removeLast();
          final rowCells = cells.map((e) => e.trim()).toList();
          // 分隔行 |---|:--:|
          final isDivider = rowCells.isNotEmpty &&
              rowCells.every((c) => RegExp(r'^:?-{2,}:?$').hasMatch(c));
          if (!isDivider) rows.add(rowCells);
          i++;
        }
        if (rows.isNotEmpty) out.add(_Block.table(rows));
        continue;
      }
      // 标题
      final h = RegExp(r'^(#{1,6})\s+(.*)$').firstMatch(trimmed);
      if (h != null) {
        final level = h.group(1)!.length;
        final text = h.group(2)!.trim();
        out.add(_Block(
          kind: level == 1
              ? _BlockKind.h1
              : (level == 2 ? _BlockKind.h2 : _BlockKind.h3),
          text: text,
        ));
        i++;
        continue;
      }
      // 编号列表（1. / 1、 / 1)）—— 更新面板的「先列重点」用这种。
      final n = RegExp(r'^(\d+)[.、)]\s+(.*)$').firstMatch(trimmed);
      if (n != null) {
        out.add(_Block(
          kind: _BlockKind.numbered,
          number: int.tryParse(n.group(1)!) ?? (out.where((b) => b.kind == _BlockKind.numbered).length + 1),
          text: n.group(2)!.trim(),
        ));
        i++;
        continue;
      }
      // 列表
      final b = RegExp(r'^[-*]\s+(.*)$').firstMatch(trimmed);
      if (b != null) {
        out.add(_Block(kind: _BlockKind.bullet, text: b.group(1)!.trim()));
        i++;
        continue;
      }
      out.add(_Block(kind: _BlockKind.paragraph, text: trimmed));
      i++;
    }
    return out;
  }
}

enum _BlockKind { h1, h2, h3, paragraph, bullet, numbered, table }

class _Block {
  const _Block({required this.kind, this.text = '', this.rows, this.number});

  factory _Block.table(List<List<String>> rows) =>
      _Block(kind: _BlockKind.table, rows: rows);

  final _BlockKind kind;
  final String text;
  final List<List<String>>? rows;
  final int? number;
}
