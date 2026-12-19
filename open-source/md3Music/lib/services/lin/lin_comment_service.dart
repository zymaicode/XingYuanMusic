import 'package:flutter/foundation.dart';

import '../../data/models/song.dart';
import '../kugou_api/kugou_models.dart';
import '../../core/services/xy_event.dart';
import 'lin_runtime.dart';

/// [XY] v0.2.2：落雪内核评论读取。
///
/// 落雪 musicSdk 的 kg/kw/tx/wy/mg 都实现了 `comment.getComment` /
/// `getHotComment`（kg/mg 还有 `getReplyComment`）。来源为落雪的歌曲
/// （sourceTag = lin:<platform>:<platform>）直接走对应平台的公开评论接口，
/// 不依赖酷狗账号云端的 /comment/music 代理；结果归一成 [KugouComment]，
/// 评论页 UI 无需改动。

class LinCommentPage {
  final List<KugouComment> comments;
  final int total;
  final int page;
  final int limit;
  final int maxPage;

  const LinCommentPage({
    required this.comments,
    this.total = 0,
    required this.page,
    required this.limit,
    required this.maxPage,
  });

  bool get hasMore => comments.isNotEmpty && page < maxPage;
}

class LinCommentService {
  LinCommentService._();
  static final LinCommentService instance = LinCommentService._();

  static const _knownPlatforms = <String>{'kg', 'kw', 'tx', 'wy', 'mg'};

  /// 云渡曲目平台到落雪 musicSdk 评论平台的映射。汽水/5sing 暂无公开评论适配。
  static const Map<String, String> _yunduPlatforms = <String, String>{
    'kugou': 'kg',
    'kuwo': 'kw',
    'qq': 'tx',
    'netease': 'wy',
    'migu': 'mg',
  };

  /// 判断云渡歌曲是否有可用的平台评论适配。
  static bool supportsYunduSong(Song? song) {
    final tag = song?.sourceTag ?? '';
    if (!tag.startsWith('yd:')) return false;
    final parts = tag.split(':');
    final rawPlatform = parts.length >= 3 ? parts.last : '';
    return _yunduPlatforms.containsKey(rawPlatform);
  }

  /// 解析评论要用的平台与 musicInfo。
  ///
  /// - 落雪歌曲：平台取 sourceTag 的平台段，musicInfo 用 linMusicInfo（含 hash /
  ///   songmid / albumAudioId / copyrightId 等原始字段，禁止从展示字段反推）。
  /// - 酷狗官方歌曲（sourceTag 为空）：平台按 kg，musicInfo 至少带 hash 与 albumAudioId。
  static ({String platform, Map<String, dynamic> info}) resolveSource({
    required Song? song,
    required String effectiveHash,
    String? effectiveAlbumAudioId,
  }) {
    final tag = song?.sourceTag ?? '';
    String platform = 'kg';
    // [云渡] 云渡曲目用原始平台标识构造评论 musicInfo，直接走对应平台评论接口。
    if (tag.startsWith('yd:')) {
      final parts = tag.split(':');
      final rawPlatform = parts.length >= 3 ? parts.last : '';
      platform = _yunduPlatforms[rawPlatform] ?? 'kg';
      final track = song?.yunduTrack;
      var id = '';
      String? copyrightId;
      if (track != null) {
        id = (track['identifier'] ?? '').toString();
        final raw = track['raw'];
        if (raw is Map) {
          copyrightId = (raw['copyrightId'] ?? '').toString();
        }
      }
      if (id.isEmpty) id = song?.id ?? effectiveHash;
      final info = <String, dynamic>{
        'songmid': id,
        'hash': id,
        'name': song?.title ?? '',
        'singer': song?.artist ?? '',
      };
      if (platform == 'mg') {
        info['contentId'] = id;
        info['copyrightId'] = (copyrightId != null && copyrightId.isNotEmpty)
            ? copyrightId
            : id;
      } else if (platform == 'kg') {
        info['audioId'] = id;
      }
      return (platform: platform, info: info);
    }
    if (tag.startsWith('lin:')) {
      final parts = tag.split(':');
      if (parts.length >= 2) {
        final last = parts.last;
        if (_knownPlatforms.contains(last)) {
          platform = last;
        } else if (_knownPlatforms.contains(parts[1])) {
          platform = parts[1];
        }
      }
    }

    final info = <String, dynamic>{
      if (song?.linMusicInfo != null) ...song!.linMusicInfo!,
    };

    if (platform == 'kg') {
      // kg 评论只需要 hash；补上 effectiveHash（本地匹配后会用在线 hash）。
      if (effectiveHash.isNotEmpty) info['hash'] = effectiveHash;
      final albumId = (effectiveAlbumAudioId ?? song?.albumAudioId ?? '')
          .toString();
      if (albumId.isNotEmpty) info['albumAudioId'] = albumId;
      // kg 的 getReplyComment 需要 songmid / audioId 兼容字段。
      if ((info['songmid'] ?? '').toString().isEmpty) {
        info['songmid'] = song?.id ?? effectiveHash;
      }
      if ((info['audioId'] ?? '').toString().isEmpty && albumId.isNotEmpty) {
        info['audioId'] = albumId;
      }
    } else {
      if ((info['songmid'] ?? '').toString().isEmpty) {
        info['songmid'] = song?.id ?? effectiveHash;
      }
      if ((info['hash'] ?? '').toString().isEmpty) {
        info['hash'] = song?.id ?? effectiveHash;
      }
    }
    return (platform: platform, info: info);
  }

  Future<LinCommentPage?> fetchComments({
    required String platform,
    required Map<String, dynamic> musicInfo,
    int page = 1,
    int limit = 20,
  }) => _fetch(
    platform: platform,
    musicInfo: musicInfo,
    page: page,
    limit: limit,
    hot: false,
  );

  Future<LinCommentPage?> fetchHotComments({
    required String platform,
    required Map<String, dynamic> musicInfo,
    int page = 1,
    int limit = 20,
  }) => _fetch(
    platform: platform,
    musicInfo: musicInfo,
    page: page,
    limit: limit,
    hot: true,
  );

  Future<LinCommentPage?> fetchReplies({
    required String platform,
    required Map<String, dynamic> musicInfo,
    required String replyId,
    int page = 1,
    int limit = 50,
  }) async {
    final sw = Stopwatch()..start();
    try {
      final res = await LinRuntime.instance.getReplyComment(
        platform,
        musicInfo,
        replyId,
        page: page,
        limit: limit,
      );
      final parsed = _parsePage(res, page: page, limit: limit);
      XyEvent.log('comment.load', {
        'src': 'lin',
        'kind': 'reply',
        'platform': platform,
        'page': page,
        'ok': parsed != null,
        'n': parsed?.comments.length ?? 0,
        'ms': sw.elapsedMilliseconds,
      });
      return parsed;
    } catch (e) {
      debugPrint('[LinComment] $platform reply p$page 失败: $e');
      XyEvent.log('comment.load', {
        'src': 'lin',
        'kind': 'reply',
        'platform': platform,
        'page': page,
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'err': e.runtimeType.toString(),
      });
      return null;
    }
  }

  Future<LinCommentPage?> _fetch({
    required String platform,
    required Map<String, dynamic> musicInfo,
    required int page,
    required int limit,
    required bool hot,
  }) async {
    final sw = Stopwatch()..start();
    try {
      final res = hot
          ? await LinRuntime.instance.getHotComment(
              platform,
              musicInfo,
              page: page,
              limit: limit,
            )
          : await LinRuntime.instance.getComment(
              platform,
              musicInfo,
              page: page,
              limit: limit,
            );
      final parsed = _parsePage(res, page: page, limit: limit);
      XyEvent.log('comment.load', {
        'src': 'lin',
        'kind': hot ? 'hot' : 'new',
        'platform': platform,
        'page': page,
        'ok': parsed != null,
        'n': parsed?.comments.length ?? 0,
        'total': parsed?.total ?? 0,
        'ms': sw.elapsedMilliseconds,
      });
      return parsed;
    } catch (e) {
      debugPrint('[LinComment] $platform hot=$hot p$page 失败: $e');
      XyEvent.log('comment.load', {
        'src': 'lin',
        'kind': hot ? 'hot' : 'new',
        'platform': platform,
        'page': page,
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'err': e.runtimeType.toString(),
      });
      return null;
    }
  }

  static LinCommentPage? _parsePage(
    Map<String, dynamic> res, {
    required int page,
    required int limit,
  }) {
    if (res['ok'] != true) {
      debugPrint('[LinComment] 失败: ${res['error']}');
      return null;
    }
    final data = res['data'];
    final map = data is Map
        ? Map<String, dynamic>.from(data)
        : const <String, dynamic>{};
    final rawList = map['comments'];
    final comments = <KugouComment>[];
    if (rawList is List) {
      for (final raw in rawList) {
        if (raw is Map) {
          comments.add(_mapComment(Map<String, dynamic>.from(raw)));
        }
      }
    }
    final total = _asInt(map['total']);
    final pg = _asInt(map['page'], fallback: page);
    final lim = _asInt(map['limit'], fallback: limit);
    var maxPage = _asInt(map['maxPage']);
    if (maxPage < pg) maxPage = pg;
    if (maxPage == 0) {
      if (total > 0 && lim > 0) {
        maxPage = (total / lim).ceil();
      } else {
        maxPage = comments.length >= lim ? pg + 1 : pg;
      }
    }
    return LinCommentPage(
      comments: comments,
      total: total,
      page: pg,
      limit: lim,
      maxPage: maxPage,
    );
  }

  static KugouComment _mapComment(Map<String, dynamic> raw, {int depth = 0}) {
    final inline = <KugouComment>[];
    final rawReply = raw['reply'];
    if (depth < 2 && rawReply is List) {
      for (final item in rawReply) {
        if (item is Map) {
          inline.add(
            _mapComment(Map<String, dynamic>.from(item), depth: depth + 1),
          );
        }
      }
    }
    final replyNum = _asInt(raw['replyNum']);
    return KugouComment(
      id: (raw['id'] ?? '').toString(),
      username: (raw['userName'] ?? raw['username'] ?? '').toString(),
      avatar: _fixAvatar(raw['avatar']?.toString()),
      content: (raw['text'] ?? raw['content'] ?? '').toString(),
      time: _toSeconds(raw['time']),
      likes: _asInt(raw['likedCount'] ?? raw['likes']),
      replyCount: replyNum > 0 ? replyNum : inline.length,
      isHot: raw['isHot'] == true,
      isStar: raw['isStar'] == true,
      parentId: raw['parentId']?.toString(),
      userId: raw['userId']?.toString(),
      images: _toImages(raw['images']),
      inlineReplies: inline,
    );
  }

  static List<CommentImage> _toImages(dynamic raw) {
    final out = <CommentImage>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is String && item.isNotEmpty) {
          out.add(CommentImage(url: item));
        } else if (item is Map && (item['url']?.toString() ?? '').isNotEmpty) {
          out.add(
            CommentImage(
              url: item['url'].toString(),
              width: _asInt(item['width']),
              height: _asInt(item['height']),
            ),
          );
        }
      }
    }
    return out;
  }

  static String? _fixAvatar(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('http://')) {
      return url.replaceFirst('http://', 'https://');
    }
    return url;
  }

  /// 落雪评论的 time 可能是毫秒、秒，或日期字符串（kg/mg 返回 '2026-12-15 09:34:45'）。
  /// 统一成 UI 使用的秒级时间戳。
  static int _toSeconds(dynamic v) {
    if (v == null) return 0;
    if (v is String) {
      final s = v.trim();
      if (s.isEmpty) return 0;
      final n = int.tryParse(s);
      if (n != null) {
        if (n <= 0) return 0;
        return n > 100000000000 ? n ~/ 1000 : n;
      }
      final m = RegExp(
        r'^(\d{4})-(\d{2})-(\d{2})(?:[ T](\d{2}):(\d{2})(?::(\d{2}))?)?',
      ).firstMatch(s);
      if (m != null) {
        final dt = DateTime(
          int.parse(m.group(1)!),
          int.parse(m.group(2)!),
          int.parse(m.group(3)!),
          int.tryParse(m.group(4) ?? '') ?? 0,
          int.tryParse(m.group(5) ?? '') ?? 0,
          int.tryParse(m.group(6) ?? '') ?? 0,
        );
        return dt.millisecondsSinceEpoch ~/ 1000;
      }
      return 0;
    }
    if (v is num) {
      final n = v.toInt();
      if (n <= 0) return 0;
      return n > 100000000000 ? n ~/ 1000 : n;
    }
    return 0;
  }

  static int _asInt(dynamic v, {int fallback = 0}) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? fallback;
    return fallback;
  }
}
