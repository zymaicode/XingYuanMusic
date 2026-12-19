import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/musicdl/musicdl_models.dart';
import 'package:md3music/services/musicdl/musicdl_ranking.dart';

MusicDlTrack _track(
  String title,
  String artist, {
  int duration = 269,
  String source = 'MiguMusicClient',
  String platform = 'migu',
}) {
  return MusicDlTrack(
    source: source,
    platform: platform,
    identifier: '$source:$title:$artist:$duration',
    title: title,
    artist: artist,
    durationSec: duration,
  );
}

void main() {
  group('MusicDlRanker', () {
    test('ranks original recording first and dedupes same version', () {
      final rows = MusicDlRanker.rankAndDedupe('晴天 周杰伦', <MusicDlTrack>[
        _track('晴天 (DJ版)', 'DJ小明', duration: 200, source: 'KuwoMusicClient'),
        _track('晴天 (Live)', '周杰伦', duration: 280, source: 'QQMusicClient'),
        _track('晴天 (Cover)', '某翻唱', duration: 269),
        _track('晴天 (伴奏)', '周杰伦', duration: 269),
        _track('晴天', '周杰伦', duration: 269, source: 'KuwoMusicClient'),
        _track('晴天', '周杰伦', duration: 269, source: 'NetEaseMusicClient'),
        _track('不分手的恋爱', '汪苏泷', duration: 240),
      ], dropUnmatched: true);
      expect(rows.first.title, '晴天');
      expect(rows.first.artist, '周杰伦');
      expect(rows.where((t) => t.title == '晴天' && t.artist == '周杰伦').length, 1);
      expect(rows.any((t) => t.title == '不分手的恋爱'), false);
      final original = rows.indexWhere(
        (t) => t.title == '晴天' && t.artist == '周杰伦',
      );
      final live = rows.indexWhere((t) => t.title == '晴天 (Live)');
      final cover = rows.indexWhere((t) => t.title == '晴天 (Cover)');
      final instrumental = rows.indexWhere((t) => t.title == '晴天 (伴奏)');
      expect(original, 0);
      expect(cover, greaterThan(original));
      expect(live, greaterThan(original));
      expect(instrumental, greaterThan(original));
    });

    test('query version token promotes matching version', () {
      final tracks = <MusicDlTrack>[
        _track('晴天', '周杰伦'),
        _track('晴天 (Live)', '周杰伦', duration: 280, source: 'QQMusicClient'),
        _track('晴天 (伴奏)', '周杰伦'),
        _track('晴天 (DJ版)', 'DJ小明', duration: 200),
      ];
      expect(
        MusicDlRanker.rankAndDedupe('晴天 live 周杰伦', tracks).first.title,
        '晴天 (Live)',
      );
      expect(
        MusicDlRanker.rankAndDedupe('晴天 伴奏 周杰伦', tracks).first.title,
        '晴天 (伴奏)',
      );
      expect(
        MusicDlRanker.rankAndDedupe('晴天 DJ', tracks).first.title,
        '晴天 (DJ版)',
      );
    });

    test(
      'query without artist still puts clean title above derived versions',
      () {
        final rows = MusicDlRanker.rankAndDedupe('晴天', <MusicDlTrack>[
          _track('晴天 (DJ版)', 'DJ小明', duration: 200),
          _track('晴天', '周杰伦'),
          _track('晴天 (Live)', '周杰伦', duration: 280),
        ]);
        expect(rows.first.title, '晴天');
        expect(rows.first.artist, '周杰伦');
      },
    );
  });
}
