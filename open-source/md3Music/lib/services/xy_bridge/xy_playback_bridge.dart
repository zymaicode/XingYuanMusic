import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import '../xy_governance/xy_candidate_pool.dart';
import '../xy_governance/xy_governance_store.dart';
import '../xy_governance/xy_platforms.dart';
import '../xy_governance/xy_health_matrix.dart';
import '../xy_governance/xy_scheduler.dart';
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

  bool _ready = false;
  final Set<String> _loadedSources = <String>{};

  /// 每个源 init 后声明的支持平台（source -> platforms）
  final Map<String, List<String>> _sourcePlatforms = <String, List<String>>{};

  /// 音质映射：md3Music 的音质枚举 -> 落雪的质量字符串
  static String mapQuality(String kugouQuality) {
    final q = kugouQuality.toLowerCase();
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
  Future<bool> ensureReady() async {
    if (_ready) return true;
    try {
      // [XY] 恢复历史健康度（毒源标记、分数、延迟统计）
      await XyGovernanceStore.instance.load();
      await LinRuntime.instance.ensureReady();
      final candidates = XySourceUpdater.sources.keys.toList();
      final health = XyHealthMatrix.instance;
      final usable = candidates.where((s) => !health.isPoisoned(s)).toList();
      final order = usable.isNotEmpty ? usable : ['huibq', 'fish', 'xinghai'];

      // [XY] 装载全部可用源（不是第一个就停）
      // 多源才能在某个源失败时降级；单源没有冗余
      for (final name in order) {
        if (_loadedSources.contains(name)) continue;
        try {
          final script = await XySourceManager.instance.load(name);
          if (script == null) continue;
          final lr = await LinRuntime.instance.loadScript(
            name,
            script,
            info: {'name': name, 'version': '1'},
          );
          if (lr['ok'] != true) continue;
          // init 加 10s 超时：某些源（flower）会永久挂起
          final ir = await LinRuntime.instance
              .init(name)
              .timeout(
                const Duration(seconds: 10),
                onTimeout: () => <String, dynamic>{'ok': false},
              );
          if (ir['ok'] != true) continue;
          // 记录该源支持的平台（init 返回的 sources 字段）
          final plats = XyPlatforms.fromInitSources(ir['sources'] as Map?);
          _sourcePlatforms[name] = plats.isEmpty ? XyPlatforms.all : plats;
          _loadedSources.add(name);
          debugPrint(
            '[XyBridge] 源就绪: ' +
                name +
                ' -> ' +
                _sourcePlatforms[name].toString(),
          );
        } catch (e) {
          debugPrint('[XyBridge] 源装载失败 ' + name + ': ' + e.toString());
        }
      }
      _ready = _loadedSources.isNotEmpty;
      debugPrint('[XyBridge] 共装载 ' + _loadedSources.length.toString() + ' 个源');
      return _ready;
    } catch (e) {
      debugPrint('[XyBridge] ensureReady 失败: ' + e.toString());
      return false;
    }
  }

  /// 为一首歌解析播放 URL。返回 null 表示落雪源拿不到。
  Future<XyResolveResult?> resolveFor({
    required String name,
    required String artist,
    int? durationSec,

    /// 歌曲标识，用于歌曲×源负反馈（黑名单）
    String songId = '',
    required String quality,
    void Function(String)? onLog,
  }) async {
    if (!await ensureReady()) {
      onLog?.call('[XyBridge] 无可用源');
      return null;
    }

    final rt = LinRuntime.instance;
    final pool = XyCandidatePool();
    final requestedQ = mapQuality(quality);
    final qualityChain = qualityFallback(requestedQ);

    final keyword = name + ' ' + artist;
    // [XY] 多平台搜索：每个源 × 每个它支持的平台都搜一遍
    // 平台差异极大：fish 在 mg 只要 285ms，在 kg 要 21s（实测）
    for (final src in _loadedSources) {
      final platforms = _platformsOf(src);
      for (final pf in platforms) {
        try {
          final sr = await rt
              .search(pf, keyword, page: 1, limit: 5)
              .timeout(
                const Duration(seconds: 15),
                onTimeout: () => <String, dynamic>{'ok': false},
              );
          final list = (sr['data']?['list'] as List?) ?? [];
          for (final s in list) {
            if (s is Map) {
              pool.add(
                XyCandidate.fromSearch(source: src, platform: pf, song: s),
              );
            }
          }
        } catch (e) {
          onLog?.call(
            '[XyBridge] ' + src + '/' + pf + ' 搜索失败: ' + e.toString(),
          );
        }
      }
    }

    if (pool.candidates.isEmpty) {
      onLog?.call('[XyBridge] 无候选');
      return null;
    }

    final groups = pool.group();
    final normName = name.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final target = groups.firstWhere(
      (g) =>
          g.primary.normalizedName == normName ||
          g.primary.normalizedName.contains(normName),
      orElse: () => groups.first,
    );

    onLog?.call(
      '[XyBridge] 候选组 <<' +
          target.title +
          '>> 候选' +
          target.candidateCount.toString(),
    );

    // [XY] 逐级降级：先试请求音质，失败则降级（不虚标，如实返回实际音质）
    for (final q in qualityChain) {
      final r = await XyScheduler.instance.resolve(
        group: target,
        quality: q,
          songId: songId,
          title: name,
        onLog: onLog,
      );
      if (r.ok) {
        if (q != requestedQ) {
          onLog?.call('[XyBridge] 音质降级: ' + requestedQ + ' -> ' + q);
        }
        return r;
      }
    }
    return XyScheduler.instance.lastResult;
  }

  /// 某源支持的平台列表（供搜索桥接使用）。
  List<String> platformsOf(String source) => _platformsOf(source);

  /// 某源支持的平台列表。未记录时返回全平台（乐观策略）。
  List<String> _platformsOf(String source) {
    return _sourcePlatforms[source] ?? XyPlatforms.all;
  }

  /// 当前已装载的源。
  List<String> get loadedSources => _loadedSources.toList();

  /// 重置（切换源或调试用）。
  void reset() {
    _ready = false;
    _loadedSources.clear();
  }
}
