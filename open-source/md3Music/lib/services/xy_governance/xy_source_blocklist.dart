import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// [XY] 歌曲×源负反馈（黑名单）
///
/// 参考 ll music 的 `lin_source_blocklist.dart`。
///
/// ## 解决什么问题
///
/// 健康度是**按源聚合**的，感知不到「这首歌在这个源上每次都失败」。
///
/// 典型场景：
///
/// ```
/// 某首冷门歌在某源无版权
///   → 每次播放都先试它（健康度看起来没问题）
///   → 每次白等 12~25 秒
///   → 用户觉得「这首歌唱不出来」
/// ```
///
/// ## 与健康度的区别（重要）
///
/// | 维度 | 回答什么 |
/// | --- | --- |
/// | 健康度 | 这个源**整体**行不行 |
/// | 本表 | 这首歌在**这个源**行不行 |
///
/// 二者互不覆盖：某源整体健康度很好，仍可能对个别冷门曲目无解。
///
/// ## 规则
///
/// ```
/// 同一首歌在同一源失败 3 次 → 7 天内优先排除该组合
/// 任意一次成功              → 立即清除（源恢复后不该永久背锅）
/// ```
///
/// ## 兜底
///
/// 黑名单只影响**候选排序/过滤**，不影响其它源。
/// 过期自动失效。
///
/// ## 可逆性
/// 删本文件 + 移除调用 = 回到「无负反馈」原状。
class XySourceBlocklist {
  XySourceBlocklist._();
  static final XySourceBlocklist instance = XySourceBlocklist._();

  static const String _subDir = 'xy_governance';
  static const String _fileName = 'blocklist.json';

  /// 达到多少次失败才屏蔽
  static const int threshold = 3;

  /// 屏蔽时长
  static const Duration blockTtl = Duration(days: 7);

  /// 最大条目数
  static const int maxEntries = 500;

  final Map<String, _BlockEntry> _entries = <String, _BlockEntry>{};
  bool _loaded = false;

  static String _keyOf(String songId, String source) => songId + '|' + source;

  /// 启动时加载。
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final raw = jsonDecode(await f.readAsString());
      if (raw is! Map) return;
      final entriesRaw = raw['entries'];
      if (entriesRaw is Map) {
        for (final e in entriesRaw.entries) {
          final v = e.value;
          if (v is! Map) continue;
          final entry = _BlockEntry.fromJson(Map<String, dynamic>.from(v));
          if (entry != null) _entries[e.key.toString()] = entry;
        }
      }
      debugPrint('[XyBlocklist] 已加载 ' + _entries.length.toString() + ' 条');
    } catch (e) {
      debugPrint('[XyBlocklist] 加载失败: ' + e.toString());
    }
  }

  Future<void> _persist() async {
    try {
      await _trimIfNeeded();
      final f = await _file();
      final dir = f.parent;
      if (!await dir.exists()) await dir.create(recursive: true);
      await f.writeAsString(
        jsonEncode({
          'entries': _entries.map((k, v) => MapEntry(k, v.toJson())),
        }),
      );
    } catch (e) {
      debugPrint('[XyBlocklist] 保存失败: ' + e.toString());
    }
  }

  Future<void> _trimIfNeeded() async {
    if (_entries.length <= maxEntries) return;
    final sorted = _entries.entries.toList()
      ..sort((a, b) => a.value.updatedAt.compareTo(b.value.updatedAt));
    final toRemove = _entries.length - maxEntries;
    for (var i = 0; i < toRemove; i++) {
      _entries.remove(sorted[i].key);
    }
    debugPrint('[XyBlocklist] 已淘汰 ' + toRemove.toString() + ' 条');
  }

  /// 记录一次失败。达到阈值后进入屏蔽期。
  Future<void> recordFailure(
    String songId,
    String source, {
    DateTime? now,
  }) async {
    if (songId.isEmpty) return;
    final t = now ?? DateTime.now();
    final key = _keyOf(songId, source);
    final old = _entries[key];
    final fails = (old?.fails ?? 0) + 1;

    _entries[key] = _BlockEntry(
      songId: songId,
      source: source,
      fails: fails,
      updatedAt: t,
      blockedUntil: fails >= threshold ? t.add(blockTtl) : old?.blockedUntil,
    );

    if (fails >= threshold) {
      debugPrint(
        '[XyBlocklist] ' +
            songId +
            ' @ ' +
            source +
            ' 失败 ' +
            fails.toString() +
            ' 次，已屏蔽',
      );
    }
    unawaited(_persist());
  }

  /// 记录一次成功：立即清除该组合的屏蔽。
  Future<void> recordSuccess(String songId, String source) async {
    if (songId.isEmpty) return;
    final key = _keyOf(songId, source);
    if (_entries.remove(key) != null) {
      debugPrint('[XyBlocklist] ' + songId + ' @ ' + source + ' 成功，已解除');
      unawaited(_persist());
    }
  }

  /// 查询该歌曲被屏蔽的源集合。
  Future<Set<String>> blockedSources(String songId, {DateTime? now}) async {
    if (songId.isEmpty) return const <String>{};
    final t = now ?? DateTime.now();
    final out = <String>{};
    for (final e in _entries.values) {
      if (e.songId != songId) continue;
      final until = e.blockedUntil;
      if (until != null && t.isBefore(until)) {
        out.add(e.source);
      }
    }
    return out;
  }

  /// 清理过期条目。
  Future<int> purgeExpired({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final before = _entries.length;
    _entries.removeWhere((_, e) {
      final until = e.blockedUntil;
      return until != null && !t.isBefore(until);
    });
    final removed = before - _entries.length;
    if (removed > 0) {
      debugPrint('[XyBlocklist] 清理过期 ' + removed.toString() + ' 条');
      unawaited(_persist());
    }
    return removed;
  }

  /// 清空全部（调试用）。
  Future<void> clear() async {
    _entries.clear();
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
      debugPrint('[XyBlocklist] 已清空');
    } catch (_) {}
  }

  /// 当前条目数（调试用）。
  int get count => _entries.length;

  Future<File> _file() async {
    final base = await getApplicationSupportDirectory();
    return File(base.path + '/' + _subDir + '/' + _fileName);
  }
}

class _BlockEntry {
  final String songId;
  final String source;
  final int fails;
  final DateTime updatedAt;
  final DateTime? blockedUntil;

  const _BlockEntry({
    required this.songId,
    required this.source,
    required this.fails,
    required this.updatedAt,
    this.blockedUntil,
  });

  Map<String, dynamic> toJson() => {
    'songId': songId,
    'source': source,
    'fails': fails,
    'updatedAt': updatedAt.toIso8601String(),
    'blockedUntil': blockedUntil?.toIso8601String(),
  };

  static _BlockEntry? fromJson(Map<String, dynamic> j) {
    try {
      return _BlockEntry(
        songId: (j['songId'] ?? '').toString(),
        source: (j['source'] ?? '').toString(),
        fails: (j['fails'] as num?)?.toInt() ?? 0,
        updatedAt:
            DateTime.tryParse((j['updatedAt'] ?? '').toString()) ??
            DateTime.now(),
        blockedUntil: j['blockedUntil'] == null
            ? null
            : DateTime.tryParse(j['blockedUntil'].toString()),
      );
    } catch (_) {
      return null;
    }
  }
}
