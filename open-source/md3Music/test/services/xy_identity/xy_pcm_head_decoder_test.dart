import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_identity/xy_fingerprint_provider.dart';
import 'package:md3music/services/xy_identity/xy_pcm_head_decoder.dart';
import 'xy_test_audio.dart';

void main() {
  test('PCM 解码通道解析小端 Int16，并传递 headers/windowMs', () async {
    final samples = Int16List.fromList(<int>[100, -200, 300]);
    MethodCall? seen;
    final decoder = XyPcmHeadDecoder.forTest(
      onCall: (call) async {
        seen = call;
        return <String, dynamic>{
          'sampleRate': 44100,
          'pcm': int16LeBytes(samples),
          'decodedMs': 100,
        };
      },
    );
    final head = await decoder.decodeHead(
      'https://example.test/song.flac',
      windowMs: 40000,
      headers: const <String, String>{'Referer': 'https://example.test/'},
    );
    expect(head, isNotNull);
    expect(head!.sampleRate, 44100);
    expect(head.samples, samples);
    expect(seen?.method, 'decodeHead');
    expect(seen?.arguments['windowMs'], 40000);
    expect(
      (seen?.arguments['headers'] as Map)['Referer'],
      'https://example.test/',
    );
  });

  test('XyPcmAudioFingerprintProvider 完成 PCM 解码到指纹提取', () async {
    final pcm = synthTestMelody(seed: 9, seconds: 8);
    final decoder = XyPcmHeadDecoder.forTest(
      onCall: (call) async => <String, dynamic>{
        'sampleRate': 22050,
        'pcm': int16LeBytes(pcm),
        'decodedMs': 8000,
      },
    );
    final provider = XyPcmAudioFingerprintProvider(decoder: decoder);
    final fp = await provider.fingerprintFromUrl('https://example.test/a');
    expect(fp, isNotNull);
    expect(fp!.hashes, isNotEmpty);
  });
}
