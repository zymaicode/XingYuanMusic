import 'package:flutter/foundation.dart';

import '../../core/services/diagnostic_logger.dart';

/// 落雪链路（搜索 / 取链 / 歌词）的统一日志出口。
///
/// ## 为什么需要它
///
/// 这些链路原来用 `if (kDebugMode) debugPrint(...)`：
/// release 下全部消失，线上出问题**一行痕迹都没有**。
/// 歌词 P0 能潜伏那么久，这是直接原因之一。
///
/// ## 两条通道，都不丢
///
/// | 构建 | 去处 |
/// | --- | --- |
/// | debug | `debugPrint`（被 DiagnosticLogger 捕获进轮转文件） |
/// | release | 直接写 DiagnosticLogger 文件 |
///
/// 两种模式最终都落进 `应用支持目录/diagnostic_logs/`，
/// 用户可在设置里导出诊断包，日志有大小与数量上限，不会无限增长。
///
/// ## 不做无条件 print
///
/// release 下不打 logcat：普通用户不会看到技术噪音，但对内排查有文件可查。
class XyDiag {
  XyDiag._();

  /// 普通链路线索（每次搜索/取链/取词各几条，量可控）。
  static void log(String message) {
    if (kDebugMode) {
      debugPrint(message);
      return;
    }
    DiagnosticLogger.instance.d(message);
  }

  /// 失败/异常（release 下也值得留痕）。
  static void warn(String message) {
    if (kDebugMode) {
      debugPrint(message);
      return;
    }
    DiagnosticLogger.instance.w(message);
  }

  /// 可直接传给 `onLog` 回调。
  static void onLog(String message) => log(message);
}
