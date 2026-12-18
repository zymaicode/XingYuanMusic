import 'dart:convert';

/// 公告重要级别。
enum XyAnnouncementLevel { normal, important, urgent }

/// 公告动作：支持外链、站内路由、复制、打开更新入口。
class XyAnnouncementAction {
  const XyAnnouncementAction({
    required this.label,
    required this.type,
    this.url,
    this.route,
    this.text,
  });

  final String label;
  final String type; // url | route | copy | update
  final String? url;
  final String? route;
  final String? text;
}

/// 公告媒体：图片或视频。
class XyAnnouncementMedia {
  const XyAnnouncementMedia({
    required this.type,
    required this.url,
    this.poster,
    this.caption,
  });

  final String type; // image | video
  final String url;
  final String? poster;
  final String? caption;
}

/// 公告数据模型。
class XyAnnouncement {
  const XyAnnouncement({
    required this.id,
    required this.title,
    required this.content,
    required this.level,
    this.publishedAt,
    this.expiresAt,
    this.minBuild,
    this.maxBuild,
    this.platforms = const <String>[],
    this.pinned = false,
    this.media = const <XyAnnouncementMedia>[],
    this.actions = const <XyAnnouncementAction>[],
  });

  final String id;
  final String title;

  /// Markdown 正文。
  final String content;
  final XyAnnouncementLevel level;
  final DateTime? publishedAt;
  final DateTime? expiresAt;
  final int? minBuild;
  final int? maxBuild;
  final List<String> platforms;
  final bool pinned;
  final List<XyAnnouncementMedia> media;
  final List<XyAnnouncementAction> actions;

  bool get isImportant => level != XyAnnouncementLevel.normal;

  bool isExpired(DateTime now) {
    final expires = expiresAt;
    return expires != null && !expires.isAfter(now);
  }

  bool isVisibleFor({
    required String platform,
    required int build,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now().toUtc();
    if (publishedAt != null && publishedAt!.isAfter(current)) return false;
    if (platforms.isNotEmpty && !platforms.contains(platform)) return false;
    // 测试/插件不可用时 build=0，不做版本误杀；正式包始终 >0。
    if (build > 0) {
      if (minBuild != null && build < minBuild!) return false;
      if (maxBuild != null && build > maxBuild!) return false;
    }
    return true;
  }

  bool isActiveFor({
    required String platform,
    required int build,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now().toUtc();
    return isVisibleFor(platform: platform, build: build, now: current) &&
        !isExpired(current);
  }

  /// 横幅摘要：去掉常见 Markdown 标记与换行。
  String get plainSummary {
    var text = content
        .replaceAll(RegExp(r'!\[[^\]]*\]\([^\)]*\)'), '')
        .replaceAll(RegExp(r'\[([^\]]+)\]\([^\)]*\)'), r'$1')
        .replaceAll(RegExp(r'[#>*`\-]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (text.length > 96) text = '${text.substring(0, 96)}…';
    return text;
  }
}

String _str(dynamic v, {String fallback = ''}) {
  if (v == null) return fallback;
  return v.toString().trim();
}

int? _intOrNull(dynamic v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v.trim());
  return null;
}

DateTime? _dateOrNull(dynamic v) {
  final s = _str(v);
  if (s.isEmpty) return null;
  return DateTime.tryParse(s)?.toUtc();
}

String? _httpsOrNull(dynamic v) {
  final s = _str(v);
  if (s.isEmpty) return null;
  final uri = Uri.tryParse(s);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  return s;
}

/// 解析服务端 JSON。格式错误或无有效条目时返回空列表，不抛出。
List<XyAnnouncement> parseXyAnnouncements(String raw) {
  final result = <XyAnnouncement>[];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return result;
    final list = decoded['items'];
    if (list is! List) return result;
    final seen = <String>{};
    for (final rawItem in list) {
      if (rawItem is! Map) continue;
      final item = Map<String, dynamic>.from(rawItem);
      final id = _str(item['id']);
      if (id.isEmpty || !seen.add(id)) continue;
      final title = _str(item['title']);
      final content = _str(item['content']);
      if (title.isEmpty && content.isEmpty) continue;

      final levelName = _str(item['level'], fallback: 'normal').toLowerCase();
      final level = switch (levelName) {
        'important' => XyAnnouncementLevel.important,
        'urgent' || 'critical' => XyAnnouncementLevel.urgent,
        _ => XyAnnouncementLevel.normal,
      };

      final platformsRaw = item['platforms'];
      final platforms = <String>[];
      if (platformsRaw is List) {
        for (final p in platformsRaw) {
          final s = _str(p).toLowerCase();
          if (s.isNotEmpty && !platforms.contains(s)) platforms.add(s);
        }
      }

      final media = <XyAnnouncementMedia>[];
      final mediaRaw = item['media'];
      if (mediaRaw is List) {
        for (final m in mediaRaw.take(20)) {
          if (m is! Map) continue;
          final type = _str(m['type'], fallback: 'image').toLowerCase();
          if (type != 'image' && type != 'video') continue;
          final url = _httpsOrNull(m['url']);
          if (url == null) continue;
          media.add(XyAnnouncementMedia(
            type: type,
            url: url,
            poster: _httpsOrNull(m['poster']),
            caption: _str(m['caption']).isEmpty ? null : _str(m['caption']),
          ));
        }
      }

      final actions = <XyAnnouncementAction>[];
      final actionsRaw = item['actions'];
      if (actionsRaw is List) {
        for (final a in actionsRaw.take(5)) {
          if (a is! Map) continue;
          final label = _str(a['label']);
          if (label.isEmpty) continue;
          final type = _str(a['type'], fallback: 'url').toLowerCase();
          if (type == 'url') {
            final url = _httpsOrNull(a['url']);
            if (url == null) continue;
            actions.add(XyAnnouncementAction(label: label, type: type, url: url));
          } else if (type == 'route') {
            final route = _str(a['route']);
            if (route.isEmpty) continue;
            actions.add(XyAnnouncementAction(label: label, type: type, route: route));
          } else if (type == 'copy') {
            final text = _str(a['text']);
            if (text.isEmpty) continue;
            actions.add(XyAnnouncementAction(label: label, type: type, text: text));
          } else if (type == 'update') {
            actions.add(XyAnnouncementAction(label: label, type: type));
          }
        }
      }

      result.add(XyAnnouncement(
        id: id,
        title: title.isEmpty ? '公告' : title,
        content: content,
        level: level,
        publishedAt: _dateOrNull(item['publishedAt']),
        expiresAt: _dateOrNull(item['expiresAt']),
        minBuild: _intOrNull(item['minBuild']),
        maxBuild: _intOrNull(item['maxBuild']),
        platforms: platforms,
        pinned: item['pinned'] == true,
        media: media,
        actions: actions,
      ));
      if (result.length >= 100) break;
    }
  } catch (_) {
    return const <XyAnnouncement>[];
  }
  return result;
}
