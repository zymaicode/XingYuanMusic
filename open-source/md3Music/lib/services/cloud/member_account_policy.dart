// [Luolin] T-037 剩余 / PRD §18.2-2 酷狗成员的账号归属与灰化判定。
//
// 背景：落雪成员是**设备资产**（换账号照常能播）；酷狗成员是**账号资产**。
// 切账号后，别的账号的酷狗成员必须灰化并说明原因，否则用户只会看到「点了没反应」。
//
// 三条规则（按优先级，纯函数可测）：
//   ① 当前未登录 → 所有酷狗成员不可播：'需登录账号'；
//   ② 成员记录了归属且 ≠ 当前账号 → '需登录账号X'；
//   ③ 成员无归属记录（老数据/游客期收藏）→ 跟随当前账号，**不灰化**（避免升级后误伤）。
//
// 铁律 10（可逆）：删本文件 + 移除调用即回到「不做成员级归属判断」。
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum MemberAccess {
  /// 可用（当前账号就能播）。
  ok,
  /// 需要登录（当前没有账号）。
  needsLogin,
  /// 该成员属于另一个账号。
  needsOtherAccount;

  bool get blocked => this != MemberAccess.ok;
}

class MemberAccountPolicy {
  MemberAccountPolicy._();

  static const String guestAccount = 'local:guest';

  /// currentAccount 形如 `kg:<uid>` 或 `local:guest`。
  ///
  /// **关键约束（吃过亏）**：本判定只回答「这个成员是否**已知**属于别的账号」。
  /// 绝不能因为"当前未登录"就给所有酷狗歌曲打标签——那会让发现页/搜索结果每首歌
  /// 都挂上红色「需登录账号」，是纯噪声（用户本来也知道没登录）。
  /// 因此**无归属记录一律放行**，只有 hint 非空且 ≠ 当前账号才灰化。
  static MemberAccess decide({
    required String currentAccount,
    String? memberHint,
  }) {
    final cur = currentAccount.trim();
    final hint = (memberHint ?? '').trim();
    if (hint.isEmpty || hint == cur) return MemberAccess.ok;
    // hint 属于别的账号（登出时 cur 是 guest，同样走这条）
    return MemberAccess.needsOtherAccount;
  }

  /// 展示用原因标签。
  static String label(
    MemberAccess access, {
    String? memberHint,
    required String currentAccount,
  }) {
    switch (access) {
      case MemberAccess.ok:
        return '';
      case MemberAccess.needsLogin:
        // 保留该态供未来使用；当前判定不会返回它（见 decide 的注释）
        return '需登录账号';
      case MemberAccess.needsOtherAccount:
        final hint = (memberHint ?? '').trim();
        final uid = hint.startsWith('kg:') ? hint.substring(3) : hint;
        return uid.isEmpty ? '需登录其他账号' : '需登录账号' + uid;
    }
  }
}

/// 酷狗成员的账号归属记录（songId → kg:<uid>）。
/// 只记**元数据**，不含歌单内容；上限 500 条，超出丢最旧。
class MemberAccountStore {
  MemberAccountStore._();
  static const String _key = 'member_account_hints';
  static const int maxEntries = 500;

  static final Map<String, String> _map = <String, String>{};
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final s in prefs.getStringList(_key) ?? const <String>[]) {
        final i = s.indexOf('|');
        if (i > 0 && i < s.length - 1) {
          _map[s.substring(0, i)] = s.substring(i + 1);
        }
      }
    } catch (e) {
      debugPrint('[MemberAccount] 读取失败(忽略): $e');
    }
  }

  static String? hintOf(String songId) => _map[songId];

  /// 收藏/加入时记录归属；无账号或已是同一归属则不写。
  static Future<void> record(String songId, String account) async {
    if (songId.isEmpty) return;
    final acc = account.trim();
    if (acc.isEmpty || acc == MemberAccountPolicy.guestAccount) return;
    await load();
    if (_map[songId] == acc) return;
    _map[songId] = acc;
    await _persist();
  }

  static Future<void> _persist() async {
    try {
      if (_map.length > maxEntries) {
        final keep = _map.entries.toList().sublist(_map.length - maxEntries);
        _map
          ..clear()
          ..addEntries(keep);
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
          _key, _map.entries.map((e) => e.key + '|' + e.value).toList());
    } catch (e) {
      debugPrint('[MemberAccount] 写入失败(忽略): $e');
    }
  }

  /// [Luolin] T-039 强化：容量超限时裁到指定条数。返回裁掉多少条。
  static Future<int> trimTo(int keep) async {
    await load();
    if (_map.length <= keep) return 0;
    final entries = _map.entries.toList();
    final removed = entries.length - keep;
    _map
      ..clear()
      ..addEntries(entries.sublist(entries.length - keep));
    await _persist();
    debugPrint('[MemberAccount] 裁剪 ' + removed.toString() + ' 条');
    return removed;
  }

  @visibleForTesting
  static Future<void> debugReset() async {
    _map.clear();
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }
}