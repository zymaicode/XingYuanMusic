// [Luolin] 候选池（T-011 / TRD §7.1）—— 挂在 Recording 上的跨平台副本集合
//
// 三层身份 Work→Recording→Source copy；候选池挂 Recording，同一 Recording 的
// 多平台副本才进池。原曲/Live/翻唱/伴奏各自独立池，互不替换（R-2）。
// L1 身份 = 规范化标题 + 规范化歌手 + 时长档（秒取整）；variant 标记版本关键词。
// 评分对齐 TRD §7.1：标题+40 歌手+25 时长≤3s+20 专辑+10 不降质+5；≥80 静默/60~79 询问。
// 铁律 10（可逆）：独立内存池（可重建、不同步，TRD §6），删除即回到原状。

import 'package:flutter/foundation.dart';

import '../models/song.dart';
import '../../providers/song_match_provider.dart';

class CandidateEntry {
  final Song song;
  final int score;
  final DateTime addedAt;
  const CandidateEntry(this.song, this.score, this.addedAt);
}

enum CandidateVerdict { silent, ask, reject }

/// 候选池只读快照（供治理面板展示，不暴露可写内部结构）。
class CandidatePoolSnapshot {
  final int recordingCount;
  final int entryCount;
  final List<RecordingSummary> recordings;
  const CandidatePoolSnapshot(this.recordingCount, this.entryCount, this.recordings);
}

class RecordingSummary {
  final String recordingId;
  final String title;
  final String artist;
  final int copies;
  final int bestScore;
  final List<String> platforms;
  final DateTime newestAt;
  const RecordingSummary({required this.recordingId, required this.title,
    required this.artist, required this.copies, required this.bestScore,
    required this.platforms, required this.newestAt});
}

class CandidatePool {
  CandidatePool._();
  static final CandidatePool instance = CandidatePool._();

  /// [XY] v0.2.4：候选池变更通知。
  /// 音源页/治理页的「候选副本」和逐歌候选列表监听它，避免页面停在旧快照。
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  // key = L1 身份（recordingId）；value = 该 Recording 的候选副本
  final Map<String, List<CandidateEntry>> _pool = <String, List<CandidateEntry>>{};

  // [Luolin] 工程加固：候选池无上限会随搜索无限涨（TRD §19 数据生命周期）。
  static const _entryTtl = Duration(hours: 24);   // 候选直链会过期，24h 后失效
  static const _maxPerRecording = 12;              // 每个 Recording 最多 12 个副本
  static const _maxRecordings = 500;               // 全池最多 500 个 Recording

  /// 清理过期/超限条目。add() 时自动调用，也可由调用方定期调用。
  int prune() {
    final now = DateTime.now();
    var removed = 0;
    final expired = <String>[];
    for (final entry in _pool.entries) {
      final kept = entry.value.where((c) => now.difference(c.addedAt) < _entryTtl).toList();
      removed += entry.value.length - kept.length;
      if (kept.length > _maxPerRecording) {
        kept.sort((a, b) => b.score.compareTo(a.score));
        removed += kept.length - _maxPerRecording;
        _pool[entry.key] = kept.sublist(0, _maxPerRecording);
      } else if (kept.isEmpty) {
        expired.add(entry.key);
      } else {
        _pool[entry.key] = kept;
      }
    }
    for (final k in expired) _pool.remove(k);
    // 全池超限：按最后加入时间淘汰最旧的 Recording
    if (_pool.length > _maxRecordings) {
      final oldest = _pool.entries.toList()
        ..sort((a, b) => (a.value.isEmpty ? 0 : a.value.first.addedAt.millisecondsSinceEpoch)
            .compareTo(b.value.isEmpty ? 0 : b.value.first.addedAt.millisecondsSinceEpoch));
      for (final e in oldest.take(_pool.length - _maxRecordings)) { _pool.remove(e.key); removed++; }
    }
    if (removed > 0) revision.value++;
    return removed;
  }

  /// L1 身份键：规范化标题|规范化歌手|时长秒。时长>8s 差异会否决（TRD 7.1）。
  static String recordingId(Song s) {
    final t = SongMatchProvider.normalizeForMatch(s.displayName);
    final a = SongMatchProvider.normalizeForMatch(s.artist);
    return '$t|$a|${s.duration.inSeconds}';
  }

  /// variant 标记：标题含 Live/伴奏/翻唱/Remix/加速 等版本词 → 返回该词；否则 ''。
  /// 非对称容错：宁可判成不同实体（variant 不同），绝不误判同一实体（R-2）。
  static String variantOf(Song s) {
    final t = s.displayName.toLowerCase();
    for (final v in const ['live','伴奏','翻唱','remix','加速','dj','cover','现场']) {
      if (t.contains(v)) return v;
    }
    return '';
  }

  /// 两个 Song 是否同一 Recording（同 L1 身份 + 同 variant）。
  static bool sameRecording(Song a, Song b) =>
      recordingId(a) == recordingId(b) && variantOf(a) == variantOf(b);

  /// TRD §7.1 置信度评分。
  static int score(Song base, Song cand) {
    var s = 0;
    final bt = SongMatchProvider.normalizeForMatch(base.displayName);
    final ct = SongMatchProvider.normalizeForMatch(cand.displayName);
    if (bt == ct) s += 40;
    final ba = SongMatchProvider.normalizeForMatch(base.artist);
    final ca = SongMatchProvider.normalizeForMatch(cand.artist);
    if (ba.isNotEmpty && ca.isNotEmpty && (ba.contains(ca) || ca.contains(ba))) s += 25;
    final diff = (base.duration.inSeconds - cand.duration.inSeconds).abs();
    if (diff <= 3) s += 20;
    else if (diff <= 8) s += 8;
    else return 0; // >8s 否决
    if (base.album.isNotEmpty && base.album == cand.album) s += 10;
    // 不降质：候选有 quality 且不低于 base 的粗略档位（数字越大越好）
    if (_qualityRank(cand.quality) >= _qualityRank(base.quality)) s += 5;
    return s;
  }

  static int _qualityRank(String? q) {
    switch (q) {
      case 'flac24bit': case 'flac': case '无损音质': return 4;
      case '320k': case '高音质': return 3;
      case '128k': case '标准音质': return 2;
      default: return 1;
    }
  }

  /// 加入候选：只接受与 base 同 Recording（同身份+同 variant）的副本。
  CandidateVerdict add(Song base, Song cand, {bool l3Bound = false}) {
    // 池增长到一定规模才 prune（避免每次搜索 O(n) 扫描）：每个新 Recording 触发一次。
    if (_pool.length >= _maxRecordings || _pool[recordingId(base)]?.length == _maxPerRecording) prune();
    if (!sameRecording(base, cand)) return CandidateVerdict.reject; // R-2 硬约束
    if (l3Bound) return CandidateVerdict.silent; // L3 用户绑定直接命中
    final sc = score(base, cand);
    if (sc < 60) return CandidateVerdict.reject;
    final key = recordingId(base);
    final list = _pool.putIfAbsent(key, () => <CandidateEntry>[]);
    // 同 sourceTag 去重（同音质同来源的重复副本）
    if (list.any((e) => e.song.sourceTag == cand.sourceTag && e.song.id == cand.id)) {
      return sc >= 80 ? CandidateVerdict.silent : CandidateVerdict.ask;
    }
    list.add(CandidateEntry(cand, sc, DateTime.now()));
    list.sort((a, b) => b.score.compareTo(a.score));
    revision.value++;
    return sc >= 80 ? CandidateVerdict.silent : CandidateVerdict.ask;
  }

  List<CandidateEntry> candidatesOf(Song song) =>
      List.unmodifiable(_pool[recordingId(song)] ?? const <CandidateEntry>[]);

  /// 最佳可用候选（按评分降序取第一个）。
  Song? bestOf(Song song) {
    final c = candidatesOf(song);
    return c.isEmpty ? null : c.first.song;
  }

  void clear() {
    _pool.clear();
    revision.value++;
  }
  int get size => _pool.length;

  /// [Luolin] F-027 候选池全量只读快照（按最新加入时间降序）。
  /// [Luolin] 逐歌候选详情：按 recordingId 返回该歌曲的全部候选副本（含评分/来源）。
  List<CandidateEntry> candidatesOfRecording(String recordingId) {
    final list = _pool[recordingId];
    if (list == null) return const [];
    final out = List<CandidateEntry>.from(list);
    out.sort((a, b) => b.score.compareTo(a.score));
    return out;
  }
  CandidatePoolSnapshot snapshot() {
    final summaries = <RecordingSummary>[];
    var entryCount = 0;
    for (final e in _pool.entries) {
      final list = e.value;
      if (list.isEmpty) continue;
      entryCount += list.length;
      final best = list.reduce((a, b) => a.score >= b.score ? a : b);
      final newest = list.reduce((a, b) => a.addedAt.isAfter(b.addedAt) ? a : b);
      final platforms = <String>{};
      for (final c in list) {
        final tag = c.song.sourceTag;
        platforms.add(_platformLabel(tag));
      }
      summaries.add(RecordingSummary(
        recordingId: e.key, title: best.song.title, artist: best.song.artist,
        copies: list.length, bestScore: best.score,
        platforms: platforms.toList()..sort(), newestAt: newest.addedAt,
      ));
    }
    summaries.sort((a, b) => b.newestAt.compareTo(a.newestAt));
    return CandidatePoolSnapshot(_pool.length, entryCount, summaries);
  }

  static String _platformLabel(String? tag) {
    if (tag == null) return '酷狗';
    final seg = tag.split(':');
    return seg.length > 1 ? seg[1] : '落雪';
  }
}