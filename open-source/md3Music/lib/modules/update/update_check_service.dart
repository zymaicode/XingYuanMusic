import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/services/xy_event.dart';
import '../../core/utils/app_toast.dart';
import '../../data/repositories/settings_repository.dart';
import 'github_release_client.dart';
import 'release_info.dart';
import 'release_version.dart';

/// 一次检查的结果。
enum UpdateCheckOutcome {
  /// 已 toast 提醒用户
  notified,

  /// 已是最新（或远端版本无法比较）
  upToDate,

  /// 本次跳过（开关关闭 / 未到检查间隔 / 同一版本已提醒 / 非 Android）
  skipped,

  /// 查询失败（网络等原因，静默）
  failed,
}

/// 提醒方式注入点：默认走全局原生 toast，测试中替换为收集器。
typedef UpdateNotifier = void Function(String message);

/// 版本更新检测与提醒。
///
/// 职责边界：只负责「查最新版本 → 比本地版本 → 提醒一次」，
/// 不做下载、不做安装、不展示更新日志。
class UpdateCheckService {
  UpdateCheckService({
    ReleaseSource? source,
    SettingsRepository? settings,
    UpdateNotifier? notifier,
    Future<String> Function()? readCurrentVersion,
  }) : _source = source ?? GithubReleaseClient(),
       _settings = settings ?? SettingsRepository(),
       _notifier = notifier ?? _defaultNotifier,
       _readCurrentVersion = readCurrentVersion ?? _defaultCurrentVersion;

  /// 全局单例（启动挂载点使用）。
  static final UpdateCheckService instance = UpdateCheckService();

  /// 启动后延迟多久检查：避开冷启动首帧与首屏接口竞争。
  static const Duration startupDelay = Duration(seconds: 8);

  // [XY] v0.2.1：**取消成功检查的 24 小时节流**。
  //
  // ## 为什么
  //
  // 2026-12-15 日志实证：v0.2.0 发布后用户冷启动，`update.check` 每次都是
  // `outcome=skipped, reason=interval, ms=0` —— 因为当天早先（升级到 v0.1.57 时）
  // 已经成功检查过一次，24 小时节流直接把后续冷启动挡掉，**新版本发布后用户
  // 当天完全看不到自动提示**。
  //
  // 冷启动本来就是低频事件（只有进程重启才触发一次，后台切回不触发），
  // 每次冷启动拉一次 GitHub Releases 足够轻量；旧版 24h 节流代价远大于收益。
  // `last_check_ms` 仍然照常写入，仅作为记录，不再参与跳过判断。

  /// 失败后的重试间隔。
  ///
  /// 失败（断网/被限流）后如果也等 4 小时，刚发布的新版本同样可能被拖到几小时后才发现。
  /// 15 分钟：网络恢复后尽快能看到，也不至于断网时每次冷启动都猛打接口。
  static const Duration retryAfterFailure = Duration(minutes: 15);

  /// 发现新版本时的回调。由宿主装配成「弹更新面板」。
  ///
  /// 之前这里只 `showToast` —— 用户看到一行字，还得自己去设置里点检查更新。
  static Future<void> Function(ReleaseInfo release, String currentVersion)?
      onUpdateAvailable;

  final ReleaseSource _source;
  final SettingsRepository _settings;
  final UpdateNotifier _notifier;
  final Future<String> Function() _readCurrentVersion;

  /// 同一次运行内的防重入。
  bool _running = false;

  static void _defaultNotifier(String message) =>
      showToast(message, long: true);

  static Future<String> _defaultCurrentVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return info.version;
    } catch (error) {
      debugPrint('[UpdateCheck] 读取本地版本失败：$error');
      return '';
    }
  }

  /// 启动挂载点：延迟 [startupDelay] 后自动检查一次。
  ///
  /// [suppress] 为 true 时直接跳过（首次启动引导 / 用户协议未确认时不应打扰）。
  void scheduleStartupCheck({bool suppress = false}) {
    if (suppress) return;
    // Release 资产只有 Android APK，其它平台检查无意义
    if (kIsWeb || !Platform.isAndroid) return;
    Timer(startupDelay, () {
      // ignore: discarded_futures
      checkAndNotify(trigger: 'startup');
    });
  }

  /// 检查并在发现新版本时提醒。返回值便于日志与测试断言。
  ///
  /// [XY] v0.1.57：每次检查都写一条 `update.check` 事件。
  /// 之前只在 `debugPrint` 里可见 —— JSONL 上报中查不到「冷启动是否检查过更新」。
  Future<UpdateCheckOutcome> checkAndNotify({String trigger = 'manual'}) async {
    if (_running) {
      XyEvent.log('update.check', {
        'trigger': trigger,
        'outcome': UpdateCheckOutcome.skipped.name,
        'reason': 'busy',
      });
      return UpdateCheckOutcome.skipped;
    }
    _running = true;
    final sw = Stopwatch()..start();
    try {
      return await _run(trigger: trigger, sw: sw);
    } finally {
      _running = false;
    }
  }

  Future<UpdateCheckOutcome> _run({
    required String trigger,
    required Stopwatch sw,
  }) async {
    void logCheck(
      UpdateCheckOutcome outcome, {
      String reason = '',
      String current = '',
      String remote = '',
      int fetchMs = 0,
    }) {
      XyEvent.log('update.check', {
        'trigger': trigger,
        'outcome': outcome.name,
        'ms': sw.elapsedMilliseconds,
        if (reason.isNotEmpty) 'reason': reason,
        if (current.isNotEmpty) 'cur': current,
        if (remote.isNotEmpty) 'remote': remote,
        if (fetchMs > 0) 'fetchMs': fetchMs,
      });
    }

    if (!await _settings.getUpdateReminderEnabled()) {
      debugPrint('[UpdateCheck] 用户已关闭新版本提醒，跳过');
      logCheck(UpdateCheckOutcome.skipped, reason: 'disabled');
      return UpdateCheckOutcome.skipped;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final lastFailed = await _settings.getUpdateLastFailureMs();
    // [XY] v0.2.1：成功检查不再按时间跳过 —— 冷启动即可发现刚发布的新版本。
    // 只有上次「查询失败」才退避（15 分钟）。
    final sinceFailMs = lastFailed > 0 ? now - lastFailed : -1;
    if (lastFailed > 0 && sinceFailMs < retryAfterFailure.inMilliseconds) {
      debugPrint('[UpdateCheck] 上次失败不足 15 分钟，跳过');
      logCheck(UpdateCheckOutcome.skipped, reason: 'fail_backoff');
      return UpdateCheckOutcome.skipped;
    }

    ReleaseInfo? release;
    var failureReason = 'fetch_failed';
    final fetchSw = Stopwatch()..start();
    try {
      // 总预算 12 秒：单条线路 8 秒、各线路并行，绝不再拖到 40 秒。
      release = await _source.fetchLatest().timeout(
        const Duration(seconds: 12),
      );
    } on TimeoutException {
      failureReason = 'fetch_timeout';
      debugPrint('[UpdateCheck] 查询超时（12s）');
      release = null;
    } catch (e) {
      debugPrint('[UpdateCheck] 查询异常: $e');
      release = null;
    }
    if (release == null) {
      await _settings.setUpdateLastFailureMs(now);
      logCheck(
        UpdateCheckOutcome.failed,
        reason: failureReason,
        fetchMs: fetchSw.elapsedMilliseconds,
      );
      return UpdateCheckOutcome.failed;
    }
    await _settings.setUpdateLastCheckMs(now);
    await _settings.setUpdateLastFailureMs(0);

    final current = await _readCurrentVersion();
    if (!isNewerRelease(release.version, current)) {
      debugPrint(
        '[UpdateCheck] 已是最新（本地 ${current.isEmpty ? '未知' : current}，远端 ${release.version}）',
      );
      logCheck(
        UpdateCheckOutcome.upToDate,
        current: current,
        remote: release.version,
        fetchMs: fetchSw.elapsedMilliseconds,
      );
      return UpdateCheckOutcome.upToDate;
    }

    // [XY] v0.1.15：**同一版本每天最多自动弹一次**。
    //
    // 旧逻辑是「同版本只提醒一次」，于是用户点过「稍后」之后，
    // 哪怕隔一个月、哪怕重启十次，都再也看不到提示 —— 这正是
    // 「需要自己点检查更新」的观感来源。
    //
    // 现在的语义：每天可以自动提醒一次；同一天内不重复弹（否则每次冷启动都弹）。
    final notifiedVersion = await _settings.getUpdateLastNotifiedVersion();
    final notifiedDay = await _settings.getUpdateLastNotifiedDay();
    final today = _dayKey(DateTime.now());
    if (notifiedVersion == release.version && notifiedDay == today) {
      debugPrint('[UpdateCheck] ${release.version} 今天已提醒过，跳过');
      logCheck(
        UpdateCheckOutcome.skipped,
        reason: 'notified_today',
        current: current,
        remote: release.version,
        fetchMs: fetchSw.elapsedMilliseconds,
      );
      return UpdateCheckOutcome.skipped;
    }

    await _settings.setUpdateLastNotifiedVersion(release.version);
    await _settings.setUpdateLastNotifiedDay(today);
    await _notify(release, current);
    debugPrint('[UpdateCheck] 已提醒新版本 ${release.version}（本地 $current）');
    logCheck(
      UpdateCheckOutcome.notified,
      current: current,
      remote: release.version,
      fetchMs: fetchSw.elapsedMilliseconds,
    );
    return UpdateCheckOutcome.notified;
  }

  Future<void> _notify(ReleaseInfo release, String current) async {
    final hook = onUpdateAvailable;
    if (hook != null) {
      try {
        await hook(release, current);
        return;
      } catch (e) {
        debugPrint('[UpdateCheck] 弹更新面板失败，退回 Toast: $e');
      }
    }
    final currentPart = current.isEmpty ? '' : '（当前 $current）';
    _notifier('发现新版本 ${release.tagName}$currentPart，可在「设置 → 关于」中更新');
  }

  /// 自然日 key（本地时区），用于「同一天只自动弹一次」。
  static String _dayKey(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
}
