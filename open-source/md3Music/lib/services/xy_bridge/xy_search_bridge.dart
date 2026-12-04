import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import '../kugou_api/kugou_models.dart';
import 'xy_playback_bridge.dart';

/// [XY] 搜索桥接层
///
/// ## 职责
///
/// 把落雪多源搜索结果转成 md3Music 的 [KugouSongDetail]，
/// 让现有搜索 UI（search_page / home_page）零改动即可用。
///
/// ## 字段映射（落雪 → KugouSongDetail）
///
/// | 落雪 | md3Music |
/// | --- | --- |
/// | hash | hash |
/// | name | songName |
/// | singer | artistName |
/// | albumName | albumName |
/// | albumId | albumId |
/// | _interval(秒) | duration(毫秒) |
/// | types[].hash | hash128/320/hq/sq |
///
/// ## 去重
///
/// 多源结果会合并且去重（同歌名+同歌手+时长差≤2s），
/// 用户看到的是干净的结果列表。
///
/// ## 可逆性
/// 删除本文件 + 恢复 kugouProvider.search 里的一行 = 回到纯酷狗搜索。
class XySearchBridge {
  XySearchBridge._();
  static final XySearchBridge instance = XySearchBridge._();

  /// 用落雪源搜索歌曲。返回 null 表示失败（调用方应回退酷狗）。
  Future<List<KugouSongDetail>?> searchSongs(
    String keywords, {
    int limit = 30,
    void Function(String)? onLog,
  }) async {
    final bridge = XyPlaybackBridge.instance;
    if (!await bridge.ensureReady()) {
      onLog?.call('[XySearch] 无可用源');
      return null;
    }

    final rt = LinRuntime.instance;
    final sources = bridge.loadedSources;
    if (sources.isEmpty) return null;

    final collected = <KugouSongDetail>[];
    final seenKeys = <String>{};

    for (final src in sources) {
      // [XY] 多平台搜索：每个源 × 每个它支持的平台
      final plats = bridge.platformsOf(src);
      for (final pf in plats) {
        try {
          final r = await rt
              .search(pf, keywords, page: 1, limit: limit)
              .timeout(
                const Duration(seconds: 20),
                onTimeout: () => <String, dynamic>{'ok': false},
              );
          if (r['ok'] != true) continue;

          final list = (r['data']?['list'] as List?) ?? [];
          onLog?.call(
            '[XySearch] ' +
                src +
                '/' +
                pf +
                ' 返回 ' +
                list.length.toString() +
                ' 条',
          );

          for (final s in list) {
            if (s is! Map) continue;
            final song = toSongDetail(s);
            if (song == null) continue;

            // 去重键：歌名+歌手+时长(±2s 归并)
            final key =
                song.songName +
                '|' +
                (song.artistName ?? '') +
                '|' +
                (song.duration / 2000).round().toString();
            if (seenKeys.add(key)) {
              collected.add(song);
            }
          }
        } catch (e) {
          onLog?.call('[XySearch] ' + src + '/' + pf + ' 异常: ' + e.toString());
        }
      }
    }

    onLog?.call('[XySearch] 合计 ${collected.length} 条（已去重）');
    return collected.isEmpty ? null : collected;
  }

  /// 落雪单条 → KugouSongDetail
  static KugouSongDetail? toSongDetail(Map s) {
    final hash = s['hash']?.toString();
    final name = s['name']?.toString();
    if (hash == null || hash.isEmpty || name == null || name.isEmpty) {
      return null;
    }

    // 时长：_interval 是秒，interval 是 'mm:ss'
    var durationMs = 0;
    final iv = s['_interval'];
    if (iv is num) {
      durationMs = iv.toInt() * 1000;
    } else {
      final ivs = s['interval']?.toString();
      if (ivs != null && ivs.contains(':')) {
        final p = ivs.split(':');
        if (p.length == 2) {
          durationMs =
              ((int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0)) *
              1000;
        }
      }
    }

    // 音质 hash：落雪 types[] 里带 type + hash
    String? h128, h320, hq, sq;
    final types = s['types'];
    if (types is List) {
      for (final t in types) {
        if (t is! Map) continue;
        final ty = t['type']?.toString();
        final h = t['hash']?.toString();
        if (ty == null || h == null) continue;
        switch (ty) {
          case '128k':
            h128 = h;
            break;
          case '320k':
            h320 = h;
            break;
          case 'flac':
            hq = h;
            break;
          case 'flac24bit':
            sq = h;
            break;
        }
      }
    }

    return KugouSongDetail(
      hash: hash,
      songName: name,
      artistName: s['singer']?.toString(),
      albumName: s['albumName']?.toString(),
      albumId: s['albumId']?.toString(),
      duration: durationMs,
      hash128: h128,
      hash320: h320,
      hqHash: hq,
      sqHash: sq,
      // 落雪源无酷狗 fileId/privilege，用默认值（不影响搜索展示）
    );
  }
}
