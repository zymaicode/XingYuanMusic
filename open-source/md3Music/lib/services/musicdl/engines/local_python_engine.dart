import 'package:flutter/services.dart';

import '../../../core/services/xy_event.dart';
import '../musicdl_engine.dart';
import '../musicdl_models.dart';

/// 本地内嵌 Python 引擎的 Dart 侧适配。
///
/// 这是「删除内嵌 Python」时唯一需要删除的 Dart 文件。
/// 真实 Python 引擎通过 MethodChannel 注入，Dart 业务层不感知 Chaquopy /
/// Python 文件 / 原生模块。
class LocalPythonEngine implements MusicDlEngine {
  static const MethodChannel _channel =
      MethodChannel('com.md3music.md3music/musicdl_engine');

  bool _available = true;
  bool _missingLogged = false;

  @override
  String get id => 'embedded_python';

  @override
  bool get isAvailable => _available;

  Future<dynamic> _invoke(String method, [Map<String, dynamic>? args]) async {
    if (!_available) return null;
    try {
      return await _channel.invokeMethod<dynamic>(method, args);
    } on MissingPluginException {
      _available = false;
      if (!_missingLogged) {
        _missingLogged = true;
        XyEvent.log('musicdl.engine.unavailable', {
          'engine': id,
          'reason': 'method_channel_missing',
        });
      }
      return null;
    } catch (e) {
      XyEvent.log('musicdl.engine.error', {
        'engine': id,
        'op': method,
        'err': e.runtimeType.toString(),
      });
      return null;
    }
  }

  @override
  Future<List<String>> sources() async {
    final raw = await _invoke('sources');
    if (raw is List) {
      return raw.map((e) => e.toString()).toList(growable: false);
    }
    if (raw is Map) {
      final list = raw['sources'] ?? raw['data'];
      if (list is List) {
        return list.map((e) => e.toString()).toList(growable: false);
      }
    }
    return <String>[];
  }

  @override
  Future<List<MusicDlTrack>> search(
    String keyword, {
    List<String>? sources,
    int limit = 10,
  }) async {
    final raw = await _invoke('search', <String, dynamic>{
      'keyword': keyword,
      if (sources != null && sources.isNotEmpty) 'sources': sources,
      'limit': limit,
    });
    final map = _asMap(raw);
    final list = map['results'] ?? map['data'] ?? <dynamic>[];
    if (list is! List) return <MusicDlTrack>[];
    final out = <MusicDlTrack>[];
    for (final item in list) {
      final m = _asMap(item);
      if (m.isEmpty) continue;
      final track = MusicDlTrack.fromJson(m);
      if (track.identifier.isNotEmpty) out.add(track);
    }
    return out;
  }

  @override
  Future<void> dispose() async {}

  @override
  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  }) async {
    final raw = await _invoke('resolve', <String, dynamic>{
      'track': track.toJson(),
      'quality': quality,
    });
    final map = _asMap(raw);
    final resultMap = _asMap(map['result'] ?? map['data'] ?? map);
    if (resultMap.isEmpty) return null;
    final result = MusicDlResolveResult.fromJson(resultMap);
    return result.url.isEmpty ? null : result;
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), v));
    }
    return <String, dynamic>{};
  }
}
