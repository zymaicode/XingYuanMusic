import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'xy_health_matrix.dart';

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
        debugPrint('[XyGov] 已恢复健康度');
      }
    } catch (e) {
      debugPrint('[XyGov] 加载失败（忽略）: ' + e.toString());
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
