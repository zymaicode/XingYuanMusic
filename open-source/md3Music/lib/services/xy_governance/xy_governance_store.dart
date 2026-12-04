import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'xy_format_guard.dart';
import 'xy_health_matrix.dart';
import 'xy_source_blocklist.dart';

/// [XY] 治理层持久化
///
/// ## 为什么必须持久化
///
/// 健康度矩阵只在内存里的话：
///   1. 每次重启所有历史归零 —— 毒源（如 changqing）会被反复尝试，每次卡死
///   2. 用户永远学不到「哪个源好用」—— 每次都是白纸
///
/// 持久化之后：
///   - 好的源越用越靠前
///   - 毒源一次标记，永久跳过
///
/// ## 文件位置
///
/// `<AppSupport>/xy_governance/health.json`
///
/// ## 写入策略
///
/// - 内存更新立即生效（不加锁，不阻塞播放）
/// - 磁盘写入 **防抖 3 秒**（避免每次取址都写盘）
/// - App 退出时强制 flush
///
/// ## 可逆性
/// 删除本文件 + 移除 load/markDirty 调用 = 回到纯内存。
class XyGovernanceStore {
  XyGovernanceStore._();
  static final XyGovernanceStore instance = XyGovernanceStore._();

  static const String _subDir = 'xy_governance';
  static const String _fileName = 'health.json';
  static const Duration _debounce = Duration(seconds: 3);

  Timer? _writeTimer;
  bool _loaded = false;

  final XyHealthMatrix _matrix = XyHealthMatrix.instance;

  /// 启动时调用：从磁盘恢复健康度。
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;

    // [XY] 主动探活 Rust（不依赖业务数据积累）
    XyHealthMatrix.warmUp();
    // [XY] 预热解码能力快照（fail-open：无快照则全部放行）
    await XyFormatGuard.instance.warmUp();
    // [XY] 加载歌曲×源负反馈
    await XySourceBlocklist.instance.load();
    try {
      final f = await _file();
      if (!await f.exists()) {
        debugPrint('[XyGov] 无历史数据，从零开始');
        return;
      }
      final text = await f.readAsString();
      if (text.isEmpty) return;
      final json = jsonDecode(text);
      if (json is Map<String, dynamic>) {
        _matrix.restore(json);
        // [XY] 校验历史毒源标记：如果有成功记录却仍被标记毒源，说明是旧逻辑残留，自动解除
        _selfHealPoisoned();
        debugPrint('[XyGov] 已恢复健康度');
      }
    } catch (e) {
      debugPrint('[XyGov] 加载失败（忽略）: ' + e.toString());
    }
  }

  /// 自愈：清理不合理的毒源标记。
  ///
  /// 判定依据：如果某源有任何 (源×平台) 组合存在成功记录（ok > 0），
  /// 却仍在 poisoned 集合里，说明是旧版永久毒化逻辑的残留 —— 解除。
  ///
  /// 正常情况：永久毒化只应在源完全不可用时出现，不该有成功记录。
  void _selfHealPoisoned() {
    try {
      final json = _matrix.export();
      final poisoned = (json['poisoned'] as List?) ?? [];
      if (poisoned.isEmpty) return;

      final cells = json['cells'] as Map? ?? {};
      final healed = <String>[];
      for (final src in poisoned) {
        final name = src.toString();
        var hasSuccess = false;
        for (final key in cells.keys) {
          if (key.toString().startsWith(name + '|')) {
            final c = cells[key] as Map?;
            if (((c?['ok'] as num?)?.toInt() ?? 0) > 0) {
              hasSuccess = true;
              break;
            }
          }
        }
        if (hasSuccess) {
          _matrix.clearPoison(name);
          healed.add(name);
        }
      }
      if (healed.isNotEmpty) {
        debugPrint('[XyGov] 自愈：解除误标记的毒源 ' + healed.join(', '));
        unawaited(flush());
      }
    } catch (e) {
      debugPrint('[XyGov] 自愈失败: ' + e.toString());
    }
  }

  /// 标记有变更，触发防抖写盘。
  void markDirty() {
    _writeTimer?.cancel();
    _writeTimer = Timer(_debounce, () {
      unawaited(flush());
    });
  }

  /// 立即写盘（App 退出前调用）。
  Future<void> flush() async {
    _writeTimer?.cancel();
    _writeTimer = null;
    try {
      final f = await _file();
      final parent = f.parent;
      if (!await parent.exists()) await parent.create(recursive: true);
      await f.writeAsString(jsonEncode(_matrix.export()));
      debugPrint('[XyGov] 已保存');
    } catch (e) {
      debugPrint('[XyGov] 保存失败: ' + e.toString());
    }
  }

  /// 清除历史（调试/重置用）。
  Future<void> clear() async {
    try {
      final f = await _file();
      if (await f.exists()) await f.delete();
      debugPrint('[XyGov] 已清除');
    } catch (e) {
      debugPrint('[XyGov] 清除失败: ' + e.toString());
    }
  }

  Future<File> _file() async {
    final base = await getApplicationSupportDirectory();
    return File(base.path + '/' + _subDir + '/' + _fileName);
  }

  /// 治理层摘要（设置页展示用）。
  String summary() {
    final lines = _matrix
        .dump()
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();
    return lines.isEmpty ? '暂无数据' : lines.join('\n');
  }
}
