import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/kugou_api/lyric_candidate_ranker.dart';

Map<String, dynamic> _c(String id, String song, String singer, int duration) => {
  'id': id,
  'song': song,
  'singer': singer,
  'duration': duration,
};

void main() {
  final candidates = <Map<String, dynamic>>[
    _c('original', '晴天', '周杰伦', 269000),
    _c('live', '晴天 (Live)', '周杰伦', 280000),
    _c('cover', '晴天', '某翻唱', 269000),
    _c('dj', '晴天 (DJ版)', 'DJ小明', 200000),
    _c('instrumental', '晴天 (伴奏)', '周杰伦', 269000),
  ];

  test('picks same-version lyric by title, artist and duration', () {
    expect(
      LyricCandidateRanker.pickBest(candidates, title: '晴天', artist: '周杰伦', durationMs: 269000)?['id'],
      'original',
    );
    expect(
      LyricCandidateRanker.pickBest(candidates, title: '晴天 (Live)', artist: '周杰伦', durationMs: 280000)?['id'],
      'live',
    );
    expect(
      LyricCandidateRanker.pickBest(candidates, title: '晴天 (伴奏)', artist: '周杰伦', durationMs: 269000)?['id'],
      'instrumental',
    );
  });

  test('rejects clearly mismatched version instead of returning drifting lyric', () {
    final onlyOriginal = <Map<String, dynamic>>[
      _c('original', '晴天', '周杰伦', 269000),
    ];
    expect(
      LyricCandidateRanker.pickBest(onlyOriginal, title: '晴天 (Live)', artist: '周杰伦', durationMs: 280000),
      isNull,
    );
    expect(
      LyricCandidateRanker.pickBest(candidates, title: '晴天 (Cover)', artist: '某翻唱', durationMs: 269000)?['id'],
      'cover',
    );
  });

  // [XY] Missing duration must not turn a version mismatch into a match.
  for (final version in ['Live', '伴奏', 'DJ版']) {
    test('rejects original lyrics for $version with missing duration', () {
      expect(
        LyricCandidateRanker.pickBest(
          [_c('original', '样本', '歌手', 0)],
          title: '样本 ($version)',
          artist: '歌手',
        ),
        isNull,
      );
    });
  }
}
