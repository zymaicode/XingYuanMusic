import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_identity/xy_identity_models.dart';
import 'xy_test_audio.dart';

void main() {
  test('IdentityVerdict 扩展与 IdentityDecision JSON', () {
    expect(IdentityVerdict.confirmedSameRecording.isSameRecording, isTrue);
    expect(IdentityVerdict.probableSameRecording.isSameRecording, isTrue);
    expect(IdentityVerdict.differentWork.isSameRecording, isFalse);
    expect(IdentityVerdict.insufficientEvidence.code, 'insufficientEvidence');

    const decision = IdentityDecision(
      verdict: IdentityVerdict.probableSameRecording,
      metadataVerdict: IdentityVerdict.probableSameRecording,
      evidence: <IdentityEvidence>[
        IdentityEvidence(
          IdentityEvidenceKind.titleExact,
          EvidenceStrength.strong,
          'ok',
        ),
      ],
      conflicts: <String>[],
      policyVersion: 'v1',
    );
    expect(decision.hasEvidence(IdentityEvidenceKind.titleExact), isTrue);
    expect(
      decision.hasEvidence(IdentityEvidenceKind.fingerprintMatch),
      isFalse,
    );
    expect(decision.requiresFingerprint, isTrue);
    final json = decision.toJson();
    expect(json['verdict'], 'probableSameRecording');
    expect((json['evidence'] as List).length, 1);

    const confirmed = IdentityDecision(
      verdict: IdentityVerdict.confirmedSameRecording,
      metadataVerdict: IdentityVerdict.confirmedSameRecording,
      evidence: <IdentityEvidence>[],
      conflicts: <String>[],
      policyVersion: 'v1',
    );
    expect(confirmed.requiresFingerprint, isFalse);
    expect(confirmed.toJson().containsKey('fingerprint'), isFalse);
  });

  test('PcmAudio 小端解析与时长计算', () {
    final samples = Int16List.fromList(<int>[100, -200, 32767]);
    final audio = PcmAudio.fromInt16Le(
      int16LeBytes(samples),
      sampleRate: 16000,
    );
    expect(audio.samples, samples);
    expect(audio.durationMs, 0);
    final long = PcmAudio(sampleRate: 1000, samples: Int16List(1500));
    expect(long.durationMs, 1500);
  });

  test('AudioFingerprint JSON 非法输入返回 null', () {
    expect(AudioFingerprint.fromJson(null), isNull);
    expect(AudioFingerprint.fromJson(<String, dynamic>{}), isNull);
    expect(
      AudioFingerprint.fromJson(<String, dynamic>{
        'version': 1,
        'targetSampleRate': 11025,
        'frameHop': 512,
        'durationMs': 1000,
        'frameCount': 10,
        'hashes': <int>[],
        'anchors': <int>[],
      }),
      isNull,
    );
    expect(
      AudioFingerprint.fromJson(<String, dynamic>{
        'version': 1,
        'targetSampleRate': 11025,
        'frameHop': 512,
        'durationMs': 1000,
        'frameCount': 10,
        'hashes': <int>[1, 2],
        'anchors': <dynamic>[3, 'x'],
      }),
      isNull,
    );
  });

  test('FingerprintMatchResult JSON 字段完整', () {
    const result = FingerprintMatchResult(
      matched: true,
      reason: 'ok',
      score: 0.5,
      matchedHashes: 10,
      comparedHashes: 20,
      offsetMs: 100,
      overlapMs: 5000,
    );
    final json = result.toJson();
    expect(json['matched'], isTrue);
    expect(json['matchedHashes'], 10);
    expect(json['overlapMs'], 5000);
  });

  test('SongIdentityInput 可只携带必填字段', () {
    const input = SongIdentityInput(title: '晴天', artists: '周杰伦');
    expect(input.durationMs, isNull);
    expect(input.isrc, isNull);
    expect(input.sourceTag, isNull);
  });
}
