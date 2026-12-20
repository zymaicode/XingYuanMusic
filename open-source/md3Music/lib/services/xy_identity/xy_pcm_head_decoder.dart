import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'xy_identity_models.dart';

/// 平台曲首 PCM 解码结果（单声道 Int16）。
class XyPcmHead {
  final int sampleRate;
  final Int16List samples;
  final int? decodedMs;

  const XyPcmHead({
    required this.sampleRate,
    required this.samples,
    this.decodedMs,
  });

  PcmAudio toPcmAudio() => PcmAudio(sampleRate: sampleRate, samples: samples);
}

/// 曲首 PCM 解码器。
///
/// 复用 Android 已注册的 automix_analysis 原生通道，不新增编解码依赖；
/// 非 Android 或解码失败返回 null，由调用方保持元数据结论。
class XyPcmHeadDecoder {
  final MethodChannel? _channel;
  final Future<dynamic> Function(MethodCall call)? _handler;

  XyPcmHeadDecoder()
    : _channel = const MethodChannel('com.md3music.md3music/automix_analysis'),
      _handler = null;

  /// 测试构造器：注入 MethodCall handler，不触碰真实平台通道。
  XyPcmHeadDecoder.forTest({
    required Future<dynamic> Function(MethodCall call) onCall,
  }) : _channel = null,
       _handler = onCall;

  Future<XyPcmHead?> decodeHead(
    String url, {
    int windowMs = 40000,
    Map<String, String> headers = const <String, String>{},
  }) async {
    if (url.trim().isEmpty) return null;
    final channel = _channel;
    final handler = _handler;
    if (channel != null && !Platform.isAndroid) return null;
    final args = <String, dynamic>{
      'uri': url,
      'windowMs': windowMs,
      if (headers.isNotEmpty) 'headers': headers,
    };
    try {
      final dynamic raw = handler != null
          ? await handler(MethodCall('decodeHead', args))
          : await channel!.invokeMethod<Map<dynamic, dynamic>>(
              'decodeHead',
              args,
            );
      if (raw is! Map) return null;
      final sr = raw['sampleRate'];
      final pcm = raw['pcm'];
      final decodedMs = raw['decodedMs'];
      if (sr is! int || sr <= 0 || pcm is! Uint8List || pcm.isEmpty) {
        return null;
      }
      final samples = PcmAudio.fromInt16Le(pcm, sampleRate: sr).samples;
      return XyPcmHead(
        sampleRate: sr,
        samples: samples,
        decodedMs: decodedMs is int ? decodedMs : null,
      );
    } catch (_) {
      return null;
    }
  }
}
