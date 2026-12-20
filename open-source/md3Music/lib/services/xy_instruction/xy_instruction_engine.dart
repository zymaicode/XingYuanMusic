import '../../data/models/playlist.dart';
import '../../data/models/song.dart';
import 'xy_instruction_models.dart';

class _OpError implements Exception {
  final XyInstructionIssue issue;
  const _OpError(this.issue);
}

/// 纯函数 DSL 操作引擎：指令 + 本地歌单快照 → 变更计划（不落库）。
class XyInstructionEngine {
  const XyInstructionEngine();

  static String memberKey(Song song) =>
      '${song.id}\u0000${song.sourceTag ?? ''}';

  XyInstructionPlan plan({
    required XyInstructionDocument document,
    required XyPlaylistSnapshot snapshot,
    String Function(String targetName)? idFactory,
  }) {
    final originalById = <String, Playlist>{
      for (final p in snapshot.playlists) p.id: p,
    };
    final workspace = <String, Playlist>{...originalById};
    var autoCounter = 0;
    String generateId(String name) {
      if (idFactory != null) return idFactory(name);
      autoCounter++;
      return 'local:instr:${DateTime.now().microsecondsSinceEpoch}:$autoCounter';
    }

    final errors = <XyInstructionIssue>[];
    final warnings = <String>[];
    for (var i = 0; i < document.ops.length; i++) {
      try {
        _applyOp(
          document.ops[i],
          i,
          snapshot: snapshot,
          workspace: workspace,
          generateId: generateId,
        );
      } on _OpError catch (e) {
        errors.add(e.issue);
        break;
      }
    }

    if (errors.isNotEmpty) {
      return XyInstructionPlan(
        baseFingerprint: snapshot.fingerprint,
        errors: errors,
        warnings: warnings,
        changes: const <XyPlaylistDiff>[],
        upserts: const <Playlist>[],
        resultingPlaylists: List<Playlist>.unmodifiable(workspace.values),
      );
    }

    final changes = <XyPlaylistDiff>[];
    for (final entry in workspace.entries) {
      final after = entry.value;
      final before = originalById[entry.key];
      if (before == null) {
        changes.add(
          XyPlaylistDiff(
            kind: XyDiffKind.create,
            before: null,
            after: after,
            addedSongs: List<Song>.unmodifiable(after.songs),
            removedSongs: const <Song>[],
            reordered: false,
          ),
        );
        continue;
      }
      if (_sameContent(before, after)) continue;
      final added = <Song>[];
      final removed = <Song>[];
      _collectSongDelta(before.songs, after.songs, added, removed);
      final reordered =
          added.isEmpty &&
          removed.isEmpty &&
          !_sameSongSequence(before.songs, after.songs);
      final kind =
          added.isEmpty &&
              removed.isEmpty &&
              !reordered &&
              before.name != after.name
          ? XyDiffKind.rename
          : XyDiffKind.update;
      changes.add(
        XyPlaylistDiff(
          kind: kind,
          before: before,
          after: after,
          addedSongs: List<Song>.unmodifiable(added),
          removedSongs: List<Song>.unmodifiable(removed),
          reordered: reordered,
        ),
      );
    }

    return XyInstructionPlan(
      baseFingerprint: snapshot.fingerprint,
      errors: const <XyInstructionIssue>[],
      warnings: warnings,
      changes: List<XyPlaylistDiff>.unmodifiable(changes),
      upserts: List<Playlist>.unmodifiable(
        changes.map((change) => change.after),
      ),
      resultingPlaylists: List<Playlist>.unmodifiable(workspace.values),
    );
  }

  void _applyOp(
    XyInstructionOp op,
    int index, {
    required XyPlaylistSnapshot snapshot,
    required Map<String, Playlist> workspace,
    required String Function(String targetName) generateId,
  }) {
    switch (op) {
      case XyMergeOp():
        _applyMerge(op, index, snapshot, workspace, generateId);
      case XyDedupeOp():
        final playlist = _resolve(workspace.values, op.playlist, index);
        _ensureWritable(playlist, snapshot, index);
        final seen = <String>{};
        final songs = <Song>[];
        for (final song in playlist.songs) {
          if (seen.add(memberKey(song))) songs.add(song);
        }
        if (songs.length != playlist.songs.length) {
          workspace[playlist.id] = playlist.copyWith(
            songs: List<Song>.unmodifiable(songs),
            songCount: songs.length,
          );
        }
      case XyRenameOp():
        final playlist = _resolve(workspace.values, op.playlist, index);
        _ensureWritable(playlist, snapshot, index);
        if (op.newName == playlist.name) return;
        final duplicate = workspace.values.any(
          (p) => p.id != playlist.id && p.name == op.newName,
        );
        if (duplicate) {
          throw _OpError(
            XyInstructionIssue(
              opIndex: index,
              path: 'ops[$index].newName',
              message: '已有同名歌单「${op.newName}」',
            ),
          );
        }
        workspace[playlist.id] = playlist.copyWith(name: op.newName);
      case XySortOp():
        final playlist = _resolve(workspace.values, op.playlist, index);
        _ensureWritable(playlist, snapshot, index);
        final indexed = playlist.songs.asMap().entries.toList();
        indexed.sort((a, b) {
          final c = _compareSong(a.value, b.value, op.field);
          if (c != 0) return op.descending ? -c : c;
          return a.key.compareTo(b.key);
        });
        final sorted = indexed.map((e) => e.value).toList(growable: false);
        if (!_sameSongSequence(playlist.songs, sorted)) {
          workspace[playlist.id] = playlist.copyWith(
            songs: List<Song>.unmodifiable(sorted),
            songCount: sorted.length,
          );
        }
    }
  }

  void _applyMerge(
    XyMergeOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    String Function(String targetName) generateId,
  ) {
    final targetExists = workspace.values.any((p) => p.name == op.target);
    if (targetExists) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].target',
          message: '目标歌单「${op.target}」已存在，不覆盖已有歌单',
        ),
      );
    }
    final sourcePlaylists = <Playlist>[
      for (final name in op.sources) _resolve(workspace.values, name, index),
    ];
    final songs = <Song>[];
    final seen = <String>{};
    for (final playlist in sourcePlaylists) {
      for (final song in playlist.songs) {
        if (op.dedupe && !seen.add(memberKey(song))) continue;
        songs.add(song);
      }
    }
    final id = generateId(op.target);
    if (id.trim().isEmpty || workspace.containsKey(id)) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].target',
          message: '无法为新歌单生成唯一 ID',
        ),
      );
    }
    var maxSort = 0;
    for (final p in workspace.values) {
      if (p.sort > maxSort) maxSort = p.sort;
    }
    workspace[id] = Playlist(
      id: id,
      name: op.target,
      songCount: songs.length,
      songs: List<Song>.unmodifiable(songs),
      isLocal: true,
      sort: maxSort + 1,
      ownerAccount: snapshot.currentAccount,
    );
  }

  static Playlist _resolve(Iterable<Playlist> all, String name, int opIndex) {
    final matches = all.where((p) => p.name == name).toList(growable: false);
    if (matches.isEmpty) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: opIndex,
          path: 'ops[$opIndex].playlist',
          message: '找不到歌单「$name」',
        ),
      );
    }
    if (matches.length > 1) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: opIndex,
          path: 'ops[$opIndex].playlist',
          message: '存在多个同名歌单「$name」，请先重命名后再用指令操作',
        ),
      );
    }
    return matches.single;
  }

  static void _ensureWritable(
    Playlist playlist,
    XyPlaylistSnapshot snapshot,
    int opIndex,
  ) {
    if (snapshot.protectedIds.contains(playlist.id)) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: opIndex,
          path: 'ops[$opIndex].playlist',
          message: '歌单「${playlist.name}」受保护，不能通过指令修改',
        ),
      );
    }
  }

  static int _compareSong(Song a, Song b, XySortField field) {
    switch (field) {
      case XySortField.title:
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case XySortField.artist:
        return a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
      case XySortField.album:
        return a.album.toLowerCase().compareTo(b.album.toLowerCase());
      case XySortField.duration:
        return a.duration.compareTo(b.duration);
    }
  }

  static bool _sameContent(Playlist a, Playlist b) =>
      a.name == b.name && _sameSongSequence(a.songs, b.songs);

  static bool _sameSongSequence(List<Song> a, List<Song> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (memberKey(a[i]) != memberKey(b[i])) return false;
    }
    return true;
  }

  static void _collectSongDelta(
    List<Song> before,
    List<Song> after,
    List<Song> added,
    List<Song> removed,
  ) {
    final beforeCounts = <String, int>{};
    final afterCounts = <String, int>{};
    for (final s in before) {
      final k = memberKey(s);
      beforeCounts[k] = (beforeCounts[k] ?? 0) + 1;
    }
    for (final s in after) {
      final k = memberKey(s);
      afterCounts[k] = (afterCounts[k] ?? 0) + 1;
    }
    final remainBefore = Map<String, int>.from(beforeCounts);
    for (final s in after) {
      final k = memberKey(s);
      final count = remainBefore[k] ?? 0;
      if (count > 0) {
        remainBefore[k] = count - 1;
      } else {
        added.add(s);
      }
    }
    final remainAfter = Map<String, int>.from(afterCounts);
    for (final s in before) {
      final k = memberKey(s);
      final count = remainAfter[k] ?? 0;
      if (count > 0) {
        remainAfter[k] = count - 1;
      } else {
        removed.add(s);
      }
    }
  }
}
