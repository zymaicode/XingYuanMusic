// [XY] Standalone Android smoke target. Never run under the production app ID.
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:md3music/services/lin/xy_warm_backoff.dart';
import 'package:md3music/services/xy_bridge/xy_engine_coordination.dart';
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:just_audio/just_audio.dart';
import 'package:md3music/services/xy_bridge/xy_media_evidence.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  // Same focus ownership as audio_service_io.dart (Media3).
  final player = AudioPlayer(
    handleInterruptions: false,
    handleAudioSessionActivation: false,
  );
  final dir = await Directory.systemTemp.createTemp('xy_media_');
  try {
    final warm = XyWarmBackoff(await SharedPreferences.getInstance());
    const id = 'builtin:flower';
    final now = DateTime.now();
    await warm.record(id, true, now);
    await warm.record(id, false, now);
    await warm.record(id, false, now);
    final deferred = warm.cooling(id, now);
    await warm.record(id, true, now);
    final engine = await XyEngineCoordination.resolve<String>(
      primary: (_) async => null,
      fallback: () async => 'backup',
      hedge: true,
      enabled: true,
    );
    debugPrint(
      'XY_MEDIA_CHECK warm=$deferred reset=${!warm.cooling(id, now)} engine=$engine',
    );
    // MPEG-1 Layer III, 44.1 kHz, 128 kbps. All granules contain silence.
    final data = Uint8List(417 * 160);
    for (var offset = 0; offset < data.length; offset += 417) {
      data.setAll(offset, [0xff, 0xfb, 0x90, 0x00]);
    }
    final file = await File('${dir.path}/silent.mp3').writeAsBytes(data);
    await player.setVolume(0);
    await player.setFilePath(file.path).timeout(const Duration(seconds: 10));
    final initial = XyMediaEvidence.read(await player.getSourceFormat());
    debugPrint(
      'XY_MEDIA_CHECK loaded=${initial?.codec} bitrate=${initial?.bitrate}',
    );
    final playing = player.play();
    await player.positionStream
        .firstWhere((p) => p.inMilliseconds >= 300)
        .timeout(const Duration(seconds: 8));
    final proof = XyMediaEvidence.read(await player.getSourceFormat());
    await player.pause();
    await playing;
    final label = proof?.correction('flac24bit');
    final passed =
        proof?.codec == 'MP3' &&
        proof?.sampleRate == 44100 &&
        proof?.bitrate == 128000 &&
        label == 'MP3 128 kbps';
    debugPrint(
      'XY_MEDIA_CHECK pass=$passed codec=${proof?.codec} rate=${proof?.sampleRate} bps=${proof?.bitrate} label=$label',
    );
  } catch (e) {
    debugPrint('XY_MEDIA_CHECK failed=${e.runtimeType}');
  } finally {
    await player.dispose();
    await dir.delete(recursive: true);
  }
}
