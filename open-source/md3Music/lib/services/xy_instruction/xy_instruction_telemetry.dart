import '../../core/services/xy_event.dart';
import 'xy_instruction_models.dart';

/// [XY] DSL 全链路埋点：事件统一使用 `playlist.instruction.*` 前缀。
///
/// 隐私红线（R-5）：只记录计数、耗时、op 名称、错误路径和错误类型；
/// 不记录原始 JSON、歌单名、歌曲名/歌手、账号或剪贴板文本。
class XyInstructionTelemetry {
  XyInstructionTelemetry._();

  static const String prefix = 'playlist.instruction';

  static void Function(String name, Map<String, Object?> fields)? _debugSink;

  /// 测试专用：注入内存 sink；传 null 恢复默认 XyEvent。
  static void setDebugSink(
    void Function(String name, Map<String, Object?> fields)? sink,
  ) {
    _debugSink = sink;
  }

  static void log(String name, Map<String, Object?> fields) {
    try {
      final event = '$prefix.$name';
      final safe = _sanitizeMap(fields);
      final sink = _debugSink;
      if (sink != null) {
        sink(event, safe);
      } else {
        XyEvent.log(event, safe);
      }
    } catch (_) {
      // 埋点失败静默，不能影响 DSL 主流程。
    }
  }

  static void action(String act, {Map<String, Object?> extra = const {}}) {
    log('action', <String, Object?>{'act': act, ...extra});
  }

  static void parseBegin(int rawLength) {
    log('parse.begin', <String, Object?>{'len': rawLength});
  }

  static void parseEnd({
    required Stopwatch sw,
    required int rawLength,
    required XyParseResult result,
  }) {
    sw.stop();
    log('parse.end', <String, Object?>{
      'ok': result.ok,
      'ms': sw.elapsedMilliseconds,
      'len': rawLength,
      'ops': result.document?.ops.length ?? 0,
      'errs': result.issues.length,
      'paths': issuePaths(result.issues),
    });
  }

  static void planBegin({required int ops, required int playlists}) {
    log('plan.begin', <String, Object?>{'ops': ops, 'playlists': playlists});
  }

  static void opDone({
    required int index,
    required String op,
    required bool ok,
    required Stopwatch sw,
    XyInstructionIssue? issue,
    String? errType,
  }) {
    sw.stop();
    final fields = <String, Object?>{
      'idx': index + 1,
      'op': op,
      'ok': ok,
      'ms': sw.elapsedMilliseconds,
    };
    if (issue != null) fields['path'] = issue.path;
    if (errType != null) fields['err'] = errType;
    log('op', fields);
  }

  static void planEnd({
    required Stopwatch sw,
    required XyInstructionPlan plan,
    required int ops,
  }) {
    sw.stop();
    log('plan.end', <String, Object?>{
      'ok': plan.ok,
      'ms': sw.elapsedMilliseconds,
      'ops': ops,
      ...planSummary(plan),
    });
  }

  static Map<String, Object?> planSummary(XyInstructionPlan plan) {
    var creates = 0;
    var updates = 0;
    var renames = 0;
    var deletes = 0;
    var added = 0;
    var removed = 0;
    var reorders = 0;
    for (final change in plan.changes) {
      switch (change.kind) {
        case XyDiffKind.create:
          creates++;
        case XyDiffKind.update:
          updates++;
        case XyDiffKind.rename:
          renames++;
        case XyDiffKind.delete:
          deletes++;
        case XyDiffKind.unchanged:
          break;
      }
      added += change.addedSongs.length;
      removed += change.removedSongs.length;
      if (change.reordered) reorders++;
    }
    return <String, Object?>{
      'changes': plan.changes.length,
      'creates': creates,
      'updates': updates,
      'renames': renames,
      'deletes': deletes,
      'added': added,
      'removed': removed,
      'reorders': reorders,
      'warnings': plan.warnings.length,
      'errs': plan.errors.length,
      'paths': issuePaths(plan.errors),
    };
  }

  static Map<String, Object?> parseSummary(XyParseResult result) {
    return <String, Object?>{
      'ok': result.ok,
      'ops': result.document?.ops.length ?? 0,
      'errs': result.issues.length,
      'paths': issuePaths(result.issues),
    };
  }

  /// 只保留错误路径（由解析器/引擎生成，不含用户输入），最多 5 个。
  static String issuePaths(List<XyInstructionIssue> issues) {
    if (issues.isEmpty) return '';
    final out = <String>[];
    for (final issue in issues.take(5)) {
      out.add(issue.path);
    }
    return out.join(',');
  }

  static String errType(Object error) => error.runtimeType.toString();

  static Map<String, Object?> _sanitizeMap(Map<String, Object?> fields) {
    final out = <String, Object?>{};
    for (final entry in fields.entries) {
      out[entry.key] = _sanitizeValue(entry.value);
    }
    return out;
  }

  static Object? _sanitizeValue(Object? value) {
    if (value == null || value is num || value is bool || value is String) {
      return value;
    }
    if (value is Enum) return value.name;
    if (value is Duration) return value.inMilliseconds;
    if (value is Iterable) {
      return value.take(20).map(_sanitizeValue).join(',');
    }
    return value.runtimeType.toString();
  }
}
