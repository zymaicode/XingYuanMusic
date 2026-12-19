import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/musicdl/musicdl_bridge.dart';

void main() {
  test('default cloud native engine registers seven domestic sources', () async {
    final sources = await MusicDlBridge.instance.sources();
    expect(
      sources,
      containsAll(<String>[
        'MiguMusicClient',
        'FiveSingMusicClient',
        'NeteaseMusicClient',
        'KuwoMusicClient',
        'KugouMusicClient',
        'QQMusicClient',
        'SodaMusicClient',
      ]),
    );
    expect(MusicDlBridge.instance.engineId, 'native_dart');
  });
}
