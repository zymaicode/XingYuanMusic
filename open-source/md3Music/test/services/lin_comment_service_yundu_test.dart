import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/data/models/song.dart';
import 'package:md3music/services/lin/lin_comment_service.dart';
import 'package:md3music/services/musicdl/musicdl_models.dart';

Song _ydSong(String platform, String source, {Map<String, dynamic> raw = const {}}) {
  final track = MusicDlTrack(
    source: source,
    platform: platform,
    identifier: 'track-123',
    title: '晴天',
    artist: '周杰伦',
    durationSec: 269,
    raw: raw,
  );
  return Song(
    id: 'track-123',
    title: '晴天',
    artist: '周杰伦',
    album: '叶惠美',
    duration: const Duration(seconds: 269),
    isOnline: true,
    sourceTag: 'yd:' + source + ':' + platform,
    yunduTrack: track.toJson(),
  );
}

void main() {
  test('maps Yundu platforms to lyric-free comment sources with IDs', () {
    final qq = _ydSong('qq', 'QQMusicClient');
    final qqSource = LinCommentService.resolveSource(song: qq, effectiveHash: qq.id);
    expect(qqSource.platform, 'tx');
    expect(qqSource.info['songmid'], 'track-123');

    final kw = _ydSong('kuwo', 'KuwoMusicClient');
    expect(LinCommentService.resolveSource(song: kw, effectiveHash: kw.id).platform, 'kw');
    expect(LinCommentService.resolveSource(song: kw, effectiveHash: kw.id).info['songmid'], 'track-123');

    final wy = _ydSong('netease', 'NeteaseMusicClient');
    expect(LinCommentService.resolveSource(song: wy, effectiveHash: wy.id).platform, 'wy');

    final kg = _ydSong('kugou', 'KugouMusicClient');
    final kgSource = LinCommentService.resolveSource(song: kg, effectiveHash: kg.id);
    expect(kgSource.platform, 'kg');
    expect(kgSource.info['hash'], 'track-123');

    final mg = _ydSong('migu', 'MiguMusicClient', raw: {'copyrightId': 'copy-9'});
    final mgSource = LinCommentService.resolveSource(song: mg, effectiveHash: mg.id);
    expect(mgSource.platform, 'mg');
    expect(mgSource.info['contentId'], 'track-123');
    expect(mgSource.info['copyrightId'], 'copy-9');
  });

  test('reports supported and unsupported Yundu comment platforms', () {
    expect(LinCommentService.supportsYunduSong(_ydSong('qq', 'QQMusicClient')), true);
    expect(LinCommentService.supportsYunduSong(_ydSong('soda', 'SodaMusicClient')), false);
    expect(LinCommentService.supportsYunduSong(_ydSong('fivesing', 'FiveSingMusicClient')), false);
    final plainKugou = Song(
      id: 'h1',
      title: '晴天',
      artist: '周杰伦',
      album: '叶惠美',
      duration: const Duration(seconds: 269),
      isOnline: true,
    );
    expect(LinCommentService.supportsYunduSong(plainKugou), false);
  });
}
