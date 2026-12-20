import 'dart:math' as math;
import 'dart:typed_data';

/// 生成可控的合成音频，用于确定性指纹单测。
///
/// 不同 seed 生成不同旋律；同一 seed 可生成增益/噪声/补静音等"同一录音"变体。
Int16List synthTestMelody({
  int sampleRate = 22050,
  int seconds = 10,
  int seed = 1,
}) {
  final total = sampleRate * seconds;
  final out = Float64List(total);
  final random = math.Random(seed);
  const scale = <double>[
    196.0,
    220.0,
    246.94,
    261.63,
    293.66,
    329.63,
    349.23,
    392.0,
    440.0,
    493.88,
    523.25,
    587.33,
  ];
  final chordMs = 420;
  final chordSamples = sampleRate * chordMs ~/ 1000;
  var chord = 0;
  for (var start = 0; start < total; start += chordSamples, chord++) {
    final end = math.min(total, start + chordSamples);
    final root = scale[random.nextInt(scale.length)];
    final third = scale[random.nextInt(scale.length)];
    final fifth = scale[random.nextInt(scale.length)];
    final notes = <double>[root, third, fifth, root * 2];
    final len = end - start;
    for (var i = 0; i < len; i++) {
      final tSec = i / sampleRate;
      // 起音/衰减包络，避免跨和弦相位突变造成不自然爆音。
      final env =
          math.min(1.0, i / (sampleRate * 0.015)) *
          math.min(1.0, (len - i) / (sampleRate * 0.06));
      var v = 0.0;
      for (var n = 0; n < notes.length; n++) {
        final base = notes[n] * (1 + 0.002 * ((chord + n) % 3 - 1));
        final amp = 0.34 / (n + 1);
        v +=
            amp * math.sin(2 * math.pi * base * tSec) +
            amp * 0.35 * math.sin(2 * math.pi * base * 2.01 * tSec + n);
      }
      out[start + i] = v * env * 0.5;
    }
  }
  final samples = Int16List(total);
  for (var i = 0; i < total; i++) {
    samples[i] = (out[i].clamp(-1.0, 1.0) * 32767).round();
  }
  return samples;
}

/// 同一录音的增益 + 轻微噪声 + 尾部静音变体。
Int16List synthSameRecordingVariant(
  Int16List source, {
  int sampleRate = 22050,
}) {
  final rnd = math.Random(42);
  final trailing = sampleRate; // +1s 尾巴，模拟平台多出的静音/编码尾
  final out = Int16List(source.length + trailing);
  for (var i = 0; i < source.length; i++) {
    final noise = (rnd.nextDouble() * 2 - 1) * 140.0;
    out[i] = (source[i] * 0.68 + noise).clamp(-32768.0, 32767.0).round();
  }
  return out;
}

/// 前面补一段静音的同一录音变体。
Int16List synthLeadSilenceVariant(
  Int16List source, {
  int sampleRate = 22050,
  int silenceMs = 800,
}) {
  final pad = sampleRate * silenceMs ~/ 1000;
  return Int16List(pad + source.length)
    ..setRange(pad, pad + source.length, source);
}

/// 模拟解码器原生返回：小端 16-bit PCM 字节。
Uint8List int16LeBytes(Int16List samples) {
  final bytes = Uint8List(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    final v = samples[i] & 0xFFFF;
    bytes[i * 2] = v & 0xFF;
    bytes[i * 2 + 1] = (v >> 8) & 0xFF;
  }
  return bytes;
}

/// 生成单声道 16-bit PCM WAV 字节，用于 Android MediaExtractor 真机冒烟测试。
Uint8List buildTestWav(Int16List samples, {int sampleRate = 22050}) {
  final pcm = int16LeBytes(samples);
  final out = Uint8List(44 + pcm.length);
  final bd = ByteData.sublistView(out);
  void ascii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      out[offset + i] = s.codeUnitAt(i);
    }
  }

  ascii(0, 'RIFF');
  bd.setUint32(4, 36 + pcm.length, Endian.little);
  ascii(8, 'WAVE');
  ascii(12, 'fmt ');
  bd.setUint32(16, 16, Endian.little);
  bd.setUint16(20, 1, Endian.little);
  bd.setUint16(22, 1, Endian.little);
  bd.setUint32(24, sampleRate, Endian.little);
  bd.setUint32(28, sampleRate * 2, Endian.little);
  bd.setUint16(32, 2, Endian.little);
  bd.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  bd.setUint32(40, pcm.length, Endian.little);
  out.setRange(44, out.length, pcm);
  return out;
}
