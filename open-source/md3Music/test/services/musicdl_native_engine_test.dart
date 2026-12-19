import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/musicdl/engines/native_dart_engine.dart';
import 'package:md3music/services/musicdl/musicdl_models.dart';
import 'package:md3music/services/musicdl/sources/musicdl_source.dart';

class _FakeSource implements MusicDlSource {
  _FakeSource(this.sourceId, this.platform, this.items);

  @override
  final String sourceId;
  @override
  final String platform;
  final List<MusicDlTrack> items;

  @override
  Future<List<MusicDlTrack>> search(String keyword, {int limit = 10}) async =>
      items;

  @override
  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  }) async => null;
}

class _NeverSource implements MusicDlSource {
  _NeverSource(this.sourceId, this.platform);

  @override
  final String sourceId;
  @override
  final String platform;

  @override
  Future<List<MusicDlTrack>> search(String keyword, {int limit = 10}) =>
      Completer<List<MusicDlTrack>>().future;

  @override
  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  }) async => null;
}

MusicDlTrack _track(String source, String platform, String id) {
  return MusicDlTrack(
    source: source,
    platform: platform,
    identifier: id,
    title: id,
    artist: 'artist',
  );
}

void main() {
  test(
    'native engine merges sources round-robin instead of dropping later sources',
    () async {
      final a = _FakeSource(
        'A',
        'pa',
        List.generate(10, (i) => _track('A', 'pa', 'a$i')),
      );
      final b = _FakeSource(
        'B',
        'pb',
        List.generate(3, (i) => _track('B', 'pb', 'b$i')),
      );
      final engine = NativeDartEngine(sources: [a, b]);
      final result = await engine.search('test', limit: 6);
      expect(result.map((e) => e.identifier).toList(), [
        'a0',
        'b0',
        'a1',
        'b1',
        'a2',
        'b2',
      ]);
    },
  );

  test(
    'native engine filters sources and keeps unique identifiers per source',
    () async {
      final a = _FakeSource('A', 'pa', [
        _track('A', 'pa', '1'),
        _track('A', 'pa', '1'),
        _track('A', 'pa', '2'),
      ]);
      final b = _FakeSource('B', 'pb', [_track('B', 'pb', '1')]);
      final engine = NativeDartEngine(sources: [a, b]);
      final result = await engine.search('test', sources: const ['A']);
      expect(result.map((e) => e.identifier).toList(), ['1', '2']);
    },
  );

  test('native engine caps slow source search with timeout', () async {
    final fast = _FakeSource('A', 'pa', [_track('A', 'pa', 'a0')]);
    final slow = _NeverSource('Slow', 'ps');
    final engine = NativeDartEngine(
      sources: [fast, slow],
      searchTimeout: const Duration(milliseconds: 40),
    );
    final sw = Stopwatch()..start();
    final result = await engine.search('test', limit: 10);
    sw.stop();
    expect(result.map((e) => e.identifier).toList(), ['a0']);
    expect(sw.elapsedMilliseconds, lessThan(1000));
  });

  test('native engine honors provided source order', () async {
    final a = _FakeSource('A', 'pa', [
      _track('A', 'pa', 'a0'),
      _track('A', 'pa', 'a1'),
    ]);
    final b = _FakeSource('B', 'pb', [
      _track('B', 'pb', 'b0'),
      _track('B', 'pb', 'b1'),
    ]);
    final engine = NativeDartEngine(sources: [a, b]);
    final result = await engine.search(
      'test',
      sources: const ['B', 'A'],
      limit: 4,
    );
    expect(result.map((e) => e.identifier).toList(), ['b0', 'a0', 'b1', 'a1']);
  });
}
