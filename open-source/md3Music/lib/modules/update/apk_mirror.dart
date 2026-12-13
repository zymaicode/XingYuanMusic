import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/config/remote_config.dart';
import '../../core/services/xy_event.dart';
import 'apk_route.dart';

/// [XY] v0.1.2 应用内更新的下载镜像。
///
/// ## 为什么需要镜像
///
/// GitHub Release 资产在国内网络下经常只有几十~上百 KB/s，55MB 的包要下十几分钟。
/// 实测（2026-12-10，4MB Range 请求）：
///
/// | 源 | 状态 | 吞吐 |
/// | --- | --- | --- |
/// | 直连 GitHub | 206 | 1.04 MB/s |
/// | ghfast.top | 206 | 1.29 MB/s |
/// | gh-proxy.com | 206 | 1.30 MB/s |
/// | ghproxy.net / ghproxy.cc / gh.moeyy.xyz / gh.301.moe / ghp.ci | 500 / SSL 失败 / 超时 | — |
///
/// 注意：这份表是**当时的实测结果**，镜像会失效。所以运行时仍要测速择优，
/// 不能只按表顺序取第一个。
///
/// ## 拼接方式
///
/// 前缀直接拼在完整 GitHub URL 前（镜像的通用约定）：
/// `https://ghfast.top/https://github.com/<owner>/<repo>/releases/download/<tag>/<file>`
class ApkMirror {
  const ApkMirror(this.label, this.prefix);

  /// 展示给用户看的名字。
  final String label;

  /// URL 前缀；空串表示直连 GitHub。
  final String prefix;

  /// 把 GitHub 原始地址拼成该镜像的可下载地址。
  String build(String githubUrl) =>
      prefix.isEmpty ? githubUrl : prefix + githubUrl;
}

/// 内置候选源。顺序只是**探测顺序**，最终按实测速度排序。
const List<ApkMirror> kApkMirrors = <ApkMirror>[
  ApkMirror('直连 GitHub', ''),
  ApkMirror('ghfast.top', 'https://ghfast.top/'),
  ApkMirror('gh-proxy.com', 'https://gh-proxy.com/'),
];

/// 一次测速结果。
class MirrorSpeed {
  const MirrorSpeed({
    required this.mirror,
    required this.url,
    required this.bytes,
    required this.ms,
  });

  final ApkMirror mirror;
  final String url;
  final int bytes;
  final int ms;

  /// 越大越快；ms 为 0 时按极大值算，避免除零。
  double get bytesPerMs => ms <= 0 ? bytes.toDouble() : bytes / ms;

  /// 人类可读吞吐，用于日志与调试面板。
  String get speedLabel {
    if (ms <= 0) return '未测';
    final kbPerSec = bytes / 1024 / (ms / 1000.0);
    if (kbPerSec >= 1024) {
      return (kbPerSec / 1024).toStringAsFixed(2) + ' MB/s';
    }
    return kbPerSec.toStringAsFixed(0) + ' KB/s';
  }
}

/// 镜像测速与择优。
///
/// 做法：对每个候选发一个 `Range: bytes=0-131071` 的请求，量「拿到 128KB 花了多久」。
/// 这比 HEAD 更准（HEAD 不传数据，测不出带宽），代价只有 128KB × 源数。
class ApkMirrorSelector {
  ApkMirrorSelector._();

  /// 探测块大小。太小会被 TTFB 主导，太大在弱网下浪费流量。
  ///
  /// v0.1.2 真机（4G，GitHub 直连 67 KB/s）：128KB 要接近 2s，正好卡在超时边缘，
  /// 降到 64KB 让「能通但慢」的源也能测出来。
  /// [XY] v0.1.35：可远程调（64KB 时严重低估速度，实测探测 15KB/s vs 实际 856KB/s）。
  static int get probeBytes =>
      RemoteConfig.instance.getInt('download.probeBytes');

  /// 单源探测超时。
  ///
  /// 从 6s 提到 12s：镜像首包在移动网络下经常 8~10s 才回来，
  /// 6s 会把「还能用」的源直接判死（真机实测 gh-proxy 首包超 6s，但长连接可下）。
  static Duration get probeTimeout =>
      RemoteConfig.instance.getDuration('download.probeTimeoutMs');

  static Future<List<MirrorSpeed>> rank(
    String githubUrl, {
    List<ApkMirror> mirrors = kApkMirrors,
    Dio? dio,
    void Function(String)? onLog,
  }) async {
    final client = dio ??
        Dio(BaseOptions(
          connectTimeout: probeTimeout,
          receiveTimeout: probeTimeout,
          sendTimeout: probeTimeout,
        ));
    final futures = <Future<MirrorSpeed?>>[];
    for (final mirror in mirrors) {
      futures.add(_probe(client, mirror, githubUrl));
    }
    final results = await Future.wait(futures);
    final ok = results.whereType<MirrorSpeed>().toList()
      ..sort((a, b) => b.bytesPerMs.compareTo(a.bytesPerMs));
    for (final r in ok) {
      onLog?.call('[XyUpdate] 源测速 ${r.mirror.label}: ${r.speedLabel}');
    }

    // [XY] v0.1.2 真机修正：**测速失败的源不是不可用源**。
    //
    // 移动网络下镜像首包经常超过探测超时，但长连接其实是能下的（真机实测：
    // gh-proxy 探测超时，下载却能推进）。若把失败源直接剔除，就只剩直连，
    // 而直连在弱网下 67 KB/s + 频繁 connect timeout —— 等于没有回退。
    //
    // 所以失败源按 0 速度附在尾部：只在测速成功源也全部失败时才轮到它们。
    final failed = <MirrorSpeed>[];
    for (final mirror in mirrors) {
      final url = mirror.build(githubUrl);
      if (ok.any((r) => r.url == url)) continue;
      failed.add(MirrorSpeed(mirror: mirror, url: url, bytes: 0, ms: 0));
    }
    if (failed.isNotEmpty) {
      onLog?.call('[XyUpdate] 探测超时但保留为兜底: ' +
          failed.map((e) => e.mirror.label).join(', '));
    }
    return [...ok, ...failed];
  }

  /// [XY] v0.1.13：给新线路体系（[UpdateRoute]）用的探测入口。
  ///
  /// 与旧的 [rank] 区别：只返回「实测到的吞吐」，不排序、不附加失败兜底 ——
  /// 排序交给 `RouteScoreboard`（它会在下载过程中持续修正）。
  /// 没探到（超时/非 2xx）的线路不出现在返回里，评分板会按「未测」给它一个中等初值。
  static Future<List<({String id, double bps})>> probeRoutes(
    String assetUrl,
    List<UpdateRoute> routes, {
    void Function(String)? onLog,
  }) async {
    final client = Dio(BaseOptions(
      connectTimeout: probeTimeout,
      receiveTimeout: probeTimeout,
      sendTimeout: probeTimeout,
    ));
    final out = <({String id, double bps})>[];
    final results = await Future.wait(routes.map((route) async {
      final url = route.build(assetUrl);
      final sw = Stopwatch()..start();
      try {
        final response = await client.get<List<int>>(
          url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: <String, Object?>{
              'Range': 'bytes=0-' + (probeBytes - 1).toString(),
              'User-Agent': 'XingYuanMusic-Update',
            },
            validateStatus: (s) => s != null && s >= 200 && s < 300,
          ),
        );
        sw.stop();
        final data = response.data;
        if (data == null || data.isEmpty) return null;
        final bps = data.length / (sw.elapsedMilliseconds.clamp(1, 1 << 30) / 1000.0);
        onLog?.call('[XyUpdate] 线路探测 ' +
            route.label +
            ': ' +
            (bps / 1024).toStringAsFixed(0) +
            ' KB/s');
        XyEvent.log('update.probe', {
          'route': route.label,
          'kb': (data.length / 1024).round(),
          'ms': sw.elapsedMilliseconds,
          'kbps': (bps / 1024).round(),
          'ok': true,
        });
        return (id: route.id, bps: bps);
      } catch (e) {
        onLog?.call('[XyUpdate] 线路探测失败 ' + route.label + ': ' + e.toString());
        XyEvent.log('update.probe', {
          'route': route.label,
          'ok': false,
          'errType': e.runtimeType.toString(),
        });
        return null;
      }
    }));
    for (final r in results) {
      if (r != null) out.add(r);
    }
    return out;
  }

  static Future<MirrorSpeed?> _probe(
      Dio dio, ApkMirror mirror, String githubUrl) async {
    final url = mirror.build(githubUrl);
    final sw = Stopwatch()..start();
    try {
      final response = await dio.get<List<int>>(
        url,
        options: Options(
          responseType: ResponseType.bytes,
          headers: <String, Object?>{
            'Range': 'bytes=0-' + (probeBytes - 1).toString(),
            'User-Agent': 'XingYuanMusic-Update',
          },
          validateStatus: (s) => s != null && s >= 200 && s < 300,
        ),
      );
      sw.stop();
      final data = response.data;
      if (data == null || data.isEmpty) return null;
      return MirrorSpeed(
        mirror: mirror,
        url: url,
        bytes: data.length,
        ms: sw.elapsedMilliseconds,
      );
    } catch (e) {
      sw.stop();
      debugPrint('[XyUpdate] 源测速失败 ' + mirror.label + ': ' + e.toString());
      return null;
    }
  }
}
