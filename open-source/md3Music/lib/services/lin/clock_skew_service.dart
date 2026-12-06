// [Luolin] T-047 时钟偏差校正（TRD §24）。
//
// 问题：直链有效期靠本地时钟算，设备时间不准会误判「过期/未过期」。
//   · 偏快 → 把还有效的直链当成过期，反复重新取链（浪费、卡顿）；
//   · 偏慢 → 把已过期直链当成有效，播到一半断流。
// 做法：用服务端响应的 `Date` 头推算本地偏移（clockSkew），所有有效期判断用校正时间。
//
// 安全阀：单次偏差超过 24h 视为响应头异常，**不采纳**（避免把错误时钟毒化成长期偏差）。
// 铁律 10（可逆）：删本文件 + 移除两处调用即回到「纯本地时钟」原状。
import 'package:flutter/foundation.dart';

class ClockSkewService {
  ClockSkewService._();
  static final ClockSkewService instance = ClockSkewService._();

  /// 采纳上限：超过则不采信（服务器时间也可能错，别把本地带沟里）。
  static const Duration maxAcceptedSkew = Duration(hours: 24);

  Duration _skew = Duration.zero;

  /// 当前偏移（服务端时间 - 本地时间）。
  Duration get skew => _skew;

  /// 是否已有有效偏移（没校正过时 skew=0，与「校正后为0」无差别，故单独记标志）。
  bool _calibrated = false;
  bool get calibrated => _calibrated;

  /// 校正后的「现在」。有效期判断一律用这个，不要直接用 DateTime.now()。
  DateTime now() => DateTime.now().add(_skew);

  /// 用服务端 `Date` 头校正。返回是否采纳。
  /// [dateHeader] 形如 `Wed, 03 Dec 2026 08:00:00 GMT`（HTTP 标准格式）或 ISO8601。
  bool calibrateFromDateHeader(String? dateHeader, {DateTime? localNow}) {
    if (dateHeader == null || dateHeader.trim().isEmpty) return false;
    final server = _parseDate(dateHeader.trim());
    if (server == null) return false;
    final local = localNow ?? DateTime.now();
    final diff = server.difference(local);
    if (diff.abs() > maxAcceptedSkew) {
      debugPrint('[ClockSkew] 忽略异常偏差 \${diff.inMinutes}min（date=\$dateHeader）');
      return false;
    }
    _skew = diff;
    _calibrated = true;
    if (diff.abs() >= const Duration(seconds: 30)) {
      debugPrint('[ClockSkew] 已校正偏差 \${diff.inSeconds}s');
    }
    return true;
  }

  /// 从响应头取 Date 校正（大小写不敏感）。
  bool calibrateFromHeaders(Map<String, String> headers, {DateTime? localNow}) {
    String? value;
    headers.forEach((k, v) {
      if (value == null && k.toLowerCase() == 'date') value = v;
    });
    return calibrateFromDateHeader(value, localNow: localNow);
  }

  static DateTime? _parseDate(String s) {
    try {
      return DateTime.parse(s).toUtc().toLocal();
    } catch (_) {}
    // HTTP-date 两种旧格式兜底（RFC 1123 之外的 RFC 850 / asctime）
    try {
      // 例：Sunday, 06-Nov-94 08:49:37 GMT → 直接交给 parse 失败，交给手工正则
      final m = RegExp(r'(\d{1,2})[- ]([A-Za-z]{3})[- ](\d{2,4}) (\d{2}):(\d{2}):(\d{2})')
          .firstMatch(s);
      if (m != null) {
        const months = <String, int>{
          'Jan': 1, 'Feb': 2, 'Mar': 3, 'Apr': 4, 'May': 5, 'Jun': 6,
          'Jul': 7, 'Aug': 8, 'Sep': 9, 'Oct': 10, 'Nov': 11, 'Dec': 12,
        };
        final mon = months[m.group(2)!];
        if (mon != null) {
          var year = int.parse(m.group(3)!);
          if (year < 100) year += year >= 70 ? 1900 : 2000;
          return DateTime.utc(year, mon, int.parse(m.group(1)!),
              int.parse(m.group(4)!), int.parse(m.group(5)!), int.parse(m.group(6)!))
              .toLocal();
        }
      }
    } catch (_) {}
    return null;
  }

  @visibleForTesting
  void debugReset() {
    _skew = Duration.zero;
    _calibrated = false;
  }
}