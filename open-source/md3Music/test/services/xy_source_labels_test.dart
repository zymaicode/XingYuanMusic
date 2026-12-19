import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/data/models/song.dart';
import 'package:md3music/services/xy_governance/xy_source_labels.dart';

void main() {
  test('legacy lin tags map to lx platform codes', () {
    expect(XySourceLabels.displayTagForSourceTag('lin:builtin:kg'), 'lxkg');
    expect(XySourceLabels.displayTagForSourceTag('lin:kw:kw'), 'lxkw');
    expect(XySourceLabels.displayTagForSourceTag('lin:wy:wy'), 'lxwy');
  });

  test('yundu source identifiers map to yd platform codes', () {
    expect(XySourceLabels.yunduSourceTag('KuwoDirect'), 'ydkw');
    expect(XySourceLabels.yunduSourceTag('NeteaseDirect'), 'ydwy');
    expect(XySourceLabels.yunduSourceTag('MiguSource'), 'ydmg');
    expect(XySourceLabels.yunduSourceTag('FiveSingSource'), 'yd5s');
    expect(XySourceLabels.yunduSourceTag('KugouMusicClient'), 'ydkg');
    expect(XySourceLabels.yunduSourceTag('QQMusicClient'), 'ydtx');
    expect(XySourceLabels.yunduSourceTag('SodaMusicClient'), 'ydsd');
    expect(XySourceLabels.displayTagForSourceTag('yd:kw:kw'), 'ydkw');
  });

  test('official kugou song without sourceTag keeps no badge', () {
    const song = Song(
      id: 'hash',
      title: '晴天',
      artist: '周杰伦',
      album: '叶惠美',
      duration: Duration(minutes: 4),
    );
    expect(XySourceLabels.songTag(song), isNull);
    const linSong = Song(
      id: 'hash',
      title: '晴天',
      artist: '周杰伦',
      album: '叶惠美',
      duration: Duration(minutes: 4),
      sourceTag: 'lin:kw:kw',
    );
    expect(XySourceLabels.songTag(linSong), 'lxkw');
  });
}
