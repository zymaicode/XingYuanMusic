import '../../data/models/song.dart';

/// 洛林音源的短标签协议。
///
/// - 落雪音源：`lx` + 平台码，例如 `lxkg`、`lxkw`、`lxwy`
/// - 云渡音源：`yd` + 平台码，例如 `ydkg`、`ydkw`、`ydwy`
///
/// 仅负责 UI 展示，不修改内部持久化/播放 dispatcher 使用的 sourceTag 格式。
class XySourceLabels {
  XySourceLabels._();

  /// 把各引擎的平台/源标识归一成统一的小写平台码。
  static String platformCode(String? raw) {
    var value = (raw ?? '').trim().toLowerCase();
    if (value.contains(':')) value = value.split(':').last;
    value = value.replaceAll(
      RegExp(r'(musicclient|direct|source|music)$'),
      '',
    );
    switch (value) {
      case 'kg':
      case 'kugou':
        return 'kg';
      case 'kw':
      case 'kuwo':
        return 'kw';
      case 'wy':
      case 'netease':
      case 'cloudmusic':
      case 'neteasecloud':
        return 'wy';
      case 'mg':
      case 'migu':
        return 'mg';
      case 'tx':
      case 'qq':
      case 'qqmusic':
      case 'tencent':
        return 'tx';
      case 'bd':
      case 'baidu':
        return 'bd';
      case '5s':
      case '5sing':
      case 'fivesing':
        return '5s';
      case 'qianqian':
        return 'qm';
      case 'soda':
        return 'sd';
      case 'streetvoice':
        return 'sv';
      case 'bilibili':
        return 'bl';
      case 'apple':
        return 'ap';
      case 'spotify':
        return 'sp';
      default:
        return value.length > 4 ? value.substring(0, 4) : value;
    }
  }

  static String lxTag(String? platform) => 'lx' + platformCode(platform);

  static String yunduTag(String? platform) => 'yd' + platformCode(platform);

  /// 云渡引擎返回的 sourceId（如 KuwoDirect / MiguSource / FiveSingMusicClient）
  /// 直接转成云渡源标签。
  static String yunduSourceTag(String source) => yunduTag(source);

  /// 解析 Song.sourceTag 为新展示标签；null/空仍返回 null（官方酷狗默认不显示徽章）。
  static String? displayTagForSourceTag(String? sourceTag) {
    final raw = (sourceTag ?? '').trim();
    if (raw.isEmpty) return null;
    final parts = raw.split(':').where((e) => e.trim().isNotEmpty).toList();
    if (parts.isEmpty) return raw;
    final prefix = parts.first.toLowerCase();
    if (prefix == 'lin' || prefix == 'lx') {
      final platform = parts.length >= 3 ? parts[2] : parts[1];
      return lxTag(platform);
    }
    if (prefix == 'yd' || prefix == 'yundu' || prefix == 'musicdl' || prefix == 'md') {
      final platform = parts.length >= 2 ? parts.last : '';
      return yunduTag(platform.isEmpty ? 'kw' : platform);
    }
    return raw;
  }

  /// 歌曲列表徽章用：只展示非默认来源，保持原有“官方酷狗不显示”的行为。
  static String? songTag(Song song) => displayTagForSourceTag(song.sourceTag);
}
