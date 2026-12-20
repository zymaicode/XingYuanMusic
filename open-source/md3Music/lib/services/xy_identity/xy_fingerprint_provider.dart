import 'xy_audio_fingerprint.dart';
import 'xy_identity_models.dart';
import 'xy_pcm_head_decoder.dart';

/// 音频 URL → 声学指纹的抽象入口，便于测试与未来服务端实现替换。
abstract interface class XyAudioFingerprintProvider {
  Future<AudioFingerprint?> fingerprintFromUrl(
    String url, {
    int windowMs = 40000,
    Map<String, String> headers = const <String, String>{},
  });
}

/// 端侧实现：复用 Android automix_analysis 原生 PCM 解码 + 纯 Dart 指纹提取。
class XyPcmAudioFingerprintProvider implements XyAudioFingerprintProvider {
  final XyPcmHeadDecoder decoder;
  final XyAudioFingerprintExtractor extractor;

  XyPcmAudioFingerprintProvider({
    XyPcmHeadDecoder? decoder,
    this.extractor = const XyAudioFingerprintExtractor(),
  }) : decoder = decoder ?? XyPcmHeadDecoder();

  @override
  Future<AudioFingerprint?> fingerprintFromUrl(
    String url, {
    int windowMs = 40000,
    Map<String, String> headers = const <String, String>{},
  }) async {
    final head = await decoder.decodeHead(
      url,
      windowMs: windowMs,
      headers: headers,
    );
    if (head == null) return null;
    return extractor.extract(head.toPcmAudio());
  }
}
