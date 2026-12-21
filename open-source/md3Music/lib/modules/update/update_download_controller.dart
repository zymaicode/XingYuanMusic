import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/services/xy_event.dart';
import 'apk_download_service.dart';
import 'apk_install_bridge.dart';
import 'release_info.dart';
import 'update_foreground.dart';

/// 更新下载的阶段。
enum UpdatePhase { idle, downloading, verifying, ready, needPermission, failed }

/// 下载进度文案（面板与通知栏共用）。
///
/// 总大小未知（例如 Gitee 资产没有 size、HEAD 探测也失败）时，
/// 只要已有字节就显示“已下载 X MB”，不再一直停留在“准备中”。
String formatUpdateProgress({
  required int received,
  required int total,
  required double speedBytesPerSec,
  String eta = '',
}) {
  final got = (received / 1024 / 1024).toStringAsFixed(1);
  final speed = speedBytesPerSec > 0
      ? ' · ${(speedBytesPerSec / 1024 / 1024).toStringAsFixed(2)} MB/s'
      : '';
  if (total <= 0) {
    if (received <= 0) return '正在连接下载线路…';
    return '已下载 $got MB$speed';
  }
  final all = (total / 1024 / 1024).toStringAsFixed(1);
  return '$got / $all MB$speed$eta';
}

/// [XY] v0.1.15：下载状态**从面板里搬出来**。
///
/// ## 为什么必须搬
///
/// v0.1.2 ~ 0.1.14 的下载跑在 `showDialog` 那个 State 的 `_start()` 里。
/// State 一 dispose（用户点关闭 / 点外面 / 返回键），下载就跟着断 ——
/// 这正是「切出去就暂停/中止」的另一半原因（另一半是后台进程被系统挂起）。
///
/// 现在：下载由这个全局单例持有，面板只是**视图**。
/// 关掉面板不影响下载，重新打开能看到进度；配合 `UpdateDownloadService`
/// （前台服务）后，切到后台也不会被挂起。
///
/// ## 可逆性
///
/// 删本文件 + 让面板回到自己持有状态即恢复旧行为（但也会恢复「关面板就断」）。
class UpdateDownloadController extends ChangeNotifier {
  UpdateDownloadController._();
  static final UpdateDownloadController instance = UpdateDownloadController._();

  UpdatePhase _phase = UpdatePhase.idle;
  UpdatePhase get phase => _phase;

  int _received = 0;
  int get received => _received;

  int _total = 0;
  int get total => _total;

  double _speedBytesPerSec = 0;
  double get speedBytesPerSec => _speedBytesPerSec;

  String? _routeHint;
  String? get routeHint => _routeHint;

  String? _error;
  String? get error => _error;

  File? _file;
  File? get file => _file;

  /// 正在下载/已下载好的版本号（用于判断面板上的 release 是否就是这批数据）。
  String? _version;
  String? get version => _version;

  /// 当前下载对应的 Release；后台下载完成后自动重开更新面板需要它。
  ReleaseInfo? _release;
  ReleaseInfo? get release => _release;

  bool get busy =>
      _phase == UpdatePhase.downloading || _phase == UpdatePhase.verifying;

  int _lastSampleMs = 0;
  int _lastSampleBytes = 0;
  bool _cancelled = false;
  Stopwatch? _downloadSw;

  void reset() {
    _phase = UpdatePhase.idle;
    _received = 0;
    _total = 0;
    _speedBytesPerSec = 0;
    _routeHint = null;
    _error = null;
    _file = null;
    _version = null;
    _release = null;
    _lastSampleMs = 0;
    _lastSampleBytes = 0;
    _cancelled = false;
    _downloadSw = null;
    notifyListeners();
  }

  /// 开始（或复用已完成的）下载。
  Future<void> start(ReleaseInfo release) async {
    if (busy) return;
    // 同一版本已经下好且文件还在 → 直接进 ready，不重复下 55MB
    if (_phase == UpdatePhase.ready &&
        _version == release.version &&
        _file != null &&
        await _file!.exists()) {
      _release = release;
      notifyListeners();
      return;
    }

    final url = release.androidApkUrl;
    if (url == null || url.isEmpty) {
      _phase = UpdatePhase.failed;
      _error = '这次 Release 没有附带 APK 资产';
      notifyListeners();
      return;
    }

    _release = release;
    _version = release.version;
    _downloadSw = Stopwatch()..start();
    _phase = UpdatePhase.downloading;
    _received = 0;
    _total = release.androidApkSize ?? 0;
    _error = null;
    _speedBytesPerSec = 0;
    _lastSampleMs = 0;
    _lastSampleBytes = 0;
    _cancelled = false;
    notifyListeners();

    // 挂上前台服务：切后台/锁屏时系统不回收进程（否则 Doze 会把网络挂起）
    await UpdateForeground.start('正在下载更新 v${release.version}');

    try {
      final file = await ApkDownloadService.instance.download(
        githubUrl: url,
        totalBytes: release.androidApkSize ?? 0,
        sha256Hex: release.androidApkSha256,
        onProgress: _onProgress,
        onLog: _onLog,
      );
      if (_cancelled) return;
      _phase = UpdatePhase.verifying;
      notifyListeners();

      // 安装前自检（包名/版本/签名）
      final inspect = await ApkInstallBridge.inspect(file.path);
      final problem = _inspectProblem(inspect);
      if (problem != null) {
        _phase = UpdatePhase.failed;
        _error = problem;
        notifyListeners();
        return;
      }
      _file = file;
      _phase = UpdatePhase.ready;
      XyEvent.log('update.ready', {
        'version': release.version,
        'bytes': _total,
        'ms': _downloadSw?.elapsedMilliseconds ?? 0,
      });
      notifyListeners();
    } catch (e) {
      if (_cancelled) return;
      _phase = UpdatePhase.failed;
      _error = ApiClassify.classify(e.toString());
      notifyListeners();
    } finally {
      await UpdateForeground.stop();
    }
  }

  void _onProgress(int received, int total) {
    _received = received < 0 ? 0 : received;
    if (total > 0) _total = total;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_lastSampleMs == 0) {
      _lastSampleMs = now;
      _lastSampleBytes = _received;
    } else if (now - _lastSampleMs >= 500) {
      final delta = _received - _lastSampleBytes;
      final ms = now - _lastSampleMs;
      if (ms > 0) _speedBytesPerSec = delta * 1000 / ms;
      _lastSampleMs = now;
      _lastSampleBytes = _received;
    }
    notifyListeners();
    // 通知栏进度（前台服务还活着时才发）；总大小未知时用 0 表示不确定进度。
    final pct = _total > 0 ? (_received * 100 ~/ _total).clamp(0, 100) : 0;
    // ignore: discarded_futures
    UpdateForeground.progress(pct, _progressText());
  }

  String _progressText() {
    return formatUpdateProgress(
      received: _received,
      total: _total,
      speedBytesPerSec: _speedBytesPerSec,
    );
  }

  void _onLog(String m) {
    debugPrint(m);
    if (m.contains('线路') || m.contains('评分')) {
      _routeHint = m.replaceFirst('[XyUpdate] ', '');
      notifyListeners();
    }
  }

  String? _inspectProblem(ApkInspectResult info) {
    if (!info.valid) {
      return '安装包无法解析' + (info.reason == null ? '' : '：${info.reason}');
    }
    if (!info.samePackage) {
      return '安装包不是本应用（包名 ${info.packageName ?? '未知'}），已放弃安装';
    }
    if (info.signatureMatches == false) {
      return '安装包签名与当前版本不一致，系统会拒绝覆盖安装';
    }
    return null;
  }

  /// 安装器需要用户先授权「安装未知应用」。
  void setNeedPermission() {
    _phase = UpdatePhase.needPermission;
    notifyListeners();
  }

  void markFailed(String message) {
    _phase = UpdatePhase.failed;
    _error = message;
    notifyListeners();
  }

  /// 用户主动取消（面板上的「取消下载」）。前台服务一起停掉。
  Future<void> cancel() async {
    _cancelled = true;
    _phase = UpdatePhase.idle;
    notifyListeners();
    await UpdateForeground.stop();
  }
}

/// 失败原因分类（从面板搬过来，两处共用一套文案）。
class ApiClassify {
  static String classify(String raw) {
    final t = raw.toLowerCase();
    if (t.contains('sha256') || t.contains('校验') || t.contains('大小不符')) {
      return '安装包校验未通过（可能下载不完整或被中间节点改动），已删除，可重试';
    }
    if (t.contains('包名') || t.contains('签名') || t.contains('不是本应用')) {
      return '安装包与本机不一致，已拒绝安装：$raw';
    }
    if (t.contains('timeout') ||
        t.contains('socket') ||
        t.contains('connect') ||
        t.contains('network')) {
      return '网络中断或线路无响应，可换个网络后重试：$raw';
    }
    if (t.contains('no space') || t.contains('磁盘') || t.contains('存储')) {
      return '存储空间不足，清理后重试';
    }
    return raw;
  }
}
