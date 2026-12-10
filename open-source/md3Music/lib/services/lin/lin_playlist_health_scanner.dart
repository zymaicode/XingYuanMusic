// [Luolin] T-025 / F-016 一键全源体检（歌单内落雪成员批量存活探测）。
//
// 要解决的问题：一个 300 首的混合歌单，用户不知道哪几首落雪成员已经取不到链了。
// 逐个点开试太慢；全量并发探测又会打爆 WebView 与配额。
//
// 设计约束（PRD F-016 验收）：
//   · **分批 + 节流**：每首之间留间隔，单次最多扫 maxPerRun 首；
//   · **不阻塞 UI**：调用方拿到的是逐条回调，扫描在后台推进；
//   · **可中断**：shouldStop 回调让调用方随时喊停（离开页面/用户取消）；
//   · 只扫**落雪成员**（sourceTag != null），酷狗条目不在本体检范围。
// 铁律 10（可逆）：删本文件 + 移除入口即回到「没有批量体检」。
import 'package:flutter/foundation.dart';

import '../../data/models/song.dart';
import 'luolin_source_service.dart';
import 'unplayable_reason.dart';

class LinScanHit {
  final Song song;
  final bool ok;
  final UnplayableReason? reason;
  final String? detail;
  const LinScanHit({required this.song, required this.ok, this.reason, this.detail});
}

class LinScanReport {
  final List<LinScanHit> hits;
  final int scanned;
  final int skipped;
  final bool stopped;
  LinScanReport({required this.hits, required this.scanned,
      required this.skipped, required this.stopped});

  List<LinScanHit> get failures => hits.where((h) => !h.ok).toList();
  bool get allOk => failures.isEmpty;
}

class LinPlaylistHealthScanner {
  LinPlaylistHealthScanner._();
  static final LinPlaylistHealthScanner instance = LinPlaylistHealthScanner._();

  /// 单次最多扫多少首（防止一次点下去扫 1000 首把配额与电量打光）。
  static const int maxPerRun = 100;
  /// 每首之间的间隔（落雪源是共享 WebView，并发无意义）。
  static const Duration gap = Duration(milliseconds: 250);

  /// 挑出可体检的歌曲（落雪成员且有定位信息）。
  static List<Song> eligible(List<Song> songs) => songs
      .where((s) => s.sourceTag != null && s.sourceTag!.isNotEmpty && s.linMusicInfo != null)
      .toList();

  /// 扫描。onProgress 每完成一首回调一次；shouldStop 返回 true 则中断。
  Future<LinScanReport> scan(
    List<Song> songs, {
    void Function(int done, int total)? onProgress,
    bool Function()? shouldStop,
  }) async {
    final targets = eligible(songs);
    final total = targets.length > maxPerRun ? maxPerRun : targets.length;
    final hits = <LinScanHit>[];
    var stopped = false;
    for (var i = 0; i < total; i++) {
      if (shouldStop?.call() ?? false) { stopped = true; break; }
      final s = targets[i];
      final parts = s.sourceTag!.split(':');
      if (parts.length < 2) continue;
      try {
        // [Luolin] 体检是**观测**不是惩罚：不记账源健康度、不写歌曲×源负反馈。
        // 否则一次 100 首的体检查就能把可用源熔断、并黑掉上百个组合。
        final res = await LuolinSourceService.instance.resolve(
          platform: parts[1],
          musicInfo: s.linMusicInfo!,
          quality: '128k',
          songId: s.id,
          chargeFailure: false,
          chargeNegativeFeedback: false,
        );
        hits.add(LinScanHit(
          song: s,
          ok: res.ok,
          reason: res.ok ? null : UnplayableReason.fromFailKind(res.failure),
          detail: res.ok ? null : res.failureDetail,
        ));
      } catch (e) {
        hits.add(LinScanHit(song: s, ok: false,
            reason: UnplayableReason.unknown, detail: e.toString()));
      }
      onProgress?.call(i + 1, total);
      if (i + 1 < total) await Future<void>.delayed(gap);
    }
    final failed = hits.where((h) => !h.ok).length;
    debugPrint('[LinScan] 完成 $total 首，失败 $failed');
    return LinScanReport(
      hits: hits,
      scanned: hits.length,
      skipped: targets.length - total,
      stopped: stopped,
    );
  }
}