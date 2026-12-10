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

import 'luolin_source_service.dart';
// [Luolin] T-095 存活等级持久化：冷启动载入 + 事件驱动保存。
import '../../data/db/lin_governance_db.dart';
import 'lin_alive_state_machine.dart';
import 'lin_source_updater.dart'; // [Luolin] 内置源在线更新缓存

class LuolinSourceBootstrap {
  LuolinSourceBootstrap._();
  static final LuolinSourceBootstrap instance = LuolinSourceBootstrap._();

  // 必须与 luolin_source_pool_page.dart 的常量一致，否则启停状态对不上。
  static const _kDisabled = 'luolin_source_disabled';
  static const _kBuiltinDir = 'assets/lin/sources/';

  bool _started = false;
  // [Luolin] 周期巡检定时器：冷启动只探一次不够——源恢复后健康度长期不更新。
  Timer? _revalidateTimer;
  static const _revalidateInterval = Duration(minutes: 15);
  int _loaded = 0;
  final List<String> _errors = <String>[];

  // [Luolin] 冷启动取链时序修复：播放器队列恢复可能早于源加载完成，
  // 取链前 await 此 future，确保候选源已就绪（否则误判"未配置落雪取链源"）。
  final Completer<void> _ready = Completer<void>();
  Future<void> get ready => _ready.future;

  int get loadedCount => _loaded;
  List<String> get errors => List.unmodifiable(_errors);
  bool get started => _started;

  /// 后台加载所有已启用的落雪源。不抛异常、不阻塞调用方。
  /// 供 runBootstrap 以 unawaited 方式挂载。
  Future<void> loadAllEnabled() async {
    if (_started) return;
    _started = true;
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
      final disabled = (prefs.getStringList(_kDisabled) ?? const <String>[]).toSet();

      // 1) 内置源（asset）
      final builtin = await _listBuiltinScripts();
      // 2) 导入源（私有目录）
      final imported = await _listImportedScripts();

      final all = [...builtin, ...imported].where((e) => !disabled.contains(e.key)).toList();
      // [Luolin] 性能：源加载由串行改并发（分批2，避免WebView同时塞太多）。
      // 原串行4源累加2.6s，并发后≈最慢单源(841ms)。LinRuntime用callId支持并发。
      const batchSize = 2;
      for (var i = 0; i < all.length; i += batchSize) {
        if (!LuolinSourceService.instance.enabled) break;
        final batch = all.skip(i).take(batchSize);
        await Future.wait(batch.map((entry) async {
          final id = entry.key;
          try {
            await LuolinSourceService.instance
                .loadScript(id, entry.value)
                .timeout(const Duration(seconds: 20));
            _loaded++;
          } catch (e) {
            _errors.add('$id: ${e.toString().replaceFirst('Bad state: ', '')}');
            debugPrint('[LinBoot] loadScript 失败 $id: $e');
          }
        }));
      }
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
      debugPrint('[LinBoot] bootstrap 异常: $e');
    } finally {
      // 无论成功/异常都放行，避免取链方永久 await
      if (!_ready.isCompleted) _ready.complete();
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