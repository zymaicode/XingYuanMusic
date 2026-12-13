import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/services/xy_event.dart';

/// [XY] 落雪音源脚本自更新服务
///
/// ## 为什么要自己做
///
/// 落雪原生有 `checkUpdate` 机制：脚本自己检查版本，通过 `showUpdateAlert` 通知宿主。
/// 但在 WebView 沙箱里，脚本的发起的更新检查经常失败（网络/跨域），
/// 而且**最坏的情况是脚本本身已经失效** —— 那时连检查都跑不起来。
///
/// 所以宿主侧必须**独立**拉取最新脚本，不能依赖脚本自检。
///
/// ## 机制（与落雪原生对齐）
///
/// 1. 启动时 / 定期（2 天）从上游拉取 `latest.js`
/// 2. 校验内容（必须含 `@name` 或 `lx.` 特征，防止拉到错误页面）
/// 3. 写入本地缓存目录
/// 4. 加载时**缓存优先，asset 兜底**
/// 5. 拉取失败**静默**（保留旧缓存/asset，不影响使用）
///
/// ## 可逆性
///
/// 删除本文件 + 移除调用点 = 回到纯 asset 加载。
class XySourceUpdater {
  XySourceUpdater._();
  static final XySourceUpdater instance = XySourceUpdater._();

  /// [XY] v0.1.35：自建音源镜像（第一候选）。
  ///
  /// 与 [LinSourceUpdater] 共用同一个服务器目录 —— 两个更新器虽然实现独立
  /// （按用户要求都保留，互为冗余），但下载源应一致，避免「一个更新了另一个没有」。
  static const String _selfBase = 'https://chuanyunyunzang.art/xy-sources';

  /// 上游源列表（name -> url）
  ///
  /// 统一走 ghproxy 加速（国内直连 raw.githubusercontent 常失败）。
  /// 注意：这是**兜底**通道，正常情况下会先试 [_selfBase]。
  static const String _base =
      'https://ghproxy.net/raw.githubusercontent.com/pdone/lx-music-source/main';

  /// 已知可用源；`lx` 目录 404（上游无此源），已排除。
  static const Map<String, String> sources = <String, String>{
    'sixyin': '$_base/sixyin/latest.js',
    'huibq': '$_base/huibq/latest.js',
    'flower': '$_base/flower/latest.js',
    'fish': '$_base/fish/latest.js',
    'changqing': '$_base/changqing/latest.js',
    'huanyin': '$_base/huanyin/latest.js',
    'xinghai': '$_base/xinghai/latest.js',
  };

  /// 刷新间隔：与落雪原生保持一致的思路（避免频繁请求）
  static const Duration refreshInterval = Duration(days: 2);

  Future<Directory> _cacheDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/xy_sources/.cache');
    await dir.create(recursive: true);
    return dir;
  }

  /// 读缓存脚本；返回 null 表示用 asset 兜底。
  Future<String?> readCached(String name) async {
    try {
      final dir = await _cacheDir();
      final safe = name.endsWith('.js') ? name : '$name.js';
      final f = File('${dir.path}/$safe');
      if (await f.exists()) {
        final text = await f.readAsString();
        return text.isEmpty ? null : text;
      }
    } catch (e) {
      debugPrint('[XyUpdater] readCached $name 失败: $e');
    }
    return null;
  }

  /// 校验脚本内容是否像一份 lx 音源脚本。
  /// 目的：防止把 404 HTML / 错误页写进缓存。
  static bool _looksLikeLxScript(String text) {
    if (text.length < 200) return false;
    return text.contains('@name') ||
        text.contains('lx.on') ||
        text.contains('globalThis.lx');
  }

  /// 拉取全部源并更新缓存。
  ///
  /// 返回成功更新的数量。失败静默。
  Future<int> refreshAll({bool force = false}) async {
    final dir = await _cacheDir();
    final stamp = File('${dir.path}/.stamp');

    if (!force && await stamp.exists()) {
      final age = DateTime.now().difference(await stamp.lastModified());
      if (age < refreshInterval) {
        debugPrint('[XyUpdater] 未到刷新间隔（${age.inHours}h），跳过');
        return 0;
      }
    }

    var updated = 0;
    var failed = 0;

    for (final e in sources.entries) {
      final name = e.key;
      final url = e.value;
      final oneSw = Stopwatch()..start();
      try {
        // ① 优先自建镜像；② 失败回退 ghproxy 上游（见 _selfBase 的说明）
        var text = await _fetch('$_selfBase/$name.js');
        final fromSelf = text != null;
        if (text == null) text = await _fetch(url);
        oneSw.stop();
        XyEvent.log('source.update.xy', {
          'name': name,
          'ok': text != null,
          'from': fromSelf ? 'self' : 'ghproxy',
          'ms': oneSw.elapsedMilliseconds,
        });
        if (text == null) {
          failed++;
          continue;
        }
        if (!_looksLikeLxScript(text)) {
          debugPrint('[XyUpdater] $name 内容不像 lx 脚本，跳过（${text.length} 字符）');
          failed++;
          continue;
        }
        await File('${dir.path}/$name.js').writeAsString(text);
        updated++;
        debugPrint('[XyUpdater] $name 更新成功（${text.length} 字符）');
      } catch (err) {
        failed++;
        debugPrint('[XyUpdater] $name 更新失败: $err');
      }
    }

    if (updated > 0) {
      await stamp.writeAsString(DateTime.now().toIso8601String());
    }
    debugPrint('[XyUpdater] 本轮更新 $updated/${sources.length}，失败 $failed');
    return updated;
  }

  /// 单个 URL 拉取。返回 null 表示失败。
  Future<String?> _fetch(String url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'Mozilla/5.0 (Linux; Android 13) XY-Music');
      req.headers.set('Accept', 'text/javascript, application/javascript, */*');
      final resp = await req.close().timeout(const Duration(seconds: 30));
      if (resp.statusCode != 200) {
        debugPrint('[XyUpdater] HTTP ${resp.statusCode}: $url');
        return null;
      }
      return await resp.transform(utf8.decoder).join();
    } catch (e) {
      debugPrint('[XyUpdater] fetch $url 异常: $e');
      return null;
    } finally {
      client.close();
    }
  }

  /// 列出本地缓存的源名（供调试/设置页展示）。
  Future<List<String>> listCached() async {
    try {
      final dir = await _cacheDir();
      return dir
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .where((n) => n.endsWith('.js') && !n.startsWith('.'))
          .map((n) => n.substring(0, n.length - 3))
          .toList()
        ..sort();
    } catch (_) {
      return <String>[];
    }
  }

  /// 清除缓存（回到 asset 兜底）。
  Future<void> clearCache() async {
    try {
      final dir = await _cacheDir();
      if (await dir.exists()) await dir.delete(recursive: true);
    } catch (e) {
      debugPrint('[XyUpdater] clearCache 失败: $e');
    }
  }
}
