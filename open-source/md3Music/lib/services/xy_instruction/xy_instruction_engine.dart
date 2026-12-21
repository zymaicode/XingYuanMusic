import 'dart:convert';
import 'dart:math';

import '../../data/models/playlist.dart';
import '../../data/models/song.dart';
import '../xy_identity/xy_song_identity_adapter.dart';
import '../xy_identity/xy_song_normalizer.dart';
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
        favoriteSongsBefore: snapshot.favoriteSongs,
        favoriteSongsAfter: snapshot.favoriteSongs,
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
    final inspections = <XyInspectResult>[];
    final favorites = List<Song>.from(snapshot.favoriteSongs);
    for (var i = 0; i < document.ops.length; i++) {
      final opSw = Stopwatch()..start();
      try {
        _applyOp(
          document.ops[i],
          i,
          snapshot: snapshot,
          workspace: workspace,
          originalById: originalById,
          favorites: favorites,
          generateId: generateId,
          warnings: warnings,
          inspections: inspections,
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
        favoriteSongsBefore: snapshot.favoriteSongs,
        favoriteSongsAfter: snapshot.favoriteSongs,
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
      inspections: List<XyInspectResult>.unmodifiable(inspections),
      favoriteSongsBefore: snapshot.favoriteSongs,
      favoriteSongsAfter: List<Song>.unmodifiable(favorites),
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
    required Map<String, Playlist> originalById,
    required List<Song> favorites,
    required String Function(String targetName) generateId,
    required List<String> warnings,
    required List<XyInspectResult> inspections,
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
      case XyInspectOp():
        inspections.add(_inspect(op, index, workspace, favorites, snapshot));
      case XyKeepSongsOp():
        _applyKeepSongs(op, index, snapshot, workspace, warnings);
      case XyClearOp():
        _applyClear(op, index, snapshot, workspace, warnings);
      case XyMoveOp():
        _applyMove(op, index, snapshot, workspace, warnings);
      case XyRestoreOrderOp():
        _applyRestoreOrder(
          op,
          index,
          snapshot,
          workspace,
          originalById,
          warnings,
        );
      case XyTrimOp():
        _applyTrim(op, index, snapshot, workspace, warnings);
      case XySplitOp():
        _applySplit(op, index, snapshot, workspace, generateId);
      case XyExportOp():
        inspections.add(_export(op, index, workspace));
      case XyFavoriteAddOp():
        _applyFavoriteAdd(op, index, workspace, favorites, warnings);
      case XyFavoriteRemoveOp():
        _applyFavoriteRemove(op, index, favorites, warnings);
      case XyDedupeOp():
        final playlist = _resolve(workspace.values, op.playlist, index);
        _ensureWritable(playlist, snapshot, index);
        final seen = <String>{};
        final songs = <Song>[];
        for (final song in playlist.songs) {
          if (seen.add(_dedupeKey(song, op.match))) songs.add(song);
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
        final keys = op.keys.isEmpty
            ? <XySortKey>[XySortKey(field: op.field, descending: op.descending)]
            : op.keys;
        indexed.sort((a, b) {
          for (final k in keys) {
            final c = _compareSong(a.value, b.value, k.field);
            if (c != 0) return k.descending ? -c : c;
          }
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

  static String _dedupeKey(Song song, String match) {
    if (match != 'identity') return memberKey(song);
    final id = XySongNormalizer.normalize(XySongIdentityAdapter.fromSong(song));
    if (id.baseTitle.isEmpty || id.artistsUnknown) return memberKey(song);
    final qualifiers =
        id.unknownVersionQualifiers.map((e) => e.toLowerCase()).toList()
          ..sort();
    final seconds = song.duration.inSeconds;
    final bucket = seconds > 0 ? (seconds / 2).round() : 0;
    return [
      id.baseTitle,
      id.artists.join(','),
      id.versionSignature,
      qualifiers.join(','),
      bucket,
    ].join('|');
  }

  Map<String, Object?> _stats(List<Song> songs) {
    var duration = 0;
    final tags = <String, int>{};
    final seen = <String>{};
    var duplicates = 0;
    for (final song in songs) {
      duration += song.duration.inSeconds;
      final tag = song.sourceTag ?? 'kugou';
      tags[tag] = (tags[tag] ?? 0) + 1;
      if (!seen.add(memberKey(song))) duplicates++;
    }
    return <String, Object?>{
      'duration': duration,
      'tags': tags,
      'duplicates': duplicates,
    };
  }

  XyInspectResult _inspect(
    XyInspectOp op,
    int index,
    Map<String, Playlist> workspace,
    List<Song> favorites,
    XyPlaylistSnapshot snapshot,
  ) {
    if (op.scope == 'favorites') {
      final matched = op.where == null
          ? favorites
          : favorites.where(op.where!.matches).toList();
      final limited = op.limit != null && matched.length > op.limit!
          ? matched.take(op.limit!).toList()
          : matched;
      final stats = _stats(matched);
      return XyInspectResult(
        opIndex: index,
        scope: 'favorites',
        playlistName: '我喜欢',
        songs: List<Song>.unmodifiable(limited),
        matchedCount: matched.length,
        truncated: limited.length != matched.length,
        totalDurationSec: stats['duration']! as int,
        duplicateCount: stats['duplicates']! as int,
        sourceTags: Map<String, int>.unmodifiable(
          stats['tags']! as Map<String, int>,
        ),
      );
    }
    if (op.scope == 'playlist') {
      final playlist = _resolve(workspace.values, op.playlist ?? '', index);
      final matched = op.where == null
          ? playlist.songs
          : playlist.songs.where(op.where!.matches).toList();
      final limited = op.limit != null && matched.length > op.limit!
          ? matched.take(op.limit!).toList()
          : matched;
      final stats = _stats(matched);
      return XyInspectResult(
        opIndex: index,
        scope: 'playlist',
        playlistName: playlist.name,
        songs: List<Song>.unmodifiable(limited),
        matchedCount: matched.length,
        truncated: limited.length != matched.length,
        totalDurationSec: stats['duration']! as int,
        duplicateCount: stats['duplicates']! as int,
        sourceTags: Map<String, int>.unmodifiable(
          stats['tags']! as Map<String, int>,
        ),
      );
    }
    final all = workspace.values
        .where((p) => !snapshot.protectedIds.contains(p.id))
        .toList(growable: false);
    final limited = op.limit != null && all.length > op.limit!
        ? all.take(op.limit!).toList()
        : all;
    final summaries = <XyInspectPlaylist>[];
    for (final playlist in limited) {
      final stats = _stats(playlist.songs);
      summaries.add(
        XyInspectPlaylist(
          name: playlist.name,
          songCount: playlist.songCount,
          totalDurationSec: stats['duration']! as int,
          duplicateCount: stats['duplicates']! as int,
          sourceTags: Map<String, int>.unmodifiable(
            stats['tags']! as Map<String, int>,
          ),
        ),
      );
    }
    return XyInspectResult(
      opIndex: index,
      scope: 'playlists',
      playlists: List<XyInspectPlaylist>.unmodifiable(summaries),
      matchedCount: all.length,
      truncated: limited.length != all.length,
    );
  }

  void _applyKeepSongs(
    XyKeepSongsOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    List<String> warnings,
  ) {
    final target = _resolve(workspace.values, op.playlist, index);
    _ensureWritable(target, snapshot, index);
    _ensureLimit(op.limit, index);
    final kept = <Song>[];
    for (final song in target.songs) {
      if (op.limit != null && kept.length >= op.limit!) break;
      if (op.where.matches(song)) kept.add(song);
    }
    if (kept.isEmpty) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].where',
          message: '没有匹配的歌曲，未修改歌单「${target.name}」',
        ),
      );
    }
    if (kept.length == target.songs.length &&
        _sameSongSequence(kept, target.songs)) {
      warnings.add('歌单「${target.name}」没有需要移除的歌曲');
      return;
    }
    workspace[target.id] = target.copyWith(
      songs: List<Song>.unmodifiable(kept),
      songCount: kept.length,
    );
  }

  void _applyClear(
    XyClearOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    List<String> warnings,
  ) {
    final target = _resolve(workspace.values, op.playlist, index);
    _ensureWritable(target, snapshot, index);
    if (target.songs.isEmpty) {
      warnings.add('歌单「${target.name}」已经是空的');
      return;
    }
    workspace[target.id] = target.copyWith(songs: const <Song>[], songCount: 0);
  }

  void _applyMove(
    XyMoveOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    List<String> warnings,
  ) {
    final target = _resolve(workspace.values, op.playlist, index);
    _ensureWritable(target, snapshot, index);
    final matches = <int>[];
    for (var i = 0; i < target.songs.length; i++) {
      if (op.where.matches(target.songs[i])) matches.add(i);
    }
    if (matches.isEmpty) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].where',
          message: '没有匹配的歌曲',
        ),
      );
    }
    if (matches.length > 1) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].where',
          message: 'move.where 必须只匹配一首歌曲，实际匹配 ${matches.length} 首',
        ),
      );
    }
    if (op.position < 1 || op.position > target.songs.length) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].position',
          message: 'position 超出歌单范围（1-${target.songs.length}）',
        ),
      );
    }
    final from = matches.single;
    final to = op.position - 1;
    if (from == to) {
      warnings.add('歌曲位置未变化');
      return;
    }
    final songs = List<Song>.from(target.songs);
    final song = songs.removeAt(from);
    songs.insert(to, song);
    workspace[target.id] = target.copyWith(
      songs: List<Song>.unmodifiable(songs),
      songCount: songs.length,
    );
  }

  void _applyRestoreOrder(
    XyRestoreOrderOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    Map<String, Playlist> originalById,
    List<String> warnings,
  ) {
    final target = _resolve(workspace.values, op.playlist, index);
    _ensureWritable(target, snapshot, index);
    final original = originalById[target.id];
    if (original == null) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].playlist',
          message: '新建歌单没有可恢复的原始顺序',
        ),
      );
    }
    final order = <String, int>{};
    for (var i = 0; i < original.songs.length; i++) {
      order.putIfAbsent(memberKey(original.songs[i]), () => i);
    }
    final indexed = target.songs.asMap().entries.toList();
    indexed.sort((a, b) {
      final ai = order[memberKey(a.value)];
      final bi = order[memberKey(b.value)];
      if (ai != null && bi != null) return ai.compareTo(bi);
      if (ai != null) return -1;
      if (bi != null) return 1;
      return a.key.compareTo(b.key);
    });
    final restored = indexed.map((e) => e.value).toList(growable: false);
    if (_sameSongSequence(target.songs, restored)) {
      warnings.add('歌单「${target.name}」已经是原始顺序');
      return;
    }
    workspace[target.id] = target.copyWith(
      songs: List<Song>.unmodifiable(restored),
      songCount: restored.length,
    );
  }

  void _applyTrim(
    XyTrimOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    List<String> warnings,
  ) {
    final target = _resolve(workspace.values, op.playlist, index);
    _ensureWritable(target, snapshot, index);
    if (op.keep >= target.songs.length) {
      warnings.add('歌单「${target.name}」无需裁剪');
      return;
    }
    final songs = op.from == 'end'
        ? target.songs.sublist(target.songs.length - op.keep)
        : target.songs.sublist(0, op.keep);
    workspace[target.id] = target.copyWith(
      songs: List<Song>.unmodifiable(songs),
      songCount: songs.length,
    );
  }

  void _applySplit(
    XySplitOp op,
    int index,
    XyPlaylistSnapshot snapshot,
    Map<String, Playlist> workspace,
    String Function(String targetName) generateId,
  ) {
    final source = _resolve(workspace.values, op.playlist, index);
    if (source.songs.isEmpty) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].playlist',
          message: '歌单「${source.name}」为空，无法拆分',
        ),
      );
    }
    final groups = <String, List<Song>>{};
    for (final song in source.songs) {
      final group = switch (op.by) {
        'album' => song.album.trim().isEmpty ? '未知专辑' : song.album.trim(),
        'source_tag' => song.sourceTag ?? 'kugou',
        _ => song.artist.trim().isEmpty ? '未知歌手' : song.artist.trim(),
      };
      groups.putIfAbsent(group, () => <Song>[]).add(song);
    }
    if (groups.length > kXyInstructionMaxSplitGroups) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].by',
          message: '拆分结果超过上限 $kXyInstructionMaxSplitGroups 个歌单',
        ),
      );
    }
    final prefix = op.targetPrefix ?? '${source.name} · ';
    for (final entry in groups.entries) {
      final base = '$prefix${entry.key}';
      final name = _uniqueTargetName(workspace, base);
      final id = generateId(name);
      _ensureGeneratedId(id, workspace, index);
      workspace[id] = Playlist(
        id: id,
        name: name,
        songCount: entry.value.length,
        songs: List<Song>.unmodifiable(entry.value),
        isLocal: true,
        sort: _nextSort(workspace),
        ownerAccount: snapshot.currentAccount,
      );
    }
  }

  static String _uniqueTargetName(
    Map<String, Playlist> workspace,
    String base,
  ) {
    final existing = workspace.values.map((p) => p.name).toSet();
    var candidate = base.length > 200 ? base.substring(0, 200) : base;
    if (!existing.contains(candidate)) return candidate;
    var i = 2;
    while (true) {
      final suffix = ' ($i)';
      final head = candidate.length + suffix.length > 200
          ? candidate.substring(0, 200 - suffix.length)
          : candidate;
      final next = '$head$suffix';
      if (!existing.contains(next)) return next;
      i++;
    }
  }

  XyInspectResult _export(
    XyExportOp op,
    int index,
    Map<String, Playlist> workspace,
  ) {
    final playlist = _resolve(workspace.values, op.playlist, index);
    String text;
    if (op.format == 'json') {
      text = const JsonEncoder.withIndent('  ').convert(<String, Object?>{
        'name': playlist.name,
        'songCount': playlist.songs.length,
        'songs': [for (final s in playlist.songs) s.toJson()],
      });
    } else {
      final buffer = StringBuffer('#EXTM3U\n');
      for (final song in playlist.songs) {
        final artist = song.artist.replaceAll(RegExp(r'[\r\n]'), ' ').trim();
        final title = song.title.replaceAll(RegExp(r'[\r\n]'), ' ').trim();
        final path =
            song.url ??
            song.localPath ??
            'xy://${song.sourceTag ?? 'local'}/${song.id}';
        buffer.write(
          '#EXTINF:${song.duration.inSeconds},${artist.isEmpty ? '未知歌手' : artist} - $title\n$path\n',
        );
      }
      text = buffer.toString();
    }
    final stats = _stats(playlist.songs);
    return XyInspectResult(
      opIndex: index,
      scope: 'export',
      playlistName: playlist.name,
      exportFormat: op.format,
      exportText: text,
      matchedCount: playlist.songs.length,
      totalDurationSec: stats['duration']! as int,
      duplicateCount: stats['duplicates']! as int,
      sourceTags: Map<String, int>.unmodifiable(
        stats['tags']! as Map<String, int>,
      ),
    );
  }

  void _applyFavoriteAdd(
    XyFavoriteAddOp op,
    int index,
    Map<String, Playlist> workspace,
    List<Song> favorites,
    List<String> warnings,
  ) {
    _ensureLimit(op.limit, index);
    _ensureSourceList(op.sources, index);
    final sources = <Playlist>[
      for (final name in op.sources) _resolve(workspace.values, name, index),
    ];
    final existing = favorites.map((s) => s.id).toSet();
    final added = <Song>[];
    for (final source in sources) {
      for (final song in source.songs) {
        if (op.limit != null && added.length >= op.limit!) break;
        if (op.where != null && !op.where!.matches(song)) continue;
        if (!existing.add(song.id)) continue;
        added.add(song);
      }
      if (op.limit != null && added.length >= op.limit!) break;
    }
    if (added.isEmpty) {
      warnings.add('没有可加入「我喜欢」的新歌曲');
      return;
    }
    for (final song in added) {
      favorites.insert(0, song);
    }
    while (favorites.length > 500) {
      favorites.removeLast();
    }
  }

  void _applyFavoriteRemove(
    XyFavoriteRemoveOp op,
    int index,
    List<Song> favorites,
    List<String> warnings,
  ) {
    _ensureLimit(op.limit, index);
    if (op.where.isEmpty) {
      throw _OpError(
        XyInstructionIssue(
          opIndex: index,
          path: 'ops[$index].where',
          message: 'favorite_remove.where 至少需要一个筛选条件',
        ),
      );
    }
    var removed = 0;
    final kept = <Song>[];
    for (final song in favorites) {
      if ((op.limit == null || removed < op.limit!) && op.where.matches(song)) {
        removed++;
      } else {
        kept.add(song);
      }
    }
    if (removed == 0) {
      warnings.add('「我喜欢」没有匹配的歌曲');
      return;
    }
    favorites
      ..clear()
      ..addAll(kept);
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
        if (op.dedupe && !seen.add(_dedupeKey(song, op.match))) continue;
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
