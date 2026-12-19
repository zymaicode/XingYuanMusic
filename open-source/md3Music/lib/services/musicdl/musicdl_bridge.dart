import 'dart:async';

import '../../core/services/xy_event.dart';
import 'engines/native_dart_engine.dart';
import 'engines/remote_engine.dart';
import 'musicdl_engine.dart';
import 'musicdl_models.dart';
import 'sources/fivesing_source.dart';
import 'sources/kugou_source.dart';
import 'sources/kuwo_source.dart';
import 'sources/migu_source.dart';
import 'sources/musicdl_source.dart';
import 'sources/netease_source.dart';
import 'sources/qq_source.dart';
import 'sources/soda_source.dart';

/// musicdl 引擎选择开关。
///
/// 默认 native_dart：B 路只在落雪失败后补充取链；需要回滚时显式传 disabled。
/// 构建时通过 dart-define 切换：
///   --dart-define=MUSICDL_ENGINE=disabled
///   --dart-define=MUSICDL_ENGINE=native_dart
///   --dart-define=MUSICDL_ENGINE=remote --dart-define=MUSICDL_REMOTE_URL=...
class MusicDlConfig {
  static const String engine = String.fromEnvironment(
    'MUSICDL_ENGINE',
    defaultValue: 'native_dart',
  );
  static const String remoteUrl = String.fromEnvironment(
    'MUSICDL_REMOTE_URL',
    defaultValue: '',
  );
  static const String remoteToken = String.fromEnvironment(
    'MUSICDL_REMOTE_TOKEN',
    defaultValue: '',
  );
}

MusicDlEngine? _buildConfiguredEngine() {
  switch (MusicDlConfig.engine) {
    case 'native_dart':
      return NativeDartEngine(sources: <MusicDlSource>[
        // 千千源协议文件保留在 sources/qianqian_source.dart；当前 tracklink 返回
        // sign 错误，先不注册，等协议复核后再加入。汽水源已注册。
        MiguSource(),
        FiveSingSource(),
        NeteaseSource(),
        KuwoSource(),
        KugouSource(),
        QQSource(),
        SodaSource(),
      ]);
    case 'remote':
      if (MusicDlConfig.remoteUrl.isEmpty) return null;
      return RemoteMusicDlEngine(
        baseUrl: MusicDlConfig.remoteUrl,
        token: MusicDlConfig.remoteToken,
      );
    default:
      return null;
  }
}

/// 云渡音源自身的治理快照（进程内统计，独立于落雪治理层）。
class MusicDlGovernanceSnapshot {
  const MusicDlGovernanceSnapshot({
    required this.attempts,
    required this.successes,
    required this.failures,
    required this.totalElapsedMs,
    this.lastSuccessAt,
    this.lastFailureAt,
    this.sources = const <String, MusicDlSourceMetrics>{},
  });

  final int attempts;
  final int successes;
  final int failures;
  final int totalElapsedMs;
  final DateTime? lastSuccessAt;
  final DateTime? lastFailureAt;
  final Map<String, MusicDlSourceMetrics> sources;

  double get successRate => attempts == 0 ? 0 : successes / attempts;
  int get averageMs => attempts == 0 ? 0 : (totalElapsedMs / attempts).round();
}

class MusicDlSourceMetrics {
  const MusicDlSourceMetrics({
    required this.source,
    required this.platform,
    required this.successes,
    required this.totalElapsedMs,
    this.lastSuccessAt,
  });

  final String source;
  final String platform;
  final int successes;
  final int totalElapsedMs;
  final DateTime? lastSuccessAt;

  int get averageMs => successes == 0 ? 0 : (totalElapsedMs / successes).round();
}

class _MutableSourceMetrics {
  _MutableSourceMetrics(this.source, this.platform);
  final String source;
  final String platform;
  int successes = 0;
  int totalElapsedMs = 0;
  DateTime? lastSuccessAt;
}

/// musicdl（对外名称：云渡音源）的统一业务入口。
///
/// 只暴露 search / resolveForSong，不包含任何引擎实现细节。
class MusicDlBridge {
  MusicDlBridge({MusicDlEngine? engine}) : _engine = engine;

  static final MusicDlBridge instance =
      MusicDlBridge(engine: _buildConfiguredEngine());

  final MusicDlEngine? _engine;
  final Map<String, Future<MusicDlResolveResult?>> _inflight =
      <String, Future<MusicDlResolveResult?>>{};
  int _govAttempts = 0;
  int _govSuccesses = 0;
  int _govTotalElapsedMs = 0;
  DateTime? _govLastSuccessAt;
  DateTime? _govLastFailureAt;
  final Map<String, _MutableSourceMetrics> _govBySource =
      <String, _MutableSourceMetrics>{};

  MusicDlEngine? get engine => _engine;

  bool get isEnabled => _engine?.isAvailable ?? false;

  String get engineId => _engine?.id ?? 'disabled';

  /// 云渡音源自己的治理指标；与落雪音源治理数据分开维护。
  MusicDlGovernanceSnapshot get governanceSnapshot {
    return MusicDlGovernanceSnapshot(
      attempts: _govAttempts,
      successes: _govSuccesses,
      failures: _govAttempts - _govSuccesses,
      totalElapsedMs: _govTotalElapsedMs,
      lastSuccessAt: _govLastSuccessAt,
      lastFailureAt: _govLastFailureAt,
      sources: <String, MusicDlSourceMetrics>{
        for (final e in _govBySource.entries)
          e.key: MusicDlSourceMetrics(
            source: e.value.source,
            platform: e.value.platform,
            successes: e.value.successes,
            totalElapsedMs: e.value.totalElapsedMs,
            lastSuccessAt: e.value.lastSuccessAt,
          ),
      },
    );
  }

  Future<List<String>> sources() async => _engine?.sources() ?? <String>[];

  Future<List<MusicDlTrack>> search(
    String keyword, {
    List<String>? sources,
    int limit = 10,
  }) async {
    final engine = _engine;
    if (engine == null || !engine.isAvailable) return <MusicDlTrack>[];
    return engine.search(keyword, sources: sources, limit: limit);
  }

  /// 落雪取链失败后的统一 fallback。
  ///
  /// 同一歌曲、同一音质的并发请求会合并为一次解析，避免当前播放与预取重复打源。
  Future<MusicDlResolveResult?> resolveForSong({
    required String name,
    required String artist,
    int? durationSec,
    required String quality,
    required String songId,
  }) {
    final key = '$songId|$quality';
    final existing = _inflight[key];
    if (existing != null) return existing;
    late final Future<MusicDlResolveResult?> tracked;
    tracked = _resolveForSongTracked(
      name: name,
      artist: artist,
      durationSec: durationSec,
      quality: quality,
      songId: songId,
    ).whenComplete(() {
      if (identical(_inflight[key], tracked)) _inflight.remove(key);
    });
    _inflight[key] = tracked;
    return tracked;
  }

  Future<MusicDlResolveResult?> _resolveForSongTracked({
    required String name,
    required String artist,
    int? durationSec,
    required String quality,
    required String songId,
  }) async {
    final sw = Stopwatch()..start();
    _govAttempts++;
    MusicDlResolveResult? result;
    try {
      result = await _resolveForSongImpl(
        name: name,
        artist: artist,
        durationSec: durationSec,
        quality: quality,
        songId: songId,
      );
      return result;
    } finally {
      final ms = sw.elapsedMilliseconds;
      _govTotalElapsedMs += ms;
      final r = result;
      if (r != null && r.url.isNotEmpty) {
        _govSuccesses++;
        final now = DateTime.now();
        _govLastSuccessAt = now;
        final key = '${r.source}|${r.platform}';
        final stat = _govBySource.putIfAbsent(
          key,
          () => _MutableSourceMetrics(r.source, r.platform),
        );
        stat.successes++;
        stat.totalElapsedMs += ms;
        stat.lastSuccessAt = now;
      } else {
        _govLastFailureAt = DateTime.now();
      }
    }
  }

  /// 落雪取链失败后的统一 fallback。
  ///
  /// 只返回中性的 [MusicDlResolveResult]，由桥接层包装成 XyResolveResult，
  /// 避免 musicdl 层反向依赖播放桥接。
  Future<MusicDlResolveResult?> _resolveForSongImpl({
    required String name,
    required String artist,
    int? durationSec,
    required String quality,
    required String songId,
  }) async {
    final engine = _engine;
    if (engine == null || !engine.isAvailable) return null;
    final sw = Stopwatch()..start();
    final song = songId.length > 8 ? songId.substring(0, 8) : songId;
    final keyword = '$name $artist'.trim();
    XyEvent.log('musicdl.fallback.begin', {
      'engine': engine.id,
      'song': song,
      'q': quality,
    });
    try {
      if (engine is MusicDlMetadataResolver) {
        final combinedSw = Stopwatch()..start();
        try {
          final combined = await (engine as MusicDlMetadataResolver)
              .resolveByMetadata(
                name: name,
                artist: artist,
                durationSec: durationSec,
                quality: quality,
                songId: songId,
              )
              .timeout(const Duration(seconds: 30));
          final ok = combined != null && combined.url.isNotEmpty;
          XyEvent.log('musicdl.combined.end', {
            'engine': engine.id,
            'song': song,
            'ok': ok,
            if (combined != null) 'src': combined.source,
            if (combined != null) 'plat': combined.platform,
            'ms': combinedSw.elapsedMilliseconds,
          });
          if (ok) {
            XyEvent.log('musicdl.resolve.end', {
              'engine': engine.id,
              'song': song,
              'ok': true,
              'src': combined.source,
              'plat': combined.platform,
              'q': quality,
              'gotQ': combined.quality,
              'ms': sw.elapsedMilliseconds,
            });
            return combined;
          }
        } catch (e) {
          XyEvent.log('musicdl.combined.error', {
            'engine': engine.id,
            'song': song,
            'err': e.runtimeType.toString(),
            'ms': combinedSw.elapsedMilliseconds,
          });
        }
      }
      final searchTimeout = engine.id == 'remote'
          ? const Duration(seconds: 90)
          : const Duration(seconds: 16);
      final tracks = await engine
          .search(keyword, limit: 10)
          .timeout(searchTimeout);
      XyEvent.log('musicdl.search.end', {
        'engine': engine.id,
        'song': song,
        'n': tracks.length,
        'ms': sw.elapsedMilliseconds,
      });
      final matches = _matchTracks(tracks, name, artist, durationSec);
      if (matches.isEmpty) {
        XyEvent.log('musicdl.match', {
          'engine': engine.id,
          'song': song,
          'ok': false,
        });
        return null;
      }
      MusicDlResolveResult? result;
      for (var i = 0; i < matches.length && i < 4; i++) {
        final match = matches[i];
        XyEvent.log('musicdl.match', {
          'engine': engine.id,
          'song': song,
          'ok': true,
          'idx': i,
          'src': match.source,
          'plat': match.platform,
        });
        if (match.downloadUrl != null && match.downloadUrl!.isNotEmpty) {
          result = MusicDlResolveResult(
            url: match.downloadUrl!,
            quality: match.quality ?? quality,
            source: match.source,
            platform: match.platform,
            headers: match.headers,
            cookies: match.cookies,
            raw: match.raw,
          );
        } else {
          result = await engine.resolve(match, quality: quality);
        }
        final ok = result != null && result.url.isNotEmpty;
        XyEvent.log('musicdl.resolve.end', {
          'engine': engine.id,
          'song': song,
          'ok': ok,
          'idx': i,
          'src': match.source,
          'plat': match.platform,
          'q': quality,
          if (result != null) 'gotQ': result.quality,
          'ms': sw.elapsedMilliseconds,
        });
        if (ok) return result;
      }
      return null;
    } catch (e) {
      XyEvent.log('musicdl.fallback.error', {
        'engine': engine.id,
        'song': song,
        'err': e.runtimeType.toString(),
        'ms': sw.elapsedMilliseconds,
      });
      return null;
    }
  }

  List<MusicDlTrack> _matchTracks(
    List<MusicDlTrack> tracks,
    String name,
    String artist,
    int? durationSec,
  ) {
    final normName = _norm(name);
    final normArtist = _norm(artist);
    final scored = <MapEntry<MusicDlTrack, int>>[];
    final seen = <String>{};
    for (final track in tracks) {
      final key = '${track.source}|${track.identifier}';
      if (!seen.add(key)) continue;
      final tn = _norm(track.title);
      if (tn.isEmpty) continue;
      final nameOk =
          tn == normName || tn.contains(normName) || normName.contains(tn);
      if (!nameOk) continue;

      final ta = _norm(track.artist);
      final artistOk = normArtist.isEmpty ||
          ta.isEmpty ||
          ta.contains(normArtist) ||
          normArtist.contains(ta);
      if (!artistOk) continue;

      var score = 0;
      if (tn == normName) score += 10;
      if (ta.isNotEmpty && artistOk) score += 5;
      if (durationSec != null &&
          durationSec > 0 &&
          track.durationSec > 0 &&
          (track.durationSec - durationSec).abs() <= 2) {
        score += 3;
      }
      if (track.downloadUrl != null && track.downloadUrl!.isNotEmpty) score += 1;
      scored.add(MapEntry(track, score));
    }
    scored.sort((a, b) => b.value.compareTo(a.value));
    return scored.map((e) => e.key).toList(growable: false);
  }

  String _norm(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[\s\-_()（）\[\]【】&、,，/+]'), '');
}
