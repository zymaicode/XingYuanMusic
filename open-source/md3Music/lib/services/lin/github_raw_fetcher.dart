import 'dart:convert';
import 'dart:io';

/// [XY] v0.1.9：GitHub 原始文件拉取（带镜像回退）。
///
/// ## 为什么单独抽一个
///
/// 项目里有两处要拿 GitHub 上的文件：
/// ① 应用内更新的 Release 资产（`lib/modules/update/`）；
/// ② 内置音源脚本的最新版（`lin_source_updater.dart`）。
///
/// ① 早就做了镜像回退（v0.1.2，实测设备上 `api.github.com` 直连必挂）；
/// ② 一直是裸 `HttpClient` 直连 `raw.githubusercontent.com` —— 而这两条都是 GitHub 域，
/// 网络环境对它们一视同仁。**这属于同一类问题被修了一半。**
///
/// ## 为什么用 HttpClient 而不是 dio
///
/// 这里只要「拿到一段文本」，不需要 dio 的拦截器/取消/表单能力。
/// 用 SDK 自带 HttpClient 少一层依赖，也便于在 WebView 之外的线程安全调用。
///
/// ## 可逆性
///
/// 删除本文件 + 让调用方回到直连 URL 即恢复原状。
class GithubRawFetcher {
  GithubRawFetcher._();
  static final GithubRawFetcher instance = GithubRawFetcher._();

  /// 镜像前缀。顺序 = 尝试顺序：直连优先（少一跳、开发者网络下最快），
  /// 失败依次走公共镜像。
  ///
  /// 实测（2026-12-11，`xinghai/latest.js`）：四个入口都 200 且内容一致，
  /// 所以顺序不影响正确性，只影响速度。
  static const List<String> mirrorPrefixes = <String>[
    '',
    'https://gh-proxy.com/',
    'https://ghfast.top/',
    'https://ghproxy.net/',
  ];

  static const Duration connectTimeout = Duration(seconds: 12);
  static const Duration totalTimeout = Duration(seconds: 25);

  /// 拉取 [url]（必须是 GitHub 原始地址），返回文本；全部入口失败返回 null。
  ///
  /// [validate] 用于剔除「镜像返回 200 但内容不对」的情况（例如错误页 HTML）。
  Future<String?> fetchText(
    String url, {
    bool Function(String text)? validate,
    void Function(String message)? onLog,
  }) async {
    for (final prefix in mirrorPrefixes) {
      final target = prefix.isEmpty ? url : prefix + url;
      final label = prefix.isEmpty ? '直连' : prefix.replaceAll('https://', '');
      final client = HttpClient()..connectionTimeout = connectTimeout;
      try {
        final req = await client.getUrl(Uri.parse(target));
        req.headers.set('User-Agent', 'XingYuanMusic-SourceUpdater');
        final resp = await req.close().timeout(totalTimeout);
        if (resp.statusCode != 200) {
          onLog?.call('[GithubRaw] $label -> HTTP ${resp.statusCode}');
          continue;
        }
        final text = await resp.transform(const Utf8Decoder()).join();
        if (validate != null && !validate(text)) {
          onLog?.call('[GithubRaw] $label -> 内容校验不通过，跳过');
          continue;
        }
        onLog?.call('[GithubRaw] $label -> OK（${text.length} 字符）');
        return text;
      } catch (e) {
        onLog?.call('[GithubRaw] $label -> $e');
      } finally {
        client.close(force: true);
      }
    }
    return null;
  }
}
