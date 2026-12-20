import 'xy_identity_models.dart';
import 'xy_song_normalizer.dart';

/// 元数据判定阈值。初始值必须用真实样本集校准；调整时同时提升版本号。
class XyMetadataIdentityPolicy {
  final int maxDurationDeltaMs;
  final double maxDurationRatio;
  final int borderlineDurationDeltaMs;
  final double borderlineDurationRatio;
  final String version;

  const XyMetadataIdentityPolicy({
    this.maxDurationDeltaMs = 2000,
    this.maxDurationRatio = 0.02,
    this.borderlineDurationDeltaMs = 4000,
    this.borderlineDurationRatio = 0.04,
    this.version = 'xy-id-meta-v1',
  });
}

class XyMetadataIdentityEngine {
  final XyMetadataIdentityPolicy policy;

  const XyMetadataIdentityEngine({
    this.policy = const XyMetadataIdentityPolicy(),
  });

  IdentityDecision compare(SongIdentityInput a, SongIdentityInput b) {
    final na = XySongNormalizer.normalize(a);
    final nb = XySongNormalizer.normalize(b);
    final evidence = <IdentityEvidence>[];
    final conflicts = <String>[];

    void add(
      IdentityEvidenceKind kind,
      EvidenceStrength strength, [
      String? detail,
    ]) {
      evidence.add(IdentityEvidence(kind, strength, detail));
      if (strength == EvidenceStrength.conflict) {
        conflicts.add(detail ?? kind.name);
      }
    }

    // ── 标题 ────────────────────────────────────────────────
    final titleKnown = na.baseTitle.isNotEmpty && nb.baseTitle.isNotEmpty;
    final titleExact = titleKnown && na.baseTitle == nb.baseTitle;
    if (!titleKnown) {
      add(IdentityEvidenceKind.missingTitle, EvidenceStrength.weak);
    } else if (titleExact) {
      add(IdentityEvidenceKind.titleExact, EvidenceStrength.strong);
    } else {
      add(
        IdentityEvidenceKind.titleMismatch,
        EvidenceStrength.conflict,
        'base title differs',
      );
    }

    // ── 版本标签 ────────────────────────────────────────────
    final versionExact = _sameTagSet(na.versionTags, nb.versionTags);
    final hasUnknownVersion =
        na.hasUnknownVersionQualifier || nb.hasUnknownVersionQualifier;
    if (!versionExact) {
      add(
        IdentityEvidenceKind.versionMismatch,
        EvidenceStrength.conflict,
        'version tags differ: ${na.versionSignature} <> ${nb.versionSignature}',
      );
    } else if (hasUnknownVersion) {
      add(IdentityEvidenceKind.versionUnknown, EvidenceStrength.weak);
    } else {
      add(IdentityEvidenceKind.versionExact, EvidenceStrength.strong);
    }

    // ── 歌手 ────────────────────────────────────────────────
    final artistUnknown = na.artistsUnknown || nb.artistsUnknown;
    var artistExact = false;
    var artistPartial = false;
    var artistMismatch = false;
    if (!artistUnknown) {
      final exact =
          _sameStringSet(na.primaryArtists, nb.primaryArtists) &&
          _sameStringSet(na.artists, nb.artists);
      if (exact) {
        artistExact = true;
        add(IdentityEvidenceKind.artistExact, EvidenceStrength.strong);
      } else {
        final overlap = na.artists.toSet().intersection(nb.artists.toSet());
        if (overlap.isNotEmpty) {
          artistPartial = true;
          add(IdentityEvidenceKind.artistPartial, EvidenceStrength.medium);
        } else {
          artistMismatch = true;
          add(
            IdentityEvidenceKind.artistMismatch,
            EvidenceStrength.conflict,
            'artist sets are disjoint',
          );
        }
      }
    } else {
      add(IdentityEvidenceKind.artistUnknown, EvidenceStrength.weak);
    }

    // ── 时长 ────────────────────────────────────────────────
    final dA = na.durationMs;
    final dB = nb.durationMs;
    var durationWithin = false;
    var durationBorderline = false;
    var durationMismatch = false;
    if (dA == null || dB == null || dA <= 0 || dB <= 0) {
      add(IdentityEvidenceKind.durationUnknown, EvidenceStrength.weak);
    } else {
      final delta = (dA - dB).abs();
      final maxDur = dA > dB ? dA : dB;
      final ratio = maxDur == 0 ? 0.0 : delta / maxDur;
      if (delta <= policy.maxDurationDeltaMs &&
          ratio <= policy.maxDurationRatio) {
        durationWithin = true;
        add(
          IdentityEvidenceKind.durationWithinTolerance,
          EvidenceStrength.medium,
          'delta=${delta}ms ratio=${ratio.toStringAsFixed(4)}',
        );
      } else if (delta <= policy.borderlineDurationDeltaMs &&
          ratio <= policy.borderlineDurationRatio) {
        durationBorderline = true;
        add(
          IdentityEvidenceKind.durationBorderline,
          EvidenceStrength.weak,
          'delta=${delta}ms ratio=${ratio.toStringAsFixed(4)}',
        );
      } else {
        durationMismatch = true;
        add(
          IdentityEvidenceKind.durationMismatch,
          EvidenceStrength.conflict,
          'delta=${delta}ms ratio=${ratio.toStringAsFixed(4)}',
        );
      }
    }

    // ── 权威 ID ─────────────────────────────────────────────
    final isrcA = na.isrc;
    final isrcB = nb.isrc;
    var isrcSame = false;
    var isrcMismatch = false;
    if (isrcA != null && isrcB != null) {
      if (isrcA == isrcB) {
        isrcSame = true;
        add(IdentityEvidenceKind.isrcSame, EvidenceStrength.strong);
      } else {
        isrcMismatch = true;
        add(
          IdentityEvidenceKind.isrcMismatch,
          EvidenceStrength.conflict,
          'ISRC differs',
        );
      }
    }
    final mbA = na.musicbrainzRecordingId;
    final mbB = nb.musicbrainzRecordingId;
    var mbSame = false;
    var mbMismatch = false;
    if (mbA != null && mbB != null) {
      if (mbA == mbB) {
        mbSame = true;
        add(IdentityEvidenceKind.musicBrainzSame, EvidenceStrength.strong);
      } else {
        mbMismatch = true;
        add(
          IdentityEvidenceKind.musicBrainzMismatch,
          EvidenceStrength.conflict,
          'MusicBrainz recording ID differs',
        );
      }
    }

    // ── 结论优先级 ──────────────────────────────────────────
    IdentityVerdict verdict;
    // 权威 Recording ID 是最强证据：即使平台标题/歌手存在别名差异，也先确认同一录音；
    // 版本标签冲突会保留在 conflicts/evidence 中，供上层按 R-2 额外把关。
    if (isrcSame || mbSame) {
      verdict = IdentityVerdict.confirmedSameRecording;
    } else if (!titleKnown) {
      verdict = IdentityVerdict.insufficientEvidence;
    } else if (!titleExact) {
      verdict = IdentityVerdict.differentWork;
    } else if (artistMismatch) {
      verdict = IdentityVerdict.differentWork;
    } else if (!versionExact) {
      verdict = IdentityVerdict.sameWorkDifferentVariant;
    } else if (isrcMismatch || mbMismatch) {
      verdict = IdentityVerdict.sameWorkDifferentRecording;
    } else if (hasUnknownVersion || artistUnknown) {
      verdict = IdentityVerdict.insufficientEvidence;
    } else if (durationMismatch) {
      verdict = IdentityVerdict.sameWorkDifferentRecording;
    } else if (durationBorderline) {
      verdict = IdentityVerdict.insufficientEvidence;
    } else if (durationWithin &&
        (artistExact || artistPartial) &&
        versionExact) {
      verdict = IdentityVerdict.probableSameRecording;
    } else {
      verdict = IdentityVerdict.insufficientEvidence;
    }

    return IdentityDecision(
      verdict: verdict,
      metadataVerdict: verdict,
      evidence: List<IdentityEvidence>.unmodifiable(evidence),
      conflicts: List<String>.unmodifiable(conflicts),
      policyVersion: policy.version,
    );
  }

  static bool _sameTagSet(Set<VersionTag> a, Set<VersionTag> b) {
    if (a.length != b.length) return false;
    return a.containsAll(b);
  }

  static bool _sameStringSet(List<String> a, List<String> b) {
    final sa = a.toSet();
    final sb = b.toSet();
    if (sa.length != sb.length) return false;
    return sa.containsAll(sb);
  }
}
