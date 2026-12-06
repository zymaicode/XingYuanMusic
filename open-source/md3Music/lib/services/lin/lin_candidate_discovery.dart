// [Luolin] 跨源同曲发现（C方案配套）：播放失败且候选池空时，
// 用歌名+歌手跨各平台search，把同曲同版本结果补进候选池，供自动切源使用。
// 等价于落雪 musicSdk.findMusic，但复用我们现有LinRuntime.search能力。
// 铁律10可逆：独立服务，删除即不影响主链路。

import 'package:flutter/foundation.dart';

import '../../data/models/song.dart';
import '../../data/repositories/candidate_pool.dart';
import 'lin_runtime.dart';

class LinCandidateDiscovery {
  LinCandidateDiscovery._();
  static final LinCandidateDiscovery instance = LinCandidateDiscovery._();

  static const _platforms = ['kg', 'kw', 'tx', 'wy', 'mg'];
  static const _timeout = Duration(seconds: 6);
  // [Luolin] 发现节流的歌 -> 成功发现时间；失败的不记，允许下次重试。
  final Map<String, DateTime> _discovered = <String, DateTime>{};
  static const _rediscoverAfter = Duration(minutes: 10);

  /// 为 [song] 发现同曲同版本候选并加入候选池。返回新增数量。
  /// 只对同Recording同variant的raw构造Song（R-2硬约束）。
  Future<int> discover(Song song) async {
    final last = _discovered[song.id];
    if (last != null && DateTime.now().difference(last) < _rediscoverAfter) return 0;
    final keyword = '${song.displayName} ${song.artist}'.trim();
    if (keyword.isEmpty) return 0;
    var added = 0;
    // [Luolin] 并发搜各平台（总超时6s），避免串行最坏30s让用户久等。
    final results = await Future.wait(
      _platforms.map((p) => LinRuntime.instance
          .search(p, keyword, page: 1, limit: 5)
          .timeout(_timeout).catchError((_) => <String, dynamic>{'ok': false})),
    ).timeout(_timeout + const Duration(seconds: 2), onTimeout: () => const []);
    for (var i = 0; i < results.length; i++) {
      final res = results[i];
      if (res['ok'] != true) continue;
      final platform = _platforms[i];
      final data = res['data'];
      final list = data is Map ? (data['list'] ?? data['songs']) : null;
      if (list is! List) continue;
      for (final raw in list) {
        if (raw is! Map) continue;
        final cand = _toSong(Map<String, dynamic>.from(raw), platform);
        if (cand == null) continue;
        final v = CandidatePool.instance.add(song, cand);
        if (v == CandidateVerdict.silent || v == CandidateVerdict.ask) added++;
      }
    }
    if (added > 0) _discovered[song.id] = DateTime.now(); // 仅成功记录，失败可重试
    debugPrint('[LinDiscover] ${song.id} 发现 $added 个同曲候选');
    return added;
  }

  static Song? _toSong(Map<String, dynamic> raw, String platform) {
    final name = (raw['name'] ?? raw['songname'] ?? '').toString().trim();
    final id = (raw['hash'] ?? raw['songmid'] ?? raw['id'] ?? '').toString();
    if (name.isEmpty || id.isEmpty) return null;
    final interval = raw['_interval'];
    final seconds = interval is num ? interval.toInt() : 0;
    return Song(
      id: id, title: name,
      artist: (raw['singer'] ?? raw['author'] ?? '').toString(),
      album: (raw['albumName'] ?? raw['album'] ?? '').toString(),
      duration: Duration(seconds: seconds),
      isOnline: true,
      artworkUri: raw['img']?.toString(),
      sourceTag: 'lin:$platform:$platform',
      linMusicInfo: Map<String, dynamic>.from(raw),
    );
  }
}