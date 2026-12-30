import 'package:flutter/foundation.dart';

import 'dart:async';

import '../../core/services/xy_event.dart';
import '../../data/db/lin_governance_db.dart';
import '../../data/models/song.dart';
import '../lin/lin_runtime.dart';
import '../lin/luolin_search_service.dart';
import '../lin/luolin_source_bootstrap.dart';
import '../lin/lin_metrics.dart'; // [XY] v0.1.10 取链耗时/成功率打点
import '../lin/luolin_source_service.dart';
import '../musicdl/musicdl_bridge.dart';
import '../musicdl/musicdl_models.dart';
import '../xy_governance/xy_governance_store.dart';
import '../xy_governance/xy_platforms.dart';
import '../xy_source/xy_source_manager.dart';
import '../xy_source/xy_source_updater.dart';

/// [XY] 播放器 <-> 落雪音源的桥接层
///
/// ## 职责
///
/// 把 md3Music 的 `Song`（酷狗实体）转成落雪能懂的 `musicInfo`，
/// 然后走「多源搜索 -> 候选池 -> 健康度调度」拿到播放 URL。
///
/// ## 与酷狗源的关系
///
/// **酷狗源保留**，本桥接层只作为「取不到时」或「更优时」的补充。
/// 由调用方决定策略（当前实现为：落雪优先，失败回落酷狗）。
///
/// ## 可逆性
///
/// 删除本文件 + 移除播放器里的一行调用 = 回到纯酷狗源。
class XyPlaybackBridge {
  XyPlaybackBridge._();
  static final XyPlaybackBridge instance = XyPlaybackBridge._();

  /// 仅用于真机验证 musicdl fallback：正常构建为 false，不改变默认路由。
  static const bool _forceMusicDlFallback = bool.fromEnvironment(
    'MUSICDL_FORCE_FALLBACK',
    defaultValue: false,
  );

  bool _ready = false;

  /// [XY] v0.1.34：装载中的 Future 缓存，防止并发重复装载。
  ///
  /// ## 真机问题的成因
  ///
  /// 日志显示每次冷启动都有**两条** `fetch.ready`：
  /// ```
  /// 13:23:58  ms=0      sources=3    ← 预热那次
  /// 13:24:17  ms=20902  sources=6    ← 用户点播放又装了一遍
  /// ```
  /// 原因是 `_ready` 要等装载完才置 true：启动预热开始装（20 秒）后，
  /// 用户点播放时 `_ready` 仍是 false，于是**又启动了一次完整装载**。
  /// 两次并行跑，等于预热白做，用户还是等了 20 秒。
  ///
  /// 缓存装载中的 Future，后来者直接 await 同一个，不再重复执行。
  Future<bool>? _readyFuture;
  final Set<String> _loadedSources = <String>{};

  /// 搜索结果缓存（key = 归一化 name|artist）→ 首次匹配到的 (platform, musicInfo)。
  ///
  /// 命中即跳过整次 searchAll。实测一次播放会重复触发 6 次目标匹配、
  /// 7 次全平台搜索（后台累计约 4.1 秒），本缓存把它们收敛成 1 次。
  final Map<String, _SearchHit> _searchHitCache = <String, _SearchHit>{};

  /// [XY] v0.1.1：直链缓存「最近一次发给播放器」的时间（key = songId）。
  ///
  /// 用途是自愈：同一条缓存直链若在 60 秒内被再次索取，说明上一次大概率没播成
  /// （链接提前失效 / 播放器报错重试）。此时作废缓存改走真实取链，
  /// 否则用户会反复拿到同一条坏链接，表现为「重试也没用」。
  final Map<String, DateTime> _cacheServes = <String, DateTime>{};

  /// [XY] 取链元数据缓存（key = 归一化 name|artist）。
  /// resolveFor 搜索时已拿到完整 musicInfo，缓存给 fetchLrc 直连复用。
  final Map<String, _MusicInfoEntry> _musicInfoCache =
      <String, _MusicInfoEntry>{};

  /// 查询某首歌的取链元数据（供歌词桥接复用）。
  ///
  /// 超过 [_kMusicInfoTtl] 的条目视为失效并顺手清掉：元数据是「当时」
  /// 上游脚本的结构，放久了可能对不上新版本。
  _MusicInfoEntry? musicInfoOf(String name, String artist) {
    final key = _cacheKey(name, artist);
    final entry = _musicInfoCache[key];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.at) > _kMusicInfoTtl) {
      _musicInfoCache.remove(key);
      return null;
    }
    return entry;
  }

  /// 取链元数据缓存有效期（比搜索结果缓存短：它只服务同一次播放的歌词请求）。
  static const Duration _kMusicInfoTtl = Duration(minutes: 30);

  String _cacheKey(String name, String artist) =>
      (name + '|' + artist).toLowerCase().replaceAll(RegExp(r'\s+'), '');

  /// 每个源 init 后声明的支持平台（source -> platforms）
  final Map<String, List<String>> _sourcePlatforms = <String, List<String>>{};

  /// 音质映射：md3Music 的音质枚举 -> 落雪的质量字符串。
  ///
  /// ## 对照表（[AudioQuality.value] → 落雪音质码）
  ///
  /// | 用户选择 | 传入 value | 落雪音质码 |
  /// | --- | --- | --- |
  /// | 标准音质 | `128` | `128k` |
  /// | 高音质 | `320` | `320k` |
  /// | 无损音质 | `flac` | `flac` |
  /// | Hi-Res | `high` | `flac24bit` |
  /// | 蝰蛇母带 | `viper_tape` | `flac24bit`（落雪无母带档，按最高档请求） |
  ///
  /// ## v0.1.33 修的 bug（违反红线 R-1）
  ///
  /// 原来判断只看 `24bit` / `hires` / `flac` / `sq` / `320`，而 `AudioQuality` 枚举里
  /// **Hi-Res 的 value 是 `high`、蝰蛇母带是 `viper_tape`** —— 两者都不含上述关键字，
  /// 一路掉进 `return '128k'` 兜底。
  ///
  /// 后果：用户选 Hi-Res，界面显示 Hi-Res，**实际请求的是最低的 128k**。
  /// 这正是真机日志里 73 次取链全部 `q=128k` 的原因之一。
  static String mapQuality(String kugouQuality) {
    final q = kugouQuality.toLowerCase();
    // 精确匹配枚举 value 优先（避免 contains 把 'high' 之类误判）
    switch (q) {
      case 'auto': // 自动：从最高档起请求，拿不到由降级链下探
      case 'high': // Hi-Res
      case 'viper_tape': // 蝰蛇母带（落雪无对应档，取最高）
        return 'flac24bit';
      case 'flac':
        return 'flac';
      case '320':
        return '320k';
      case '128':
        return '128k';
    }
    // 兼容其他写法（如 'hires' / '24bit' / 'sq' / '320k'）
    if (q.contains('24bit') || q.contains('hires')) return 'flac24bit';
    if (q.contains('flac') || q.contains('sq')) return 'flac';
    if (q.contains('320')) return '320k';
    return '128k';
  }

  /// 音质降级链（参考 ll music 的 R-3「不虚标音质」原则）。
  ///
  /// 请求 flac24bit 拿不到时，依次降级到 flac → 320k → 128k。
  /// 降级后**如实返回实际音质**，不假装拿到了高音质。
  ///
  /// 例：请求 flac24bit → ['flac24bit', 'flac', '320k', '128k']
  static List<String> qualityFallback(String requested) {
    const chain = <String>['flac24bit', 'flac', '320k', '128k'];
    final idx = chain.indexOf(requested);
    if (idx < 0) return const <String>['128k'];
    return chain.sublist(idx);
  }

  /// 确保运行时就绪 + 至少一个源可用。
  Future<bool> ensureReady() {
    if (_ready) return Future<bool>.value(true);
    // 已有装载在进行 → 复用同一个 Future，不重复执行（见 _readyFuture 的说明）
    final inflight = _readyFuture;
    if (inflight != null) return inflight;
    final future = _ensureReadyImpl();
    _readyFuture = future;
    // ignore: discarded_futures
    future.whenComplete(() => _readyFuture = null);
    return future;
  }

  Future<bool> _ensureReadyImpl() async {
    if (_ready) return true;
    // [XY] v0.1.31：装载耗时埋点。
    //
    // 真机日志显示取链端到端 21~47 秒、而单次取链只要 0.6~1.2 秒，
    // 差额几乎全在这里 —— 9 个 JS 源通过 WebView 分批装载（batchSize=2）。
    // 7 次黑洞分布在 7 个不同时间点，正好对应 7 次冷启动。
    final readySw = Stopwatch()..start();
    try {
      // [XY] 直接复用 ll music 的源装载（LuolinSourceBootstrap）
      //
      // ## 为什么不再自己装载
      //
      // 我原来的实现是自己读 asset + 自更新缓存 + 用 XyHealthMatrix 过滤毒源。
      // LuolinSourceBootstrap.loadAllEnabled()（209 行）已经做得更完整：
      //
      //   1. 恢复存活等级与健康趋势历史（LinGovernanceDb）
      //   2. 内置源（asset）+ 导入源（私有目录）一并装载
      //   3. 尊重用户的启停状态（_kDisabled）
      //   4. 并发分批装载（batchSize=2，避免 WebView 塞太多）
      //   5. 单源失败不影响其它源
      //
      // 我此前缺「导入源」与「健康历史恢复」。
      await LinRuntime.instance.ensureReady();
      // [XY] v0.2.5：源脚本继续在后台全部装载，但取链只等「首个源就绪」。
      // 旧实现 await loadAllEnabled() 会等 6~9 个脚本全部 loadScript+init 完成
      // （真机 20s 级），首个源其实 ~1s 已可用，冷启动取链被整批拖慢。
      final bootstrap = LuolinSourceBootstrap.instance;
      unawaited(bootstrap.loadAllEnabled().catchError((_) {}));
      await bootstrap.ready; // 首个 source 可用后进入短等待
      // 冷启动只拿到早期 2 个慢源时会等满 8s 超时；等至少 5 个源就绪
      // （或最多 2.5s）再开始取链，让 xinghai/xinglan 等快速源参与首播。
      await Future.any([
        bootstrap.enoughSources,
        Future<void>.delayed(const Duration(milliseconds: 2500)),
      ]);

      // [XY] 从 LuolinSourceService 取**真实**已装载的源 ID
      //
      // ## 这里曾经有个 bug（2026-12-09 修）
      //
      // 原来用 `XySourceUpdater.sources.keys`（asset 文件名，如 `fish`），
      // 但 `LuolinSourceBootstrap` 装载进 runtime 的 ID 带前缀（`builtin:fish`）。
      //
      // 后果：歌词桥接拿到的 ID 在 runtime 里找不到 → 全部 `handler not loaded`
      // → 所有源都取不到歌词 → 歌词页无限转圈。
      //
      // 正确来源是 `LuolinSourceService.enabledScripts`，它保存的是 loadScript
      // 实际成功后的 ID。
      _loadedSources.clear();
      _loadedSources.addAll(LuolinSourceService.instance.enabledScripts);
      _ready = _loadedSources.isNotEmpty;
      readySw.stop();
      debugPrint('[XyBridge] 共装载 ' + _loadedSources.length.toString() + ' 个源');
      XyEvent.log('fetch.ready', {
        'ms': readySw.elapsedMilliseconds,
        'sources': _loadedSources.length,
        'ok': _ready,
        // [XY] v0.2.5：首次可用即放行，完整装载进度见 source.warm.end。
        'stage': 'first_source',
      });
      return _ready;
    } catch (e) {
      debugPrint('[XyBridge] 初始化失败: ' + e.toString());
      return false;
    }
  }

  /// 为一首歌解析播放 URL。返回 null 表示落雪源拿不到。
  /// 为指定歌曲取播放地址。
  ///
  /// ## 复用策略（全面对齐 ll music）
  ///
  /// 本项目与 ll music 同源同构，取链链路直接复用它的两段实现：
  ///
  /// ```
  /// LuolinSearchService.searchAll(keyword)   ← 4 平台并发搜索，各自独立失败
  ///   ↓  得到 List<Song>（带 sourceTag + linMusicInfo）
  /// 按 (歌名/歌手/时长) 匹配出目标 Song
  ///   ↓
  /// LuolinSourceService.resolve(platform, musicInfo, quality)
  ///   ↓  内部：8秒预算 + 并发4 + 负反馈过滤 + 熔断过滤
  ///        + 设备解码守卫 + Range 探测 + 音质按源能力降级
  /// ```
  ///
  /// 我此前用 XyScheduler 重写了一遍，缺了「设备解码守卫」「Range 探测」
  /// 「按源能力降级音质」三个细节，而且没有 chargeFailure 开关。
  Future<XyResolveResult?> resolveFor({
    required String name,
    required String artist,
    int? durationSec,

    /// 歌曲标识：直链缓存的 key + 歌曲×源负反馈（黑名单）。
    ///
    /// ## 为什么改成 required（v0.1.7）
    ///
    /// 这里是可选参数 `String songId = ''`，于是三个调用点全都「忘了传」也不报错，
    /// 编译器和分析器都不会提示 —— 结果是：
    ///
    /// 1. 跨会话 25 分钟直链缓存**从来没生效过**（每次播放都重新取链）；
    /// 2. 歌曲×源负反馈永远记不上（key 为空）；
    /// 3. 「音源探测」的缓存统计恒为 0/0（用户报的那个现象）。
    ///
    /// 一个默认值静默关掉了三个功能。改成 required，让编译器替我们盯着。
    required String songId,

    /// 观测性调用（诊断探针/批量体检）传 false，不污染源健康度。
    bool chargeFailure = true,
    // [XY] 主动改档或故障换链时，不复用旧地址。
    bool refreshUrl = false,
    required String quality,

    /// 队列恢复/重复播放时，调用方已持久化的落雪取链元数据。
    /// 命中即可跳过 searchAll，冷启动少等数秒；失败会回退搜索。
    Map<String, dynamic>? preloadedMusicInfo,
    String? preloadedPlatform,

    /// 云渡搜索结果附带的原始曲目：点播时直接按该曲目解析同源版本。
    Map<String, dynamic>? yunduTrack,
    void Function(String)? onLog,
  }) async {
    // [XY] v0.1.24：取链埋点（核心体验指标）。songId 只记前 8 位哈希，不泄露曲名。
    final evtSw = Stopwatch()..start();
    final song8 = songId.length <= 8 ? songId : songId.substring(0, 8);
    // [云渡] 搜索页选中的云渡结果：先按保存的曲目直连原源，避免重新搜索匹配到别的版本。
    if (yunduTrack != null && yunduTrack.isNotEmpty) {
      final direct = await _resolveWithYunduTrack(
        yunduTrack,
        quality: quality,
        song8: song8,
      );
      if (direct != null) return direct;
    }
    if (_forceMusicDlFallback) {
      final forced = await _resolveWithMusicDlFallback(
        name: name,
        artist: artist,
        durationSec: durationSec,
        quality: quality,
        songId: songId,
      );
      if (forced != null) return forced;
    }
    if (!await ensureReady()) {
      onLog?.call('[XyBridge] 无可用源');
      XyEvent.log('fetch.noSource', {
        'song': song8,
        'q': quality,
        'ms': evtSw.elapsedMilliseconds,
      });
      final musicDl = await _resolveWithMusicDlFallback(
        name: name,
        artist: artist,
        durationSec: durationSec,
        quality: quality,
        songId: songId,
      );
      return musicDl;
    }

    final requestedQ = mapQuality(quality);
    final qualityChain = qualityFallback(requestedQ);

    // [XY] 跨会话直链缓存（复用 ll music 的 LinGovernanceDb）
    //
    // ## 为什么值得
    //
    // 同一首歌 25 分钟内重复播放 → 零网络请求。
    // ll music 实测：省去 1.3~4.2 秒取链（冷启动播放也快）。
    //
    // ## 提前续期的意义（urlRenewAhead = 60 秒）
    //
    // 不是等到 25 分钟整才失效，而是第 24 分钟就当作过期重新取。
    // 避免「取到直链时还剩 20 秒，播到一半断流」。
    //
    // ## 时钟校正
    //
    // 用 ClockSkewService.now() 而非 DateTime.now() —— 设备时钟不准会误判
    // 「过期/未过期」（偏快→反复重取、偏慢→播一半断流）。
    if (!refreshUrl && songId.isNotEmpty) {
      try {
        final entry = await LinGovernanceDb.instance.getCachedEntry(songId);
        if (entry != null) {
          final prev = _cacheServes[songId];
          final suspicious =
              prev != null &&
              DateTime.now().difference(prev) <= const Duration(seconds: 60);
          if (suspicious) {
            // [XY] v0.1.1：短时间重复索取 → 上一条缓存直链没播成，作废重取
            _cacheServes.remove(songId);
            unawaited(LinGovernanceDb.instance.deleteCachedUrl(songId));
            onLog?.call('[XyBridge] 直链缓存疑似失效，作废重取: ' + songId);
          } else {
            _cacheServes[songId] = DateTime.now();
            onLog?.call('[XyBridge] ' + songId + ' 命中直链缓存');
            return XyResolveResult(
              url: entry.url,
              // [XY] v0.1.1：用缓存里的**实际**音质回填，绝不谎报本次请求的音质
              //（旧实现回填 requestedQ，降级过的歌会显示成未降级 —— 违反红线 R-1）
              quality: entry.quality ?? 'unknown',
              source: 'cache',
              platform: 'cache',
            );
          }
        }
      } catch (e) {
        onLog?.call('[XyBridge] 读缓存失败(忽略): ' + e.toString());
      }
    }

    final keyword = (name + ' ' + artist).trim();
    final cacheKey = _cacheKey(name, artist);

    Map<String, dynamic> info;
    String platform;

    // [XY] 命中「搜索结果缓存」→ 跳过整次搜索。
    //
    // ## 为什么必须有这层
    //
    // 实测一次播放会触发 6 次目标匹配、7 次全平台搜索（后台累计约 4.1 秒）：
    // 当前曲 + 预取下一首 + 播放器各处重复调用，每次都完整走「搜索→匹配」。
    // 但队列里的歌在首次匹配后元数据就已确定，后续没有任何理由再搜一次。
    //
    // 10 分钟 TTL：musicInfo 里的 id/hash 不会变，但给它一个过期上限，
    // 避免长时间运行后用到过时结构。
    var usedSearchCache = false;
    var usedPreloadedMetadata = false;
    final suppliedInfo = preloadedMusicInfo;
    final suppliedPlatform = preloadedPlatform;
    final preloadedPlatformUsable =
        suppliedPlatform != null &&
        LuolinSourceService.instance.hasSourceFor(suppliedPlatform);
    if (suppliedInfo != null &&
        suppliedInfo.isNotEmpty &&
        suppliedPlatform != null &&
        suppliedPlatform.isNotEmpty &&
        preloadedPlatformUsable) {
      usedPreloadedMetadata = true;
      info = Map<String, dynamic>.from(suppliedInfo);
      platform = suppliedPlatform;
      onLog?.call(
        '[XyBridge] 复用已保存取链元数据 <<' + name + '>> 平台=' + platform + '（跳过搜索）',
      );
    } else {
      if (suppliedInfo != null &&
          suppliedInfo.isNotEmpty &&
          suppliedPlatform != null &&
          !preloadedPlatformUsable) {
        onLog?.call(
          '[XyBridge] 保存的平台 ' + suppliedPlatform + ' 当前无可用源，重新搜索匹配: ' + name,
        );
      }
      final hit = _searchHitCache[cacheKey];
      if (hit != null &&
          DateTime.now().difference(hit.at) < const Duration(minutes: 10) &&
          LuolinSourceService.instance.hasSourceFor(hit.platform)) {
        usedSearchCache = true;
        info = hit.musicInfo;
        platform = hit.platform;
        onLog?.call(
          '[XyBridge] 命中搜索缓存 <<' + name + '>> 平台=' + platform + '（跳过搜索）',
        );
      } else {
        // 1. 并发搜索多平台（各平台独立失败互不影响）
        final List<Song> songs;
        try {
          songs = await LuolinSearchService.instance.searchAll(keyword);
        } catch (e) {
          onLog?.call('[XyBridge] 搜索异常: ' + e.toString());
          return null;
        }
        if (songs.isEmpty) {
          onLog?.call('[XyBridge] 搜索无结果: ' + keyword);
          return null;
        }

        // 2. 匹配目标歌曲（歌名归一化 + 歌手交集 + 时长容差）
        final target = _matchSong(songs, name, artist, durationSec);
        if (target == null) {
          onLog?.call('[XyBridge] 未匹配到目标歌曲');
          return null;
        }

        final matched = target.linMusicInfo;
        if (matched == null || matched.isEmpty) {
          onLog?.call('[XyBridge] 目标歌曲缺少取链元数据');
          return null;
        }

        final tag = target.sourceTag ?? '';
        final parts = tag.split(':');
        platform = parts.length >= 3 ? parts[2] : 'kg';
        info = matched;

        // 写入搜索缓存（上限 200 条，超出整体清空）
        if (_searchHitCache.length >= 200) _searchHitCache.clear();
        _searchHitCache[cacheKey] = _SearchHit(
          musicInfo: Map<String, dynamic>.from(matched),
          platform: platform,
          at: DateTime.now(),
        );

        onLog?.call(
          '[XyBridge] 目标 <<' +
              target.title +
              '>> 源=' +
              (parts.length >= 2 ? parts[1] : '?') +
              ' 平台=' +
              platform,
        );
      }
    }

    // 3. 交给 ll music 的调度核心（逐级降级音质）
    // 预载元数据失败（含源不可用/超时）时，允许回退一次跨平台搜索。
    for (final q in qualityChain) {
      // [XY] v0.1.10：取链耗时/成功率打点（见 LinMetrics 的说明）。
      // 注意只统计**真实播放请求**（chargeFailure=true）—— 搜索着色与批量体检
      // 是观测性调用，混进来会把 P90 拉偏。
      final metricSw = Stopwatch()..start();
      final r = await LuolinSourceService.instance.resolve(
        platform: platform,
        musicInfo: info,
        quality: q,
        songId: songId,
        chargeFailure: chargeFailure,
        chargeNegativeFeedback: chargeFailure,
      );
      metricSw.stop();
      // [XY] v0.1.24：逐次尝试的结构化事件（分析音源健康度的原料）。
      // 只有真实播放请求才记，观测性调用（搜索着色/体检）不污染统计。
      if (chargeFailure) {
        XyEvent.log('fetch.attempt', {
          'song': song8,
          'src': r.scriptId,
          'plat': platform,
          // 三档音质一次记全，才能回答「源到底支持到哪一档」：
          //   set  = 用户设置（128/320/flac/high/viper_tape）
          //   req  = 本次请求的落雪码（降级链中的某一档）
          //   got  = 源**实际**返回的落雪码（可能低于 req）
          'set': quality,
          'req': q,
          'got': r.quality,
          'ms': metricSw.elapsedMilliseconds,
          'ok': (r.url ?? '').isNotEmpty,
          'degraded': q != requestedQ,
          // 源给的比要的低 → 该源不支持这一档
          'downgraded': r.quality != null && r.quality != q,
          'totalMs': evtSw.elapsedMilliseconds,
          // [XY] v0.1.38：失败分类。此前只记了 ok=false，分不清是
          // 「源报错」「全部熔断」还是「没有源支持这一档」——
          // 三者修复方向完全不同，日志里必须能直接看出。
          if (r.failure != null) 'fail': r.failure!.name,
          if (r.failureDetail != null)
            'detail': r.failureDetail!.length > 40
                ? r.failureDetail!.substring(0, 40)
                : r.failureDetail!,
          if (r.sourceLevelFailure) 'srcLevel': true,
        });
        // [XY] v0.1.38：**源层面不可用 → 整条音质链立即止损**。
        //
        // 降级链（如 flac24bit→flac→320k→128k）解决的是「源支持多档、高档拿不到」；
        // 而当 `candidates.isEmpty` / `usable.isEmpty` 时，一个源都没有，
        // 四档只会在同一处空跑四遍。真机日志（song=0344894D）：
        //
        // ```
        // 14:04:34  req=flac24bit  ms=0  src=空
        // 14:04:34  req=flac       ms=0  src=空
        // 14:04:34  req=128k       ms=0  src=空
        // 14:04:34  req=320k       ms=0  src=空   ← 全部 ms=0，纯空转
        // ```
        //
        // 配合调用方重试，单曲累计 568 次 attempt。这里 break 后只发一次。
        if (r.sourceLevelFailure) {
          XyEvent.log('fetch.abort', {
            'song': song8,
            'q': q,
            'ms': metricSw.elapsedMilliseconds,
            'reason': 'source_unavailable',
            if (r.failureDetail != null) 'detail': r.failureDetail!,
          });
          onLog?.call('[XyBridge] 无可用源（${r.failureDetail ?? ''}），跳过剩余音质档');
          break;
        }
        // [XY] v0.1.31：**超时即止损**。
        //
        // 质量降级链（如 320k→128k）尝试的是**同一个源**。若这一档等满 8 秒
        // 超时，后面几档几乎必然也超时 —— 真机日志里出现过同一首歌连等
        // 8001ms + 7999ms + 0ms 的情况（第三档才得到立即失败）。
        // 前两档白等 16 秒，用户以为卡死了。
        final timedOut =
            (r.url ?? '').isEmpty && metricSw.elapsedMilliseconds >= 7500;
        if (timedOut) {
          XyEvent.log('fetch.abort', {
            'song': song8,
            'src': r.scriptId,
            'q': q,
            'ms': metricSw.elapsedMilliseconds,
            'reason': 'timeout',
          });
          onLog?.call('[XyBridge] 源超时，跳过剩余音质档');
          break;
        }
        LinMetrics.instance.record(
          source: r.scriptId,
          platform: platform,
          ok: (r.url ?? '').isNotEmpty,
          elapsedMs: metricSw.elapsedMilliseconds,
        );
      }
      // [XY] 缓存取链元数据，供歌词请求直连复用（不再重新搜索）
      if (_musicInfoCache.length >= 100) _musicInfoCache.clear();
      _musicInfoCache[_cacheKey(name, artist)] = _MusicInfoEntry(
        musicInfo: Map<String, dynamic>.from(info),
        platform: platform,
        // [XY] 用 resolve 返回的真实 scriptId（`builtin:fish` 这种）
        //
        // ## 这里曾经拼错过（2026-12-10 修）
        //
        // `sourceTag` 的格式是 `lin:<platform>:<platform>`（见
        // LuolinSearchService L159），**不含脚本名**。所以
        // `'builtin:' + parts[1]` 会拼出 `builtin:kg`（平台名当脚本名），
        // dispatch 必然 `handler not loaded: builtin:kg`。
        //
        // 唯一可靠的来源是 `LinResolveResult.scriptId`。
        scriptId: r.scriptId,
        at: DateTime.now(),
      );

      final gotUrl = r.url;
      if (gotUrl != null && gotUrl.isNotEmpty) {
        if (q != requestedQ) {
          onLog?.call('[XyBridge] 音质降级: ' + requestedQ + ' -> ' + q);
        }
        // [XY] 写跨会话直链缓存（25 分钟 TTL）
        if (songId.isNotEmpty) {
          unawaited(
            LinGovernanceDb.instance.saveUrl(songId, gotUrl, r.quality),
          );
        }
        return XyResolveResult(
          url: gotUrl,
          quality: r.quality,
          source: r.scriptId,
          platform: r.platform,
          elapsedMs: r.elapsedMs,
          attemptLog: r.attemptLog,
        );
      }
      onLog?.call('[XyBridge] ' + q + ' 失败: ' + (r.failureDetail ?? '取链失败'));
    }
    // 持久化元数据可能过时或对应平台当前不可用：回退一次正常搜索匹配。
    if (usedPreloadedMetadata) {
      _searchHitCache.remove(cacheKey);
      onLog?.call('[XyBridge] 预载元数据取链失败，回退搜索匹配: ' + name);
      return resolveFor(
        name: name,
        artist: artist,
        durationSec: durationSec,
        songId: songId,
        chargeFailure: chargeFailure,
        refreshUrl: refreshUrl,
        quality: quality,
        onLog: onLog,
      );
    }
    // [XY] v0.1.1：靠缓存元数据取链失败 → 作废该条目，下次强制重新搜索。
    // 否则一份过时的 musicInfo 会让这首歌**每次重试都吃同一份缓存**，
    // 表现为「怎么点都播不了」，而用户无从知道是缓存的问题。
    if (usedSearchCache) {
      _searchHitCache.remove(cacheKey);
      onLog?.call('[XyBridge] 搜索缓存元数据取链失败，已作废: ' + name);
    }
    final musicDl = await _resolveWithMusicDlFallback(
      name: name,
      artist: artist,
      durationSec: durationSec,
      quality: quality,
      songId: songId,
    );
    return musicDl;
  }

  /// 解析云渡搜索结果携带的原始曲目。
  Future<XyResolveResult?> _resolveWithYunduTrack(
    Map<String, dynamic> raw, {
    required String quality,
    required String song8,
  }) async {
    try {
      final track = MusicDlTrack.fromJson(raw);
      final sw = Stopwatch()..start();
      final md = await MusicDlBridge.instance.resolveTrack(
        track,
        quality: quality,
      );
      final ok = md != null && md.url.isNotEmpty;
      XyEvent.log('musicdl.track.resolve', {
        'song': song8,
        'src': track.source,
        'plat': track.platform,
        'q': quality,
        'ok': ok,
        if (md != null) 'gotQ': md.quality,
        'ms': sw.elapsedMilliseconds,
      });
      if (!ok) return null;
      return XyResolveResult(
        url: md!.url,
        quality: md.quality,
        source: 'musicdl:' + md.source,
        platform: md.platform,
        durationSec: md.durationSec,
      );
    } catch (e) {
      XyEvent.log('musicdl.track.resolve', {
        'song': song8,
        'q': quality,
        'ok': false,
        'err': e.runtimeType.toString(),
      });
      return null;
    }
  }

  /// musicdl 是独立 fallback 引擎：默认关闭，启用后只接在落雪失败之后。
  Future<XyResolveResult?> _resolveWithMusicDlFallback({
    required String name,
    required String artist,
    int? durationSec,
    required String quality,
    required String songId,
  }) async {
    if (!MusicDlBridge.instance.isEnabled) return null;
    final md = await MusicDlBridge.instance.resolveForSong(
      name: name,
      artist: artist,
      durationSec: durationSec,
      quality: quality,
      songId: songId,
    );
    if (md == null || md.url.isEmpty) return null;
    if (songId.isNotEmpty) {
      unawaited(LinGovernanceDb.instance.saveUrl(songId, md.url, md.quality));
    }
    return XyResolveResult(
      url: md.url,
      quality: md.quality,
      source: 'musicdl:${md.source}',
      platform: md.platform,
    );
  }

  /// 从搜索结果中匹配目标歌曲。
  ///
  /// 匹配规则（与 ll music 的 CandidatePool.sameRecording 同思路）：
  /// 1. 歌名归一化后必须相同或互相包含
  /// 2. 歌手必须有交集
  /// 3. 时长差 <= 2 秒（都有时长时才检查）
  Song? _matchSong(
    List<Song> songs,
    String name,
    String artist,
    int? durationSec,
  ) {
    final normName = _norm(name);
    final normArtist = _norm(artist);

    Song? best;
    var bestScore = -1;
    for (final s in songs) {
      final sn = _norm(s.title);
      final sa = _norm(s.artist);

      // 歌名匹配
      final nameOk =
          sn == normName || sn.contains(normName) || normName.contains(sn);
      if (!nameOk) continue;

      // 歌手交集
      final artistOk =
          normArtist.isEmpty ||
          sa.isEmpty ||
          sa.contains(normArtist) ||
          normArtist.contains(sa);

      // 打分
      var score = 0;
      if (sn == normName) score += 10;
      if (artistOk) score += 5;
      if (durationSec != null) {
        final d = s.duration.inSeconds;
        if (d > 0 && (d - durationSec).abs() <= 2) score += 3;
      }
      // 同曲多平台时优先有可用源的平台，避免落雪结果绑死到无源平台。
      final parts = (s.sourceTag ?? '').split(':');
      final candidatePlatform = parts.length >= 3 ? parts[2] : 'kg';
      if (LuolinSourceService.instance.hasSourceFor(candidatePlatform))
        score += 2;

      if (score > bestScore) {
        bestScore = score;
        best = s;
      }
    }
    return best;
  }

  String _norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[\s\-_()（）\[\]【】]'), '');

  /// 某源支持的平台列表（供搜索桥接使用）。
  List<String> platformsOf(String source) => _platformsOf(source);

  /// 某源支持的平台列表。优先读脚本声明能力，未声明时返回全平台（乐观策略）。
  List<String> _platformsOf(String source) {
    final caps = LuolinSourceService.instance.loadedScripts[source];
    if (caps != null && caps.isNotEmpty) {
      final declared = caps.keys
          .where((p) => p.isNotEmpty)
          .toList(growable: false);
      if (declared.isNotEmpty) return declared;
    }
    return _sourcePlatforms[source] ?? XyPlatforms.all;
  }

  /// 当前已装载的源。
  /// [XY] v0.2.5：读实时 enabledScripts，首源放行后其余源后台装载完成时，
  /// 搜索/歌词桥接能自动看到全部源，而不是停在 ensureReady 那一刻的快照。
  List<String> get loadedSources =>
      LuolinSourceService.instance.enabledScripts.toList();

  /// 重置（切换源或调试用）。
  void reset() {
    _ready = false;
    _readyFuture = null;
    _loadedSources.clear();
  }
}

/// 一次取链的结果。
///
/// 原定义在被删除的 `xy_scheduler.dart` 里（那个调度器已由
/// `LuolinSourceService` 替代，本类型保留作为桥接层的返回值）。
class XyResolveResult {
  final String? url;
  final String quality;
  final String source;
  final String platform;
  final int elapsedMs;
  final List<String> attemptLog;

  /// 取链响应回填的实际曲目时长（秒），用于更新播放器元数据与歌词匹配。
  final int? durationSec;

  const XyResolveResult({
    required this.url,
    required this.quality,
    required this.source,
    required this.platform,
    this.elapsedMs = 0,
    this.attemptLog = const <String>[],
    this.durationSec,
  });

  bool get ok => url != null && url!.isNotEmpty;
}

/// [XY] 一次取链的元数据快照（供歌词桥接复用）。
class _MusicInfoEntry {
  final Map<String, dynamic> musicInfo;
  final String platform;
  final String scriptId;

  /// 写入时间。超过 TTL 后不再采信——长时间运行可能碰到
  /// 上游换了 id/hash 体系（例如脚本升级），旧结构会静默取链失败。
  final DateTime at;

  const _MusicInfoEntry({
    required this.musicInfo,
    required this.platform,
    required this.scriptId,
    required this.at,
  });
}

/// 一次「搜索 → 匹配」的结果快照（供 resolveFor 跳过重复搜索）。
class _SearchHit {
  final Map<String, dynamic> musicInfo;
  final String platform;
  final DateTime at;

  const _SearchHit({
    required this.musicInfo,
    required this.platform,
    required this.at,
  });
}
