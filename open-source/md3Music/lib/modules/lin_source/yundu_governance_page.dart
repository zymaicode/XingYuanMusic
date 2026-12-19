import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/layout/page_layout.dart';
import '../../core/services/xy_event.dart';
import '../../core/theme/app_dimens.dart';
import '../../services/musicdl/musicdl_bridge.dart';
import '../../services/xy_governance/xy_source_labels.dart';

/// 云渡音源自己的治理层。
///
/// 与落雪治理页分开：这里只展示云渡引擎的源、成功/失败、耗时和成功率。
class YunduGovernancePage extends StatefulWidget {
  const YunduGovernancePage({super.key});

  @override
  State<YunduGovernancePage> createState() => _YunduGovernancePageState();
}

class _YunduGovernancePageState extends State<YunduGovernancePage> {
  bool _loading = true;
  List<String> _sources = const <String>[];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final sw = Stopwatch()..start();
    if (mounted) setState(() => _loading = true);
    var sources = const <String>[];
    final bridge = MusicDlBridge.instance;
    try {
      await bridge.loadPreferences();
    } catch (_) {}
    if (bridge.hasEngine) {
      try {
        sources = await bridge.sources().timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _sources = sources;
      _loading = false;
    });
    final snap = bridge.governanceSnapshot;
    XyEvent.log('yundu.governance.load', {
      'engine': bridge.engineId,
      'sources': sources.length,
      'attempts': snap.attempts,
      'successes': snap.successes,
      'failures': snap.failures,
      'ms': sw.elapsedMilliseconds,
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

  String _fmtTime(DateTime? t) {
    if (t == null) return '暂无';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bridge = MusicDlBridge.instance;
    final snap = bridge.governanceSnapshot;
    final rate = snap.attempts == 0
        ? '—'
        : '${(snap.successRate * 100).round()}%';
    final sourceStats = snap.sources.values.toList()
      ..sort((a, b) => b.successes.compareTo(a.successes));

    return Scaffold(
      appBar: AppBar(
        title: const Text('云渡治理'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: _loading ? null : _load,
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
                                Icon(
                                  Icons.health_and_safety_outlined,
                                  color: cs.primary,
                                ),
                                const SizedBox(width: 8),
                                const Expanded(
                                  child: Text(
                                    '云渡治理快照',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                Chip(
                                  label: Text(bridge.isEnabled ? '已启用' : '未启用'),
                                  visualDensity: VisualDensity.compact,
                                  labelStyle: const TextStyle(fontSize: 11),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${_engineLabel(bridge.engineId)} · ${_sources.length} 个可用源',
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                _metric(cs, '请求总数', snap.attempts.toString()),
                                _metric(cs, '成功', snap.successes.toString()),
                                _metric(cs, '失败', snap.failures.toString()),
                                _metric(cs, '成功率', rate),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '平均耗时 ${snap.averageMs} ms · 最近成功 ${_fmtTime(snap.lastSuccessAt)} · 最近失败 ${_fmtTime(snap.lastFailureAt)}',
                              style: TextStyle(
                                fontSize: 11,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '云渡治理数据独立于落雪治理层，只统计本进程内云渡补位请求。',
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
                  _sectionTitle(context, '云渡源'),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: _sources.isEmpty
                        ? Text(
                            bridge.isEnabled
                                ? '当前没有返回可用源'
                                : '当前构建未启用云渡音源（MUSICDL_ENGINE=disabled）',
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurfaceVariant,
                            ),
                          )
                        : Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final source in _sources)
                                Chip(
                                  label: Text(
                                    XySourceLabels.yunduSourceTag(source),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  labelStyle: const TextStyle(fontSize: 11),
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 6),
                  _sectionTitle(context, '源成功统计'),
                  if (sourceStats.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                      ),
                      child: Text(
                        '暂无云渡成功记录。落雪取链失败后由云渡补位，成功解析后这里会出现统计。',
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                          height: 1.5,
                        ),
                      ),
                    )
                  else
                    ...sourceStats.map(
                      (m) => ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          radius: 18,
                          child: Text(
                            XySourceLabels.yunduTag(m.platform),
                            style: const TextStyle(fontSize: 9),
                          ),
                        ),
                        title: Text(
                          '${XySourceLabels.yunduTag(m.platform)} · ${m.source}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '成功 ${m.successes} 次 · 平均 ${m.averageMs} ms · 最近成功 ${_fmtTime(m.lastSuccessAt)}',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                  _sectionTitle(context, '治理规则'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    child: Text(
                      '· 云渡与落雪并列展示搜索结果；取链时落雪优先，落雪失败后由云渡补位。\n'
                      '· 只解析播放地址，不改变歌曲版本与歌手匹配规则。\n'
                      '· 按实际返回音质展示，不虚标音质。\n'
                      '· 同曲同音质的并发云渡请求会合并，避免重复访问上游。\n'
                      '· 云渡治理数据与落雪治理数据分开显示；洛林音源页只显示合计和统一口径。',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                        height: 1.7,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 14, AppSpacing.lg, 8),
    child: Text(
      text,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
    ),
  );

  Widget _metric(ColorScheme cs, String label, String value) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: cs.primary,
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10)),
      ],
    ),
  );
}
