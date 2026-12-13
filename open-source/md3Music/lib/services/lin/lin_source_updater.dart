// [Luolin] 内置源在线更新服务（2026-11-18）
// 落雪App稳定的关键：源脚本通过checkUpdate自动更新。我们内置的是asset快照，
// WebView里checkUpdate常失败。本服务从官方URL拉最新脚本缓存到本地，
// bootstrap加载内置源时优先用缓存（最新版），asset仅作兜底。
// 铁律10可逆：删除本服务+移除bootstrap调用即回到纯asset加载。
//
// ## [XY] v0.1.9 两处修正
//
// ### 1) 原表只覆盖 2 个源，且其中一个是「旧版快照」
//
// 原表：`fish` + `xinghai2`。而 `xinghai2.js`（21572B）与仓库的
// `xinghai/3.2.18.js` **字节数完全一致** —— 它就是 `xinghai` 的数个版本之前的快照。
// 于是出现两个错误：
//
// - 真正该更新的 `xinghai.js`（25332B = 3.2.22，仓库已到 3.2.23）**从来没被更新过**；
// - 被更新的 `xinghai2` 拉的是 `xinghai/latest.js`，等于把最新版写成旧文件名，
//   与 `xinghai.js` 并存 → 同一个源被加载两次。
//
// 真机日志（2026-12-11 13:30）里 `builtin:xinghai/wy` 与 `builtin:xinghai2/wy`
// 双双失败，很难说与这种重复加载无关。
//
// 现在：表覆盖全部内置源（路径逐个核对过仓库真实结构），并**移除 xinghai2**
// —— 它是历史残留，由 bootstrap 默认禁用（见 kDefaultDisabledSources）。
//
// ### 2) 原来是裸 HttpClient 直连 raw.githubusercontent.com
//
// 与应用内更新（v0.1.2 已修）是同一类问题：GitHub 域在移动网络下直连几乎必挂。
// 现在统一走 [GithubRawFetcher]（直连 → gh-proxy → ghfast → ghproxy.net）。
//
// 铁律10可逆：删除本服务 + 移除 bootstrap 调用即回到纯 asset 加载。

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/services/xy_event.dart';
import 'github_raw_fetcher.dart';

class LinSourceUpdater {
  LinSourceUpdater._();
  static final LinSourceUpdater instance = LinSourceUpdater._();

  /// [XY] v0.1.35：自建音源镜像（优先于 GitHub 链）。
  ///
  /// ## 为什么加这一层
  ///
  /// GitHub 系（含 gh-proxy/ghfast/ghproxy）在国内移动网络下不稳定，
  /// 而且上游项目随时可能停更。自建镜像由服务器定时从上游同步，
  /// 并在首次同步时固化一份永久镜像 —— 上游挂了也不影响已镜像的源。
  ///
  /// ## 为什么不是替换而是并存
  ///
  /// 自建服务器的带宽/位置不一定每次都比 GitHub 快（见实测：fish.js 6.2s），
  /// 所以**只把它当作第一候选**，失败仍然回退到原有 GitHub 链。
  /// 任何一环挂了都还有备选，这才是真正的冗余。
  static const String _selfBase = 'https://chuanyunyunzang.art/xy-sources';

  static const String _base =
      'https://raw.githubusercontent.com/pdone/lx-music-source/main/';

  /// 内置源文件名（不含 .js）-> 仓库中的 latest 路径。
  ///
  /// 路径已按仓库 `git/trees/HEAD?recursive=1` 的真实结构逐个核对（2026-12-11）。
  /// 注意 `sixyin` 在 `archive/` 下 —— 它已被上游归档，但仍然可用，故保留。
  static const Map<String, String> urls = <String, String>{
    'changqing': _base + 'changqing/latest.js',
    'fish': _base + 'fish/latest.js',
    'flower': _base + 'flower/latest.js',
    'helloworld': _base + 'helloworld/latest.js',
    'huanyin': _base + 'huanyin/latest.js',
    'huibq': _base + 'huibq/latest.js',
    'sixyin': _base + 'archive/sixyin/latest.js',
    'xinghai': _base + 'xinghai/latest.js',
    'xinglan': _base + 'xinglan/latest.js',
  };

  /// `xinghai2` 不在此表中：它是 `xinghai` 旧版本（3.2.18）的快照，已由 bootstrap 默认禁用。
  static const Set<String> retired = <String>{'xinghai2'};

  static const _refreshInterval = Duration(days: 2);

  Future<Directory> _cacheDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(base.path + '/luolin_sources/.cache');
    await dir.create(recursive: true);
    return dir;
  }

  /// 读某内置源的缓存脚本（若存在）；返回 null 表示用 asset 兜底。
  Future<String?> readCached(String fileName) async {
    try {
      final dir = await _cacheDir();
      final safeName = fileName.endsWith('.js') ? fileName : '$fileName.js';
      final f = File(dir.path + '/$safeName');
      if (await f.exists()) return f.readAsString();
    } catch (_) {}
    return null;
  }

  /// 后台拉取最新脚本更新缓存。失败静默（保留旧缓存/asset）。
  /// [force] 手动更新时忽略刷新间隔。
  ///
  /// 返回成功更新的源数量。失败原因通过 [onLog] 暴露（v0.1.9 起不再只 debugPrint），
  /// 因为「更新通道断了」这件事用户与开发者都该看得见。
  Future<int> refreshAll({
    bool force = false,
    void Function(String message)? onLog,
  }) async {
    final log = onLog ?? debugPrint;
    final dir = await _cacheDir();
    if (!force) {
      final stamp = File(dir.path + '/.stamp');
      if (await stamp.exists()) {
        final age = DateTime.now().difference(await stamp.lastModified());
        if (age < _refreshInterval) return 0;
      }
    }
    var updated = 0;
    var fromSelf = 0;
    final refreshSw = Stopwatch()..start();
    for (final e in urls.entries) {
      final oneSw = Stopwatch()..start();
      // ① 优先自建镜像（快、可控、上游停更也不影响）
      var text = await _fetchSelf(e.key, log);
      var origin = 'self';
      if (text != null) {
        fromSelf++;
      } else {
        origin = 'github';
        // ② 回退到 GitHub 链（直连 → gh-proxy → ghfast → ghproxy.net）
        text = await GithubRawFetcher.instance.fetchText(
          e.value,
          // 源脚本必须含 lx 的元信息；否则多半是镜像返回的错误页
          validate: (t) => t.contains('lx.on') || t.contains('@name'),
          onLog: log,
        );
      }
      oneSw.stop();
      if (text == null) {
        log('[LinUpdater] ${e.key} 更新失败（自建 + GitHub 链均不可用）');
        XyEvent.log('source.update', {
          'name': e.key,
          'ok': false,
          'ms': oneSw.elapsedMilliseconds,
        });
        continue;
      }
      // 每源来源与耗时 —— 这是判断「自建镜像到底比 GitHub 快多少」的原始数据
      XyEvent.log('source.update', {
        'name': e.key,
        'ok': true,
        'from': origin,
        'chars': text.length,
        'ms': oneSw.elapsedMilliseconds,
      });
      try {
        await File(dir.path + '/${e.key}.js').writeAsString(text);
        updated++;
      } catch (err) {
        log('[LinUpdater] ${e.key} 写入失败: $err');
      }
    }
    if (updated > 0) {
      await File(dir.path + '/.stamp').writeAsString(DateTime.now().toIso8601String());
    }
    refreshSw.stop();
    log('[LinUpdater] 更新 $updated/${urls.length} 个源（其中 $fromSelf 个来自自建镜像）');
    XyEvent.log('source.refresh', {
      'total': urls.length,
      'updated': updated,
      'fromSelf': fromSelf,
      'ms': refreshSw.elapsedMilliseconds,
    });
    return updated;
  }

  /// 从自建镜像拉一个源。返回 null 表示不可用（调用方回退 GitHub 链）。
  ///
  /// 自建镜像的路径是扁平的（`/xy-sources/xinghai.js`），与上游的
  /// `xinghai/latest.js` 不同，所以不能复用 [GithubRawFetcher] 的前缀拼接。
  Future<String?> _fetchSelf(
    String name,
    void Function(String) log,
  ) async {
    final target = '$_selfBase/$name.js';
    final client = HttpClient()..connectionTimeout = GithubRawFetcher.connectTimeout;
    try {
      final req = await client.getUrl(Uri.parse(target));
      req.headers.set('User-Agent', 'XingYuanMusic-SourceUpdater');
      final resp = await req.close().timeout(GithubRawFetcher.totalTimeout);
      if (resp.statusCode != 200) {
        log('[LinUpdater] 自建镜像 $name -> HTTP ${resp.statusCode}');
        return null;
      }
      final text = await resp.transform(const Utf8Decoder()).join();
      // 与 GitHub 链同样的内容校验：防止把 404 页面写进缓存
      if (!(text.contains('lx.on') || text.contains('@name'))) {
        log('[LinUpdater] 自建镜像 $name -> 内容校验不通过');
        return null;
      }
      log('[LinUpdater] 自建镜像 $name -> OK（${text.length} 字符）');
      return text;
    } catch (e) {
      log('[LinUpdater] 自建镜像 $name -> $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
