import '../lin/lin_source_validator.dart';

/// [XY] 源脚本校验 —— **薄委托层**
///
/// 复用 ll music 的 `LinSourceValidator`（196 行）：
/// - 脚本合法性校验（体积/块注释/@name/lx 引用）
/// - 网络目标护栏（回环/私有网段/云元数据/CGNAT/mDNS）
///
/// 我方调用点（xy_source_manager / xy_imported_source_store）保持不变。
class XySourceValidator {
  XySourceValidator._();

  static const int maxScriptBytes = LinSourceValidator.maxScriptBytes;

  /// 校验脚本正文。
  static XyScriptValidation validate(String rawScript) {
    final r = LinSourceValidator.validate(rawScript);
    return XyScriptValidation(ok: r.ok, errors: r.errors, name: r.info?.name);
  }

  /// 网络目标放行判定。返回 null 表示放行。
  static String? networkBlockReason(String url, {String hostApiBaseUrl = ''}) =>
      LinSourceValidator.networkBlockReason(
        url,
        hostApiBaseUrl: hostApiBaseUrl,
      );

  /// 回环 / 私有网段判定。
  static bool isPrivateHost(String host) =>
      LinSourceValidator.isPrivateHost(host);
}

/// 校验结果。
class XyScriptValidation {
  final bool ok;
  final List<String> errors;
  final String? name;

  const XyScriptValidation({required this.ok, required this.errors, this.name});
}
