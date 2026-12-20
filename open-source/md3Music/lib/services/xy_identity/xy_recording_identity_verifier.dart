import 'xy_audio_fingerprint.dart';
import 'xy_identity_models.dart';
import 'xy_fingerprint_provider.dart';
import 'xy_metadata_identity_engine.dart';

/// 方案 B 总入口：元数据证据判定 + 可选声学指纹确认。
///
/// - 没有双侧指纹：直接返回元数据结论（最高只到 probable）。
/// - 指纹匹配：确认同一录音（强证据优先于元数据冲突）。
/// - 指纹不匹配：元数据已确认权威 ID 时视为证据冲突（insufficient）；
///   同作品条目则判为同作品不同录音。
class XyRecordingIdentityVerifier {
  final XyMetadataIdentityEngine engine;
  final XyAudioFingerprintMatcher matcher;

  const XyRecordingIdentityVerifier({
    this.engine = const XyMetadataIdentityEngine(),
    this.matcher = const XyAudioFingerprintMatcher(),
  });

  IdentityDecision verify({
    required SongIdentityInput a,
    required SongIdentityInput b,
    AudioFingerprint? fingerprintA,
    AudioFingerprint? fingerprintB,
  }) {
    final meta = engine.compare(a, b);
    if (fingerprintA == null || fingerprintB == null) return meta;
    final fp = matcher.match(fingerprintA, fingerprintB);
    final evidence = <IdentityEvidence>[...meta.evidence];
    final conflicts = <String>[...meta.conflicts];
    final policy = '${meta.policyVersion}+fp${fingerprintA.version}';

    if (fp.matched) {
      evidence.add(
        IdentityEvidence(
          IdentityEvidenceKind.fingerprintMatch,
          EvidenceStrength.strong,
          'score=${fp.score.toStringAsFixed(3)} matched=${fp.matchedHashes} '
          'offsetMs=${fp.offsetMs}',
        ),
      );
      return IdentityDecision(
        verdict: IdentityVerdict.confirmedSameRecording,
        metadataVerdict: meta.verdict,
        evidence: List<IdentityEvidence>.unmodifiable(evidence),
        conflicts: List<String>.unmodifiable(conflicts),
        policyVersion: policy,
        fingerprint: fp,
      );
    }

    evidence.add(
      IdentityEvidence(
        IdentityEvidenceKind.fingerprintMismatch,
        EvidenceStrength.conflict,
        'reason=${fp.reason} score=${fp.score.toStringAsFixed(3)}',
      ),
    );
    conflicts.add('fingerprint mismatch: ${fp.reason}');

    final IdentityVerdict verdict;
    switch (meta.verdict) {
      case IdentityVerdict.confirmedSameRecording:
        // 权威 ID 与音频证据冲突：不静默取舍，交由上层保留待复核。
        verdict = IdentityVerdict.insufficientEvidence;
      case IdentityVerdict.differentWork:
        verdict = IdentityVerdict.differentWork;
      case IdentityVerdict.sameWorkDifferentVariant:
        verdict = IdentityVerdict.sameWorkDifferentVariant;
      case IdentityVerdict.sameWorkDifferentRecording:
      case IdentityVerdict.probableSameRecording:
        verdict = IdentityVerdict.sameWorkDifferentRecording;
      case IdentityVerdict.insufficientEvidence:
        final workCompatible =
            meta.hasEvidence(IdentityEvidenceKind.titleExact) &&
            !meta.hasEvidence(IdentityEvidenceKind.artistMismatch) &&
            !meta.hasEvidence(IdentityEvidenceKind.versionMismatch);
        verdict = workCompatible
            ? IdentityVerdict.sameWorkDifferentRecording
            : IdentityVerdict.insufficientEvidence;
    }
    return IdentityDecision(
      verdict: verdict,
      metadataVerdict: meta.verdict,
      evidence: List<IdentityEvidence>.unmodifiable(evidence),
      conflicts: List<String>.unmodifiable(conflicts),
      policyVersion: policy,
      fingerprint: fp,
    );
  }

  /// 高层入口：元数据判定需要指纹时，按 URL 解码并比对。
  ///
  /// 仅在元数据结论为疑似/证据不足/时长冲突且两侧 URL 齐全时触发解码；
  /// 版本冲突、作品不同、权威 ID 已确认时默认跳过，避免无谓流量。
  Future<IdentityDecision> verifyWithAudio({
    required SongIdentityInput a,
    required SongIdentityInput b,
    required XyAudioFingerprintProvider provider,
    String? urlA,
    String? urlB,
    Map<String, String> headersA = const <String, String>{},
    Map<String, String> headersB = const <String, String>{},
    int windowMs = 40000,
    AudioFingerprint? fingerprintA,
    AudioFingerprint? fingerprintB,
  }) async {
    final meta = engine.compare(a, b);
    var fa = fingerprintA;
    var fb = fingerprintB;
    final canFetch =
        fa == null &&
        fb == null &&
        urlA != null &&
        urlB != null &&
        urlA.trim().isNotEmpty &&
        urlB.trim().isNotEmpty;
    final shouldFetch =
        meta.verdict == IdentityVerdict.probableSameRecording ||
        meta.verdict == IdentityVerdict.insufficientEvidence ||
        meta.verdict == IdentityVerdict.sameWorkDifferentRecording;
    if (canFetch && shouldFetch) {
      final results = await Future.wait<AudioFingerprint?>([
        provider
            .fingerprintFromUrl(urlA, windowMs: windowMs, headers: headersA)
            .catchError((_) => null),
        provider
            .fingerprintFromUrl(urlB, windowMs: windowMs, headers: headersB)
            .catchError((_) => null),
      ]);
      fa = results[0];
      fb = results[1];
    }
    return verify(a: a, b: b, fingerprintA: fa, fingerprintB: fb);
  }
}
