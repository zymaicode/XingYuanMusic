import '../lin/lin_source_blocklist.dart';

/// [XY] 歌曲×源负反馈 —— **薄委托层**
///
/// 同源同构项目，直接复用 ll music 的 `LinSourceBlocklist`
/// （193 行，经过实战验证：3 次失败 / 7 天 / 成功即清 / 500 条上限）。
class XySourceBlocklist {
  XySourceBlocklist._();
  static final XySourceBlocklist instance = XySourceBlocklist._();

  static const int threshold = LinSourceBlocklist.threshold;
  static const Duration blockTtl = LinSourceBlocklist.blockTtl;
  static const int maxEntries = LinSourceBlocklist.maxEntries;

  Future<void> load() => LinSourceBlocklist.instance.load();

  Future<void> recordFailure(String songId, String source, {DateTime? now}) =>
      LinSourceBlocklist.instance.recordFailure(songId, source, now: now);

  Future<void> recordSuccess(String songId, String source) =>
      LinSourceBlocklist.instance.recordSuccess(songId, source);

  Future<Set<String>> blockedSources(String songId, {DateTime? now}) =>
      LinSourceBlocklist.instance.blockedScripts(songId, now: now);

  Future<int> purgeExpired({DateTime? now}) =>
      LinSourceBlocklist.instance.purgeExpired(now: now);

  Future<void> clear() => LinSourceBlocklist.instance.debugReset();

  /// 当前条目数（调试用）。
  ///
  /// ll music 的 LinSourceBlocklist 没有暴露计数，这里通过 blockedScripts 无法得知总量，
  /// 故返回 -1 表示「不可用」。调用方应改用 blockedSources 查询具体歌曲。
  int get count => -1;
}
