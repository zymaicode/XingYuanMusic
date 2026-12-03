import 'package:flutter/foundation.dart';

import '../lin/lin_runtime.dart';
import '../xy_governance/xy_candidate_pool.dart';
import '../xy_governance/xy_governance_store.dart';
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

  /// 音质映射：md3Music 的音质枚举 -> 落雪的质量字符串
  static String mapQuality(String kugouQuality) {
    final q = kugouQuality.toLowerCase();
    if (q.contains('24bit') || q.contains('hires')) return 'flac24bit';
    if (q.contains('flac') || q.contains('sq')) return 'flac';
    if (q.contains('320')) return '320k';
    return '128k';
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
      final usable = candidates
          .where((s) => !health.isPoisoned(s) && health.score(s, 'kg') > 0)
          .toList();
      final order = usable.isNotEmpty ? usable : ['huibq', 'fish', 'xinghai'];

      for (final name in order) {
        if (_loadedSources.contains(name)) {
          _ready = true;
          return true;
        }
        try {
          final script = await XySourceManager.instance.load(name);
          if (script == null) continue;
          final lr = await LinRuntime.instance.loadScript(
            name,
            script,
            info: {'name': name, 'version': '1'},
          );
          if (lr['ok'] != true) continue;
          final ir = await LinRuntime.instance.init(name);
          if (ir['ok'] != true) continue;
          _loadedSources.add(name);
          _ready = true;
          debugPrint('[XyBridge] 源就绪: ' + name);
          return true;
        } catch (e) {
          debugPrint('[XyBridge] 源装载失败 ' + name + ': ' + e.toString());
        }
      }
      return false;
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
    required String quality,
    void Function(String)? onLog,
  }) async {
    if (!await ensureReady()) {
      onLog?.call('[XyBridge] 无可用源');
      return null;
    }

    final rt = LinRuntime.instance;
    final pool = XyCandidatePool();
    final targetQ = mapQuality(quality);

    final keyword = name + ' ' + artist;
    for (final src in _loadedSources) {
      try {
        final sr = await rt
            .search('kg', keyword, page: 1, limit: 5)
            .timeout(
              const Duration(seconds: 15),
              onTimeout: () => <String, dynamic>{'ok': false},
            );
        final list = (sr['data']?['list'] as List?) ?? [];
        for (final s in list) {
          if (s is Map) {
            pool.add(
              XyCandidate.fromSearch(source: src, platform: 'kg', song: s),
            );
          }
        }
      } catch (e) {
        onLog?.call('[XyBridge] ' + src + ' 搜索失败: ' + e.toString());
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

    return XyScheduler.instance.resolve(
      group: target,
      quality: targetQ,
      onLog: onLog,
    );
  }

  /// 当前已装载的源。
  List<String> get loadedSources => _loadedSources.toList();

  /// 重置（切换源或调试用）。
  void reset() {
    _ready = false;
    _loadedSources.clear();
  }
}
