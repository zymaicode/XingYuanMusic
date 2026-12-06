import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../kugou_api/kugou_models.dart';

/// [XY] 搜索结果磁盘缓存
///
/// ## 为什么需要（内存缓存不够）
///
/// md3Music 已有 `_searchCache`（内存 Map，TTL 5 分钟），但它：
///
/// | 局限 | 影响 |
/// | --- | --- |
/// | 仅内存 | App 重启后全部失效 |
/// | TTL 5 分钟 | 用户隔天搜同一词，仍要等 5.8s |
/// | 无容量上限 | 关键词多了会累积占内存 |
///
/// 磁盘缓存解决这三个问题。
///
/// ## 与内存缓存的关系
///
/// 两层缓存，各司其职：
///
/// ```
/// 搜索请求
///   ↓
/// 内存缓存（5 分钟）  ← 最快，同一次会话内
///   ↓ 未命中
/// 磁盘缓存（7 天）    ← 跨会话，二次搜索秒出
///   ↓ 未命中
/// 网络搜索（5.8s）
/// ```
///
/// 内存缓存由 md3Music 原有逻辑处理，本类只负责磁盘层。
///
/// ## 容量控制
///
/// - 最多 200 个关键词
/// - 超出时按最久未使用（LRU）淘汰
/// - TTL 7 天（曲库变化慢，可以长一些）
///
/// ## 位置
///
/// `<AppSupport>/xy_search_cache/<hash>.json`
///
/// ## 可逆性
/// 删除本文件 + 移除调用点 = 回到纯内存缓存。
class XySearchCache {
  XySearchCache._();
  static final XySearchCache instance = XySearchCache._();

  static const String _subDir = 'xy_search_cache';
  static const Duration _ttl = Duration(days: 7);
  static const int _maxEntries = 200;

  final Map<String, _CacheEntry> _mem = <String, _CacheEntry>{};
  bool _loaded = false;

  /// 读缓存。返回 null 表示未命中或已过期。
  Future<List<KugouSongDetail>?> get(String keywords, String type) async {
    final key = _key(keywords, type);

    // 1. 内存层
    final hit = _mem[key];
    if (hit != null) {
      if (hit.isExpired) {
        _mem.remove(key);
      } else {
        hit.touch();
        return hit.songs;
      }
    }

    // 2. 磁盘层
    try {
      final f = await _fileFor(key);
      if (!await f.exists()) return null;

      final raw = jsonDecode(await f.readAsString());
      if (raw is! Map) return null;

      final ts = DateTime.tryParse((raw['ts'] ?? '').toString());
      if (ts == null) return null;
      if (DateTime.now().difference(ts) > _ttl) {
        await f.delete();
        return null;
      }

      final list = raw['songs'];
      if (list is! List) return null;

      final songs = <KugouSongDetail>[];
      for (final s in list) {
        if (s is! Map) continue;
        final d = _decodeSong(Map<String, dynamic>.from(s));
        if (d != null) songs.add(d);
      }
      if (songs.isEmpty) return null;

      _mem[key] = _CacheEntry(songs: songs, timestamp: ts);
      debugPrint('[XySearchCache] 磁盘命中: ' + keywords);
      return songs;
    } catch (e) {
      debugPrint('[XySearchCache] 读取失败: ' + e.toString());
    }
    return null;
  }

  /// 写缓存（异步、不阻塞）。
  Future<void> put(
    String keywords,
    String type,
    List<KugouSongDetail> songs,
  ) async {
    if (songs.isEmpty) return;
    final key = _key(keywords, type);
    final now = DateTime.now();
    _mem[key] = _CacheEntry(songs: songs, timestamp: now);

    try {
      await _ensureLoaded();
      await _evictIfNeeded();

      final f = await _fileFor(key);
      final dir = f.parent;
      if (!await dir.exists()) await dir.create(recursive: true);

      await f.writeAsString(
        jsonEncode({
          'kw': keywords,
          'type': type,
          'ts': now.toIso8601String(),
          'songs': songs.map(_encodeSong).toList(),
        }),
      );
    } catch (e) {
      debugPrint('[XySearchCache] 写入失败: ' + e.toString());
    }
  }

  /// 清空全部缓存。
  Future<void> clear() async {
    _mem.clear();
    try {
      final dir = await _dir();
      if (await dir.exists()) await dir.delete(recursive: true);
      _loaded = false;
      debugPrint('[XySearchCache] 已清空');
    } catch (e) {
      debugPrint('[XySearchCache] 清空失败: ' + e.toString());
    }
  }

  /// 缓存条目数（调试用）。
  /// [XY] 清理过期缓存文件（供统一清扫入口调用）。
  ///
  /// 原来只有 _evictIfNeeded 在写入时淘汰**数量**，
  /// 过期文件从不主动删除——用户不搜索就一直躺着。
  Future<int> purgeExpired() async {
    try {
      final d = await _dir();
      if (!await d.exists()) return 0;
      final now = DateTime.now();
      var removed = 0;
      await for (final e in d.list()) {
        if (e is! File) continue;
        try {
          final stat = await e.stat();
          if (now.difference(stat.modified) > _ttl) {
            await e.delete();
            removed++;
          }
        } catch (_) {}
      }
      if (removed > 0) {
        debugPrint('[XySearchCache] 清理过期 ' + removed.toString() + ' 条');
      }
      return removed;
    } catch (e) {
      debugPrint('[XySearchCache] 清扫失败: ' + e.toString());
      return 0;
    }
  }

  Future<int> count() async {
    try {
      final dir = await _dir();
      if (!await dir.exists()) return 0;
      return dir.list().where((e) => e is File).length;
    } catch (_) {
      return 0;
    }
  }

  // ---------- 内部 ----------

  String _key(String keywords, String type) {
    return (keywords.trim().toLowerCase() + '_' + type).replaceAll(
      RegExp(r'[^a-z0-9_]'),
      '_',
    );
  }

  Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    return Directory(base.path + '/' + _subDir);
  }

  Future<File> _fileFor(String key) async {
    final d = await _dir();
    return File(d.path + '/' + key + '.json');
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
  }

  /// LRU 淘汰：超过上限时删除最旧的文件。
  Future<void> _evictIfNeeded() async {
    try {
      final dir = await _dir();
      if (!await dir.exists()) return;
      final files = await dir.list().where((e) => e is File).toList();
      if (files.length <= _maxEntries) return;

      // 按修改时间排序，删最旧的
      final stats = <({File f, DateTime t})>[];
      for (final e in files) {
        final f = e as File;
        stats.add((f: f, t: (await f.stat()).modified));
      }
      stats.sort((a, b) => a.t.compareTo(b.t));

      final toDelete = stats.length - _maxEntries;
      for (var i = 0; i < toDelete; i++) {
        await stats[i].f.delete();
      }
      debugPrint('[XySearchCache] 已淘汰 ' + toDelete.toString() + ' 条');
    } catch (e) {
      debugPrint('[XySearchCache] 淘汰失败: ' + e.toString());
    }
  }

  Map<String, dynamic> _encodeSong(KugouSongDetail s) => {
    'hash': s.hash,
    'songName': s.songName,
    'artistName': s.artistName,
    'albumName': s.albumName,
    'albumId': s.albumId,
    'duration': s.duration,
    'hash128': s.hash128,
    'hash320': s.hash320,
    'hqHash': s.hqHash,
    'sqHash': s.sqHash,
    'artworkUri': s.artworkUri,
  };

  KugouSongDetail? _decodeSong(Map<String, dynamic> m) {
    try {
      return KugouSongDetail(
        hash: (m['hash'] ?? '').toString(),
        songName: (m['songName'] ?? '').toString(),
        artistName: m['artistName']?.toString(),
        albumName: m['albumName']?.toString(),
        albumId: m['albumId']?.toString(),
        duration: (m['duration'] as num?)?.toInt() ?? 0,
        hash128: m['hash128']?.toString(),
        hash320: m['hash320']?.toString(),
        hqHash: m['hqHash']?.toString(),
        sqHash: m['sqHash']?.toString(),
        artworkUri: m['artworkUri']?.toString(),
      );
    } catch (_) {
      return null;
    }
  }
}

class _CacheEntry {
  final List<KugouSongDetail> songs;
  final DateTime timestamp;

  _CacheEntry({required this.songs, required this.timestamp});

  static const Duration ttl = Duration(days: 7);

  bool get isExpired => DateTime.now().difference(timestamp) > ttl;

  void touch() {}
}
