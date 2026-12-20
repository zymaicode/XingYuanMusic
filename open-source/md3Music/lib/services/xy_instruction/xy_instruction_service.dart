import '../../core/services/xy_event.dart';
import '../../data/models/playlist.dart';
import '../../data/repositories/local_playlist_repository.dart';
import '../../data/models/playlist_edit_snapshot.dart';
import 'xy_instruction_engine.dart';
import 'xy_instruction_models.dart';
import 'xy_instruction_parser.dart';
import 'xy_instruction_prompt.dart';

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
    final parsed = parser.parse(raw);
    if (!parsed.ok) {
      return XyInstructionPreview(parseResult: parsed, plan: null);
    }
    final snapshot = await _captureSnapshot();
    final plan = engine.plan(document: parsed.document!, snapshot: snapshot);
    return XyInstructionPreview(parseResult: parsed, plan: plan);
  }

  Future<XyInstructionApplyResult> apply(XyInstructionPlan plan) async {
    if (plan.errors.isNotEmpty) {
      throw const PlaylistEditValidationException('指令存在错误，不能执行');
    }
    if (!plan.hasChanges) {
      throw const PlaylistEditValidationException('没有可执行的变更');
    }
    final createdIds = <String>[];
    final previous = <Playlist>[];
    for (final change in plan.changes) {
      if (change.before == null) {
        createdIds.add(change.after.id);
      } else {
        previous.add(change.before!);
      }
    }
    await repository.applyEditBatch(
      expectedFingerprint: plan.baseFingerprint,
      upserts: plan.upserts,
    );
    final postSnapshot = await repository.captureEditSnapshot();
    final batchId = 'instr:${DateTime.now().microsecondsSinceEpoch}';
    XyEvent.log('playlist.instruction.apply', <String, Object?>{
      'batch': batchId,
      'changes': plan.changes.length,
      'created': createdIds.length,
      'updated': previous.length,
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
    final undo = result.undo;
    if (undo.createdIds.isEmpty && undo.previousPlaylists.isEmpty) return;
    await repository.applyEditBatch(
      expectedFingerprint: result.postApplyFingerprint,
      upserts: undo.previousPlaylists,
      deletes: undo.createdIds,
    );
    XyEvent.log('playlist.instruction.undo', <String, Object?>{
      'batch': result.batchId,
      'deleted': undo.createdIds.length,
      'restored': undo.previousPlaylists.length,
    });
  }

  Future<String> buildPrompt({bool includeContext = true}) async {
    final snapshot = await _captureSnapshot();
    return XyInstructionPromptBuilder.build(
      snapshot,
      includeContext: includeContext,
    );
  }

  Future<String> buildContextJson() async {
    final snapshot = await _captureSnapshot();
    return XyInstructionPromptBuilder.buildContextJson(snapshot);
  }

  Future<List<Playlist>> loadVisiblePlaylists() async {
    final snapshot = await repository.captureEditSnapshot();
    return snapshot.playlists;
  }

  Future<XyPlaylistSnapshot> _captureSnapshot() async {
    final edit = await repository.captureEditSnapshot();
    return XyPlaylistSnapshot(
      fingerprint: edit.fingerprint,
      playlists: edit.playlists,
      currentAccount: edit.currentAccount,
      protectedIds: edit.protectedIds,
    );
  }
}
