import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_identity/xy_audio_fingerprint.dart';
import 'package:md3music/services/xy_identity/xy_identity_models.dart';
import 'package:md3music/services/xy_identity/xy_fingerprint_provider.dart';
import 'package:md3music/services/xy_identity/xy_recording_identity_verifier.dart';
import 'xy_test_audio.dart';

void main() {
  const verifier = XyRecordingIdentityVerifier();
  const extractor = XyAudioFingerprintExtractor();

  SongIdentityInput song({
    String title = '晴天',
    String artists = '周杰伦',
    int? durationMs = 124000,
  }) =>
      SongIdentityInput(title: title, artists: artists, durationMs: durationMs);

  test('元数据疑似 + 指纹匹配 → 确认同一录音', () {
    final pcmA = synthTestMelody(seed: 7);
    final pcmB = synthSameRecordingVariant(pcmA);
    final fpA = extractor.extract(PcmAudio(sampleRate: 22050, samples: pcmA))!;
    final fpB = extractor.extract(PcmAudio(sampleRate: 22050, samples: pcmB))!;
    final d = verifier.verify(
      a: song(durationMs: 124000),
      b: song(durationMs: 125000),
      fingerprintA: fpA,
      fingerprintB: fpB,
    );
    expect(d.verdict, IdentityVerdict.confirmedSameRecording);
    expect(d.hasEvidence(IdentityEvidenceKind.fingerprintMatch), isTrue);
  });

  test('元数据疑似 + 指纹不匹配 → 同作品不同录音', () {
    final fpA = extractor.extract(
      PcmAudio(sampleRate: 22050, samples: synthTestMelody(seed: 1)),
    )!;
    final fpB = extractor.extract(
      PcmAudio(sampleRate: 22050, samples: synthTestMelody(seed: 2)),
    )!;
    final d = verifier.verify(
      a: song(),
      b: song(durationMs: 125000),
      fingerprintA: fpA,
      fingerprintB: fpB,
    );
    expect(d.verdict, IdentityVerdict.sameWorkDifferentRecording);
    expect(d.hasEvidence(IdentityEvidenceKind.fingerprintMismatch), isTrue);
  });

  test('指纹匹配可修复仅有元数据时长边缘的场景', () {
    final pcm = synthTestMelody(seed: 8);
    final fp = extractor.extract(PcmAudio(sampleRate: 22050, samples: pcm))!;
    final d = verifier.verify(
      a: song(durationMs: 124000),
      b: song(durationMs: 127000),
      fingerprintA: fp,
      fingerprintB: fp,
    );
    expect(d.verdict, IdentityVerdict.confirmedSameRecording);
  });

  test('版本冲突在没有音频证据时保持不同版本', () {
    final d = verifier.verify(
      a: song(),
      b: song(title: '晴天 (Live)'),
    );
    expect(d.verdict, IdentityVerdict.sameWorkDifferentVariant);
  });

  test('verifyWithAudio 仅在需要时解码，并在指纹匹配后确认', () async {
    final pcmA = synthTestMelody(seed: 11);
    final pcmB = synthSameRecordingVariant(pcmA);
    final fpA = extractor.extract(PcmAudio(sampleRate: 22050, samples: pcmA))!;
    final fpB = extractor.extract(PcmAudio(sampleRate: 22050, samples: pcmB))!;
    final provider = _FakeFingerprintProvider(<String, AudioFingerprint>{
      'a': fpA,
      'b': fpB,
    });
    final d = await verifier.verifyWithAudio(
      a: song(durationMs: 124000),
      b: song(durationMs: 125000),
      provider: provider,
      urlA: 'a',
      urlB: 'b',
      headersA: const <String, String>{'Referer': 'https://a.test/'},
    );
    expect(d.verdict, IdentityVerdict.confirmedSameRecording);
    expect(provider.calls, <String>['a', 'b']);
  });

  test('版本冲突或权威 ID 已确认时不触发多余的音频解码', () async {
    final provider = _FakeFingerprintProvider(
      const <String, AudioFingerprint>{},
    );
    final variant = await verifier.verifyWithAudio(
      a: song(),
      b: song(title: '晴天 (Live)'),
      provider: provider,
      urlA: 'a',
      urlB: 'b',
    );
    expect(variant.verdict, IdentityVerdict.sameWorkDifferentVariant);
    expect(provider.calls, isEmpty);

    final confirmed = await verifier.verifyWithAudio(
      a: SongIdentityInput(
        title: '晴天',
        artists: '周杰伦',
        durationMs: 124000,
        isrc: 'CNA012345678',
      ),
      b: SongIdentityInput(
        title: '晴天',
        artists: '周杰伦',
        durationMs: 125000,
        isrc: 'CNA012345678',
      ),
      provider: provider,
      urlA: 'a',
      urlB: 'b',
    );
    expect(confirmed.verdict, IdentityVerdict.confirmedSameRecording);
    expect(provider.calls, isEmpty);
  });

  test('指纹不匹配 + 权威 ISRC 一致 → 证据冲突，不静默判同录音', () {
    final fpA = extractor.extract(
      PcmAudio(sampleRate: 22050, samples: synthTestMelody(seed: 1)),
    )!;
    final fpB = extractor.extract(
      PcmAudio(sampleRate: 22050, samples: synthTestMelody(seed: 2)),
    )!;
    final d = verifier.verify(
      a: const SongIdentityInput(
        title: '晴天',
        artists: '周杰伦',
        durationMs: 124000,
        isrc: 'CNA012345678',
      ),
      b: const SongIdentityInput(
        title: '晴天',
        artists: '周杰伦',
        durationMs: 125000,
        isrc: 'CNA012345678',
      ),
      fingerprintA: fpA,
      fingerprintB: fpB,
    );
    expect(d.verdict, IdentityVerdict.insufficientEvidence);
    expect(d.hasEvidence(IdentityEvidenceKind.fingerprintMismatch), isTrue);
  });
}

class _FakeFingerprintProvider implements XyAudioFingerprintProvider {
  final Map<String, AudioFingerprint> byUrl;
  final List<String> calls = <String>[];

  _FakeFingerprintProvider(this.byUrl);

  @override
  Future<AudioFingerprint?> fingerprintFromUrl(
    String url, {
    int windowMs = 40000,
    Map<String, String> headers = const <String, String>{},
  }) async {
    calls.add(url);
    return byUrl[url];
  }
}
