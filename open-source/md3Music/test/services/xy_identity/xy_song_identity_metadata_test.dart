import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_identity/xy_identity_models.dart';
import 'package:md3music/services/xy_identity/xy_song_normalizer.dart';
import 'package:md3music/services/xy_identity/xy_metadata_identity_engine.dart';

SongIdentityInput _song({
  String title = '晴天',
  String artists = '周杰伦',
  int? durationMs = 124000,
  String? isrc,
  String? mbId,
}) => SongIdentityInput(
  title: title,
  artists: artists,
  durationMs: durationMs,
  isrc: isrc,
  musicbrainzRecordingId: mbId,
);

void main() {
  group('XySongNormalizer', () {
    test('拆出括号里的版本标签，保留基础标题', () {
      final n = XySongNormalizer.normalize(_song(title: ' 晴天（Live） '));
      expect(n.baseTitle, '晴天');
      expect(n.versionTags, contains(VersionTag.live));
    });

    test('Alive 不会误判成 Live', () {
      final n = XySongNormalizer.normalize(_song(title: 'Alive'));
      expect(n.baseTitle, 'alive');
      expect(n.versionTags, isEmpty);
    });

    test('拆分合作歌手并识别未知歌手', () {
      final n = XySongNormalizer.normalize(_song(artists: '周杰伦 / 梁心颐'));
      expect(n.artists, containsAll(<String>['周杰伦', '梁心颐']));
      expect(n.artistsUnknown, isFalse);

      final unknown = XySongNormalizer.normalize(_song(artists: '未知艺术家'));
      expect(unknown.artistsUnknown, isTrue);
    });

    test('识别后缀版本和重制版本', () {
      final a = XySongNormalizer.normalize(_song(title: '晴天 - 伴奏'));
      expect(a.baseTitle, '晴天');
      expect(a.versionTags, contains(VersionTag.instrumental));

      final b = XySongNormalizer.normalize(_song(title: '晴天 (2020 Remaster)'));
      expect(b.baseTitle, '晴天');
      expect(b.versionTags, contains(VersionTag.remaster));
    });

    test('规范化 ISRC 与 MusicBrainz Recording ID', () {
      expect(XySongNormalizer.normalizeIsrc('cn-a01-23-45678'), 'CNA012345678');
      expect(XySongNormalizer.normalizeIsrc('bad'), isNull);
      const id = '123e4567-e89b-12d3-a456-426614174000';
      expect(XySongNormalizer.normalizeMusicBrainzId(id.toUpperCase()), id);
      expect(XySongNormalizer.normalizeMusicBrainzId('not-mbid'), isNull);
    });
  });

  group('XyMetadataIdentityEngine', () {
    const engine = XyMetadataIdentityEngine();

    test('2:04 vs 2:05 同歌手同版本 → 疑似同一录音，需指纹', () {
      final d = engine.compare(
        _song(durationMs: 124000),
        _song(durationMs: 125000),
      );
      expect(d.verdict, IdentityVerdict.probableSameRecording);
      expect(d.requiresFingerprint, isTrue);
      expect(d.hasEvidence(IdentityEvidenceKind.titleExact), isTrue);
      expect(d.hasEvidence(IdentityEvidenceKind.artistExact), isTrue);
      expect(d.hasEvidence(IdentityEvidenceKind.versionExact), isTrue);
      expect(
        d.hasEvidence(IdentityEvidenceKind.durationWithinTolerance),
        isTrue,
      );
    });

    test('原版 vs Live → 同作品不同版本', () {
      final d = engine.compare(_song(), _song(title: '晴天 (Live)'));
      expect(d.verdict, IdentityVerdict.sameWorkDifferentVariant);
      expect(d.hasEvidence(IdentityEvidenceKind.versionMismatch), isTrue);
    });

    test('Remaster 默认视为不同版本', () {
      final d = engine.compare(_song(), _song(title: '晴天 (Remaster)'));
      expect(d.verdict, IdentityVerdict.sameWorkDifferentVariant);
    });

    test('歌手不同 → 不同作品', () {
      final d = engine.compare(_song(), _song(artists: '蔡依林'));
      expect(d.verdict, IdentityVerdict.differentWork);
      expect(d.hasEvidence(IdentityEvidenceKind.artistMismatch), isTrue);
    });

    test('相同 ISRC → 已确认同一录音', () {
      final d = engine.compare(
        _song(isrc: 'CNA012345678'),
        _song(durationMs: 125000, isrc: 'CN-A01-23-45678'),
      );
      expect(d.verdict, IdentityVerdict.confirmedSameRecording);
      expect(d.hasEvidence(IdentityEvidenceKind.isrcSame), isTrue);
    });

    test('不同 ISRC → 同作品不同录音', () {
      final d = engine.compare(
        _song(isrc: 'CNA012345678'),
        _song(isrc: 'CNA012345679'),
      );
      expect(d.verdict, IdentityVerdict.sameWorkDifferentRecording);
      expect(d.hasEvidence(IdentityEvidenceKind.isrcMismatch), isTrue);
    });

    test('相同 MusicBrainz Recording ID → 已确认', () {
      const id = '123e4567-e89b-12d3-a456-426614174000';
      final d = engine.compare(
        _song(mbId: id),
        _song(durationMs: 125000, mbId: id),
      );
      expect(d.verdict, IdentityVerdict.confirmedSameRecording);
    });

    test('缺少歌手或时长 → 证据不足，交由指纹验证', () {
      final noDur = engine.compare(
        _song(durationMs: 124000),
        _song(durationMs: null),
      );
      expect(noDur.verdict, IdentityVerdict.insufficientEvidence);
      expect(noDur.hasEvidence(IdentityEvidenceKind.durationUnknown), isTrue);

      final noArtist = engine.compare(
        _song(artists: '周杰伦'),
        _song(artists: ''),
      );
      expect(noArtist.verdict, IdentityVerdict.insufficientEvidence);
      expect(noArtist.hasEvidence(IdentityEvidenceKind.artistUnknown), isTrue);
    });

    test('时长明显不同 → 同作品不同录音；边缘差 → 证据不足', () {
      final far = engine.compare(
        _song(durationMs: 124000),
        _song(durationMs: 134000),
      );
      expect(far.verdict, IdentityVerdict.sameWorkDifferentRecording);
      expect(far.hasEvidence(IdentityEvidenceKind.durationMismatch), isTrue);

      final edge = engine.compare(
        _song(durationMs: 124000),
        _song(durationMs: 127000),
      );
      expect(edge.verdict, IdentityVerdict.insufficientEvidence);
      expect(edge.hasEvidence(IdentityEvidenceKind.durationBorderline), isTrue);
    });

    test('全角/空格/连接符差异可规范化后匹配', () {
      final d = engine.compare(
        _song(title: '晴 天', artists: '周杰伦'),
        _song(title: '晴天', artists: '周 杰 伦', durationMs: 125000),
      );
      expect(d.verdict, IdentityVerdict.probableSameRecording);
    });

    test('相同 ISRC 优先于别名歌手/标题元数据冲突', () {
      final d = engine.compare(
        _song(title: '晴天', artists: '周杰伦', isrc: 'CNA012345678'),
        _song(
          title: '晴天 (Live)',
          artists: '周杰伦乐队',
          durationMs: 125000,
          isrc: 'CNA012345678',
        ),
      );
      expect(d.verdict, IdentityVerdict.confirmedSameRecording);
      expect(d.hasEvidence(IdentityEvidenceKind.versionMismatch), isTrue);
    });

    test('feat 歌手差异按部分匹配处理，仍可进入疑似', () {
      final d = engine.compare(
        _song(artists: '周杰伦 feat. 费玉清'),
        _song(durationMs: 125000, artists: '周杰伦'),
      );
      expect(d.verdict, IdentityVerdict.probableSameRecording);
      expect(d.hasEvidence(IdentityEvidenceKind.artistPartial), isTrue);
    });

    test('电影主题曲说明不视为版本差异；戏腔版进入未知版本待验证', () {
      final movie = engine.compare(_song(), _song(title: '晴天（电影《不能说的秘密》主题曲）'));
      expect(movie.verdict, IdentityVerdict.probableSameRecording);

      final unknown = engine.compare(_song(), _song(title: '晴天 (戏腔版)'));
      expect(unknown.verdict, IdentityVerdict.insufficientEvidence);
      expect(unknown.hasEvidence(IdentityEvidenceKind.versionUnknown), isTrue);
    });
  });
}
