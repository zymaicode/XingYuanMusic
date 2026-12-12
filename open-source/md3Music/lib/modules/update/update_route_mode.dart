import 'package:shared_preferences/shared_preferences.dart';

/// [XY] v0.1.25：更新下载的线路选择策略。
///
/// ## 为什么从「智能分流」改成「用户自选」
///
/// v0.1.13 做了线路实时择优（EWMA 评分 + 段级选线）。实测下来问题在于：
/// **开局探测严重低估速度**（真机日志：探测 15KB/s，实测 856KB/s，差 57 倍），
/// 于是评分板的初始值不可信，前几段经常选到慢线路。
///
/// 而用户比我们更清楚自己的网络：开了代理就该走直链，没开就该走镜像。
/// 与其猜，不如让他选。
///
/// ## 智能分流的代码没有删
///
/// `RouteScoreboard` / `ApkMirrorSelector.probeRoutes` 全部保留，
/// 把 [kSmartRouteSelection] 改回 `true` 即恢复。
const bool kSmartRouteSelection = false;

/// 用户可选的下载线路。
enum UpdateRouteMode {
  /// 直连 GitHub（开了代理时用它最快）。
  direct,

  /// 镜像加速（没开代理时用它最快）。
  mirror,
}

/// 当前线路模式（默认镜像加速 —— 国内不开代理的用户占多数）。
class UpdateRouteModeStore {
  UpdateRouteModeStore._();
  static final UpdateRouteModeStore instance = UpdateRouteModeStore._();

  static const String _key = 'xy_update_route_mode';

  UpdateRouteMode _cached = UpdateRouteMode.mirror;
  UpdateRouteMode get mode => _cached;

  Future<UpdateRouteMode> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == 'direct') {
        _cached = UpdateRouteMode.direct;
      } else if (raw == 'mirror') {
        _cached = UpdateRouteMode.mirror;
      }
    } catch (_) {}
    return _cached;
  }

  Future<void> set(UpdateRouteMode mode) async {
    _cached = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        mode == UpdateRouteMode.direct ? 'direct' : 'mirror',
      );
    } catch (_) {}
  }
}
