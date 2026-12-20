import 'dart:convert';

import '../../core/services/xy_event.dart';
import '../../data/models/playlist.dart';
import '../../data/repositories/local_playlist_repository.dart';
import '../../data/models/playlist_edit_snapshot.dart';
import 'xy_instruction_engine.dart';
import 'xy_instruction_models.dart';
import 'xy_instruction_parser.dart';
import 'xy_instruction_prompt.dart';
import 'xy_instruction_telemetry.dart';

class XyInstructionPreview {
  final XyParseResult parseResult;
  final XyInstructionPlan? plan;

  const XyInstructionPreview({required this.parseResult, required this.plan});

  bool get ok => parseResult.ok && plan != null && plan!.ok;
}

/// 独立 DSL 服务：连接纯函数引擎与本地歌单仓储。
class XyPlaylistInstructionService {
  final XyInstructionParser parser;
  final XyInstructionEngine engine;
  final LocalPlaylistRepository repository;

  XyPlaylistInstructionService({
    this.parser = const XyInstructionParser(),
    this.engine = const XyInstructionEngine(),
    LocalPlaylistRepository? repository,
  }) : repository = repository ?? LocalPlaylistRepository.instance;

  Future<XyInstructionPreview> preview(String raw) async {
    final sw = Stopwatch()..start();
    XyInstructionTelemetry.log('preview.begin', <String, Object?>{
      'len': raw.length,
    });
    try {
      final parsed = parser.parse(raw);
      if (!parsed.ok) {
        XyInstructionTelemetry.log('preview.end', <String, Object?>{
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'parse_ok': false,
          'ops': 0,
          'changes': 0,
          'warnings': 0,
          'errs': parsed.issues.length,
          'paths': XyInstructionTelemetry.issuePaths(parsed.issues),
        });
        return XyInstructionPreview(parseResult: parsed, plan: null);
      }
      final snapshot = await _captureSnapshot();
      final plan = engine.plan(document: parsed.document!, snapshot: snapshot);
      final errors = <XyInstructionIssue>[...parsed.issues, ...plan.errors];
      XyInstructionTelemetry.log('preview.end', <String, Object?>{
        'ok': plan.ok,
        'ms': sw.elapsedMilliseconds,
        'parse_ok': true,
        'ops': parsed.document!.ops.length,
        'changes': plan.changes.length,
        'warnings': plan.warnings.length,
        'errs': errors.length,
        'paths': XyInstructionTelemetry.issuePaths(errors),
      });
      return XyInstructionPreview(parseResult: parsed, plan: plan);
    } catch (e) {
      XyInstructionTelemetry.log('preview.fail', <String, Object?>{
        'ms': sw.elapsedMilliseconds,
        'err': XyInstructionTelemetry.errType(e),
      });
      rethrow;
    }
  }

  Future<XyInstructionApplyResult> apply(XyInstructionPlan plan) async {
    final sw = Stopwatch()..start();
    final creates = plan.changes
        .where((c) => c.kind == XyDiffKind.create)
        .length;
    final updates = plan.changes
        .where(
          (c) => c.kind == XyDiffKind.update || c.kind == XyDiffKind.rename,
        )
        .length;
    final deletes = plan.changes
        .where((c) => c.kind == XyDiffKind.delete)
        .length;
    XyInstructionTelemetry.log('apply.begin', <String, Object?>{
      'changes': plan.changes.length,
      'creates': creates,
      'updates': updates,
      'deletes': deletes,
    });
    if (plan.errors.isNotEmpty) {
      XyInstructionTelemetry.log('apply.fail', <String, Object?>{
        'ms': sw.elapsedMilliseconds,
        'stage': 'validate',
        'err': 'plan_errors',
        'errs': plan.errors.length,
      });
      throw const PlaylistEditValidationException('指令存在错误，不能执行');
    }
    if (!plan.hasChanges) {
      XyInstructionTelemetry.log('apply.fail', <String, Object?>{
        'ms': sw.elapsedMilliseconds,
        'stage': 'validate',
        'err': 'no_changes',
      });
      throw const PlaylistEditValidationException('没有可执行的变更');
    }
    final createdIds = <String>[];
    final deleteIds = <String>[];
    final previous = <Playlist>[];
    for (final change in plan.changes) {
      if (change.kind == XyDiffKind.delete) {
        deleteIds.add(change.before!.id);
        previous.add(change.before!);
      } else if (change.before == null) {
        createdIds.add(change.after.id);
      } else {
        previous.add(change.before!);
      }
    }
    try {
      await repository.applyEditBatch(
        expectedFingerprint: plan.baseFingerprint,
        upserts: plan.upserts,
        deletes: deleteIds,
      );
    } catch (e) {
      XyInstructionTelemetry.log('apply.fail', <String, Object?>{
        'ms': sw.elapsedMilliseconds,
        'stage': 'repo',
        'err': XyInstructionTelemetry.errType(e),
      });
      rethrow;
    }
    XyPlaylistSnapshot postSnapshot;
    try {
      postSnapshot = await _captureSnapshot();
    } catch (e) {
      XyInstructionTelemetry.log('apply.fail', <String, Object?>{
        'ms': sw.elapsedMilliseconds,
        'stage': 'post_snapshot',
        'err': XyInstructionTelemetry.errType(e),
      });
      rethrow;
    }
    final batchId = 'instr:${DateTime.now().microsecondsSinceEpoch}';
    XyEvent.log('playlist.instruction.apply', <String, Object?>{
      'batch': batchId,
      'changes': plan.changes.length,
      'created': createdIds.length,
      'updated': updates,
      'deleted': deleteIds.length,
      'ms': sw.elapsedMilliseconds,
      'ok': true,
    });
    XyInstructionTelemetry.log('apply.end', <String, Object?>{
      'ok': true,
      'ms': sw.elapsedMilliseconds,
      'changes': plan.changes.length,
      'created': createdIds.length,
      'updated': updates,
      'deleted': deleteIds.length,
    });
    return XyInstructionApplyResult(
      batchId: batchId,
      appliedAt: DateTime.now(),
      changes: plan.changes,
      postApplyFingerprint: postSnapshot.fingerprint,
      undo: XyInstructionUndo(
        createdIds: List<String>.unmodifiable(createdIds),
        previousPlaylists: List<Playlist>.unmodifiable(previous),
      ),
    );
  }

  Future<void> undo(XyInstructionApplyResult result) async {
    final sw = Stopwatch()..start();
    final undo = result.undo;
    XyInstructionTelemetry.log('undo.begin', <String, Object?>{
      'created': undo.createdIds.length,
      'restored': undo.previousPlaylists.length,
    });
    if (undo.createdIds.isEmpty && undo.previousPlaylists.isEmpty) {
      XyInstructionTelemetry.log('undo.end', <String, Object?>{
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'deleted': 0,
        'restored': 0,
        'noop': true,
      });
      return;
    }
    try {
      await repository.applyEditBatch(
        expectedFingerprint: result.postApplyFingerprint,
        upserts: undo.previousPlaylists,
        deletes: undo.createdIds,
      );
    } catch (e) {
      XyInstructionTelemetry.log('undo.fail', <String, Object?>{
        'ms': sw.elapsedMilliseconds,
        'err': XyInstructionTelemetry.errType(e),
      });
      rethrow;
    }
    XyEvent.log('playlist.instruction.undo', <String, Object?>{
      'batch': result.batchId,
      'deleted': undo.createdIds.length,
      'restored': undo.previousPlaylists.length,
      'ms': sw.elapsedMilliseconds,
      'ok': true,
    });
    XyInstructionTelemetry.log('undo.end', <String, Object?>{
      'ok': true,
      'ms': sw.elapsedMilliseconds,
      'deleted': undo.createdIds.length,
      'restored': undo.previousPlaylists.length,
    });
  }

  Future<String> buildPrompt({bool includeContext = true}) async {
    final sw = Stopwatch()..start();
    try {
      final snapshot = await _captureSnapshot();
      final text = XyInstructionPromptBuilder.build(
        snapshot,
        includeContext: includeContext,
      );
      final visible = snapshot.playlists
          .where((p) => !snapshot.protectedIds.contains(p.id))
          .length;
      XyInstructionTelemetry.log('prompt.build', <String, Object?>{
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'include_context': includeContext,
        'bytes': utf8.encode(text).length,
        'playlists': visible,
      });
      return text;
    } catch (e) {
      XyInstructionTelemetry.log('prompt.build', <String, Object?>{
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'include_context': includeContext,
        'err': XyInstructionTelemetry.errType(e),
      });
      rethrow;
    }
  }

  Future<String> buildContextJson() async {
    final sw = Stopwatch()..start();
    try {
      final snapshot = await _captureSnapshot();
      final text = XyInstructionPromptBuilder.buildContextJson(snapshot);
      XyInstructionTelemetry.log('context.build', <String, Object?>{
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'bytes': utf8.encode(text).length,
        'playlists': snapshot.playlists.length,
      });
      return text;
    } catch (e) {
      XyInstructionTelemetry.log('context.build', <String, Object?>{
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'err': XyInstructionTelemetry.errType(e),
      });
      rethrow;
    }
  }

  Future<List<Playlist>> loadVisiblePlaylists() async {
    final sw = Stopwatch()..start();
    try {
      final snapshot = await repository.captureEditSnapshot();
      XyInstructionTelemetry.log('playlists.load', <String, Object?>{
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'count': snapshot.playlists.length,
      });
      return snapshot.playlists;
    } catch (e) {
      XyInstructionTelemetry.log('playlists.load', <String, Object?>{
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'err': XyInstructionTelemetry.errType(e),
      });
      rethrow;
    }
  }

  Future<XyPlaylistSnapshot> _captureSnapshot() async {
    final sw = Stopwatch()..start();
    try {
      final edit = await repository.captureEditSnapshot();
      final snapshot = XyPlaylistSnapshot(
        fingerprint: edit.fingerprint,
        playlists: edit.playlists,
        currentAccount: edit.currentAccount,
        protectedIds: edit.protectedIds,
      );
      XyInstructionTelemetry.log('snapshot', <String, Object?>{
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'playlists': edit.playlists.length,
        'protected': edit.protectedIds.length,
      });
      return snapshot;
    } catch (e) {
      XyInstructionTelemetry.log('snapshot', <String, Object?>{
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'err': XyInstructionTelemetry.errType(e),
      });
      rethrow;
    }
  }
}
