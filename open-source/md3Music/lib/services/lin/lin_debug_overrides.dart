// [Luolin] T-059 开发者调试覆盖（TRD §33）。
//
// 用途：不插真机、不改代码，就能把「源失败/风控/熔断」这些难复现的状态造出来——
// 否则每次都要靠等社区源自然挂掉才能验证灰化、切源、熔断这些路径。
//
// 只做**故障注入**与**调试开关**；清数据等破坏性操作在面板里直接调既有服务。
// 安全阀：默认关闭，且只在「调试模式」开启时生效（面板里显式打开）。
// 铁律 10（可逆）：删本文件 + 移除 resolve 里的一处判断即完全摘除。
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'luolin_source_service.dart';

class LinDebugOverrides {
  LinDebugOverrides._();
  static const String _keyEnabled = 'lin_debug_enabled';
  static const String _keyFaults = 'lin_debug_faults'; // 'scriptId=net,other=timeout'

  static bool _enabled = false;
  static final Map<String, String> _faults = <String, String>{};
  static bool _loaded = false;

  static bool get enabled => _enabled;
  static Map<String, String> get faults => Map.unmodifiable(_faults);

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _enabled = prefs.getBool(_keyEnabled) ?? false;
      final raw = prefs.getString(_keyFaults) ?? '';
      for (final part in raw.split(',')) {
        final kv = part.split('=');
        if (kv.length == 2 && kv[0].isNotEmpty) _faults[kv[0]] = kv[1];
      }
      if (_enabled) debugPrint('[Debug] 调试模式已开启，注入规则 ${_faults.length} 条');
    } catch (e) {
      debugPrint('[Debug] 读取调试配置失败(忽略): $e');
    }
  }

  static Future<void> setEnabled(bool value) async {
    _enabled = value;
    _loaded = true;
    if (!value) _faults.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyEnabled, value);
      await prefs.setString(_keyFaults, _encode());
    } catch (_) {}
    debugPrint('[Debug] 调试模式 = $value');
  }

  static String _encode() =>
      _faults.entries.map((e) => '${e.key}=${e.value}').join(',');

  /// 给某个脚本注入故障（值：net / gone / srv / rate / auth / right / empty）。
  static Future<void> setFault(String scriptId, String kind) async {
    if (scriptId.isEmpty) return;
    _faults[scriptId] = kind;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyFaults, _encode());
    } catch (_) {}
    debugPrint('[Debug] 注入 $scriptId -> $kind');
  }

  static Future<void> clearFaults() async {
    _faults.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyFaults, '');
    } catch (_) {}
  }

  /// 该脚本是否被注入故障；返回 LinFailKind（`empty` 返回 null 但标记 empty）。
  static LinFailKind? failKindFor(String scriptId) {
    if (!_enabled) return null;
    final kind = _faults[scriptId];
    if (kind == null || kind == 'empty') return null;
    return switch (kind) {
      'net' => LinFailKind.net,
      'gone' => LinFailKind.gone,
      'srv' => LinFailKind.srv,
      'rate' => LinFailKind.rate,
      'auth' => LinFailKind.auth,
      'right' => LinFailKind.right,
      _ => null,
    };
  }

  /// 该脚本是否被注入「返回空」（模拟上游无结果）。
  static bool emptiesFor(String scriptId) =>
      _enabled && _faults[scriptId] == 'empty';

  @visibleForTesting
  static Future<void> debugReset() async {
    _enabled = false;
    _faults.clear();
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyEnabled);
      await prefs.remove(_keyFaults);
    } catch (_) {}
  }
}