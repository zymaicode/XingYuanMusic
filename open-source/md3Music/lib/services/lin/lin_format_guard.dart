// [Luolin] T-057/T-062 候选硬过滤——设备解码能力守卫。
//
// 解决什么问题：取链只按「源声明的音质」选档，完全不看「这台设备能不能解」。
// 后果链：设备不支持 flac24bit → 取到 24bit → 解码失败 → **记为该源失败** →
// 连续 3 次熔断一个本来好用的源 → 之后所有歌都少一个源。
// 这类误判 analyze/单测都发现不了，只有真机撞上特定格式才暴露。
//
// 策略：**fail-open**。探测快照缺失、格式不在表里、位深未知 —— 一律视为「可解码」，
// 不因为信息不足就把候选全过滤掉（否则一次探测失败会导致完全没歌可播）。
// 只有**探测明确说 unsupported** 才判不可解码。
//
// 铁律 10（可逆）：删本文件 + 移除两处调用即回到「不看设备能力」原状。
import 'package:flutter/foundation.dart';

import '../../core/services/audio_decoder_capabilities.dart';

class LinFormatGuard {
  LinFormatGuard._();

  static AudioDecoderCapabilitySnapshot? _snapshot;

  /// 启动时预热一次（读的是本地缓存快照，不触发重新探测）。
  static Future<void> warmUp() async {
    try {
      _snapshot = await AudioDecoderCapabilityStore().load();
      debugPrint('[LinFormat] 解码能力快照: '
          '${_snapshot == null ? '无（按 fail-open 放行）' : '${_snapshot!.byFormat.length} 种格式'}');
    } catch (e) {
      debugPrint('[LinFormat] 读取解码能力失败(忽略): $e');
    }
  }

  @visibleForTesting
  static void debugSetSnapshot(AudioDecoderCapabilitySnapshot? s) => _snapshot = s;

  /// 需要检查的格式；返回 null 表示压缩格式（MP3/AAC 等），无需检查。
  static String? requiredFormat(String quality) {
    final q = quality.toLowerCase();
    if (q.contains('flac24') || q == 'hires' || q == 'hires24') return 'FLAC';
    if (q == 'flac') return 'FLAC';
    if (q == 'ape') return 'APE';
    if (q == 'wav') return 'WAV';
    return null; // 128k / 320k / hq / sq …
  }

  /// 该音质需要的位深（仅无损有意义）。
  static DecoderBitDepth? requiredBitDepth(String quality) {
    final q = quality.toLowerCase();
    if (q.contains('flac24') || q == 'hires' || q == 'hires24') return DecoderBitDepth.bit24;
    if (q == 'flac') return DecoderBitDepth.bit16;
    return null;
  }

  /// 设备能否解码该音质：true=能，false=明确不能，**null=未知（按能处理）**。
  static bool? canDecode(String quality) {
    final fmt = requiredFormat(quality);
    if (fmt == null) return true; // 压缩格式全设备支持
    final snap = _snapshot;
    if (snap == null) return null; // 无快照 → 未知
    final cap = snap.byFormat[fmt];
    if (cap == null) return null; // 表里没这个格式 → 未知
    final depth = requiredBitDepth(quality);
    if (depth == null) return cap.hasHardware || true;
    final support = cap.bitDepths[depth] ?? DecoderBitDepthSupport.unknown;
    switch (support) {
      case DecoderBitDepthSupport.supported: return true;
      case DecoderBitDepthSupport.unsupported: return false;
      case DecoderBitDepthSupport.unknown: return null; // 三态契约：未知不能塌成不支持
    }
  }

  /// 按设备能力把请求音质降级到能解的最高档。
  /// 例：请求 flac24bit 但设备只到 flac → 返回 flac；再不行 → 320k。
  static String downgrade(String quality) {
    final ok = canDecode(quality);
    if (ok != false) return quality; // true 或未知都不动
    final q = quality.toLowerCase();
    if (q.contains('flac24') || q == 'hires' || q == 'hires24') {
      if (canDecode('flac') != false) return 'flac';
      return '320k';
    }
    if (q == 'flac') return '320k';
    if (q == 'wav' || q == 'ape') return '320k';
    return quality;
  }
}