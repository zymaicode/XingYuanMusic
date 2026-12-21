import '../../data/models/playlist.dart';
import '../../data/models/song.dart';

const int kXyInstructionVersion = 1;
const int kXyInstructionMaxOps = 20;
const int kXyInstructionMaxRawLength = 256 * 1024;
const int kXyInstructionMaxJsonDepth = 32;
const int kXyInstructionMaxSources = 20;
const int kXyInstructionMaxSongsPerPlaylist = 50000;
const int kXyInstructionMaxSelect = 50000;
const int kXyInstructionMaxIntentLength = 500;
const int kXyInstructionMaxDescriptionLength = 500;
const int kXyInstructionMaxFilterOr = 10;
const int kXyInstructionMaxSplitGroups = 30;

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

  /// exact = id+sourceTag；identity = 归一化歌名/歌手/版本标签后跨来源去重。
  final String match;

  const XyMergeOp({
    required this.sources,
    required this.target,
    this.dedupe = true,
    this.match = 'exact',
  });

  @override
  String get opName => 'merge';
}

final class XyDedupeOp extends XyInstructionOp {
  final String playlist;
  final String match;
  const XyDedupeOp({required this.playlist, this.match = 'exact'});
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

class XySortKey {
  final XySortField field;
  final bool descending;
  const XySortKey({required this.field, this.descending = false});
}

final class XySortOp extends XyInstructionOp {
  final String playlist;
  final XySortField field;
  final bool descending;

  /// 非空时按多字段排序；为空时沿用 field/descending 单字段排序。
  final List<XySortKey> keys;

  const XySortOp({
    required this.playlist,
    required this.field,
    this.descending = false,
    this.keys = const <XySortKey>[],
  });

  @override
  String get opName => 'sort';
}

/// 歌曲筛选条件（所有已填条件按 AND 匹配；空条件由各 op 自行决定是否允许）。
class XySongFilter {
  final String? titleContains;
  final String? artistContains;
  final String? albumContains;
  final String? titleEquals;
  final String? artistEquals;
  final String? albumEquals;
  final String? titleNotContains;
  final String? artistNotContains;
  final String? albumNotContains;
  final String? sourceTag;
  final String? sourceTagPrefix;
  final List<String>? sourceTagIn;
  final int? minDurationSec;
  final int? maxDurationSec;

  /// OR 子条件组：非空时至少一个子条件匹配；与顶层其他条件仍为 AND。
  final List<XySongFilter> any;

  const XySongFilter({
    this.titleContains,
    this.artistContains,
    this.albumContains,
    this.titleEquals,
    this.artistEquals,
    this.albumEquals,
    this.titleNotContains,
    this.artistNotContains,
    this.albumNotContains,
    this.sourceTag,
    this.sourceTagPrefix,
    this.sourceTagIn,
    this.minDurationSec,
    this.maxDurationSec,
    this.any = const <XySongFilter>[],
  });

  bool get isEmpty =>
      titleContains == null &&
      artistContains == null &&
      albumContains == null &&
      titleEquals == null &&
      artistEquals == null &&
      albumEquals == null &&
      titleNotContains == null &&
      artistNotContains == null &&
      albumNotContains == null &&
      sourceTag == null &&
      sourceTagPrefix == null &&
      sourceTagIn == null &&
      minDurationSec == null &&
      maxDurationSec == null &&
      any.isEmpty;

  bool matches(Song song) {
    final title = song.title.toLowerCase();
    final artist = song.artist.toLowerCase();
    final album = song.album.toLowerCase();
    if (titleContains != null &&
        !title.contains(titleContains!.toLowerCase())) {
      return false;
    }
    if (artistContains != null &&
        !artist.contains(artistContains!.toLowerCase())) {
      return false;
    }
    if (albumContains != null &&
        !album.contains(albumContains!.toLowerCase())) {
      return false;
    }
    if (titleEquals != null && title != titleEquals!.toLowerCase()) {
      return false;
    }
    if (artistEquals != null && artist != artistEquals!.toLowerCase()) {
      return false;
    }
    if (albumEquals != null && album != albumEquals!.toLowerCase()) {
      return false;
    }
    if (titleNotContains != null &&
        title.contains(titleNotContains!.toLowerCase())) {
      return false;
    }
    if (artistNotContains != null &&
        artist.contains(artistNotContains!.toLowerCase())) {
      return false;
    }
    if (albumNotContains != null &&
        album.contains(albumNotContains!.toLowerCase())) {
      return false;
    }
    // [XY] 与提示词摘要保持一致：sourceTag 为空表示酷狗来源，标签为 kugou。
    final tag = song.sourceTag ?? 'kugou';
    if (sourceTag != null && tag != sourceTag) return false;
    if (sourceTagPrefix != null && !tag.startsWith(sourceTagPrefix!)) {
      return false;
    }
    if (sourceTagIn != null && !sourceTagIn!.contains(tag)) return false;
    final seconds = song.duration.inSeconds;
    if (minDurationSec != null && seconds < minDurationSec!) return false;
    if (maxDurationSec != null && seconds > maxDurationSec!) return false;
    if (any.isNotEmpty && !any.any((f) => f.matches(song))) return false;
    return true;
  }
}

final class XyCreateOp extends XyInstructionOp {
  final String target;
  final String? description;
  const XyCreateOp({required this.target, this.description});
  @override
  String get opName => 'create';
}

final class XyDeleteOp extends XyInstructionOp {
  final String playlist;
  const XyDeleteOp({required this.playlist});
  @override
  String get opName => 'delete';
}

final class XyAppendOp extends XyInstructionOp {
  final String playlist;
  final List<String> sources;
  final XySongFilter? where;
  final bool dedupe;
  final int? limit;
  const XyAppendOp({
    required this.playlist,
    required this.sources,
    this.where,
    this.dedupe = true,
    this.limit,
  });
  @override
  String get opName => 'append';
}

final class XyRemoveSongsOp extends XyInstructionOp {
  final String playlist;
  final XySongFilter where;
  final int? limit;
  const XyRemoveSongsOp({
    required this.playlist,
    required this.where,
    this.limit,
  });
  @override
  String get opName => 'remove_songs';
}

final class XyExtractOp extends XyInstructionOp {
  final String source;
  final String target;
  final XySongFilter? where;
  final bool dedupe;
  final int? limit;
  const XyExtractOp({
    required this.source,
    required this.target,
    this.where,
    this.dedupe = true,
    this.limit,
  });
  @override
  String get opName => 'extract';
}

final class XyReverseOp extends XyInstructionOp {
  final String playlist;
  const XyReverseOp({required this.playlist});
  @override
  String get opName => 'reverse';
}

final class XyShuffleOp extends XyInstructionOp {
  final String playlist;
  final int? seed;
  const XyShuffleOp({required this.playlist, this.seed});
  @override
  String get opName => 'shuffle';
}

final class XyInspectOp extends XyInstructionOp {
  final String scope; // playlists | playlist
  final String? playlist;
  final XySongFilter? where;
  final int? limit;
  const XyInspectOp({
    this.scope = 'playlists',
    this.playlist,
    this.where,
    this.limit,
  });
  @override
  String get opName => 'inspect';
}

final class XyKeepSongsOp extends XyInstructionOp {
  final String playlist;
  final XySongFilter where;
  final int? limit;
  const XyKeepSongsOp({
    required this.playlist,
    required this.where,
    this.limit,
  });
  @override
  String get opName => 'keep_songs';
}

final class XyClearOp extends XyInstructionOp {
  final String playlist;
  const XyClearOp({required this.playlist});
  @override
  String get opName => 'clear';
}

final class XyMoveOp extends XyInstructionOp {
  final String playlist;
  final XySongFilter where;
  final int position; // 1-based
  const XyMoveOp({
    required this.playlist,
    required this.where,
    required this.position,
  });
  @override
  String get opName => 'move';
}

final class XyRestoreOrderOp extends XyInstructionOp {
  final String playlist;
  const XyRestoreOrderOp({required this.playlist});
  @override
  String get opName => 'restore_order';
}

final class XyTrimOp extends XyInstructionOp {
  final String playlist;
  final int keep;
  final String from; // start | end
  const XyTrimOp({
    required this.playlist,
    required this.keep,
    this.from = 'start',
  });
  @override
  String get opName => 'trim';
}

final class XySplitOp extends XyInstructionOp {
  final String playlist;
  final String by; // artist | album | source_tag
  final String? targetPrefix;
  const XySplitOp({
    required this.playlist,
    required this.by,
    this.targetPrefix,
  });
  @override
  String get opName => 'split';
}

final class XyExportOp extends XyInstructionOp {
  final String playlist;
  final String format; // m3u | json
  const XyExportOp({required this.playlist, this.format = 'm3u'});
  @override
  String get opName => 'export';
}

final class XyFavoriteAddOp extends XyInstructionOp {
  final List<String> sources;
  final XySongFilter? where;
  final int? limit;
  const XyFavoriteAddOp({required this.sources, this.where, this.limit});
  @override
  String get opName => 'favorite_add';
}

final class XyFavoriteRemoveOp extends XyInstructionOp {
  final XySongFilter where;
  final int? limit;
  const XyFavoriteRemoveOp({required this.where, this.limit});
  @override
  String get opName => 'favorite_remove';
}

class XyInspectPlaylist {
  final String name;
  final int songCount;
  final int totalDurationSec;
  final int duplicateCount;
  final Map<String, int> sourceTags;
  const XyInspectPlaylist({
    required this.name,
    required this.songCount,
    required this.totalDurationSec,
    required this.duplicateCount,
    required this.sourceTags,
  });
}

class XyInspectResult {
  final int opIndex;
  final String scope; // playlists | playlist | export
  final String? playlistName;
  final List<XyInspectPlaylist> playlists;
  final List<Song> songs;
  final int matchedCount;
  final bool truncated;
  final int totalDurationSec;
  final int duplicateCount;
  final Map<String, int> sourceTags;
  final String? exportText;
  final String? exportFormat;
  const XyInspectResult({
    required this.opIndex,
    required this.scope,
    this.playlistName,
    this.playlists = const <XyInspectPlaylist>[],
    this.songs = const <Song>[],
    this.matchedCount = 0,
    this.truncated = false,
    this.totalDurationSec = 0,
    this.duplicateCount = 0,
    this.sourceTags = const <String, int>{},
    this.exportText,
    this.exportFormat,
  });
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
  final List<XyInspectResult> inspections;
  final List<Song> favoriteSongsBefore;
  final List<Song> favoriteSongsAfter;

  const XyInstructionPlan({
    required this.baseFingerprint,
    required this.errors,
    required this.warnings,
    required this.changes,
    required this.upserts,
    required this.resultingPlaylists,
    this.inspections = const <XyInspectResult>[],
    this.favoriteSongsBefore = const <Song>[],
    this.favoriteSongsAfter = const <Song>[],
  });

  bool get ok => errors.isEmpty;
  bool get favoritesChanged {
    if (favoriteSongsBefore.length != favoriteSongsAfter.length) return true;
    for (var i = 0; i < favoriteSongsBefore.length; i++) {
      if (!favoriteSongsBefore[i].isSameIdentity(favoriteSongsAfter[i])) {
        return true;
      }
    }
    return false;
  }

  bool get hasChanges => changes.isNotEmpty || favoritesChanged;
  bool get canApply => ok && hasChanges;
}

class XyPlaylistSnapshot {
  final String fingerprint;
  final List<Playlist> playlists;
  final String currentAccount;
  final Set<String> protectedIds;
  final List<Song> favoriteSongs;

  const XyPlaylistSnapshot({
    required this.fingerprint,
    required this.playlists,
    required this.currentAccount,
    this.protectedIds = const <String>{'sys:favorite'},
    this.favoriteSongs = const <Song>[],
  });
}

enum XyDiffKind { create, update, rename, delete, unchanged }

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
  int get afterCount => kind == XyDiffKind.delete ? 0 : after.songCount;
}

class XyInstructionUndo {
  final List<String> createdIds;
  final List<Playlist> previousPlaylists;
  final List<Song>? previousFavorites;

  const XyInstructionUndo({
    required this.createdIds,
    required this.previousPlaylists,
    this.previousFavorites,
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
