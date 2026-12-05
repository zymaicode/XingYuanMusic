import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../xy_governance/xy_source_validator.dart';
import 'xy_imported_source_store.dart';
import 'xy_source_updater.dart';

/// [XY] 音源脚本管理器
///
/// 职责：按「缓存 → asset → 网络」的优先级给出脚本内容，
/// 并负责在启动时触发自更新。
///
/// 与落雪原生的对应关系：
///   落雪：脚本自带 checkUpdate → showUpdateAlert → 用户手动更新
///   我们：宿主主动拉取 → 静默更新缓存 → 下次加载即生效
///
/// 两条路互补：脚本自检用于「有更新时提醒」，宿主拉取保证「脚本挂了也能救回来」。
class XySourceManager {
  XySourceManager._();
  static final XySourceManager instance = XySourceManager._();

  /// 内置 asset 路径前缀
  static const String _assetPrefix = 'assets/lin/sources/';

  /// 已加载的源（name -> 脚本内容），避免重复 IO
  final Map<String, String> _loaded = <String, String>{};

  /// 启动时调用：后台刷新，不阻塞 UI。
  ///
  /// 失败静默 —— 更新是增强，不是必需。
  Future<void> warmUp() async {
    try {
      final n = await XySourceUpdater.instance.refreshAll();
      if (n > 0) debugPrint('[XySource] 启动刷新完成，更新 $n 个源');
    } catch (e) {
      debugPrint('[XySource] warmUp 失败（忽略）: $e');
    }
  }

  /// 取某个源的脚本内容。
  ///
  /// 顺序：内存缓存 → 磁盘缓存（自更新） → 内置 asset
  /// 全失败返回 null。
  Future<String?> load(String name) async {
    final hit = _loaded[name];
    if (hit != null) return hit;

    // [XY] 0. 用户导入的源优先（对比 ll music 的核心能力）
    //
    // 内置源失效时，用户导入的源是唯一出路。
    try {
      final imported = XyImportedSourceStore.instance;
      await imported.load();
      final match = imported.all.where((s) => s.id == name).toList();
      if (match.isNotEmpty && match.first.enabled) {
        final script = await imported.readScript(name);
        if (script != null && script.isNotEmpty) {
          final v = XySourceValidator.validate(script);
          if (v.ok) {
            debugPrint(
              '[XySource] ' +
                  name +
                  ' 来自用户导入（' +
                  script.length.toString() +
                  ' 字符）',
            );
            _loaded[name] = script;
            return script;
          }
          debugPrint('[XySource] ' + name + ' 导入源校验失败: ' + v.errors.join('; '));
        }
      }
    } catch (e) {
      debugPrint('[XySource] 读取导入源失败: ' + e.toString());
    }

    // 1. 磁盘缓存（自更新拉下来的最新版）
    final cached = await XySourceUpdater.instance.readCached(name);
    if (cached != null) {
      _loaded[name] = cached;
      debugPrint('[XySource] $name 来自磁盘缓存（${cached.length} 字符）');
      return cached;
    }

    // 2. 内置 asset 兜底
    try {
      final text = await rootBundle.loadString('$_assetPrefix$name.js');
      if (text.isNotEmpty) {
        // [XY] 加载前校验脚本合法性
        final validation = XySourceValidator.validate(text);
        if (!validation.ok) {
          debugPrint(
            '[XySource] ' + name + ' 校验失败: ' + validation.errors.join('; '),
          );
          return null;
        }
        debugPrint(
          '[XySource] ' + name + ' 校验通过（' + (validation.name ?? name) + '）',
        );
        _loaded[name] = text;
        debugPrint('[XySource] $name 来自 asset（${text.length} 字符）');
        return text;
      }
    } catch (e) {
      debugPrint('[XySource] $name asset 不存在: $e');
    }

    return null;
  }

  /// 强制重载（清内存缓存 + 重新拉取）。
  Future<int> reload({bool forceNetwork = true}) async {
    _loaded.clear();
    return XySourceUpdater.instance.refreshAll(force: forceNetwork);
  }

  /// 已缓存的源名（磁盘）
  Future<List<String>> cachedNames() => XySourceUpdater.instance.listCached();

  /// 清空缓存与内存。
  Future<void> clear() async {
    _loaded.clear();
    await XySourceUpdater.instance.clearCache();
  }
}
