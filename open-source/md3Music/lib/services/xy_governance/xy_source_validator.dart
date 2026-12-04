import 'dart:convert';

/// [XY] 源脚本合法性校验 + 网络目标护栏
///
/// 参考 ll music 的 `lin_source_validator.dart`。
///
/// ## 两个职责
///
/// 1. **脚本合法性**：拦截明显不是源脚本的文件（HTML 错误页、二进制垃圾等）
/// 2. **网络目标护栏**：阻止脚本访问回环/内网地址
///
/// ## 为什么需要网络护栏
///
/// 源脚本运行在 WebView 里，通过我们的 Dart 桥出网。
/// 如果不加限制，一个恶意脚本可以：
///
/// ```
/// fetch('http://127.0.0.1:8080/admin')      // 打本地服务
/// fetch('http://192.168.1.1/config')        // 打路由器
/// fetch('http://169.254.169.254/...')       // 打云元数据
/// ```
///
/// **这是真实的攻击面** —— 社区脚本来源不可控。
///
/// ## 例外：宿主自己的服务
///
/// md3Music 的 `kugou_api_server` 跑在 `127.0.0.1:5xxxx`，
/// 它虽在回环段，但属应用自身后端、目标不可被脚本控制，**必须放行**。
///
/// ## 可逆性
/// 删除本文件 + 移除调用点 = 回到无校验原状。
class XySourceValidator {
  XySourceValidator._();

  /// 脚本体积上限（4MB）。
  ///
  /// 防止把几 MB 的压缩包/恶意填充塞进 WebView。
  static const int maxScriptBytes = 4 * 1024 * 1024;

  /// 头部块注释搜索窗口（上游只读开头，避免误匹配正文里的 @xxx）。
  static const int _headerWindow = 4000;

  /// 校验结果。
  static XyScriptValidation validate(String rawScript) {
    // 去 BOM
    var script = rawScript;
    if (script.startsWith('\uFEFF')) script = script.substring(1);

    if (script.trim().isEmpty) {
      return const XyScriptValidation(ok: false, errors: ['脚本内容为空']);
    }

    final bytes = utf8.encode(script);
    if (bytes.length > maxScriptBytes) {
      return XyScriptValidation(
        ok: false,
        errors: [
          '脚本过大（' + (bytes.length / 1048576).toStringAsFixed(1) + 'MB，上限 4MB）',
        ],
      );
    }

    // 规则 1：必须以块注释开头
    final headTrim = script.replaceFirst(RegExp(r'^\s+'), '');
    if (!headTrim.startsWith('/*')) {
      return const XyScriptValidation(
        ok: false,
        errors: ['无效的源脚本：必须以 /* 块注释声明元信息开头（@name/@version/@author）'],
      );
    }

    final headerEnd = headTrim.indexOf('*/');
    if (headerEnd < 0 || headerEnd > _headerWindow) {
      return const XyScriptValidation(
        ok: false,
        errors: ['无效的源脚本：开头的 /* 块注释未在 4000 字符内闭合'],
      );
    }

    // 规则 2：必须有 @name
    final header = headTrim.substring(0, headerEnd);
    final nameMatch = RegExp(r'@name\s+([^\r\n*]+)').firstMatch(header);
    final name = nameMatch?.group(1)?.trim() ?? '';
    if (name.isEmpty) {
      return const XyScriptValidation(
        ok: false,
        errors: ['缺少 @name：脚本必须声明音源名称'],
      );
    }

    // 规则 3：必须引用 lx API
    //
    // ## 踩坑记录（重要）
    //
    // 最初写成「必须含 'lx.' 或 'globalThis.lx'」，结果把 **fish 源误杀了**。
    //
    // 原因：fish 是**混淆过**的脚本，lx API 以字符串形式出现
    // （如 `_0x1f0227['lx']`），不会有可读的 `lx.` 调用。
    //
    // 而 fish 恰恰是我们实测成功率最高的源。
    //
    // 教训：**校验规则不能用「代码看起来像什么」判断**，
    // 混淆/压缩是常态。只做最低限度的结构性检查。
    final hasLxRef =
        script.contains('lx') ||
        script.contains("'lx'") ||
        script.contains('"lx"');
    if (!hasLxRef) {
      return const XyScriptValidation(
        ok: false,
        errors: ['未找到 lx 引用：这不是有效的源脚本'],
      );
    }

    return XyScriptValidation(ok: true, errors: const [], name: name);
  }

  /// 网络目标放行判定。
  ///
  /// 返回 null 表示放行；否则返回拦截原因。
  ///
  /// [hostApiBaseUrl] 是宿主自己的服务基址（如 `http://127.0.0.1:5xxxx`），
  /// 它虽在回环段，但属应用自身后端，必须放行。
  static String? networkBlockReason(String url, {String hostApiBaseUrl = ''}) {
    final uri = Uri.tryParse(url);
    if (uri == null) return '无法解析的 URL';

    // 只允许 http/https
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      return '不支持的协议: ' + uri.scheme;
    }

    final host = uri.host.toLowerCase();
    if (host.isEmpty) return null;

    // 宿主自身服务放行
    if (hostApiBaseUrl.isNotEmpty) {
      final own = Uri.tryParse(hostApiBaseUrl);
      if (own != null &&
          own.host.toLowerCase() == host &&
          own.port == uri.port) {
        return null;
      }
    }

    if (isPrivateHost(host)) {
      return '禁止访问内网地址: ' + host;
    }

    return null;
  }

  /// 回环 / 私有网段 / 链路本地 / .local 判定。
  static bool isPrivateHost(String host) {
    final h = host.toLowerCase();

    // 回环
    if (h == 'localhost' || h == '127.0.0.1' || h == '::1') return true;
    if (h.startsWith('127.')) return true;

    // .local（mDNS）
    if (h.endsWith('.local')) return true;

    // 链路本地（云元数据 169.254.169.254 在这里）
    if (h.startsWith('169.254.')) return true;

    // IPv6 回环与链路本地
    if (h == '[::1]' || h.startsWith('fe80:')) return true;

    // IPv4 私有网段
    final parts = h.split('.');
    if (parts.length == 4) {
      final a = int.tryParse(parts[0]);
      final b = int.tryParse(parts[1]);
      if (a != null && b != null) {
        if (a == 10) return true; // 10.0.0.0/8
        if (a == 172 && b >= 16 && b <= 31) return true; // 172.16.0.0/12
        if (a == 192 && b == 168) return true; // 192.168.0.0/16
        if (a == 100 && b >= 64 && b <= 127) return true; // CGNAT
        if (a == 0) return true;
      }
    }

    return false;
  }
}

/// 校验结果。
class XyScriptValidation {
  final bool ok;
  final List<String> errors;
  final String? name;

  const XyScriptValidation({required this.ok, required this.errors, this.name});
}
