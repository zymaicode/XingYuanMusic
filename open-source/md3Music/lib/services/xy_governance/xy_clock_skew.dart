import '../lin/clock_skew_service.dart';

/// [XY] 时钟偏差校正 —— **薄委托层**
///
/// 复用 ll music 的 `ClockSkewService`（92 行）。
///
/// 为什么重要（ll music 原注释）：
/// - 设备偏快 → 把还有效的直链当成过期 → 反复重新取链（浪费、卡顿）
/// - 设备偏慢 → 把已过期直链当成有效 → 播到一半断流
class XyClockSkew {
  XyClockSkew._();
  static final XyClockSkew instance = XyClockSkew._();

  static const Duration maxAcceptedSkew = ClockSkewService.maxAcceptedSkew;

  Duration get skew => ClockSkewService.instance.skew;
  bool get calibrated => ClockSkewService.instance.calibrated;

  /// 校正后的「现在」。有效期判断一律用这个。
  DateTime now() => ClockSkewService.instance.now();

  bool calibrateFromHeaders(
    Map<String, String> headers, {
    DateTime? localNow,
  }) => ClockSkewService.instance.calibrateFromHeaders(
    headers,
    localNow: localNow,
  );

  bool calibrateFromDateHeader(String? dateHeader, {DateTime? localNow}) =>
      ClockSkewService.instance.calibrateFromDateHeader(
        dateHeader,
        localNow: localNow,
      );

  void reset() => ClockSkewService.instance.debugReset();
}
