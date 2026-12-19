import 'dart:async';

import '../../../core/services/xy_event.dart';
import '../musicdl_engine.dart';
import '../musicdl_models.dart';
import '../musicdl_ranking.dart';
import '../sources/musicdl_source.dart';

/// 逐源迁移到 Dart 的引擎。
///
/// 每个源实现 [MusicDlSource]；删除或新增源不需要改播放器/桥接层。
class NativeDartEngine implements MusicDlEngine {
  NativeDartEngine({
    List<MusicDlSource>? sources,
    Duration searchTimeout = const Duration(seconds: 8),
  }) : _sources = List<MusicDlSource>.unmodifiable(
         sources ?? const <MusicDlSource>[],
       ),
       _searchTimeout = searchTimeout;

  final List<MusicDlSource> _sources;
  final Duration _searchTimeout;

  @override
  String get id => 'native_dart';

  @override
  bool get isAvailable => _sources.isNotEmpty;

  @override
  Future<List<String>> sources() async =>
      _sources.map((s) => s.sourceId).toList(growable: false);

  @override
  Future<List<MusicDlTrack>> search(
    String keyword, {
    List<String>? sources,
    int limit = 10,
  }) async {
    final selected = <MusicDlSource>[];
    if (sources != null && sources.isNotEmpty) {
      final byId = <String, MusicDlSource>{
        for (final source in _sources) source.sourceId: source,
      };
      final added = <String>{};
      for (final id in sources) {
        final source = byId[id];
        if (source != null && added.add(id)) selected.add(source);
      }
    } else {
      selected.addAll(_sources);
    }
    if (selected.isEmpty) return <MusicDlTrack>[];

    final lists = await Future.wait(
      selected.map((source) async {
        final sw = Stopwatch()..start();
        try {
          final result = await source
              .search(keyword, limit: limit)
              .timeout(_searchTimeout);
          XyEvent.log('musicdl.source.search', {
            'engine': id,
            'src': source.sourceId,
            'plat': source.platform,
            'ok': result.isNotEmpty,
            'n': result.length,
            'ms': sw.elapsedMilliseconds,
          });
          return result;
        } on TimeoutException {
          XyEvent.log('musicdl.source.search', {
            'engine': id,
            'src': source.sourceId,
            'plat': source.platform,
            'ok': false,
            'err': 'timeout',
            'ms': sw.elapsedMilliseconds,
          });
          return <MusicDlTrack>[];
        } catch (e) {
          XyEvent.log('musicdl.source.search', {
            'engine': id,
            'src': source.sourceId,
            'plat': source.platform,
            'ok': false,
            'err': e.runtimeType.toString(),
            'ms': sw.elapsedMilliseconds,
          });
          return <MusicDlTrack>[];
        }
      }),
    );

    final seen = <String>{};
    final merged = <MusicDlTrack>[];
    var maxLen = 0;
    for (final list in lists) {
      if (list.length > maxLen) maxLen = list.length;
    }
    // 轮询收集所有源的候选，再由统一排序器按搜索相关度重排、去重并截断。
    // 旧实现边轮询边截断，导致 limit 被各源原始顺序占满、原唱可能排不进列表。
    for (var i = 0; i < maxLen; i++) {
      for (final list in lists) {
        if (i >= list.length) continue;
        final track = list[i];
        final key = '${track.source}|${track.identifier}';
        if (seen.add(key)) merged.add(track);
      }
    }
    return MusicDlRanker.rankAndDedupe(keyword, merged, limit: limit);
  }

  @override
  Future<void> dispose() async {}

  @override
  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  }) async {
    MusicDlSource? source;
    for (final item in _sources) {
      if (item.sourceId == track.source || item.platform == track.platform) {
        source = item;
        break;
      }
    }
    if (source == null) return null;
    final sw = Stopwatch()..start();
    try {
      final result = await source.resolve(track, quality: quality);
      XyEvent.log('musicdl.source.resolve', {
        'engine': id,
        'src': source.sourceId,
        'plat': source.platform,
        'ok': result?.url.isNotEmpty ?? false,
        'q': quality,
        if (result != null) 'gotQ': result.quality,
        'ms': sw.elapsedMilliseconds,
      });
      return result;
    } catch (e) {
      XyEvent.log('musicdl.source.resolve', {
        'engine': id,
        'src': source.sourceId,
        'plat': source.platform,
        'ok': false,
        'q': quality,
        'err': e.runtimeType.toString(),
        'ms': sw.elapsedMilliseconds,
      });
      return null;
    }
  }
}
