import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/xy_event.dart';
import 'engines/native_dart_engine.dart';
import 'engines/remote_engine.dart';
import 'musicdl_engine.dart';
import 'musicdl_models.dart';
import 'musicdl_ranking.dart';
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
      return NativeDartEngine(
        sources: <MusicDlSource>[
          // 千千源协议文件保留在 sources/qianqian_source.dart；当前 tracklink 返回
          // sign 错误，先不注册，等协议复核后再加入。汽水源已注册。
          MiguSource(),
          FiveSingSource(),
          NeteaseSource(),
          KuwoSource(),
          KugouSource(),
          QQSource(),
          SodaSource(),
        ],
      );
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

  int get averageMs =>
      successes == 0 ? 0 : (totalElapsedMs / successes).round();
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

  static final MusicDlBridge instance = MusicDlBridge(
    engine: _buildConfiguredEngine(),
  );

  final MusicDlEngine? _engine;

  static const String _enabledPrefKey = 'yundu_source_enabled';
  static const String _disabledPrefKey = 'yundu_source_disabled';
  static const String _orderPrefKey = 'yundu_source_order';
  final Set<String> _disabledSources = <String>{};
  final List<String> _sourceOrder = <String>[];
  bool _userEnabled = true;
  bool _prefsLoaded = false;

  /// 页面监听该值以刷新启停/排序状态；只影响 UI，不写入播放数据。
  final ValueNotifier<int> configRevision = ValueNotifier<int>(0);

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

  bool get hasEngine => _engine?.isAvailable ?? false;

  /// 用户在云渡音源页配置的总开关；默认开启。
  bool get userEnabled => _userEnabled;

  bool get isEnabled => _userEnabled && hasEngine;

  String get engineId => _engine?.id ?? 'disabled';

  /// 只有 B 路端侧源由 App 管理启停与排序；C 路源清单由服务端托管。
  bool get canManageSources => engineId == 'native_dart';

  bool isSourceEnabled(String sourceId) => !_disabledSources.contains(sourceId);

  /// 按用户保存的顺序排列可用源，未记录的新源排在末尾。
  List<String> orderedSources(Iterable<String> available) {
    final list = available.toList();
    if (_sourceOrder.isEmpty) return list;
    final index = <String, int>{
      for (var i = 0; i < _sourceOrder.length; i++) _sourceOrder[i]: i,
    };
    final ordered = list.where(index.containsKey).toList()
      ..sort((a, b) => index[a]!.compareTo(index[b]!));
    ordered.addAll(list.where((e) => !index.containsKey(e)));
    return ordered;
  }

  List<String> enabledSources(List<String> available) =>
      orderedSources(available).where(isSourceEnabled).toList(growable: false);

  /// 从本地偏好恢复云渡总开关、源启停与排序；启动时和页面打开时都可调用。
  Future<void> loadPreferences() async {
    if (_prefsLoaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      _userEnabled = prefs.getBool(_enabledPrefKey) ?? true;
      _disabledSources
        ..clear()
        ..addAll(prefs.getStringList(_disabledPrefKey) ?? const <String>[]);
      _sourceOrder
        ..clear()
        ..addAll(prefs.getStringList(_orderPrefKey) ?? const <String>[]);
    } catch (_) {}
    _prefsLoaded = true;
    _bumpConfig();
    XyEvent.log('yundu.config', {
      'engine': engineId,
      'enabled': _userEnabled,
      'disabled': _disabledSources.length,
      'order': _sourceOrder.length,
    });
  }

  Future<void> setUserEnabled(bool value) async {
    if (_userEnabled == value) return;
    final previous = _userEnabled;
    _userEnabled = value;
    _bumpConfig();
    XyEvent.setting('yundu_enabled', previous, value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_enabledPrefKey, value);
    } catch (_) {}
  }

  Future<void> setSourceEnabled(String sourceId, bool enabled) async {
    if (!canManageSources) return;
    final changed = enabled
        ? _disabledSources.remove(sourceId)
        : _disabledSources.add(sourceId);
    if (!changed) return;
    _bumpConfig();
    XyEvent.log('yundu.source.toggle', {
      'src': sourceId,
      'from': !enabled,
      'to': enabled,
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final sorted = _disabledSources.toList()..sort();
      await prefs.setStringList(_disabledPrefKey, sorted);
    } catch (_) {}
  }

  Future<void> saveSourceOrder(List<String> order) async {
    if (!canManageSources) return;
    if (listEquals(_sourceOrder, order)) return;
    _sourceOrder
      ..clear()
      ..addAll(order);
    _bumpConfig();
    XyEvent.log('yundu.source.order', {
      'order': _sourceOrder.join(','),
      'count': _sourceOrder.length,
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_orderPrefKey, _sourceOrder);
    } catch (_) {}
  }

  /// 一键检测：对指定源各发一次轻量搜索，仅用于页面展示源是否响应。
  Future<Map<String, bool>> probeSources(
    List<String> sourceIds, {
    String keyword = '晴天',
  }) async {
    final engine = _engine;
    final out = <String, bool>{};
    if (engine == null || !engine.isAvailable) {
      XyEvent.log('musicdl.probe.end', {
        'total': sourceIds.length,
        'ok': 0,
        'reason': 'no_engine',
      });
      return out;
    }
    final probeSw = Stopwatch()..start();
    await Future.wait(
      sourceIds.map((id) async {
        final sw = Stopwatch()..start();
        var ok = false;
        try {
          final rows = await engine
              .search(keyword, sources: <String>[id], limit: 1)
              .timeout(const Duration(seconds: 8));
          ok = rows.isNotEmpty;
        } catch (_) {
          ok = false;
        }
        out[id] = ok;
        XyEvent.log('musicdl.probe.source', {
          'src': id,
          'ok': ok,
          'ms': sw.elapsedMilliseconds,
        });
      }),
    );
    XyEvent.log('musicdl.probe.end', {
      'total': sourceIds.length,
      'ok': out.values.where((value) => value).length,
      'ms': probeSw.elapsedMilliseconds,
    });
    return out;
  }

  void _bumpConfig() {
    configRevision.value = configRevision.value + 1;
  }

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
    var resolvedSources = sources;
    if (engine.id == 'native_dart' && (sources == null || sources.isEmpty)) {
      try {
        final available = await engine.sources();
        final enabled = enabledSources(available);
        if (enabled.isEmpty) return <MusicDlTrack>[];
        resolvedSources = enabled;
      } catch (_) {}
    }
    final rows = await engine.search(
      keyword,
      sources: resolvedSources,
      limit: limit,
    );
    return MusicDlRanker.rankAndDedupe(
      keyword,
      rows,
      limit: limit,
      dropUnmatched: true,
    );
  }

  /// 直接解析一条已知的 [MusicDlTrack]（云渡搜索结果点播）。
  ///
  /// 不做重新搜索匹配，保证播放的就是用户点选的那条曲目版本。
  Future<MusicDlResolveResult?> resolveTrack(
    MusicDlTrack track, {
    required String quality,
  }) async {
    final engine = _engine;
    if (engine == null || !engine.isAvailable || !_userEnabled) return null;
    final sw = Stopwatch()..start();
    _govAttempts++;
    try {
      final result = await engine.resolve(track, quality: quality);
      final ms = sw.elapsedMilliseconds;
      _govTotalElapsedMs += ms;
      if (result != null && result.url.isNotEmpty) {
        _govSuccesses++;
        final now = DateTime.now();
        _govLastSuccessAt = now;
        final key = '${result.source}|${result.platform}';
        final stat = _govBySource.putIfAbsent(
          key,
          () => _MutableSourceMetrics(result.source, result.platform),
        );
        stat.successes++;
        stat.totalElapsedMs += ms;
        stat.lastSuccessAt = now;
      } else {
        _govLastFailureAt = DateTime.now();
      }
      return result;
    } catch (_) {
      _govLastFailureAt = DateTime.now();
      return null;
    }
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
    tracked =
        _resolveForSongTracked(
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
    if (!_userEnabled) return null;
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
      // [XY] v0.5.1：远程搜索 90s 过长；当前服务实测约 1s，压到 20s 让回退更快。
      final searchTimeout = engine.id == 'remote'
          ? const Duration(seconds: 20)
          : const Duration(seconds: 16);
      List<String>? nativeSources;
      if (engine.id == 'native_dart') {
        try {
          final available = await engine.sources();
          final enabled = enabledSources(available);
          if (enabled.isEmpty) {
            XyEvent.log('musicdl.fallback.skip', {
              'engine': engine.id,
              'reason': 'all_sources_disabled',
            });
            return null;
          }
          nativeSources = enabled;
        } catch (_) {}
      }
      final tracks = await engine
          .search(keyword, sources: nativeSources, limit: 10)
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
            quality: match.quality ?? 'unknown', // [XY] 直链未声明档位。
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
      final artistOk =
          normArtist.isEmpty ||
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
      if (track.downloadUrl != null && track.downloadUrl!.isNotEmpty)
        score += 1;
      scored.add(MapEntry(track, score));
    }
    scored.sort((a, b) => b.value.compareTo(a.value));
    return scored.map((e) => e.key).toList(growable: false);
  }

  String _norm(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[\s\-_()（）\[\]【】&、,，/+]'), '');
}
