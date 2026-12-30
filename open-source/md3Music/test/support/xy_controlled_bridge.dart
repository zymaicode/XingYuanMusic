// [XY] Control resolution timing without platform or network calls.
import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_bridge/xy_playback_bridge.dart';

class ControlledBridge extends Fake implements XyPlaybackBridge {
  ControlledBridge({
    this.failures = 0,
    this.holdAt,
    this.quality = '128',
    this.manual = false,
  });

  final int failures;
  final int? holdAt;
  final String quality;
  final bool manual;
  final firstRequest = Completer<void>();
  final thirdRequest = Completer<void>();
  final held = Completer<void>();
  final _release = Completer<void>();
  int requests = 0;
  bool lastRefresh = false;
  final manualRecoveryUrl = 'https://media.example/manual-recovered.mp3';

  void release() {
    if (!_release.isCompleted) _release.complete();
  }

  @override
  Future<XyResolveResult?> resolveFor({
    required String name,
    required String artist,
    int? durationSec,
    required String songId,
    bool chargeFailure = true,
    bool refreshUrl = false,
    required String quality,
    Map<String, dynamic>? preloadedMusicInfo,
    String? preloadedPlatform,
    Map<String, dynamic>? yunduTrack,
    void Function(String)? onLog,
  }) async {
    lastRefresh = refreshUrl;
    final attempt = ++requests;
    if (attempt == 1) firstRequest.complete();
    if (attempt == 3) thirdRequest.complete();
    if (attempt <= failures) return null;
    if (attempt == holdAt) {
      held.complete();
      await _release.future;
    }
    return XyResolveResult(
      url: manual && attempt > 1
          ? manualRecoveryUrl
          : this.quality == 'flac'
          ? 'https://media.example/resolved.flac'
          : 'https://media.example/recovered.mp3',
      quality: this.quality,
      source: 'fixture',
      platform: 'kg',
    );
  }
}
