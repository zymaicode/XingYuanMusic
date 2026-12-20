import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:md3music/services/xy_identity/xy_audio_fingerprint.dart';
import 'package:md3music/services/xy_identity/xy_fingerprint_provider.dart';
import 'package:md3music/services/xy_identity/xy_pcm_head_decoder.dart';
import 'package:path_provider/path_provider.dart';

import '../test/services/xy_identity/xy_test_audio.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Android PCM 解码 + 指纹提取可匹配同录音变体', (tester) async {
    final dir = await getTemporaryDirectory();
    final base = synthTestMelody(seed: 21, seconds: 8);
    final same = synthSameRecordingVariant(base);
    final other = synthTestMelody(seed: 22, seconds: 8);
    final urlA = '${dir.path}/xy_fp_a.wav';
    final urlB = '${dir.path}/xy_fp_b.wav';
    final urlC = '${dir.path}/xy_fp_c.wav';
    await File(urlA).writeAsBytes(buildTestWav(base));
    await File(urlB).writeAsBytes(buildTestWav(same));
    await File(urlC).writeAsBytes(buildTestWav(other));

    final decoder = XyPcmHeadDecoder();
    final headA = await decoder.decodeHead(urlA, windowMs: 8000);
    final headB = await decoder.decodeHead(urlB, windowMs: 8000);
    final headC = await decoder.decodeHead(urlC, windowMs: 8000);
    expect(headA, isNotNull, reason: 'MediaExtractor 应能解码本地 WAV');
    expect(headB, isNotNull);
    expect(headC, isNotNull);

    const extractor = XyAudioFingerprintExtractor();
    const matcher = XyAudioFingerprintMatcher();
    final fpA = extractor.extract(headA!.toPcmAudio());
    final fpB = extractor.extract(headB!.toPcmAudio());
    final fpC = extractor.extract(headC!.toPcmAudio());
    expect(fpA, isNotNull);
    expect(fpB, isNotNull);
    expect(fpC, isNotNull);
    final sameMatch = matcher.match(fpA!, fpB!);
    expect(sameMatch.matched, isTrue, reason: sameMatch.reason);
    final diffMatch = matcher.match(fpA, fpC!);
    expect(diffMatch.matched, isFalse, reason: 'score=${diffMatch.score}');

    // 端到端 provider 也走同一原生通道。
    final provider = XyPcmAudioFingerprintProvider(
      decoder: decoder,
      extractor: extractor,
    );
    final providerFp = await provider.fingerprintFromUrl(urlA, windowMs: 8000);
    expect(providerFp, isNotNull);
    expect(providerFp!.hashes, isNotEmpty);
  });
}
