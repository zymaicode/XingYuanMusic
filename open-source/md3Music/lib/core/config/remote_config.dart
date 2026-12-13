import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/xy_event.dart';

/// [XY] v0.1.35：远程配置下发。
///
/// ## 解决什么问题
///
/// 过去调一个参数（下载并发 2→4、探测超时 12s→8s、取链预算 8s→4s）都要发版：
/// 改代码 → 构建 3 分钟 → CI 12 分钟 → 用户手动更新。改一个数字要半小时以上。
///
/// 而这类「参数调优」恰恰是最高频的改动。
///
/// ## 设计原则
///
/// 1. **默认值写死在代码里**（[defaults]）—— 网络失败、配置缺失、解析异常，
///    全部回退默认值，绝不让配置问题影响启动。
/// 2. **本地持久化**—— 拉到一次就存 prefs，之后离线也能用同一份。
/// 3. **TTL 6 小时**—— 避免每次启动都请求，也保证改动半天内生效。
/// 4. **只读**—— 配置只能改数值/开关，不能注入代码（安全边界）。
///
/// ## 能力边界（必须清楚）
///
/// ✅ 能改：并发数、超时、重试次数、探测块大小、平台列表、功能开关
/// ❌ 不能改：UI 布局、业务逻辑、新增功能
///
/// ## 可逆性
///
/// 删本文件 + 移除 `load()` 调用 = 全部回到代码里的硬编码默认值（铁律 10）。
class RemoteConfig {
  RemoteConfig._();
  static final RemoteConfig instance = RemoteConfig._();

  static const String endpoint =
      'https://chuanyunyunzang.art/xy-sources/config.json';
  static const String _prefsKey = 'xy_remote_config';
  static const String _prefsAt = 'xy_remote_config_at';
  static const Duration _ttl = Duration(hours: 6);
  static const Duration _timeout = Duration(seconds: 10);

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
    // 导入
    'import.timeoutMs': 20000,
  };

  Map<String, Object> _values = Map<String, Object>.from(defaults);
  bool _loaded = false;

  bool get loaded => _loaded;

  /// 从 prefs + 网络加载配置。任何异常都静默回退默认值。
  Future<void> load({bool force = false}) async {
    final sw = Stopwatch()..start();
    try {
      final prefs = await SharedPreferences.getInstance();

      // 1. 先用上次缓存的（立即生效，不等网络）
      final cachedRaw = prefs.getString(_prefsKey);
      if (cachedRaw != null && cachedRaw.isNotEmpty) {
        _mergeJson(cachedRaw);
        _loaded = true;
      }

      // 2. 未到 TTL 就不请求
      if (!force) {
        final at = prefs.getInt(_prefsAt) ?? 0;
        final age = DateTime.now().millisecondsSinceEpoch - at;
        if (age < _ttl.inMilliseconds && cachedRaw != null) return;
      }

      // 3. 拉新的
      final fresh = await _fetch();
      sw.stop();
      if (fresh == null) {
        // 拉取失败：如实记录（这是「配置层是否健康」的唯一信号）
        XyEvent.log('config.load', {
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'cached': cachedRaw != null,
        });
        return;
      }
      final before = Map<String, Object>.from(_values);
      _mergeJson(fresh);
      _loaded = true;
      await prefs.setString(_prefsKey, fresh);
      await prefs.setInt(_prefsAt, DateTime.now().millisecondsSinceEpoch);
      // 记录这次改动了哪几个键 —— 验证「改配置是否真的生效」
      final changed = <String>[];
      for (final k in _values.keys) {
        if (before[k] != _values[k]) changed.add(k);
      }
      XyEvent.log('config.load', {
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'changed': changed.length,
        'keys': changed.take(6).join(','),
      });
    } catch (e) {
      debugPrint('[RemoteConfig] 加载失败（用默认值）: $e');
      XyEvent.log('config.load', {
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'errType': e.runtimeType.toString(),
      });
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

  /// 把嵌套 JSON 拍平成 `a.b.c` 键，与 [defaults] 同构。
  void _mergeJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return;
    void walk(Map<dynamic, dynamic> m, String prefix) {
      for (final e in m.entries) {
        final key = prefix.isEmpty ? '${e.key}' : '$prefix.${e.key}';
        final v = e.value;
        if (v is Map) {
          walk(v, key);
        } else if (v is num || v is bool || v is String) {
          // 只接受 defaults 里已声明的键 —— 防止配置里塞未知项
          if (defaults.containsKey(key)) _values[key] = v as Object;
        }
      }
    }

    walk(decoded, '');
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
