import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/services/xy_event.dart';
import 'xy_announcement_models.dart';

/// 公告轮询服务：静态 JSON + 本地缓存 + 已读状态。
///
/// 首版不需要账号、不需要推送；只在 App 打开/回到前台时拉取。
/// 网络失败或不合法 JSON 时静默使用缓存，不影响启动与播放。
class XyAnnouncementService extends ChangeNotifier {
  XyAnnouncementService._();
  static final XyAnnouncementService instance = XyAnnouncementService._();

  static const String endpoint =
      'https://chuanyunyunzang.art/xy-sources/announcements.json';
  static const String _cacheKey = 'xy_announcements_cache_v1';
  static const String _seenKey = 'xy_announcements_seen_v1';
  static const String _fetchAtKey = 'xy_announcements_fetch_at_v1';
  static const Duration _minFetchGap = Duration(minutes: 15);
  static const Duration _timeout = Duration(seconds: 6);
  static const int _maxResponseBytes = 256 * 1024;

  List<XyAnnouncement> _items = const <XyAnnouncement>[];
  final Set<String> _seenIds = <String>{};
  DateTime? _lastFetchAt;
  bool _initialized = false;
  bool _fetching = false;
  String? _lastError;
  String _platform = 'android';
  int _buildNumber = 0;
  Future<void>? _initFuture;

  /// 数据变化后的 UI 回调（用于 root Navigator 弹出重要公告）。
  VoidCallback? onUpdated;

  List<XyAnnouncement> get items => _items;
  bool get initialized => _initialized;
  bool get fetching => _fetching;
  String? get lastError => _lastError;
  DateTime? get lastFetchAt => _lastFetchAt;
  int get buildNumber => _buildNumber;
  String get platform => _platform;

  List<XyAnnouncement> get visibleItems {
    final now = DateTime.now().toUtc();
    final list = _items
        .where((a) => a.isVisibleFor(
              platform: _platform,
              build: _buildNumber,
              now: now,
            ))
        .toList();
    list.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      final at = a.publishedAt;
      final bt = b.publishedAt;
      if (at == null && bt == null) return 0;
      if (at == null) return 1;
      if (bt == null) return -1;
      return bt.compareTo(at);
    });
    return list;
  }

  List<XyAnnouncement> get activeItems {
    final now = DateTime.now().toUtc();
    return _items
        .where((a) => a.isActiveFor(
              platform: _platform,
              build: _buildNumber,
              now: now,
            ))
        .toList()
      ..sort((a, b) {
        if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
        final at = a.publishedAt;
        final bt = b.publishedAt;
        if (at == null && bt == null) return 0;
        if (at == null) return 1;
        if (bt == null) return -1;
        return bt.compareTo(at);
      });
  }

  XyAnnouncement? get bannerItem {
    for (final a in activeItems) {
      if (a.level == XyAnnouncementLevel.normal && !isSeen(a.id)) return a;
    }
    return null;
  }

  /// 下一条需要弹窗的重要公告。
  XyAnnouncement? get pendingPopupItem {
    final active = activeItems
        .where((a) => a.isImportant && !isSeen(a.id))
        .toList();
    if (active.isEmpty) return null;
    active.sort((a, b) {
      final lv = _levelWeight(b.level).compareTo(_levelWeight(a.level));
      if (lv != 0) return lv;
      final at = a.publishedAt;
      final bt = b.publishedAt;
      if (at == null && bt == null) return 0;
      if (at == null) return 1;
      if (bt == null) return -1;
      return bt.compareTo(at);
    });
    return active.first;
  }

  bool isSeen(String id) => _seenIds.contains(id);

  /// 初始化：先读缓存并发布通知，再异步拉取；不会阻塞首帧。
  Future<void> initialize() {
    if (_initialized) return Future.value();
    final existing = _initFuture;
    if (existing != null) return existing;
    final future = _initializeInner();
    _initFuture = future;
    return future;
  }

  Future<void> _initializeInner() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _cachePrefs = prefs;
      final cached = prefs.getString(_cacheKey);
      if (cached != null && cached.isNotEmpty) {
        _items = parseXyAnnouncements(cached);
      }
      final seen = prefs.getStringList(_seenKey);
      if (seen != null) _seenIds.addAll(seen);
      final fetchAt = prefs.getInt(_fetchAtKey);
      if (fetchAt != null) {
        _lastFetchAt =
            DateTime.fromMillisecondsSinceEpoch(fetchAt, isUtc: true);
      }
    } catch (e) {
      debugPrint('[Announcement] 读取缓存失败: $e');
    }

    try {
      final info = await PackageInfo.fromPlatform();
      _buildNumber = int.tryParse(info.buildNumber) ?? 0;
    } catch (_) {
      _buildNumber = 0;
    }
    _platform = _currentPlatform();
    _initialized = true;
    _emit();
    await fetch(force: false);
  }

  SharedPreferences? _cachePrefs;

  String _currentPlatform() {
    if (kIsWeb) return 'web';
    if (Platform.isAndroid) return 'android';
    if (Platform.isWindows) return 'windows';
    if (Platform.isLinux) return 'linux';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isIOS) return 'ios';
    return 'unknown';
  }

  int _levelWeight(XyAnnouncementLevel level) => switch (level) {
        XyAnnouncementLevel.urgent => 2,
        XyAnnouncementLevel.important => 1,
        XyAnnouncementLevel.normal => 0,
      };

  /// 拉取公告；force=false 时按 15 分钟节流。
  Future<void> fetch({bool force = false}) async {
    if (_fetching) return;
    final now = DateTime.now().toUtc();
    final last = _lastFetchAt;
    if (!force &&
        last != null &&
        now.difference(last) < _minFetchGap) {
      return;
    }
    _fetching = true;
    final sw = Stopwatch()..start();
    try {
      final fresh = await _fetchRaw();
      if (fresh == null) {
        _lastError = 'fetch_failed';
        XyEvent.log('announcement.fetch', {
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'count': _items.length,
        });
        return;
      }
      final parsed = parseXyAnnouncements(fresh);
      // 只有服务端返回合法结构才更新；items 为空也可以是合法“清空公告”。
      if (!_looksLikeValidPayload(fresh)) {
        _lastError = 'invalid_payload';
        XyEvent.log('announcement.fetch', {
          'ok': false,
          'ms': sw.elapsedMilliseconds,
          'count': _items.length,
          'reason': 'invalid_payload',
        });
        return;
      }
      _items = parsed;
      _lastError = null;
      _lastFetchAt = DateTime.now().toUtc();
      final prefs = _cachePrefs ?? await SharedPreferences.getInstance();
      _cachePrefs = prefs;
      await prefs.setString(_cacheKey, fresh);
      await prefs.setInt(
        _fetchAtKey,
        _lastFetchAt!.millisecondsSinceEpoch,
      );
      XyEvent.log('announcement.fetch', {
        'ok': true,
        'ms': sw.elapsedMilliseconds,
        'count': _items.length,
      });
      _emit();
    } catch (e) {
      _lastError = e.runtimeType.toString();
      XyEvent.log('announcement.fetch', {
        'ok': false,
        'ms': sw.elapsedMilliseconds,
        'count': _items.length,
        'err': e.runtimeType.toString(),
      });
    } finally {
      _fetching = false;
    }
  }

  bool _looksLikeValidPayload(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      return decoded['items'] is List;
    } catch (_) {
      return false;
    }
  }

  Future<String?> _fetchRaw() async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final req = await client.getUrl(Uri.parse(endpoint));
      req.headers.set('User-Agent', 'XingYuanMusic-Announcement');
      req.headers.set('Accept', 'application/json');
      final resp = await req.close().timeout(_timeout);
      if (resp.statusCode != 200) return null;
      final chunks = <int>[];
      await for (final chunk in resp.timeout(_timeout)) {
        chunks.addAll(chunk);
        if (chunks.length > _maxResponseBytes) return null;
      }
      if (chunks.isEmpty) return null;
      return utf8.decode(chunks, allowMalformed: false);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 回到前台时调用：达到节流间隔才拉取，否则仍尝试弹出缓存中的未读公告。
  void refreshOnResume() {
    final now = DateTime.now().toUtc();
    final last = _lastFetchAt;
    if (last == null || now.difference(last) >= _minFetchGap) {
      unawaited(fetch());
    } else {
      onUpdated?.call();
    }
  }

  Future<void> markSeen(String id) async {
    if (id.isEmpty) return;
    _seenIds.add(id);
    if (_seenIds.length > 200) {
      final keep = _seenIds.toList().sublist(_seenIds.length - 200);
      _seenIds
        ..clear()
        ..addAll(keep);
    }
    try {
      final prefs = _cachePrefs ?? await SharedPreferences.getInstance();
      _cachePrefs = prefs;
      await prefs.setStringList(_seenKey, _seenIds.toList());
    } catch (_) {}
    _emit(presentation: false);
  }

  Future<void> markAllSeen() async {
    for (final item in visibleItems) {
      _seenIds.add(item.id);
    }
    if (_seenIds.length > 200) {
      final keep = _seenIds.toList().sublist(_seenIds.length - 200);
      _seenIds
        ..clear()
        ..addAll(keep);
    }
    try {
      final prefs = _cachePrefs ?? await SharedPreferences.getInstance();
      _cachePrefs = prefs;
      await prefs.setStringList(_seenKey, _seenIds.toList());
    } catch (_) {}
    _emit(presentation: false);
  }

  void _emit({bool presentation = true}) {
    notifyListeners();
    if (presentation) onUpdated?.call();
  }
}
