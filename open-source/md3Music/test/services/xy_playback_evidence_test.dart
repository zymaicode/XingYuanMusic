// [XY] Verify source readiness separately from URL resolution.
import 'dart:async';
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

  Future<void> startAndroid() async {
    player.dispose();
    bridge = ControlledBridge(quality: 'flac');
    player = PlayerProvider(playbackBridge: bridge, isAndroidForTest: true);
    await player.audioReady;
    final play = player.playSong(song);
    await audio.waitForPlaylistLoads(1).timeout(const Duration(seconds: 3));
    await audio.completeSourceLoad(0);
    await play;
    audio.emitPlaying(true);
    await Future<void>.delayed(Duration.zero);
    audio.emitPosition(const Duration(milliseconds: 250));
    await Future<void>.delayed(Duration.zero);
  }

  const metadata = <String, dynamic>{
    'hasData': true,
    'codec': 'MP3',
    'bitrate': 128000,
  };
  test('first progress corrects a false lossless tier once', () async {
    audio.player.sourceFormat = Future<Map<String, dynamic>?>.value(metadata);
    await startAndroid();
    audio.emitPosition(const Duration(milliseconds: 500));
    await Future<void>.delayed(Duration.zero);
    expect(audio.player.formatReads, 1);
    expect(player.currentQualityLabel, 'MP3 128 kbps');
  });

  test('a late format reply cannot overwrite a new track', () async {
    final held = Completer<Map<String, dynamic>?>();
    audio.player.sourceFormat = held.future;
    await startAndroid();
    expect(audio.player.formatReads, 1);
    final second = player.playSong(song.copyWith(id: 'next'));
    await audio.waitForPlaylistLoads(2).timeout(const Duration(seconds: 3));
    await audio.completeSourceLoad(1);
    await second;
    held.complete(metadata);
    await Future<void>.delayed(Duration.zero);
    expect(player.currentSong?.id, 'next');
    expect(player.currentQualityLabel, '无损音质');
  });

  tearDown(() async {
    PlayerProvider.resolveLocalAudioPath = null;
    player.dispose();
    await audio.dispose();
    AudioServiceLoader.setTestOverride(null);
    uninstallFakeSecureStorage();
  });

  test(
    'a manual quality change refreshes the URL and keeps the playback offset',
    () async {
      final play = player.playSong(song);
      await audio.waitForPlaylistLoads(1).timeout(const Duration(seconds: 3));
      await audio.completeSourceLoad(0);
      await play;
      const offset = Duration(seconds: 27);
      audio.setDiagnosticSnapshot(
        position: offset,
        bufferedPosition: offset,
        speed: 1,
      );
      player.setAudioQuality(AudioQuality.flac);
      await audio.waitForPlaylistLoads(2).timeout(const Duration(seconds: 3));
      await audio.completeSourceLoad(1);
      await Future<void>.delayed(Duration.zero);
      expect(bridge.lastRefresh, isTrue);
      expect(audio.sourceInitialPositions.last, offset);
      expect(player.currentQualityLabel, '标准音质');
    },
  );

  test('local path alone cannot prove the requested Hi-Res tier', () async {
    player.setAudioQuality(AudioQuality.hires);
    PlayerProvider.resolveLocalAudioPath = (_, _) async => 'cached.mp3';
    final play = player.playSong(song);
    await audio.waitForPlaylistLoads(1).timeout(const Duration(seconds: 3));
    await audio.completeSourceLoad(0);
    await play;
    expect(bridge.requests, 0);
    expect(player.currentQualityLabel, '未知');
  });

  test('changing preference invalidates old prefetched URLs', () async {
    player.setAudioQuality(AudioQuality.hires);
    final play = player.playOnlinePlaylist([
      song,
      song.copyWith(id: 'second'),
    ], 0);
    await audio.waitForPlaylistLoads(1).timeout(const Duration(seconds: 3));
    await audio.completeSourceLoad(0);
    await play;
    await Future<void>.delayed(Duration.zero);
    expect(player.playlist.last.url, isNotNull);
    player.setAudioQuality(AudioQuality.standard);
    await audio.waitForPlaylistLoads(2).timeout(const Duration(seconds: 3));
    await audio.completeSourceLoad(1);
    await Future<void>.delayed(Duration.zero);
    final next = player.next();
    await audio.waitForPlaylistLoads(3).timeout(const Duration(seconds: 3));
    await audio.completeSourceLoad(2);
    await next;
    expect(bridge.requests, 4);
    expect(bridge.lastRefresh, isTrue);
    expect(player.currentQualityLabel, '标准音质');
  });

  test('prefetched downgrade keeps the returned tier on next', () async {
    player.setAudioQuality(AudioQuality.hires);
    final play = player.playOnlinePlaylist([
      song,
      song.copyWith(id: 'second'),
    ], 0);
    await audio.waitForPlaylistLoads(1).timeout(const Duration(seconds: 3));
    await audio.completeSourceLoad(0);
    await play;
    await Future<void>.delayed(Duration.zero);
    expect(player.playlist.last.url, isNotNull);
    final next = player.next();
    await audio.waitForPlaylistLoads(2).timeout(const Duration(seconds: 3));
    await audio.completeSourceLoad(1);
    await next;
    expect(player.currentSong?.id, 'second');
    expect(bridge.requests, 2);
    expect(player.currentQualityLabel, '标准音质');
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
