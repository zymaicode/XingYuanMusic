// [Luolin] T-056 搜索交互策略（TRD §29）。
//
// 四个细节各自防一种坑：
//   · 防抖 → 输入法每敲一个字母就发一次请求，服务端限流、结果乱序；
//   · 去重 → 同一源内重复条目（多平台并集时常见）；**跨源绝不合并**（R35：同名不同源是两条）；
//   · 全源入口 → 用户主动要「搜干净一点」，但每会话限 1 次（全源搜索成本高）；
//   · 着色预算 → 只探首屏前 N 条；探全部会把配额与电量打光，且用户根本看不到第 80 条。
//
// 纯逻辑，可单测。铁律 10：删本文件 + 移除调用即回到原状。
import '../../data/models/song.dart';

class SearchInteractionPolicy {
  SearchInteractionPolicy._();

  /// 输入防抖（TRD §29 明确 300ms）。
  static const Duration debounce = Duration(milliseconds: 300);

  /// 首屏着色预算：只预探测这么多条。
  static const int prescreenBudget = 15;

  /// 着色任务总时长上限（超出就停，剩余等滚动再补）。
  static const Duration prescreenTotalBudget = Duration(seconds: 6);

  /// 全源搜索每会话可用次数。
  static const int fullSearchQuotaPerSession = 1;

  /// 源内按 `id` 去重（保留首次出现顺序）；**不跨源合并**。
  static List<Song> dedupeWithinSource(List<Song> songs) {
    final seen = <String>{};
    final out = <Song>[];
    for (final s in songs) {
      final key = '${s.sourceTag ?? ''}|${s.id}';
      if (seen.add(key)) out.add(s);
    }
    return out;
  }

  /// 选出要着色的下标：按顺序取前 [prescreenBudget] 条。
  static List<int> prescreenIndexes(int total) {
    final n = total < prescreenBudget ? total : prescreenBudget;
    return List<int>.generate(n, (i) => i);
  }
}

/// 会话级「全源搜索」配额（每会话限 1 次，进程内计数）。
class FullSearchQuota {
  int _used = 0;
  int get used => _used;
  bool get available => _used < SearchInteractionPolicy.fullSearchQuotaPerSession;
  /// 消费一次，返回是否成功（已用完返回 false）。
  bool consume() {
    if (!available) return false;
    _used++;
    return true;
  }
  void reset() => _used = 0;
}