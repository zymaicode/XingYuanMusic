import 'dart:async';

import 'package:flutter/foundation.dart';

import '../lin/lin_source_blocklist.dart';
import '../lin/lin_format_guard.dart';

/// [XY] 治理层启动预热 —— **薄委托层**
///
/// ## 全面复用 ll music
///
/// 我原来的实现是自己写 `health.json` 持久化健康度矩阵。
/// ll music 的 `LinGovernanceDb`（179 行，SQLite）已经做得更完整：
///
/// | 能力 | 我原来的 | ll music 的 |
/// | --- | --- | --- |
/// | 健康度持久化 | ✅ 自写 JSON | ✅ SQLite |
/// | 健康趋势历史 | ❌ | ✅ `loadHealthHistory` |
/// | **直链缓存** | ❌ | ✅ `getCachedUrl`（25分钟 TTL + 提前60秒续期） |
/// | 存活等级 | ❌ | ✅ `saveLevel/loadInto` |
///
/// 所以我这个文件现在只负责「启动时预热各模块」，不再自己管持久化。
///
/// ## 可逆性
/// 删本文件 + 移除 load/markDirty 调用 = 回到无预热。
class XyGovernanceStore {
  XyGovernanceStore._();
  static final XyGovernanceStore instance = XyGovernanceStore._();

  bool _loaded = false;

  /// 启动预热：加载各模块的持久化状态。
  ///
  /// 由 `XyPlaybackBridge.ensureReady()` 在首次取链前调用。
  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      // 歌曲×源负反馈
      await LinSourceBlocklist.instance.load();
    } catch (e) {
      debugPrint('[XyGovernance] 加载负反馈失败: ' + e.toString());
    }
    try {
      // 设备解码能力快照（fail-open：无快照则全部放行）
      await LinFormatGuard.warmUp();
    } catch (e) {
      debugPrint('[XyGovernance] 预热解码能力失败: ' + e.toString());
    }
  }

  /// 兼容旧调用点：健康度已由 `LuolinSourceService` 内部管理，无需额外标记。
  void markDirty() {
    // 空实现：ll music 的健康度写在 LinSourceHealth 对象里，
    // 持久化由 LinGovernanceDb 负责，不需要调用方标记。
  }
}
