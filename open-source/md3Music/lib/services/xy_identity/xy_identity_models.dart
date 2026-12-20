import 'dart:typed_data';

/// 曲目同一性验证的结论。
///
/// 设计原则：元数据只能得到 "probable"；"confirmed" 需要权威 ID 或音频指纹。
enum IdentityVerdict {
  confirmedSameRecording,
  probableSameRecording,
  sameWorkDifferentVariant,
  sameWorkDifferentRecording,
  differentWork,
  insufficientEvidence,
}

extension IdentityVerdictX on IdentityVerdict {
  String get code => name;

  bool get isSameRecording =>
      this == IdentityVerdict.confirmedSameRecording ||
      this == IdentityVerdict.probableSameRecording;
}

/// 版本类别。任何类别不一致都按不同版本处理（R-2）。
enum VersionTag {
  live,
  instrumental,
  acapella,
  cover,
  remix,
  dj,
  speedUp,
  slowed,
  pitchShift,
  nightcore,
  reverb,
  piano,
  acoustic,
  demo,
  radioEdit,
  extended,
  remaster,
  femaleVocal,
  maleVocal,
  guitar,
  musicBox,
}

/// 判定证据种类。供诊断与测试使用，不把原始标题/歌手写入日志。
enum IdentityEvidenceKind {
  titleExact,
  titleMismatch,
  missingTitle,
  artistExact,
  artistPartial,
  artistUnknown,
  artistMismatch,
  versionExact,
  versionMismatch,
  versionUnknown,
  durationWithinTolerance,
  durationBorderline,
  durationMismatch,
  durationUnknown,
  isrcSame,
  isrcMismatch,
  musicBrainzSame,
  musicBrainzMismatch,
  fingerprintMatch,
  fingerprintMismatch,
}

enum EvidenceStrength { strong, medium, weak, conflict }

class IdentityEvidence {
  final IdentityEvidenceKind kind;
  final EvidenceStrength strength;
  final String? detail;

  const IdentityEvidence(this.kind, this.strength, [this.detail]);

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.name,
    'strength': strength.name,
    if (detail != null) 'detail': detail,
  };
}

/// 待判定曲目输入；纯数据，不依赖 Song / MusicDlTrack。
class SongIdentityInput {
  final String title;
  final String artists;
  final int? durationMs;

  /// 国际标准录音代码；标识录音版本，不是词曲作品。
  final String? isrc;

  /// MusicBrainz Recording MBID。
  final String? musicbrainzRecordingId;

  /// 诊断/缓存归属，可选；不参与身份判定。
  final String? sourceTag;
  final String? sourceTrackId;

  const SongIdentityInput({
    required this.title,
    required this.artists,
    this.durationMs,
    this.isrc,
    this.musicbrainzRecordingId,
    this.sourceTag,
    this.sourceTrackId,
  });
}

/// 规范化后的曲目信息。
class NormalizedSongIdentity {
  final String rawTitle;

  /// 归一化后的基础歌名（去掉版本标签/括号说明、标点、空白）。
  final String baseTitle;

  final Set<VersionTag> versionTags;

  /// 形似版本但词表未覆盖的括号内容，例如 "戏腔版"。
  final List<String> unknownVersionQualifiers;

  final String rawArtists;

  /// 全部歌手（含合作/feat），已规范化、去重、排序。
  final List<String> artists;

  /// 主要歌手（feat/ft/with 之前的部分；无法区分时等于 artists）。
  final List<String> primaryArtists;

  final bool artistsUnknown;
  final int? durationMs;
  final String? isrc;
  final String? musicbrainzRecordingId;

  const NormalizedSongIdentity({
    required this.rawTitle,
    required this.baseTitle,
    required this.versionTags,
    required this.unknownVersionQualifiers,
    required this.rawArtists,
    required this.artists,
    required this.primaryArtists,
    required this.artistsUnknown,
    required this.durationMs,
    required this.isrc,
    required this.musicbrainzRecordingId,
  });

  bool get hasUnknownVersionQualifier => unknownVersionQualifiers.isNotEmpty;

  String get versionSignature {
    final tags = versionTags.map((tag) => tag.name).toList()..sort();
    return tags.join(',');
  }
}

/// 播放器/解码器提供的单声道 16-bit PCM。
class PcmAudio {
  final int sampleRate;
  final Int16List samples;

  const PcmAudio({required this.sampleRate, required this.samples});

  factory PcmAudio.fromInt16Le(Uint8List bytes, {required int sampleRate}) {
    final n = bytes.lengthInBytes ~/ 2;
    final data = ByteData.sublistView(bytes);
    final out = Int16List(n);
    for (var i = 0; i < n; i++) {
      out[i] = data.getInt16(i * 2, Endian.little);
    }
    return PcmAudio(sampleRate: sampleRate, samples: out);
  }

  int get durationMs =>
      sampleRate <= 0 ? 0 : (samples.length * 1000 / sampleRate).round();
}

/// 紧凑声学指纹：时频带峰值地标哈希 + 锚点帧。
///
/// 只保存哈希与时间锚点，不保存音频；version 变化时旧指纹必须重算。
class AudioFingerprint {
  final int version;
  final int targetSampleRate;
  final int frameHop;
  final int durationMs;
  final int frameCount;
  final List<int> hashes;
  final List<int> anchors;

  const AudioFingerprint({
    required this.version,
    required this.targetSampleRate,
    required this.frameHop,
    required this.durationMs,
    required this.frameCount,
    required this.hashes,
    required this.anchors,
  });

  Map<String, Object?> toJson() => <String, Object?>{
    'version': version,
    'targetSampleRate': targetSampleRate,
    'frameHop': frameHop,
    'durationMs': durationMs,
    'frameCount': frameCount,
    'hashes': hashes,
    'anchors': anchors,
  };

  static AudioFingerprint? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final version = json['version'];
    final sr = json['targetSampleRate'];
    final hop = json['frameHop'];
    final dur = json['durationMs'];
    final frames = json['frameCount'];
    final rawHashes = json['hashes'];
    final rawAnchors = json['anchors'];
    if (version is! int ||
        sr is! int ||
        hop is! int ||
        dur is! int ||
        frames is! int ||
        rawHashes is! List ||
        rawAnchors is! List ||
        rawHashes.length != rawAnchors.length ||
        rawHashes.isEmpty) {
      return null;
    }
    final hashes = <int>[];
    final anchors = <int>[];
    for (var i = 0; i < rawHashes.length; i++) {
      final h = rawHashes[i];
      final a = rawAnchors[i];
      if (h is! int || a is! int) return null;
      hashes.add(h);
      anchors.add(a);
    }
    return AudioFingerprint(
      version: version,
      targetSampleRate: sr,
      frameHop: hop,
      durationMs: dur,
      frameCount: frames,
      hashes: hashes,
      anchors: anchors,
    );
  }
}

class FingerprintMatchResult {
  final bool matched;
  final String reason;
  final double score;
  final int matchedHashes;
  final int comparedHashes;
  final int offsetMs;
  final int overlapMs;

  const FingerprintMatchResult({
    required this.matched,
    required this.reason,
    required this.score,
    required this.matchedHashes,
    required this.comparedHashes,
    required this.offsetMs,
    required this.overlapMs,
  });

  Map<String, Object?> toJson() => <String, Object?>{
    'matched': matched,
    'reason': reason,
    'score': score,
    'matchedHashes': matchedHashes,
    'comparedHashes': comparedHashes,
    'offsetMs': offsetMs,
    'overlapMs': overlapMs,
  };
}

/// 一次同一性判定的完整结果。
class IdentityDecision {
  final IdentityVerdict verdict;
  final IdentityVerdict metadataVerdict;
  final List<IdentityEvidence> evidence;
  final List<String> conflicts;
  final String policyVersion;
  final FingerprintMatchResult? fingerprint;

  const IdentityDecision({
    required this.verdict,
    required this.metadataVerdict,
    required this.evidence,
    required this.conflicts,
    required this.policyVersion,
    this.fingerprint,
  });

  bool hasEvidence(IdentityEvidenceKind kind) =>
      evidence.any((e) => e.kind == kind);

  /// 元数据阶段判为疑似、或证据不足时，需要指纹才能继续确认。
  bool get requiresFingerprint =>
      verdict == IdentityVerdict.probableSameRecording ||
      verdict == IdentityVerdict.insufficientEvidence;

  Map<String, Object?> toJson() => <String, Object?>{
    'verdict': verdict.name,
    'metadataVerdict': metadataVerdict.name,
    'policyVersion': policyVersion,
    'evidence': evidence.map((e) => e.toJson()).toList(growable: false),
    'conflicts': conflicts,
    if (fingerprint != null) 'fingerprint': fingerprint!.toJson(),
  };
}
