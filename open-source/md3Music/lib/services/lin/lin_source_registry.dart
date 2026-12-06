// [Luolin] 导入源注册表（T-055 / TRD §22.3「更新」与「审计」的数据基础）。
//
// 为什么需要：脚本文件本身只有头部元信息，**没有 updateUrl**（实测 fish/星海 均无；
// 上游 LX Music 的更新来自社区源列表而非脚本自声明）。因此「能否检查更新」取决于
// **用户当初从哪里导入的** —— 只有链接导入才有可回访地址。
//
// 存储：SharedPreferences JSON map，key=sourceId，value={sourceUrl, sha256, version,
// size, name, importedAt}。只存元数据，不存脚本正文（正文仍在文件里）。
// 铁律 10：删除本文件 + 移除调用点即回到「无注册表」原状。
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LinSourceRecord {
  final String sourceId;
  /// 链接导入时的来源地址；文件导入为空 —— 空表示「无法检查更新」。
  final String sourceUrl;
  final String name;
  final String version;
  final int sizeBytes;
  final String sha256;
  final DateTime importedAt;
  const LinSourceRecord({
    required this.sourceId,
    this.sourceUrl = '',
    this.name = '',
    this.version = '',
    this.sizeBytes = 0,
    this.sha256 = '',
    required this.importedAt,
  });

  bool get canCheckUpdate => sourceUrl.isNotEmpty;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'sourceId': sourceId,
    'sourceUrl': sourceUrl,
    'name': name,
    'version': version,
    'size': sizeBytes,
    'sha': sha256,
    'at': importedAt.millisecondsSinceEpoch,
  };

  static LinSourceRecord fromJson(Map<String, dynamic> j) => LinSourceRecord(
    sourceId: j['sourceId']?.toString() ?? '',
    sourceUrl: j['sourceUrl']?.toString() ?? '',
    name: j['name']?.toString() ?? '',
    version: j['version']?.toString() ?? '',
    sizeBytes: (j['size'] is num) ? (j['size'] as num).toInt() : 0,
    sha256: j['sha']?.toString() ?? '',
    importedAt: DateTime.fromMillisecondsSinceEpoch(
      (j['at'] is num) ? (j['at'] as num).toInt() : 0),
  );
}

class LinSourceRegistry {
  LinSourceRegistry._();
  static const _key = 'lin_source_registry';

  static Future<Map<String, LinSourceRecord>> loadAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return <String, LinSourceRecord>{};
      final map = jsonDecode(raw);
      if (map is! Map) return <String, LinSourceRecord>{};
      final out = <String, LinSourceRecord>{};
      map.forEach((k, v) {
        if (v is Map) {
          final r = LinSourceRecord.fromJson(Map<String, dynamic>.from(v));
          if (r.sourceId.isNotEmpty) out[r.sourceId] = r;
        }
      });
      return out;
    } catch (e) {
      debugPrint('[LinRegistry] 读取失败(忽略): $e');
      return <String, LinSourceRecord>{};
    }
  }

  static Future<LinSourceRecord?> get(String sourceId) async {
    final all = await loadAll();
    return all[sourceId];
  }

  static Future<void> record(LinSourceRecord rec) async {
    try {
      final all = await loadAll();
      all[rec.sourceId] = rec;
      await _persist(all);
    } catch (e) {
      debugPrint('[LinRegistry] 写入失败(忽略): $e');
    }
  }

  static Future<void> remove(String sourceId) async {
    try {
      final all = await loadAll();
      if (all.remove(sourceId) != null) await _persist(all);
    } catch (e) {
      debugPrint('[LinRegistry] 删除失败(忽略): $e');
    }
  }

  static Future<void> _persist(Map<String, LinSourceRecord> all) async {
    final prefs = await SharedPreferences.getInstance();
    final map = <String, dynamic>{};
    for (final e in all.entries) { map[e.key] = e.value.toJson(); }
    await prefs.setString(_key, jsonEncode(map));
  }
}