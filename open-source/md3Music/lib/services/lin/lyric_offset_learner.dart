// [Luolin] F-018 歌词时间轴偏移自学习
// 从用户对某首歌的手动偏移调整中学习，按 Recording 记忆；
// 下次播放同曲（尤其跨源切换后）自动套用，根治歌词漂移。
// 铁律10可逆：独立服务，删除即回退到纯全局偏移。

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../providers/song_match_provider.dart';
import '../../data/models/song.dart';

class LyricOffsetLearner {
  LyricOffsetLearner._();
  static final LyricOffsetLearner instance = LyricOffsetLearner._();

  static const _key = 'luolin_lyric_offset_by_recording';
  static const _maxEntries = 200;
  Map<String, int> _offsets = <String, int>{};
  bool _loaded = false;
  // [Luolin] 当前播放曲的学习偏移镜像（同步读，播放页用）
  final ValueNotifier<int> currentOffset = ValueNotifier<int>(0);

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_key) ?? const [];
      for (final s in raw) {
        final p = s.split(':');
        if (p.length == 2) _offsets[p[0]] = int.tryParse(p[1]) ?? 0;
      }
    } catch (_) {}
    _loaded = true;
  }

  static String _recordingId(Song s) =>
      SongMatchProvider.normalizeForMatch(s.displayName) + '|' +

      SongMatchProvider.normalizeForMatch(s.artist) + '|' +

      s.duration.inSeconds.toString();

  /// 该曲学习到的偏移（ms），无记录返回null。
  Future<int?> offsetFor(Song song) async {
    await _ensureLoaded();
    return _offsets[_recordingId(song)];
  }

  /// 切歌时调用：把当前曲的学习偏移同步到 notifier（0=没学过）。

  Future<void> updateForSong(Song? song) async {

    if (song == null) { currentOffset.value = 0; return; }

    currentOffset.value = await offsetFor(song) ?? 0;

  }


  /// 学习：用户调整了某曲的偏移，记录下来（供下次同曲自动套用）。
  Future<void> learn(Song song, int offsetMs) async {
    await _ensureLoaded();
    _offsets[_recordingId(song)] = offsetMs;
    currentOffset.value = offsetMs; // 立即生效（用户正在听这首）
    if (_offsets.length > _maxEntries) _offsets.remove(_offsets.keys.first);
    await _persist();
    debugPrint('[LyricOffset] 学习 ' + song.displayName + ' → ' + offsetMs.toString() + 'ms');
  }

  /// [Luolin] T-027 自动校准合并。
  /// 语义：**用户手动调整优先**——已学过就不再被自动校准覆盖（用户耳朵比测量准）。
  /// 未学过则写入自动测得值，让「第二次换源」直接不漂。
  Future<bool> mergeFromCalibration(Song song, int deltaMs) async {
    await _ensureLoaded();
    final id = _recordingId(song);
    if (_offsets.containsKey(id)) {
      debugPrint('[LyricOffset] 已有手动值，忽略自动校准 ' + song.displayName);
      return false;
    }
    _offsets[id] = deltaMs;
    currentOffset.value = deltaMs;
    if (_offsets.length > _maxEntries) _offsets.remove(_offsets.keys.first);
    await _persist();
    debugPrint('[LyricOffset] 自动校准 ' + song.displayName + ' → ' + deltaMs.toString() + 'ms');
    return true;
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key,
        _offsets.entries.map((e) => e.key + ':' + e.value.toString()).toList());
    } catch (_) {}
  }
}