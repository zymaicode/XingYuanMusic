import 'package:flutter/material.dart';

import '../../services/lin/luolin_source_bootstrap.dart';
import '../../services/lin/luolin_source_service.dart';
import '../../services/lin/lin_probe_all_service.dart';

/// [XY] 音源治理视图
///
/// ## 全面复用 ll music
///
/// 本项目与 ll music 同源同构，本页数据源全部来自其 `lib/services/lin/`：
///
/// | 数据 | 来源 |
/// | --- | --- |
/// | 健康度矩阵 | `LuolinSourceService.healthSnapshot()` |
/// | 已装载源 | `LuolinSourceBootstrap` |
/// | 一键探测 | `LinProbeAllService` |
///
/// 我此前自研的 XyHealthMatrix / XyResolveTracer 已删除，
/// 它们的职责由 ll music 的对应实现承担。
class XyGovernanceView extends StatefulWidget {
  const XyGovernanceView({super.key});

  @override
  State<XyGovernanceView> createState() => _XyGovernanceViewState();
}

class _XyGovernanceViewState extends State<XyGovernanceView> {
  List<LinHealthSnapshot> _snapshots = const [];
  bool _loading = true;
  bool _probing = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      await LuolinSourceBootstrap.instance.loadAllEnabled();
      final s = LuolinSourceService.instance.healthSnapshot();
      if (mounted) {
        setState(() {
          _snapshots = s;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _probeAll() async {
    setState(() => _probing = true);
    try {
      await LinProbeAllService.instance.probeAll();
      await _refresh();
    } catch (_) {
    } finally {
      if (mounted) setState(() => _probing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('音源治理'),
        actions: [
          IconButton(
            onPressed: _probing ? null : _probeAll,
            icon: _probing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.network_check, size: 20),
            tooltip: '一键探测',
          ),
          IconButton(
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh, size: 20),
            tooltip: '刷新',
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                _buildSummary(cs),
                const SizedBox(height: 12),
                if (_snapshots.isEmpty)
                  _buildEmpty(cs)
                else
                  ..._snapshots.map((s) => _buildRow(cs, s)),
              ],
            ),
    );
  }

  Widget _buildSummary(ColorScheme cs) {
    final total = _snapshots.length;
    final cooled = _snapshots.where((s) => s.isOpen).length;
    final avg = total == 0
        ? 0.0
        : _snapshots.map((s) => s.successRate).reduce((a, b) => a + b) / total;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            _stat(cs, '组合', total.toString()),
            _stat(cs, '平均成功率', (avg * 100).toStringAsFixed(0) + '%'),
            _stat(cs, '冷却中', cooled.toString()),
          ],
        ),
      ),
    );
  }

  Widget _stat(ColorScheme cs, String label, String value) {
    return Expanded(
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
  }

  Widget _buildEmpty(ColorScheme cs) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(Icons.info_outline, color: cs.outline),
            const SizedBox(height: 8),
            const Text(
              '暂无健康度记录。播放几首歌后这里会显示各源各平台的统计。',
              style: TextStyle(fontSize: 11),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRow(ColorScheme cs, LinHealthSnapshot s) {
    final rate = s.successRate;
    final color = s.isOpen
        ? Colors.red
        : rate >= 0.8
        ? Colors.green
        : rate >= 0.5
        ? Colors.orange
        : Colors.red;

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 108,
            child: Text(
              s.scriptId + '/' + s.platform,
              style: const TextStyle(fontSize: 11),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: Text(
              (rate * 100).toStringAsFixed(0) +
                  '%  (' +
                  s.totalOk.toString() +
                  '/' +
                  (s.totalOk + s.totalFail).toString() +
                  ')' +
                  (s.isOpen ? '  冷却中' : '') +
                  (s.needsRevalidation ? '  待验证' : ''),
              style: const TextStyle(fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }
}
