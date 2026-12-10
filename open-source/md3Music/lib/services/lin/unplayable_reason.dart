// [Luolin] T-038 / PRD F-009 不可用原因与点击引导。
//
// 现状缺口：`PlayerProvider.linFailureOf(songId)` 已有失败文本，但：
//   ① 列表项从不展示（用户只看到「点了没反应」）；
//   ② 文本是自由字符串，没有统一分类；
//   ③ 没有「多次点击才引导」——第一次点就给弹窗会很烦，永远不给又像坏了。
//
// 本文件只做两件事（纯逻辑，可单测）：
//   · `UnplayableReason`：把失败码/存活等级/账号态归一到 6 类可读原因；
//   · `TapGuideService`：同会话点击计数 + 分级强度 + 负向记忆（用户说不用就再不打扰）。
//
// 铁律 10（可逆）：删本文件 + 移除两处调用即回到「点了没反应」原状。
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'luolin_source_service.dart';

/// 不可播放原因（PRD F-009 明确要求 6 类 + 未知兜底）。
enum UnplayableReason {
  kugouRemoved,      // 酷狗已下架
  removedFromPlaylist, // 已从歌单移除
  needVip,           // 需要会员
  needAccount,       // 需登录账号X
  allSourcesGone,    // 全源失联
  networkError,      // 网络异常
  unknown;           // 其它

  String get label => switch (this) {
    UnplayableReason.kugouRemoved => '酷狗已下架',
    UnplayableReason.removedFromPlaylist => '已从歌单移除',
    UnplayableReason.needVip => '需要会员',
    UnplayableReason.needAccount => '需登录账号',
    UnplayableReason.allSourcesGone => '全源失联',
    UnplayableReason.networkError => '网络异常',
    UnplayableReason.unknown => '暂不可用',
  };

  /// 落雪失败码 → 原因。
  static UnplayableReason fromFailKind(LinFailKind? kind) => switch (kind) {
    LinFailKind.net => UnplayableReason.networkError,
    LinFailKind.rate => UnplayableReason.networkError,
    LinFailKind.srv => UnplayableReason.allSourcesGone,
    LinFailKind.auth => UnplayableReason.needAccount,
    LinFailKind.right => UnplayableReason.needVip,
    LinFailKind.gone => UnplayableReason.kugouRemoved,
    LinFailKind.deviceUnsupported => UnplayableReason.unknown,
    LinFailKind.none => UnplayableReason.allSourcesGone,
    null => UnplayableReason.unknown,
  };

  /// 从既有自由文本兜底推断（供尚未改造的旧数据用）。
  static UnplayableReason fromLegacyText(String? text) {
    final t = (text ?? '').trim();
    if (t.isEmpty) return UnplayableReason.unknown;
    if (t.contains('下架')) return UnplayableReason.kugouRemoved;
    if (t.contains('移除')) return UnplayableReason.removedFromPlaylist;
    if (t.contains('会员') || t.contains('权益')) return UnplayableReason.needVip;
    if (t.contains('登录')) return UnplayableReason.needAccount;
    if (t.contains('网络')) return UnplayableReason.networkError;
    if (t.contains('失联') || t.contains('取链失败')) return UnplayableReason.allSourcesGone;
    return UnplayableReason.unknown;
  }
}

/// 点击引导强度。
enum TapGuideLevel { silent, hint, sheet }

/// 同会话点击计数 + 负向记忆。
/// 规则（PRD F-009）：第 1 次静默，第 2 次轻提示，第 3 次起弹引导 sheet；长按直接看原因。
class TapGuideService {
  TapGuideService._();
  static final TapGuideService instance = TapGuideService._();

  static const String _keyDeclined = 'unplayable_declined';
  /// [Luolin] 上限：否则用户每点一次「不再提示」就永久多一条，只增不减。
  /// 超出丢最旧的（Set 无顺序，故维护插入顺序表）。
  static const int maxDeclined = 500;

  final Map<String, int> _counts = <String, int>{};
  final Set<String> _declined = <String>{};
  /// 插入顺序（用于超上限时丢最旧的）。
  final List<String> _declinedOrder = <String>[];
  bool _declinedLoaded = false;

  Future<void> _ensureDeclined() async {
    if (_declinedLoaded) return;
    _declinedLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final loaded = prefs.getStringList(_keyDeclined) ?? const <String>[];
      _declined.addAll(loaded);
      _declinedOrder
        ..clear()
        ..addAll(loaded);
    } catch (e) {
      debugPrint('[TapGuide] 读取负向记忆失败(忽略): $e');
    }
  }

  /// 用户选择「不用了」：永久记住，之后不再提示（但原因标签仍显示）。
  Future<void> decline(String songId) async {
    if (songId.isEmpty) return;
    await _ensureDeclined();
    if (_declined.add(songId)) _declinedOrder.add(songId);
    // 超上限：丢最旧的（保留最近的决定）
    while (_declinedOrder.length > maxDeclined) {
      final old = _declinedOrder.removeAt(0);
      _declined.remove(old);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_keyDeclined, _declinedOrder);
    } catch (e) {
      debugPrint('[TapGuide] 写入负向记忆失败(忽略): $e');
    }
  }

  Future<bool> isDeclined(String songId) async {
    await _ensureDeclined();
    return _declined.contains(songId);
  }

  /// 记一次点击并返回该给的引导强度。已选择「不用」的直接静默。
  Future<TapGuideLevel> onTap(String songId) async {
    if (songId.isEmpty) return TapGuideLevel.silent;
    await _ensureDeclined();
    if (_declined.contains(songId)) return TapGuideLevel.silent;
    final n = (_counts[songId] ?? 0) + 1;
    _counts[songId] = n;
    if (n <= 1) return TapGuideLevel.silent;
    if (n == 2) return TapGuideLevel.hint;
    return TapGuideLevel.sheet;
  }

  /// 当前会话次数（调试/测试用）。
  int tapCount(String songId) => _counts[songId] ?? 0;

  @visibleForTesting
  Future<void> debugReset() async {
    _counts.clear();
    _declined.clear();
    _declinedOrder.clear();
    _declinedLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyDeclined);
    } catch (_) {}
  }
}