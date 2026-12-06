import '../lin/lin_url_probe.dart';

/// [XY] URL 内容级探测 —— **薄委托层**
///
/// ## 为什么是委托而不是实现
///
/// 本项目与 ll music 同源同构，`lib/services/lin/` 已整体复用其 30 个文件。
/// 原先我在这里重写了一遍探测逻辑，属于重复造轮子。
///
/// 现在改为直接委托 `LinUrlProbe`（ll music 经大量实战验证的实现）。
///
/// ## 保留本层的原因
///
/// 1. 我方调用点已经接在 `xy_scheduler.dart` 里，不破坏现有接线
/// 2. 保持三态语义（true/false/null），ll music 用 `LinProbeResult`
/// 3. 便于将来在委托层加我方特有逻辑
class XyUrlProbe {
  XyUrlProbe._();
  static final XyUrlProbe instance = XyUrlProbe._();

  /// 探测 URL 是否真能播。
  ///
  /// 返回：
  /// - `true`  确认可用
  /// - `false` 确认不可用
  /// - `null`  无法判定（超时/异常）—— 调用方应按「可用」处理，不误伤慢源
  Future<bool?> probe(String url) async {
    try {
      final r = await LinUrlProbe.instance.probe(url);
      return r.ok;
    } catch (_) {
      // ll music 的实现抛异常 = 无法判定
      return null;
    }
  }
}
