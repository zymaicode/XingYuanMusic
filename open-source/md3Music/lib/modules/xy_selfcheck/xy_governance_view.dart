import 'package:flutter/material.dart';

import '../../services/xy_bridge/xy_playback_bridge.dart';
import '../../services/xy_governance/xy_governance_store.dart';
import '../../services/xy_governance/xy_health_matrix.dart';
import '../../services/xy_governance/xy_platforms.dart';
import '../../services/xy_governance/xy_resolve_tracer.dart';

/// [XY] 治理层可视化
///
/// 展示：
///   - 每个源×平台的健康分、成功/失败次数、平均延迟
///   - 熔断冷却状态
///   - 毒源标记
///
/// 用途：
///   1. 用户能看到「哪个源好用」
///   2. 开发者能快速定位问题源
class XyGovernanceView extends StatefulWidget {
  const XyGovernanceView({super.key});

  @override
  State<XyGovernanceView> createState() => _XyGovernanceViewState();
}

class _XyGovernanceViewState extends State<XyGovernanceView> {
  final XyHealthMatrix _health = XyHealthMatrix.instance;
  final XyGovernanceStore _store = XyGovernanceStore.instance;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    await _store.load();
    if (mounted) setState(() {});
  }

  Color _scoreColor(double s) {
    if (s >= 0.8) return Colors.green;
    if (s >= 0.5) return Colors.orange;
    if (s > 0) return Colors.red;
    return Colors.grey;
  }

  String _scoreText(double s) => (s * 100).toStringAsFixed(0) + '%';

  /// 最近取链追踪（诊断用）
  Widget _buildTraceSection() {
    final traces = XyResolveTracer.instance.recent.take(3).toList();
    if (traces.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.timeline, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    '最近取链（' + traces.length.toString() + '）',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ...traces.map((t) {
                final ok = t.ok;
                final label = ok
                    ? (t.finalSource ?? '') + '/' + (t.finalPlatform ?? '')
                    : '失败';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      Icon(
                        ok ? Icons.check_circle : Icons.cancel,
                        size: 13,
                        color: ok ? Colors.green : Colors.red,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          (t.title.isEmpty ? t.songId : t.title) +
                              '  →  ' +
                              label +
                              '  ' +
                              t.totalMs.toString() +
                              'ms  (试' +
                              t.attempts.length.toString() +
                              '次)',
                          style: const TextStyle(fontSize: 10),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dump = _health.dump();
    final lines = dump.split('\n').where((l) => l.trim().isNotEmpty).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('XY 音源治理'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
            tooltip: '刷新',
          ),
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: () async {
              await _store.flush();
              if (mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('已保存')));
              }
            },
            tooltip: '立即保存',
          ),
        ],
      ),
      body: Column(
        children: [
          // 概览卡片
          Padding(
            padding: const EdgeInsets.all(12),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.insights, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          '已装载源: ' +
                              XyPlaybackBridge.instance.loadedSources.length
                                  .toString(),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      XyPlaybackBridge.instance.loadedSources.join(' · '),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // [XY] 最近取链追踪
          _buildTraceSection(),
          const Divider(height: 1),
          Expanded(
            child: lines.isEmpty
                ? const Center(
                    child: Text(
                      '暂无健康度数据\n播放几首歌后会自动积累',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(10),
                    itemCount: lines.length,
                    itemBuilder: (c, i) {
                      final line = lines[i];
                      if (line.startsWith('毒源:')) {
                        return Card(
                          color: Colors.red.shade50,
                          child: ListTile(
                            dense: true,
                            leading: const Icon(Icons.block, color: Colors.red),
                            title: Text(
                              line,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        );
                      }
                      // 格式: 'huibq|kg  91%  ok=1 fail=0 avg=3735ms'
                      final parts = line.split(RegExp(r'\s+'));
                      if (parts.length < 2) {
                        return ListTile(
                          dense: true,
                          title: Text(
                            line,
                            style: const TextStyle(fontSize: 11),
                          ),
                        );
                      }
                      final key = parts[0];
                      final pctStr = parts[1].replaceAll('%', '');
                      final pct = (double.tryParse(pctStr) ?? 0) / 100;
                      final detail = parts.skip(3).join(' ');

                      String platformName = '';
                      if (key.contains('|')) {
                        final pf = key.split('|')[1];
                        platformName = XyPlatforms.displayName(pf);
                      }

                      return Card(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        child: ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: _scoreColor(pct),
                            child: Text(
                              _scoreText(pct),
                              style: const TextStyle(
                                fontSize: 9,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          title: Row(
                            children: [
                              Text(
                                key.split('|')[0],
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (platformName.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.blue.shade50,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    platformName,
                                    style: TextStyle(
                                      fontSize: 9,
                                      color: Colors.blue.shade700,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            detail,
                            style: const TextStyle(fontSize: 10),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
