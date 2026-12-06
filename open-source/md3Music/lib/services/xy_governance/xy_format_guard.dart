import '../lin/lin_format_guard.dart';

/// [XY] 设备解码能力守卫 —— **薄委托层**
///
/// 本项目与 ll music 同源同构，`LinFormatGuard` 已是经过实战验证的实现
/// （ll music 注释记录了真实误伤案例：设备不支持 flac24bit → 取到 24bit
/// → 解码失败 → 记为该源失败 → 连续 3 次熔断一个本来好用的源）。
///
/// 本层只做三态语义对齐：ll music 返回 `bool?`，我们同样返回 `bool?`。
class XyFormatGuard {
  XyFormatGuard._();
  static final XyFormatGuard instance = XyFormatGuard._();

  /// 预热解码能力快照（fail-open：无快照则全部放行）。
  Future<void> warmUp() => LinFormatGuard.warmUp();

  /// 该音质需要的格式（null = 压缩格式，无需检查）。
  String? requiredFormat(String quality) =>
      LinFormatGuard.requiredFormat(quality);

  /// 设备能否解码该音质。
  ///
  /// - `true`  能
  /// - `false` 明确不能
  /// - `null`  未知（按「能」处理）
  bool? canDecode(String quality) => LinFormatGuard.canDecode(quality);

  /// 按设备能力把请求音质降级到能解的最高档。
  String downgrade(String quality) {
    if (LinFormatGuard.canDecode(quality) != false) return quality;
    final q = quality.toLowerCase();
    if (q.contains('flac24') || q == 'hires') {
      if (LinFormatGuard.canDecode('flac') != false) return 'flac';
      return '320k';
    }
    if (q == 'flac' || q == 'wav' || q == 'ape') return '320k';
    return quality;
  }

  /// 该音质是否需要跳过（确认不可解码）。
  bool shouldSkip(String quality) => LinFormatGuard.canDecode(quality) == false;
}
