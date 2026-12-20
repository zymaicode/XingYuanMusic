import 'dart:convert';

import 'xy_instruction_models.dart';

/// 解析网页 AI 返回的指令 JSON。
///
/// 允许从 Markdown 代码围栏或说明文字中提取 JSON 对象，但 Schema 校验严格：
/// 未知 op、未知字段、错误版本、空字段均报错，不做猜测修复。
class XyInstructionParser {
  const XyInstructionParser();

  XyParseResult parse(String raw) {
    final issues = <XyInstructionIssue>[];
    final jsonText = _extractJsonObject(raw);
    if (jsonText == null) {
      return const XyParseResult(
        document: null,
        issues: <XyInstructionIssue>[
          XyInstructionIssue(path: r'$', message: '没有找到合法的 JSON 对象'),
        ],
      );
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(jsonText);
    } catch (e) {
      return XyParseResult(
        document: null,
        issues: <XyInstructionIssue>[
          XyInstructionIssue(path: r'$', message: 'JSON 语法错误：$e'),
        ],
      );
    }
    if (decoded is! Map<String, dynamic>) {
      return const XyParseResult(
        document: null,
        issues: <XyInstructionIssue>[
          XyInstructionIssue(path: r'$', message: '顶层必须是 JSON 对象'),
        ],
      );
    }
    final root = Map<String, dynamic>.from(decoded);
    _rejectUnknown(
      root,
      const <String>{'version', 'intent', 'ops'},
      null,
      '',
      issues,
    );

    final version = root['version'];
    if (version is! int) {
      issues.add(
        const XyInstructionIssue(path: 'version', message: 'version 必须是数字 1'),
      );
    } else if (version != kXyInstructionVersion) {
      issues.add(
        XyInstructionIssue(
          path: 'version',
          message: '不支持的指令版本 $version（当前支持 $kXyInstructionVersion）',
        ),
      );
    }

    final intent = root['intent'];
    if (intent is! String || intent.trim().isEmpty) {
      issues.add(
        const XyInstructionIssue(path: 'intent', message: 'intent 必须是非空字符串'),
      );
    }

    final rawOps = root['ops'];
    final ops = <XyInstructionOp>[];
    if (rawOps is! List || rawOps.isEmpty) {
      issues.add(const XyInstructionIssue(path: 'ops', message: 'ops 必须是非空数组'));
    } else if (rawOps.length > kXyInstructionMaxOps) {
      issues.add(
        const XyInstructionIssue(
          path: 'ops',
          message: '单次最多 $kXyInstructionMaxOps 条指令',
        ),
      );
    } else {
      for (var i = 0; i < rawOps.length; i++) {
        final raw = rawOps[i];
        if (raw is! Map<String, dynamic>) {
          issues.add(
            XyInstructionIssue(
              opIndex: i,
              path: 'ops[$i]',
              message: '每条 op 必须是 JSON 对象',
            ),
          );
          continue;
        }
        final op = _parseOp(Map<String, dynamic>.from(raw), i, issues);
        if (op != null) ops.add(op);
      }
    }

    if (issues.isNotEmpty) {
      return XyParseResult(document: null, issues: issues);
    }
    return XyParseResult(
      document: XyInstructionDocument(
        version: version as int,
        intent: (intent as String).trim(),
        ops: ops,
      ),
      issues: const <XyInstructionIssue>[],
    );
  }

  XyInstructionOp? _parseOp(
    Map<String, dynamic> map,
    int index,
    List<XyInstructionIssue> issues,
  ) {
    final name = map['op'];
    if (name is! String || name.isEmpty) {
      issues.add(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].op',
          message: '缺少 op 名称',
        ),
      );
      return null;
    }
    switch (name) {
      case 'merge':
        _rejectUnknown(
          map,
          const <String>{'op', 'sources', 'target', 'dedupe'},
          index,
          'ops[$index]',
          issues,
        );
        final sourcesRaw = map['sources'];
        final sources = <String>[];
        if (sourcesRaw is! List || sourcesRaw.isEmpty) {
          issues.add(
            XyInstructionIssue(
              opIndex: index,
              path: 'ops[$index].sources',
              message: 'merge.sources 必须是非空歌单名数组',
            ),
          );
        } else {
          for (var j = 0; j < sourcesRaw.length; j++) {
            final s = sourcesRaw[j];
            if (s is! String || s.trim().isEmpty || s.trim().length > 200) {
              issues.add(
                XyInstructionIssue(
                  opIndex: index,
                  path: 'ops[$index].sources[$j]',
                  message: '歌单名必须是非空字符串',
                ),
              );
            } else {
              sources.add(s.trim());
            }
          }
        }
        final target = _requireNonEmpty(
          map['target'],
          index,
          'target',
          'merge.target 必须是非空歌单名',
          issues,
        );
        var dedupe = true;
        final rawDedupe = map['dedupe'];
        if (rawDedupe != null) {
          if (rawDedupe is! bool) {
            issues.add(
              XyInstructionIssue(
                opIndex: index,
                path: 'ops[$index].dedupe',
                message: 'dedupe 必须是布尔值',
              ),
            );
          } else {
            dedupe = rawDedupe;
          }
        }
        if (sources.isNotEmpty && target != null) {
          return XyMergeOp(sources: sources, target: target, dedupe: dedupe);
        }
        return null;
      case 'dedupe':
        _rejectUnknown(
          map,
          const <String>{'op', 'playlist'},
          index,
          'ops[$index]',
          issues,
        );
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'dedupe.playlist 必须是非空歌单名',
          issues,
        );
        return playlist == null ? null : XyDedupeOp(playlist: playlist);
      case 'rename':
        _rejectUnknown(
          map,
          const <String>{'op', 'playlist', 'newName'},
          index,
          'ops[$index]',
          issues,
        );
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'rename.playlist 必须是非空歌单名',
          issues,
        );
        final newName = _requireNonEmpty(
          map['newName'],
          index,
          'newName',
          'rename.newName 必须是非空歌单名',
          issues,
        );
        if (playlist != null && newName != null) {
          return XyRenameOp(playlist: playlist, newName: newName);
        }
        return null;
      case 'sort':
        _rejectUnknown(
          map,
          const <String>{'op', 'playlist', 'by', 'order'},
          index,
          'ops[$index]',
          issues,
        );
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'sort.playlist 必须是非空歌单名',
          issues,
        );
        final by = map['by'];
        XySortField? field;
        if (by is! String) {
          issues.add(
            XyInstructionIssue(
              opIndex: index,
              path: 'ops[$index].by',
              message: 'sort.by 必须是 title/artist/album/duration',
            ),
          );
        } else {
          field = switch (by) {
            'title' => XySortField.title,
            'artist' => XySortField.artist,
            'album' => XySortField.album,
            'duration' => XySortField.duration,
            _ => null,
          };
          if (field == null) {
            issues.add(
              XyInstructionIssue(
                opIndex: index,
                path: 'ops[$index].by',
                message: '不支持的排序字段：$by',
              ),
            );
          }
        }
        var descending = false;
        final order = map['order'];
        if (order != null) {
          if (order == 'desc') {
            descending = true;
          } else if (order != 'asc') {
            issues.add(
              XyInstructionIssue(
                opIndex: index,
                path: 'ops[$index].order',
                message: 'sort.order 只能是 asc 或 desc',
              ),
            );
          }
        }
        if (playlist != null && field != null) {
          return XySortOp(
            playlist: playlist,
            field: field,
            descending: descending,
          );
        }
        return null;
      default:
        issues.add(
          XyInstructionIssue(
            opIndex: index,
            path: 'ops[$index].op',
            message: '不支持的 op：$name',
          ),
        );
        return null;
    }
  }

  static String? _requireNonEmpty(
    dynamic value,
    int index,
    String field,
    String message,
    List<XyInstructionIssue> issues,
  ) {
    if (value is! String || value.trim().isEmpty || value.trim().length > 200) {
      issues.add(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].$field',
          message: message,
        ),
      );
      return null;
    }
    return value.trim();
  }

  static void _rejectUnknown(
    Map<String, dynamic> map,
    Set<String> allowed,
    int? opIndex,
    String pathPrefix,
    List<XyInstructionIssue> issues,
  ) {
    for (final key in map.keys) {
      if (allowed.contains(key)) continue;
      issues.add(
        XyInstructionIssue(
          opIndex: opIndex,
          path: pathPrefix.isEmpty ? key : '$pathPrefix.$key',
          message: '不支持的字段：$key',
        ),
      );
    }
  }

  static String? _extractJsonObject(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return null;
    if (text.startsWith('\ufeff')) text = text.substring(1).trim();

    // 先尝试 Markdown 代码围栏内的内容。
    final fence = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(text);
    if (fence != null) {
      final inner = fence.group(1)?.trim();
      if (inner != null && inner.isNotEmpty) {
        final parsed = _extractFirstBalancedObject(inner);
        if (parsed != null) return parsed;
      }
    }
    return _extractFirstBalancedObject(text);
  }

  static String? _extractFirstBalancedObject(String text) {
    final firstBrace = text.indexOf('{');
    if (firstBrace < 0) return null;
    var start = firstBrace;
    while (start >= 0) {
      final end = _balancedEnd(text, start);
      if (end != null) {
        final candidate = text.substring(start, end + 1);
        try {
          final decoded = jsonDecode(candidate);
          if (decoded is Map<String, dynamic>) return candidate;
        } catch (_) {
          // 继续找下一个可能的对象起点。
        }
      }
      start = text.indexOf('{', start + 1);
    }
    return null;
  }

  static int? _balancedEnd(String text, int start) {
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = start; i < text.length; i++) {
      final ch = text[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == '\\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }
      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) return i;
      }
    }
    return null;
  }
}
