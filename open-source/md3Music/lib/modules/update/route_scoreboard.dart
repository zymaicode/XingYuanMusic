import 'dart:async';

import 'apk_route.dart';

/// [XY] v0.1.13：线路评分板。
///
/// ## 为什么光「开始时测速一次」不够
///
/// 真机实测（用户报告）：同一次下载里，**前半截国内线路快、后半截国外线路快**。
/// 网络在分钟级尺度上会漂移（运营商调度、跨境链路拥塞、代理抖动），
/// 而 v0.1.2 的实现只在下开始前测一次速并排序，之后全程按那个顺序用 ——
/// 开局排序在 30 秒后就已经不代表现实了。
///
/// ## 做法：指数加权移动平均（EWMA）
///
/// 每段下载的实测吞吐都会反馈给对应线路：
///
/// ```
/// ewma = α × 本次吞吐 + (1-α) × 旧 ewma      (α = 0.45)
/// ```
///
/// - 为什么用 EWMA 而不是「最近 N 次平均」：只要一个 double，不必留窗口；
/// - 为什么 α 取 0.45：偏高，让评分跟得上分钟级漂移；偏低会让评分迟钝。
/// - 失败不是把评分清零，而是**打折**（×0.5）：一次超时不代表这条线废了，
///   但确实应该让位给正在出数的线路。
///
/// 初始值来自下载开始时的快速探测（见 `ApkMirrorSelector.rank`），
/// 所以开局就有可用排序，不必从零学起。
class RouteScoreboard {
  RouteScoreboard({double alpha = 0.45}) : _alpha = alpha;

  final double _alpha;

  /// 线路 id -> 字节/秒。未出现过的线路按 [unknownSpeed] 参与比较。
  final Map<String, double> _bps = <String, double>{};
  final Map<String, int> _okCount = <String, int>{};
  final Map<String, int> _failCount = <String, int>{};

  /// 完全未知的线路给一个「中等」起始值：既不会压过实测过的快线路，
  /// 也不会因为没被探测到就永远排最后（真机存在「探测超时但长连接能下」）。
  static const double unknownSpeed = 256 * 1024;

  /// 用一次探测结果初始化（下载开始前调用）。
  void seed(List<({String id, double bps})> probed) {
    for (final p in probed) {
      if (p.bps > 0) _bps[p.id] = p.bps;
    }
  }

  /// 记录一次成功采样。[bytes] 为该段实际下载字节，[ms] 为耗时。
  void recordSuccess(String id, int bytes, int ms) {
    if (bytes <= 0 || ms <= 0) return;
    final bps = bytes / (ms / 1000.0);
    final prev = _bps[id];
    _bps[id] = prev == null ? bps : _alpha * bps + (1 - _alpha) * prev;
    _okCount[id] = (_okCount[id] ?? 0) + 1;
  }

  void recordFailure(String id) {
    final prev = _bps[id] ?? unknownSpeed;
    _bps[id] = prev * 0.5;
    _failCount[id] = (_failCount[id] ?? 0) + 1;
  }

  double speedOf(String id) => _bps[id] ?? unknownSpeed;

  int okCountOf(String id) => _okCount[id] ?? 0;

  int failCountOf(String id) => _failCount[id] ?? 0;

  /// 按当前评分降序返回线路；[exclude] 用于「这一段刚失败过，换一条」。
  List<UpdateRoute> rank(
    List<UpdateRoute> routes, {
    Set<String> exclude = const <String>{},
  }) {
    final list = routes
        .where((r) => r.enabled && !exclude.contains(r.id))
        .toList()
      ..sort((a, b) => speedOf(b.id).compareTo(speedOf(a.id)));
    return list;
  }

  /// 当前最优线路（可能为 null：全部被 exclude）。
  UpdateRoute? best(
    List<UpdateRoute> routes, {
    Set<String> exclude = const <String>{},
  }) {
    final ranked = rank(routes, exclude: exclude);
    return ranked.isEmpty ? null : ranked.first;
  }

  /// 人类可读的评分快照（日志/诊断用）。
  String describe(List<UpdateRoute> routes) {
    final parts = <String>[];
    for (final r in routes) {
      final bps = _bps[r.id];
      if (bps == null) {
        parts.add('${r.id}=未测');
        continue;
      }
      final kb = bps / 1024;
      final v = kb >= 1024
          ? (kb / 1024).toStringAsFixed(2) + 'MB/s'
          : kb.toStringAsFixed(0) + 'KB/s';
      parts.add('${r.id}=$v(ok${_okCount[r.id] ?? 0}/fail${_failCount[r.id] ?? 0})');
    }
    return parts.join(' ');
  }

  void reset() {
    _bps.clear();
    _okCount.clear();
    _failCount.clear();
  }
}
