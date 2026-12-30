import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:md3music/services/lin/xy_warm_backoff.dart';
import 'package:md3music/services/xy_bridge/xy_engine_coordination.dart';
import 'package:md3music/services/xy_bridge/xy_media_evidence.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('fast primary suppresses speculative requests', (tester) async {
    var count = 0;
    final result = XyEngineCoordination.resolve<String>(
      primary: (_) async => 'lin',
      fallback: () async {
        count++;
        return 'backup';
      },
      hedge: true,
      enabled: true,
    );
    await tester.pump(const Duration(seconds: 4));
    expect(await result, 'lin');
    expect(count, 0);
  });
  testWidgets('slow primary starts one backup, late result is fenced', (
    tester,
  ) async {
    final pending = Completer<String>();
    late bool Function() closed;
    var count = 0;
    final result = XyEngineCoordination.resolve<String>(
      primary: (gate) {
        closed = gate;
        return pending.future;
      },
      fallback: () async {
        count++;
        return 'backup';
      },
      hedge: true,
      enabled: true,
    );
    await tester.pump(const Duration(milliseconds: 2199));
    expect(count, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(await result, 'backup');
    expect(closed(), isTrue);
    pending.complete('late');
    await tester.pump();
    expect(count, 1);
  });
  testWidgets('empty primary immediately falls through without waiting', (
    tester,
  ) async {
    var started = false;
    final result = XyEngineCoordination.resolve<String>(
      primary: (_) async => null,
      fallback: () async {
        started = true;
        return 'yundu';
      },
      hedge: true,
      enabled: true,
    );
    await tester.pump();
    expect(started, isTrue);
    expect(await result, 'yundu');
  });
  testWidgets('remote or background calls remain serial', (tester) async {
    var count = 0;
    final pending = Completer<String?>();
    final result = XyEngineCoordination.resolve<String>(
      primary: (_) => pending.future,
      fallback: () async {
        count++;
        return 'backup';
      },
      hedge: false,
      enabled: true,
    );
    await tester.pump(const Duration(seconds: 4));
    expect(count, 0);
    pending.complete(null);
    await tester.pump();
    expect(await result, 'backup');
    expect(count, 1);
  });
  test('disabled fallback is never called', () async {
    var count = 0;
    expect(
      await XyEngineCoordination.resolve<String>(
        primary: (_) async => null,
        fallback: () async {
          count++;
          return 'backup';
        },
        hedge: true,
        enabled: false,
      ),
      isNull,
    );
    expect(count, 0);
  });
  test('strict identity preserves versions, artists and known duration', () {
    bool match(String name, String artist, int sec) =>
        XyEngineCoordination.sameTrack('样本', '甲&乙', 180, name, artist, sec);
    expect(match('样本', '甲、乙', 182), isTrue);
    expect(match('样本 (Live)', '甲、乙', 180), isFalse);
    expect(match('样本', '甲', 180), isFalse);
    expect(match('样本', '甲乙', 180), isFalse);
    expect(match('样本', '甲、乙', 183), isFalse);
    expect(match('样本', '甲、乙', 0), isTrue);
  });
  test('two failures cool for six hours without modifying switches', () async {
    SharedPreferences.setMockInitialValues({
      'luolin_source_disabled': <String>['keep'],
    });
    final prefs = await SharedPreferences.getInstance();
    final policy = XyWarmBackoff(prefs);
    final now = DateTime.utc(2026, 12, 30);
    const id = 'builtin:flower';
    await policy.record(id, false, now);
    expect(policy.cooling(id, now), isFalse);
    await policy.record(id, false, now);
    expect(XyWarmBackoff(prefs).cooling(id, now), isTrue);
    expect(
      policy.cooling(id, now.subtract(const Duration(minutes: 1))),
      isFalse,
    );
    expect(policy.cooling(id, now.add(const Duration(hours: 6))), isFalse);
    await policy.record(id, true, now);
    expect(policy.cooling(id, now), isFalse);
    expect(prefs.getStringList('luolin_source_disabled'), ['keep']);
  });
  test('imported and other built-in scripts are not cooled', () async {
    SharedPreferences.setMockInitialValues({});
    final policy = XyWarmBackoff(await SharedPreferences.getInstance());
    for (final id in ['builtin:xinghai', 'imported:flower']) {
      for (var i = 0; i < 3; i++) {
        await policy.record(id, false, DateTime.now());
      }
      expect(policy.cooling(id, DateTime.now()), isFalse);
    }
  });
  test(
    'platform MP3 overrides false lossless, unknown metadata is ignored',
    () {
      final proof = XyMediaEvidence.read({
        'hasData': true,
        'codec': 'mp3',
        'bitrate': 128000,
      });
      expect(proof?.correction('flac24bit'), 'MP3 128 kbps');
      expect(proof?.correction('320k'), 'MP3 128 kbps');
      expect(proof?.correction('128k'), isNull);
      expect(XyMediaEvidence.read({'hasData': false, 'codec': 'MP3'}), isNull);
      expect(XyMediaEvidence.read({'hasData': true, 'codec': 'other'}), isNull);
    },
  );
  test('FLAC does not imply 24-bit', () {
    final proof = XyMediaEvidence.read({
      'hasData': true,
      'codec': 'FLAC',
      'sampleRate': 96000,
    });
    expect(proof?.correction('flac24bit'), '无损音质');
  });
}
