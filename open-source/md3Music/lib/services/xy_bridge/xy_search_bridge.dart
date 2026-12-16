import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import '../kugou_api/kugou_models.dart';
import '../xy_governance/xy_platforms.dart';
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

    /// [XY] 每完成一批即回调（流式返回，先到的先显示）。
    ///
    /// ## 为什么需要
    ///
    /// 24 组并发搜索耗时 5.8s。用户看着空列表等 5.8s 体验很差。
    /// 分批返回后，第一批（4 组）约 1.2s 就能出结果，用户立刻看到内容。
    ///
    /// ## 语义
    ///
    /// - 每次回调的是**当前累计**的完整列表（已去重），不是增量
    /// - 调用方直接替换 UI 列表即可，不用自己合并
    /// - 最终仍返回完整列表（可能与最后一次回调相同）
    void Function(List<KugouSongDetail> partial)? onPartial,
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

    // [XY] 并发搜索：按「唯一平台」去重构建任务。
    // 底层 rt.search(platform) 本身不区分源脚本，旧实现按 源×平台 会
    // 对同一平台重复发起多次完全相同的搜索（6 源 × 5 平台 = 30 组，
    // 实际只需最多 5 组）；结果去重后反而拖长首次搜索到 5–6 秒。
    // 并发上限仍设 4：与候选池并发抢答一致，避免触发源站限流。
    const int concurrency = 4;

    // 搜索由 musicSdk 按平台执行，与具体源脚本无关；5 个平台各搜一次。
    final tasks = <({String src, String pf})>[
      for (final pf in XyPlatforms.all) (src: 'kernel', pf: pf),
    ];

    onLog?.call(
      '[XySearch] 开始并发搜索 ' +
          tasks.length.toString() +
          ' 组（并发 ' +
          concurrency.toString() +
          '）',
    );

    // 2. 分批并发执行
    for (var i = 0; i < tasks.length; i += concurrency) {
      final batch = tasks.sublist(
        i,
        (i + concurrency > tasks.length) ? tasks.length : i + concurrency,
      );

      final results = await Future.wait(
        batch.map((t) async {
          try {
            final r = await rt
                .search(t.pf, keywords, page: 1, limit: limit)
                .timeout(
                  const Duration(seconds: 20),
                  onTimeout: () => <String, dynamic>{'ok': false},
                );
            if (r['ok'] != true) return null;
            final list = (r['data']?['list'] as List?) ?? [];
            onLog?.call(
              '[XySearch] ' +
                  t.src +
                  '/' +
                  t.pf +
                  ' 返回 ' +
                  list.length.toString() +
                  ' 条',
            );
            return (t: t, list: list);
          } catch (e) {
            onLog?.call(
              '[XySearch] ' + t.src + '/' + t.pf + ' 异常: ' + e.toString(),
            );
            return null;
          }
        }),
      );

      // 3. 归集本批结果（去重）
      for (final res in results) {
        if (res == null) continue;
        for (final s in res.list) {
          if (s is! Map) continue;
          final song = toSongDetail(s);
          if (song == null) continue;

          // 去重键：歌名 + 歌手 + 时长(±2s 归并)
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
      }

      // [XY] 流式返回：本批结果立即给调用方
      if (collected.isNotEmpty) {
        onPartial?.call(List<KugouSongDetail>.from(collected));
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
