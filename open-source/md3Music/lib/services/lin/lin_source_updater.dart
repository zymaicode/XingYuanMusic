// [Luolin] 内置源在线更新服务（2026-11-18）
// 落雪App稳定的关键：源脚本通过checkUpdate自动更新。我们内置的是asset快照，
// WebView里checkUpdate常失败。本服务从官方URL拉最新脚本缓存到本地，
// bootstrap加载内置源时优先用缓存（最新版），asset仅作兜底。
// 铁律10可逆：删除本服务+移除bootstrap调用即回到纯asset加载。

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class LinSourceUpdater {
  LinSourceUpdater._();
  static final LinSourceUpdater instance = LinSourceUpdater._();

  // 内置源文件名 -> 官方原始URL（实测可播的2个源）
  static const urls = <String, String>{
    'fish': 'https://raw.githubusercontent.com/pdone/lx-music-source/main/fish/latest.js',
    'xinghai2': 'https://raw.githubusercontent.com/pdone/lx-music-source/main/xinghai/latest.js',
  };

  static const _refreshInterval = Duration(days: 2);
  static const _keyLastRefresh = 'luolin_source_last_refresh';

  Future<Directory> _cacheDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(base.path + '/luolin_sources/.cache');
    await dir.create(recursive: true);
    return dir;
  }

  /// 读某内置源的缓存脚本（若存在）；返回null表示用asset兜底。
  Future<String?> readCached(String fileName) async {
    try {
      final dir = await _cacheDir();
      // fileName 传入的是不含扩展名的名字（与asset扫描一致），缓存写入时带.js
      final safeName = fileName.endsWith('.js') ? fileName : '$fileName.js';
      final f = File(dir.path + '/$safeName');
      if (await f.exists()) return f.readAsString();
    } catch (_) {}
    return null;
  }

  /// 后台拉取最新脚本更新缓存。失败静默（保留旧缓存/asset）。
  /// [force] 手动更新时忽略刷新间隔。
  Future<int> refreshAll({bool force = false}) async {
    if (!force) {
      // 用文件时间判断是否需要刷新（避免引入SharedPreferences依赖）
      final dir = await _cacheDir();
      final stamp = File(dir.path + '/.stamp');
      if (await stamp.exists()) {
        final age = DateTime.now().difference(await stamp.lastModified());
        if (age < _refreshInterval) return 0;
      }
    }
    var updated = 0;
    for (final e in urls.entries) {
      try {
        final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
        final req = await client.getUrl(Uri.parse(e.value));
        req.headers.set('User-Agent', 'Mozilla/5.0');
        final resp = await req.close().timeout(const Duration(seconds: 15));
        if (resp.statusCode == 200) {
          final text = await resp.transform(utf8.decoder).join();
          if (text.contains('lx.on') || text.contains('@name')) {
            final dir = await _cacheDir();
            await File(dir.path + '/${e.key}.js').writeAsString(text);
            updated++;
          }
        }
        client.close();
      } catch (err) {
        debugPrint('[LinUpdater] ${e.key} 更新失败: $err');
      }
    }
    if (updated > 0) {
      final dir = await _cacheDir();
      await File(dir.path + '/.stamp').writeAsString(DateTime.now().toIso8601String());
    }
    debugPrint('[LinUpdater] 更新 $updated/${urls.length} 个源');
    return updated;
  }
}