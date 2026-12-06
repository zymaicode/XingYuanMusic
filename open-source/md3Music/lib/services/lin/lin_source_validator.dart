// [Luolin] 导入源校验（T-045 / TRD §22.3 §22.4）。
//
// 职责：把「用户选的 js 文件/链接」变成「可安全落库的源」，对应三类检查：
//   1. 结构校验：对齐上游 lx-music-desktop `main/userApi/utils.ts` 的规则——
//      必须以 /* 块注释开头（否则上游报「无效的自定义源文件」）、头部声明
//      @name/@description/@author/@homepage/@version，超长按 24/36/56/1024/36 截断。
//   2. 身份与可审计：算 SHA-256 + 体积，供「更新前后 diff」与审计日志使用。
//   3. 来源护栏：仅接受 HTTPS；拒绝回环与内网目标（TRD §22.3「禁止访问 127.0.0.1 与内网段」）。
//
// 注：TRD §22.4 已更正「apiVersion 字段上游不存在」，故本校验**不要求 apiVersion**；
// 真实可用性由 LinSourceVerifier 在运行时（loadScript+init）验证，不靠正则猜混淆代码。
//
// 铁律 10（可逆）：本文件独立，删除即回到「无校验」原状。
import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 脚本头部元信息（字段与上游 parseScriptInfo 对齐）。
class LinScriptInfo {
  final String name;
  final String description;
  final String author;
  final String homepage;
  final String version;
  final int sizeBytes;
  final String sha256;
  const LinScriptInfo({
    required this.name,
    required this.description,
    required this.author,
    required this.homepage,
    required this.version,
    required this.sizeBytes,
    required this.sha256,
  });

  /// 短哈希（前 8 位），用于导入源稳定 id 与 UI 展示。
  String get shortHash => sha256.length >= 8 ? sha256.substring(0, 8) : sha256;

  @override
  String toString() => 'LinScriptInfo($name v$version $sizeBytes B ${shortHash})';
}

/// 校验结果。
class LinScriptValidation {
  final bool ok;
  final List<String> errors;
  final LinScriptInfo? info;
  const LinScriptValidation({required this.ok, required this.errors, this.info});

  String get firstError => errors.isEmpty ? '' : errors.first;
  static LinScriptValidation fail(List<String> e) =>
      LinScriptValidation(ok: false, errors: e);
}

class LinSourceValidator {
  LinSourceValidator._();

  /// 体积上限：超过直接拒绝（防止把几 MB 的压缩包/恶意填充塞进 WebView）。
  static const int maxScriptBytes = 4 * 1024 * 1024;

  /// 头部块注释的搜索窗口（上游只读开头，避免误匹配脚本正文里的 @xxx）。
  static const int _headerWindow = 4000;

  /// 字段长度上限（上游 utils.ts:53-59）。
  static const Map<String, int> fieldCaps = <String, int>{
    'name': 24,
    'description': 36,
    'author': 56,
    'homepage': 1024,
    'version': 36,
  };

  /// 截断到上限；超出加 '...'（上游同款语义）。
  static String _clamp(String v, int cap) {
    final s = v.trim();
    if (s.length <= cap) return s;
    return s.substring(0, cap > 3 ? cap - 3 : cap) + '...';
  }

  /// 校验脚本正文。返回 ok=false 时 errors 可直接展示给用户。
  static LinScriptValidation validate(String rawScript) {
    // 去 BOM：部分 Windows 编辑器会写 \uFEFF，上游也做同样处理。
    var script = rawScript;
    if (script.startsWith('\uFEFF')) script = script.substring(1);
    if (script.trim().isEmpty) {
      return LinScriptValidation.fail(const ['脚本内容为空']);
    }
    final bytes = utf8.encode(script);
    if (bytes.length > maxScriptBytes) {
      return LinScriptValidation.fail([
        '脚本过大（${(bytes.length / 1048576).toStringAsFixed(1)}MB，上限 4MB）',
      ]);
    }

    // 规则 1：必须以块注释开头（上游 utils.ts:82）。
    final headTrim = script.replaceFirst(RegExp(r'^\s+'), '');
    if (!headTrim.startsWith('/*')) {
      return LinScriptValidation.fail(const [
        '无效的自定义源文件：必须以 /* 块注释声明元信息开头（@name/@version/@author）',
      ]);
    }
    final headerEnd = headTrim.indexOf('*/');
    if (headerEnd < 0 || headerEnd > _headerWindow) {
      return LinScriptValidation.fail(const [
        '无效的自定义源文件：开头的 /* 块注释未在 4000 字符内闭合',
      ]);
    }
    final header = headTrim.substring(0, headerEnd);

    // 规则 2：解析头部字段。
    String read(String key) {
      final m = RegExp('@' + key + r'\s+([^\r\n*]+)').firstMatch(header);
      return m == null ? '' : m.group(1)!.trim();
    }

    final raw = <String, String>{
      'name': read('name'),
      'description': read('description'),
      'author': read('author'),
      'homepage': read('homepage'),
      'version': read('version'),
    };
    final errors = <String>[];
    if (raw['name']!.isEmpty) {
      errors.add('缺少 @name：脚本必须声明音源名称');
    }
    if (errors.isNotEmpty) return LinScriptValidation.fail(errors);

    final info = LinScriptInfo(
      name: _clamp(raw['name']!, fieldCaps['name']!),
      description: _clamp(raw['description']!, fieldCaps['description']!),
      author: _clamp(raw['author']!, fieldCaps['author']!),
      homepage: _clamp(raw['homepage']!, fieldCaps['homepage']!),
      version: _clamp(raw['version']!, fieldCaps['version']!),
      sizeBytes: bytes.length,
      sha256: sha256.convert(bytes).toString(),
    );
    return LinScriptValidation(ok: true, errors: const [], info: info);
  }

  /// 校验导入链接：仅 HTTPS，且不得指向回环/内网（TRD §22.3）。
  /// 返回 null 表示通过，否则返回面向用户的错误文案。
  static String? validateImportUrl(String input) {
    final s = input.trim();
    if (s.isEmpty) return '请输入音源链接';
    final uri = Uri.tryParse(s);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return '链接格式不正确';
    if (uri.scheme.toLowerCase() != 'https') {
      return '只接受 HTTPS 链接（当前：${uri.scheme}）';
    }
    if (isPrivateHost(uri.host)) {
      return '不允许从内网/本机地址导入（${uri.host}）';
    }
    return null;
  }

  /// 脚本网络目标的放行判定（`LinRuntime._bridgeHttp` 的唯一裁决点）。
  /// 返回 null 表示放行；否则返回拦截原因（用于日志与测试）。
  ///
  /// [hostApiBaseUrl] 是宿主自己的 Rust 服务基址（如 http://127.0.0.1:5xxxx）；
  /// 它虽在回环段，但属应用自身后端、目标不可被脚本控制，必须放行
  /// ——否则 `/lin/crypto`（md5/aes/rsa 签名）会被内网护栏拦死，取链全线失败。
  static String? networkBlockReason(String url, {String hostApiBaseUrl = ''}) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) return 'bad url';
    final hostApi = Uri.tryParse(hostApiBaseUrl);
    final isHostApi = hostApi != null &&
        hostApi.host.isNotEmpty &&
        uri.host == hostApi.host &&
        uri.port == hostApi.port;
    if (isHostApi) return null;
    if (isPrivateHost(uri.host)) return 'private host blocked: ${uri.host}';
    return null;
  }

  /// 回环 / 私有网段 / 链路本地 / .local 判定（脚本网络护栏共用）。
  static bool isPrivateHost(String host) {
    final h = host.toLowerCase().trim();
    if (h.isEmpty) return true;
    if (h == 'localhost' || h.endsWith('.localhost') || h.endsWith('.local')) return true;
    if (h == '::1' || h == '[::1]' || h == '0.0.0.0') return true;
    final parts = h.split('.');
    if (parts.length == 4) {
      final a = int.tryParse(parts[0]);
      final b = int.tryParse(parts[1]);
      if (a == null || b == null) return false;
      if (a == 127 || a == 10) return true;
      if (a == 192 && b == 168) return true;
      if (a == 172 && b >= 16 && b <= 31) return true;
      if (a == 169 && b == 254) return true; // 链路本地（含云元数据 169.254.169.254）
      if (a == 0) return true;
    }
    return false;
  }
}