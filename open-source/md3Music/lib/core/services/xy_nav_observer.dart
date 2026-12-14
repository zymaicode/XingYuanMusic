import 'package:flutter/widgets.dart';

import '../services/xy_event.dart';

/// [XY] v0.1.49：全局导航观察者 —— **一处覆盖所有页面**的生命周期埋点。
///
/// ## 为什么用 Observer 而不是逐页加
///
/// 项目有 60+ 个模块页（player / search / album / artist / settings / playlist …）。
/// 逐页在 `initState` / `dispose` 手写 `pageOpen` / `pageClose` 会有三个问题：
///   1. **必然漏**（新加页面不会记得补）
///   2. **时长算不准**（`dispose` 在路由动画结束后才跑，比用户感知多几百毫秒）
///   3. 页面重名互相覆盖
///
/// `NavigatorObserver` 的 `didPush` / `didPop` 在**路由层面**触发，天然覆盖所有
/// 通过 Navigator 打开的页面，且能拿 `route.settings.name` 作为稳定标识。
///
/// ## 覆盖率边界（必须清楚）
///
/// 只覆盖 **Navigator 路由**。以下不会触发：
/// · Tab 内切换（同页面内 IndexedStack，没有路由变化）
/// · 弹窗 / BottomSheet（用 `showDialog` 的 route 会触发，但 name 多为空）
/// · 页面内部状态变化
///
/// 这些由各模块自己的 `action` 埋点补。
class XyNavObserver extends NavigatorObserver {
  XyNavObserver();

  /// 当前路由名 → 进入时间（用于算停留时长）。
  static final Map<String, Stopwatch> _openAt = <String, Stopwatch>{};

  static String _name(Route<dynamic>? route) {
    final n = route?.settings.name;
    if (n == null || n.isEmpty) {
      // 匿名路由：用类型名兜底，仍能区分「某个对话框 vs 某个页面」
      return route.runtimeType.toString();
    }
    // 去掉可能带进来的参数（`/detail?id=3` → `/detail`）
    final q = n.indexOf('?');
    return q < 0 ? n : n.substring(0, q);
  }

  void _enter(Route<dynamic>? route, String kind) {
    final name = _name(route);
    final sw = Stopwatch()..start();
    _openAt[name] = sw;
    XyEvent.pageOpen(name, from: kind);
  }

  void _leave(Route<dynamic>? route) {
    final name = _name(route);
    final sw = _openAt.remove(name);
    XyEvent.pageClose(name, ms: sw?.elapsedMilliseconds);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _enter(route, 'push');
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _leave(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _leave(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _leave(oldRoute);
    _enter(newRoute, 'replace');
  }
}
