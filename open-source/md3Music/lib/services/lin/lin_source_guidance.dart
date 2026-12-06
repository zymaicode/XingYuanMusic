// [Luolin] 导入引导判定（步3）。
//
// 为什么要单独抽出来：这是「要不要给用户看自救入口」的产品判断，必须可单测，
// 不能埋在 widget 里靠真机时序碰运气（巡检是异步的，UI 状态转瞬即逝）。
// 判定原则：
//   · 从未探测到任何可用组合 → 一定引导（用户完全无从下手）；
//   · 可用组合不足半数 → 引导（大面积失效，帮用户换源）；
//   · 过半可用 → 不打扰（多数能用就别在顶部堆提示）。
class LinSourceGuidance {
  LinSourceGuidance._();

  /// 可用组合占比低于此值才提示（严格小于 0.5，即 5/10 不提示、4/10 提示）。
  static const double threshold = 0.5;

  static bool needed({
    required int okCombos,
    required int totalCombos,
    required bool probedEmpty,
  }) {
    if (totalCombos <= 0) return false; // 连源都没有时走各自的空态，不叠加引导
    if (probedEmpty) return true;
    return okCombos < totalCombos * threshold;
  }

  /// 给用户看的原因文案（与判定同源，避免两处口径漂移）。
  static String reason({
    required int okCombos,
    required int totalCombos,
    required bool probedEmpty,
  }) {
    if (probedEmpty) return '还没有探测到可用音源';
    return '$totalCombos 个源×平台里只有 $okCombos 个可用';
  }
}