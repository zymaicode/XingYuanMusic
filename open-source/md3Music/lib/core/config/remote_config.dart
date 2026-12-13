import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/xy_event.dart';

/// 一条配置变更（用于确认面板展示）。
class ConfigChange {
  const ConfigChange({
    required this.key,
    required this.label,
    required this.from,
    required this.to,
  });

  final String key;

  /// 用户能看懂的名字（见 [kConfigLabels]）。
  final String label;
  final Object? from;
  final Object? to;

  String get display => '$from → $to';
}

/// 待用户确认的配置更新。
class PendingConfigUpdate {
  const PendingConfigUpdate({
    required this.raw,
    required this.changes,
    required this.fetchedAt,
  });

  /// 服务端原始 JSON（确认后才落盘）。
  final String raw;

  /// 与当前生效值相比变更了哪些键。
  final List<ConfigChange> changes;

  final DateTime fetchedAt;
}

/// 配置键 → 用户可读名。
///
/// 面板上直接显示 `download.maxConcurrentSegments` 毫无意义，
/// 用户需要知道**这个改动会影响什么**。
const Map<String, String> kConfigLabels = <String, String>{
  'download.segmentCount': '下载分段数',
  'download.maxConcurrentSegments': '下载并发数',
  'download.maxRouteAttempts': '下载线路重试次数',
  'download.probeBytes': '线路探测块大小',
  'download.probeTimeoutMs': '线路探测超时',
  'fetch.searchBudgetMs': '搜索超时',
  'fetch.sourceBudgetMs': '取链超时',
  'fetch.searchLimit': '搜索返回条数',
  'playback.maxAbnormalRetries': '异常重试次数',
  'import.timeoutMs': '导入超时',
  'stall.minPositionSec': '卡顿检测起始位置（秒）',
  'stall.minBufferedHeadroomMs': '卡顿判定缓冲余量（毫秒）',
  'stall.debugForceStallAfterMs': '调试：强制换源位置（毫秒，0=关闭）',
};

/// [XY] v0.1.35：远程配置下发。v0.1.41 起改为**用户确认后生效**。
///
/// ## 解决什么问题
///
/// 过去调一个参数（下载并发 2→4、探测超时 12s→8s）都要走完整发版流程。
/// 这类「参数调优」恰恰是最高频的改动。
///
/// ## 为什么改成「确认后生效」
///
/// v0.1.35~v0.1.40 是静默应用：拉到就覆盖，用户完全无感。问题在于
/// **App 的行为会莫名改变** —— 下载突然变快/变慢、取链超时变了，用户无从知晓，
/// 出问题时也无法把「我改过什么」和「App 表现」对上。
///
/// 现在：拉到新配置 → 先放 [pending]（不生效）→ 弹面板列出变更 → 用户点「应用」
/// 才真正落盘生效；点「暂不更新」则保持原样，且**记住这个版本不再骚扰**。
///
/// **首次安装例外**：本机没有任何生效配置时直接应用，不弹窗。
/// 否则第一次启动就弹一个「配置更新」，用户完全不知道这是什么。
///
/// ## 设计原则
///
/// 1. **默认值写死在代码里**（[defaults]）—— 网络失败/配置缺失/解析异常全部回退。
/// 2. **本地持久化** —— 拉到并确认后存 prefs，离线可用。
/// 3. **TTL 6 小时** —— 避免每次启动都请求。
/// 4. **只读** —— 只能改数值/开关，不能注入代码。
/// 5. **白名单键** —— 只接受 [defaults] 里声明过的键。
///
/// ## 可逆性
///
/// 删本文件 + 移除 `load()` 调用 = 回到代码里的硬编码默认值（铁律 10）。
class RemoteConfig {
  RemoteConfig._();
  static final RemoteConfig instance = RemoteConfig._();

  static const String endpoint =
      'https://chuanyunyunzang.art/xy-sources/config.json';
  static const String _prefsKey = 'xy_remote_config';
  static const String _prefsAt = 'xy_remote_config_at';
  static const String _prefsDeclined = 'xy_remote_config_declined';
  static const Duration _ttl = Duration(hours: 6);
  static const Duration _timeout = Duration(seconds: 10);

  /// [XY] v0.1.43：冷启动检查的**最小间隔**（防抖）。
  ///
  /// 冷启动现在总是拉一次配置（和「冷启动查新版本」同一思路），
  /// 但连续重启（调试、崩溃恢复、切账号）会把请求打得很密。
  /// 5 分钟内重复启动直接复用上次结果 —— 配置本身是 500 字节的 JSON，
  /// 5 分钟足够新鲜，也够挡住无意义的重复请求。
  static const Duration _coldStartMinGap = Duration(minutes: 5);

  /// 代码里的默认值 —— 配置缺失时用它，也是「配置写错」时的最后防线。
  static const Map<String, Object> defaults = <String, Object>{
    // 下载
    'download.segmentCount': 4,
    'download.maxConcurrentSegments': 2,
    'download.maxRouteAttempts': 5,
    'download.probeBytes': 65536,
    'download.probeTimeoutMs': 12000,
    // 取链
    'fetch.searchBudgetMs': 6000,
    'fetch.sourceBudgetMs': 8000,
    'fetch.searchLimit': 20,
    // 播放
    'playback.maxAbnormalRetries': 3,
    'stall.minPositionSec': 45,
    'stall.minBufferedHeadroomMs': 10000,
    /// [XY] v0.1.45：**调试用**强制换源位置（毫秒）。0 = 关闭。
    ///
    /// ## 为什么需要它
    ///
    /// 卡顿换源依赖「播放速率降到 50% 以下 + 缓冲余量不足」两个条件同时成立。
    /// 正常网络下缓冲动辄 50+ 秒，而断网又会让播放器直接报错停止
    /// （`platformPlaying == false`，整段逻辑跳过）—— 实测断网 55 秒都打不动它。
    ///
    /// 设成非 0 后，播放到该位置会**无条件触发一次** `_handleCdnStall()`，
    /// 跳过速率/缓冲判定。这样能直接验证换源本身是否正确：
    /// · 播放位置有没有保留
    /// · 新 URL 取链是否成功
    /// · 用户是否真的「无感」
    ///
    /// **默认 0（关闭），只用于调试。**
    'stall.debugForceStallAfterMs': 0,
    // 导入
    'import.timeoutMs': 20000,
  };

  Map<String, Object> _values = Map<String, Object>.from(defaults);
  bool _loaded = false;
  PendingConfigUpdate? _pending;

  bool get loaded => _loaded;

  /// 待用户确认的更新；null 表示没有。
  PendingConfigUpdate? get pending => _pending;

  /// 拉取并检查是否有新配置。
  ///
  /// [force] 为 true 时按「冷启动」节奏检查（5 分钟防抖），否则按 6 小时 TTL。
  ///
  /// - **首次安装**（无本机生效配置）：直接应用，返回 null
  /// - **有变更且未被拒绝过**：存入 [pending]，返回它（调用方负责弹面板）
  /// - 无变更 / 已拒绝过 / 拉取失败 / 未到节流时间：返回 null
  Future<PendingConfigUpdate?> load({bool force = false}) async {
    final sw = Stopwatch()..start();
    try {
      final prefs = await SharedPreferences.getInstance();

      // 1. 先用已生效的缓存（立即生效，不等网络）
      final cachedRaw = prefs.getString(_prefsKey);
      final isFirstRun = cachedRaw == null || cachedRaw.isEmpty;
      if (!isFirstRun) {
        _mergeJson(cachedRaw);
        _loaded = true;
      }

      // 2. 判断是否该请求
      //
      // 两档节流：
      //   · 冷启动（[force]=true）→ 只要距上次超过 [_coldStartMinGap] 就拉，
      //     和「冷启动查新版本」同一思路 —— 用户重启 App 就是想拿到最新的。
      //   · 常规调用 → 走 [_ttl]（6 小时），避免前台反复进设置页就打请求。
      if (!isFirstRun) {
        final at = prefs.getInt(_prefsAt) ?? 0;
        final age = DateTime.now().millisecondsSinceEpoch - at;
        final limit =
            force ? _coldStartMinGap.inMilliseconds : _ttl.inMilliseconds;
        if (age < limit) return null;
      }

      // 3. 拉新的
      final fresh = await _fetch();
      sw.stop();
      if (fresh == null) {
        XyEvent.log('config.load', {
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'cached': !isFirstRun,
        });
        return null;
      }

      // 4. 解析出变更集（与当前生效值比）
      final incoming = _parse(fresh);
      final changes = <ConfigChange>[];
      for (final e in incoming.entries) {
        if (_values[e.key] != e.value) {
          changes.add(ConfigChange(
            key: e.key,
            label: kConfigLabels[e.key] ?? e.key,
            from: _values[e.key],
            to: e.value,
          ));
        }
      }

      XyEvent.log('config.load', {
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'firstRun': isFirstRun,
        'changed': changes.length,
        'keys': changes.take(6).map((c) => c.key).join(','),
      });

      // 5. 首次安装：直接应用，不打扰
      if (isFirstRun) {
        _values = incoming;
        _loaded = true;
        await prefs.setString(_prefsKey, fresh);
        await prefs.setInt(_prefsAt, DateTime.now().millisecondsSinceEpoch);
        XyEvent.log('config.applied', {'reason': 'first_run', 'keys': incoming.length});
        return null;
      }

      // 6. 无变更：刷新时间戳即可
      if (changes.isEmpty) {
        await prefs.setInt(_prefsAt, DateTime.now().millisecondsSinceEpoch);
        return null;
      }

      // 7. 用户拒绝过的同一份配置 → 不再打扰
      final declined = prefs.getString(_prefsDeclined) ?? '';
      if (declined.isNotEmpty && declined == fresh) {
        XyEvent.log('config.pending', {'skipped': 'declined', 'changed': changes.length});
        return null;
      }

      // 8. 有待确认更新：**不落盘**，等用户点头
      _pending = PendingConfigUpdate(
        raw: fresh,
        changes: changes,
        fetchedAt: DateTime.now(),
      );
      XyEvent.log('config.pending', {
        'changed': changes.length,
        'keys': changes.take(6).map((c) => c.key).join(','),
      });
      return _pending;
    } catch (e) {
      debugPrint('[RemoteConfig] 加载失败（用默认值）: $e');
      XyEvent.log('config.load', {
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'errType': e.runtimeType.toString(),
      });
      return null;
    }
  }

  /// 用户点了「应用」：落盘并生效。
  Future<void> confirmPending() async {
    final p = _pending;
    if (p == null) return;
    try {
      _values = _parse(p.raw);
      _loaded = true;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, p.raw);
      await prefs.setInt(_prefsAt, DateTime.now().millisecondsSinceEpoch);
      await prefs.remove(_prefsDeclined);
      _pending = null;
      XyEvent.log('config.applied', {
        'reason': 'user_confirm',
        'changed': p.changes.length,
      });
    } catch (e) {
      debugPrint('[RemoteConfig] 应用失败: $e');
    }
  }

  /// 用户点了「暂不更新」：记住这份配置，下次不再弹。
  Future<void> declinePending() async {
    final p = _pending;
    if (p == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsDeclined, p.raw);
      await prefs.setInt(_prefsAt, DateTime.now().millisecondsSinceEpoch);
      _pending = null;
      XyEvent.log('config.applied', {
        'reason': 'user_decline',
        'changed': p.changes.length,
      });
    } catch (e) {
      debugPrint('[RemoteConfig] 记录拒绝失败: $e');
    }
  }

  Future<String?> _fetch() async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final req = await client.getUrl(Uri.parse(endpoint));
      req.headers.set('User-Agent', 'XingYuanMusic-Config');
      final resp = await req.close().timeout(_timeout);
      if (resp.statusCode != 200) return null;
      final text = await resp.transform(const Utf8Decoder()).join();
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 解析为 `a.b.c` 扁平键值（只接受 [defaults] 声明过的键）。
  Map<String, Object> _parse(String raw) {
    final result = Map<String, Object>.from(defaults);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return result;
      void walk(Map<dynamic, dynamic> m, String prefix) {
        for (final e in m.entries) {
          final key = prefix.isEmpty ? '${e.key}' : '$prefix.${e.key}';
          final v = e.value;
          if (v is Map) {
            walk(v, key);
          } else if (v is num || v is bool || v is String) {
            if (defaults.containsKey(key)) result[key] = v as Object;
          }
        }
      }

      walk(decoded, '');
    } catch (e) {
      debugPrint('[RemoteConfig] 解析失败（用默认值）: $e');
    }
    return result;
  }

  void _mergeJson(String raw) {
    _values = _parse(raw);
  }

  int getInt(String key) {
    final v = _values[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
    final d = defaults[key];
    return d is int ? d : 0;
  }

  double getDouble(String key) {
    final v = _values[key];
    if (v is num) return v.toDouble();
    final d = defaults[key];
    return d is num ? d.toDouble() : 0;
  }

  bool getBool(String key) {
    final v = _values[key];
    if (v is bool) return v;
    final d = defaults[key];
    return d is bool ? d : false;
  }

  Duration getDuration(String key) =>
      Duration(milliseconds: getInt(key));

  /// 调试用：当前生效的全部键值。
  Map<String, Object> get snapshot => Map<String, Object>.unmodifiable(_values);
}
