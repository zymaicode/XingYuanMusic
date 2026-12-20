import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_identity/xy_audio_fingerprint.dart';
import 'package:md3music/services/xy_identity/xy_fingerprint_provider.dart';
import 'package:md3music/services/xy_identity/xy_identity_models.dart';
import 'package:md3music/services/xy_identity/xy_metadata_identity_engine.dart';
import 'package:md3music/services/xy_identity/xy_pcm_head_decoder.dart';
import 'package:md3music/services/xy_identity/xy_recording_identity_verifier.dart';
import 'package:md3music/services/xy_identity/xy_song_normalizer.dart';
import 'xy_test_audio.dart';

SongIdentityInput _in({
  String title = '晴天',
  String artists = '周杰伦',
  int? durationMs = 124000,
  String? isrc,
  String? mb,
}) => SongIdentityInput(
  title: title,
  artists: artists,
  durationMs: durationMs,
  isrc: isrc,
  musicbrainzRecordingId: mb,
);

void main() {
  group('normalizer edge', () {
    test('全角字符与普通标题归一化', () {
      expect(XySongNormalizer.normalizeText('ＡＢＣ１２３　！'), 'abc123');
      final n = XySongNormalizer.normalize(_in(title: 'Ｌｉｖｅ'));
      expect(n.baseTitle, 'live');
      expect(n.versionTags, isEmpty);
    });

    test('括号外尾部 DJ/伴奏/加速版本识别', () {
      final dj = XySongNormalizer.normalize(_in(title: '晴天 - DJ版'));
      expect(dj.baseTitle, '晴天');
      expect(dj.versionTags, contains(VersionTag.dj));

      final speed = XySongNormalizer.normalize(_in(title: '晴天 加速版'));
      expect(speed.baseTitle, '晴天');
      expect(speed.versionTags, contains(VersionTag.speedUp));
    });

    test('未知版本词进入 unknownVersionQualifiers', () {
      final n = XySongNormalizer.normalize(_in(title: '晴天 (戏腔版)'));
      expect(n.unknownVersionQualifiers, isNotEmpty);
      expect(n.hasUnknownVersionQualifier, isTrue);
    });
  });

  group('metadata engine edge', () {
    const engine = XyMetadataIdentityEngine();

    test('空标题返回证据不足', () {
      final d = engine.compare(_in(title: ''), _in());
      expect(d.verdict, IdentityVerdict.insufficientEvidence);
      expect(d.hasEvidence(IdentityEvidenceKind.missingTitle), isTrue);
    });

    test('非法 ISRC 不参与确认', () {
      final d = engine.compare(
        _in(isrc: 'bad'),
        _in(isrc: 'also-bad', durationMs: 125000),
      );
      expect(d.verdict, IdentityVerdict.probableSameRecording);
      expect(d.hasEvidence(IdentityEvidenceKind.isrcSame), isFalse);
      expect(d.hasEvidence(IdentityEvidenceKind.isrcMismatch), isFalse);
    });

    test('MusicBrainz ID 不同 → 同作品不同录音', () {
      final d = engine.compare(
        _in(mb: '123e4567-e89b-12d3-a456-426614174000'),
        _in(mb: '123e4567-e89b-12d3-a456-426614174001'),
      );
      expect(d.verdict, IdentityVerdict.sameWorkDifferentRecording);
      expect(d.hasEvidence(IdentityEvidenceKind.musicBrainzMismatch), isTrue);
    });
  });

  group('fingerprint / decoder edge', () {
    const extractor = XyAudioFingerprintExtractor();
    const matcher = XyAudioFingerprintMatcher();

    test('空 PCM 返回空指纹', () {
      expect(
        extractor.extract(PcmAudio(sampleRate: 22050, samples: Int16List(0))),
        isNull,
      );
    });

    test('采样参数不同/偏移越界/重叠不足给出对应原因', () {
      final fp = extractor.extract(
        PcmAudio(sampleRate: 22050, samples: synthTestMelody(seed: 1)),
      )!;
      final badParams = AudioFingerprint(
        version: fp.version,
        targetSampleRate: 22050,
        frameHop: fp.frameHop,
        durationMs: fp.durationMs,
        frameCount: fp.frameCount,
        hashes: fp.hashes,
        anchors: fp.anchors,
      );
      expect(matcher.match(fp, badParams).reason, 'parameter_mismatch');

      final farShift = AudioFingerprint(
        version: fp.version,
        targetSampleRate: fp.targetSampleRate,
        frameHop: fp.frameHop,
        durationMs: fp.durationMs,
        frameCount: fp.frameCount + 100,
        hashes: fp.hashes,
        anchors: fp.anchors.map((a) => a + 100).toList(growable: false),
      );
      expect(matcher.match(fp, farShift).reason, 'offset_out_of_range');

      // 短重叠：同一指纹但只保留极少共同帧数。
      final tiny = AudioFingerprint(
        version: fp.version,
        targetSampleRate: fp.targetSampleRate,
        frameHop: fp.frameHop,
        durationMs: 1000,
        frameCount: 24,
        hashes: fp.hashes.take(200).toList(growable: false),
        anchors: fp.anchors
            .take(200)
            .map((a) => a.clamp(0, 24))
            .toList(growable: false),
      );
      expect(matcher.match(tiny, tiny).reason, 'insufficient_overlap');
    });

    test('解码器空 URL、异常与畸形返回均为 null', () async {
      final empty = XyPcmHeadDecoder.forTest(
        onCall: (call) async => <String, dynamic>{},
      );
      expect(await empty.decodeHead(''), isNull);

      final malformed = XyPcmHeadDecoder.forTest(
        onCall: (call) async => <dynamic>[1, 2],
      );
      expect(await malformed.decodeHead('https://x'), isNull);

      final throws = XyPcmHeadDecoder.forTest(
        onCall: (call) async => throw StateError('boom'),
      );
      expect(await throws.decodeHead('https://x'), isNull);

      final missingFields = XyPcmHeadDecoder.forTest(
        onCall: (call) async => <String, dynamic>{'sampleRate': 44100},
      );
      expect(await missingFields.decodeHead('https://x'), isNull);
    });

    test('provider 在解码失败时返回 null', () async {
      final decoder = XyPcmHeadDecoder.forTest(
        onCall: (call) async => <String, dynamic>{},
      );
      final provider = XyPcmAudioFingerprintProvider(decoder: decoder);
      expect(await provider.fingerprintFromUrl('https://x'), isNull);
    });
  });

  group('verifier edge', () {
    const verifier = XyRecordingIdentityVerifier();
    const extractor = XyAudioFingerprintExtractor();

    test('元数据证据不足 + 指纹不匹配 → 同作品不同录音', () {
      final fpA = extractor.extract(
        PcmAudio(sampleRate: 22050, samples: synthTestMelody(seed: 1)),
      )!;
      final fpB = extractor.extract(
        PcmAudio(sampleRate: 22050, samples: synthTestMelody(seed: 2)),
      )!;
      final d = verifier.verify(
        a: _in(durationMs: null),
        b: _in(durationMs: null),
        fingerprintA: fpA,
        fingerprintB: fpB,
      );
      expect(d.verdict, IdentityVerdict.sameWorkDifferentRecording);
    });

    test('按需取证解码失败时保持元数据疑似结论', () async {
      final decoder = XyPcmHeadDecoder.forTest(
        onCall: (call) async => <String, dynamic>{},
      );
      final provider = XyPcmAudioFingerprintProvider(decoder: decoder);
      final d = await verifier.verifyWithAudio(
        a: _in(durationMs: 124000),
        b: _in(durationMs: 125000),
        provider: provider,
        urlA: 'https://a',
        urlB: 'https://b',
      );
      expect(d.verdict, IdentityVerdict.probableSameRecording);
      expect(d.fingerprint, isNull);
    });

    test('只提供单侧指纹时不触发指纹结论', () {
      final fp = extractor.extract(
        PcmAudio(sampleRate: 22050, samples: synthTestMelody(seed: 1)),
      )!;
      final d = verifier.verify(
        a: _in(durationMs: 124000),
        b: _in(durationMs: 125000),
        fingerprintA: fp,
      );
      expect(d.verdict, IdentityVerdict.probableSameRecording);
      expect(d.fingerprint, isNull);
    });
  });
}
