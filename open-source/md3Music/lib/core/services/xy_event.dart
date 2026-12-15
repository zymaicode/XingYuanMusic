import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// [XY] v0.1.24：结构化事件日志。
///
/// ## 为什么要有它（和 `DiagnosticLogger` 的区别）
///
/// `DiagnosticLogger` 记的是**给人看的文本**：
/// ```
/// [XyUpdate] 段 1 完成，线路=镜像 ghfast.top，23122ms/13064KB
/// ```
/// 人能读，但**算不出来**「这条线路最近 7 天平均速度」。
///
/// 这里记的是**给机器算的 JSONL**：
/// ```
/// {"ts":1733980000123,"evt":"fetch.attempt","song":"7f3a2c91","src":"xinghai",
///  "plat":"kg","q":"320k","ms":1830,"ok":true,"retry":0}
/// ```
/// 一条一行，可以直接 `jq` 聚合。
///
/// ## 与上报的关系
///
/// 写进 `events-<yyyy-MM-dd>.jsonl`，由 `DiagnosticReporter` 攒够 3KB 后 gzip 上报。
/// 本地文件在成功上报后按 offset 清理，不会无限膨胀。
///
/// ## 失败必须静默
///
/// 埋点绝不允许影响主流程：任何 IO 异常都吞掉，只 debugPrint 一行。
class XyEvent {
  XyEvent._();

  static Directory? _dir;
  static IOSink? _sink;
  static String? _sinkDate;
  static bool _ready = false;
  /// 每累计写入这么多字节触发一次上报检查（与 DiagnosticReporter 阈值一致）。
  static const int _checkBytes = 3 * 1024;
  static int _bytesSinceCheck = 0;

  /// 攒够一批时通知上报器（由宿主装配成 `DiagnosticReporter.onEventWritten`）。
  /// 用回调而不是直接依赖 reporter，避免 core 层反向依赖。
  static void Function()? onBatchWritten;

  /// 单行事件的最大长度（防止某个字段塞了大字符串把文件撑爆）。
  static const int maxLineBytes = 4096;

  /// 事件目录：与文本日志同根（`diagnostic_logs/`），便于一起导出。
  static Directory? get dir => _dir;

  static Future<void> init() async {
    if (_ready) return;
    try {
      final base = await getApplicationSupportDirectory();
      final d = Directory('${base.path}/diagnostic_logs');
      if (!d.existsSync()) d.createSync(recursive: true);
      _dir = d;
      _ready = true;
    } catch (e) {
      debugPrint('[XyEvent] 初始化失败（埋点降级为 no-op）: $e');
    }
  }

  // ─────────────────────────────────────────────────────────────
  // [XY] v0.1.49：全量覆盖用的便捷 API
  //
  // ## 为什么要收口
  //
  // 之前 48 个埋点散在 18 个文件里，每个都手写 `XyEvent.log('xxx', {...})`。
  // 要做到「任何操作都能还原」，需要补几百处 —— 手写会有三类问题：
  //   1. 事件名飘（`page.open` / `pageOpen` / `open.page` 混着来，无法聚合）
  //   2. 字段名飘（`ms` / `elapsed` / `cost` 混用）
  //   3. 忘记判空把 null 写进 JSON（变成字符串 "null"，聚合时炸）
  //
  // 下面这几个收口方法固定了命名与字段，调用方只关心业务值。
  // ─────────────────────────────────────────────────────────────

  /// 页面生命周期：进入。
  ///
  /// 覆盖所有模块页 —— 这是「用户去过哪」的唯一来源。
  /// [from] 记来源（tab / push / deep_link），用于还原导航路径。
  static void pageOpen(String page, {String? from, Map<String, Object?> extra = const {}}) {
    log('page.open', {'page': page, if (from != null) 'from': from, ...extra});
  }

  /// 页面生命周期：离开。[ms] 停留时长。
  static void pageClose(String page, {int? ms, Map<String, Object?> extra = const {}}) {
    log('page.close', {'page': page, if (ms != null) 'ms': ms, ...extra});
  }

  /// 用户动作（点击/切换/提交）。
  ///
  /// [target] 是被操作的对象标识（按钮 id / 条目 id），**不要传用户输入原文**
  /// （R-5：搜索词、账号等只能记 hash 或长度）。
  static void action(String name, {String? target, Map<String, Object?> extra = const {}}) {
    log('action', {'act': name, if (target != null) 'target': target, ...extra});
  }

  /// 设置项变更。只用于枚举/数值型设置（音质、线路、开关）。
  static void setting(String key, Object? from, Object? to) {
    log('settings.change', {
      'key': key,
      'from': _safe(from),
      'to': _safe(to),
    });
  }

  /// 异步链路：开始。返回的 Stopwatch 交给 [spanEnd] 收尾。
  static Stopwatch spanStart(String name, {Map<String, Object?> fields = const {}}) {
    log('$name.begin', fields);
    return Stopwatch()..start();
  }

  /// 异步链路：结束。[ok] 为 null 表示成功（只记耗时）。
  static void spanEnd(
    String name,
    Stopwatch sw, {
    bool? ok,
    Map<String, Object?> fields = const {},
    Object? error,
  }) {
    sw.stop();
    log('$name.end', {
      'ms': sw.elapsedMilliseconds,
      if (ok != null) 'ok': ok,
      if (error != null) 'err': _errName(error),
      ...fields,
    });
  }

  /// 失败事件（统一字段名 `err`）。
  static void fail(String name, Object error, {Map<String, Object?> fields = const {}}) {
    log(name, {'ok': false, 'err': _errName(error), ...fields});
  }

  /// 把任意值规整成可安全写进 JSON 的基础类型。
  ///
  /// 枚举取 `name`、Duration 取毫秒、其他对象取 runtimeType —— **绝不 toString**
  /// （避免把用户数据带进日志）。
  static Object? _safe(Object? v) {
    if (v == null) return null;
    if (v is String || v is num || v is bool) return v;
    if (v is Enum) return v.name;
    if (v is Duration) return v.inMilliseconds;
    return v.runtimeType.toString();
  }

  static String _errName(Object error) {
    if (error is String) return error.length > 80 ? error.substring(0, 80) : error;
    return error.runtimeType.toString();
  }

  /// 记一条事件。[name] 用点分层（`fetch.attempt` / `player.play`）。
  ///
  /// 字段值建议只用 String/int/bool/double；嵌套结构会被 jsonEncode 展开，
  /// 但会显著增加行长度，尽量拍平。
  static void log(String name, [Map<String, Object?> fields = const {}]) {
    if (!_ready) return;
    try {
      final now = DateTime.now();
      final day = _dayKey(now);
      final map = <String, Object?>{
        'ts': now.millisecondsSinceEpoch,
        'evt': name,
        ...fields,
      };
      var line = jsonEncode(map);
      if (line.length > maxLineBytes) {
        // 超长就截断字段，只保留事件名与时间，避免单条把文件撑爆
        line = jsonEncode({'ts': map['ts'], 'evt': name, 'truncated': true});
      }
      _writeLine(day, line);
      // 按字节累计到 3KB 就触发检查；不再等 50 条（3KB 阈值下会严重滞后）。
      _bytesSinceCheck += utf8.encode(line).length + 1;
      if (_bytesSinceCheck >= _checkBytes) {
        _bytesSinceCheck = 0;
        onBatchWritten?.call();
      }
    } catch (e) {
      debugPrint('[XyEvent] 写入失败: $e');
    }
  }

  static void _writeLine(String day, String line) {
    // 跨天要换文件（sink 绑定了具体文件）
    if (_sink == null || _sinkDate != day) {
      _closeSink();
      final file = File('${_dir!.path}/events-$day.jsonl');
      _sink = file.openWrite(mode: FileMode.append);
      _sinkDate = day;
    }
    _sink!.writeln(line);
  }

  static void _closeSink() {
    try {
      _sink?.flush();
      _sink?.close();
    } catch (_) {}
    _sink = null;
    _sinkDate = null;
  }

  /// App 进后台/退出前调用，保证最后几条落盘。
  static Future<void> flush() async {
    try {
      await _sink?.flush();
    } catch (_) {}
  }

  static String _dayKey(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  /// 列出所有待上报的事件文件（按日期升序）。
  static List<File> listFiles() {
    final d = _dir;
    if (d == null || !d.existsSync()) return const [];
    final files = d
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('/events-') || f.path.contains('\\events-'))
        .where((f) => f.path.endsWith('.jsonl'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    return files;
  }
}
