import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'xy_event.dart';

/// [XY] v0.1.24：诊断日志上报器。
///
/// ## 触发策略（用户定）
///
/// - 攒够 **64KB** 立即 gzip 上报一次
/// - **WiFi 与移动网络都传**（数据量小，及时性优先）
/// - 设置页有「立即上报」按钮，可强制触发
/// - 失败指数退避（1m / 5m / 30m / 2h），不阻塞任何主流程
///
/// ## 断点续传
///
/// 每个文件记录已发送的字节 offset（prefs: `xy_diag_offset_<文件名>`）。
/// 发送成功后把 offset 前移；文件全部发完且超过 7 天则删除。
/// 这样弱网下不会每次都从头传。
///
/// ## 端点
///
/// `https://chuanyunyunzang.art/xy-logs/ingest`
/// 头：`X-Xy-Token` / `X-Xy-Device` / `X-Xy-Version`
/// body：gzip(JSONL 片段)
class DiagnosticReporter {
  DiagnosticReporter._();
  static final DiagnosticReporter instance = DiagnosticReporter._();

  static const String endpoint =
      'https://chuanyunyunzang.art/xy-logs/ingest';

  /// 与服务器 `/opt/xy-logs/env` 里的 XY_LOGS_TOKEN 一致。
  /// 这不是高价值凭据（只能写日志，读不到任何东西），写在客户端可接受。
  static const String _token = 'lIUanggJetfrdgh7T9MGrIvkpJ9poa3';

  /// 攒够这么多字节就上报。
  static const int flushThresholdBytes = 64 * 1024;

  /// 单次上报最多带这么多字节（服务器上限 2MB，留余量）。
  static const int maxChunkBytes = 512 * 1024;

  /// 本地文件保留天数（超过且已发完则删）。
  static const int keepDays = 7;

  static const String _enabledKey = 'xy_diag_upload_enabled';
  static const String _offsetPrefix = 'xy_diag_offset_';
  static const String _deviceKey = 'xy_diag_device_id';

  bool _running = false;
  int _failCount = 0;
  Timer? _timer;

  /// 上一次上报结果，供设置页展示。
  String lastResult = '尚未上报';

  Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enabledKey) ?? true; // 开发期默认开
  }

  Future<void> setEnabled(bool v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, v);
    // [XY] v0.1.49：上报开关变更 —— **必须记**，因为它是元数据本身。
    //
    // 之后所有 `report.*` 事件都在关掉时消失，若不知道「用户何时关的」，
    // 会误判成「设备失联」（此前 c7f4b257179f 那台 12-12 停止上报就是这类疑问）。
    XyEvent.log('diag.switch', {'on': v});
  }

  /// 稳定的设备标识（哈希后的安装 ID，不含任何用户信息）。
  Future<String> deviceId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_deviceKey);
    if (id == null || id.isEmpty) {
      final raw = DateTime.now().microsecondsSinceEpoch.toString() +
          Platform.operatingSystem +
          (Platform.localHostname);
      id = sha256.convert(utf8.encode(raw)).toString().substring(0, 12);
      await prefs.setString(_deviceKey, id);
    }
    return id;
  }

  /// 启动周期检查：每 5 分钟看一次有没有攒够的数据。
  void startPeriodic() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 5), (_) {
      // ignore: discarded_futures
      maybeUpload();
    });
  }

  void stopPeriodic() {
    _timer?.cancel();
    _timer = null;
  }

  /// 事件写入后调用：攒够 64KB 就立刻上报（不等 5 分钟周期）。
  Future<void> onEventWritten() async {
    try {
      final pending = _pendingBytes();
      if (pending >= flushThresholdBytes) {
        await maybeUpload(force: false);
      }
    } catch (_) {}
  }

  /// 未发送的字节数（粗算：文件大小 - offset 之和）。
  int _pendingBytes() {
    var total = 0;
    for (final f in XyEvent.listFiles()) {
      try {
        total += f.lengthSync();
      } catch (_) {}
    }
    return total;
  }

  /// 尝试上报。[force] = true 时忽略 64KB 阈值与退避（设置页「立即上报」用）。
  Future<bool> maybeUpload({bool force = false}) async {
    if (_running) return false;
    if (!await isEnabled()) {
      lastResult = '已关闭上报';
      return false;
    }
    if (!force && _failCount > 0) {
      // 退避：1m / 5m / 30m / 2h
      final wait = const [60, 300, 1800, 7200][
          _failCount.clamp(1, 4) - 1];
      if (_lastFailAt != null &&
          DateTime.now().difference(_lastFailAt!).inSeconds < wait) {
        return false;
      }
    }
    _running = true;
    try {
      final ok = await _uploadOnce();
      if (ok) {
        _failCount = 0;
        _lastFailAt = null;
      } else {
        _failCount++;
        _lastFailAt = DateTime.now();
      }
      return ok;
    } finally {
      _running = false;
    }
  }

  DateTime? _lastFailAt;

  Future<bool> _uploadOnce() async {
    final files = XyEvent.listFiles();
    if (files.isEmpty) {
      lastResult = '没有待上报数据';
      return true;
    }
    await XyEvent.flush();
    final prefs = await SharedPreferences.getInstance();
    final device = await deviceId();
    var sentAny = false;

    for (final file in files) {
      final name = file.uri.pathSegments.last;
      final offsetKey = '$_offsetPrefix$name';
      var offset = prefs.getInt(offsetKey) ?? 0;
      final length = file.lengthSync();
      if (offset >= length) {
        await _maybeDeleteOld(file, prefs, offsetKey);
        continue;
      }
      final end = (offset + maxChunkBytes).clamp(offset, length);
      final chunk = await _readRange(file, offset, end);
      if (chunk.isEmpty) continue;
      final gz = gzip.encode(chunk);
      try {
        final resp = await Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 20),
          sendTimeout: const Duration(seconds: 20),
        )).post<List<int>>(
          endpoint,
          data: gz,
          options: Options(
            contentType: 'application/octet-stream',
            // 必须显式声明 bytes：泛型写成 List<int> 但 responseType 默认是 json，
            // Dio 会把响应当 Map 解析再强转 → `_Map is not a subtype of List<int>?`。
            responseType: ResponseType.bytes,
            headers: <String, Object?>{
              'X-Xy-Token': _token,
              'X-Xy-Device': device,
              'X-Xy-Version': _appVersion,
            },
            validateStatus: (s) => s != null && s >= 200 && s < 300,
          ),
        );
        if (resp.statusCode == 200) {
          await prefs.setInt(offsetKey, end);
          sentAny = true;
          lastResult =
              '已上报 ${(gz.length / 1024).toStringAsFixed(1)} KB（${DateTime.now().hour.toString().padLeft(2, '0')}:${DateTime.now().minute.toString().padLeft(2, '0')}）';
          // [XY] v0.1.49：上报成功埋点 —— 这是「设备在线且链路通」的唯一硬证据。
          //
          // ## 为什么必须记（即使它自己也会被下次上报带上去）
          //
          // 服务端只能看到「收到了数据」，看不到「客户端尝试了几次、每次多大」。
          // 之前 c7f4b257179f 那台 12-12 后停止上报，完全无法判断是：
          //   · 用户关了开关（现在有 `diag.switch` 了）
          //   · 网络失败（现在有这条的 `ok:false`）
          //   · 进程没起来（没有任何 report.* 事件）
          // 三种情况现在可区分。
          XyEvent.log('report.batch', {
            'kb': (gz.length / 1024).round(),
            'off': end,
            'ok': true,
          });
          await _maybeDeleteOld(file, prefs, offsetKey);
        }
      } catch (e) {
        // [XY] v0.1.24：DioException 的 toString 只给 `[unknown]: null`，
        // 必须把 type / error / message 拆开打，否则永远查不出根因
        // （v0.1.2 的 User-Agent 非 Latin-1 问题就是这么被藏住的）。
        if (e is DioException) {
          final inner = e.error;
          final detail = 'type=${e.type} inner=${inner.runtimeType}: $inner';
          lastResult = '上报失败: ${e.type} / ${inner.runtimeType}';
          debugPrint('[XyDiagUpload] $detail');
          debugPrint('[XyDiagUpload] uri=${e.requestOptions.uri}');
          XyEvent.log('report.batch', {
            'kb': (gz.length / 1024).round(),
            'ok': false,
            'err': e.type.name,
            'status': e.response?.statusCode ?? 0,
          });
        } else {
          lastResult = '上报失败: ${e.toString().split('\n').first}';
          debugPrint('[XyDiagUpload] 失败: $e');
          XyEvent.log('report.batch', {
            'kb': (gz.length / 1024).round(),
            'ok': false,
            'err': e.runtimeType.toString(),
          });
        }
        return false;
      }
    }
    if (!sentAny) lastResult = '没有待上报数据';
    return true;
  }

  /// 文件已发完且超过保留天数 → 删除，并清掉 offset 键。
  Future<void> _maybeDeleteOld(
      File file, SharedPreferences prefs, String offsetKey) async {
    try {
      final age = DateTime.now().difference(file.lastModifiedSync());
      if (age.inDays < keepDays) return;
      await file.delete();
      await prefs.remove(offsetKey);
    } catch (_) {}
  }

  Future<List<int>> _readRange(File file, int start, int end) async {
    final raf = await file.open();
    try {
      await raf.setPosition(start);
      final len = end - start;
      final buf = await raf.read(len);
      return buf;
    } finally {
      await raf.close();
    }
  }

  String _appVersion = 'unknown';

  void setAppVersion(String v) {
    _appVersion = v;
  }
}
