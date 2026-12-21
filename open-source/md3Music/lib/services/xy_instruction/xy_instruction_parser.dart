import 'dart:convert';

import 'xy_instruction_models.dart';
import 'xy_instruction_telemetry.dart';

/// 解析网页 AI 返回的指令 JSON。
///
/// 允许从 Markdown 代码围栏或说明文字中提取 JSON 对象，但 Schema 校验严格：
/// 未知 op、未知字段、错误版本、空字段均报错，不做猜测修复。
class XyInstructionParser {
  const XyInstructionParser();

  XyParseResult parse(String raw) {
    final sw = Stopwatch()..start();
    XyInstructionTelemetry.parseBegin(raw.length);
    XyParseResult finish(XyParseResult result) {
      XyInstructionTelemetry.parseEnd(
        sw: sw,
        rawLength: raw.length,
        result: result,
      );
      return result;
    }

    if (raw.length > kXyInstructionMaxRawLength) {
      return finish(
        const XyParseResult(
          document: null,
          issues: <XyInstructionIssue>[
            XyInstructionIssue(
              path: r'$',
              message: '输入内容过长（最多 256 KB），请只粘贴 AI 返回的 JSON 指令',
            ),
          ],
        ),
      );
    }
    final issues = <XyInstructionIssue>[];
    final jsonText = _extractJsonObject(raw);
    if (jsonText == null) {
      return finish(
        const XyParseResult(
          document: null,
          issues: <XyInstructionIssue>[
            XyInstructionIssue(path: r'$', message: '没有找到合法的 JSON 对象'),
          ],
        ),
      );
    }
    if (_exceedsMaxDepth(jsonText, kXyInstructionMaxJsonDepth)) {
      return finish(
        const XyParseResult(
          document: null,
          issues: <XyInstructionIssue>[
            XyInstructionIssue(path: r'$', message: 'JSON 嵌套层级过深（最多 32 层）'),
          ],
        ),
      );
    }
    dynamic decoded;
    try {
      decoded = jsonDecode(jsonText);
    } catch (e) {
      return finish(
        XyParseResult(
          document: null,
          issues: <XyInstructionIssue>[
            XyInstructionIssue(path: r'$', message: 'JSON 语法错误：$e'),
          ],
        ),
      );
    }
    if (decoded is! Map<String, dynamic>) {
      return finish(
        const XyParseResult(
          document: null,
          issues: <XyInstructionIssue>[
            XyInstructionIssue(path: r'$', message: '顶层必须是 JSON 对象'),
          ],
        ),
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

    final rawVersion = root['version'];
    final version = rawVersion is int
        ? rawVersion
        : rawVersion is double && rawVersion == rawVersion.roundToDouble()
        ? rawVersion.toInt()
        : int.tryParse(rawVersion?.toString().trim() ?? '');
    if (version == null) {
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
    } else if (intent.trim().length > kXyInstructionMaxIntentLength) {
      issues.add(
        const XyInstructionIssue(
          path: 'intent',
          message: 'intent 过长（最多 $kXyInstructionMaxIntentLength 字符）',
        ),
      );
    }

    final rawOps = root['ops'];
    final rootTarget =
        root['target'] is String && (root['target'] as String).trim().isNotEmpty
        ? (root['target'] as String).trim()
        : null;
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
        final op = _parseOp(
          Map<String, dynamic>.from(raw),
          i,
          issues,
          rootTarget: rootTarget,
        );
        if (op != null) ops.add(op);
      }
    }

    if (issues.isNotEmpty) {
      return finish(XyParseResult(document: null, issues: issues));
    }
    return finish(
      XyParseResult(
        document: XyInstructionDocument(
          version: version!,
          intent: (intent as String).trim(),
          ops: ops,
        ),
        issues: const <XyInstructionIssue>[],
      ),
    );
  }

  XyInstructionOp? _parseOp(
    Map<String, dynamic> map,
    int index,
    List<XyInstructionIssue> issues, {
    String? rootTarget,
  }) {
    final rawName = map['op'];
    final name = rawName is String ? rawName.trim().toLowerCase() : rawName;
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
        final sources =
            _parseSources(map['sources'], index, 'sources', issues) ??
            <String>[];
        final target = _requireNonEmpty(
          map['target'] ?? rootTarget,
          index,
          'target',
          'merge.target 必须是非空歌单名',
          issues,
        );
        var dedupe = true;
        final rawDedupe = map['dedupe'];
        if (rawDedupe != null) {
          final parsed = _parseBool(rawDedupe);
          if (parsed == null) {
            issues.add(
              XyInstructionIssue(
                opIndex: index,
                path: 'ops[$index].dedupe',
                message: 'dedupe 必须是布尔值',
              ),
            );
          } else {
            dedupe = parsed;
          }
        }
        final match = _parseMatch(map['match'], index, issues);
        if (sources.isNotEmpty && target != null && match != null) {
          return XyMergeOp(
            sources: sources,
            target: target,
            dedupe: dedupe,
            match: match,
          );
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
        final match = _parseMatch(map['match'], index, issues);
        return playlist == null || match == null
            ? null
            : XyDedupeOp(playlist: playlist, match: match);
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
          const <String>{'op', 'playlist', 'by', 'order', 'fields'},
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
        XySortField? parseSortField(dynamic raw, String path) {
          final by = raw is String ? raw.trim().toLowerCase() : raw;
          final field = switch (by) {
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
                path: path,
                message: 'sort.by 必须是 title/artist/album/duration',
              ),
            );
          }
          return field;
        }

        bool parseDescending(dynamic raw, String path) {
          if (raw == null) return false;
          final order = raw is String ? raw.trim().toLowerCase() : '';
          if (order == 'desc') return true;
          if (order == 'asc') return false;
          issues.add(
            XyInstructionIssue(
              opIndex: index,
              path: path,
              message: 'sort.order 只能是 asc 或 desc',
            ),
          );
          return false;
        }

        final rawFields = map['fields'];
        if (rawFields != null) {
          if (rawFields is! List || rawFields.isEmpty || rawFields.length > 4) {
            issues.add(
              XyInstructionIssue(
                opIndex: index,
                path: 'ops[$index].fields',
                message: 'sort.fields 必须是 1 到 4 个排序字段数组',
              ),
            );
            return null;
          }
          final keys = <XySortKey>[];
          var bad = false;
          for (var i = 0; i < rawFields.length; i++) {
            final item = rawFields[i];
            if (item is! Map) {
              bad = true;
              issues.add(
                XyInstructionIssue(
                  opIndex: index,
                  path: 'ops[$index].fields[$i]',
                  message: 'sort.fields 每项必须是对象',
                ),
              );
              continue;
            }
            final m = Map<String, dynamic>.from(item);
            final f = parseSortField(m['by'], 'ops[$index].fields[$i].by');
            final d = parseDescending(
              m['order'],
              'ops[$index].fields[$i].order',
            );
            if (f == null) {
              bad = true;
            } else {
              keys.add(XySortKey(field: f, descending: d));
            }
          }
          if (bad || playlist == null || keys.isEmpty) return null;
          return XySortOp(
            playlist: playlist,
            field: keys.first.field,
            descending: keys.first.descending,
            keys: List<XySortKey>.unmodifiable(keys),
          );
        }
        final field = parseSortField(map['by'], 'ops[$index].by');
        final descending = parseDescending(map['order'], 'ops[$index].order');
        if (playlist != null && field != null) {
          return XySortOp(
            playlist: playlist,
            field: field,
            descending: descending,
          );
        }
        return null;
      case 'create':
        final target = _requireNonEmpty(
          map['target'] ?? rootTarget,
          index,
          'target',
          'create.target 必须是非空歌单名',
          issues,
        );
        String? description;
        final rawDescription = map['description'];
        if (rawDescription != null) {
          if (rawDescription is! String ||
              rawDescription.trim().length >
                  kXyInstructionMaxDescriptionLength) {
            issues.add(
              XyInstructionIssue(
                opIndex: index,
                path: 'ops[$index].description',
                message: 'create.description 必须是不超过 500 字符的字符串',
              ),
            );
          } else if (rawDescription.trim().isNotEmpty) {
            description = rawDescription.trim();
          }
        }
        return target == null
            ? null
            : XyCreateOp(target: target, description: description);
      case 'delete':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'delete.playlist 必须是非空歌单名',
          issues,
        );
        return playlist == null ? null : XyDeleteOp(playlist: playlist);
      case 'append':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'append.playlist 必须是非空歌单名',
          issues,
        );
        final sources = _parseSources(map['sources'], index, 'sources', issues);
        final where = _parseFilter(map['where'], index, 'where', false, issues);
        final dedupe = _parseOptionalBool(
          map['dedupe'],
          index,
          'dedupe',
          true,
          issues,
        );
        final limit = _parseLimit(map['limit'], index, 'limit', issues);
        if (playlist == null || sources == null) return null;
        if (map['where'] != null && where == null) return null;
        if (dedupe == null || (map['limit'] != null && limit == null)) {
          return null;
        }
        return XyAppendOp(
          playlist: playlist,
          sources: sources,
          where: where,
          dedupe: dedupe,
          limit: limit,
        );
      case 'remove_songs':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'remove_songs.playlist 必须是非空歌单名',
          issues,
        );
        final where = _parseFilter(map['where'], index, 'where', true, issues);
        final limit = _parseLimit(map['limit'], index, 'limit', issues);
        if (playlist == null || where == null) return null;
        if (map['limit'] != null && limit == null) return null;
        return XyRemoveSongsOp(playlist: playlist, where: where, limit: limit);
      case 'extract':
        final source = _requireNonEmpty(
          map['source'] ?? map['playlist'],
          index,
          'source',
          'extract.source 必须是非空歌单名',
          issues,
        );
        final target = _requireNonEmpty(
          map['target'] ?? rootTarget,
          index,
          'target',
          'extract.target 必须是非空歌单名',
          issues,
        );
        final where = _parseFilter(map['where'], index, 'where', false, issues);
        final dedupe = _parseOptionalBool(
          map['dedupe'],
          index,
          'dedupe',
          true,
          issues,
        );
        final limit = _parseLimit(map['limit'], index, 'limit', issues);
        if (source == null || target == null) return null;
        if (map['where'] != null && where == null) return null;
        if (dedupe == null || (map['limit'] != null && limit == null)) {
          return null;
        }
        return XyExtractOp(
          source: source,
          target: target,
          where: where,
          dedupe: dedupe,
          limit: limit,
        );
      case 'reverse':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'reverse.playlist 必须是非空歌单名',
          issues,
        );
        return playlist == null ? null : XyReverseOp(playlist: playlist);
      case 'shuffle':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'shuffle.playlist 必须是非空歌单名',
          issues,
        );
        final seed = _parseSeed(map['seed'], index, issues);
        if (playlist == null) return null;
        if (map['seed'] != null && seed == null) return null;
        return XyShuffleOp(playlist: playlist, seed: seed);
      case 'inspect':
      case 'list':
        final rawScope = map['scope'];
        String scope;
        if (rawScope == null) {
          scope = (map['playlist'] != null || map['source'] != null)
              ? 'playlist'
              : 'playlists';
        } else if (rawScope is String) {
          final s = rawScope.trim().toLowerCase();
          if (s == 'playlists' || s == 'all') {
            scope = 'playlists';
          } else if (s == 'playlist' || s == 'songs') {
            scope = 'playlist';
          } else if (s == 'favorites' || s == 'favorite') {
            scope = 'favorites';
          } else {
            issues.add(
              XyInstructionIssue(
                opIndex: index,
                path: 'ops[$index].scope',
                message: 'inspect.scope 只能是 playlists、playlist 或 favorites',
              ),
            );
            return null;
          }
        } else {
          issues.add(
            XyInstructionIssue(
              opIndex: index,
              path: 'ops[$index].scope',
              message: 'inspect.scope 必须是字符串',
            ),
          );
          return null;
        }
        String? playlist;
        if (scope == 'playlist') {
          playlist = _requireNonEmpty(
            map['playlist'] ?? map['source'],
            index,
            'playlist',
            'inspect.playlist 必须是非空歌单名',
            issues,
          );
        }
        final where = _parseFilter(map['where'], index, 'where', false, issues);
        if (map['where'] != null && where == null) return null;
        if (scope == 'playlists' && where != null) {
          issues.add(
            XyInstructionIssue(
              opIndex: index,
              path: 'ops[$index].where',
              message: 'inspect.where 仅支持 playlist 范围',
            ),
          );
          return null;
        }
        final limit = _parseLimit(map['limit'], index, 'limit', issues);
        if (map['limit'] != null && limit == null) return null;
        if (scope == 'playlist' && playlist == null) return null;
        return XyInspectOp(
          scope: scope,
          playlist: playlist,
          where: where,
          limit: limit,
        );
      case 'keep_songs':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'keep_songs.playlist 必须是非空歌单名',
          issues,
        );
        final where = _parseFilter(map['where'], index, 'where', true, issues);
        final limit = _parseLimit(map['limit'], index, 'limit', issues);
        if (playlist == null || where == null) return null;
        if (map['limit'] != null && limit == null) return null;
        return XyKeepSongsOp(playlist: playlist, where: where, limit: limit);
      case 'clear':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'clear.playlist 必须是非空歌单名',
          issues,
        );
        return playlist == null ? null : XyClearOp(playlist: playlist);
      case 'move':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'move.playlist 必须是非空歌单名',
          issues,
        );
        final where = _parseFilter(map['where'], index, 'where', true, issues);
        final position = _parseRequiredIntRange(
          map['position'],
          index,
          'position',
          1,
          kXyInstructionMaxSelect,
          issues,
        );
        if (playlist == null || where == null || position == null) return null;
        return XyMoveOp(playlist: playlist, where: where, position: position);
      case 'restore_order':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'restore_order.playlist 必须是非空歌单名',
          issues,
        );
        return playlist == null ? null : XyRestoreOrderOp(playlist: playlist);
      case 'trim':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'trim.playlist 必须是非空歌单名',
          issues,
        );
        final keep = _parseRequiredIntRange(
          map['keep'],
          index,
          'keep',
          0,
          kXyInstructionMaxSelect,
          issues,
        );
        var from = 'start';
        final rawFrom = map['from'];
        if (rawFrom != null) {
          if (rawFrom is String &&
              (rawFrom.trim().toLowerCase() == 'start' ||
                  rawFrom.trim().toLowerCase() == 'end')) {
            from = rawFrom.trim().toLowerCase();
          } else {
            issues.add(
              XyInstructionIssue(
                opIndex: index,
                path: 'ops[$index].from',
                message: 'trim.from 只能是 start 或 end',
              ),
            );
            return null;
          }
        }
        if (playlist == null || keep == null) return null;
        return XyTrimOp(playlist: playlist, keep: keep, from: from);
      case 'split':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'split.playlist 必须是非空歌单名',
          issues,
        );
        final rawBy = map['by'];
        String? by;
        if (rawBy is String) {
          final b = rawBy.trim().toLowerCase();
          if (b == 'artist' || b == 'album' || b == 'source_tag') {
            by = b;
          }
        }
        if (by == null) {
          issues.add(
            XyInstructionIssue(
              opIndex: index,
              path: 'ops[$index].by',
              message: 'split.by 只能是 artist/album/source_tag',
            ),
          );
          return null;
        }
        String? targetPrefix;
        final rawPrefix = map['targetPrefix'] ?? map['target_prefix'];
        if (rawPrefix != null) {
          if (rawPrefix is! String ||
              rawPrefix.trim().length > 100 ||
              _hasControlChar(rawPrefix.trim())) {
            issues.add(
              XyInstructionIssue(
                opIndex: index,
                path: 'ops[$index].targetPrefix',
                message: 'split.targetPrefix 必须是不超过 100 字符的字符串',
              ),
            );
            return null;
          }
          if (rawPrefix.trim().isNotEmpty) targetPrefix = rawPrefix.trim();
        }
        if (playlist == null) return null;
        return XySplitOp(
          playlist: playlist,
          by: by,
          targetPrefix: targetPrefix,
        );
      case 'export':
        final playlist = _requireNonEmpty(
          map['playlist'],
          index,
          'playlist',
          'export.playlist 必须是非空歌单名',
          issues,
        );
        var format = 'm3u';
        final rawFormat = map['format'];
        if (rawFormat != null) {
          if (rawFormat is String) {
            final v = rawFormat.trim().toLowerCase();
            if (v == 'm3u' || v == 'm3u8') {
              format = 'm3u';
            } else if (v == 'json') {
              format = 'json';
            } else {
              issues.add(
                XyInstructionIssue(
                  opIndex: index,
                  path: 'ops[$index].format',
                  message: 'export.format 只能是 m3u 或 json',
                ),
              );
              return null;
            }
          } else {
            issues.add(
              XyInstructionIssue(
                opIndex: index,
                path: 'ops[$index].format',
                message: 'export.format 必须是字符串',
              ),
            );
            return null;
          }
        }
        if (playlist == null) return null;
        return XyExportOp(playlist: playlist, format: format);
      case 'favorite_add':
        final sources = _parseSources(map['sources'], index, 'sources', issues);
        final where = _parseFilter(map['where'], index, 'where', false, issues);
        final limit = _parseLimit(map['limit'], index, 'limit', issues);
        if (sources == null) return null;
        if (map['where'] != null && where == null) return null;
        if (map['limit'] != null && limit == null) return null;
        return XyFavoriteAddOp(sources: sources, where: where, limit: limit);
      case 'favorite_remove':
        final where = _parseFilter(map['where'], index, 'where', true, issues);
        final limit = _parseLimit(map['limit'], index, 'limit', issues);
        if (where == null) return null;
        if (map['limit'] != null && limit == null) return null;
        return XyFavoriteRemoveOp(where: where, limit: limit);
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

  static List<String>? _parseSources(
    dynamic raw,
    int index,
    String field,
    List<XyInstructionIssue> issues,
  ) {
    final out = <String>[];
    if (raw is String) {
      final name = _validName(
        raw,
        index,
        'ops[$index].$field',
        '歌单名必须是非空字符串',
        issues,
      );
      if (name != null) out.add(name);
    } else if (raw is List) {
      if (raw.isEmpty) {
        issues.add(
          XyInstructionIssue(
            opIndex: index,
            path: 'ops[$index].$field',
            message: '$field 必须是非空歌单名数组',
          ),
        );
      } else if (raw.length > kXyInstructionMaxSources) {
        issues.add(
          XyInstructionIssue(
            opIndex: index,
            path: 'ops[$index].$field',
            message: '$field 最多 $kXyInstructionMaxSources 个歌单',
          ),
        );
      } else {
        for (var j = 0; j < raw.length; j++) {
          final name = _validName(
            raw[j],
            index,
            'ops[$index].$field[$j]',
            '歌单名必须是非空字符串',
            issues,
          );
          if (name != null) out.add(name);
        }
      }
    } else {
      issues.add(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].$field',
          message: '$field 必须是非空歌单名数组',
        ),
      );
    }
    if (out.isNotEmpty && out.toSet().length != out.length) {
      issues.add(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].$field',
          message: '$field 不能包含重复歌单名',
        ),
      );
      return null;
    }
    return out.isEmpty ? null : out;
  }

  static XySongFilter? _parseFilter(
    dynamic raw,
    int index,
    String field,
    bool required,
    List<XyInstructionIssue> issues, {
    bool allowAny = true,
  }) {
    if (raw == null) {
      if (required) {
        issues.add(
          XyInstructionIssue(
            opIndex: index,
            path: 'ops[$index].$field',
            message: '缺少筛选条件 where',
          ),
        );
      }
      return null;
    }
    if (raw is! Map) {
      issues.add(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].$field',
          message: 'where 必须是对象',
        ),
      );
      return null;
    }
    final map = Map<String, dynamic>.from(raw);
    var invalid = false;
    String? readText(String key) {
      final value = map[key];
      if (value == null) return null;
      if (value is! String) {
        invalid = true;
        issues.add(
          XyInstructionIssue(
            opIndex: index,
            path: 'ops[$index].$field.$key',
            message: '$key 必须是字符串',
          ),
        );
        return null;
      }
      final text = value.trim();
      if (text.isEmpty || text.length > 200 || _hasControlChar(text)) {
        invalid = true;
        issues.add(
          XyInstructionIssue(
            opIndex: index,
            path: 'ops[$index].$field.$key',
            message: '$key 必须是非空字符串（最多 200 字符，不含控制字符）',
          ),
        );
        return null;
      }
      return text;
    }

    int? readDuration(String key) {
      final value = map[key];
      if (value == null) return null;
      final n = _parseInt(value);
      if (n == null || n < 0 || n > 1000000) {
        invalid = true;
        issues.add(
          XyInstructionIssue(
            opIndex: index,
            path: 'ops[$index].$field.$key',
            message: '$key 必须是 0 到 1000000 之间的秒数',
          ),
        );
        return null;
      }
      return n;
    }

    List<String>? readTagList(String key) {
      final value = map[key];
      if (value == null) return null;
      final out = <String>[];
      if (value is String) {
        final s = value.trim();
        if (s.isNotEmpty && s.length <= 200 && !_hasControlChar(s)) {
          out.add(s);
        }
      } else if (value is List && value.isNotEmpty && value.length <= 20) {
        for (final item in value) {
          if (item is! String) {
            invalid = true;
            continue;
          }
          final s = item.trim();
          if (s.isEmpty || s.length > 200 || _hasControlChar(s)) {
            invalid = true;
            continue;
          }
          out.add(s);
        }
      } else {
        invalid = true;
      }
      if (invalid || out.isEmpty) {
        invalid = true;
        issues.add(
          XyInstructionIssue(
            opIndex: index,
            path: 'ops[$index].$field.$key',
            message: '$key 必须是非空标签数组（最多 20 个）',
          ),
        );
        return null;
      }
      return out;
    }

    var any = const <XySongFilter>[];
    final rawAny = map['any'];
    if (rawAny != null) {
      if (!allowAny) {
        invalid = true;
        issues.add(
          XyInstructionIssue(
            opIndex: index,
            path: 'ops[$index].$field.any',
            message: 'any 不支持嵌套',
          ),
        );
      } else if (rawAny is! List ||
          rawAny.isEmpty ||
          rawAny.length > kXyInstructionMaxFilterOr) {
        invalid = true;
        issues.add(
          XyInstructionIssue(
            opIndex: index,
            path: 'ops[$index].$field.any',
            message: 'any 必须是 1 到 $kXyInstructionMaxFilterOr 个筛选条件数组',
          ),
        );
      } else {
        final parsedAny = <XySongFilter>[];
        for (var i = 0; i < rawAny.length; i++) {
          final sub = _parseFilter(
            rawAny[i],
            index,
            '$field.any[$i]',
            true,
            issues,
            allowAny: false,
          );
          if (sub == null) {
            invalid = true;
          } else {
            parsedAny.add(sub);
          }
        }
        any = parsedAny;
      }
    }

    final filter = XySongFilter(
      titleContains: readText('title_contains'),
      artistContains: readText('artist_contains'),
      albumContains: readText('album_contains'),
      titleEquals: readText('title_equals'),
      artistEquals: readText('artist_equals'),
      albumEquals: readText('album_equals'),
      titleNotContains: readText('title_not_contains'),
      artistNotContains: readText('artist_not_contains'),
      albumNotContains: readText('album_not_contains'),
      sourceTag: readText('source_tag'),
      sourceTagPrefix: readText('source_tag_prefix'),
      sourceTagIn: readTagList('source_tag_in'),
      minDurationSec: readDuration('min_duration'),
      maxDurationSec: readDuration('max_duration'),
      any: any,
    );
    if (invalid) return null;
    if (filter.isEmpty) {
      issues.add(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].$field',
          message: 'where 至少需要一个筛选条件',
        ),
      );
      return null;
    }
    if (filter.minDurationSec != null &&
        filter.maxDurationSec != null &&
        filter.minDurationSec! > filter.maxDurationSec!) {
      issues.add(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].$field',
          message: 'min_duration 不能大于 max_duration',
        ),
      );
      return null;
    }
    return filter;
  }

  static bool? _parseOptionalBool(
    dynamic raw,
    int index,
    String field,
    bool defaultValue,
    List<XyInstructionIssue> issues,
  ) {
    if (raw == null) return defaultValue;
    final parsed = _parseBool(raw);
    if (parsed == null) {
      issues.add(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].$field',
          message: '$field 必须是布尔值',
        ),
      );
      return null;
    }
    return parsed;
  }

  static int? _parseInt(dynamic value) {
    if (value is int) return value;
    if (value is double && value == value.roundToDouble()) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static int? _parseLimit(
    dynamic raw,
    int index,
    String field,
    List<XyInstructionIssue> issues,
  ) {
    if (raw == null) return null;
    final n = _parseInt(raw);
    if (n == null || n < 1 || n > kXyInstructionMaxSelect) {
      issues.add(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].$field',
          message: '$field 必须是 1 到 $kXyInstructionMaxSelect 之间的整数',
        ),
      );
      return null;
    }
    return n;
  }

  static int? _parseSeed(
    dynamic raw,
    int index,
    List<XyInstructionIssue> issues,
  ) {
    if (raw == null) return null;
    final n = _parseInt(raw);
    if (n == null || n < 0 || n > 2147483647) {
      issues.add(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].seed',
          message: 'seed 必须是 0 到 2147483647 之间的整数',
        ),
      );
      return null;
    }
    return n;
  }

  static String? _validName(
    dynamic value,
    int index,
    String path,
    String message,
    List<XyInstructionIssue> issues,
  ) {
    if (value is! String) {
      issues.add(
        XyInstructionIssue(opIndex: index, path: path, message: message),
      );
      return null;
    }
    final name = value.trim();
    if (name.isEmpty || name.length > 200 || _hasControlChar(name)) {
      issues.add(
        XyInstructionIssue(opIndex: index, path: path, message: message),
      );
      return null;
    }
    return name;
  }

  static bool _hasControlChar(String value) =>
      value.codeUnits.any((c) => c < 0x20 || c == 0x7F);

  static int? _parseRequiredIntRange(
    dynamic raw,
    int index,
    String field,
    int min,
    int max,
    List<XyInstructionIssue> issues,
  ) {
    final n = _parseInt(raw);
    if (n == null || n < min || n > max) {
      issues.add(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].$field',
          message: '$field 必须是 $min 到 $max 之间的整数',
        ),
      );
      return null;
    }
    return n;
  }

  static String? _parseMatch(
    dynamic raw,
    int index,
    List<XyInstructionIssue> issues,
  ) {
    if (raw == null) return 'exact';
    if (raw is String) {
      final v = raw.trim().toLowerCase();
      if (v == 'exact') return 'exact';
      if (v == 'identity' || v == 'title_artist') return 'identity';
    }
    issues.add(
      XyInstructionIssue(
        opIndex: index,
        path: 'ops[$index].match',
        message: 'match 只能是 exact 或 identity',
      ),
    );
    return null;
  }

  static bool? _parseBool(dynamic value) {
    if (value is bool) return value;
    if (value is String) {
      final v = value.trim().toLowerCase();
      if (v == 'true') return true;
      if (v == 'false') return false;
    }
    return null;
  }

  static String? _requireNonEmpty(
    dynamic value,
    int index,
    String field,
    String message,
    List<XyInstructionIssue> issues,
  ) {
    return _validName(value, index, 'ops[$index].$field', message, issues);
  }

  /// [XY] v0.5.2：网页 AI 常附带解释/说明字段；未知字段忽略，
  /// 未知 op 与缺失/错误必填字段仍严格报错。
  static void _rejectUnknown(
    Map<String, dynamic> map,
    Set<String> allowed,
    int? opIndex,
    String pathPrefix,
    List<XyInstructionIssue> issues,
  ) {
    // Intentionally ignored for compatibility.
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
    var attempts = 0;
    while (start >= 0 && attempts < 64) {
      attempts++;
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

  /// 防止超深 JSON 在 jsonDecode 中触发栈溢出。
  static bool _exceedsMaxDepth(String text, int maxDepth) {
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = 0; i < text.length; i++) {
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
      } else if (ch == '{' || ch == '[') {
        depth++;
        if (depth > maxDepth) return true;
      } else if (ch == '}' || ch == ']') {
        depth--;
      }
    }
    return false;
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
        if (depth > kXyInstructionMaxJsonDepth) return null;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) return i;
      }
    }
    return null;
  }
}
