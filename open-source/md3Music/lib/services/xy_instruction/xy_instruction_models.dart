import '../../data/models/playlist.dart';
import '../../data/models/song.dart';

const int kXyInstructionVersion = 1;
const int kXyInstructionMaxOps = 20;

class XyInstructionIssue {
  final int? opIndex;
  final String path;
  final String message;

  const XyInstructionIssue({
    this.opIndex,
    required this.path,
    required this.message,
  });

  String get display {
    final prefix = opIndex == null ? '' : '第 ${opIndex! + 1} 条指令：';
    return '$prefix$message';
  }

  @override
  String toString() => display;
}

sealed class XyInstructionOp {
  const XyInstructionOp();
  String get opName;
}

final class XyMergeOp extends XyInstructionOp {
  final List<String> sources;
  final String target;
  final bool dedupe;

  const XyMergeOp({
    required this.sources,
    required this.target,
    this.dedupe = true,
  });

  @override
  String get opName => 'merge';
}

final class XyDedupeOp extends XyInstructionOp {
  final String playlist;
  const XyDedupeOp({required this.playlist});
  @override
  String get opName => 'dedupe';
}

final class XyRenameOp extends XyInstructionOp {
  final String playlist;
  final String newName;
  const XyRenameOp({required this.playlist, required this.newName});
  @override
  String get opName => 'rename';
}

enum XySortField { title, artist, album, duration }

final class XySortOp extends XyInstructionOp {
  final String playlist;
  final XySortField field;
  final bool descending;

  const XySortOp({
    required this.playlist,
    required this.field,
    this.descending = false,
  });

  @override
  String get opName => 'sort';
}

class XyInstructionDocument {
  final int version;
  final String intent;
  final List<XyInstructionOp> ops;

  const XyInstructionDocument({
    required this.version,
    required this.intent,
    required this.ops,
  });
}

class XyParseResult {
  final XyInstructionDocument? document;
  final List<XyInstructionIssue> issues;

  const XyParseResult({required this.document, required this.issues});

  bool get ok => document != null && issues.isEmpty;
}

class XyInstructionPlan {
  final String baseFingerprint;
  final List<XyInstructionIssue> errors;
  final List<String> warnings;
  final List<XyPlaylistDiff> changes;
  final List<Playlist> upserts;
  final List<Playlist> resultingPlaylists;

  const XyInstructionPlan({
    required this.baseFingerprint,
    required this.errors,
    required this.warnings,
    required this.changes,
    required this.upserts,
    required this.resultingPlaylists,
  });

  bool get ok => errors.isEmpty;
  bool get hasChanges => changes.isNotEmpty;
  bool get canApply => ok && hasChanges;
}

class XyPlaylistSnapshot {
  final String fingerprint;
  final List<Playlist> playlists;
  final String currentAccount;
  final Set<String> protectedIds;

  const XyPlaylistSnapshot({
    required this.fingerprint,
    required this.playlists,
    required this.currentAccount,
    this.protectedIds = const <String>{'sys:favorite'},
  });
}

enum XyDiffKind { create, update, rename, unchanged }

class XyPlaylistDiff {
  final XyDiffKind kind;
  final Playlist? before;
  final Playlist after;
  final List<Song> addedSongs;
  final List<Song> removedSongs;
  final bool reordered;

  const XyPlaylistDiff({
    required this.kind,
    required this.before,
    required this.after,
    required this.addedSongs,
    required this.removedSongs,
    required this.reordered,
  });

  String get playlistName => after.name;
  int get beforeCount => before?.songCount ?? 0;
  int get afterCount => after.songCount;
}

class XyInstructionUndo {
  final List<String> createdIds;
  final List<Playlist> previousPlaylists;

  const XyInstructionUndo({
    required this.createdIds,
    required this.previousPlaylists,
  });
}

class XyInstructionApplyResult {
  final String batchId;
  final DateTime appliedAt;
  final List<XyPlaylistDiff> changes;
  final String postApplyFingerprint;
  final XyInstructionUndo undo;

  const XyInstructionApplyResult({
    required this.batchId,
    required this.appliedAt,
    required this.changes,
    required this.postApplyFingerprint,
    required this.undo,
  });
}
