import 'package:flutter/foundation.dart';

import '../../core/services/audio_decoder_capabilities.dart';

/// [XY] 设备解码能力守卫
///
/// 参考 ll music 的 `lin_format_guard.dart`。
///
/// ## 解决什么问题
///
/// 取链只按「源声明的音质」选档，完全不看「这台设备能不能解」。
///
/// 后果链：
///
/// ```
/// 设备不支持 flac24bit
///   → 取到 24bit URL
///   → 解码失败
///   → 记为该源失败
///   → 连续 3 次熔断一个本来好用的源
///   → 之后所有歌都少一个源
/// ```
///
/// **这类误判 analyze/单测都发现不了，只有真机撞上特定格式才暴露。**
///
/// ## 策略：fail-open
///
/// 探测快照缺失、格式不在表里、位深未知 —— **一律视为可解码**。
///
/// 只有探测**明确说 unsupported** 才判不可解码。
///
/// 为什么：一次探测失败不该导致完全没歌可播。
///
/// ## 可逆性
/// 删本文件 + 移除调用点 = 回到「不看设备能力」原状。
class XyFormatGuard {
  XyFormatGuard._();
  static final XyFormatGuard instance = XyFormatGuard._();

  AudioDecoderCapabilitySnapshot? _snapshot;
  bool _tried = false;

  /// 启动时预热一次（读本地缓存快照，不触发重新探测）。
  Future<void> warmUp() async {
    if (_tried) return;
    _tried = true;
    try {
      _snapshot = await AudioDecoderCapabilityStore().load();
      if (_snapshot == null) {
        debugPrint('[XyFormat] 无解码能力快照（按 fail-open 全部放行）');
      } else {
        debugPrint(
          '[XyFormat] 解码能力快照: ' +
              _snapshot!.entries.length.toString() +
              ' 个解码器',
        );
      }
    } catch (e) {
      debugPrint('[XyFormat] 读取解码能力失败（忽略）: ' + e.toString());
    }
  }

  /// 需要检查的格式；返回 null 表示压缩格式，无需检查。
  String? requiredFormat(String quality) {
    final q = quality.toLowerCase();
    if (q.contains('flac24') || q == 'hires') return 'FLAC';
    if (q == 'flac') return 'FLAC';
    if (q == 'ape') return 'APE';
    if (q == 'wav') return 'WAV';
    return null; // 128k / 320k 等压缩格式
  }

  /// 该音质需要的位深（仅无损有意义）。
  DecoderBitDepth? requiredBitDepth(String quality) {
    final q = quality.toLowerCase();
    if (q.contains('flac24') || q == 'hires') return DecoderBitDepth.bit24;
    if (q == 'flac') return DecoderBitDepth.bit16;
    return null;
  }

  /// 设备能否解码该音质。
  ///
  /// - `true`  = 能
  /// - `false` = 明确不能
  /// - `null`  = 未知（按「能」处理）
  bool? canDecode(String quality) {
    final fmt = requiredFormat(quality);
    if (fmt == null) return true; // 压缩格式全设备支持

    final snap = _snapshot;
    if (snap == null) return null; // 无快照 → 未知

    final AudioDecoderFormatCapability? cap;
    try {
      cap = snap.byFormat[fmt];
    } catch (_) {
      return null;
    }
    if (cap == null) return null; // 表里没这个格式 → 未知

    final depth = requiredBitDepth(quality);
    if (depth == null) return null;

    final DecoderBitDepthSupport support;
    try {
      support = cap.bitDepths[depth] ?? DecoderBitDepthSupport.unknown;
    } catch (_) {
      return null;
    }

    switch (support) {
      case DecoderBitDepthSupport.supported:
        return true;
      case DecoderBitDepthSupport.unsupported:
        return false;
      case DecoderBitDepthSupport.unknown:
        return null; // 三态契约：未知不能塌成不支持
    }
  }

  /// 按设备能力把请求音质降级到能解的最高档。
  ///
  /// 例：请求 flac24bit 但设备只到 flac → 返回 flac；再不行 → 320k。
  String downgrade(String quality) {
    if (canDecode(quality) != false) return quality; // true 或未知都不动

    final q = quality.toLowerCase();
    if (q.contains('flac24') || q == 'hires') {
      if (canDecode('flac') != false) return 'flac';
      return '320k';
    }
    if (q == 'flac') return '320k';
    if (q == 'wav' || q == 'ape') return '320k';
    return quality;
  }

  /// 该音质是否需要跳过（确认不可解码）。
  bool shouldSkip(String quality) => canDecode(quality) == false;
}
