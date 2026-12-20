import 'dart:math' as math;
import 'dart:typed_data';

import 'xy_identity_models.dart';

/// 当前声学指纹算法版本；算法或参数变更时必须递增，旧缓存失效重算。
const int kXyAudioFingerprintVersion = 1;

/// 指纹提取参数。默认值面向曲首 25–45 秒的 PCM 片段。
class XyAudioFingerprintConfig {
  final int targetSampleRate;
  final int fftSize;
  final int frameHop;
  final int bandCount;
  final int fanout;
  final int maxDeltaFrames;
  final int maxPeaksPerFrame;
  final int maxDurationMs;
  final int minDurationMs;
  final double minHz;
  final double maxHz;
  final double minPeakStrength;

  const XyAudioFingerprintConfig({
    this.targetSampleRate = 11025,
    this.fftSize = 1024,
    this.frameHop = 512,
    this.bandCount = 32,
    this.fanout = 3,
    this.maxDeltaFrames = 16,
    this.maxPeaksPerFrame = 4,
    this.maxDurationMs = 45000,
    this.minDurationMs = 1500,
    this.minHz = 80,
    this.maxHz = 3800,
    this.minPeakStrength = 0.08,
  });
}

/// 纯 Dart 声学指纹提取器：PCM → 对数频带谱 → 时频峰值地标 → 哈希。
///
/// 参考 landmark 指纹思路（如 audfprint）：编码/增益/尾巴静音变化不影响
/// 地标对，匹配阶段通过时间差投票对齐。解码由调用方/平台适配层负责。
class XyAudioFingerprintExtractor {
  final XyAudioFingerprintConfig config;

  const XyAudioFingerprintExtractor({
    this.config = const XyAudioFingerprintConfig(),
  });

  AudioFingerprint? extract(PcmAudio audio) {
    if (audio.sampleRate <= 0 || audio.samples.isEmpty) return null;
    if (audio.durationMs < config.minDurationMs) return null;
    final resampled = _resample(audio, config);
    if (resampled.length < config.fftSize) return null;
    final frameCount =
        (resampled.length - config.fftSize) ~/ config.frameHop + 1;
    if (frameCount < 8) return null;

    final fft = _FftPlan(config.fftSize);
    final window = Float64List(config.fftSize);
    for (var i = 0; i < config.fftSize; i++) {
      window[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / (config.fftSize - 1));
    }
    final maxBin = config.fftSize ~/ 2;
    final binHz = config.targetSampleRate / config.fftSize;
    final binBand = Int16List(maxBin + 1)..fillRange(0, maxBin + 1, -1);
    final bandBins = Int32List(config.bandCount);
    var previousBin = 0;
    for (var b = 0; b < config.bandCount; b++) {
      final lowHz =
          config.minHz *
          math.pow(config.maxHz / config.minHz, b / config.bandCount);
      final highHz =
          config.minHz *
          math.pow(config.maxHz / config.minHz, (b + 1) / config.bandCount);
      var start = math.max(previousBin + 1, (lowHz / binHz).floor());
      var end = (highHz / binHz).ceil() - 1;
      if (start > maxBin) start = maxBin;
      if (end < start) end = start;
      if (end > maxBin) end = maxBin;
      for (var k = start; k <= end; k++) {
        binBand[k] = b;
      }
      bandBins[b] = end - start + 1;
      previousBin = end;
    }

    final real = Float64List(config.fftSize);
    final imag = Float64List(config.fftSize);
    final spec = List<Float64List>.generate(
      frameCount,
      (_) => Float64List(config.bandCount),
      growable: false,
    );
    final bandSums = Float64List(config.bandCount);
    for (var f = 0; f < frameCount; f++) {
      final offset = f * config.frameHop;
      for (var i = 0; i < config.fftSize; i++) {
        real[i] = resampled[offset + i] / 32768.0 * window[i];
        imag[i] = 0;
      }
      fft.transform(real, imag);
      bandSums.fillRange(0, config.bandCount, 0);
      for (var bin = 1; bin <= maxBin; bin++) {
        final band = binBand[bin];
        if (band < 0) continue;
        final p = real[bin] * real[bin] + imag[bin] * imag[bin];
        bandSums[band] += p;
      }
      var mean = 0.0;
      final row = spec[f];
      for (var b = 0; b < config.bandCount; b++) {
        final count = bandBins[b] <= 0 ? 1 : bandBins[b];
        final v = math.log(1e-9 + bandSums[b] / count);
        row[b] = v;
        mean += v;
      }
      mean /= config.bandCount;
      for (var b = 0; b < config.bandCount; b++) {
        row[b] -= mean;
      }
    }

    // 时间方向 [1,2,1]/4 平滑，抑制单帧频谱抖动，提升编码鲁棒性。
    final smooth = List<Float64List>.generate(
      frameCount,
      (_) => Float64List(config.bandCount),
      growable: false,
    );
    for (var f = 0; f < frameCount; f++) {
      final prev = spec[f == 0 ? 0 : f - 1];
      final cur = spec[f];
      final next = spec[f == frameCount - 1 ? f : f + 1];
      final out = smooth[f];
      for (var b = 0; b < config.bandCount; b++) {
        out[b] = (prev[b] + 2 * cur[b] + next[b]) * 0.25;
      }
    }

    final peaks = <_LandmarkPeak>[];
    for (var f = 1; f < frameCount - 1; f++) {
      final cur = smooth[f];
      final prev = smooth[f - 1];
      final next = smooth[f + 1];
      final framePeaks = <_LandmarkPeak>[];
      for (var b = 1; b < config.bandCount - 1; b++) {
        final v = cur[b];
        if (v < config.minPeakStrength) continue;
        if (v <= prev[b] || v < next[b]) continue;
        if (v <= cur[b - 1] || v <= cur[b + 1]) continue;
        framePeaks.add(_LandmarkPeak(f, b, v));
      }
      if (framePeaks.length > config.maxPeaksPerFrame) {
        framePeaks.sort((a, b) => b.strength.compareTo(a.strength));
        framePeaks.removeRange(config.maxPeaksPerFrame, framePeaks.length);
      }
      framePeaks.sort((a, b) => a.band.compareTo(b.band));
      peaks.addAll(framePeaks);
    }

    final hashes = <int>[];
    final anchors = <int>[];
    final hashStride = config.maxDeltaFrames + 1;
    final bandBase = config.bandCount;
    for (var i = 0; i < peaks.length; i++) {
      final p = peaks[i];
      var fanout = 0;
      for (var j = i + 1; j < peaks.length && fanout < config.fanout; j++) {
        final q = peaks[j];
        final dt = q.frame - p.frame;
        if (dt < 1) continue;
        if (dt > config.maxDeltaFrames) break;
        final hash = ((p.band * bandBase + q.band) * hashStride + dt);
        hashes.add(hash);
        anchors.add(p.frame);
        fanout++;
      }
    }
    if (hashes.length < 8) return null;
    return AudioFingerprint(
      version: kXyAudioFingerprintVersion,
      targetSampleRate: config.targetSampleRate,
      frameHop: config.frameHop,
      durationMs: audio.durationMs,
      frameCount: frameCount,
      hashes: List<int>.unmodifiable(hashes),
      anchors: List<int>.unmodifiable(anchors),
    );
  }

  static Int16List _resample(PcmAudio audio, XyAudioFingerprintConfig config) {
    final input = audio.samples;
    final maxOut = config.targetSampleRate * config.maxDurationMs ~/ 1000;
    if (audio.sampleRate == config.targetSampleRate) {
      final n = math.min(input.length, maxOut);
      return Int16List.fromList(input.sublist(0, n));
    }
    var inCount = input.length;
    final maxIn = (inCount * config.targetSampleRate / audio.sampleRate).ceil();
    if (maxIn < inCount) {
      // 只需解码窗口前 maxDuration 对应的输入；先按输出上限裁剪即可。
      inCount = math.min(
        inCount,
        (maxOut * audio.sampleRate / config.targetSampleRate).ceil(),
      );
    }
    final outCount = math.min(
      maxOut,
      (inCount * config.targetSampleRate / audio.sampleRate).floor(),
    );
    final out = Int16List(outCount);
    final step = audio.sampleRate / config.targetSampleRate;
    for (var i = 0; i < outCount; i++) {
      final pos = i * step;
      final idx = pos.floor();
      final idx2 = idx + 1 < inCount ? idx + 1 : inCount - 1;
      if (idx >= inCount) break;
      final frac = pos - idx;
      final v = input[idx] * (1 - frac) + input[idx2] * frac;
      out[i] = v.round().clamp(-32768, 32767);
    }
    return out;
  }
}

class _LandmarkPeak {
  final int frame;
  final int band;
  final double strength;
  const _LandmarkPeak(this.frame, this.band, this.strength);
}

/// 迭代基 2 FFT，仅用于指纹提取内部。
class _FftPlan {
  final int n;
  const _FftPlan(this.n);

  void transform(Float64List re, Float64List im) {
    for (var i = 1, j = 0; i < n; i++) {
      var bit = n >> 1;
      for (; (j & bit) != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final tr = re[i];
        re[i] = re[j];
        re[j] = tr;
        final ti = im[i];
        im[i] = im[j];
        im[j] = ti;
      }
    }
    for (var len = 2; len <= n; len <<= 1) {
      final ang = -2 * math.pi / len;
      final wLenRe = math.cos(ang);
      final wLenIm = math.sin(ang);
      final half = len >> 1;
      for (var i = 0; i < n; i += len) {
        var wRe = 1.0;
        var wIm = 0.0;
        for (var j = 0; j < half; j++) {
          final uRe = re[i + j];
          final uIm = im[i + j];
          final vRe = re[i + j + half] * wRe - im[i + j + half] * wIm;
          final vIm = re[i + j + half] * wIm + im[i + j + half] * wRe;
          re[i + j] = uRe + vRe;
          im[i + j] = uIm + vIm;
          re[i + j + half] = uRe - vRe;
          im[i + j + half] = uIm - vIm;
          final nextRe = wRe * wLenRe - wIm * wLenIm;
          final nextIm = wRe * wLenIm + wIm * wLenRe;
          wRe = nextRe;
          wIm = nextIm;
        }
      }
    }
  }
}

/// 指纹比对参数。初始值用于开发/测试，真实曲库需用标注集校准。
class XyFingerprintMatchPolicy {
  final int maxOffsetFrames;
  final int matchWindowFrames;
  final int minMatchedHashes;
  final double minAlignedRatio;
  final int minOverlapFrames;
  final int maxAnchorsPerHash;

  const XyFingerprintMatchPolicy({
    this.maxOffsetFrames = 64,
    this.matchWindowFrames = 1,
    this.minMatchedHashes = 18,
    this.minAlignedRatio = 0.08,
    this.minOverlapFrames = 80,
    this.maxAnchorsPerHash = 8,
  });
}

/// 声学指纹比对器：基于地标哈希的时间差投票对齐。
class XyAudioFingerprintMatcher {
  final XyFingerprintMatchPolicy policy;

  const XyAudioFingerprintMatcher({
    this.policy = const XyFingerprintMatchPolicy(),
  });

  FingerprintMatchResult match(AudioFingerprint a, AudioFingerprint b) {
    if (a.version != b.version || a.version != kXyAudioFingerprintVersion) {
      return _miss('version_mismatch', 0, 0, 0);
    }
    if (a.targetSampleRate != b.targetSampleRate || a.frameHop != b.frameHop) {
      return _miss('parameter_mismatch', 0, 0, 0);
    }
    if (a.hashes.isEmpty || b.hashes.isEmpty) {
      return _miss('empty_fingerprint', 0, 0, 0);
    }
    final compared = math.min(a.hashes.length, b.hashes.length);
    final anchorsByHash = <int, List<int>>{};
    for (var i = 0; i < a.hashes.length; i++) {
      final list = anchorsByHash.putIfAbsent(a.hashes[i], () => <int>[]);
      if (list.length < policy.maxAnchorsPerHash) list.add(a.anchors[i]);
    }
    final votes = <int, int>{};
    for (var i = 0; i < b.hashes.length; i++) {
      final list = anchorsByHash[b.hashes[i]];
      if (list == null) continue;
      final tb = b.anchors[i];
      for (final ta in list) {
        final delta = tb - ta;
        votes[delta] = (votes[delta] ?? 0) + 1;
      }
    }
    if (votes.isEmpty) {
      return _miss('no_aligned_hash', 0, compared, 0);
    }
    var bestDelta = 0;
    var bestMatched = 0;
    for (final d in votes.keys) {
      var sum = 0;
      for (
        var k = -policy.matchWindowFrames;
        k <= policy.matchWindowFrames;
        k++
      ) {
        sum += votes[d + k] ?? 0;
      }
      if (sum > bestMatched ||
          (sum == bestMatched && d.abs() < bestDelta.abs())) {
        bestMatched = sum;
        bestDelta = d;
      }
    }
    final offsetMs = (bestDelta * a.frameHop * 1000 / a.targetSampleRate)
        .round();
    final overlapFrames = _overlapFrames(a.frameCount, b.frameCount, bestDelta);
    final overlapMs = (overlapFrames * a.frameHop * 1000 / a.targetSampleRate)
        .round();
    final score = (bestMatched / compared).clamp(0.0, 1.0).toDouble();
    if (bestDelta.abs() > policy.maxOffsetFrames) {
      return FingerprintMatchResult(
        matched: false,
        reason: 'offset_out_of_range',
        score: score,
        matchedHashes: bestMatched,
        comparedHashes: compared,
        offsetMs: offsetMs,
        overlapMs: overlapMs,
      );
    }
    if (bestMatched < policy.minMatchedHashes ||
        score < policy.minAlignedRatio) {
      return FingerprintMatchResult(
        matched: false,
        reason: 'low_score',
        score: score,
        matchedHashes: bestMatched,
        comparedHashes: compared,
        offsetMs: offsetMs,
        overlapMs: overlapMs,
      );
    }
    if (overlapFrames < policy.minOverlapFrames) {
      return FingerprintMatchResult(
        matched: false,
        reason: 'insufficient_overlap',
        score: score,
        matchedHashes: bestMatched,
        comparedHashes: compared,
        offsetMs: offsetMs,
        overlapMs: overlapMs,
      );
    }
    return FingerprintMatchResult(
      matched: true,
      reason: 'ok',
      score: score,
      matchedHashes: bestMatched,
      comparedHashes: compared,
      offsetMs: offsetMs,
      overlapMs: overlapMs,
    );
  }

  static int _overlapFrames(int framesA, int framesB, int delta) {
    final start = math.max(0, -delta);
    final end = math.min(framesA, framesB - delta);
    return end > start ? end - start : 0;
  }

  static FingerprintMatchResult _miss(
    String reason,
    int compared,
    int matched,
    int offsetMs,
  ) => FingerprintMatchResult(
    matched: false,
    reason: reason,
    score: 0,
    matchedHashes: matched,
    comparedHashes: compared,
    offsetMs: offsetMs,
    overlapMs: 0,
  );
}
