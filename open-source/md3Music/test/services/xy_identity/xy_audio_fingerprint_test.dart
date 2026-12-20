import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_identity/xy_audio_fingerprint.dart';
import 'package:md3music/services/xy_identity/xy_identity_models.dart';
import 'xy_test_audio.dart';

void main() {
  const extractor = XyAudioFingerprintExtractor();
  const matcher = XyAudioFingerprintMatcher();

  test('同一 PCM 提取指纹并支持 JSON 往返', () {
    final pcm = synthTestMelody(seed: 1);
    final fp = extractor.extract(PcmAudio(sampleRate: 22050, samples: pcm));
    expect(fp, isNotNull);
    expect(fp!.version, kXyAudioFingerprintVersion);
    expect(fp.hashes, isNotEmpty);
    expect(fp.anchors.length, fp.hashes.length);

    final round = AudioFingerprint.fromJson(fp.toJson());
    expect(round, isNotNull);
    final res = matcher.match(fp, round!);
    expect(res.matched, isTrue, reason: res.reason);
  });

  test('增益、噪声、尾部静音变体仍能匹配同一录音', () {
    final pcm = synthTestMelody(seed: 3);
    final variant = synthSameRecordingVariant(pcm);
    final fpA = extractor.extract(PcmAudio(sampleRate: 22050, samples: pcm))!;
    final fpB = extractor.extract(
      PcmAudio(sampleRate: 22050, samples: variant),
    )!;
    final res = matcher.match(fpA, fpB);
    expect(res.matched, isTrue, reason: res.reason);
    expect(res.matchedHashes, greaterThanOrEqualTo(12));
    expect(res.offsetMs.abs(), lessThan(120));
  });

  test('开头补 800ms 静音变体仍能匹配并报告时间偏移', () {
    final pcm = synthTestMelody(seed: 4);
    final variant = synthLeadSilenceVariant(pcm, silenceMs: 800);
    final fpA = extractor.extract(PcmAudio(sampleRate: 22050, samples: pcm))!;
    final fpB = extractor.extract(
      PcmAudio(sampleRate: 22050, samples: variant),
    )!;
    final res = matcher.match(fpA, fpB);
    expect(res.matched, isTrue, reason: res.reason);
    expect(res.offsetMs, closeTo(800, 120));
  });

  test('不同旋律的指纹不会匹配', () {
    final a = synthTestMelody(seed: 1);
    final b = synthTestMelody(seed: 2);
    final fpA = extractor.extract(PcmAudio(sampleRate: 22050, samples: a))!;
    final fpB = extractor.extract(PcmAudio(sampleRate: 22050, samples: b))!;
    final res = matcher.match(fpA, fpB);
    expect(
      res.matched,
      isFalse,
      reason: 'score=${res.score} matched=${res.matchedHashes}',
    );
  });

  test('版本不一致或过短音频不产生有效指纹', () {
    final pcm = synthTestMelody(seed: 5, seconds: 1);
    expect(
      extractor.extract(PcmAudio(sampleRate: 22050, samples: pcm)),
      isNull,
    );

    final fp = extractor.extract(
      PcmAudio(sampleRate: 22050, samples: synthTestMelody(seed: 1)),
    )!;
    final otherVersion = AudioFingerprint(
      version: fp.version + 1,
      targetSampleRate: fp.targetSampleRate,
      frameHop: fp.frameHop,
      durationMs: fp.durationMs,
      frameCount: fp.frameCount,
      hashes: fp.hashes,
      anchors: fp.anchors,
    );
    final res = matcher.match(fp, otherVersion);
    expect(res.matched, isFalse);
    expect(res.reason, 'version_mismatch');
  });
}
