import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/build_flags.dart';
import 'core/platform_capabilities.dart';
import 'core/remote/tv_focus_debug.dart';
import 'core/layout/responsive_layout.dart';
import 'core/utils/app_haptics.dart';
import 'core/services/accompany/accompany_source.dart';
import 'core/services/car_with_service.dart';
import 'core/services/desktop_lyric_service.dart';
import 'core/services/diagnostic_logger.dart';
import 'core/services/windows_default_font.dart';
import 'core/services/windows_app_lifecycle.dart' as windows_lifecycle;
import 'core/services/windows_window_controls.dart';
import 'modules/recognition/floating_recognition_service.dart';
import 'core/services/equalizer_service.dart';
import 'core/services/viper_master_service.dart';
import 'core/services/lyricon_provider_service.dart';
import 'core/services/listening_grade_service.dart';
import 'core/services/listen_report_service.dart';
import 'core/services/media_notification_service.dart';
import 'core/services/music_haptics_service.dart';
import 'core/services/play_history_sync_service.dart';
import 'core/services/usb_audio_service.dart';
import 'core/services/wakelock_service.dart';
import 'data/repositories/settings_repository.dart';
import 'providers/theme_provider.dart';
import 'modules/update/android_update_dialog.dart';
import 'modules/update/update_check_service.dart';
import 'modules/update/update_download_controller.dart';
import 'modules/onboarding/onboarding_content.dart'
    show kOnboardingCompletedKey;
import 'modules/onboarding/user_agreement_page.dart';
import 'data/repositories/local_fav_store.dart';
import 'data/repositories/local_follow_repository.dart';
import 'data/repositories/local_playlist_repository.dart';
import 'modules/login/login_required_sheet.dart';
import 'providers/favorites_provider.dart';
import 'services/cloud/cloud_outbox_runner.dart';
import 'services/kugou_api/kugou_api_client.dart';
import 'services/kugou_server.dart';
import 'utils/landscape_immersive.dart';
import 'widgets/apple_lyrics/layout/lyric_preferences.dart';
import 'widgets/md3_lyric_preferences.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'core/config/xy_cloud_playlist_policy.dart';
import 'core/config/config_update_dialog.dart';
import 'core/config/remote_config.dart';
import 'core/services/diagnostic_reporter.dart';
import 'modules/update/update_route_mode.dart';
import 'services/xy_bridge/xy_playback_bridge.dart';
import 'services/musicdl/musicdl_bridge.dart';
import 'core/services/xy_event.dart';
import 'services/xy_announcement/xy_announcement_service.dart';
import 'modules/xy_announcement/xy_announcement_pages.dart';

/// 顶级 Navigator 的 GlobalKey，预留供后续扩展使用。
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// 后台下载完成后面板自动重新弹出的去重键（版本|文件路径）。
String? _autoShownReadyUpdateKey;

/// 下载进入 ready 时，如果更新面板已经被用户关掉，自动重新展示；
/// 当前面板还开着时由面板自己响应状态变化，不重复弹。
void _maybeAutoShowReadyUpdate(String source) {
  if (!Platform.isAndroid) return;
  final ctl = UpdateDownloadController.instance;
  if (ctl.phase != UpdatePhase.ready) {
    _autoShownReadyUpdateKey = null;
    return;
  }
  final release = ctl.release;
  if (release == null) return;
  final key = '${release.version}|${ctl.file?.path ?? ''}';
  if (_autoShownReadyUpdateKey == key) return;
  final ctx = appNavigatorKey.currentContext;
  if (ctx == null || !ctx.mounted) {
    XyEvent.log('update.ready.show', {
      'version': release.version,
      'source': source,
      'shown': false,
      'reason': 'no_context',
    });
    return;
  }
  if (isAndroidUpdateDialogVisible) {
    _autoShownReadyUpdateKey = key;
    XyEvent.log('update.ready.show', {
      'version': release.version,
      'source': source,
      'shown': false,
      'reason': 'dialog_visible',
    });
    return;
  }
  _autoShownReadyUpdateKey = key;
  XyEvent.log('update.ready.show', {
    'version': release.version,
    'source': source,
    'shown': true,
  });
  unawaited(showAndroidUpdateDialog(ctx, release: release));
}

void _onUpdateDownloadChanged() => _maybeAutoShowReadyUpdate('ready');

class _UpdateReadyLifecycleObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _maybeAutoShowReadyUpdate('resume');
    }
  }
}

final _updateReadyLifecycleObserver = _UpdateReadyLifecycleObserver();

/// 用于在 MyApp 启动前缓存「冷启动时通过 shortcut 触发」的类型。
/// QuickActions.initialize 在 runApp 之前注册回调，但此时 Navigator 还未就绪，
/// 因此把 shortcut 类型暂存到该字段，由 _AppView 在首帧处理后清空。
String? pendingShortcutType;

/// 用于通知 _MainLayout 切换到指定 tab（携带 tab id，而非写死索引）。
/// shortcut 入口按 tab id 解析实际索引：tab 可见则切主 tab，被隐藏则以
/// 二级页面打开（避免依赖固定索引导致 tab 排序/隐藏后跳错）。
/// _MainLayout 在 initState 中监听此 notifier，收到非 null 值后处理并清空。
final ValueNotifier<String?> shortcutTabRequest = ValueNotifier<String?>(null);

const MethodChannel _windowsTrayChannel = MethodChannel('md3music/window_tray');
bool _windowsExitInProgress = false;

Future<void> finishWindowsAppExit() => windows_lifecycle.finishWindowsAppExit();

Future<void> main() async {
  // Zone 级兜底：任何未被 try/catch 与错误钩子接住的异步错误都记入诊断日志
  runZonedGuarded(_main, (error, stack) {
    DiagnosticLogger.instance.e('Zone 未捕获错误: $error\n$stack');
  });
}

Future<void> _main() async {
  final (
    needsOnboarding,
    needsUserAgreement,
    initialUseBackgroundImage,
    initialThemeMode,
  ) = await runBootstrap();

  // [云渡] 结构化事件提前就绪：主题播放页默认值、云渡配置恢复等启动期日志
  // 在 runApp 之后立即写入，若等启动物理流程结束后才 init 会丢失这些事件。
  await XyEvent.init();

  runApp(
    MyApp(
      showOnboarding: needsOnboarding,
      showUserAgreement: needsUserAgreement,
      initialUseBackgroundImage: initialUseBackgroundImage,
      initialThemeMode: initialThemeMode,
    ),
  );

  // 云渡音源配置：首帧后恢复总开关、源启停与排序，不阻塞启动。
  unawaited(MusicDlBridge.instance.loadPreferences());

  // 安卓更新：后台下载完成后若面板已关闭，自动把它重新弹出来。
  UpdateDownloadController.instance.addListener(_onUpdateDownloadChanged);
  WidgetsBinding.instance.addObserver(_updateReadyLifecycleObserver);

  // [XY] 公告：不阻塞首帧，先读缓存再后台拉取；重要公告由根 Navigator 弹出。
  XyAnnouncementService.instance.onUpdated = () {
    unawaited(presentPendingXyAnnouncement(appNavigatorKey));
  };
  unawaited(XyAnnouncementService.instance.initialize());
  Future.delayed(const Duration(seconds: 3), () {
    unawaited(presentPendingXyAnnouncement(appNavigatorKey));
  });

  // [XY] v0.1.41：配置更新确认面板（首帧后弹，避免和开屏动画抢）。
  // 再等 1.5 秒 —— 冷启动时首页还在加载数据，立刻弹窗会很突兀。
  if (RemoteConfig.instance.pending != null) {
    Future.delayed(const Duration(milliseconds: 1500), () {
      final ctx = appNavigatorKey.currentContext;
      final pending = RemoteConfig.instance.pending;
      if (ctx != null && ctx.mounted && pending != null) {
        // ignore: discarded_futures
        showConfigUpdateDialog(ctx, pending);
      }
    });
  }

  // P0: 权限请求推迟到首帧渲染后执行，避免冷启动期间的系统权限弹窗
  // 阻塞首屏绘制（部分设备上 permission_handler 可能耗时/弹窗）。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    // 权限请求包裹 try/catch：在部分设备/早期阶段 permission_handler 可能抛
    // "Unable to detect current Android Activity"，不能让它中断流程。
    try {
      requestPermissions();
    } catch (e) {
      print('Request permissions error (ignored): $e');
    }
  });
}

/// 启动引导：并行初始化无依赖服务、恢复偏好、预取 SharedPreferences。
/// 返回 onboarding / 用户协议状态，以及首帧使用的背景图开关值。
/// 各入口（main 与其它入口）复用同一流程，其它入口在此基础上安装扩展钩子后 runApp。
/// 返回 (是否首次引导, 是否需用户协议, 背景图开关, 主题模式播种值)。
/// 主题模式为 null 时表示从未持久化，由 ThemeProvider 保持初值 ThemeMode.system。
Future<(bool, bool, bool, ThemeMode?)> runBootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  final windowsFontFuture = WindowsDefaultFont.load();
  if (Platform.isWindows) {
    _windowsTrayChannel.setMethodCallHandler((call) async {
      // snap layouts 的悬停/按压状态回传（标题栏三键高亮驱动）。
      if (WindowsWindowControls.handleNativeCall(call)) return;
      if (call.method != 'requestQuit' || _windowsExitInProgress) return;
      _windowsExitInProgress = true;
      try {
        await KugouApiServer.stop();
      } catch (error, stack) {
        DiagnosticLogger.instance.e('退出时停止本地服务失败: $error\n$stack');
      } finally {
        await finishWindowsAppExit();
      }
    });
  }
  final startupClock = Stopwatch()..start();
  void markStartup(String phase) {
    final elapsedMs = startupClock.elapsedMilliseconds;
    final message = '[Startup] phase=$phase elapsed_ms=$elapsedMs';
    DiagnosticLogger.instance.i(message);
    // 启动阶段日志便于设备采样时区分 Dart bootstrap 与原生窗口首显；
    // 仅包含阶段名和耗时，不输出偏好值、端口或请求信息。
    debugPrint(message);
    if (phase == 'first_frame') {
      debugPrint('[StartupFrame] elapsed_ms=$elapsedMs');
    }
  }

  // 诊断日志尽早初始化（滚动文件 + 全局错误钩子），保证启动期异常也被记录。
  // 内部自带失败兜底，不会中断启动。
  await DiagnosticLogger.instance.init();
  markStartup('diagnostics_ready');
  // 在 runBootstrap 注册，所有入口都可记录真正的首帧时间。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    markStartup('first_frame');
  });

  // 全局 ErrorWidget 兜底：release 版默认 ErrorWidget 是纯灰块，横竖屏切换时
  // 某个 widget 构建异常会让整屏变纯灰且无任何线索（问题③）。改为可读占位
  // （非灰、带图标与提示），并把异常写入诊断日志，便于 adb logcat / 导出定位。
  // 各入口共用 runBootstrap，一处生效两端。
  ErrorWidget.builder = (FlutterErrorDetails details) {
    DiagnosticLogger.instance.e(
      'ErrorWidget: ${details.exceptionAsString()}\n${details.stack}',
    );
    return _FallbackErrorWidget(details: details);
  };

  await initializeDateFormatting('zh_CN');
  markStartup('date_format_ready');

  // P0: 无依赖的初始化并行执行，替代串行 await，缩短 runApp 前的阻塞时间。
  // 同时预取 SharedPreferences（onboarding / 用户协议检查复用）。
  final prefsFuture = SharedPreferences.getInstance();
  // [XY] 启动优化：只保留「首帧必需」的偏好，其余移到首帧后加载
  //
  // ## 为什么改
  //
  // 原来这里并行加载 12 项偏好（均衡器/蝰蛇母带/震动/常亮/歌词推送…），
  // 加上 _restoreLyricPushPref() 内部串行读 10+ 次 SharedPreferences，
  // 导致首帧 9.4 秒（Skipped 452 frames）。
  //
  // ## 判断标准
  //
  // 「首帧渲染时就要读到的值」才前置：
  //   - 歌词字号/行距：播放页首帧就要排版
  //   - 屏幕常亮：进播放页立即判断
  // 其余（均衡器/母带/震动/歌词推送协议）都是「播放时才用」，
  // 首帧后加载完全够。
  await Future.wait([
    // 加载歌词字号/行间距偏好（从 SharedPreferences）
    LyricPreferences.instance.load(),
    // 加载 MD3 风格播放页的独立歌词偏好（与 Apple Music 风格完全分离）
    Md3LyricPreferences.instance.load(),
    // 恢复屏幕常亮开关状态，供 PlayerProvider/MV 页播放时读取
    WakelockService.instance.init().catchError((_) {}),
  ]);
  markStartup('local_preferences_ready');

  // [XY] 首帧后再加载其余偏好（不阻塞启动）
  //
  // 这些都在「播放/设置时才读」，首帧完全不依赖。
  unawaited(() async {
    try {
      await Future.wait([
        AppHaptics.load().catchError((_) {}),
        MusicHapticsService.instance.load().catchError((_) {}),
        EqualizerService.instance.init().catchError((_) {}),
        ViperMasterService.instance.init().catchError((_) {}),
        _restoreLyricPushPref(),
        _restoreLandscapeImmersivePref(),
        _restoreSpectrumCoverPref(),
        _restoreSongDanmakuPref(),
      ]);
      debugPrint('[Startup] 延迟偏好加载完成');
    } catch (e) {
      debugPrint('[Startup] 延迟偏好加载失败: $e');
    }
  }());
  markStartup('local_preferences_ready');

  // 注册通知栏/悬浮窗回调（悬浮窗内按钮 → DesktopLyricService；通知栏桌面歌词按钮 → toggle）
  MediaNotificationService.initCallbacks();
  DesktopLyricService.instance.registerNativeCallbacks();
  // 注册悬浮窗识曲原生回调（PCM 段回传 / MediaProjection 授权结果 / 悬浮窗按钮动作）
  FloatingRecognitionService.instance.registerNativeCallbacks();
  // 注册 Lyricon 反向回调（连接状态变更 → UI 刷新）
  // TV 版不编入：无蓝牙歌词屏场景
  if (!kTvBuild) {
    LyriconProviderService.instance.initialize();
  } else {
    // TV：安装焦点诊断日志（仅 debug 构建实际生效，release 随 kDebugMode 树摇剔除）。
    TvFocusDebug.install();
  }
  // 启动 USB 独占输出状态轮询（设置页/歌曲信息页共用实时状态）
  if (!kIsWeb && Platform.isAndroid) {
    UsbAudioService.instance.init();
  }

  // 启动听歌等级：本地听歌时长累计 + 自动上报（内部按平台/登录态自行处理）
  ListeningGradeService.instance.init();
  // CSCC 真实播放事件上报（/user/listen/report）：由 PlayerProvider 在切歌/播放
  // 边沿驱动，开关复用 settings_upload_listening_duration（「听歌数据云同步」）。
  ListenReportService.instance.init();
  // 云端播放历史上传（/playhistory/upload）：与 CSCC 同一切歌边沿驱动，
  // 同一开关总控；启动时补传上次失败的 pending 队列。
  PlayHistorySyncService.instance.init();

  // P0: 本地 API 服务器与 DLNA 本地 HTTP 服务器改为后台启动（不阻塞 runApp）。
  // 之前 await KugouApiServer.start() 在首帧前完成，其中
  // DynamicLibrary.open('libkugou_server.so')（dlopen，so 可达 10MB+）与
  // 服务器初始化可能耗时数秒 → 用户看到长时间启动画面/白屏。
  // 现在首帧立即渲染；发现页等首屏请求通过 KugouApiClient 的
  // 按本地服务启动代次等待ready；启动失败或停止时请求快速失败，不触碰旧端口。
  // 桌面与 Android 都启动本地服务器（桌面走 dart:ffi 加载 kugou_server.dll）。
  // LocalHttpServer（DLNA 拉流）不再无条件启动：仅投屏本地歌曲时由
  // DlnaProvider.castSong 懒启动，避免 App 常驻一个局域网监听 socket。
  if (!kIsWeb) {
    final serverClock = Stopwatch()..start();
    unawaited(
      KugouApiServer.start()
          .then((_) {
            DiagnosticLogger.instance.i(
              '[Startup] phase=api_ready elapsed_ms=${startupClock.elapsedMilliseconds} '
              'server_ms=${serverClock.elapsedMilliseconds}',
            );
          })
          .catchError((Object error) {
            DiagnosticLogger.instance.e(
              '[Startup] phase=api_failed elapsed_ms=${startupClock.elapsedMilliseconds} '
              'server_ms=${serverClock.elapsedMilliseconds} '
              'error_type=${error.runtimeType}',
            );
          }),
    );
  }

  // 注册 Android 长按应用图标 Shortcut 回调。
  // initialize 必须在 runApp 之前调用，以便冷启动时能接收到 shortcut 触发。
  if (!kIsWeb && Platform.isAndroid) {
    const quickActions = QuickActions();
    quickActions.initialize((shortcutType) {
      // 应用已就绪时直接处理；否则暂存，由 _AppView 在首帧处理
      if (appNavigatorKey.currentContext != null) {
        handleShortcut(shortcutType);
      } else {
        pendingShortcutType = shortcutType;
      }
    });
  }

  // 检测是否需要显示首次启动引导页（仅新安装/未完成教程时弹出）
  bool needsOnboarding = false;
  var initialUseBackgroundImage = false;
  // 主题模式播种值：null = 未持久化过，保持 ThemeProvider 初值 ThemeMode.system
  ThemeMode? initialThemeMode;
  try {
    final prefs = await prefsFuture;
    needsOnboarding = !(prefs.getBool(kOnboardingCompletedKey) ?? false);
    initialUseBackgroundImage =
        prefs.getBool(ThemeProvider.backgroundImageEnabledPreferenceKey) ??
        false;
    // 主题模式：ThemeProvider._themeMode 的初值是 ThemeMode.system，而恢复持久值
    // 的 _loadThemeMode 是异步的。不在此播种的话，首帧会先按 system 渲染——锁浅色
    // 而系统深色时即开屏闪黑，随后才切到用户选择的模式。故必须 runApp 前同步就位。
    final themeIndex = prefs.getInt(ThemeProvider.themeModePreferenceKey);
    if (themeIndex != null &&
        themeIndex >= 0 &&
        themeIndex < ThemeMode.values.length) {
      initialThemeMode = ThemeMode.values[themeIndex];
    }
    // TV 构建强制关悬浮形态、首帧即常驻条（悬浮条本体无 DpadFocusable 停点，
    // 见 app.dart _loadSecondaryPlayerEnabled 同一门控）；只门控播种值，
    // 不回写 prefs——切回手机版不丢用户设置。
    kSecondaryPlayerEnabled.value = kTvBuild
        ? false
        : prefs.getBool(
                SettingsRepository.secondaryPlayerEnabledPreferenceKey,
              ) ??
              false;
    kSecondaryPlayerProgressEnabled.value =
        prefs.getBool(
          SettingsRepository.secondaryPlayerProgressPreferenceKey,
        ) ??
        true;
    kSecondaryPlayerOpacity.value =
        (prefs.getDouble(
                  SettingsRepository.secondaryPlayerOpacityPreferenceKey,
                ) ??
                1.0)
            .clamp(0.2, 1.0);
    kSecondaryPlayerOnPrimaryPages.value =
        prefs.getBool(
          SettingsRepository.secondaryPlayerOnPrimaryPreferenceKey,
        ) ??
        true;
    kHideNavBarOnSecondaryPages.value =
        prefs.getBool(SettingsRepository.hideNavBarOnSecondaryPreferenceKey) ??
        true;
    // 主界面滚动时底栏跟手收起：默认关。首帧前播种，避免开关打开的用户
    // 冷启动后先按「关」渲染、再异步载入后跳一下。
    kNavBarScrollCollapseEnabled.value =
        prefs.getBool(SettingsRepository.navBarScrollCollapsePreferenceKey) ??
        false;
    // 桌面外壳开关：不播种则首帧是手机导航壳、app.dart 异步载入后整树跳成
    // 侧栏（M5）。默认 false，与 SettingsRepository.getDesktopModeEnabled 及
    // kDesktopModeEnabled 初值三处一致。
    kDesktopModeEnabled.value =
        prefs.getBool(SettingsRepository.desktopModeEnabledPreferenceKey) ??
        false;
    // 双栏开关三端通用：非 Windows（含 TV）默认 true，宽屏双栏行为不回退；
    // Windows 默认关（上游 2026-10-24 起的口径）。与 SettingsRepository
    // .getWindowsTwoPaneEnabled 的回退值保持一致。
    // TV 构建强制 true（不回写 prefs）：TV 焦点体系以双栏 master-detail 为
    // 前提，单栏下焦点无法进入列表；切回手机版不丢用户设置。
    // 同 kSecondaryPlayerEnabled 的 TV 门控播种模式（见上方注释）。
    kWindowsTwoPaneEnabled.value = kTvBuild
        ? true
        : prefs.getBool(
                SettingsRepository.windowsTwoPaneEnabledPreferenceKey,
              ) ??
              !Platform.isWindows;
  } catch (_) {}
  markStartup('onboarding_state_ready');

  // 检测是否需要展示用户协议（首次启动）
  final needsUserAgreement = !(await isUserAgreementAccepted());
  markStartup('agreement_state_ready');

  // [XY] v0.1.16：账号体系接线。
  //
  // ① 歌单仓储的「当前账号」口径接到酷狗账号上 —— v0.1.15 之前它永远返回
  //    'local:guest'，导致登录后新建的歌单仍算游客的、换账号也不隔离。
  //    CloudOutboxRunner.currentAccountId() 本来就是同一口径（kg:<uid> / local:guest），
  //    设计时留好了，只是没接。
  // [XY] v0.1.24：诊断事件 + 上报接线。
  //
  // 结构化事件写 JSONL，攒够 3KB 由 DiagnosticReporter gzip 上报到
  // https://chuanyunyunzang.art/xy-logs/ingest。上报失败只影响上报本身。
  // [XY] v0.1.31：**启动后预热音源装载**。
  //
  // ## 为什么
  //
  // 真机日志：取链端到端 21~47 秒，而单次取链仅 0.6~1.2 秒。差额全在
  // `XyPlaybackBridge.ensureReady()` —— 9 个 JS 源要经 WebView 分批装载。
  // 原来这步发生在**用户点播放的那一刻**，于是第一首歌要干等二三十秒。
  //
  // 现在启动后延迟 3 秒（让首屏先把 UI 画出来）在后台装载，
  // 用户浏览首页/歌单的时间足够装完，点播放时就是就绪状态。
  //
  // 失败不影响任何功能：ensureReady() 会在真正需要时再试一次。
  // [XY] v0.2.5：首帧后立即预热（旧实现固定等 3s，用户在冷启动 3s 内点歌
  // 仍然要等源装载）。ensureReady 现在只等首个源就绪，其余源后台继续装载。
  WidgetsBinding.instance.addPostFrameCallback((_) {
    Future.delayed(const Duration(milliseconds: 300), () {
      unawaited(
        XyPlaybackBridge.instance.ensureReady().catchError((_) => false),
      );
    });
  });

  // [XY] v0.1.35：远程配置（并发/超时/探测块等参数，改配置即生效不发版）。
  // v0.1.41 起：变更**不再静默应用**，先暂存，首帧后用确认面板问用户。
  // v0.1.43 起：冷启动**总是检查一次**（5 分钟防抖），和冷启动查新版本同一思路。
  // 拉取失败静默用默认值，不阻塞启动。
  await RemoteConfig.instance.load(force: true);

  // [XY] v0.1.25：加载更新下载线路偏好（直链 / 镜像加速）
  await UpdateRouteModeStore.instance.load();

  await XyEvent.init();
  XyEvent.onBatchWritten = () {
    // ignore: discarded_futures
    DiagnosticReporter.instance.onEventWritten();
  };
  try {
    final info = await PackageInfo.fromPlatform();
    DiagnosticReporter.instance.setAppVersion(info.version);
    // [XY] v0.1.57：补齐版本标识（build 号）与日志账号解析器。
    DiagnosticReporter.instance.setAppBuild(info.buildNumber);
  } catch (_) {}
  DiagnosticReporter.instance.accountIdResolver =
      CloudOutboxRunner.currentAccountId;
  DiagnosticReporter.instance.startPeriodic();

  LocalPlaylistRepository.accountResolver = CloudOutboxRunner.currentAccountId;
  // 关注歌手同样按账号隔离（v0.1.22）
  LocalFollowRepository.accountResolver = CloudOutboxRunner.currentAccountId;
  // 专辑收藏等通用本地收藏同样按账号隔离
  LocalFavStore.accountResolver = CloudOutboxRunner.currentAccountId;
  //
  // ② 登录成功后把游客歌单并入当前账号（自动，不弹窗）。
  KugouApiClient.onLoginSuccess = () async {
    final uid = KugouApiClient().userid;
    // ① 酷狗云端歌单导入：**默认关闭**（v0.1.19 起）。
    //    星缘的歌单从零开始，只装用户自己在星缘建的，一条云端歌单都不读。
    //    开关见 kImportKugouPlaylistsOnce：留它是为了以后真有存量用户时能平滑过渡。
    if (kImportKugouPlaylistsOnce && uid != null && uid.isNotEmpty) {
      await LocalPlaylistRepository.instance.importFromKugou(
        uid,
        onLog: debugPrint,
      );
    }
    // ② 再把游客期建的歌单并入当前账号（导入之后做，避免把刚导入的又算成游客）
    final claimed = await LocalPlaylistRepository.instance
        .claimGuestPlaylists();
    if (claimed > 0) {
      debugPrint('[XY] 已把 $claimed 个游客歌单并入当前账号');
    }
    LocalPlaylistRepository.instance.invalidateCache();
  };
  //
  // ③ 登出 / 切换 / 删号也要让歌单缓存失效，否则界面还显示上一个账号的歌单。
  KugouApiClient.onAccountChanged = () {
    LocalPlaylistRepository.instance.invalidateCache();
  };

  // [XY] v0.1.16：③ 未登录点收藏 → 引导登录（收藏单曲属歌单功能，需登录）。
  FavoritesProvider.onLoginRequired = () {
    final ctx = appNavigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    showLoginRequiredSheet(ctx);
  };

  // [XY] v0.1.15：启动检查**发现新版就弹更新面板**（之前只 toast 一句，
  // 用户还得自己去设置里点「检查更新」）。
  //
  // 节流：成功 24 小时一次、失败 4 小时一次、同一版本每天最多自动弹一次。
  // 首次启动引导 / 用户协议未确认时抑制，避免与首启流程争夺注意力。
  UpdateCheckService.onUpdateAvailable = (release, current) async {
    final ctx = appNavigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    // 用户正处在输入/弹窗里时不在此时打断：交给下次启动或手动检查
    if (ModalRoute.of(ctx)?.isCurrent == false) {
      debugPrint('[UpdateCheck] 当前有页面/弹窗覆盖，跳过自动弹窗');
      return;
    }
    await showAndroidUpdateDialog(ctx, release: release);
  };
  UpdateCheckService.instance.scheduleStartupCheck(
    suppress: needsOnboarding || needsUserAgreement,
  );

  await windowsFontFuture;
  markStartup('bootstrap_ready');
  return (
    needsOnboarding,
    needsUserAgreement,
    initialUseBackgroundImage,
    initialThemeMode,
  );
}

/// 恢复蓝牙歌词开关 + 实时歌词推送协议（Lyricon/SuperLyric/LyricInfo 三选一 + 关闭）。
/// 从 SettingsRepository 读取协议与共用偏好，启用选中协议、禁用其他，并同步偏好。
Future<void> _restoreLyricPushPref() async {
  try {
    final settings = SettingsRepository();
    // 逐字歌词时间偏移：加载到内存缓存（播放页每帧读取），默认 0
    await settings.getLyricTimeOffset();
    // 伴唱伴奏来源：加载到内存镜像（默认在线伴奏）
    // lite 包不含端侧分离，且设置页的来源单选块已随之树摇；若存量偏好仍是
    // on_device，播放页伴唱入口会永久不可见且无法改回，故启动时自愈为在线伴奏。
    final source = await settings.getAccompanySource();
    if (!kStemSeparationAvailable && source == AccompanySource.onDevice) {
      await settings.setAccompanySource(AccompanySource.online);
    }
    // 伴唱功能开关：默认关闭，关闭时播放页不显示伴唱入口
    await settings.getAccompanyFeatureEnabled();

    // 蓝牙歌词（独立开关）
    final btLyricEnabled = await settings.getBluetoothLyricEnabled();
    await DesktopLyricService.instance.setBluetoothLyricEnabled(btLyricEnabled);

    // 锁屏歌词（独立开关）：开启后歌词服务定时器运行以推送整首歌词
    // （样式全部跟随 AM 歌词偏好，与播放页 Zen 沉浸模式一致）
    final lockScreenLyricEnabled = await settings.getLockScreenLyricEnabled();
    // ignore: discarded_futures
    DesktopLyricService.instance.setLockScreenLyricEnabled(
      lockScreenLyricEnabled,
    );

    // MD3Music fork：悬浮窗桌面歌词的开关恢复。其它歌词通道都在上面恢复了，
    // 唯独桌面歌词此前没有——引擎被 vivo 等机型杀掉后，进程内的原生悬浮窗
    // 原封不动，但 Dart 侧 _enabled 归零，黑框从此收不到任何推送（有框无词）。
    // 以原生窗口实况为准按开启恢复（关窗服务必停，查询自然为 false）。
    // ignore: discarded_futures
    DesktopLyricService.instance.restoreFloatingFromNative();

    // 魅族 Flyme 状态栏歌词（独立开关）：冷启动/后台唤醒后无需进设置页即可继续推送
    // 顺序有讲究：先灌提前量再开开关。开启会立刻回灌当前行，
    // 若此时提前量还是 0，第一行就按未提前的时间轴显示，要等到下次翻行才对。
    final flymeAdvance = await settings.getFlymeLyricAdvanceMs();
    // ignore: discarded_futures
    DesktopLyricService.instance.setFlymeAdvanceMs(flymeAdvance);
    final flymeLyricEnabled = await settings.getFlymeStatusBarLyricEnabled();
    // ignore: discarded_futures
    DesktopLyricService.instance.setFlymeStatusBarLyricEnabled(
      flymeLyricEnabled,
    );

    // 小米 CarWith / Jovi InCar 车机投屏逐句歌词（独立开关）：与上面魅族段同理，
    // 冷启动/后台唤醒后要无需进设置页即可继续往车机推词。
    // 顺序讲究：先 `start()` 把持久化读进内存，再拿 `lyricEnabled` 灌给歌词服务——
    // 车机两个开关的持久化都在 CarWithService 内部（settings_follow_carwith_dark /
    // settings_carwith_lyric_enabled），这里不另开一份 prefs 读取，避免双份真值；
    // 反过来若不 await 就取值，读到的会是尚未回灌的默认 false（开关静默失效）。
    // 故本文件只在这一个调用点启动它，不重复 start。
    // TV 构建不编入（`kTvBuild` 为 const，与下方歌词推送协议段同一树摇口径：
    // 电视没有 CarWith 手机投屏场景）；桌面端由 `supportsCarWith` 运行时挡住。
    // 门控与设置页那两项入口必须一致（那边的同名表达式见
    // `settings_page.dart` 顶层 `_carWithUiSupported`）：服务不在这里启动，
    // 设置页就不该把开关渲染出来。
    // 自带 try/catch：外层那个 catch 会一并吞掉异常，但**也会跳过后面的歌词
    // 推送协议恢复**——CarWith 的原生通道在旧 ROM 上取不到属正常，不该连累
    // 无关通道。
    if (!kTvBuild && supportsCarWith) {
      try {
        await CarWithService.instance.start();
        // ignore: discarded_futures
        DesktopLyricService.instance.setCarWithLyricEnabled(
          CarWithService.instance.lyricEnabled,
        );
        // 车机链路的开机恢复痕迹。服务内部只在「覆盖值真的翻转」时打日志，
        // 静态恢复（值没变）不留记录，真机排障「车机不出词」时容易误判成
        // 链路没起。这里只补通道标识本身，**不重复** 连接= / 车机深浅= 这两项
        // 读数（那是 `car_with_service.dart` 主题日志的字段，别处再打一份会
        // 变成两个真值源）。
        debugPrint('[MD3Music][carwith] 开机恢复完成');
      } catch (_) {}
    }

    // 实时歌词推送协议（TV 版不编入：无蓝牙歌词屏/系统歌词桥/车机歌词场景）
    if (!kTvBuild) {
      final protocol = await settings.getLyricPushProtocol();
      final translation = await settings.getLyricPushTranslation();
      final roma = await settings.getLyricPushRoma();
      final preferTranslation = await settings.getLyricPushPreferTranslation();
      // 记录各协议 enabled key（兼容 Kotlin restoreLyricon 读 lyricon_enabled）
      await settings.setLyriconEnabled(protocol == 'lyricon');
      await settings.setSuperLyricEnabled(protocol == 'super_lyric');
      await settings.setLyricInfoEnabled(protocol == 'lyric_info');
      // 应用共用偏好
      // ignore: discarded_futures
      DesktopLyricService.instance.setLyricPushPreferences(
        translation: translation,
        roma: roma,
        preferTranslation: preferTranslation,
      );
      // 启用选中协议
      if (protocol == 'lyricon') {
        try {
          await LyriconProviderService.instance.setDisplayTranslation(
            translation,
          );
          await LyriconProviderService.instance.setDisplayRoma(roma);
          await LyriconProviderService.instance.setEnabled(true);
        } catch (_) {}
      } else if (protocol == 'super_lyric') {
        // ignore: discarded_futures
        DesktopLyricService.instance.setSuperLyricEnabled(true);
      } else if (protocol == 'lyric_info') {
        // 先恢复 ColorOS Bridge 兼容模式，再启用推送（避免首推旧格式）
        final colorOs = await settings.getLyricInfoColorOs();
        // ignore: discarded_futures
        DesktopLyricService.instance.setLyricInfoColorOs(colorOs);
        // ignore: discarded_futures
        await DesktopLyricService.instance.setLyricInfoEnabled(true);
      }
      // MD3Music fork: lyricInfo 推送无条件启用（Vivo 车载歌词依赖此链路：extras LYRICS_WHOLE
      // + 原子随身听 lrc_change）。协议开关只控制 lyricon/super_lyric 等展示通道；
      // 此前受开关控制 + 覆盖安装残留旧设置（lyric_push_protocol='none'）导致链路关闭，
      // 原子随身听缺 8/16 能力位（无歌词无进度条）、车机无歌词。
      // ignore: discarded_futures
      DesktopLyricService.instance.setLyricInfoEnabled(true);
    }
  } catch (_) {}
}

/// 恢复「全屏播放器横屏隐藏状态栏」开关到全局变量（默认开启）。
/// 必须在 runApp 前完成：播放器 didChangeDependencies 首次应用系统栏时同步读取该变量。
Future<void> _restoreLandscapeImmersivePref() async {
  try {
    kLandscapeImmersiveEnabled = await SettingsRepository()
        .getLandscapeImmersiveEnabled();
  } catch (_) {}
}

/// 预热频谱「圆盘（style 0/1）是否生效」同步镜像。
/// 两个 getter 各自维护镜像里的一个字段（开关 / 样式），少任何一个都不成立，
/// 故这里**必须两个都读**，不能只读开关。
Future<void> _restoreSpectrumCoverPref() async {
  try {
    final settings = SettingsRepository();
    await Future.wait([
      settings.getSpectrumEnabled(),
      settings.getSpectrumStyle(),
    ]);
  } catch (_) {}
}

/// 回填歌曲弹幕四镜像（开关 / 速度 / 颜色 / 只看弹幕）。
/// 播放页宿主与设置页都直读静态镜像，进程重启后镜像停在默认值——四个 getter
/// 除设置页初始化外无人调用，持久化成了只写不读（v47 独立审查发现），重启后
/// 设置静默回退。getter 读盘即回填镜像（同 getLyricTimeOffset 口径），返回值
/// 不需要。
Future<void> _restoreSongDanmakuPref() async {
  try {
    final settings = SettingsRepository();
    await Future.wait([
      settings.getSongDanmakuEnabled(),
      settings.getSongDanmakuSpeed(),
      settings.getSongDanmakuColor(),
      settings.getSongDanmakuReadOnly(),
      settings.getSongDanmakuOpacity(),
      // v54：MV 弹幕速度/颜色镜像同批回填。
      settings.getMvDanmakuSpeed(),
      settings.getMvDanmakuColor(),
    ]);
  } catch (_) {}
}

/// 根据 shortcut 类型路由到对应页面。
/// 通过全局 [appNavigatorKey] 获取 NavigatorState，避免依赖具体 BuildContext。
///
/// 快捷方式类型统一为 `action_open_<tabId>`（与现有
/// action_open_favorites/recognition/search 兼容）。这里只把 tab id 交给
/// _MainLayout，由它按当前 tab 配置解析：可见 → 切主 tab；隐藏 → 二级页打开。
void handleShortcut(String shortcutType) {
  final nav = appNavigatorKey.currentState;
  if (nav == null) return;
  if (!shortcutType.startsWith('action_open_')) return;
  final tabId = shortcutType.substring('action_open_'.length);
  if (tabId.isEmpty) return;
  shortcutTabRequest.value = tabId;
}

/// 请求启动后立即需要的运行时权限（通知）。
/// 音频库权限在用户打开本地曲库时按需请求；下载默认使用应用专属目录。
///
/// 通知权限不能不请求：播放通知由原生 `AudioPlaybackService`
/// （manifest 里 foregroundServiceType="mediaPlayback"）承载，Android 13+ 被拒
/// 就没有锁屏 / 通知栏播控。但也不该在冷启动第一屏就问——用户还没看到任何价值。
/// 因此这里闸门在「首启流程走完」之后：首帧后与两个完成点（用户协议已同意 /
/// 引导页已完成）都会调用本函数，闸门未过时直接返回，整体保持幂等且不阻塞启动。
Future<void> requestPermissions() async {
  // Web 平台不支持 permission_handler，跳过所有权限请求
  if (kIsWeb) return;
  // 桌面端无 Android 专属权限，跳过（permission_handler 桌面语义不同）
  if (!Platform.isAndroid) return;
  if (!await _isFirstLaunchFlowFinished()) return;

  // Android 13+ 通知权限
  if (await Permission.notification.isDenied) {
    try {
      await Permission.notification.request();
    } catch (e) {
      print('Notification permission request failed: $e');
    }
  }
}

/// 首启流程（用户协议 + 引导页）是否已走完。
/// 读不到偏好时按「已走完」处理：宁可退回改动前的行为照常请求，
/// 也不能因一次 prefs 异常让用户永久丢掉通知权限（= 丢掉锁屏播控）。
Future<bool> _isFirstLaunchFlowFinished() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final onboardingDone = prefs.getBool(kOnboardingCompletedKey) ?? false;
    return onboardingDone && await isUserAgreementAccepted();
  } catch (_) {
    return true;
  }
}

/// 全局 ErrorWidget 兜底占位（替代 release 默认的纯灰块）。
///
/// 仅在某个 widget 构建/布局抛异常时由 [ErrorWidget.builder] 使用；
/// 用中性可读外观（surface 背景 + 图标 + 简短提示）替代整屏纯灰，
/// 让用户知道是局部错误而非崩溃，同时异常已写入 [DiagnosticLogger]。
/// 无 MaterialApp 上下文时也能独立渲染（用 Directionality + 直接取色），
/// 因为它可能在 widget 树任意位置替换出错子树。
class _FallbackErrorWidget extends StatelessWidget {
  const _FallbackErrorWidget({required this.details});

  final FlutterErrorDetails details;

  @override
  Widget build(BuildContext context) {
    // 尽量取当前主题色；拿不到时回退到中性深灰（仍非纯灰全屏）。
    //
    // 此处用 findAncestorWidgetOfExactType 而非 Theme.of：本仓库依赖的
    // material_ui 未提供 Theme.maybeOf（只有 of/brightnessOf/maybeBrightnessOf），
    // 而 Theme.of 在无 Theme 祖先时会回退到 ThemeData.fallback()（浅色），与下方
    // 「中性深灰」意图相反。MaterialApp 无论是否走 AnimatedTheme，最终都会构建
    // Theme widget，故这里能取到与 Theme.maybeOf 等价的 ThemeData，无祖先时为 null。
    final theme = context.findAncestorWidgetOfExactType<Theme>()?.data;
    final bg = theme?.colorScheme.surface ?? const Color(0xFF1C1B1F);
    final fg = theme?.colorScheme.onSurfaceVariant ?? const Color(0xFFCAC4D0);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        color: bg,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.broken_image_outlined, size: 40, color: fg),
            const SizedBox(height: 12),
            Text(
              '此处内容加载出错',
              textAlign: TextAlign.center,
              style: TextStyle(color: fg, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}
