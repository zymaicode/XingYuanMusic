// [XY] Real PlayerProvider + Android Media3. Use an isolated test package only.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:md3music/data/models/song.dart';
import 'package:md3music/providers/player_provider.dart';
import 'package:package_info_plus/package_info_plus.dart';

const seconds = int.fromEnvironment('XY_SOAK_SECONDS', defaultValue: 1800);
final status = ValueNotifier<String>('准备播放');
final clock = Stopwatch()..start();

void report(String text) {
  debugPrint('XY_SOAK t=${clock.elapsed.inSeconds} $text');
  status.value = text;
}

Future<void> waitUntil(bool Function() check, String stage) async {
  final timer = Stopwatch()..start();
  while (!check()) {
    if (timer.elapsed.inSeconds >= 12) throw TimeoutException(stage);
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if ((await PackageInfo.fromPlatform()).packageName !=
      'com.zymaicode.xysoak') {
    throw StateError('Use the isolated XY soak application ID');
  }
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xff10202b),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: ValueListenableBuilder<String>(
              valueListenable: status,
              builder: (_, value, child) => Text(
                '星缘音乐 · 静音回归\n\n$value',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  height: 1.6,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final dir = await Directory.systemTemp.createTemp('xy_soak_');
  final log = File('${dir.parent.path}/xy_soak.log');
  await log.writeAsString('');
  final p = PlayerProvider();
  String stage = 'init';
  int pos() => p.platformPosition.inMilliseconds;
  Future<void> advancing(String id) async {
    await waitUntil(() => p.currentSong?.id == id && p.isPlaying, stage);
    final base = pos();
    await waitUntil(
      () => p.currentSong?.id == id && p.isPlaying && pos() >= base + 350,
      stage,
    );
  }

  Future<void> sample(String value) async {
    report(value);
    await log.writeAsString(
      't=${clock.elapsed.inSeconds} $value\n',
      mode: FileMode.append,
      flush: true,
    );
  }

  try {
    await p.audioReady.timeout(const Duration(seconds: 20));
    if (p.audioService == null) throw StateError('no engine');
    final songs = <Song>[];
    for (var i = 0; i < 3; i++) {
      // MPEG-1 layer III, zero granules, no lyrics or recorded music.
      final frames = 1150 + 100 * i;
      final bytes = Uint8List(frames * 417);
      for (var off = 0; off < bytes.length; off += 417) {
        bytes.setAll(off, [0xff, 0xfb, 0x90, 0]);
      }
      final file = await File('${dir.path}/silent$i.mp3').writeAsBytes(bytes);
      songs.add(
        Song(
          id: 'soak$i',
          title: '静音样本 $i',
          album: 'XY',
          artist: 'XY',
          duration: Duration(milliseconds: frames * 1152 * 1000 ~/ 44100),
          localPath: file.path,
          quality: '128',
        ),
      );
    }
    await p.setLoopMode(AppLoopMode.all);
    stage = 'queue';
    await p.playPlaylist(songs, 0).timeout(const Duration(seconds: 15));
    await advancing('soak0');
    await sample('queue ok pos=${pos()}');
    stage = 'pause';
    await p.pause(notifyRoom: false);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final paused = pos();
    await Future<void>.delayed(const Duration(seconds: 2));
    if (p.isPlaying || (pos() - paused).abs() > 150)
      throw StateError('pause drift');
    await sample('pause ok drift=${pos() - paused}');
    stage = 'resume';
    await p.resume(notifyRoom: false);
    await advancing('soak0');
    stage = 'seek';
    await p.seek(const Duration(seconds: 12));
    await waitUntil(() => pos() >= 12000 && pos() < 16000, stage);
    await advancing('soak0');
    await sample('resume seek ok pos=${pos()}');
    stage = 'next';
    await p.next();
    await advancing('soak1');
    stage = 'previous';
    await p.previous();
    await advancing('soak0');
    stage = 'speed';
    await p.setSpeed(1.5);
    final start = pos();
    await Future<void>.delayed(const Duration(seconds: 3));
    final delta = pos() - start;
    if (delta < 3800 || delta > 5200) throw StateError('speed');
    await p.setSpeed(1);
    await sample('next previous speed ok delta=$delta');
    stage = 'switch';
    for (var i = 1; i <= 9; i++) {
      await p.next().timeout(const Duration(seconds: 10));
      await advancing('soak${i % 3}');
    }
    await sample('switch ok n=9');
    stage = 'soak';
    final timer = Stopwatch()..start();
    var lastIndex = p.currentIndex;
    var lastPos = pos();
    var changes = 0;
    var stalls = 0;
    var consecutive = 0;
    var ticks = 0;
    final rss = ProcessInfo.currentRss;
    await sample('begin seconds=$seconds rss=$rss');
    while (timer.elapsed.inSeconds < seconds) {
      await Future<void>.delayed(const Duration(seconds: 5));
      final current = p.currentIndex;
      final value = pos();
      if (current != lastIndex) {
        if (current != (lastIndex + 1) % 3) throw StateError('order');
        changes++;
        consecutive = 0;
      } else if (value <= lastPos + 100) {
        stalls++;
        consecutive++;
      } else {
        consecutive = 0;
      }
      ticks++;
      lastIndex = current;
      lastPos = value;
      final state = WidgetsBinding.instance.lifecycleState?.name;
      await sample(
        'elapsed=${timer.elapsed.inSeconds} index=$current pos=$value playing=${p.isPlaying} state=$state changes=$changes stalls=$stalls rss=${ProcessInfo.currentRss}',
      );
      if (consecutive >= 3) throw StateError('stalled');
    }
    if (changes < seconds ~/ 36) throw StateError('insufficient transitions');
    await sample(
      'PASS seconds=${timer.elapsed.inSeconds} changes=$changes ticks=$ticks stalls=$stalls rss0=$rss rss1=${ProcessInfo.currentRss}',
    );
  } catch (e, st) {
    await sample(
      'FAIL stage=$stage type=${e.runtimeType} index=${p.currentIndex} playing=${p.isPlaying} pos=${pos()}',
    );
    debugPrint(
      'XY_SOAK_ERROR $e ${st.toString().split("\n").take(3).join(" ")}',
    );
  } finally {
    try {
      await p.pause(notifyRoom: false);
    } catch (_) {}
    p.dispose();
    await dir.delete(recursive: true);
  }
}
