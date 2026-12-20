import 'xy_identity_models.dart';

// 说明：Dart const 构造函数里不能直接 new RegExp（非常量），因此规则在静态
// 初始化块里构造；外部只通过 XySongNormalizer 的公开方法使用。
class _VersionRule {
  final List<VersionTag> tags;
  final RegExp regex;
  _VersionRule(this.tags, String pattern)
    : regex = RegExp(pattern, caseSensitive: false, unicode: true);
}

class XySongNormalizer {
  XySongNormalizer._();

  static final RegExp _bracketRe = RegExp(
    r'[\(（\[【\{]([^\)）\]】\}]*)[\)）\]】\}]',
  );
  static final RegExp _trailingSepRe = RegExp(r'[\s\-–—·|/]+$');
  static final RegExp _featSplitRe = RegExp(
    r'\b(?:feat|ft|with)\b\.?\s*',
    caseSensitive: false,
    unicode: true,
  );
  static final RegExp _artistSepRe = RegExp(r'\s*(?:/|、|,|，|&|＆|\+|;|；|×)\s*');
  static final RegExp _unknownArtistHint = RegExp(
    r'^(?:未知艺术家|未知歌手|未知|群星|unknown|unknownartist|variousartists|va)$',
    caseSensitive: false,
  );
  static final RegExp _nonVersionQualifier = RegExp(
    r'官方|正式|完整|高清|超清|原版|标准|电影|电视剧|主题曲|插曲|片尾曲|片头曲|原声|预告|花絮|\bmv\b',
    caseSensitive: false,
    unicode: true,
  );
  static final RegExp _unknownVersionHint = RegExp(
    r'版|version|\bmix\b|\bedit\b|remaster|live|cover|伴奏|翻唱|清唱|现场|弹|奏|唱|变速|加速|降调|升调|dj|remix|acoustic|piano|instrumental|karaoke|戏腔|烟嗓|童声',
    caseSensitive: false,
    unicode: true,
  );
  static final RegExp _isrcCleanRe = RegExp(r'[^A-Z0-9]');
  static final RegExp _isrcRe = RegExp(r'^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$');
  static final RegExp _mbidRe = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  );
  static final RegExp _noiseRe = RegExp(r'[\s\p{P}\p{S}]', unicode: true);

  static final List<_VersionRule> _versionRules = <_VersionRule>[
    _VersionRule(
      [VersionTag.remaster],
      r'(?:(?:19|20)\d{2}\s*)?remaster(?:ed)?(?:\s*(?:version|版))?|重制(?:版)?|母带重制(?:版)?',
    ),
    _VersionRule(
      [VersionTag.instrumental],
      r'伴奏(?:版)?|纯音乐|消音(?:版)?|\binstrumental\b(?:版)?|\bkaraoke\b(?:版)?|\bktv\b(?:版)?|\boff\s*vocal\b(?:版)?|去人声',
    ),
    _VersionRule([
      VersionTag.acapella,
    ], r'清唱(?:版)?|\bacapella\b(?:版)?|\ba\s*cappella\b(?:版)?'),
    _VersionRule([
      VersionTag.live,
    ], r'\blive\b(?:版)?|现场(?:版)?|演唱会(?:版)?|音乐会(?:版)?'),
    _VersionRule([VersionTag.cover], r'翻唱(?:版)?|翻自|\bcover\b(?:版)?'),
    _VersionRule([VersionTag.dj], r'\bdj\b(?:版)?|dj版|串烧|舞曲(?:版)?|蹦迪(?:版)?'),
    _VersionRule([VersionTag.remix], r'\bremix\b(?:版)?|混音(?:版)?|重混(?:版)?'),
    _VersionRule([
      VersionTag.speedUp,
    ], r'加速(?:版)?|快放(?:版)?|\bsped\s*up\b(?:版)?'),
    _VersionRule([
      VersionTag.slowed,
    ], r'慢放(?:版)?|慢速(?:版)?|减速(?:版)?|\bslowed\b(?:版)?|\bdaycore\b(?:版)?'),
    _VersionRule([
      VersionTag.pitchShift,
    ], r'降调(?:版)?|升调(?:版)?|变速(?:版)?|变调(?:版)?'),
    _VersionRule([VersionTag.nightcore], r'\bnightcore\b(?:版)?'),
    _VersionRule([VersionTag.reverb], r'\breverb\b(?:版)?|混响(?:版)?'),
    _VersionRule([VersionTag.piano], r'钢琴(?:版)?|\bpiano\b(?:版)?'),
    _VersionRule([VersionTag.acoustic], r'\bacoustic\b(?:版)?|不插电(?:版)?'),
    _VersionRule([VersionTag.guitar], r'吉他(?:版)?|\bguitar\b(?:版)?'),
    _VersionRule([VersionTag.musicBox], r'八音盒(?:版)?|\bmusic\s*box\b(?:版)?'),
    _VersionRule([VersionTag.demo], r'\bdemo\b(?:版)?|小样(?:版)?'),
    _VersionRule([VersionTag.radioEdit], r'\bradio\s*edit\b(?:版)?|电台版|剪辑版'),
    _VersionRule([
      VersionTag.extended,
    ], r'\bextended(?:\s*(?:mix|version))?\b(?:版)?|加长版'),
    _VersionRule([VersionTag.femaleVocal], r'女声(?:版)?|女生版|女版'),
    _VersionRule([VersionTag.maleVocal], r'男声(?:版)?|男生版|男版'),
  ];

  /// 比较用归一化：全角转半角、小写、去标点/符号/空白。
  static String normalizeText(String raw) {
    final buffer = StringBuffer();
    for (final rune in raw.runes) {
      var r = rune;
      if (r == 0x3000) {
        r = 0x20;
      } else if (r >= 0xFF01 && r <= 0xFF5E) {
        r -= 0xFEE0;
      }
      final ch = String.fromCharCode(r);
      if (_noiseRe.hasMatch(ch)) continue;
      buffer.write(ch);
    }
    return buffer.toString().toLowerCase();
  }

  /// 规范化 ISRC；无效返回 null。
  static String? normalizeIsrc(String? raw) {
    if (raw == null) return null;
    final s = raw.trim().toUpperCase().replaceAll(_isrcCleanRe, '');
    if (!_isrcRe.hasMatch(s)) return null;
    return s;
  }

  /// 规范化 MusicBrainz UUID；无效返回 null。
  static String? normalizeMusicBrainzId(String? raw) {
    if (raw == null) return null;
    final s = raw.trim().toLowerCase();
    if (!_mbidRe.hasMatch(s)) return null;
    return s;
  }

  static Set<VersionTag> _matchTags(String text) {
    final out = <VersionTag>{};
    for (final rule in _versionRules) {
      if (rule.regex.hasMatch(text)) out.addAll(rule.tags);
    }
    return out;
  }

  static bool _looksLikeUnknownVersion(String content) {
    final low = content.trim().toLowerCase();
    if (low.isEmpty || _nonVersionQualifier.hasMatch(low)) return false;
    return _unknownVersionHint.hasMatch(low);
  }

  static List<String> _splitArtists(String part) {
    if (part.trim().isEmpty) return const <String>[];
    final out = <String>[];
    for (final token in part.split(_artistSepRe)) {
      final norm = normalizeText(token);
      if (norm.isEmpty) continue;
      if (_unknownArtistHint.hasMatch(norm)) continue;
      out.add(norm);
    }
    return out;
  }

  static NormalizedSongIdentity normalize(SongIdentityInput input) {
    final rawTitle = input.title.trim();
    final tags = <VersionTag>{};
    final unknownQualifiers = <String>[];

    // 1) 括号内：已知版本标签入 tags；未知但像版本的入 unknown；其余说明忽略。
    final bracketMatches = _bracketRe.allMatches(rawTitle).toList();
    for (final m in bracketMatches) {
      final content = (m.group(1) ?? '').trim();
      if (content.isEmpty) continue;
      final matched = _matchTags(content);
      if (matched.isNotEmpty) {
        tags.addAll(matched);
      } else if (_looksLikeUnknownVersion(content)) {
        unknownQualifiers.add(content);
      }
    }
    var working = rawTitle.replaceAll(_bracketRe, ' ').trim();

    // 2) 括号外的尾部版本词：如 "晴天 Live" / "晴天 - 伴奏" / "晴天 2020 Remaster"。
    // 只在去掉后仍保留基础标题时剥离，避免把歌名本身就含版本词（如 "Live"）吃掉。
    for (var round = 0; round < 4; round++) {
      working = working.trimRight();
      var stripped = false;
      for (final rule in _versionRules) {
        final matches = rule.regex.allMatches(working).toList();
        if (matches.isEmpty) continue;
        final m = matches.last;
        if (m.end != working.length) continue;
        final prefix = working
            .substring(0, m.start)
            .replaceAll(_trailingSepRe, '')
            .trimRight();
        if (normalizeText(prefix).isEmpty) continue;
        tags.addAll(rule.tags);
        working = prefix;
        stripped = true;
        break;
      }
      if (!stripped) break;
    }

    var baseNorm = normalizeText(working);
    if (baseNorm.isEmpty) {
      baseNorm = normalizeText(rawTitle);
    }

    // 歌手：feat/ft/with 区分主要歌手与全部歌手，再拆合作分隔符。
    final rawArtists = input.artists.trim();
    final featParts = rawArtists.split(_featSplitRe);
    final primary = _splitArtists(featParts.isEmpty ? '' : featParts.first);
    final all = <String>[];
    for (final part in featParts) {
      all.addAll(_splitArtists(part));
    }
    final allNorm = all.toSet().toList()..sort();
    var primaryNorm = primary.toSet().toList()..sort();
    if (primaryNorm.isEmpty) primaryNorm = List<String>.from(allNorm);

    return NormalizedSongIdentity(
      rawTitle: rawTitle,
      baseTitle: baseNorm,
      versionTags: Set<VersionTag>.unmodifiable(tags),
      unknownVersionQualifiers: List<String>.unmodifiable(unknownQualifiers),
      rawArtists: rawArtists,
      artists: List<String>.unmodifiable(allNorm),
      primaryArtists: List<String>.unmodifiable(primaryNorm),
      artistsUnknown: allNorm.isEmpty,
      durationMs: input.durationMs,
      isrc: normalizeIsrc(input.isrc),
      musicbrainzRecordingId: normalizeMusicBrainzId(
        input.musicbrainzRecordingId,
      ),
    );
  }
}
