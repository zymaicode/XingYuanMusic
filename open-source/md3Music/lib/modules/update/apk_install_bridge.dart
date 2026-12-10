import 'package:flutter/services.dart';

/// [XY] v0.1.2 应用内更新：APK 安装桥（Dart 侧）。
///
/// 原生侧 `XyUpdatePlugin.kt` 只做三件事：查权限、跳「安装未知应用」设置、拉起系统安装器。
/// 下载与校验都在 Dart，原生不碰网络也不碰文件内容。
class ApkInstallBridge {
  ApkInstallBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.md3music.md3music/xy_update');

  /// 当前是否已允许「安装未知应用」。低版本恒 true。
  static Future<bool> canRequestInstall() async {
    try {
      final ok = await _channel.invokeMethod<bool>('canRequestInstall');
      return ok ?? false;
    } catch (e) {
      // 插件缺失（如旧包）时不要让更新入口炸掉，交给安装器自己判断
      return false;
    }
  }

  /// 跳系统「安装未知应用」设置页。
  static Future<void> openInstallSettings() async {
    try {
      await _channel.invokeMethod<bool>('openInstallSettings');
    } catch (_) {}
  }

  /// [XY] v0.1.2：安装前自检 —— 读 APK 自身声明的包名/版本/签名，与本机对比。
  static Future<ApkInspectResult> inspect(String path) async {
    try {
      final raw = await _channel.invokeMethod<Object?>('probeApk', <String, Object?>{
        'path': path,
      });
      return ApkInspectResult.fromMap(raw);
    } catch (e) {
      return ApkInspectResult(valid: false, reason: '自检调用失败: ' + e.toString());
    }
  }

  /// 拉起系统安装器。返回 false 表示权限未授予（已自动跳到设置页）。
  static Future<bool> install(String path) async {
    final ok = await _channel.invokeMethod<bool>('install', <String, Object?>{
      'path': path,
    });
    return ok ?? false;
  }
}

/// [XY] v0.1.2：APK 自检结果（移植自 dsh-Go 的 `ApkInstaller.inspect`）。
///
/// 镜像链路多一层第三方转发：SHA-256 只能证明「拿到的是这个文件」，证明不了
/// 「这个文件该装在这台机器上」。包名/版本/签名在这里卡一道。
class ApkInspectResult {
  const ApkInspectResult({
    required this.valid,
    this.packageName,
    this.versionName,
    this.versionCode = 0,
    this.samePackage = false,
    this.signatureMatches,
    this.reason,
  });

  /// false = 根本读不出包信息（截断/非 APK）。
  final bool valid;
  final String? packageName;
  final String? versionName;
  final int versionCode;
  final bool samePackage;

  /// null = 某一侧读不到签名，无法判定（不放行，也不武断拒绝）。
  final bool? signatureMatches;
  final String? reason;

  static ApkInspectResult fromMap(Object? raw) {
    if (raw is! Map) {
      return const ApkInspectResult(valid: false, reason: '原生未返回校验结果');
    }
    return ApkInspectResult(
      valid: raw['valid'] == true,
      packageName: raw['packageName'] as String?,
      versionName: raw['versionName'] as String?,
      versionCode: (raw['versionCode'] as num?)?.toInt() ?? 0,
      samePackage: raw['samePackage'] == true,
      signatureMatches: raw['signatureMatches'] as bool?,
      reason: raw['reason'] as String?,
    );
  }
}
