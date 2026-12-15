import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/data/models/song.dart';
import 'package:md3music/services/lin/lin_comment_service.dart';

void main() {
  group('LinCommentService.resolveSource', () {
    test('落雪 kw 歌曲保留平台与 songmid，不走酷狗 hash', () {
      final song = Song(
        id: '118990',
        title: '发如雪',
        artist: '周杰伦',
        album: '十一月的萧邦',
        duration: const Duration(seconds: 299),
        isOnline: true,
        sourceTag: 'lin:kw:kw',
        linMusicInfo: const {'songmid': '118990', 'name': '发如雪'},
      );
      final src = LinCommentService.resolveSource(
        song: song,
        effectiveHash: song.id,
      );
      expect(src.platform, 'kw');
      expect(src.info['songmid'], '118990');
      expect(src.info['name'], '发如雪');
    });

    test('酷狗官方歌曲按 kg 补齐 hash / albumAudioId', () {
      final song = Song(
        id: 'B3A52A7A958BF0AED0EBFBA2E9A818B7',
        title: '晴天',
        artist: '周杰伦',
        album: '叶惠美',
        duration: const Duration(seconds: 269),
        isOnline: true,
        albumAudioId: '32100650',
      );
      final src = LinCommentService.resolveSource(
        song: song,
        effectiveHash: song.id,
        effectiveAlbumAudioId: song.albumAudioId,
      );
      expect(src.platform, 'kg');
      expect(src.info['hash'], song.id);
      expect(src.info['albumAudioId'], '32100650');
    });

    test('本地匹配后使用在线 hash 覆盖', () {
      final song = Song(
        id: 'local_abc',
        title: '晴天',
        artist: '周杰伦',
        album: '叶惠美',
        duration: const Duration(seconds: 269),
        isOnline: false,
        localPath: '/music/qing.mp3',
      );
      final src = LinCommentService.resolveSource(
        song: song,
        effectiveHash: 'B3A52A7A958BF0AED0EBFBA2E9A818B7',
        effectiveAlbumAudioId: '32100650',
      );
      expect(src.platform, 'kg');
      expect(src.info['hash'], 'B3A52A7A958BF0AED0EBFBA2E9A818B7');
    });
  });
}