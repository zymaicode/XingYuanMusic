import 'dart:async';

/// [XY] v0.1.13：更新线路（一个线路 = 一种「怎么把 GitHub 资产下载下来」的方式）。
///
/// ## 为什么从「镜像前缀」升级成「线路」
///
/// v0.1.2 ~ v0.1.12 只有 `ApkMirror(prefix)` 一种形态：前缀拼在 GitHub URL 前面。
/// 这对 gh-proxy / ghfast 这类反代够用，但挡不住以后要接的东西：
///
/// | 线路 | 形态 | 前缀拼接能用吗 |
/// | --- | --- | --- |
/// | GitHub 直链 | 原地址 | ✅ |
/// | GitHub 镜像（gh-proxy / ghfast / ghproxy.net） | 前缀 + 原地址 | ✅ |
/// | **Gitee / Gitlink** | 另一套仓库 + 需要按 tag/文件名重新拼 | ❌ 要模板 |
/// | **自建服务器 / CDN** | `https://cdn.example.com/releases/{tag}/{file}` | ❌ 要模板 |
///
/// 所以这里抽象出三种形态，新增线路只加一行配置，不改下载器。
enum RouteKind {
  /// 直连原始地址。
  direct,

  /// 前缀反代：`prefix + assetUrl`。
  proxy,

  /// 模板：`template` 里的 `{tag}` / `{file}` 由 assetUrl 解析填充。
  template,
}

/// 一条下载线路。
class UpdateRoute {
  const UpdateRoute({
    required this.id,
    required this.label,
    this.kind = RouteKind.proxy,
    this.prefix = '',
    this.template,
    this.enabled = true,
    this.supportsRange = true,
  });

  /// 稳定标识（日志、评分、持久化都用它，不要用 label）。
  final String id;

  /// 展示名。
  final String label;

  final RouteKind kind;

  /// [RouteKind.proxy] 用的前缀，必须以 `/` 结尾。
  final String prefix;

  /// [RouteKind.template] 用的模板，支持 `{tag}` 与 `{file}`。
  final String? template;

  /// 是否参与调度（禁用后保留配置，便于排障与回滚）。
  final bool enabled;

  /// [XY] v0.1.42：该线路是否支持 HTTP Range（分段下载）。
  ///
  /// ## 为什么需要这个标记
  ///
  /// Gitee 的 Release 下载**忽略 Range 头** —— 实测 `-r 0-1048575` 会直接返回
  /// 完整的 55.7MB（不是 416，也不是 206，是 200 全量）。于是：
  ///
  /// 1. 分段下载必然拿不到 206 → 抛 [_RangeUnsupported]
  /// 2. 降级逻辑删掉半成品 → 整包单流重下
  /// 3. **用户选了 Gitee 就必然白跑一轮分段**，多花一次请求和几秒
  ///
  /// 标记为 `false` 后，下载器在**开始分段前**就决定走单流，不再试错。
  final bool supportsRange;

  bool get isDirect => kind == RouteKind.direct;

  /// 把 GitHub 资产地址转换成该线路的可下载地址。
  String build(String assetUrl) {
    switch (kind) {
      case RouteKind.direct:
        return assetUrl;
      case RouteKind.proxy:
        return prefix + assetUrl;
      case RouteKind.template:
        final tpl = template;
        if (tpl == null || tpl.isEmpty) return assetUrl;
        return tpl
            .replaceAll('{tag}', extractTag(assetUrl))
            .replaceAll('{file}', extractFileName(assetUrl));
    }
  }

  /// 从 `https://github.com/<owner>/<repo>/releases/download/<tag>/<file>` 取 tag。
  /// 取不到时返回空串（模板里的 `{tag}` 会被替换成空，通常说明配置或资产地址不对）。
  static String extractTag(String assetUrl) {
    final marker = '/releases/download/';
    final i = assetUrl.indexOf(marker);
    if (i < 0) return '';
    final rest = assetUrl.substring(i + marker.length);
    final slash = rest.indexOf('/');
    return slash < 0 ? rest : rest.substring(0, slash);
  }

  static String extractFileName(String assetUrl) {
    final q = assetUrl.indexOf('?');
    final clean = q < 0 ? assetUrl : assetUrl.substring(0, q);
    final slash = clean.lastIndexOf('/');
    return slash < 0 ? clean : clean.substring(slash + 1);
  }

  @override
  String toString() => 'UpdateRoute($id)';
}

/// 内置线路表。顺序只是**探测顺序**，实际下载按运行时评分选。
///
/// ## 加一条新线路怎么改
///
/// 1. 反代类（如另一个 gh 镜像）：
///    ```dart
///    UpdateRoute(id: 'gh-mirror-x', label: '镜像 X', prefix: 'https://x.example/'),
///    ```
/// 2. 托管类（Gitee / Gitlink / 自建 CDN）：
///    ```dart
///    UpdateRoute(
///      id: 'gitee',
///      label: 'Gitee 镜像',
///      kind: RouteKind.template,
///      template: 'https://gitee.com/<user>/<repo>/raw/main/dist/{tag}/{file}',
///    ),
///    ```
///    注意这类线路要求你**真的把 APK 同步过去**，否则会 404；
///    下载器会把它当普通失败并降权，不会卡住。
const List<UpdateRoute> kUpdateRoutes = <UpdateRoute>[
  UpdateRoute(id: 'github', label: 'GitHub 直链', kind: RouteKind.direct),
  // [XY] v0.1.37：Gitee 国内分发（不依赖代理、不受 GitHub 域名影响）。
  //
  // ## 为什么用 template 形态
  //
  // Gitee 的 Release 下载地址是另一套路径，无法用前缀反代：
  //   GitHub  https://github.com/<owner>/<repo>/releases/download/<tag>/<file>
  //   Gitee   https://gitee.com/<owner>/<repo>/releases/download/<tag>/<file>
  // 好在 `{tag}` 与 `{file}` 都能从 GitHub assetUrl 里解析出来，模板一填即通。
  //
  // ## 前提
  //
  // **每次发版必须同时传到 Gitee**（同名文件、同 tag），否则这条线路 404。
  // 下载器会把它当普通失败并降权，不会卡住主流程。
  //
  // ## 实测（2026-12-13）
  //
  // 匿名下载 55.7MB：1892 KB/s，用时 30.2s；仓库必须设为**公开**，
  // 否则匿名请求 403（新仓库默认私有，建完要 PATCH 改公开）。
  UpdateRoute(
    id: 'gitee',
    label: 'Gitee（国内）',
    kind: RouteKind.template,
    template:
        'https://gitee.com/zymaicode/XingYuanMusic/releases/download/{tag}/{file}',
    // Gitee 忽略 Range 头，只能整包单流（见 [supportsRange] 的说明）。
    supportsRange: false,
  ),
  UpdateRoute(
    id: 'gh-proxy',
    label: '镜像 gh-proxy.com',
    prefix: 'https://gh-proxy.com/',
  ),
  UpdateRoute(
    id: 'ghfast',
    label: '镜像 ghfast.top',
    prefix: 'https://ghfast.top/',
  ),
  UpdateRoute(
    id: 'ghproxy-net',
    label: '镜像 ghproxy.net',
    prefix: 'https://ghproxy.net/',
  ),
];
