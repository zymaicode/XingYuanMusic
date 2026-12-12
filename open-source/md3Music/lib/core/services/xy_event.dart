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
/// 写进 `events-<yyyy-MM-dd>.jsonl`，由 `DiagnosticReporter` 攒够 64KB 后 gzip 上报。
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
  static int _sinceCheck = 0;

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
      // 每 50 条检查一次是否攒够 64KB —— 不能每条都跑（IO + 长度查询太贵）
      if (++_sinceCheck >= 50) {
        _sinceCheck = 0;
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
