import 'dart:math';

import '../../data/models/playlist.dart';
import '../../data/models/song.dart';
import 'xy_instruction_models.dart';
import 'xy_instruction_telemetry.dart';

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
    final planSw = Stopwatch()..start();
    XyInstructionTelemetry.planBegin(
      ops: document.ops.length,
      playlists: snapshot.playlists.length,
    );
    if (document.ops.length > kXyInstructionMaxOps) {
      final guardPlan = XyInstructionPlan(
        baseFingerprint: snapshot.fingerprint,
        errors: const <XyInstructionIssue>[
          XyInstructionIssue(
            path: 'ops',
            message: '单次最多 $kXyInstructionMaxOps 条指令',
          ),
        ],
        warnings: const <String>[],
        changes: const <XyPlaylistDiff>[],
        upserts: const <Playlist>[],
        resultingPlaylists: List<Playlist>.unmodifiable(snapshot.playlists),
      );
      XyInstructionTelemetry.planEnd(
        sw: planSw,
        plan: guardPlan,
        ops: document.ops.length,
      );
      return guardPlan;
    }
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
      final opSw = Stopwatch()..start();
      try {
        _applyOp(
          document.ops[i],
          i,
          snapshot: snapshot,
          workspace: workspace,
          generateId: generateId,
          warnings: warnings,
        );
        XyInstructionTelemetry.opDone(
          index: i,
          op: document.ops[i].opName,
          ok: true,
          sw: opSw,
        );
      } on _OpError catch (e) {
        XyInstructionTelemetry.opDone(
          index: i,
          op: document.ops[i].opName,
          ok: false,
          sw: opSw,
          issue: e.issue,
        );
        errors.add(e.issue);
        break;
      } catch (e) {
        XyInstructionTelemetry.opDone(
          index: i,
          op: document.ops[i].opName,
          ok: false,
          sw: opSw,
          errType: XyInstructionTelemetry.errType(e),
        );
        errors.add(
          XyInstructionIssue(
            opIndex: i,
            path: 'ops[$i]',
            message: '执行指令时发生内部错误',
          ),
        );
        break;
      }
    }

    if (errors.isNotEmpty) {
      final errorPlan = XyInstructionPlan(
        baseFingerprint: snapshot.fingerprint,
        errors: errors,
        warnings: warnings,
        changes: const <XyPlaylistDiff>[],
        upserts: const <Playlist>[],
        resultingPlaylists: List<Playlist>.unmodifiable(workspace.values),
      );
      XyInstructionTelemetry.planEnd(
        sw: planSw,
        plan: errorPlan,
        ops: document.ops.length,
      );
      return errorPlan;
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
    for (final entry in originalById.entries) {
      if (workspace.containsKey(entry.key)) continue;
      final before = entry.value;
      changes.add(
        XyPlaylistDiff(
          kind: XyDiffKind.delete,
          before: before,
          after: before,
          addedSongs: const <Song>[],
          removedSongs: List<Song>.unmodifiable(before.songs),
          reordered: false,
        ),
      );
    }

    final plan = XyInstructionPlan(
      baseFingerprint: snapshot.fingerprint,
      errors: const <XyInstructionIssue>[],
      warnings: warnings,
      changes: List<XyPlaylistDiff>.unmodifiable(changes),
      upserts: List<Playlist>.unmodifiable(
        changes
            .where((change) => change.kind != XyDiffKind.delete)
            .map((change) => change.after),
      ),
      resultingPlaylists: List<Playlist>.unmodifiable(workspace.values),
    );
    XyInstructionTelemetry.planEnd(
      sw: planSw,
      plan: plan,
      ops: document.ops.length,
    );
    return plan;
  }

  void _applyOp(
    XyInstructionOp op,
    int index, {
    required XyPlaylistSnapshot snapshot,
    required Map<String, Playlist> workspace,
    required String Function(String targetName) generateId,
    required List<String> warnings,
  }) {
    switch (op) {
      case XyMergeOp():
        _applyMerge(op, index, snapshot, workspace, generateId);
      case XyCreateOp():
        _applyCreate(op, index, snapshot, workspace, generateId);
      case XyDeleteOp():
        final playlist = _resolve(workspace.values, op.playlist, index);
        _ensureWritable(playlist, snapshot, index);
        workspace.remove(playlist.id);
      case XyAppendOp():
        _applyAppend(op, index, snapshot, workspace, warnings);
      case XyRemoveSongsOp():
        _applyRemoveSongs(op, index, snapshot, workspace, warnings);
      case XyExtractOp():
        _applyExtract(op, index, snapshot, workspace, generateId, warnings);
      case XyReverseOp():
        final playlist = _resolve(workspace.values, op.playlist, index);
        _ensureWritable(playlist, snapshot, index);
        if (playlist.songs.length < 2) return;
        final reversed = playlist.songs.reversed.toList(growable: false);
        workspace[playlist.id] = playlist.copyWith(
          songs: List<Song>.unmodifiable(reversed),
          songCount: reversed.length,
        );
      case XyShuffleOp():
        final playlist = _resolve(workspace.values, op.playlist, index);
        _ensureWritable(playlist, snapshot, index);
        if (playlist.songs.length < 2) return;
        final songs = List<Song>.from(playlist.songs);
        songs.shuffle(op.seed == null ? Random() : Random(op.seed));
        if (!_sameSongSequence(playlist.songs, songs)) {
          workspace[playlist.id] = playlist.copyWith(
            songs: List<Song>.unmodifiable(songs),
            songCount: songs.length,
          );
        }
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

  void _applyCreate(
    XyCreateOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    String Function(String targetName) generateId,
  ) {
    _ensureTargetNameFree(workspace, op.target, index);
    final id = generateId(op.target);
    _ensureGeneratedId(id, workspace, index);
    workspace[id] = Playlist(
      id: id,
      name: op.target,
      description: op.description,
      songCount: 0,
      songs: const <Song>[],
      isLocal: true,
      sort: _nextSort(workspace),
      ownerAccount: snapshot.currentAccount,
    );
  }

  void _applyAppend(
    XyAppendOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    List<String> warnings,
  ) {
    final target = _resolve(workspace.values, op.playlist, index);
    _ensureWritable(target, snapshot, index);
    _ensureLimit(op.limit, index);
    _ensureSourceList(op.sources, index);
    final sourcePlaylists = <Playlist>[
      for (final name in op.sources) _resolve(workspace.values, name, index),
    ];
    if (sourcePlaylists.any((p) => p.id == target.id)) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].sources',
          message: '来源歌单不能与目标歌单相同',
        ),
      );
    }
    final seen = <String>{for (final song in target.songs) memberKey(song)};
    final added = <Song>[];
    for (final source in sourcePlaylists) {
      for (final song in source.songs) {
        if (op.limit != null && added.length >= op.limit!) break;
        if (op.where != null && !op.where!.matches(song)) continue;
        if (op.dedupe && !seen.add(memberKey(song))) continue;
        added.add(song);
      }
      if (op.limit != null && added.length >= op.limit!) break;
    }
    if (added.isEmpty) {
      warnings.add('歌单「${target.name}」没有可追加的歌曲');
      return;
    }
    final songs = <Song>[...target.songs, ...added];
    _ensureSongsLimit(songs.length, index, target.name);
    workspace[target.id] = target.copyWith(
      songs: List<Song>.unmodifiable(songs),
      songCount: songs.length,
    );
  }

  void _applyRemoveSongs(
    XyRemoveSongsOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    List<String> warnings,
  ) {
    final target = _resolve(workspace.values, op.playlist, index);
    _ensureWritable(target, snapshot, index);
    _ensureLimit(op.limit, index);
    if (op.where.isEmpty) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].where',
          message: 'remove_songs.where 至少需要一个筛选条件',
        ),
      );
    }
    final removed = <Song>[];
    final kept = <Song>[];
    for (final song in target.songs) {
      if (op.limit != null && removed.length >= op.limit!) {
        kept.add(song);
        continue;
      }
      if (op.where.matches(song)) {
        removed.add(song);
      } else {
        kept.add(song);
      }
    }
    if (removed.isEmpty) {
      warnings.add('歌单「${target.name}」没有匹配的歌曲');
      return;
    }
    workspace[target.id] = target.copyWith(
      songs: List<Song>.unmodifiable(kept),
      songCount: kept.length,
    );
  }

  void _applyExtract(
    XyExtractOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    String Function(String targetName) generateId,
    List<String> warnings,
  ) {
    final source = _resolve(workspace.values, op.source, index);
    _ensureTargetNameFree(workspace, op.target, index);
    _ensureLimit(op.limit, index);
    final selected = <Song>[];
    final seen = <String>{};
    for (final song in source.songs) {
      if (op.limit != null && selected.length >= op.limit!) break;
      if (op.where != null && !op.where!.matches(song)) continue;
      if (op.dedupe && !seen.add(memberKey(song))) continue;
      selected.add(song);
    }
    if (selected.isEmpty) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].where',
          message: '没有匹配的歌曲，未创建歌单「${op.target}」',
        ),
      );
    }
    _ensureSongsLimit(selected.length, index, op.target);
    final id = generateId(op.target);
    _ensureGeneratedId(id, workspace, index);
    workspace[id] = Playlist(
      id: id,
      name: op.target,
      songCount: selected.length,
      songs: List<Song>.unmodifiable(selected),
      isLocal: true,
      sort: _nextSort(workspace),
      ownerAccount: snapshot.currentAccount,
    );
  }

  static void _ensureSourceList(List<String> sources, int index) {
    if (sources.isEmpty) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].sources',
          message: 'sources 必须是非空歌单名数组',
        ),
      );
    }
    if (sources.length > kXyInstructionMaxSources) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].sources',
          message: '来源歌单最多 $kXyInstructionMaxSources 个',
        ),
      );
    }
    if (sources.toSet().length != sources.length) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].sources',
          message: 'sources 不能包含重复歌单名',
        ),
      );
    }
  }

  static void _ensureLimit(int? limit, int index) {
    if (limit != null && (limit < 1 || limit > kXyInstructionMaxSelect)) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].limit',
          message: 'limit 必须是 1 到 $kXyInstructionMaxSelect 之间的整数',
        ),
      );
    }
  }

  static void _ensureTargetNameFree(
    Map<String, Playlist> workspace,
    String target,
    int index,
  ) {
    if (workspace.values.any((p) => p.name == target)) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].target',
          message: '目标歌单「$target」已存在，不覆盖已有歌单',
        ),
      );
    }
  }

  static void _ensureGeneratedId(
    String id,
    Map<String, Playlist> workspace,
    int index,
  ) {
    if (id.trim().isEmpty || workspace.containsKey(id)) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].target',
          message: '无法为新歌单生成唯一 ID',
        ),
      );
    }
  }

  static void _ensureSongsLimit(int count, int index, String name) {
    if (count > kXyInstructionMaxSongsPerPlaylist) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index]',
          message: '歌单「$name」歌曲数量将超过上限 $kXyInstructionMaxSongsPerPlaylist 首',
        ),
      );
    }
  }

  static int _nextSort(Map<String, Playlist> workspace) {
    var maxSort = 0;
    for (final p in workspace.values) {
      if (p.sort > maxSort) maxSort = p.sort;
    }
    return maxSort + 1;
  }

  void _applyMerge(
    XyMergeOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    String Function(String targetName) generateId,
  ) {
    _ensureTargetNameFree(workspace, op.target, index);
    _ensureSourceList(op.sources, index);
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
    _ensureSongsLimit(songs.length, index, op.target);
    final id = generateId(op.target);
    _ensureGeneratedId(id, workspace, index);
    workspace[id] = Playlist(
      id: id,
      name: op.target,
      songCount: songs.length,
      songs: List<Song>.unmodifiable(songs),
      isLocal: true,
      sort: _nextSort(workspace),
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
