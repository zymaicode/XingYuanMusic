import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/layout/page_layout.dart';
import '../../core/services/xy_event.dart';
import '../../core/theme/app_dimens.dart';
import '../../services/lin/luolin_source_bootstrap.dart';
import '../../services/lin/luolin_source_service.dart';
import '../../services/musicdl/musicdl_bridge.dart';
import '../../services/xy_governance/xy_source_labels.dart';
import '../../widgets/scroll_aware_app_bar.dart';

/// 洛林音源：落雪音源与云渡音源的统一入口与统一总览。
///
/// 本页只呈现两个子音源的汇总状态和入口；各自的音源管理/治理详情在二级页。
class LuolinSourceHubPage extends StatefulWidget {
  const LuolinSourceHubPage({super.key});

  @override
  State<LuolinSourceHubPage> createState() => _LuolinSourceHubPageState();
}

class _LuolinSourceHubPageState extends State<LuolinSourceHubPage> {
  bool _loading = true;
  List<String> _yunduSources = const <String>[];

  late final Listenable _signals = Listenable.merge([
    LuolinSourceService.healthRevision,
    LuolinSourceService.configRevision,
    MusicDlBridge.instance.configRevision,
  ]);

  @override
  void initState() {
    super.initState();
    _signals.addListener(_onSignal);
    unawaited(_refresh());
  }

  void _onSignal() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _signals.removeListener(_onSignal);
    super.dispose();
  }

  Future<void> _refresh() async {
    final sw = Stopwatch()..start();
    var ok = true;
    if (mounted) setState(() => _loading = true);
    try {
      await LuolinSourceBootstrap.instance.loadAllEnabled();
    } catch (_) {
      ok = false;
    }
    final bridge = MusicDlBridge.instance;
    try {
      await bridge.loadPreferences();
    } catch (_) {
      ok = false;
    }
    var sources = const <String>[];
    if (bridge.hasEngine) {
      try {
        sources = await bridge.sources().timeout(const Duration(seconds: 4));
      } catch (_) {
        ok = false;
      }
    }
    if (!mounted) return;
    setState(() {
      _yunduSources = sources;
      _loading = false;
    });
    final svc = LuolinSourceService.instance;
    XyEvent.log('lin_hub.refresh', {
      'ok': ok,
      'ms': sw.elapsedMilliseconds,
      'lx': svc.loadedScripts.length,
      'lxEnabled': svc.enabledScripts.length,
      'yd': sources.length,
      'ydEnabled': bridge.isEnabled
          ? sources.where(bridge.isSourceEnabled).length
          : 0,
    });
  }

  String _engineLabel(String id) {
    switch (id) {
      case 'native_dart':
        return 'B 路 · 端侧 Dart 源';
      case 'remote':
        return 'C 路 · 云端服务端';
      default:
        return '未启用';
    }
  }

  String _rateText(int ok, int total) =>
      total == 0 ? '—' : '${(ok * 100 / total).round()}%';

  void _open(String route) {
    XyEvent.log('lin_hub.open', {'route': route});
    Navigator.of(context, rootNavigator: true).pushNamed(route);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final svc = LuolinSourceService.instance;
    final scripts = svc.loadedScripts;
    final health = svc.healthSnapshot();
    final activeHealth = health
        .where((h) => svc.enabledScripts.contains(h.scriptId))
        .toList();

    var lxOk = 0;
    var lxFail = 0;
    final lxPlatforms = <String>{};
    for (final h in activeHealth) {
      lxOk += h.totalOk;
      lxFail += h.totalFail;
      lxPlatforms.add(XySourceLabels.platformCode(h.platform));
    }
    for (final caps in scripts.values) {
      for (final p in caps.keys) {
        if (p.toString().trim().isNotEmpty) {
          lxPlatforms.add(XySourceLabels.platformCode(p.toString()));
        }
      }
    }

    final md = MusicDlBridge.instance;
    final mdSnapshot = md.governanceSnapshot;
    final yunduCodes =
        _yunduSources.map(XySourceLabels.yunduSourceTag).toSet().toList()
          ..sort();
    final totalOk = lxOk + mdSnapshot.successes;
    final totalFail = lxFail + mdSnapshot.failures;
    final yunduEnabled = md.isEnabled
        ? _yunduSources.where(md.isSourceEnabled).length
        : 0;
    final totalSources = scripts.length + _yunduSources.length;
    final enabledSources = svc.enabledScripts.length + yunduEnabled;

    return Scaffold(
      appBar: ScrollAwareAppBar(
        tabId: 'lin_sources',
        title: '洛林音源',
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: _loading ? null : _refresh,
          ),
        ],
      ),
      body: ContentWidth(
        maxWidth: AppLayout.readableMaxWidth,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.hub_outlined, color: cs.primary),
                                const SizedBox(width: 8),
                                const Expanded(
                                  child: Text(
                                    '洛林音源 · 统一总览',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '搜索并列：落雪源 / 云渡源同级展示；取链调度：落雪优先，落雪失败后由云渡补位。',
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurfaceVariant,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                _metric(cs, '音源总数', totalSources.toString()),
                                _metric(cs, '已启用', enabledSources.toString()),
                                _metric(
                                  cs,
                                  '统一成功率',
                                  _rateText(totalOk, totalOk + totalFail),
                                ),
                                _metric(
                                  cs,
                                  '累计请求',
                                  (totalOk + totalFail).toString(),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '统一口径：落雪 + 云渡 · 成功 $totalOk / 失败 $totalFail',
                              style: TextStyle(
                                fontSize: 11,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SettingsGroupHeadingLike('洛林音源的音源'),
                  _sourceCard(
                    cs,
                    icon: Icons.ac_unit_outlined,
                    title: '落雪音源',
                    subtitle:
                        '${scripts.length} 个脚本 · ${svc.enabledScripts.length} 个启用 · 成功率 ${_rateText(lxOk, lxOk + lxFail)}',
                    tags: lxPlatforms.map(XySourceLabels.lxTag).toSet().toList()
                      ..sort(),
                    primaryLabel: '进入落雪音源',
                    onPrimary: () => _open('/luoxue_source'),
                    secondaryLabel: '落雪治理',
                    onSecondary: () => _open('/lin_governance'),
                  ),
                  _sourceCard(
                    cs,
                    icon: Icons.cloud_queue_outlined,
                    title: '云渡音源',
                    subtitle:
                        '${_engineLabel(md.engineId)} · ${md.isEnabled ? '已启用' : '未启用'} · ${_yunduSources.length} 个可用源 · ${md.canManageSources ? '已启用 $yunduEnabled 个' : '服务端托管'} · 成功率 ${_rateText(mdSnapshot.successes, mdSnapshot.attempts)}',
                    tags: yunduCodes,
                    primaryLabel: '进入云渡音源',
                    onPrimary: () => _open('/yundu_source'),
                    secondaryLabel: '云渡治理',
                    onSecondary: () => _open('/yundu_governance'),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: Text(
                      '洛林音源统一汇总两个子音源的音源数量与请求结果；落雪治理、云渡治理分别在各自的二级页面中独立展示。',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _metric(ColorScheme cs, String label, String value) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: cs.primary,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10)),
      ],
    ),
  );

  Widget _sourceCard(
    ColorScheme cs, {
    required IconData icon,
    required String title,
    required String subtitle,
    required List<String> tags,
    required String primaryLabel,
    required VoidCallback onPrimary,
    required String secondaryLabel,
    required VoidCallback onSecondary,
  }) {
    final uniqueTags = tags.where((e) => e.isNotEmpty).toSet().toList()..sort();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  color: cs.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
              if (uniqueTags.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final tag in uniqueTags.take(10))
                      Chip(
                        label: Text(tag),
                        visualDensity: VisualDensity.compact,
                        labelStyle: const TextStyle(fontSize: 11),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: onPrimary,
                    child: Text(primaryLabel),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: onSecondary,
                    child: Text(secondaryLabel),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 简单的分组标题占位，避免让本页依赖落雪音源池页面的私有分组组件。
class SettingsGroupHeadingLike extends StatelessWidget {
  const SettingsGroupHeadingLike(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 14, AppSpacing.lg, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
