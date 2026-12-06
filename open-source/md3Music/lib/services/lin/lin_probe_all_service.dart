// [Luolin] 一键探测（2026-11-30）：探测所有源×平台健康度 + 本地URL缓存表存活。
// 铁律10可逆：独立服务，删除即不影响主链路；R-5 只读探测不删用户数据。
import 'package:flutter/foundation.dart';

import '../../data/db/lin_governance_db.dart';
import 'lin_url_probe.dart';
import 'luolin_source_service.dart';

/// 一键探测结果汇总。
class LinProbeAllResult {
  final int sourceTotal, sourceOk;
  final int cacheTotal, cacheOk;
  final int elapsedMs;
  const LinProbeAllResult({
    required this.sourceTotal, required this.sourceOk,
    required this.cacheTotal, required this.cacheOk, required this.elapsedMs,
  });
  bool get allOk => sourceOk == sourceTotal && cacheOk == cacheTotal;
}

/// 一键探测服务（单例）。
class LinProbeAllService {
  LinProbeAllService._();
  static final LinProbeAllService instance = LinProbeAllService._();

  bool _running = false;
  bool get isRunning => _running;

  /// 探测所有源×平台 + 本地缓存URL。[onProgress] 回报 (阶段, 当前, 总数)。
  Future<LinProbeAllResult> probeAll({void Function(String phase, int done, int total)? onProgress}) async {
    if (_running) return const LinProbeAllResult(sourceTotal: 0, sourceOk: 0, cacheTotal: 0, cacheOk: 0, elapsedMs: 0);
    _running = true;
    final sw = Stopwatch()..start();
    int sourceTotal = 0, sourceOk = 0, cacheTotal = 0, cacheOk = 0;
    try {
      final svc = LuolinSourceService.instance;
      // 阶段1：所有启用源 × 声明平台
      final targets = <({String id, String platform})>[];
      for (final id in svc.enabledScripts) {
        final caps = svc.loadedScripts[id];
        if (caps == null) continue;
        for (final p in caps.keys) { targets.add((id: id, platform: p)); }
      }
      sourceTotal = targets.length;
      var done = 0;
      // 并发2，避免 WebView 同时塞太多请求
      for (var i = 0; i < targets.length; i += 2) {
        final batch = targets.skip(i).take(2).toList();
        final results = await Future.wait(batch.map((t) => svc.probeSource(t.id, t.platform)));
        for (final ok in results) { if (ok) sourceOk++; done++; }
        onProgress?.call('源', done, sourceTotal);
      }
      // 阶段2：本地URL缓存表（之前成功取链过的歌曲，验证是否还存活）
      final cached = await LinGovernanceDb.instance.getAllCachedUrls();
      cacheTotal = cached.length;
      var cDone = 0;
      for (var i = 0; i < cached.length; i += 3) {
        final batch = cached.skip(i).take(3).toList();
        final probes = await Future.wait(batch.map((row) async {
          final url = row['url']?.toString() ?? '';
          if (url.isEmpty) return false;
          return (await LinUrlProbe.instance.probe(url)).ok;
        }));
        for (final ok in probes) { if (ok) cacheOk++; cDone++; }
        onProgress?.call('缓存', cDone, cacheTotal);
      }
      debugPrint('[LinProbeAll] 源 $sourceOk/$sourceTotal OK · 缓存 $cacheOk/$cacheTotal OK · ${sw.elapsedMilliseconds}ms');
      return LinProbeAllResult(
        sourceTotal: sourceTotal, sourceOk: sourceOk,
        cacheTotal: cacheTotal, cacheOk: cacheOk, elapsedMs: sw.elapsedMilliseconds,
      );
    } finally {
      _running = false;
    }
  }
}