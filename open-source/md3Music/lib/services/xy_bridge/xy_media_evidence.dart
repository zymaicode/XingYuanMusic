// [XY] Android track metadata describes the encoded input, not speaker output.
class XyMediaEvidence {
  const XyMediaEvidence(this.codec, this.bitrate, this.sampleRate);
  final String codec;
  final int bitrate;
  final int sampleRate;

  static XyMediaEvidence? read(Map<String, dynamic>? data) {
    if (data == null || data['hasData'] != true) return null;
    final codec = data['codec']?.toString().trim().toUpperCase();
    const known = {
      'MP3',
      'AAC',
      'OPUS',
      'VORBIS',
      'AMR',
      'FLAC',
      'ALAC',
      'APE',
    };
    if (codec == null || !known.contains(codec)) return null;
    int number(String key) {
      final value = data[key];
      return value is int && value > 0 ? value : 0;
    }

    return XyMediaEvidence(codec, number('bitrate'), number('sampleRate'));
  }

  bool get lossless => const {'FLAC', 'ALAC', 'APE'}.contains(codec);

  String? correction(String reported) {
    if (lossless) {
      // A FLAC container alone does not prove a 24-bit master.
      return reported == 'flac' ? null : '无损音质';
    }
    if (reported == 'unknown' ||
        reported == 'flac' ||
        reported == 'flac24bit' ||
        reported == 'viper_tape' ||
        (reported == '320k' && bitrate > 0 && bitrate < 300000)) {
      return bitrate > 0 ? '$codec ${(bitrate / 1000).round()} kbps' : codec;
    }
    return null;
  }
}
