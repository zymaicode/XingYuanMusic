// [XY] Verify source readiness separately from URL resolution.
import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/data/models/song.dart';
import 'package:md3music/providers/player_provider.dart';
import 'package:md3music/services/kugou_api/kugou_api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/controlled_audio_service.dart';
import '../support/xy_controlled_bridge.dart';
import '../test_helpers/fake_secure_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ControlledAudioService audio;
  late ControlledBridge bridge;
  late PlayerProvider player;
  final song = Song(
    id: 'fixture',
    title: 'Fixture',
    artist: 'Test',
    album: 'Test',
    duration: const Duration(minutes: 3),
    isOnline: true,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    installFakeSecureStorage();
    KugouApiClient.markServerReady();
    audio = ControlledAudioService();
    AudioServiceLoader.setTestOverride(() async => audio);
    bridge = ControlledBridge();
    player = PlayerProvider(playbackBridge: bridge);
    await player.audioReady;
  });

  tearDown(() async {
    player.dispose();
    await audio.dispose();
    AudioServiceLoader.setTestOverride(null);
    uninstallFakeSecureStorage();
  });

  test(
    'pause while resolving an online load defeats late native autoplay',
    () async {
      audio.autoResumeAfterLoad = true;
      final play = player.playSong(song);
      await audio.waitForPlaylistLoads(1).timeout(const Duration(seconds: 3));
      await player.pause(notifyRoom: false);
      await audio.completeSourceLoad(0);
      await play;
      await Future<void>.delayed(Duration.zero);
      expect(audio.playCommandCount, 0);
      expect(audio.playing, isFalse);
      expect(player.isPlaying, isFalse);
    },
  );

  test('old platform ticks during load cannot confirm a new request', () async {
    final play = player.playSong(song);
    await audio.waitForPlaylistLoads(1).timeout(const Duration(seconds: 3));
    audio.emitPlaying(true);
    await Future<void>.delayed(Duration.zero);
    final stale = player.debugFeedPlatformPositionForTest(
      const Duration(minutes: 1),
    );
    await audio.completeSourceLoad(0);
    await play;
    expect(stale, isFalse);
    expect(
      player.debugFeedPlatformPositionForTest(
        const Duration(milliseconds: 200),
      ),
      isTrue,
    );
    expect(
      player.debugFeedPlatformPositionForTest(
        const Duration(milliseconds: 400),
      ),
      isFalse,
    );
  });

  test('initial seek is not progress and paused ticks do not count', () async {
    const start = Duration(seconds: 15);
    final play = player.playSong(song, seekTo: start);
    await audio.waitForPlaylistLoads(1).timeout(const Duration(seconds: 3));
    await audio.completeSourceLoad(0);
    await play;
    audio.emitPlaying(true);
    await Future<void>.delayed(Duration.zero);
    expect(player.debugFeedPlatformPositionForTest(start), isFalse);
    audio.emitPlaying(false);
    await Future<void>.delayed(Duration.zero);
    expect(
      player.debugFeedPlatformPositionForTest(const Duration(seconds: 16)),
      isFalse,
    );
    audio.emitPlaying(true);
    await Future<void>.delayed(Duration.zero);
    expect(
      player.debugFeedPlatformPositionForTest(const Duration(seconds: 17)),
      isTrue,
    );
  });
}
