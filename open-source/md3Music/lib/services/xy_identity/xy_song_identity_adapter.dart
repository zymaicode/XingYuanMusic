import '../../data/models/song.dart';
import '../musicdl/musicdl_models.dart';
import 'xy_identity_models.dart';

/// 把现有应用模型适配为纯域 [SongIdentityInput]。
///
/// 只做字段搬运，不做身份判定；候选池/搜索/歌词接入时统一复用这里，
/// 避免各链路重复解释 Song 字段。
class XySongIdentityAdapter {
  XySongIdentityAdapter._();

  static SongIdentityInput fromSong(Song song) {
    final ms = song.duration.inMilliseconds;
    return SongIdentityInput(
      title: song.title,
      artists: song.artist,
      durationMs: ms > 0 ? ms : null,
      sourceTag: song.sourceTag,
      sourceTrackId: song.id,
    );
  }

  static SongIdentityInput fromMusicDlTrack(MusicDlTrack track) {
    final sec = track.durationSec;
    return SongIdentityInput(
      title: track.title,
      artists: track.artist,
      durationMs: sec > 0 ? sec * 1000 : null,
      sourceTag: 'yd:${track.source}:${track.platform}',
      sourceTrackId: track.identifier,
    );
  }
}
