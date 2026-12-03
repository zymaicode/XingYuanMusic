import 'package:flutter/foundation.dart';

/// [XY] 歌曲候选池
///
/// ## 解决的问题
///
/// 同一首歌在多个源、多个平台都有版本。用户搜索时不应该看到 6 条重复结果，
/// 而应该看到 **1 条**，背后保留所有候选用于失败降级。
///
/// ## 同曲判定（不猜，只比）
///
/// 两首歌判为同曲，必须同时满足：
///   1. 歌名归一化后完全相同（去括号后缀、去空格、小写）
///   2. 歌手有交集（任一歌手名匹配）
///   3. 时长差 <= 2 秒（如果两边都有时长）
///
/// **不满足就不合并** —— 宁可多一条，不可错并（红线 R-2）。
class XyCandidatePool {
  /// 一个候选：某源某平台上的某首歌
  final List<XyCandidate> candidates = <XyCandidate>[];

  /// 加入一个候选。
  void add(XyCandidate c) => candidates.add(c);

  /// 按同曲规则把候选合并成「歌曲组」，每组代表用户看到的一条结果。
  List<XySongGroup> group() {
    final groups = <XySongGroup>[];
    for (final c in candidates) {
      var merged = false;
      for (final g in groups) {
        if (g.accepts(c)) {
          g.add(c);
          merged = true;
          break;
        }
      }
      if (!merged) {
        groups.add(XySongGroup()..add(c));
      }
    }
    return groups;
  }

  /// 清空。
  void clear() => candidates.clear();
}

/// 单个候选。
class XyCandidate {
  final String source;
  final String platform;
  final String name;
  final String singer;
  final int? durationSec;
  final Map<String, dynamic> raw;

  const XyCandidate({
    required this.source,
    required this.platform,
    required this.name,
    required this.singer,
    this.durationSec,
    required this.raw,
  });

  /// 从落雪搜索结果的单条构建。
  factory XyCandidate.fromSearch({
    required String source,
    required String platform,
    required Map<dynamic, dynamic> song,
  }) {
    final dur = song['_interval'] ?? song['interval'];
    int? sec;
    if (dur is num) {
      sec = dur.toInt();
    } else if (dur is String) {
      // '04:29' 格式
      final p = dur.split(':');
      if (p.length == 2) {
        sec = (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0);
      }
    }
    return XyCandidate(
      source: source,
      platform: platform,
      name: (song['name'] ?? '').toString(),
      singer: (song['singer'] ?? '').toString(),
      durationSec: sec,
      raw: Map<String, dynamic>.from(song),
    );
  }

  /// 归一化歌名：去括号内容、去空格、小写。
  String get normalizedName {
    var s = name.toLowerCase().trim();
    // 去掉 （xxx） (xxx) 【xxx】 [xxx]
    s = s.replaceAll(RegExp(r'[（(\[【].*?[)）\]】]'), '');
    s = s.replaceAll(RegExp(r'\s+'), '');
    return s;
  }

  /// 歌手名集合（按 / 、 & , 分隔）。
  Set<String> get singerSet {
    return singer
        .split(RegExp(r'[/、&,，]'))
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();
  }
}

/// 一组同曲候选（用户看到的一条结果）。
class XySongGroup {
  final List<XyCandidate> members = <XyCandidate>[];

  void add(XyCandidate c) => members.add(c);

  /// 是否接受新候选进组（同曲判定）。
  bool accepts(XyCandidate c) {
    if (members.isEmpty) return true;
    final ref = members.first;

    // 1. 歌名必须完全相同（归一化后）
    if (ref.normalizedName != c.normalizedName) return false;

    // 2. 歌手必须有交集
    final inter = ref.singerSet.intersection(c.singerSet);
    if (inter.isEmpty) return false;

    // 3. 时长差 <= 2 秒（都有时长时才检查）
    final d1 = ref.durationSec;
    final d2 = c.durationSec;
    if (d1 != null && d2 != null && (d1 - d2).abs() > 2) return false;

    return true;
  }

  /// 代表这首组的展示信息（取第一个成员）。
  XyCandidate get primary => members.first;

  String get title => primary.name;
  String get artist => primary.singer;
  int? get durationSec => primary.durationSec;

  /// 候选数量。
  int get candidateCount => members.length;

  /// 覆盖的源列表。
  List<String> get sources => members.map((e) => e.source).toSet().toList();

  /// 按健康分排序候选（供播放时依次尝试）。
  ///
  /// [scorer] 返回 0.0~1.0 的健康分，由 XyHealthMatrix 提供。
  List<XyCandidate> ranked(double Function(XyCandidate) scorer) {
    final list = List<XyCandidate>.from(members);
    list.sort((a, b) => scorer(b).compareTo(scorer(a)));
    return list;
  }
}
