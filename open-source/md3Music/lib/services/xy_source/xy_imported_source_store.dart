import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../xy_governance/xy_source_validator.dart';

/// [XY] 用户导入的音源管理
///
/// ## 为什么需要（对比 ll music 的核心差距）
///
/// md3Music 原来只有内置的 7 个源（asset）。
/// 用户遇到「所有源都失效」时，**无路可走**。
///
/// ll music 的 `luolin_source_pool_page` 支持：
///   - 从文件导入
///   - 从 URL 导入
///   - 启停 / 排序 / 删除
///   - 信任分级
///
/// 本服务提供导入与持久化的**数据层**，UI 由治理页承载。
///
/// ## 为什么不做文件选择
///
/// `file_picker` 是额外依赖（含原生插件），增加构建复杂度。
/// 改用**粘贴文本** + **URL 导入**，覆盖绝大多数真实场景：
///
/// | 场景 | 支持 |
/// | --- | --- |
/// | 从论坛/群里复制的脚本 | ✅ 粘贴 |
/// | GitHub Raw 链接 | ✅ URL |
/// | 本地 .js 文件 | ⚠️ 需先打开复制内容 |
///
/// ## 存储
///
/// `<AppSupport>/xy_sources/imported/<id>.js`
/// 元信息：`<AppSupport>/xy_sources/imported/index.json`
///
/// ## 可逆性
/// 删除本文件 + 移除调用 = 回到只有内置源。
class XyImportedSourceStore {
  XyImportedSourceStore._();
  static final XyImportedSourceStore instance = XyImportedSourceStore._();

  static const String _dirName = 'xy_sources';
  static const String _subDir = 'imported';
  static const String _indexFile = 'index.json';

  final Map<String, XyImportedSource> _entries = <String, XyImportedSource>{};
  bool _loaded = false;

  /// 已导入的源列表（按用户排序）。
  List<XyImportedSource> get all {
    final list = _entries.values.toList();
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  /// 已启用的源（供加载链使用）。
  List<XyImportedSource> get enabled =>
      all.where((s) => s.enabled).toList(growable: false);

  /// 加载索引。
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _indexPath();
      if (!await f.exists()) return;
      final raw = jsonDecode(await f.readAsString());
      if (raw is! Map) return;
      final list = raw['sources'];
      if (list is! List) return;
      for (final e in list) {
        if (e is! Map) continue;
        final s = XyImportedSource.fromJson(Map<String, dynamic>.from(e));
        if (s != null) _entries[s.id] = s;
      }
      debugPrint('[XyImport] 已加载 ' + _entries.length.toString() + ' 个导入源');
    } catch (e) {
      debugPrint('[XyImport] 加载失败: ' + e.toString());
    }
  }

  /// 从文本导入。
  ///
  /// 返回导入结果；失败时 error 说明原因。
  Future<XyImportResult> importFromText(String text, {String? label}) async {
    // 1. 校验脚本合法性（复用已有校验器）
    final v = XySourceValidator.validate(text);
    if (!v.ok) {
      return XyImportResult.fail(v.errors.join('; '));
    }

    // 2. 生成稳定 id（脚本内容哈希前 12 位）
    final id = _hashId(text);
    if (_entries.containsKey(id)) {
      return XyImportResult.fail('该源已导入过');
    }

    // 3. 落盘
    try {
      final dir = await _importDir();
      if (!await dir.exists()) await dir.create(recursive: true);
      await File(dir.path + '/' + id + '.js').writeAsString(text);

      final entry = XyImportedSource(
        id: id,
        name: label ?? v.name ?? '未命名源',
        sizeBytes: utf8.encode(text).length,
        importedAt: DateTime.now(),
        enabled: true,
        sortOrder: _entries.length,
      );
      _entries[id] = entry;
      await _persist();

      debugPrint('[XyImport] 导入成功: ' + entry.name + ' (' + id + ')');
      return XyImportResult.ok(entry);
    } catch (e) {
      return XyImportResult.fail('写入失败: ' + e.toString());
    }
  }

  /// 从 URL 导入。
  Future<XyImportResult> importFromUrl(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return XyImportResult.fail('请输入 http(s) 链接');
    }

    try {
      final res = await http
          .get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) {
        return XyImportResult.fail('下载失败: HTTP ' + res.statusCode.toString());
      }
      final text = utf8.decode(res.bodyBytes, allowMalformed: true);
      if (text.trim().isEmpty) {
        return XyImportResult.fail('下载内容为空');
      }
      return importFromText(text);
    } on TimeoutException {
      return XyImportResult.fail('下载超时');
    } catch (e) {
      return XyImportResult.fail('下载异常: ' + e.toString());
    }
  }

  /// 读取某源的脚本正文。
  Future<String?> readScript(String id) async {
    try {
      final f = await _scriptPath(id);
      if (!await f.exists()) return null;
      return await f.readAsString();
    } catch (e) {
      debugPrint('[XyImport] 读取失败: ' + e.toString());
      return null;
    }
  }

  /// 启用/停用。
  Future<void> setEnabled(String id, bool enabled) async {
    final e = _entries[id];
    if (e == null) return;
    _entries[id] = e.copyWith(enabled: enabled);
    await _persist();
  }

  /// 删除源。
  Future<void> remove(String id) async {
    _entries.remove(id);
    try {
      final f = await _scriptPath(id);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    await _persist();
  }

  /// 调整顺序（用于「排序即权重」）。
  Future<void> reorder(List<String> orderedIds) async {
    for (var i = 0; i < orderedIds.length; i++) {
      final e = _entries[orderedIds[i]];
      if (e != null) _entries[orderedIds[i]] = e.copyWith(sortOrder: i);
    }
    await _persist();
  }

  // ---------- 内部 ----------

  String _hashId(String text) {
    // 简单稳定哈希（不引入 crypto 依赖）
    var h = 0;
    for (final c in utf8.encode(text)) {
      h = (h * 31 + c) & 0x7FFFFFFF;
    }
    return h.toRadixString(16).padLeft(12, '0');
  }

  Future<Directory> _baseDir() async {
    final base = await getApplicationSupportDirectory();
    return Directory(base.path + '/' + _dirName);
  }

  Future<Directory> _importDir() async {
    final base = await _baseDir();
    return Directory(base.path + '/' + _subDir);
  }

  Future<File> _indexPath() async {
    final base = await _baseDir();
    return File(base.path + '/' + _indexFile);
  }

  Future<File> _scriptPath(String id) async {
    final dir = await _importDir();
    return File(dir.path + '/' + id + '.js');
  }

  Future<void> _persist() async {
    try {
      final f = await _indexPath();
      final dir = f.parent;
      if (!await dir.exists()) await dir.create(recursive: true);
      await f.writeAsString(
        jsonEncode({'sources': all.map((e) => e.toJson()).toList()}),
      );
    } catch (e) {
      debugPrint('[XyImport] 保存失败: ' + e.toString());
    }
  }
}

/// 一个导入的源。
class XyImportedSource {
  final String id;
  final String name;
  final int sizeBytes;
  final DateTime importedAt;
  final bool enabled;
  final int sortOrder;

  const XyImportedSource({
    required this.id,
    required this.name,
    required this.sizeBytes,
    required this.importedAt,
    this.enabled = true,
    this.sortOrder = 0,
  });

  XyImportedSource copyWith({bool? enabled, int? sortOrder}) {
    return XyImportedSource(
      id: id,
      name: name,
      sizeBytes: sizeBytes,
      importedAt: importedAt,
      enabled: enabled ?? this.enabled,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'sizeBytes': sizeBytes,
    'importedAt': importedAt.toIso8601String(),
    'enabled': enabled,
    'sortOrder': sortOrder,
  };

  static XyImportedSource? fromJson(Map<String, dynamic> j) {
    try {
      return XyImportedSource(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        sizeBytes: (j['sizeBytes'] as num?)?.toInt() ?? 0,
        importedAt:
            DateTime.tryParse((j['importedAt'] ?? '').toString()) ??
            DateTime.now(),
        enabled: j['enabled'] != false,
        sortOrder: (j['sortOrder'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}

/// 导入结果。
class XyImportResult {
  final bool ok;
  final XyImportedSource? source;
  final String? error;

  const XyImportResult({required this.ok, this.source, this.error});

  factory XyImportResult.ok(XyImportedSource s) =>
      XyImportResult(ok: true, source: s);
  factory XyImportResult.fail(String e) => XyImportResult(ok: false, error: e);
}
