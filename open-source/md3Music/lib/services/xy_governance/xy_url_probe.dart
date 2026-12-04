import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// [XY] 播放地址内容级探测
///
/// 参考 ll music 的 `lin_url_probe.dart`。
///
/// ## 解决什么问题
///
/// **源脚本返回 URL ≠ 真能播。**
///
/// 我们原来的判定：
///
/// ```dart
/// if (ok && url != null && url.isNotEmpty) {
///   _health.recordOk(...);   // 记成功
/// }
/// ```
///
/// 问题：URL 可能是个死链（ServerTimeout / 404 / HTML 错误页），
/// 但健康度照记成功 → **分数虚高 → 一直优先试它 → 每次都白等**。
///
/// ll music 实测过这个坑：`helloworld 曾拿到 URL 但链接 ServerTimeout，
/// ExoPlayer 卡死，健康度却因 recordOk 虚高到 88%`。
///
/// ## 解法
///
/// 记健康度前发一次 **Range 请求**（只要前 1KB），确认：
///
/// | 条件 | 判定 |
/// | --- | --- |
/// | 状态 200/206 | ✅ |
/// | content-type 含 audio/ 或 video/ 或 octet-stream | ✅ |
/// | 两者都满足 | **真可用** |
///
/// ## 为什么只探 1KB
///
/// 完整下载校验太贵（每首歌几 MB）。前 1KB 足够判断：
/// 死链、错误页、鉴权失败都会在头部暴露。
///
/// ## 可逆性
/// 删除本文件 + 移除调用点 = 回到「只看 URL 非空」原状。
class XyUrlProbe {
  XyUrlProbe._();
  static final XyUrlProbe instance = XyUrlProbe._();

  /// 探测超时。超过则视为网络问题，**不记失败**（避免误伤慢源）。
  static const Duration _timeout = Duration(seconds: 5);

  /// 探测单条 URL 是否返回音频流。
  ///
  /// 返回 true 表示**确认可用**；返回 null 表示**无法判定**（超时/异常），
  /// 调用方应按原逻辑处理（不因探测失败而惩罚源）。
  Future<bool?> probe(String url) async {
    if (url.isEmpty) return false;

    // 非 http(s) 协议不探测（本地文件、content:// 等）
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return null;
    }

    try {
      final res = await http
          .get(
            Uri.parse(url),
            headers: const {
              'Range': 'bytes=0-1023',
              'User-Agent': 'Mozilla/5.0',
            },
          )
          .timeout(_timeout);

      final status = res.statusCode;
      final ct = (res.headers['content-type'] ?? '').toLowerCase();

      // 状态必须 200 或 206（部分内容）
      if (status != 200 && status != 206) {
        debugPrint('[XyProbe] 状态异常 ' + status.toString() + ': ' + _short(url));
        return false;
      }

      // content-type 必须是音频/视频/二进制流
      final okType =
          ct.contains('audio/') ||
          ct.contains('video/') ||
          ct.contains('application/octet-stream');
      if (!okType) {
        debugPrint('[XyProbe] 类型不符 ' + ct + ': ' + _short(url));
        return false;
      }

      if (kDebugMode) {
        debugPrint('[XyProbe] OK ' + status.toString() + ' ' + ct);
      }
      return true;
    } on TimeoutException {
      // 超时：可能是慢源，不判定为失败
      debugPrint('[XyProbe] 超时: ' + _short(url));
      return null;
    } catch (e) {
      // 异常：不判定
      debugPrint('[XyProbe] 异常: ' + e.toString());
      return null;
    }
  }

  String _short(String url) {
    return url.length > 60 ? url.substring(0, 60) + '...' : url;
  }
}
