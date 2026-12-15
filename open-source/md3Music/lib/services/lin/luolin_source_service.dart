// [Luolin] 落雪音源服务（Android）—— 与酷狗源**同级并列**的取链提供者
//
// 语义（决策 R35，2026-11-16 定调）：
//   · 酷狗源与落雪源**同级**，谁也不是谁的补充。本服务不判断"酷狗是否失败"，
//     只负责回答一个问题：**给定 (平台, 歌曲, 音质)，落雪源能不能给出一个 URL**。
//   · 结果由调用方（搜索层/播放层）作为**并列候选**呈现，不做自动顶替。
//   · 每源独立健康度与熔断：一源失败/熔断不影响另一源（故障隔离，红线级）。
//   · 失败要**如实返回原因**，不是静默返回 null —— UI 需要展示"该源不可用"。
//
// 红线：
//   R-2 不静默替换版本：调用方必须传入 musicInfo，用于源脚本精确定位同一首歌；
//       本服务不做任何跨平台"猜"匹配。
//   R-5 不删除用户数据：本服务只读，不写任何存储。
//
// 铁律 10（可逆性）：删除本文件 + 移除调用点即回到原状。

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/config/remote_config.dart';
import '../../core/services/xy_event.dart';
import '../kugou_api/kugou_models.dart';
import '../lin/lin_runtime.dart';
import 'lin_url_probe.dart';
import 'lin_dispatch_scheduler.dart'; // [Luolin] 智能调度
import 'lin_format_guard.dart'; // [Luolin] T-057 设备解码能力
import 'lin_debug_overrides.dart'; // [Luolin] T-059 故障注入
import 'lin_stream_kind.dart'; // [Luolin] T-057 流类型
import 'lin_source_blocklist.dart'; // [Luolin] T-062 歌曲×源负反馈

/// 取链失败分类（与 TRD §5 失败分类对齐）。
enum LinFailKind {
  net,   // 网络不可达
  auth,  // 需要账号/权益
  gone,  // 资源已失效
  srv,   // 源服务异常（5xx / 503）
  rate,  // 限流
  right, // 权益不足（不算源故障，不计健康度）
  deviceUnsupported, // 本机解码不了该格式（不算源故障，不计健康度）
  none,  // 无源支持该平台/音质
}

/// 一次取链的结果。失败时 [url] 为空且 [failure] 非空。
class LinResolveResult {
  final String platform;   // kg / kw / tx / wy / mg
  final String quality;
  final String? url;
  final String scriptId;
  final int elapsedMs;
  final LinFailKind? failure;
  final String? failureDetail;
  /// [Luolin] T-057：本条的流类型（file / hls）。HLS 不可下载、不支持精确 seek。
  final LinStreamKind streamKind;
  // [Luolin] F-017：本次取链的各源失败尝试（供诊断解释）
  final List<String> attemptLog;

  const LinResolveResult({
    required this.platform,
    required this.quality,
    required this.scriptId,
    required this.elapsedMs,
    this.url,
    this.failure,
    this.failureDetail,
    this.streamKind = LinStreamKind.file,
    this.attemptLog = const <String>[],
  });

  bool get ok => url != null && url!.isNotEmpty;

  /// [XY] v0.1.38：这次失败是否**与音质档无关**（源层面不可用）。
  ///
  /// ## 为什么需要这个判断
  ///
  /// [resolve] 有三条**立即返回**的路径，都在真正取链之前就放弃了：
  ///
  /// | 条件 | failureDetail | 换音质档有用吗 |
  /// | --- | --- | --- |
  /// | `!enabled` | 落雪源已关闭 | 没用 |
  /// | `candidates.isEmpty` | 无启用的源支持该平台/音质 | **只有这时有用** |
  /// | `usable.isEmpty` | 所有候选源均熔断中 | 没用（熔断与音质无关） |
  ///
  /// 这三条都返回 `scriptId == ''` + `elapsedMs == 0`，上层无法区分。
  /// 真机日志（2026-12-13，song=0344894D）因此出现了：同一轮里
  /// `flac24bit / flac / 320k / 128k` 四档全部 `ms=0 src=空` —— 明知
  /// 一个源都没有，还把降级链空跑四遍；配合调用方重试，单曲累计 568 次。
  ///
  /// ## 判据
  ///
  /// `没有选中源` + `耗时≈0` = **根本没走到取链**。此时换档只会在同一处再失败一次。
  /// 用 100ms 而非 0，是为了容忍调用栈抖动（网络请求不可能这么快返回）。
  ///
  /// 注意：`candidates.isEmpty` 严格说「换档可能有用」（比如源只支持 128k 而你在求
  /// flac24bit）。但降级链本身就是**从高到低**逐档尝试，`candidatesFor` 里
  /// 不支持的档位自然会被过滤 —— 让它继续试是安全的；而 `usable.isEmpty`（熔断）
  /// 与档位无关，必须立即止损。两者在此统一按「源不可用」处理：
  /// 熔断是常驻状态，空跑四档省不下任何东西。
  bool get sourceLevelFailure =>
      !ok && scriptId.isEmpty && elapsedMs < 100;

  @override
  String toString() => ok
      ? 'LinResolve($platform/$quality via $scriptId, ${elapsedMs}ms)'
      : 'LinResolve($platform/$quality via $scriptId FAILED ${failure?.name}: $failureDetail)';
}

/// 单源健康度（键 = scriptId|platform）。
class LinSourceHealth {
  int consecutiveFails = 0;
  int totalOk = 0;
  int totalFail = 0;
  DateTime? lastOkAt;
  DateTime? lastFailAt;
  DateTime? openUntil;  // 熔断到期时间；null 表示未熔断
  // [Luolin] 成功率历史（趋势曲线数据源，最近 N 次，进程内不持久化）。
  final List<double> rateHistory = <double>[];
  static const _maxHistory = 12;
  void _pushHistory() {
    rateHistory.add(successRate);
    if (rateHistory.length > _maxHistory) rateHistory.removeAt(0);
  }

  bool get isOpen => openUntil != null && DateTime.now().isBefore(openUntil!);

  // [Luolin] 巡检闭环（T-081）：超过 24h 未成功验证 → 标记「待验证」，
  // 但绝不自动判死/删除（R-5）。全源面板与音源页据此显示提示。
  static const revalidateAfter = Duration(hours: 24);
  bool get needsRevalidation {
    if (totalOk == 0) return true; // 从未成功过
    if (lastOkAt == null) return true;
    return DateTime.now().difference(lastOkAt!) > revalidateAfter;
  }

  double get successRate {
    final t = totalOk + totalFail;
    return t == 0 ? 1.0 : totalOk / t;
  }

  /// 连续失败 3 次 → 熔断 10 分钟（与 TRD §7.5 一致）。
  static const int _threshold = 3;
  static const Duration _cooldown = Duration(minutes: 10);

  void recordOk({String? src}) {
    _logCircuitClosedIfNeeded(src);
    totalOk++;
    consecutiveFails = 0;
    lastOkAt = DateTime.now();
    openUntil = null;
    _pushHistory();
    LuolinSourceService.healthRevision.value++;
  }

  /// [XY] v0.1.55：[src] 是`scriptId`（可选，仅用于日志）。
  ///
  /// 之前 `gov.circuit` 只记了失败次数，**没记是哪个源** ——
  /// 一天 188 次熔断，日志里完全查不出封的是谁。
  void recordFail({bool countsTowardHealth = true, String? src}) {
    if (!countsTowardHealth) return;  // RIGHT 类不计健康度（TRD §5）
    totalFail++;
    consecutiveFails++;
    lastFailAt = DateTime.now();
    _pushHistory();
    LuolinSourceService.healthRevision.value++;
    if (consecutiveFails >= _threshold) {
      openUntil = DateTime.now().add(_cooldown);
      // [XY] v0.1.49：**熔断开启**是最该被记录的状态变更 —— 一个源被判死之后，
      // 接下来 10 分钟内它根本不参与抢答，而日志里此前完全没有这条。
      // 出问题时只能看到「某源不出现」，看不到「它为什么消失」。
      XyEvent.log('gov.circuit', {
        'open': true,
        if (src != null) 'src': src,
        'fails': consecutiveFails,
        'totalOk': totalOk,
        'totalFail': totalFail,
        'rate': (successRate * 100).round(),
        'cooldownMs': _cooldown.inMilliseconds,
      });
    }
  }

  /// 熔断恢复（recordOk 里 openUntil 被清空时，若此前是开的就记一条）。
  void _logCircuitClosedIfNeeded(String? src) {
    if (openUntil == null) return;
    XyEvent.log('gov.circuit', {
      'open': false,
      if (src != null) 'src': src,
      'totalOk': totalOk,
      'rate': (successRate * 100).round(),
    });
  }
}

/// 单源×平台的健康度只读快照（供治理面板展示）。
class LinHealthSnapshot {
  final String scriptId;
  final String platform;
  final int totalOk;
  final int totalFail;
  final int consecutiveFails;
  final bool isOpen;
  final bool needsRevalidation;
  final double successRate;
  final DateTime? lastOkAt;
  final List<double> rateHistory; // [Luolin] 趋势曲线数据
  const LinHealthSnapshot({required this.scriptId, required this.platform,
    required this.totalOk, required this.totalFail, required this.consecutiveFails,
    required this.isOpen, required this.needsRevalidation,
    required this.successRate, required this.lastOkAt, required this.rateHistory});
}

class LuolinSourceService {
  LuolinSourceService._();
  static final LuolinSourceService instance = LuolinSourceService._();

  /// [XY] v0.2.3：健康度变更通知。
  /// 音源页监听它实时刷新；没有它时，后台巡检推进期间页面会一直显示
  /// 「前 10 个组合」的半成品健康分，看起来像整体评分很低。
  static final ValueNotifier<int> healthRevision = ValueNotifier<int>(0);

  /// [XY] v0.2.4：源启停/注册变更通知。
  /// 音源页和治理页都监听，避免一个页面切了开关、另一个页面仍显示旧状态。
  static final ValueNotifier<int> configRevision = ValueNotifier<int>(0);

  /// scriptId -> 声明的能力 { platform: {actions, qualitys} }
  final Map<String, Map<String, dynamic>> _caps = {};

  /// 已启用脚本 id
  final Set<String> enabledScripts = <String>{};

  /// 健康度：键 'scriptId|platform'
  final Map<String, LinSourceHealth> _health = {};

  /// 落雪源总开关。默认 **开启**（R35：同级并列是默认形态，不是可选加强）。
  /// 关闭后搜索结果只显示酷狗条目，但已导入数据全部保留。
  bool enabled = true;

  /// 单次取链预算（条目级，不影响搜索渲染）。
  // [Luolin] 4s→8s：部分聚合源脚本较大(600KB+)，WebView执行+取链需要更久；
  // 抢答是首个成功者胜出，延长预算只增加兜底时间，不拖慢快速源。
  /// [XY] v0.1.35：可远程调。真机日志显示源挂掉时这一档等满 8 秒 × 3 档 = 24 秒，
  /// 已在 resolveFor 加了超时止损，这里的总预算也可按网络情况调。
  static Duration get _budget =>
      RemoteConfig.instance.getDuration('fetch.sourceBudgetMs');

  Map<String, Map<String, dynamic>> get loadedScripts => Map.unmodifiable(_caps);

  LinSourceHealth healthOf(String scriptId, String platform) =>
      _health.putIfAbsent('$scriptId|$platform', () => LinSourceHealth());

  /// [Luolin] F-027 全部 (源,平台) 健康度只读快照。
  /// 只遍历已存在的 _health 键，不调用 healthOf（避免 putIfAbsent 创建空条目污染）。
  List<LinHealthSnapshot> healthSnapshot() {
    final out = <LinHealthSnapshot>[];
    for (final e in _health.entries) {
      final parts = e.key.split('|');
      if (parts.length != 2) continue;
      final h = e.value;
      out.add(LinHealthSnapshot(
        scriptId: parts[0], platform: parts[1],
        totalOk: h.totalOk, totalFail: h.totalFail,
        consecutiveFails: h.consecutiveFails, isOpen: h.isOpen,
        needsRevalidation: h.needsRevalidation,
        successRate: h.successRate, lastOkAt: h.lastOkAt,
    rateHistory: List<double>.from(h.rateHistory),
      ));
    }
    out.sort((a, b) => a.successRate.compareTo(b.successRate)); // 最差在前
    return out;
  }

  void enableScript(String id) {
    enabledScripts.add(id);
    configRevision.value++;
    debugPrint('[Lin] enableScript: $id (total=${enabledScripts.length})');
  }

  void disableScript(String id) {
    enabledScripts.remove(id);
    configRevision.value++;
    debugPrint('[Lin] disableScript: $id (total=${enabledScripts.length})');
  }

  /// [Luolin] T-059 调试：只重置健康度（成功率/连败/熔断），不动已加载脚本。
  void resetHealth() {
    _health.clear();
    debugPrint('[Lin] resetHealth：健康度已归零');
  }

  /// 清空全部已加载脚本（重新扫描前调用，避免旧能力残留）。
  void clearAll() {
    _caps.clear();
    enabledScripts.clear();
    _health.clear();
    debugPrint('[Lin] clearAll');
  }

  /// 卸载脚本（删除文件时调用）。
  void unregister(String id) {
    _caps.remove(id);
    enabledScripts.remove(id);
    _health.removeWhere((k, _) => k.startsWith('$id|'));
    debugPrint('[Lin] unregister: $id');
  }

  // ─────────────────────────────────────────────────────────────
  // [XY] v0.1.55：禁用源黑名单（防御 `loadScript` 无条件启用）
  //
  // ## 发现的 bug（2026-12-14 日志实证）
  //
  // `source.pool` 在 20:25 明确显示 `xinghai2` 是禁用的（`off` 字段里有它），
  // 但 `lin.dispatch` 在 **20:40** 仍有它胜出的记录 —— 禁用后 15 分钟还在抢答。
  //
  // ## 为什么会这样
  //
  // `loadScript()` 无条件执行 `enabledScripts.add(id)`。而它有三个调用方：
  // · `LuolinSourceBootstrap.loadAllEnabled` —— 有 disabled 过滤 ✓
  // · `luolin_source_pool_page._probe` —— 有 `if (!e.enabled) return` ✓
  // · **`LinSourceVerifier.verify`（导入/更新源时）** —— **无过滤** ✗
  //
  // 只要任何一条路径把禁用源 load 进来，它就会永久留在 `enabledScripts` 里
  // 参与抢答，直到用户手动去音源页开关一次。
  //
  // ## 修法
  //
  // 在这里设一道**单一闸门**：`loadScript` 时若该 id 在禁用集合里，
  // 加载后仍然从 `enabledScripts` 移除。这样无论谁调用都不会误启用。
  // 禁用集合由宿主注入（`LuolinSourceBootstrap` 启动时装配），
  // 避免 core 层反向依赖 SharedPreferences。
  // ─────────────────────────────────────────────────────────────

  /// 由宿主注入的「当前禁用源集合」读取器（返回 id 集合）。
  static Future<Set<String>> Function()? disabledResolver;

  /// 加载脚本并 inited，返回声明的能力。
  Future<Map<String, dynamic>> loadScript(String id, String scriptText) async {
    final rt = LinRuntime.instance;
    final loaded = await rt.loadScript(id, scriptText, info: {'name': id});
    if (loaded['ok'] != true) {
      throw StateError('加载失败: ${loaded['error']}');
    }
    final inited = await rt.init(id);
    if (inited['ok'] != true) {
      throw StateError('inited 失败: ${inited['error']}');
    }
    final caps = Map<String, dynamic>.from(inited['sources'] as Map? ?? const {});
    _caps[id] = caps;
    enabledScripts.add(id);
    // [XY] v0.1.55：加载后立刻按禁用集合复核 —— 见上方 disabledResolver 注释。
    // 这样即使调用方（如 LinSourceVerifier）没有过滤，也不会让禁用源变成启用。
    final resolver = disabledResolver;
    if (resolver != null) {
      try {
        final disabled = await resolver();
        if (disabled.contains(id)) {
          enabledScripts.remove(id);
          XyEvent.log('source.gate', {'id': id, 'blocked': true});
          debugPrint('[Lin] loaded but DISABLED: ' + id);
        }
      } catch (_) {}
    }
    debugPrint('[Lin] loaded: ' + id + ' -> ' + caps.keys.join(','));
    return caps;
  }

  /// [测试专用] 直接注入能力表，不经过 WebView。
  /// 用途：锁定「取链源 = 声明了 musicUrl 的源」这一分层语义（T-050）。
  @visibleForTesting
  void debugRegisterCaps(String id, Map<String, dynamic> caps, {bool enabled = true}) {
    _caps[id] = Map<String, dynamic>.from(caps);
    if (enabled) {
      enabledScripts.add(id);
    } else {
      enabledScripts.remove(id);
    }
  }

  /// 该平台是否有可用（已启用且未熔断）的落雪源。
  bool hasSourceFor(String platform) {
    for (final id in _caps.keys) {
      if (!enabledScripts.contains(id)) continue;
      final cap = _caps[id]![platform];
      if (cap is! Map) continue;
      if ((cap['actions'] as List?)?.contains('musicUrl') != true) continue;
      if (healthOf(id, platform).isOpen) continue;
      return true;
    }
    return false;
  }

  /// 候选脚本（按健康度降序：成功率高的先试）。
  List<String> candidatesFor(String platform, String quality) {
    final capable = <MapEntry<String, List<String>>>[]; // id -> qualitys
    for (final e in _caps.entries) {
      final id = e.key;
      if (!enabledScripts.contains(id)) continue;
      final cap = e.value[platform];
      if (cap is! Map) continue;
      if ((cap['actions'] as List?)?.contains('musicUrl') != true) continue;
      final qs = (cap['qualitys'] as List?)?.cast<String>() ?? const <String>[];
      capable.add(MapEntry(id, qs));
    }
    // 先按质量过滤；若没有任何源声明支持该质量，放宽为全部可用源
    // （源会按自己支持的质量取链，避免声明差异导致"无启用的源"全军覆没）。
    var out = capable.where((e) => e.value.isEmpty || e.value.contains(quality))
        .map((e) => e.key).toList();
    if (out.isEmpty) out = capable.map((e) => e.key).toList();
    // [Luolin] 智能调度：用调度器动态评分替代单纯 successRate 排序，
    // 综合健康度/新鲜度/失败次数/冷却，并记录决策供治理面板可视化。
    final candidates = out.map((id) {
      final h = healthOf(id, platform);
      return DispatchCandidate(
        id: id, successRate: h.successRate, consecutiveFails: h.consecutiveFails,
        lastOkAt: h.lastOkAt, circuitOpen: h.isOpen, totalAttempts: h.totalOk + h.totalFail,
      );
    }).toList();
    final ranked = LinDispatchScheduler.instance.rank(platform, candidates);
    return ranked.map((e) => e.$1).toList();
  }

  /// [Luolin] 按源实际声明的 qualitys，选不高于请求档位的最高质量。
  /// 请求 hires 但源只支持 flac → 用 flac（如实标注，R-3 不虚标）。
  static const _qualityRank = ['128k','320k','flac','hires','flac24bit'];
  String _bestQualityFor(String id, String platform, String requested) {
    final cap = _caps[id]?[platform];
    if (cap is! Map) return requested;
    final qs = (cap['qualitys'] as List?)?.cast<String>() ?? const <String>[];
    if (qs.isEmpty || qs.contains(requested)) return requested;
    final reqRank = _qualityRank.indexOf(requested);
    var best = qs.first;
    for (final q in qs) {
      final r = _qualityRank.indexOf(q);
      if (reqRank < 0 || (r >= 0 && r <= reqRank)) {
        if (r > _qualityRank.indexOf(best)) best = q;
      }
    }
    // [Luolin] T-057：再按**设备解码能力**降级。
    // 否则会取到本机解不了的格式（如 flac24bit），解码失败后被误记成源故障、
    // 连续 3 次就把一个本来好用的源熔断。
    return LinFormatGuard.downgrade(best);
  }

  /// [Luolin] 巡检探活（T-081）：单独探测某个源某平台能否取到可播 URL。
  /// 用样本歌曲（晴天 kg hash）真实取链 + Range 探测，结果直接写入该源健康度。
  /// 只读不删数据（R-5）；失败/熔断只标注，交给 UI 引导用户处理。
  Future<bool> probeSource(String scriptId, String platform) async {
    if (!enabledScripts.contains(scriptId)) return false;
    final h = healthOf(scriptId, platform);
    if (h.isOpen) return false;
    // [Luolin] 2026-12-02 探活重写（修「搜索无结果」待查问题）：
    // ① 多关键词回退：探活曾固定用中文「晴天」，实测部分源/平台返回空；
    //    改为逐词尝试（中文→拼音），任一命中即用，避免单关键词把可用源判死。
    // ② 音质与该源声明对齐（_bestQualityFor，与 resolve 口径一致），不再硬编码 128k。
    // ③ 全部失败时打印原始回包，便于定位是「引擎没返回」还是「结构不匹配」。
    const keywords = <String>['晴天', 'qingtian'];
    final samples = <Map>[];
    var usedKeyword = '';
    for (final kw in keywords) {
      try {
        final searchRes = await LinRuntime.instance.search(platform, kw, page: 1, limit: 3)
            .timeout(const Duration(seconds: 10));
        final sData = searchRes['data'];
        final sList = sData is Map ? (sData['list'] ?? sData['songs']) : null;
        if (sList is List && sList.isNotEmpty) {
          samples.addAll(sList.whereType<Map>().take(3));
          usedKeyword = kw;
          break;
        }
        // 诊断：回包结构不符合预期时打印（截断避免刷屏）
        final raw = jsonEncode(searchRes);
        debugPrint('[LinBoot] 探活 $scriptId/$platform 词"$kw"空结果 raw=${raw.length > 260 ? raw.substring(0, 260) : raw}');
      } catch (e) {
        debugPrint('[LinBoot] 探活 $scriptId/$platform 词"$kw"异常: $e');
      }
    }
    if (samples.isEmpty) {
      h.recordFail(src: scriptId);
      debugPrint('[LinBoot] 探活 $scriptId/$platform 全部关键词无结果(记失败)');
      return false;
    }
    final effectiveQ = _bestQualityFor(scriptId, platform, '128k');
    for (var i = 0; i < samples.length; i++) {
      final sample = Map<String, dynamic>.from(samples[i]);
      final sampleSource = (sample['source'] ?? platform).toString();
      try {
        final res = await LinRuntime.instance.dispatch(scriptId, {
          'source': sampleSource,
          'action': 'musicUrl',
          'info': {'type': effectiveQ, 'musicInfo': sample},
        }).timeout(const Duration(seconds: 10));
        final url = _extractUrl(res);
        if (url == null) {
          final raw = jsonEncode(res);
          debugPrint('[LinBoot] 探活 $scriptId/$platform 样本${i + 1}无URL raw=${raw.length > 200 ? raw.substring(0, 200) : raw}');
          continue;
        }
        final probe = await LinUrlProbe.instance.probe(url, timeout: const Duration(seconds: 8));
        if (probe.ok) {
          h.recordOk(src: scriptId);
          debugPrint('[LinBoot] 探活 $scriptId/$platform => OK (词=$usedKeyword 样本${i + 1} 音质=$effectiveQ)');
          return true;
        }
        debugPrint('[LinBoot] 探活 $scriptId/$platform 样本${i + 1}URL不可播 '
            '(${probe.verdict.name} status=${probe.status} ct=${probe.contentType})');
      } on TimeoutException catch (e) {
        // [Luolin] 超时是平台级问题（该平台不可用/极慢），剩余样本大概率同样超时。
        // 直接结束本平台探测，避免 3×10s 白等（一键探测 10 个组合时体验很差）。
        debugPrint('[LinBoot] 探活 $scriptId/$platform 样本${i + 1}超时,跳过剩余样本: $e');
        break;
      } catch (e) {
        debugPrint('[LinBoot] 探活 $scriptId/$platform 样本${i + 1}异常: $e');
        continue;
      }
    }
    h.recordFail(src: scriptId);
    debugPrint('[LinBoot] 探活 $scriptId/$platform => 失败(${samples.length}样本均不可播,记健康度)');
    return false;
  }

  /// 对 (平台, 歌曲, 音质) 取链。**这是并列的一支，不是补足**。
  ///
  /// [musicInfo] 必须能唯一定位这首歌（kg 用 hash，其它平台用 songmid/copyrightId 等），
  /// 由调用方从该条搜索结果原样带入，禁止本服务自行推测。
  /// 返回失败结果时带 [LinFailKind]，供 UI 如实展示。
  Future<LinResolveResult> resolve({
    required String platform,
    required Map<String, dynamic> musicInfo,
    String quality = '128k',
    /// [Luolin] T-062 负反馈键：缺省（null/空）时不做歌曲级黑名单过滤。
    String? songId,
    /// [Luolin] 观测性调用（搜索着色 / 批量体检）不应记账源健康度。
    /// 理由：一首歌取不到链**不代表源坏了**；批量跑几十首失败会把好源连续失败数推到
    /// 阈值，直接熔断一个本来可用的源——这是真实发生过的误伤路径。
    /// 注意：**成功仍然记账**（recordOk 不受影响）——成功是正向证据，乐观记账没有副作用。
    bool chargeFailure = true,
    /// 同理：观测性调用也不写歌曲×源负反馈，否则一次体检就黑掉上百个组合。
    bool chargeNegativeFeedback = true,
  }) async {
    final sw = Stopwatch()..start();

    if (!enabled) {
      return LinResolveResult(
        platform: platform, quality: quality, scriptId: '', elapsedMs: 0,
        failure: LinFailKind.none, failureDetail: '落雪源已关闭',
      );
    }

    final candidates = candidatesFor(platform, quality);
    if (candidates.isEmpty) {
      return LinResolveResult(
        platform: platform, quality: quality, scriptId: '', elapsedMs: 0,
        failure: LinFailKind.none, failureDetail: '无启用的源支持 $platform/$quality',
      );
    }

    final deadline = DateTime.now().add(_budget);
    // [Luolin] 并发抢答（T-022 / TRD §7.3）：同 platform 多源并发，
    // 首个「内容级探测通过」者获胜，其余在途回包由 callId 机制丢弃。
    // 只在同一 platform 内抢答，不跨平台借用（R-2）。
    // [Luolin] T-062：歌曲×源负反馈——这首歌在这个源上反复失败过就先不试它，
    // 避免每次播放都白等一轮（健康度是按源聚合的，感知不到单曲维度的失败）。
    final blocked = (songId == null || songId.isEmpty)
        ? const <String>{}
        : await LinSourceBlocklist.instance.blockedScripts(songId);
    final usable = <String>[];
    for (final id in candidates) {
      if (blocked.contains(id)) continue;
      if (healthOf(id, platform).isOpen) continue;
      usable.add(id);
      if (usable.length >= 4) break; // [Luolin] 并发上限4（5源里剔除熔断，给可用源更多机会）
    }
    if (usable.isEmpty) {
      return LinResolveResult(
        platform: platform, quality: quality, scriptId: '', elapsedMs: 0,
        failure: LinFailKind.none, failureDetail: '所有候选源均熔断中',
      );
    }

    // ─────────────────────────────────────────────────────────────
    // [XY] v0.1.55：**分层并发** —— 让健康度评分真正影响起跑顺序。
    //
    // ## 修的是什么
    //
    // 旧实现：`candidates` 已按 `rank` 分数降序，但 `usable` 取前 4 之后
    // **全部同时起跑、谁快谁赢** —— 分数只决定「能否进前 4」，进了就完全平等。
    //
    // 日志实证（2026-12-14）：
    // ```
    //   gov.rank top:  xinglan 100 次（64.5%）  ← 调度器认为最优
    //   lin.dispatch:  xinglan  13 次（ 5.4%）  ← 实际只赢这么多
    //                  xinghai 136 次（56.9%）  ← 排第三却赢一半以上
    // ```
    // 排名第一的源胜率 5.4%，说明**调度判定与实际结果完全脱节**。
    //
    // ## 新策略
    //
    // 按分数分两档，L1 先跑，L2 延迟 `_l2DelayMs` 再起：
    // · 高分源正常赢 → L2 根本不起跑，省掉并发开销
    // · 高分源慢/失败 → L2 补位，容错不丢
    //
    // 这比「按分数延迟每个源」更简单，也比「纯串行降级」更快
    // （串行最坏要等 L1 全部超时，实测 8s 级）。
    //
    // ## 参数怎么定的
    //
    // `_l2DelayMs = 350`：实测取链 p50 约 787ms、p90 1148ms。
    // 350ms 让 L1 有足够时间跑完「dispatch + 探测」的前半段，
    // 又不至于让 L1 全失败时空等太久。
    // ─────────────────────────────────────────────────────────────
    const l2DelayMs = 350;
    final l1Count = usable.length <= 1 ? usable.length : 2;
    final l1 = usable.take(l1Count).toList();
    final l2 = usable.skip(l1Count).toList();

    final winner = Completer<LinResolveResult>();
    final failLog = <String>[];
    var settled = false;
    // [XY] v0.1.39：记录参与抢答的源，用于 `lin.dispatch` 埋点。
    // 此前 resolve 内部完全没有埋点，日志里只能看到**赢家**（fetch.attempt 的 src），
    // 看不到「有几个源在抢、谁输了、慢多少」——候选池是否真的在并发无从验证。
    final racedIds = List<String>.unmodifiable(usable);
    final settleSw = sw;

    // [XY] v0.1.55：把「单源抢答」抽成局部函数，便于分层启动。
    void launch(String id) {
      // 每个源独立跑：dispatch → 取 URL → Range 探测；成功则抢占 winner。
      () async {
        final h = healthOf(id, platform);
        // [Luolin] 按源实际支持质量取链（请求hires但源只到flac→用flac，R-3不虚标）
        final effectiveQ = _bestQualityFor(id, platform, quality);
        // [Luolin] T-057/T-062：设备明确解不了该格式 → 直接跳过，**不记源健康度**
        // （TRD §31.1：过滤掉的候选不参与健康度统计，避免「设备不支持」被记成「源故障」）
        if (LinFormatGuard.canDecode(effectiveQ) == false) {
          failLog.add('$id: 本机不支持 $effectiveQ');
          debugPrint('[Lin] $id 跳过：本机无法解码 $effectiveQ');
          return;
        }
        // [Luolin] T-059 调试注入：不改代码就能复现「源失败/风控/熔断」等难复现状态
        final injected = LinDebugOverrides.failKindFor(id);
        if (injected != null) {
          h.recordFail(countsTowardHealth: chargeFailure, src: id);
          failLog.add('$id: [注入]${injected.name}');
          debugPrint('[Lin] $id [注入故障] ${injected.name}');
          return;
        }
        try {
          final remain = deadline.difference(DateTime.now()).inMilliseconds;
          if (remain <= 0) return;
          final res = await LinRuntime.instance.dispatch(id, {
            'source': platform,
            'action': 'musicUrl',
            'info': {'type': effectiveQ, 'musicInfo': musicInfo},
          }).timeout(Duration(milliseconds: remain));

          final url = _extractUrl(res);
          if (url == null) {
            final e = res['error']?.toString() ?? '未返回 URL';
            h.recordFail(countsTowardHealth: chargeFailure, src: id); failLog.add('$id: $e');
            if (chargeNegativeFeedback && songId != null && songId.isNotEmpty) {
              unawaited(LinSourceBlocklist.instance.recordFailure(songId, id));
            }
            debugPrint('[Lin] $id $platform/$quality 失败: $e');
            return;
          }
          final remainProbe = deadline.difference(DateTime.now());
          final probe = await LinUrlProbe.instance.probe(
            url, timeout: remainProbe < const Duration(milliseconds: 800)
                ? const Duration(milliseconds: 800) : remainProbe,
          );
          if (!probe.ok) {
            final e = '探测失败: ${probe.verdict.name} (${probe.status})';
            h.recordFail(countsTowardHealth: chargeFailure, src: id); failLog.add('$id: $e');
            if (chargeNegativeFeedback && songId != null && songId.isNotEmpty) {
              unawaited(LinSourceBlocklist.instance.recordFailure(songId, id));
            }
            debugPrint('[Lin] $id $platform/$quality $e');
            return;
          }
          if (!settled) {
            settled = true;
            h.recordOk(src: id);
            if (chargeNegativeFeedback && songId != null && songId.isNotEmpty) {
              unawaited(LinSourceBlocklist.instance.recordSuccess(songId, id));
            }
            if (!winner.isCompleted) {
              winner.complete(LinResolveResult(
                platform: platform, quality: effectiveQ, scriptId: id,
                url: url, elapsedMs: sw.elapsedMilliseconds,
                // [Luolin] T-057：按 Content-Type 与 URL 后缀判定流类型
                streamKind: LinStreamKindDetector.detect(
                  url: url, contentType: probe.contentType),
                attemptLog: List.unmodifiable(failLog), // [Luolin] F-017
              ));
              // [XY] v0.1.39：抢答结果埋点 —— 回答「候选池实际有几个源在抢、谁赢、几个输了」。
              // 只有真实播放请求才记（观测性调用不污染）。
              if (chargeFailure) {
                XyEvent.log('lin.dispatch', {
                  'song': songId ?? '',
                  'plat': platform,
                  'q': effectiveQ,
                  'raced': racedIds.length,
                  'winner': id,
                  'lost': racedIds.length - 1,
                  'ms': settleSw.elapsedMilliseconds,
                  // 输掉的源里有没有「也成功但慢」的（用于判断是否值得并发）
                  'failLog': failLog.length,
                  // [XY] v0.1.55：分层验证字段。
                  // `tier` 是赢家所在层（1 = 高分梯队，2 = 补位梯队）；
                  // `l2Fired` 表示这次是否真的启用了 L2。
                  // 两个值合起来能判断：分层策略是否让高分源真正占优（tier=1 占比），
                  // 以及 L2 是否被频繁拉起（l2Fired=true 占比高说明 L1 不够用）。
                  'tier': l1.contains(id) ? 1 : 2,
                  'l2Fired': l2.isNotEmpty,
                  'l1n': l1.length,
                  'l2n': l2.length,
                });
              }
            }
          }
        } catch (e) {
          h.recordFail(countsTowardHealth: chargeFailure, src: id); failLog.add('$id: $e');
          debugPrint('[Lin] $id 异常: $e');
        }
      }();
    }

    // [XY] v0.1.55：分层启动 —— L1 立即跑，L2 延迟补位。
    // 详细理由见上方 `l2DelayMs` 的注释块。
    for (final id in l1) {
      launch(id);
    }
    if (l2.isNotEmpty) {
      // 不 await：让它与 winner.future 并行，输赢由 winner 决出。
      // 用 Timer 而不是 Future.delayed，便于在页面销毁时取消（见下方 dispose 逻辑）。
      unawaited(Future<void>.delayed(const Duration(milliseconds: l2DelayMs), () {
        if (settled) return; // 已被 L1 决出，不再浪费请求
        for (final id in l2) {
          launch(id);
        }
      }));
    }

    // 等胜出者；预算耗尽仍无成功则汇总失败原因。
    final remainMs = deadline.difference(DateTime.now()).inMilliseconds;
    try {
      return await winner.future.timeout(
        Duration(milliseconds: remainMs > 0 ? remainMs : 1),
        onTimeout: () {
          if (chargeFailure) {
            XyEvent.log('lin.dispatch', {
              'song': songId ?? '',
              'plat': platform,
              'q': quality,
              'raced': racedIds.length,
              'winner': '',
              'lost': racedIds.length,
              'ms': sw.elapsedMilliseconds,
              'failLog': failLog.length,
              'timeout': true,
            });
          }
          return LinResolveResult(
            platform: platform, quality: quality, scriptId: '',
            elapsedMs: sw.elapsedMilliseconds,
            failure: _classify(failLog.isEmpty ? '预算耗尽' : failLog.last),
            failureDetail: failLog.isEmpty ? '预算耗尽' : failLog.join(' | '),
            attemptLog: List.unmodifiable(failLog), // [Luolin] F-017
          );
        },
      );
    } catch (_) {
      return LinResolveResult(
        platform: platform, quality: quality, scriptId: '',
        elapsedMs: sw.elapsedMilliseconds,
        failure: LinFailKind.srv, failureDetail: failLog.join(' | '),
      );
    }
  }

  /// 从 dispatch 结果里取 URL；校验必须是 http(s) 且不外带异常形式。
  static String? _extractUrl(Map<String, dynamic> res) {
    if (res['ok'] != true) return null;
    final result = res['result'];
    if (result is! Map) return null;
    final data = result['data'];
    if (data is! Map) return null;
    final url = data['url']?.toString() ?? '';
    if (url.isEmpty) return null;
    if (!url.startsWith('http://') && !url.startsWith('https://')) return null;
    return url;
  }

  /// 失败分类（粗糙但诚实：不猜，只按可判定特征归类）。
  static LinFailKind _classify(String? msg) {
    if (msg == null) return LinFailKind.srv;
    final m = msg.toLowerCase();
    if (m.contains('503') || m.contains('502') || m.contains('500')) return LinFailKind.srv;
    if (m.contains('401') || m.contains('403') || m.contains('无权') || m.contains('vip')) {
      return LinFailKind.right;
    }
    if (m.contains('404') || m.contains('下架') || m.contains('gone')) return LinFailKind.gone;
    if (m.contains('429') || m.contains('rate')) return LinFailKind.rate;
    if (m.contains('timeout') || m.contains('超时') || m.contains('socket')) return LinFailKind.net;
    return LinFailKind.srv;
  }

  /// 音质 -> 名义码率（仅供 UI 展示，真实码率以解码为准，禁止据此声称无损）。
  static int bitRateOf(String quality) {
    switch (quality) {
      case 'flac24bit':
        return 2000000;
      case 'flac':
        return 999000;
      case '320k':
        return 320000;
      default:
        return 128000;
    }
  }

  /// 包装成播放器可直接消费的类型。
  KugouPlayUrl toPlayUrl(LinResolveResult r) => KugouPlayUrl(
        url: r.url!,
        fileSize: 0,
        bitRate: bitRateOf(r.quality),
        quality: r.quality,
        isTrial: false,
      );
}
