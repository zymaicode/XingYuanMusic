import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/services/xy_event.dart';
import 'release_info.dart';

/// 从 302 的 Location 头解析 tag 名。
///
/// `/releases/latest` 的 Location 形如
/// `https://github.com/<owner>/<repo>/releases/tag/v5.6.5`。
/// 解析不出返回 null（回退链路放弃，不抛异常）。
String? parseTagFromRedirectLocation(String? location) {
  if (location == null) return null;
  const marker = '/releases/tag/';
  final start = location.indexOf(marker);
  if (start < 0) return null;
  var tag = location.substring(start + marker.length);
  for (final separator in const ['?', '#', '/']) {
    final end = tag.indexOf(separator);
    if (end >= 0) tag = tag.substring(0, end);
  }
  tag = tag.trim();
  return tag.isEmpty ? null : tag;
}

/// GitHub Release 客户端：REST API 为主链路，HTML 302 为回退链路。
///
/// 为什么需要回退：部分网络环境下 `api.github.com` 易超时，且未鉴权
/// 限额 60 次/小时/IP。`github.com/<repo>/releases/latest` 的 302
/// `Location` 头能给出同样的 tag 名，且不消耗 API 配额。
class GithubReleaseClient implements ReleaseSource {
  GithubReleaseClient({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              sendTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 8),
              // 非 2xx/302 也交回调用方，由状态码分支处理，不抛异常
              validateStatus: (_) => true,
            ),
          );

  /// 检测目标（唯一来源；换仓库只改这两行）
  /// 分发仓库 owner。
  ///
  /// 更新检查与下载页都从这里拼 URL，**改仓库只需改这一处**。
  static const String owner = 'zymaicode';

  /// 分发仓库名。
  static const String repo = 'XingYuanMusic';

  /// [XY] v0.1.37：Gitee 侧的仓库归属。
  ///
  /// 与 GitHub 同名但**独立分发**：每次发版要同时传到两边（同名文件、同 tag），
  /// Gitee 既是下载线路（[UpdateRoute] id=`gitee`），也是更新检查的最终兜底。
  static const String giteeOwner = 'zymaicode';
  static const String giteeRepo = 'XingYuanMusic';

  /// GitHub 要求 User-Agent 非空，显式声明产品标识避免被拒。
  ///
  /// ⚠️ **必须是纯 ASCII**（v0.1.2 修）：这里曾经写 `'星缘音乐'`，而 dart:io 的
  /// HttpClient 只接受 Latin-1 可编码的 header 值，中文会让请求**在发出前就抛异常**，
  /// Dio 只报 `DioException [unknown]: null`（cause 被吞），表现就是「检查更新永远失败」。
  /// 真机日志：两个 API 入口都在 1.6 秒内失败 —— 那是本地抛错，不是网络超时。
  static const String userAgent = 'XingYuanMusic-Update';

  /// 全部发布页（用户手动找历史版本用）。
  static const String releasesPageUrl =
      'https://github.com/$owner/$repo/releases';

  /// 最新发布页（GitHub 会自动 302 到最新 tag）。
  static const String latestReleasePageUrl =
      'https://github.com/$owner/$repo/releases/latest';

  static final Uri apiLatestUri = Uri.parse(
    'https://api.github.com/repos/$owner/$repo/releases/latest',
  );
  static final Uri htmlLatestUri = Uri.parse(
    'https://github.com/$owner/$repo/releases/latest',
  );

  // [XY] v0.1.2：检查更新的**镜像回退**。
  //
  // 真机实测（2026-12-10，小米 HyperOS + 移动网络）：`api.github.com` 直连直接
  // `DioException [unknown]: null`，`github.com/releases/latest` 的 302 同样失败 ——
  // 于是「检查更新」在用户手机上**一直是坏的**，用户只能自己去网页找包。
  //
  // 实测 gh-proxy.com 能代理这两条链路（API：200；HTML：200），ghfast.top 不支持 API（403）。
  // 所以顺序是：直连优先（快、少一跳），失败再走镜像。
  static const List<String> apiBaseCandidates = <String>[
    'https://api.github.com',
    'https://gh-proxy.com/https://api.github.com',
  ];

  static const List<String> htmlLatestCandidates = <String>[
    'https://github.com/$owner/$repo/releases/latest',
    'https://gh-proxy.com/https://github.com/$owner/$repo/releases/latest',
  ];

  static final Uri _fallbackHtmlUri = Uri.parse(
    'https://github.com/$owner/$repo/releases',
  );

  final Dio _dio;

  @override
  Future<ReleaseInfo?> fetchLatest() {
    // 并行跑 GitHub API / 302 / Gitee：任一条先成功就返回，
    // 避免原串行链路每条各等 8 秒、最终拖到 40 秒才失败。
    return _firstNonNull<ReleaseInfo>([
      fetchLatestDetails(),
      _fetchViaRedirect(),
      _fetchViaGitee(),
    ]);
  }

  /// 返回第一个非空结果；全部为空/失败时返回 null。
  Future<T?> _firstNonNull<T>(List<Future<T?>> futures) {
    if (futures.isEmpty) return Future<T?>.value(null);
    final completer = Completer<T?>();
    var pending = futures.length;
    for (final future in futures) {
      future
          .then((value) {
            if (value != null && !completer.isCompleted) {
              completer.complete(value);
            }
          }, onError: (Object _) {})
          .whenComplete(() {
            pending--;
            if (pending == 0 && !completer.isCompleted) {
              completer.complete(null);
            }
          });
    }
    return completer.future;
  }

  void _logFetch(String route, Stopwatch sw, {bool ok = true, String? stage}) {
    XyEvent.log('update.fetch', {
      'route': route,
      'ok': ok,
      'ms': sw.elapsedMilliseconds,
      if (stage != null) 'stage': stage,
    });
  }

  /// [XY] v0.1.37：Gitee 兜底。
  ///
  /// ## 为什么需要
  ///
  /// 上面两条链都依赖 GitHub 域（api / github.com 的 302 / 各类镜像）。
  /// 国内移动网络下这几条**同时**不可用是常态 —— 那时用户看到的是「检查更新失败」，
  /// 而我们明明在 Gitee 上放了同一版 APK。
  ///
  /// ## 关键设计：返回 GitHub 格式的 assetUrl
  ///
  /// Gitee 的下载地址是另一套路径，但 [UpdateRoute] 的各线路都以
  /// **GitHub assetUrl** 为输入（`{tag}`/`{file}` 从里面解析）。
  /// 所以这里把 Gitee 拿到的 tag/file **重新拼成 GitHub 格式的虚拟 URL**：
  ///
  /// ```
  /// https://github.com/<owner>/<repo>/releases/download/<tag>/<file>
  /// ```
  ///
  /// 这个 URL 本身可能 404（如果 GitHub 那边没这版），但没关系：
  /// - `gitee` 线路用 template 解析出 tag/file → 拼成真实 Gitee 地址 ✓
  /// - 其它线路失败只会被降权，不影响 Gitee 线路命中。
  Future<ReleaseInfo?> _fetchViaGitee() async {
    final sw = Stopwatch()..start();
    try {
      final uri = Uri.parse(
        'https://gitee.com/api/v5/repos/$giteeOwner/$giteeRepo/releases/latest',
      );
      final resp = await _dio.getUri<Map<String, dynamic>>(
        uri,
        options: Options(headers: {'User-Agent': userAgent}),
      );
      if (resp.statusCode != 200 || resp.data == null) {
        debugPrint('[UpdateCheck] Gitee 返回 ${resp.statusCode}');
        _logFetch('gitee', sw, ok: false, stage: 'http_${resp.statusCode}');
        return null;
      }
      final tagName = (resp.data!['tag_name'] as String?)?.trim();
      if (tagName == null || tagName.isEmpty) return null;

      // 找 .apk 资产
      String? apkName;
      int? apkSize;
      String? assetUrl;
      final assets = resp.data!['assets'];
      if (assets is List) {
        for (final v in assets) {
          if (v is! Map<String, dynamic>) continue;
          final n = (v['name'] as String?) ?? '';
          if (n.toLowerCase().endsWith('.apk')) {
            apkName = n;
            final rawSize = v['size'];
            apkSize = rawSize is num ? rawSize.toInt() : null;
            assetUrl = (v['browser_download_url'] as String?)?.trim();
            break;
          }
        }
      }
      if (apkName == null) {
        debugPrint('[UpdateCheck] Gitee release 里没有 .apk 资产');
        _logFetch('gitee', sw, ok: false, stage: 'no_asset');
        return null;
      }

      final syntheticUrl =
          'https://github.com/$owner/$repo/releases/download/$tagName/$apkName';
      // Gitee Release API 的 assets 往往没有 size 字段；用 HEAD 补一次 Content-Length，
      // 否则更新面板拿不到总大小，会一直显示“准备中”。
      if (apkSize == null || apkSize <= 0) {
        apkSize = await _probeContentLength(assetUrl);
      }
      debugPrint('[UpdateCheck] 经 Gitee 兜底命中 $tagName / $apkName');
      _logFetch('gitee', sw);
      return ReleaseInfo.fromTag(
        tagName: tagName,
        htmlUrl:
            'https://gitee.com/$giteeOwner/$giteeRepo/releases/tag/$tagName',
        body: (resp.data!['body'] as String?) ?? '',
        androidApkUrl: syntheticUrl,
        androidApkSize: apkSize,
      );
    } catch (e) {
      debugPrint('[UpdateCheck] Gitee 兜底失败: $e');
      _logFetch('gitee', sw, ok: false, stage: 'exception');
      return null;
    }
  }

  /// 轻量探测 Gitee 资产的 Content-Length；失败返回 null，不阻断更新检查。
  Future<int?> _probeContentLength(String? url) async {
    if (url == null || url.isEmpty) return null;
    try {
      final resp = await _dio.headUri<dynamic>(
        Uri.parse(url),
        options: Options(
          headers: {'User-Agent': userAgent},
          followRedirects: true,
          validateStatus: (s) => s == 200,
        ),
      );
      final len = int.tryParse(
        resp.headers.value(Headers.contentLengthHeader) ?? '',
      );
      if (len != null && len > 0) return len;
      final contentRange = resp.headers.value('content-range');
      if (contentRange != null) {
        final slash = contentRange.lastIndexOf('/');
        if (slash >= 0) {
          final total = int.tryParse(contentRange.substring(slash + 1));
          if (total != null && total > 0) return total;
        }
      }
    } catch (_) {}
    return null;
  }

  /// 读取完整 Release 元数据。Windows 自动更新需要更新日志与 ZIP 资产，
  /// 因此不使用只有 tag 的 302 回退结果。
  Future<ReleaseInfo?> fetchLatestDetails() => _fetchViaApi();

  /// 主链路：GitHub REST API（直连 / 镜像并行）。
  Future<ReleaseInfo?> _fetchViaApi() => _firstNonNull<ReleaseInfo>(
    apiBaseCandidates.map(_fetchViaApiBase).toList(),
  );

  Future<ReleaseInfo?> _fetchViaApiBase(String apiBase) async {
    final uri = Uri.parse(
      apiBase + '/repos/' + owner + '/' + repo + '/releases/latest',
    );
    final sw = Stopwatch()..start();
    final route = apiBase == apiBaseCandidates.first
        ? 'api_direct'
        : 'api_mirror';
    try {
      final response = await _dio.getUri<Map<String, dynamic>>(
        uri,
        options: Options(
          headers: {
            'User-Agent': userAgent,
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
          },
        ),
      );
      if (response.statusCode != 200 || response.data == null) {
        debugPrint(
          '[UpdateCheck] API 返回 ${response.statusCode}（$apiBase），试下一个入口',
        );
        _logFetch(route, sw, ok: false, stage: 'http_${response.statusCode}');
        return null;
      }
      final tagName = (response.data!['tag_name'] as String?)?.trim();
      if (tagName == null || tagName.isEmpty) {
        debugPrint('[UpdateCheck] API 响应缺少 tag_name，转回退链路');
        return null;
      }
      final htmlUrl = (response.data!['html_url'] as String?)?.trim();
      final body = (response.data!['body'] as String?) ?? '';
      final bareVersion = tagName.replaceFirst(RegExp(r'^[vV]'), '');
      final assetName = 'md3music-windows-$bareVersion.zip';
      final assets = response.data!['assets'];
      Map<String, dynamic>? windowsAsset;
      // [XY] v0.1.2：应用内更新用的 Android APK 资产（取第一个 .apk；.sha256 会被过滤）
      Map<String, dynamic>? apkAsset;
      if (assets is List) {
        for (final value in assets) {
          if (value is! Map<String, dynamic>) continue;
          final assetFullName = (value['name'] as String?) ?? '';
          if (assetFullName == assetName) windowsAsset = value;
          if (apkAsset == null &&
              assetFullName.toLowerCase().endsWith('.apk')) {
            apkAsset = value;
          }
        }
      }
      final digest = windowsAsset?['digest'] as String?;
      _logFetch(route, sw);
      return ReleaseInfo.fromTag(
        tagName: tagName,
        htmlUrl: (htmlUrl == null || htmlUrl.isEmpty)
            ? _fallbackHtmlUri.toString()
            : htmlUrl,
        body: body,
        windowsZipUrl: windowsAsset?['browser_download_url'] as String?,
        windowsZipSize: windowsAsset?['size'] as int?,
        windowsZipDigest: digest,
        androidApkUrl: apkAsset?['browser_download_url'] as String?,
        androidApkSize: apkAsset?['size'] as int?,
        androidApkDigest: apkAsset?['digest'] as String?,
      );
    } catch (error) {
      // Dio 的 toString 只有 `[unknown]: null`，真正原因在 error 字段里
      final cause = error is DioException
          ? (error.error?.toString() ?? error.message ?? '')
          : error.toString();
      debugPrint('[UpdateCheck] API 查询失败（$apiBase）：$cause');
      _logFetch(route, sw, ok: false, stage: 'exception');
      return null;
    }
  }

  /// 回退链路：读 `/releases/latest` 的 302 Location，不消耗 API 配额（同样带镜像）。
  Future<ReleaseInfo?> _fetchViaRedirect() async {
    for (final base in htmlLatestCandidates) {
      final info = await _fetchViaRedirectUrl(base);
      if (info != null) return info;
    }
    return null;
  }

  Future<ReleaseInfo?> _fetchViaRedirectUrl(String url) async {
    final sw = Stopwatch()..start();
    final route = url == htmlLatestCandidates.first
        ? 'redirect_direct'
        : 'redirect_mirror';
    try {
      final response = await _dio.getUri<void>(
        Uri.parse(url),
        options: Options(
          headers: {'User-Agent': userAgent},
          // 关闭跟随重定向，否则拿不到 Location 头
          followRedirects: false,
          validateStatus: (_) => true,
        ),
      );
      final tagName = parseTagFromRedirectLocation(
        response.headers.value('location'),
      );
      if (tagName == null) {
        debugPrint('[UpdateCheck] 回退链路未解析出 tag（status=${response.statusCode}）');
        _logFetch(route, sw, ok: false, stage: 'parse_tag');
        return null;
      }
      _logFetch(route, sw);
      return ReleaseInfo.fromTag(
        tagName: tagName,
        htmlUrl: 'https://github.com/$owner/$repo/releases/tag/$tagName',
      );
    } catch (error) {
      debugPrint('[UpdateCheck] 回退链路失败：$error');
      _logFetch(route, sw, ok: false, stage: 'exception');
      return null;
    }
  }
}
