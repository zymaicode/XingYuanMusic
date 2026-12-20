import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/data/models/song.dart';
import 'package:md3music/services/musicdl/musicdl_models.dart';
import 'package:md3music/services/xy_identity/xy_song_identity_adapter.dart';

void main() {
  test('Song 与 MusicDlTrack 适配为统一输入', () {
    const song = Song(
      id: 'kg-1',
      title: '晴天',
      artist: '周杰伦',
      album: '叶惠美',
      duration: Duration(seconds: 124),
      sourceTag: 'lx:kg:kg',
    );
    final a = XySongIdentityAdapter.fromSong(song);
    expect(a.title, '晴天');
    expect(a.artists, '周杰伦');
    expect(a.durationMs, 124000);
    expect(a.sourceTag, 'lx:kg:kg');
    expect(a.sourceTrackId, 'kg-1');

    const track = MusicDlTrack(
      source: 'MiguMusicClient',
      platform: 'migu',
      identifier: '60090200',
      title: '晴天',
      artist: '周杰伦',
      durationSec: 125,
    );
    final b = XySongIdentityAdapter.fromMusicDlTrack(track);
    expect(b.durationMs, 125000);
    expect(b.sourceTag, 'yd:MiguMusicClient:migu');
    expect(b.sourceTrackId, '60090200');
  });

  test('时长为 0 时转为 null，避免把未知时长当成 0ms', () {
    const song = Song(
      id: 's',
      title: '晴天',
      artist: '周杰伦',
      album: '',
      duration: Duration.zero,
    );
    expect(XySongIdentityAdapter.fromSong(song).durationMs, isNull);
    const track = MusicDlTrack(
      source: 'MiguMusicClient',
      platform: 'migu',
      identifier: 'i',
      title: '晴天',
      artist: '周杰伦',
      durationSec: 0,
    );
    expect(XySongIdentityAdapter.fromMusicDlTrack(track).durationMs, isNull);
  });
}
