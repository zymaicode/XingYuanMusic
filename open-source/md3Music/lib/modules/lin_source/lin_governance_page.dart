// [Luolin] F-027 音源治理可视化面板（PRD F-027 / ARD T-096）
// 可视化治理层三模块：音源池 / 健康度 / 候选池，并提供受控管理（启停/清理）。
// 只读展示 + 受控操作，不自动改变播放决策（R-2 不静默切源）。
// 铁律10可逆：删除本文件 + 移除路由/入口即回到原状。

import 'package:flutter/material.dart';

import '../../data/repositories/candidate_pool.dart';
import '../../services/lin/luolin_source_service.dart';
import '../../services/lin/luolin_source_bootstrap.dart';
import '../../services/lin/lin_dispatch_scheduler.dart'; // [Luolin] 调度可视化

class LinGovernancePage extends StatefulWidget {
  const LinGovernancePage({super.key});
  @override
  State<LinGovernancePage> createState() => _LinGovernancePageState();
}

class _LinGovernancePageState extends State<LinGovernancePage> {
  /// [XY] v0.2.4：治理数据有变更就自动刷新；
  /// 之前只有右上角刷新按钮，后台巡检/播放/搜索写池后页面会长期停在旧快照。
  late final Listenable _liveSignals = Listenable.merge([
    LuolinSourceService.healthRevision,
    LuolinSourceService.configRevision,
    CandidatePool.revision,
    LinDispatchScheduler.revision,
  ]);

  @override
  void initState() {
    super.initState();
    _liveSignals.addListener(_onLiveSignal);
  }

  void _onLiveSignal() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _liveSignals.removeListener(_onLiveSignal);
    super.dispose();
  }

  void _refresh() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final svc = LuolinSourceService.instance;
    final scripts = svc.loadedScripts;
    final health = svc.healthSnapshot();
    final activeHealth = health
        .where((h) => svc.enabledScripts.contains(h.scriptId))
        .toList();
    final pool = CandidatePool.instance.snapshot();
    final healthByScript = <String, List<LinHealthSnapshot>>{};
    for (final h in health) {
      healthByScript.putIfAbsent(h.scriptId, () => []).add(h);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('落雪治理'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: _refresh,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _sectionHeader(
            cs,
            Icons.library_music_outlined,
            '音源池',
            scripts.length.toString() +
                ' 个源 · ' +
                svc.enabledScripts.length.toString() +
                ' 个启用',
          ),
          if (scripts.isEmpty) _empty(cs, '暂无音源，去音源页导入'),
          ...scripts.entries.map(
            (e) => _sourceCard(
              cs,
              svc,
              e.key,
              e.value,
              healthByScript[e.key] ?? const <LinHealthSnapshot>[],
            ),
          ),
          const SizedBox(height: 8),
          _sectionHeader(
            cs,
            Icons.health_and_safety_outlined,
            '健康度',
            '启用 ${activeHealth.length} 个组合 · 全部 ${health.length} 个（最差在前）',
          ),
          // [XY] v0.2.4：统计只看启用源，和音源页健康分口径一致；
          // 禁用源的旧失败仍保留在下方明细里，但不影响总览。
          _buildHealthStats(cs, Theme.of(context).textTheme, activeHealth),
          if (health.isEmpty) _empty(cs, '暂无取链记录，播放落雪歌曲后生成'),
          ...health.take(20).map((h) => _healthTile(cs, h)),
          const SizedBox(height: 8),
          _sectionHeader(
            cs,
            Icons.hub_outlined,
            '候选池',
            pool.recordingCount.toString() +
                ' 组同曲 · ' +
                pool.entryCount.toString() +
                ' 个副本',
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.cleaning_services_outlined, size: 18),
            label: const Text('清理过期候选'),
            onPressed: () {
              final n = CandidatePool.instance.prune();
              _refresh();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('已清理 ' + n.toString() + ' 个过期/超限候选')),
              );
            },
          ),
          if (pool.recordings.isEmpty) _empty(cs, '候选池为空，搜索落雪歌曲后自动归池'),
          ...pool.recordings.take(20).map((r) => _candidateTile(cs, r)),
          const SizedBox(height: 8),
          // [Luolin] 智能调度可视化：最近取链的选源决策（谁被选、分数、原因）。
          _sectionHeader(
            cs,
            Icons.tune,
            '调度决策',
            '最近 ${LinDispatchScheduler.instance.history.length} 次取链的选源依据',
          ),
          ..._buildDispatchHistory(cs),
        ],
      ),
    );
  }

  /// [Luolin] 调度决策历史：最近取链按智能评分选中的源。
  List<Widget> _buildDispatchHistory(ColorScheme cs) {
    final h = LinDispatchScheduler.instance.history;
    if (h.isEmpty) return [_empty(cs, '暂无调度记录，播放落雪歌曲后生成')];
    return h.take(10).map((d) {
      final chosenScore =
          d.ranked.where((e) => e.$1 == d.chosenId).firstOrNull?.$2 ?? 0;
      return ListTile(
        dense: true,
        leading: CircleAvatar(
          radius: 16,
          backgroundColor: cs.primaryContainer,
          child: Text(
            d.platform.toUpperCase(),
            style: TextStyle(fontSize: 10, color: cs.onPrimaryContainer),
          ),
        ),
        title: Text(
          d.chosenId.replaceFirst('builtin:', '') +
              ' · ' +
              chosenScore.toStringAsFixed(0) +
              '分',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          d.reason +
              ' · ' +
              d.ranked.length.toString() +
              '个候选 · ' +
              d.at.hour.toString().padLeft(2, '0') +
              ':' +
              d.at.minute.toString().padLeft(2, '0'),
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
      );
    }).toList();
  }

  Widget _sectionHeader(
    ColorScheme cs,
    IconData icon,
    String title,
    String sub,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
    child: Row(
      children: [
        Icon(icon, size: 20, color: cs.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                sub,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _empty(ColorScheme cs, String text) => Padding(
    padding: const EdgeInsets.all(20),
    child: Center(
      child: Text(text, style: TextStyle(color: cs.onSurfaceVariant)),
    ),
  );

  Widget _sourceCard(
    ColorScheme cs,
    LuolinSourceService svc,
    String id,
    Map<String, dynamic> caps,
    List<LinHealthSnapshot> hs,
  ) {
    final enabled = svc.enabledScripts.contains(id);
    final platforms = caps.keys.toList()..sort();
    final totalOk = hs.fold<int>(0, (a, h) => a + h.totalOk);
    final totalFail = hs.fold<int>(0, (a, h) => a + h.totalFail);
    final openCount = hs.where((h) => h.isOpen).length;
    final rate = totalOk + totalFail == 0
        ? '—'
        : (totalOk * 100 / (totalOk + totalFail)).round().toString() + '%';
    var sub =
        '成功率 ' +
        rate +
        ' · 成功 ' +
        totalOk.toString() +
        ' / 失败 ' +
        totalFail.toString();
    if (openCount > 0) sub += ' · ' + openCount.toString() + ' 平台熔断';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    id.replaceFirst('builtin:', ''),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Switch(
                  value: enabled,
                  onChanged: (v) async {
                    // [XY] v0.2.4：运行时和持久化一起改，避免重启后被还原。
                    if (v) {
                      svc.enableScript(id);
                    } else {
                      svc.disableScript(id);
                    }
                    await LuolinSourceBootstrap.setScriptEnabled(id, v);
                    _refresh();
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final p in platforms)
                  Chip(
                    label: Text(p),
                    visualDensity: VisualDensity.compact,
                    labelStyle: const TextStyle(fontSize: 11),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              sub,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  /// [Luolin] F-011 健康度统计：平均成功率/熔断数/待验证数。

  Widget _buildHealthStats(
    ColorScheme cs,
    TextTheme tt,

    List<LinHealthSnapshot> hs,
  ) {
    if (hs.isEmpty) return const SizedBox.shrink();

    final withData = hs.where((h) => h.totalOk + h.totalFail > 0).toList();

    final avg = withData.isEmpty
        ? 0.0
        : withData.map((h) => h.successRate).reduce((a, b) => a + b) /
              withData.length;

    final open = hs.where((h) => h.isOpen).length;

    final stale = hs.where((h) => h.needsRevalidation).length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),

      child: Text(
        '平均成功率 ' +
            (avg * 100).round().toString() +
            '% · 熔断 ' +
            open.toString() +
            ' · 待验证 ' +
            stale.toString(),

        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
      ),
    );
  }

  Widget _healthTile(ColorScheme cs, LinHealthSnapshot h) {
    final color = h.isOpen
        ? cs.error
        : (h.needsRevalidation ? cs.tertiary : cs.onSurface);
    final rate = (h.successRate * 100).round().toString();
    var sub =
        '成功 ' +
        h.totalOk.toString() +
        ' / 失败 ' +
        h.totalFail.toString() +
        ' / 连败 ' +
        h.consecutiveFails.toString();
    if (h.isOpen) sub += ' · 熔断中';
    if (h.needsRevalidation) sub += ' · 待验证';
    // [Luolin] 距上次成功：用户能直观看出源多久没成功（调度新鲜度）。
    if (h.lastOkAt != null) {
      final age = DateTime.now().difference(h.lastOkAt!);
      final ageText = age.inDays > 0
          ? age.inDays.toString() + '天'
          : age.inHours > 0
          ? age.inHours.toString() + '小时'
          : age.inMinutes.toString() + '分';
      sub += ' · 上次成功 $ageText前';
    } else {
      sub += ' · 从未成功';
    }
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: color.withValues(alpha: 0.15),
        child: Text(rate, style: TextStyle(fontSize: 11, color: color)),
      ),
      title: Text(h.scriptId.replaceFirst('builtin:', '') + ' · ' + h.platform),
      subtitle: Text(sub, style: const TextStyle(fontSize: 11)),
    );
  }

  Widget _candidateTile(ColorScheme cs, RecordingSummary r) => ListTile(
    dense: true,
    leading: CircleAvatar(
      radius: 16,
      child: Text(r.copies.toString(), style: const TextStyle(fontSize: 11)),
    ),
    title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
    subtitle: Text(
      r.artist +
          ' · 最佳 ' +
          r.bestScore.toString() +
          '分 · ' +
          r.platforms.join('/'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 11),
    ),
  );
}
