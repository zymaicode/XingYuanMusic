import 'dart:convert';

import '../../core/services/xy_event.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/playlist.dart';
import '../../data/repositories/favorites_repository.dart';
import '../../data/repositories/local_playlist_repository.dart';
import '../../data/models/playlist_edit_snapshot.dart';
import '../../data/models/song.dart';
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
  final FavoritesRepository favoritesRepository;

  XyPlaylistInstructionService({
    this.parser = const XyInstructionParser(),
    this.engine = const XyInstructionEngine(),
    LocalPlaylistRepository? repository,
    FavoritesRepository? favoritesRepository,
  }) : repository = repository ?? LocalPlaylistRepository.instance,
       favoritesRepository = favoritesRepository ?? FavoritesRepository();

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
    final favoritesChanged = plan.favoritesChanged;
    XyInstructionTelemetry.log('apply.begin', <String, Object?>{
      'changes': plan.changes.length,
      'creates': creates,
      'updates': updates,
      'deletes': deletes,
      'favorites': favoritesChanged,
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
    if (favoritesChanged) {
      try {
        final current = await favoritesRepository.getFavorites();
        if (!_sameFavoriteList(current, plan.favoriteSongsBefore)) {
          throw const PlaylistEditConflictException('「我喜欢」已变化，请重新生成预览');
        }
        await favoritesRepository.setFavorites(plan.favoriteSongsAfter);
      } catch (e) {
        XyInstructionTelemetry.log('apply.fail', <String, Object?>{
          'ms': sw.elapsedMilliseconds,
          'stage': 'favorites',
          'err': XyInstructionTelemetry.errType(e),
        });
        rethrow;
      }
    }
    if (plan.changes.isNotEmpty) {
      try {
        await repository.applyEditBatch(
          expectedFingerprint: plan.baseFingerprint,
          upserts: plan.upserts,
          deletes: deleteIds,
        );
      } catch (e) {
        if (favoritesChanged) {
          try {
            await favoritesRepository.setFavorites(plan.favoriteSongsBefore);
          } catch (_) {}
        }
        XyInstructionTelemetry.log('apply.fail', <String, Object?>{
          'ms': sw.elapsedMilliseconds,
          'stage': 'repo',
          'err': XyInstructionTelemetry.errType(e),
        });
        rethrow;
      }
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
      'favorites': favoritesChanged,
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
      'favorites': favoritesChanged,
    });
    final result = XyInstructionApplyResult(
      batchId: batchId,
      appliedAt: DateTime.now(),
      changes: plan.changes,
      postApplyFingerprint: postSnapshot.fingerprint,
      undo: XyInstructionUndo(
        createdIds: List<String>.unmodifiable(createdIds),
        previousPlaylists: List<Playlist>.unmodifiable(previous),
        previousFavorites: favoritesChanged
            ? List<Song>.unmodifiable(plan.favoriteSongsBefore)
            : null,
      ),
    );
    await _pushUndo(result);
    return result;
  }

  Future<void> undo(XyInstructionApplyResult result) async {
    final sw = Stopwatch()..start();
    final undo = result.undo;
    final favoritesChanged = undo.previousFavorites != null;
    XyInstructionTelemetry.log('undo.begin', <String, Object?>{
      'created': undo.createdIds.length,
      'restored': undo.previousPlaylists.length,
      'favorites': favoritesChanged,
    });
    if (undo.createdIds.isEmpty &&
        undo.previousPlaylists.isEmpty &&
        !favoritesChanged) {
      XyInstructionTelemetry.log('undo.end', <String, Object?>{
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'deleted': 0,
        'restored': 0,
        'noop': true,
      });
      return;
    }
    List<Song>? currentFavorites;
    if (favoritesChanged) {
      try {
        currentFavorites = await favoritesRepository.getFavorites();
        await favoritesRepository.setFavorites(undo.previousFavorites!);
      } catch (e) {
        XyInstructionTelemetry.log('undo.fail', <String, Object?>{
          'ms': sw.elapsedMilliseconds,
          'stage': 'favorites',
          'err': XyInstructionTelemetry.errType(e),
        });
        rethrow;
      }
    }
    if (undo.createdIds.isNotEmpty || undo.previousPlaylists.isNotEmpty) {
      try {
        await repository.applyEditBatch(
          expectedFingerprint: result.postApplyFingerprint,
          upserts: undo.previousPlaylists,
          deletes: undo.createdIds,
        );
      } catch (e) {
        if (favoritesChanged && currentFavorites != null) {
          try {
            await favoritesRepository.setFavorites(currentFavorites);
          } catch (_) {}
        }
        XyInstructionTelemetry.log('undo.fail', <String, Object?>{
          'ms': sw.elapsedMilliseconds,
          'stage': 'repo',
          'err': XyInstructionTelemetry.errType(e),
        });
        rethrow;
      }
    }
    XyEvent.log('playlist.instruction.undo', <String, Object?>{
      'batch': result.batchId,
      'deleted': undo.createdIds.length,
      'restored': undo.previousPlaylists.length,
      'favorites': favoritesChanged,
      'ms': sw.elapsedMilliseconds,
      'ok': true,
    });
    XyInstructionTelemetry.log('undo.end', <String, Object?>{
      'ok': true,
      'ms': sw.elapsedMilliseconds,
      'deleted': undo.createdIds.length,
      'restored': undo.previousPlaylists.length,
      'favorites': favoritesChanged,
    });
    await _removeUndo(result.batchId);
  }

  Future<String> buildPrompt({
    bool includeContext = true,
    bool includeAllSongs = false,
  }) async {
    final sw = Stopwatch()..start();
    try {
      final snapshot = await _captureSnapshot();
      final text = XyInstructionPromptBuilder.build(
        snapshot,
        includeContext: includeContext,
        includeAllSongs: includeAllSongs,
      );
      final visible = snapshot.playlists
          .where((p) => !snapshot.protectedIds.contains(p.id))
          .length;
      XyInstructionTelemetry.log('prompt.build', <String, Object?>{
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'include_context': includeContext,
        'full': includeAllSongs,
        'bytes': utf8.encode(text).length,
        'playlists': visible,
      });
      return text;
    } catch (e) {
      XyInstructionTelemetry.log('prompt.build', <String, Object?>{
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'include_context': includeContext,
        'full': includeAllSongs,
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

  static const String _undoKey = 'xy_instruction_undo_history';
  static const int _undoMax = 5;

  Future<List<XyInstructionApplyResult>> loadUndoHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_undoKey) ?? const <String>[];
      final out = <XyInstructionApplyResult>[];
      for (final s in raw) {
        try {
          final m = jsonDecode(s) as Map<String, dynamic>;
          final created = (m['createdIds'] as List<dynamic>? ?? const [])
              .whereType<String>()
              .toList();
          final previous = (m['previous'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .map((e) => Playlist.fromJson(e))
              .toList();
          List<Song>? previousFavorites;
          final rawFavorites = m['previousFavorites'];
          if (rawFavorites is List) {
            previousFavorites = rawFavorites
                .whereType<Map>()
                .map((e) => Song.fromJson(Map<String, dynamic>.from(e)))
                .toList();
          }
          out.add(
            XyInstructionApplyResult(
              batchId: (m['batchId'] as String?) ?? '',
              appliedAt:
                  DateTime.tryParse((m['appliedAt'] as String?) ?? '') ??
                  DateTime.fromMillisecondsSinceEpoch(0),
              changes: const <XyPlaylistDiff>[],
              postApplyFingerprint: (m['postFingerprint'] as String?) ?? '',
              undo: XyInstructionUndo(
                createdIds: List<String>.unmodifiable(created),
                previousPlaylists: List<Playlist>.unmodifiable(previous),
                previousFavorites: previousFavorites == null
                    ? null
                    : List<Song>.unmodifiable(previousFavorites),
              ),
            ),
          );
        } catch (_) {}
      }
      return out;
    } catch (_) {
      return const <XyInstructionApplyResult>[];
    }
  }

  Future<void> _pushUndo(XyInstructionApplyResult result) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_undoKey) ?? const <String>[];
      final next = <String>[
        jsonEncode(<String, Object?>{
          'batchId': result.batchId,
          'appliedAt': result.appliedAt.toIso8601String(),
          'postFingerprint': result.postApplyFingerprint,
          'createdIds': result.undo.createdIds,
          'previous': [
            for (final p in result.undo.previousPlaylists) p.toJson(),
          ],
          if (result.undo.previousFavorites != null)
            'previousFavorites': [
              for (final s in result.undo.previousFavorites!) s.toJson(),
            ],
        }),
        ...raw,
      ];
      if (next.length > _undoMax) next.removeRange(_undoMax, next.length);
      await prefs.setStringList(_undoKey, next);
    } catch (_) {}
  }

  Future<void> _removeUndo(String batchId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_undoKey) ?? const <String>[];
      final next = <String>[];
      for (final s in raw) {
        try {
          final m = jsonDecode(s) as Map<String, dynamic>;
          if (m['batchId'] == batchId) continue;
        } catch (_) {}
        next.add(s);
      }
      await prefs.setStringList(_undoKey, next);
    } catch (_) {}
  }

  Future<String> exportPlaylistText(
    String playlistName, {
    String format = 'm3u',
  }) async {
    final sw = Stopwatch()..start();
    XyInstructionTelemetry.log('export.begin', <String, Object?>{
      'format': format,
    });
    try {
      final snapshot = await _captureSnapshot();
      final plan = engine.plan(
        document: XyInstructionDocument(
          version: 1,
          intent: 'export',
          ops: <XyInstructionOp>[
            XyExportOp(playlist: playlistName, format: format),
          ],
        ),
        snapshot: snapshot,
      );
      if (plan.errors.isNotEmpty) {
        throw PlaylistEditValidationException(plan.errors.first.message);
      }
      final result = plan.inspections.single;
      final text = result.exportText ?? '';
      XyInstructionTelemetry.log('export.end', <String, Object?>{
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'format': format,
        'bytes': utf8.encode(text).length,
        'songs': result.matchedCount,
      });
      return text;
    } catch (e) {
      XyInstructionTelemetry.log('export.end', <String, Object?>{
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'format': format,
        'err': XyInstructionTelemetry.errType(e),
      });
      rethrow;
    }
  }

  Future<XyInstructionApplyResult> importPlaylistFromText(
    String content, {
    String? name,
  }) async {
    final sw = Stopwatch()..start();
    XyInstructionTelemetry.log('import.begin', <String, Object?>{
      'bytes': utf8.encode(content).length,
    });
    try {
      final text = content.trim();
      if (text.isEmpty) {
        throw const PlaylistEditValidationException('导入内容为空');
      }
      String? parsedName;
      final songs = <Song>[];
      if (text.startsWith('{') || text.startsWith('[')) {
        final decoded = jsonDecode(text);
        List<dynamic> rawSongs;
        if (decoded is Map) {
          parsedName = decoded['name']?.toString();
          final s = decoded['songs'];
          if (s is! List) {
            throw const PlaylistEditValidationException('JSON 清单缺少 songs 数组');
          }
          rawSongs = s;
        } else if (decoded is List) {
          rawSongs = decoded;
        } else {
          throw const PlaylistEditValidationException('JSON 清单格式不支持');
        }
        for (final raw in rawSongs) {
          if (raw is! Map) {
            throw const PlaylistEditValidationException('JSON 歌曲条目格式错误');
          }
          try {
            songs.add(Song.fromJson(Map<String, dynamic>.from(raw)));
          } catch (_) {
            throw const PlaylistEditValidationException('JSON 歌曲条目缺少必要字段');
          }
        }
      } else {
        final lines = text.split(RegExp(r'\r?\n'));
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i].trim();
          if (line.isEmpty || line.startsWith('#')) continue;
          var title = '';
          var artist = '';
          var seconds = 0;
          var j = i - 1;
          while (j >= 0 && lines[j].trim().isEmpty) {
            j--;
          }
          if (j >= 0 && lines[j].trim().startsWith('#EXTINF:')) {
            final info = lines[j].trim().substring('#EXTINF:'.length);
            final comma = info.indexOf(',');
            if (comma >= 0) {
              seconds = int.tryParse(info.substring(0, comma).trim()) ?? 0;
              final rest = info.substring(comma + 1).trim();
              final sep = rest.indexOf(' - ');
              if (sep >= 0) {
                artist = rest.substring(0, sep).trim();
                title = rest.substring(sep + 3).trim();
              } else {
                title = rest;
              }
            }
          }
          final isUrl =
              line.startsWith('http://') || line.startsWith('https://');
          songs.add(
            Song(
              id: 'import:${DateTime.now().microsecondsSinceEpoch}:${songs.length}',
              title: title.isEmpty ? '未知歌曲' : title,
              artist: artist.isEmpty ? '未知歌手' : artist,
              album: '',
              duration: Duration(seconds: seconds < 0 ? 0 : seconds),
              url: isUrl ? line : null,
              localPath: isUrl ? null : line,
              isOnline: isUrl,
            ),
          );
        }
      }
      if (songs.isEmpty) {
        throw const PlaylistEditValidationException('导入内容没有可用歌曲');
      }
      final snapshot = await _captureSnapshot();
      final existing = snapshot.playlists.map((p) => p.name).toSet();
      var base = (name?.trim().isNotEmpty ?? false)
          ? name!.trim()
          : (parsedName?.trim().isNotEmpty ?? false)
          ? parsedName!.trim()
          : '导入歌单';
      if (base.length > 200) base = base.substring(0, 200);
      var target = base;
      var i = 2;
      while (existing.contains(target)) {
        target = '$base ($i)';
        i++;
      }
      var maxSort = 0;
      for (final p in snapshot.playlists) {
        if (p.sort > maxSort) maxSort = p.sort;
      }
      final playlist = Playlist(
        id: 'local:import:${DateTime.now().microsecondsSinceEpoch}',
        name: target,
        songCount: songs.length,
        songs: List<Song>.unmodifiable(songs),
        isLocal: true,
        sort: maxSort + 1,
        ownerAccount: snapshot.currentAccount,
      );
      await repository.applyEditBatch(
        expectedFingerprint: snapshot.fingerprint,
        upserts: <Playlist>[playlist],
      );
      final post = await _captureSnapshot();
      final result = XyInstructionApplyResult(
        batchId: 'import:${DateTime.now().microsecondsSinceEpoch}',
        appliedAt: DateTime.now(),
        changes: <XyPlaylistDiff>[
          XyPlaylistDiff(
            kind: XyDiffKind.create,
            before: null,
            after: playlist,
            addedSongs: List<Song>.unmodifiable(songs),
            removedSongs: const <Song>[],
            reordered: false,
          ),
        ],
        postApplyFingerprint: post.fingerprint,
        undo: XyInstructionUndo(
          createdIds: <String>[playlist.id],
          previousPlaylists: const <Playlist>[],
        ),
      );
      await _pushUndo(result);
      XyInstructionTelemetry.log('import.end', <String, Object?>{
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'songs': songs.length,
        'bytes': utf8.encode(content).length,
      });
      return result;
    } catch (e) {
      XyInstructionTelemetry.log('import.end', <String, Object?>{
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'bytes': utf8.encode(content).length,
        'err': XyInstructionTelemetry.errType(e),
      });
      rethrow;
    }
  }

  static bool _sameFavoriteList(List<Song> a, List<Song> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!a[i].isSameIdentity(b[i])) return false;
    }
    return true;
  }

  Future<XyPlaylistSnapshot> _captureSnapshot() async {
    final sw = Stopwatch()..start();
    try {
      final edit = await repository.captureEditSnapshot();
      final favorites = await favoritesRepository.getFavorites();
      final snapshot = XyPlaylistSnapshot(
        fingerprint: edit.fingerprint,
        playlists: edit.playlists,
        currentAccount: edit.currentAccount,
        protectedIds: edit.protectedIds,
        favoriteSongs: List<Song>.unmodifiable(favorites),
      );
      XyInstructionTelemetry.log('snapshot', <String, Object?>{
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'playlists': edit.playlists.length,
        'protected': edit.protectedIds.length,
        'favorites': favorites.length,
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
