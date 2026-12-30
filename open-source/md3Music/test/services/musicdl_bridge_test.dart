import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/musicdl/musicdl_bridge.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:md3music/services/musicdl/musicdl_engine.dart';
import 'package:md3music/services/musicdl/musicdl_models.dart';

class _FakeEngine implements MusicDlEngine {
  _FakeEngine(this.track);

  final MusicDlTrack track;
  int searches = 0;

  @override
  String get id => 'fake';
  @override
  bool get isAvailable => true;

  @override
  Future<List<String>> sources() async => [track.source];

  @override
  Future<List<MusicDlTrack>> search(
    String keyword, {
    List<String>? sources,
    int limit = 10,
  }) async {
    searches++;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    return [track];
  }

  @override
  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  }) async {
    return MusicDlResolveResult(
      url: 'https://example.invalid/audio.mp3',
      quality: 'flac',
      source: track.source,
      platform: track.platform,
    );
  }

  @override
  Future<void> dispose() async {}
}

class _OrderEngine implements MusicDlEngine {
  _OrderEngine(this.sourceIds);

  final List<String> sourceIds;
  List<String>? lastSources;
  int searches = 0;

  @override
  String get id => 'native_dart';

  @override
  bool get isAvailable => true;

  @override
  Future<List<String>> sources() async => sourceIds;

  @override
  Future<List<MusicDlTrack>> search(
    String keyword, {
    List<String>? sources,
    int limit = 10,
  }) async {
    searches++;
    lastSources = sources;
    final requested = sources ?? sourceIds;
    if (requested.isEmpty) return <MusicDlTrack>[];
    return <MusicDlTrack>[
      MusicDlTrack(
        source: requested.first,
        platform: 'p',
        identifier: 'id-' + requested.first,
        title: '晴天',
        artist: '周杰伦',
        durationSec: 269,
      ),
    ];
  }

  @override
  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  }) async {
    return MusicDlResolveResult(
      url: 'https://example.invalid/' + track.source,
      quality: 'flac',
      source: track.source,
      platform: track.platform,
    );
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a direct URL without quality never inherits the requested tier',
    () async {
      final engine = _FakeEngine(
        const MusicDlTrack(
          source: 'S',
          platform: 'p',
          identifier: 'direct',
          title: '样本',
          artist: '歌手',
          durationSec: 200,
          downloadUrl: 'https://example.invalid/file',
        ),
      );
      final result = await MusicDlBridge(engine: engine).resolveForSong(
        name: '样本',
        artist: '歌手',
        durationSec: 200,
        quality: 'flac24bit',
        songId: 'direct',
      );
      expect(result?.url, 'https://example.invalid/file');
      expect(result?.quality, 'unknown');
    },
  );

  test(
    'bridge coalesces concurrent resolves for the same song and quality',
    () async {
      final engine = _FakeEngine(
        const MusicDlTrack(
          source: 'S',
          platform: 'p',
          identifier: 'id-1',
          title: '晴天',
          artist: '周杰伦',
          durationSec: 269,
        ),
      );
      final bridge = MusicDlBridge(engine: engine);
      final results = await Future.wait([
        bridge.resolveForSong(
          name: '晴天',
          artist: '周杰伦',
          durationSec: 269,
          quality: 'flac',
          songId: 'song-1',
        ),
        bridge.resolveForSong(
          name: '晴天',
          artist: '周杰伦',
          durationSec: 269,
          quality: 'flac',
          songId: 'song-1',
        ),
      ]);
      expect(engine.searches, 1);
      expect(
        results.every((r) => r?.url == 'https://example.invalid/audio.mp3'),
        isTrue,
      );
    },
  );

  test('bridge matches multi-artist variants with separators', () async {
    final engine = _FakeEngine(
      const MusicDlTrack(
        source: 'S',
        platform: 'p',
        identifier: 'id-2',
        title: '招牌动作 (Live)',
        artist: '万妮达Vinida Weng&孙盛希',
        durationSec: 240,
      ),
    );
    final bridge = MusicDlBridge(engine: engine);
    final result = await bridge.resolveForSong(
      name: '招牌动作 (Live)',
      artist: '万妮达Vinida Weng、孙盛希',
      durationSec: 240,
      quality: 'auto',
      songId: 'song-2',
    );
    expect(result?.quality, 'flac');
  });

  test('bridge loads persisted source order and disabled filter', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'yundu_source_enabled': true,
      'yundu_source_disabled': <String>['B'],
      'yundu_source_order': <String>['C', 'A', 'B'],
    });
    final engine = _OrderEngine(<String>['A', 'B', 'C']);
    final bridge = MusicDlBridge(engine: engine);
    await bridge.loadPreferences();
    expect(bridge.orderedSources(engine.sourceIds), <String>['C', 'A', 'B']);
    expect(bridge.enabledSources(engine.sourceIds), <String>['C', 'A']);
    final result = await bridge.resolveForSong(
      name: '晴天',
      artist: '周杰伦',
      durationSec: 269,
      quality: 'flac',
      songId: 'config-1',
    );
    expect(result, isNotNull);
    expect(engine.lastSources, <String>['C', 'A']);
    expect(bridge.isSourceEnabled('B'), isFalse);
  });

  test('bridge respects persisted global source switch', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'yundu_source_enabled': false,
    });
    final engine = _OrderEngine(<String>['A', 'B']);
    final bridge = MusicDlBridge(engine: engine);
    await bridge.loadPreferences();
    expect(bridge.isEnabled, isFalse);
    final result = await bridge.resolveForSong(
      name: '晴天',
      artist: '周杰伦',
      durationSec: 269,
      quality: 'flac',
      songId: 'config-2',
    );
    expect(result, isNull);
    expect(engine.searches, 0);
  });
}
