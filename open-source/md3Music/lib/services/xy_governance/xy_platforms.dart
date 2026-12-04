import 'package:flutter/foundation.dart';

/// [XY] 落雪平台常量与工具
///
/// ## 五个平台
///
/// 落雪 musicSdk 支持的平台：
///   kg = 酷狗    kw = 酷我    tx = QQ音乐    wy = 网易云    mg = 咪咕
///
/// 每个源脚本声明自己支持哪些平台（init 返回的 sources 字段）。
/// 不同源支持度差异很大：实测 fish 在 mg 只要 285ms，在 kg 要 21s。
///
/// ## 平台轮换策略
///
/// 一首歌在多个平台都有。取址时按平台依次尝试，任一命中即返回。
/// 顺序由 [order] 决定，可按健康度动态调整。
class XyPlatforms {
  XyPlatforms._();

  static const String kg = 'kg';
  static const String kw = 'kw';
  static const String tx = 'tx';
  static const String wy = 'wy';
  static const String mg = 'mg';

  /// 全部平台（默认尝试顺序）
  static const List<String> all = <String>[kg, kw, tx, wy, mg];

  /// 平台显示名
  static const Map<String, String> displayNames = <String, String>{
    kg: '酷狗',
    kw: '酷我',
    tx: 'QQ音乐',
    wy: '网易云',
    mg: '咪咕',
  };

  static String displayName(String p) => displayNames[p] ?? p;

  /// 校验是否为合法平台
  static bool isValid(String p) => all.contains(p);

  /// 按健康度给某源排出平台优先级。
  ///
  /// [scoreOf] 返回 (source, platform) 的健康分（0.0~1.0）。
  /// 已熔断的平台排到最后（仍保留，避免全部不可用时彻底无解）。
  static List<String> orderByHealth(
    String source,
    double Function(String source, String platform) scoreOf, {
    List<String>? candidates,
  }) {
    final list = List<String>.from(candidates ?? all);
    list.sort((a, b) => scoreOf(source, b).compareTo(scoreOf(a, b)));
    return list;
  }

  /// 从 init 返回的 sources 字段里提取支持的平台。
  static List<String> fromInitSources(Map? sources) {
    if (sources == null) return const <String>[];
    final out = <String>[];
    for (final k in sources.keys) {
      final p = k.toString();
      if (isValid(p)) out.add(p);
    }
    return out;
  }
}
