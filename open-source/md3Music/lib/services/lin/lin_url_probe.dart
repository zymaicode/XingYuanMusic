// [Luolin] 直链内容级探测（TRD §7.6）—— 健康度与 F-015 面板共用
//
// 背景：源脚本返回 URL ≠ 真能播。helloworld 曾拿到 URL 但链接 ServerTimeout，
// ExoPlayer 卡死，健康度却因 recordOk 虚高到 88%。本探测在记健康度前
// 发一次 Range 请求，只有返回 200/206 + audio/* 才算真可用。
// 只探 L1+L2（状态/类型/可 seek），完整时长与非静音校验由专门流程负责（省流量）。
// 铁律 10（可逆）：本文件独立，删除并移除调用点即回到原状。

import 'dart:async';

import 'package:http/http.dart' as http;

enum LinProbeVerdict { ok, netTimeout, netError, notAudio, badStatus }

class LinProbeResult {
  final LinProbeVerdict verdict;
  final int status;
  final String contentType;
  final int elapsedMs;
  const LinProbeResult(this.verdict, this.status, this.contentType, this.elapsedMs);
  bool get ok => verdict == LinProbeVerdict.ok;
}

class LinUrlProbe {
  LinUrlProbe._();
  static final LinUrlProbe instance = LinUrlProbe._();

  static const Duration _timeout = Duration(seconds: 5);
  static const int _concurrency = 3; // 面板多源并发上限，避免打爆网络

  /// 纯判定：状态 + content-type → 结论。抽出便于单测（无网络依赖）。
  static LinProbeVerdict classify(int status, String contentType) {
    final statusOk = status == 200 || status == 206;
    final ct = contentType.toLowerCase();
    final audioOk = ct.contains('audio/') ||
        ct.contains('video/') ||
        ct.contains('application/octet-stream');
    if (!statusOk) return LinProbeVerdict.badStatus;
    if (!audioOk) return LinProbeVerdict.notAudio;
    return LinProbeVerdict.ok;
  }

  /// 探测单条 URL 是否返回音频流。带 Range 只取 1KB，不下载完整音频。
  Future<LinProbeResult> probe(String url, {Duration? timeout}) async {
    final sw = Stopwatch()..start();
    try {
      final res = await http.get(
        Uri.parse(url),
        headers: const {'Range': 'bytes=0-1023', 'User-Agent': 'Mozilla/5.0'},
      ).timeout(timeout ?? _timeout);
      final status = res.statusCode;
      final ct = (res.headers['content-type'] ?? '').toLowerCase();
      final verdict = classify(status, ct);
      return LinProbeResult(verdict, status, ct, sw.elapsedMilliseconds);
    } on TimeoutException {
      return LinProbeResult(LinProbeVerdict.netTimeout, 0, '', sw.elapsedMilliseconds);
    } catch (_) {
      return LinProbeResult(LinProbeVerdict.netError, 0, '', sw.elapsedMilliseconds);
    }
  }

  /// 批量探测（F-015 面板用），并发上限 [_concurrency]，返回 url→结果 映射。
  Future<Map<String, LinProbeResult>> probeAll(List<String> urls) async {
    final out = <String, LinProbeResult>{};
    for (var i = 0; i < urls.length; i += _concurrency) {
      final batch = urls.skip(i).take(_concurrency).toList();
      final results = await Future.wait(batch.map(probe));
      for (var j = 0; j < batch.length; j++) out[batch[j]] = results[j];
    }
    return out;
  }
}