// [Luolin] 冷启动落雪源 bootstrap（T-085 后续，2026-11-16）
//
// 目的：落雪取链 100% 依赖 user_api 脚本（TRD §22.6），而脚本此前只在用户
// 打开音源管理页时才 loadScript —— 导致冷启动后直接点落雪条目必然失败
// 「无启用的源支持 X/128k」。本服务在 App 启动时后台加载所有已启用源，
// 使落雪条目从首屏起就具备取链能力。
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
//
// 铁律 10（可逆）：删除本文件 + 移除 runBootstrap 的一行挂载即回到原状。
// 幂等：与音源管理页的 _probe 用相同 id/目录/持久化 key，重复 loadScript 安全。

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/xy_event.dart';
import 'luolin_source_service.dart';
// [Luolin] T-095 存活等级持久化：冷启动载入 + 事件驱动保存。
import '../../data/db/lin_governance_db.dart';
import 'lin_alive_state_machine.dart';
import 'xy_warm_backoff.dart'; // [XY]
import 'lin_source_updater.dart'; // [Luolin] 内置源在线更新缓存

class LuolinSourceBootstrap {
  LuolinSourceBootstrap._();
  static final LuolinSourceBootstrap instance = LuolinSourceBootstrap._();

  // 必须与 luolin_source_pool_page.dart 的常量一致，否则启停状态对不上。
  static const String kDisabledPrefsKey = 'luolin_source_disabled';
  static const _kDisabled = kDisabledPrefsKey;
  static const _kBuiltinDir = 'assets/lin/sources/';

  // [XY] v0.1.1：已知失效源的**默认禁用**列表（只禁用，不删数据 —— 红线 R-3）。
  //
  // `helloworld` 上游已失效，每次冷启动都要白等约 8s 探测超时才排除（实测
  // TimeoutException after 0:00:07.997）。它排在批次的靠前位置，会拖慢
  // 「首次取链」的就绪时间。默认关掉后用户仍可在「音源管理」页手动启用。
  static const List<String> kDefaultDisabledSources = <String>[
    // [XY] v0.1.55：**只保留真正跑不起来的源**，不再按「表现差」硬编码禁用。
    //
    // ## 为什么移除 xinghai2
    //
    // v0.1.9 曾把它加进这个列表（理由是「与 xinghai 重复、健康度会分散」）。
    // 但 2026-12-14 的日志证明这个判断是错的：
    //
    // ```
    // lin.dispatch 12-14 当天: xinghai 74 次 / xinghai2 33 次
    // ```
    //
    // **它在三分之一的取链里是实际生效的**（还常常比 xinghai 快）。硬禁用等于
    // 白白丢掉一个可用源，而用户对此毫无感知。
    //
    // ## 正确的做法
    //
    // 源的表现是**动态**的（今天被限速、明天就恢复），静态清单不该承担这个职责。
    // 由 `LinDispatchScheduler` 的健康度评分 + 分层并发决定优先级（见 `resolve`）。
    // 表现差的源自然排后面、自然少被用到，但**不会被一刀切封死**。
    //
    // ## 这个列表现在只放「确定跑不起来」的
    //
    // `helloworld` 是上游已废弃的脚本，冷启动探活必然 8s 超时（实测
    // `TimeoutException after 0:00:07.997`）—— 它是**死**的，不是**差**的。
    'builtin:helloworld',
    // [XY] v0.5.1：诊断日志实证 sixyin 预热 StateError、flower 预热超时；
    // 默认禁用减少冷启动等待，用户仍可在音源管理页手动开启。
    'builtin:sixyin',
    'builtin:flower',
  ];

  /// [XY] v0.1.1：统一的「禁用源」解析入口。
  ///
  /// 首次运行（key 不存在）写入默认值；用户动过之后一律以用户的为准。
  /// 启动引导与音源管理页**都必须**走这里，否则会出现
  /// 「页面显示启用、启动时却被跳过」的不一致。
  static Future<Set<String>> resolveDisabled(SharedPreferences prefs) async {
    final raw = prefs.getStringList(_kDisabled);
    if (raw != null) return raw.toSet();
    final defaults = kDefaultDisabledSources.toList();
    await prefs.setStringList(_kDisabled, defaults);
    debugPrint('[LinBoot] 首次运行：预置默认禁用源 $defaults');
    return defaults.toSet();
  }

  /// [XY] v0.2.4：治理页切换启停时同步写回本地配置。
  /// 之前治理页只改运行时 enabledScripts，重启后会恢复原状态，且和音源页不一致。
  static Future<void> setScriptEnabled(String scriptId, bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    final disabled = await resolveDisabled(prefs);
    if (enabled) {
      disabled.remove(scriptId);
      await XyWarmBackoff(prefs).record(scriptId, true, DateTime.now());
    } else {
      disabled.add(scriptId);
    }
    final sorted = disabled.toList()..sort();
    await prefs.setStringList(kDisabledPrefsKey, sorted);
  }

  static Future<void> resetWarmBackoff(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await XyWarmBackoff(prefs).record(id, true, DateTime.now());
  }

  bool _started = false;
  // [Luolin] 周期巡检定时器：冷启动只探一次不够——源恢复后健康度长期不更新。
  Timer? _revalidateTimer;
  static const _revalidateInterval = Duration(minutes: 15);
  /// 单源装载超时：正常脚本 <2s；慢源/挂起源 4s 即放弃，
  /// 不再让 flower 这类每次都超时的源拖满 10 秒。
  static const _sourceLoadTimeout = Duration(seconds: 4);
  int _loaded = 0;
  final List<String> _errors = <String>[];

  // [Luolin] 冷启动取链时序修复：播放器队列恢复可能早于源加载完成，
  // 取链前 await 此 future，确保候选源已就绪（否则误判"未配置落雪取链源"）。
  final Completer<void> _ready = Completer<void>();
  Future<void> get ready => _ready.future;

  /// 冷启动取链桥接先等少量可用源就绪，避免只拿到第一个慢源就开始解析。
  /// 达到阈值或 loadAllEnabled 结束时放行。
  final Completer<void> _enough = Completer<void>();
  Future<void> get enoughSources => _enough.future;
  // 冷启动首播需要足够多的平台候选；3 个源可能只有 2 个支持当前平台，
  // 会先押到慢源上等满 8 秒。改为 5 个（不足 5 个时仍由 2.5 秒上限放行）。
  static const int _enoughSourcesCount = 5;

  int get loadedCount => _loaded;
  List<String> get errors => List.unmodifiable(_errors);
  bool get started => _started;

  /// 后台加载所有已启用的落雪源。不抛异常、不阻塞调用方。
  /// 供 runBootstrap 以 unawaited 方式挂载。
  Future<void> loadAllEnabled() async {
    if (_started) return;
    _started = true;
    final warmSw = Stopwatch()..start();
    var warmTargets = 0;
    try {
      // [Luolin] T-095 恢复存活等级 + 订阅迁移事件持久化。
      await LinGovernanceDb.instance.loadInto(LinAliveStateMachine.instance);
      // [Luolin] v3：恢复健康趋势历史（曲线数据跨会话累积）
      final history = await LinGovernanceDb.instance.loadHealthHistory();
      for (final e in history.entries) {
        final parts = e.key.split('|');
        if (parts.length != 2) continue;
        final h = LuolinSourceService.instance.healthOf(parts[0], parts[1]);
        h.rateHistory..clear()..addAll(e.value);
      }
      LinAliveStateMachine.instance.events.listen((e) {
        unawaited(LinGovernanceDb.instance.saveLevel(e.songId, e.to));
      });

      final prefs = await SharedPreferences.getInstance();
      // [XY] v0.1.55：把「禁用集合读取器」装配给 LuolinSourceService，
      // 让 `loadScript` 有一道统一闸门（详见该方法上的注释）。
      //
      // 用**实时读取**而不是快照：用户在音源管理页改了开关后，
      // 后续任何 `loadScript`（导入验证、更新验证）都会按最新状态复核。
      LuolinSourceService.disabledResolver = () async {
        final p = await SharedPreferences.getInstance();
        return resolveDisabled(p);
      };
      // [XY] v0.1.1：首次运行会预置默认禁用源（见 resolveDisabled）
      final disabled = await resolveDisabled(prefs);

      // 1) 内置源（asset）
      final builtin = await _listBuiltinScripts();
      // 2) 导入源（私有目录）
      final imported = await _listImportedScripts();

      // [XY] Preserve the last available options if every enabled script is cooling.
      final policy = XyWarmBackoff(prefs);
      final enabled = [...builtin, ...imported].where((e) => !disabled.contains(e.key)).toList();
      final now = DateTime.now();
      final active = enabled.where((e) => !policy.cooling(e.key, now)).toList();
      final all = active.isEmpty ? enabled : active;
      for (final entry in enabled) {
        if (!all.contains(entry)) {
          XyEvent.log('source.warm.deferred', {'src': entry.key});
        }
      }
      warmTargets = all.length;
      XyEvent.log('source.warm.begin', {'targets': warmTargets});
      // [Luolin] 性能：工作池并发装载。
      // 原 4 路时字母序靠前的慢源会占住工作槽，xinghai/xinglan 等真正快的源
      // 要等 7 秒后才进来，冷启动首播只拿到 fish+huibq，等满 8 秒超时。
      // 现在内置 8 路全部同时启动；LinRuntime 用 callId 支持并发，
      // 单个慢源不再阻止其它源参与首播抢答。
      const int concurrency = 8;
      var nextIndex = 0;
      Future<void> worker() async {
        while (true) {
          if (!LuolinSourceService.instance.enabled) return;
          final index = nextIndex++;
          if (index >= all.length) return;
          final entry = all[index];
          final id = entry.key;
          final loadSw = Stopwatch()..start();
          try {
            await LuolinSourceService.instance
                .loadScript(id, entry.value)
                .timeout(_sourceLoadTimeout);
            unawaited(policy.record(id, true, DateTime.now()));
            _loaded++;
            final enoughCount = all.length < _enoughSourcesCount
                ? all.length
                : _enoughSourcesCount;
            if (!_enough.isCompleted && _loaded >= enoughCount) {
              _enough.complete();
            }
            XyEvent.log('source.warm.loaded', {
              'src': id,
              'ms': loadSw.elapsedMilliseconds,
              'loaded': _loaded,
            });
            // [XY] v0.1.1：首个源可用即放行底层的 ready；桥接还会等 enoughSources。
            if (!_ready.isCompleted) {
              _ready.complete();
              XyEvent.log('source.warm.first', {
                'src': id,
                'ms': warmSw.elapsedMilliseconds,
                'loaded': _loaded,
              });
              debugPrint('[LinBoot] 首个源就绪：$id（放行取链）');
            }
          } catch (e) {
            unawaited(policy.record(id, false, DateTime.now()));
            final detail = e.toString().replaceFirst('Bad state: ', '');
            _errors.add('$id: ' + (detail.length > 120 ? detail.substring(0, 120) : detail));
            XyEvent.log('source.warm.fail', {
              'src': id,
              'ms': loadSw.elapsedMilliseconds,
              'err': e.runtimeType.toString(),
              'detail': detail.length > 120 ? detail.substring(0, 120) : detail,
            });
            debugPrint('[LinBoot] loadScript 失败 $id: $e');
          }
        }
      }
      await Future.wait(List.generate(concurrency, (_) => worker()));
      XyEvent.log('source.warm.end', {
        'ms': warmSw.elapsedMilliseconds,
        'targets': warmTargets,
        'loaded': _loaded,
        'failed': _errors.length,
      });
      debugPrint('[LinBoot] 完成：加载 $_loaded/${all.length} 个源，失败 ${_errors.length}');

      // [Luolin] 源已就绪，放行等待中的取链（修复冷启动队列恢复抢跑）
      if (!_ready.isCompleted) _ready.complete();

      // [Luolin] 内置源在线更新：冷启动后台拉最新脚本缓存（不阻塞首屏），
      // 下次启动生效。asset仍为兜底，WebView里checkUpdate失败也能保持更新。
      unawaited(LinSourceUpdater.instance.refreshAll());

      // [Luolin] 巡检闭环（T-081）：冷启动后对「待验证」源做一次样本探活，
      // 延迟 3s 让首屏稳定；并发2、失败只标注不删数据（R-5）。
      unawaited(_revalidate(delayed: true));
      // [Luolin] 周期巡检（TRD §7.2 P3 空闲限速）：每15分钟探一次待验证源，
      // 让源恢复/失效能反映到健康度面板，不再只看冷启动那一次。
      _startPeriodicRevalidate();
    } catch (e) {
      _errors.add('bootstrap: $e');
      XyEvent.log('source.warm.end', {
        'ms': warmSw.elapsedMilliseconds,
        'targets': warmTargets,
        'loaded': _loaded,
        'failed': _errors.length,
        'err': e.runtimeType.toString(),
      });
      debugPrint('[LinBoot] bootstrap 异常: $e');
    } finally {
      // 无论成功/异常都放行，避免取链方永久 await
      if (!_ready.isCompleted) _ready.complete();
      if (!_enough.isCompleted) _enough.complete();
    }
  }

  /// 巡检探活：对待验证的已启用源逐个跑样本取链（并发2，失败只标注）。
  /// [Luolin] 启动周期巡检：15分钟一次，复用 _revalidate 的待验证筛选+并发2。
  void _startPeriodicRevalidate() {
    _revalidateTimer?.cancel();
    _revalidateTimer = Timer.periodic(_revalidateInterval, (_) {
      if (!LuolinSourceService.instance.enabled) return;
      unawaited(_revalidate());
    });
    debugPrint('[LinBoot] 周期巡检已启动：每 ${_revalidateInterval.inMinutes} 分钟');
  }

  Future<void> _revalidate({bool delayed = false}) async {
    if (delayed) await Future.delayed(const Duration(seconds: 3));
    final svc = LuolinSourceService.instance;
    if (!svc.enabled) return;
    // [Luolin] 2026-11-29：巡检改为覆盖每个源的全部声明平台（不只kg）。
    // 健康度不持久化(TRD §6)，冷启动/周期巡检是唯一重建途径；只探kg会让
    // 音源页平台矩阵/趋势曲线长期空白，与可视化设计不符。
    final targets = <({String id, String platform})>[];
    for (final id in svc.enabledScripts) {
      final caps = svc.loadedScripts[id];
      if (caps == null) continue;
      for (final platform in caps.keys) {
        if (svc.healthOf(id, platform).needsRevalidation) {
          targets.add((id: id, platform: platform));
        }
      }
    }
    debugPrint('[LinBoot] 巡检待验证 源×平台 ${targets.length} 个');
    // 并发 2，避免 WebView 同时塞太多请求
    for (var i = 0; i < targets.length; i += 2) {
      final batch = targets.skip(i).take(2).toList();
      await Future.wait(batch.map((t) async {
        final ok = await svc.probeSource(t.id, t.platform);
        debugPrint('[LinBoot] 巡检 ${t.id}/${t.platform} => ${ok ? 'OK' : '失败'}');
        // [Luolin] v3：持久化该源×平台的趋势历史
        unawaited(LinGovernanceDb.instance.saveHealthHistory(
          '${t.id}|${t.platform}', svc.healthOf(t.id, t.platform).rateHistory));
      }));
    }
  }
  /// 扫描 asset 内置源，返回 (id -> 脚本文本)。
  Future<List<MapEntry<String, String>>> _listBuiltinScripts() async {
    final out = <MapEntry<String, String>>[];
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest
          .listAssets()
          .where((a) => a.startsWith(_kBuiltinDir) && a.endsWith('.js'))
          .toList()
        ..sort();
      for (final a in assets) {
        final name = a.split('/').last.replaceAll('.js', '');
        // [Luolin] 优先用在线更新缓存（最新版），无缓存则asset兜底
        final cached = await LinSourceUpdater.instance.readCached(name);
        final text = cached ?? await rootBundle.loadString(a);
        if (cached != null) debugPrint('[LinBoot] $name 使用在线缓存版');
        out.add(MapEntry('builtin:$name', text));
      }
    } catch (e) {
      debugPrint('[LinBoot] 内置源扫描失败: $e');
    }
    return out;
  }

  /// 扫描导入源私有目录，返回 (id -> 脚本文本)。
  Future<List<MapEntry<String, String>>> _listImportedScripts() async {
    final out = <MapEntry<String, String>>[];
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(base.path + '/luolin_sources');
      if (!await dir.exists()) return out;
      final files = await dir
          .list()
          .where((e) => e is File && e.path.toLowerCase().endsWith('.js'))
          .cast<File>()
          .toList();
      files.sort((a, b) => a.path.compareTo(b.path));
      for (final f in files) {
        final text = await f.readAsString();
        final name = f.uri.pathSegments.last.replaceAll('.js', '');
        out.add(MapEntry('import:$name', text));
      }
    } catch (e) {
      debugPrint('[LinBoot] 导入源扫描失败: $e');
    }
    return out;
  }
}