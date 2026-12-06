// [Luolin] 导入源审计日志（T-045 / TRD §22.3「导入/更新/删除写 audit_log」）。
//
// 存储：SharedPreferences 环形缓冲（保留最近 200 条），条目为单行 JSON。
// 内容只记「谁在什么时候对哪个源做了什么」+ 体积/哈希摘要，**不记歌曲内容与个人信息**
// （铁律 3 脱敏）。铁律 10：删除本文件 + 移除调用点即回到无审计原状。
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum LinAuditAction { importFile, importUrl, update, enable, disable, delete, reject }

extension LinAuditLabel on LinAuditAction {
  String get label => switch (this) {
    LinAuditAction.importFile => '文件导入',
    LinAuditAction.importUrl => '链接导入',
    LinAuditAction.update => '更新',
    LinAuditAction.enable => '启用',
    LinAuditAction.disable => '停用',
    LinAuditAction.delete => '删除',
    LinAuditAction.reject => '被拒绝',
  };
}

class LinSourceAudit {
  LinSourceAudit._();

  static const _key = 'lin_source_audit';
  static const int maxEntries = 200;

  /// 追加一条审计记录。失败不影响主流程（审计是旁路）。
  static Future<void> log(
    LinAuditAction action, {
    required String sourceId,
    String name = '',
    String? detail,
    int? sizeBytes,
    String? sha256,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_key) ?? <String>[];
      list.add(jsonEncode(<String, dynamic>{
        'at': DateTime.now().toIso8601String(),
        'action': action.name,
        'sourceId': sourceId,
        'name': name,
        if (detail != null && detail.isNotEmpty) 'detail': detail.length > 200 ? detail.substring(0, 200) : detail,
        if (sizeBytes != null) 'size': sizeBytes,
        if (sha256 != null && sha256.isNotEmpty) 'sha': sha256.length > 12 ? sha256.substring(0, 12) : sha256,
      }));
      // 环形裁剪：只保留最近 maxEntries 条
      final trimmed = list.length > maxEntries ? list.sublist(list.length - maxEntries) : list;
      await prefs.setStringList(_key, trimmed);
      debugPrint('[LinAudit] ${action.label} $sourceId ${name.isNotEmpty ? name : ''}');
    } catch (e) {
      debugPrint('[LinAudit] 写入失败(忽略): $e');
    }
  }

  /// 读最近记录（新的在后）。
  static Future<List<Map<String, dynamic>>> recent({int limit = 50}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_key) ?? <String>[];
      final slice = list.length > limit ? list.sublist(list.length - limit) : list;
      final out = <Map<String, dynamic>>[];
      for (final s in slice.reversed) {
        try { out.add(jsonDecode(s) as Map<String, dynamic>); } catch (_) {}
      }
      return out;
    } catch (_) {
      return const [];
    }
  }

  /// [Luolin] T-039 强化：容量超限时裁到指定条数（保留最近的）。返回裁掉多少条。
  static Future<int> trimTo(int keep) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_key) ?? <String>[];
      if (list.length <= keep) return 0;
      final removed = list.length - keep;
      await prefs.setStringList(_key, list.sublist(list.length - keep));
      debugPrint('[Audit] 裁剪 ' + removed.toString() + ' 条（保留 ' + keep.toString() + '）');
      return removed;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }
}