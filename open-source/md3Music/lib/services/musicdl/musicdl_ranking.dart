import 'musicdl_models.dart';

/// 云渡多源搜索的本地相关度排序。
///
/// 各源的原始返回顺序只反映该源自己的召回策略；跨源轮询合并后若不重排，
/// 翻唱/伴奏/DJ/Live 会与录音室原版混在一起。这里统一用「标题匹配 +
/// 歌手匹配 + 版本标签 + 时长」打分，并合并同曲同版本的重复结果。
class MusicDlRanker {
  MusicDlRanker._();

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

  static const Map<String, int> _versionPenalty = <String, int>{
    'live': 130,
    'dj': 145,
    'cover': 125,
    'instrumental': 155,
    'piano': 145,
    'female': 55,
    'male': 55,
    'speed': 85,
  };

  /// 对若干源的合并结果做全局排序、去重并截断到 [limit]。
  ///
  /// 与查询完全无关的条目会被丢弃，避免跨源轮询把噪声带到列表顶部。
  static List<MusicDlTrack> rankAndDedupe(
    String query,
    List<MusicDlTrack> tracks, {
    int? limit,
    bool dropUnmatched = false,
  }) {
    if (tracks.isEmpty) return const <MusicDlTrack>[];
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      final seen = <String>{};
      final out = <MusicDlTrack>[];
      for (final track in tracks) {
        if (seen.add(_dedupeKey(track))) out.add(track);
        if (limit != null && out.length >= limit) break;
      }
      return out;
    }
    final scored = <({MusicDlTrack track, int score, int index})>[];
    for (var i = 0; i < tracks.length; i++) {
      final value = _score(trimmed, tracks[i]);
      if (value == null) {
        if (dropUnmatched) continue;
        // 引擎层保留未匹配项以兼容轮询/探测场景；搜索业务层再丢弃。
        scored.add((track: tracks[i], score: -100000, index: i));
        continue;
      }
      scored.add((track: tracks[i], score: value, index: i));
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.index.compareTo(b.index);
    });
    final seen = <String>{};
    final out = <MusicDlTrack>[];
    for (final item in scored) {
      if (!seen.add(_dedupeKey(item.track))) continue;
      out.add(item.track);
      if (limit != null && out.length >= limit) break;
    }
    return out;
  }

  /// 单条结果的相关度分数；与查询无任何标题/歌手匹配时返回 null。
  static int? score(String query, MusicDlTrack track) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return 0;
    return _score(trimmed, track);
  }

  static int? _score(String query, MusicDlTrack track) {
    final titleNorm = _normalize(track.title);
    if (titleNorm.isEmpty) return null;
    final queryNorm = _normalize(query);
    final queryBase = _baseNorm(query);
    final titleBase = _baseNorm(track.title);
    final artistNorm = _normalize(track.artist);
    final tokens = query
        .split(RegExp(r'\s+'))
        .map(_normalize)
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList(growable: false);

    var matched = false;
    var score = 0;

    // 标题：整串匹配 > 去掉括号版本后缀后的原曲名匹配 > 包含关系。
    if (queryNorm.isNotEmpty) {
      if (titleNorm == queryNorm) {
        score += 1000;
        matched = true;
      } else if (titleNorm == queryBase || titleBase == queryNorm) {
        score += 850;
        matched = true;
      } else if (queryBase.isNotEmpty && titleBase == queryBase) {
        score += 800;
        matched = true;
      } else if (titleNorm.startsWith(queryNorm) ||
          (queryBase.isNotEmpty && titleBase.startsWith(queryBase))) {
        score += 650;
        matched = true;
      } else if (titleNorm.contains(queryNorm)) {
        score += 450;
        matched = true;
      } else if (queryNorm.contains(titleNorm)) {
        score += 350;
        matched = true;
      } else if (titleBase.isNotEmpty && queryNorm.contains(titleBase)) {
        score += 300;
        matched = true;
      }
    }

    // 查询分词：标题出现词 + 歌手命中整段查询，是原唱优先的关键。
    for (final token in tokens) {
      if (titleNorm.contains(token)) {
        score += 150;
        matched = true;
      }
      if (artistNorm.isNotEmpty && artistNorm.contains(token)) {
        score += 120;
        matched = true;
      }
    }
    if (artistNorm.isNotEmpty &&
        (queryNorm.contains(artistNorm) || artistNorm.contains(queryNorm))) {
      score += 500;
      matched = true;
    } else if (artistNorm.isNotEmpty &&
        tokens.any((token) => artistNorm.contains(token))) {
      score += 250;
    }

    if (!matched) return null;

    // 版本标签：用户搜了 Live/DJ/伴奏时优先对应版本；没搜时原版优先。
    final expected = _versionTags(query);
    final actual = _versionTags(track.title);
    for (final tag in actual.difference(expected)) {
      score -= _versionPenalty[tag] ?? 100;
    }
    for (final _ in expected.difference(actual)) {
      score -= 120;
    }
    for (final _ in actual.intersection(expected)) {
      score += 80;
    }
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

  static String _dedupeKey(MusicDlTrack track) {
    // 同标题 + 同歌手即同一条目（跨源的同一原曲合并）；Live/伴奏/DJ 等版本
    // 保留标题里的版本后缀，不会与录音室原版合并。
    return '${_normalize(track.title)}|${_normalize(track.artist)}';
  }
}
