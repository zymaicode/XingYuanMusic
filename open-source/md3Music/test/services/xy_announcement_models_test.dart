import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/xy_announcement/xy_announcement_models.dart';

void main() {
  group('XyAnnouncement parsing', () {
    test('parses rich content, media and actions', () {
      const raw = '''
      {
        "schema": 1,
        "items": [
          {
            "id": "a1",
            "title": "重要公告",
            "content": "**正文** [官网](https://example.com)",
            "level": "important",
            "publishedAt": "2026-12-18T00:00:00Z",
            "expiresAt": "2026-12-19T00:00:00Z",
            "minBuild": 76,
            "maxBuild": 80,
            "platforms": ["android"],
            "pinned": true,
            "media": [
              {"type": "image", "url": "https://example.com/a.png", "caption": "图"},
              {"type": "video", "url": "https://example.com/a.mp4", "poster": "https://example.com/p.jpg"},
              {"type": "image", "url": "javascript:alert(1)"},
              {"type": "unknown", "url": "https://example.com/x"}
            ],
            "actions": [
              {"label": "官网", "type": "url", "url": "https://example.com"},
              {"label": "设置", "type": "route", "route": "/settings"},
              {"label": "复制", "type": "copy", "text": "abc"},
              {"label": "检查更新", "type": "update"},
              {"label": "坏链接", "type": "url", "url": "http://example.com"}
            ]
          },
          {"id": "a1", "title": "重复"},
          {"id": "a2", "title": "普通", "content": "普通正文", "level": "normal"}
        ]
      }
      ''';
      final items = parseXyAnnouncements(raw);
      expect(items.length, 2);
      final a = items.first;
      expect(a.level, XyAnnouncementLevel.important);
      expect(a.minBuild, 76);
      expect(a.maxBuild, 80);
      expect(a.platforms, ['android']);
      expect(a.pinned, isTrue);
      expect(a.media.length, 2);
      expect(a.media.first.type, 'image');
      expect(a.media.last.type, 'video');
      expect(a.actions.map((x) => x.type).toList(), ['url', 'route', 'copy', 'update']);
      expect(a.plainSummary.contains('**'), isFalse);

      final now = DateTime.utc(2026, 12, 18, 12);
      expect(a.isVisibleFor(platform: 'android', build: 78, now: now), isTrue);
      expect(a.isActiveFor(platform: 'android', build: 78, now: now), isTrue);
      expect(a.isVisibleFor(platform: 'android', build: 75, now: now), isFalse);
      expect(a.isVisibleFor(platform: 'windows', build: 78, now: now), isFalse);
      expect(a.isActiveFor(platform: 'android', build: 78, now: DateTime.utc(2026, 12, 20)), isFalse);
      expect(a.isVisibleFor(platform: 'android', build: 78, now: DateTime.utc(2026, 12, 20)), isTrue);
    });

    test('invalid payload returns empty and never throws', () {
      expect(parseXyAnnouncements('not json'), isEmpty);
      expect(parseXyAnnouncements('{}'), isEmpty);
      expect(parseXyAnnouncements('{"items": "bad"}'), isEmpty);
    });
  });
}
