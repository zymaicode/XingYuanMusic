import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/layout/page_layout.dart';
import '../../core/theme/app_dimens.dart';
import '../../services/musicdl/musicdl_bridge.dart';
import '../../services/xy_governance/xy_source_labels.dart';

/// 云渡音源二级页面：展示当前 B/C 引擎与可用源，并进入云渡自己的治理页。
class YunduSourcePage extends StatefulWidget {
  const YunduSourcePage({super.key});

  @override
  State<YunduSourcePage> createState() => _YunduSourcePageState();
}

class _YunduSourcePageState extends State<YunduSourcePage> {
  bool _loading = true;
  List<String> _sources = const <String>[];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    var sources = const <String>[];
    final bridge = MusicDlBridge.instance;
    if (bridge.isEnabled) {
      try {
        sources = await bridge.sources().timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _sources = sources;
      _loading = false;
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

  Future<void> _openGovernance() async {
    await Navigator.of(context, rootNavigator: true)
        .pushNamed('/yundu_governance');
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bridge = MusicDlBridge.instance;
    final snap = bridge.governanceSnapshot;
    final engineLabel = _engineLabel(bridge.engineId);
    final rate = snap.attempts == 0
        ? '—'
        : '${(snap.successRate * 100).round()}%';

    return Scaffold(
      appBar: AppBar(
        title: const Text('云渡音源'),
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
                                Icon(Icons.cloud_queue_outlined, color: cs.primary),
                                const SizedBox(width: 8),
                                const Expanded(
                                  child: Text(
                                    '云渡音源',
                                    style: TextStyle(
                                      fontSize: 17,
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
                            const SizedBox(height: 10),
                            Text(
                              '$engineLabel · ${_sources.length} 个可用源',
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '云渡是洛林音源的第二级补位音源：只在落雪音源取链失败后触发。云渡只解析播放地址，不改变歌曲版本，并按实际返回音质展示。',
                              style: TextStyle(
                                fontSize: 12,
                                color: cs.onSurfaceVariant,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: _stat(cs, '成功', snap.successes.toString()),
                                ),
                                Expanded(
                                  child: _stat(cs, '失败', snap.failures.toString()),
                                ),
                                Expanded(
                                  child: _stat(cs, '成功率', rate),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _sectionTitle(context, '云渡的可用源'),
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
                                Tooltip(
                                  message: source,
                                  child: Chip(
                                    label: Text(
                                      XySourceLabels.yunduSourceTag(source),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    labelStyle: const TextStyle(fontSize: 11),
                                  ),
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                    ),
                    child: Card(
                      child: ListTile(
                        leading: const Icon(Icons.hub_outlined),
                        title: const Text('云渡治理'),
                        subtitle: const Text('查看云渡自身的请求成功率、平均耗时与源统计'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _openGovernance,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    child: Text(
                      '说明：云渡的治理数据独立于落雪治理层；落雪音源自身的音源池、健康度、候选池和调度决策在「落雪音源 → 落雪治理」中查看。',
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

  Widget _sectionTitle(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          12,
          AppSpacing.lg,
          8,
        ),
        child: Text(
          text,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
      );

  Widget _stat(ColorScheme cs, String label, String value) => Column(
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
      );
}
