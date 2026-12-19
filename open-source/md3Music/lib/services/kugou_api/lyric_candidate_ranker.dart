/// 酷狗歌词搜索候选与目标歌曲的匹配排序。
///
/// /search/lyric 的 candidates 带 song / singer / duration；旧实现直接取
/// candidates.first，跨版本（原版 / Live / 伴奏 / 翻唱）时会拿到时长不同的
/// 歌词，导致歌词与实际播放进度严重漂移。这里按标题、歌手、时长和版本标签
/// 选最匹配的候选。
class LyricCandidateRanker {
  LyricCandidateRanker._();

  static const Map<String, String> _versionPatterns = <String, String>{
    'live': r'\blive\b|现场|演唱会|音乐会',
    'dj': r'\bdj\b|remix|串烧|舞曲|蹦迪|热歌|dj版',
    'cover': r'\bcover\b|翻唱|翻自',
    'instrumental': r'伴奏|instrumental|消音|karaoke|ktv',
    'piano': r'钢琴|piano|吉他|guitar|纯音乐|翻奏',
    'female': r'女声|女版|女生版|女声版',
    'male': r'男声|男版|男生版|男声版',
    'speed': r'加速|减速|降调|变速|sped\s*up|slowed|慢速|0\.8x|1\.2x|1\.3x',
  };

  static Map<String, dynamic>? pickBest(
    List<Map<String, dynamic>> candidates, {
    required String title,
    String? artist,
    int? durationMs,
  }) {
    if (candidates.isEmpty) return null;
    final expectedTitle = title.trim();
    if (expectedTitle.isEmpty) return candidates.first;
    final expectedTags = _versionTags(expectedTitle);
    Map<String, dynamic>? best;
    var bestScore = -1 << 30;
    for (final candidate in candidates) {
      final song = (candidate['song'] ?? '').toString();
      if (song.trim().isEmpty) continue;
      final score = _score(
        expectedTitle: expectedTitle,
        expectedArtist: (artist ?? '').trim(),
        expectedDurationMs: durationMs,
        expectedTags: expectedTags,
        candidate: candidate,
      );
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    if (best == null) return null;
    // 版本明显不一致且时长差异大：宁可无歌词，也不要拿另一版本的歌词
    // 造成整首歌的进度漂移。
    final candidateSong = (best['song'] ?? '').toString();
    final actualTags = _versionTags(candidateSong);
    final expectedDur = durationMs ?? 0;
    final actualDur = _int(best['duration']);
    final diff = (expectedDur > 0 && actualDur > 0)
        ? (expectedDur - actualDur).abs()
        : -1;
    if (expectedTags.isNotEmpty &&
        expectedTags.intersection(actualTags).isEmpty &&
        (diff < 0 || diff > 4000)) {
      return null;
    }
    if (expectedTags.isEmpty && actualTags.isNotEmpty && diff > 8000) {
      return null;
    }
    return best;
  }

  static int _score({
    required String expectedTitle,
    required String expectedArtist,
    required int? expectedDurationMs,
    required Set<String> expectedTags,
    required Map<String, dynamic> candidate,
  }) {
    final song = (candidate['song'] ?? '').toString();
    final singer = (candidate['singer'] ?? '').toString();
    final qNorm = _normalize(expectedTitle);
    final qBase = _baseNorm(expectedTitle);
    final sNorm = _normalize(song);
    final sBase = _baseNorm(song);
    final aNorm = _normalize(singer);
    final queryNorm = _normalize('$expectedTitle $expectedArtist');
    var score = 0;
    if (sNorm == qNorm) {
      score += 1000;
    } else if (sBase == qBase && qBase.isNotEmpty) {
      score += 850;
    } else if (sNorm == qBase || sBase == qNorm) {
      score += 780;
    } else if (sNorm.contains(qNorm) || qNorm.contains(sNorm)) {
      score += 420;
    } else if (sBase.isNotEmpty &&
        qBase.isNotEmpty &&
        (sBase.contains(qBase) || qBase.contains(sBase))) {
      score += 300;
    }

    final expectedArtistNorm = _normalize(expectedArtist);
    if (expectedArtistNorm.isNotEmpty && aNorm.isNotEmpty) {
      if (aNorm == expectedArtistNorm) {
        score += 500;
      } else if (aNorm.contains(expectedArtistNorm) ||
          expectedArtistNorm.contains(aNorm)) {
        score += 380;
      } else if (queryNorm.contains(aNorm)) {
        score += 250;
      }
    }

    final expectedDur = expectedDurationMs ?? 0;
    final actualDur = _int(candidate['duration']);
    if (expectedDur > 0 && actualDur > 0) {
      final diff = (expectedDur - actualDur).abs();
      if (diff <= 1500) {
        score += 650;
      } else if (diff <= 4000) {
        score += 380;
      } else if (diff <= 10000) {
        score += 100;
      } else if (diff <= 15000) {
        score -= 80;
      } else {
        score -= 250 + (diff ~/ 1000) * 10;
      }
    }

    final actualTags = _versionTags(song);
    for (final _ in expectedTags.difference(actualTags)) {
      score -= 260;
    }
    for (final _ in actualTags.difference(expectedTags)) {
      score -= 180;
    }
    for (final _ in actualTags.intersection(expectedTags)) {
      score += 100;
    }
    final from = (candidate['product_from'] ?? '').toString();
    if (from.contains('官方推荐')) score += 30;
    return score;
  }

  static Set<String> _versionTags(String text) {
    final lower = text.toLowerCase();
    final out = <String>{};
    _versionPatterns.forEach((tag, pattern) {
      if (RegExp(
        pattern,
        caseSensitive: false,
        unicode: true,
      ).hasMatch(lower)) {
        out.add(tag);
      }
    });
    return out;
  }

  static String _baseNorm(String text) {
    var base = text.replaceAll(RegExp(r'[\(（\[【].*?[\)）\]】]'), ' ');
    for (final pattern in _versionPatterns.values) {
      base = base.replaceAll(
        RegExp(pattern, caseSensitive: false, unicode: true),
        ' ',
      );
    }
    return _normalize(base);
  }

  static String _normalize(String value) => value.toLowerCase().replaceAll(
    RegExp(r'[\s\-_()（）\[\]【】&、,，/+.·~!?！？:：]'),
    '',
  );

  static int _int(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }
}
