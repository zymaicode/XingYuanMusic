import '../lin/unplayable_reason.dart';

/// [XY] 不可播放原因 —— **薄委托层**
///
/// 复用 ll music 的 `UnplayableReason`（149 行，6 类 + 兜底）。
///
/// ll music 的观察：列表项从不展示失败原因，用户只看到「点了没反应」。
/// 分类的意义：会员问题不该重试，网络问题该重试。
enum XyUnplayableReason {
  needVip('需要会员', false),
  needAccount('需登录账号', false),
  kugouRemoved('已下架', false),
  allSourcesGone('全源失联', true),
  networkError('网络异常', true),
  deviceUnsupported('设备不支持', false),
  unknown('暂不可用', true);

  final String label;
  final bool retryable;

  const XyUnplayableReason(this.label, this.retryable);

  /// 从失败字符串推断类型。
  static XyUnplayableReason fromText(String? text) {
    final r = UnplayableReason.fromLegacyText(text);
    switch (r) {
      case UnplayableReason.needVip:
        return XyUnplayableReason.needVip;
      case UnplayableReason.needAccount:
        return XyUnplayableReason.needAccount;
      case UnplayableReason.kugouRemoved:
        return XyUnplayableReason.kugouRemoved;
      case UnplayableReason.removedFromPlaylist:
        return XyUnplayableReason.kugouRemoved;
      case UnplayableReason.networkError:
        return XyUnplayableReason.networkError;
      case UnplayableReason.allSourcesGone:
        return XyUnplayableReason.allSourcesGone;
      case UnplayableReason.unknown:
        return XyUnplayableReason.unknown;
    }
  }
}
