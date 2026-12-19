import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/musicdl/musicdl_bridge.dart';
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
  Future<List<MusicDlTrack>> search(String keyword, {List<String>? sources, int limit = 10}) async {
    searches++;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    return [track];
  }

  @override
  Future<MusicDlResolveResult?> resolve(MusicDlTrack track, {required String quality}) async {
    return MusicDlResolveResult(url: 'https://example.invalid/audio.mp3', quality: 'flac', source: track.source, platform: track.platform);
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  test('bridge coalesces concurrent resolves for the same song and quality', () async {
    final engine = _FakeEngine(const MusicDlTrack(
      source: 'S',
      platform: 'p',
      identifier: 'id-1',
      title: '晴天',
      artist: '周杰伦',
      durationSec: 269,
    ));
    final bridge = MusicDlBridge(engine: engine);
    final results = await Future.wait([
      bridge.resolveForSong(name: '晴天', artist: '周杰伦', durationSec: 269, quality: 'flac', songId: 'song-1'),
      bridge.resolveForSong(name: '晴天', artist: '周杰伦', durationSec: 269, quality: 'flac', songId: 'song-1'),
    ]);
    expect(engine.searches, 1);
    expect(results.every((r) => r?.url == 'https://example.invalid/audio.mp3'), isTrue);
  });

  test('bridge matches multi-artist variants with separators', () async {
    final engine = _FakeEngine(const MusicDlTrack(
      source: 'S',
      platform: 'p',
      identifier: 'id-2',
      title: '招牌动作 (Live)',
      artist: '万妮达Vinida Weng&孙盛希',
      durationSec: 240,
    ));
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
}
