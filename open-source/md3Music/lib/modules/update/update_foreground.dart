import 'package:flutter/services.dart';

/// [XY] v0.1.15：下载期间的前台服务桥（Dart 侧）。
///
/// ## 为什么需要
///
/// 用户点了「立即更新」后切去微信 / 锁屏 / 把手机放一边 —— 系统会把进程判为后台，
/// Doze 与后台网络限制会把下载挂起，表现就是「切出去就停了、回来才动」。
///
/// 原生侧 `UpdateDownloadService` 是 `dataSync` 前台服务：把进程钉住 + 通知栏显示进度。
/// **下载本身仍在 Dart 跑**，这里只是三个开关。
///
/// ## 失败要静默
///
/// 拿不到前台服务（ROM 限制、权限被拒）时**不能影响下载**：降级成「切后台可能被挂起」，
/// 而不是让下载直接失败。所以每个方法都吞异常。
class UpdateForeground {
  UpdateForeground._();

  static const MethodChannel _channel =
      MethodChannel('com.md3music.md3music/xy_update');

  static bool _active = false;

  /// 当前是否已挂上前台服务（仅用于避免重复启动）。
  static bool get isActive => _active;

  static Future<void> start(String title) async {
    if (_active) return;
    try {
      final ok = await _channel.invokeMethod<bool>('startDownloadForeground', {
        'title': title,
      });
      _active = ok ?? false;
    } catch (_) {
      _active = false;
    }
  }

  /// 更新通知栏进度。[percent] 0~100，0 表示「不确定进度」。
  static Future<void> progress(int percent, String text) async {
    if (!_active) return;
    try {
      await _channel.invokeMethod<bool>('updateDownloadProgress', {
        'percent': percent.clamp(0, 100),
        'text': text,
      });
    } catch (_) {}
  }

  static Future<void> stop() async {
    if (!_active) return;
    _active = false;
    try {
      await _channel.invokeMethod<bool>('stopDownloadForeground');
    } catch (_) {}
  }
}
