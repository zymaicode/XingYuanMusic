// [Luolin] F-015 全源可用性面板（只读视图，PRD F-015）
// 只读：不修改成员、不合并成员。探测由用户点刷新触发，resolve 内部已含 LinUrlProbe。
// 铁律 10（可逆）：删除本文件 + 移除路由/入口即回到原状。

import 'package:flutter/material.dart';

import '../../services/lin/luolin_source_service.dart';
import '../../services/lin/lin_alive_state_machine.dart';

class LinSourceHealthPage extends StatefulWidget {
  const LinSourceHealthPage({super.key});
  @override
  State<LinSourceHealthPage> createState() => _LinSourceHealthPageState();
}

class _LinSourceHealthPageState extends State<LinSourceHealthPage> {
  bool _checking = false;
  final Map<String, String> _liveStatus = {};

  static const _sampleHash = 'B3A52A7A958BF0AED0EBFBA2E9A818B7';
  static const _sampleInfo = <String, dynamic>{
    'name': '晴天',
    'singer': '周杰伦',
    'source': 'kg',
    'songmid': '004Z8Ili0BI8Ym',
    'hash': _sampleHash,
  };

  Future<void> _runCheck() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _liveStatus.clear();
    });
    final svc = LuolinSourceService.instance;
    final ids = svc.loadedScripts.keys.toList();
    for (final id in ids) {
      final caps = svc.loadedScripts[id];
      final cap = caps == null ? null : caps['kg'];
      if (cap is! Map) {
        _liveStatus[id] = '不支持 kg';
        continue;
      }
      final types = <String, dynamic>{
        '128k': {'hash': _sampleHash},
      };
      try {
        final res = await svc.resolve(
          platform: 'kg',
          musicInfo: {..._sampleInfo, 'types': types, '_types': types},
          quality: '128k',
        );
        _liveStatus[id] = res.ok
            ? 'OK 可播 (${res.elapsedMs}ms)'
            : 'FAIL ${res.failureDetail ?? res.failure?.name ?? ''}';
      } catch (e) {
        final s = e.toString();
        _liveStatus[id] = 'FAIL ' + (s.length > 50 ? s.substring(0, 50) : s);
      }
      if (!mounted) return;
      setState(() {});
    }
    if (mounted)
      setState(() {
        _checking = false;
      });
  }

  /// [Luolin] T-012 保活状态分布条：统计所有已评估成员的 A/B/C/D 数量。
  Widget _buildAliveSummary(ThemeData theme) {
    final sm = LinAliveStateMachine.instance;
    // 通过 levelOf 遍历已知成员需要暴露 key；这里用事件规模近似展示——
    // 无成员时提示，避免误显示 0。改为读一个公开的 levelCounts。
    final counts = sm.levelCounts;
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withValues(
            alpha: 0.5,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: total == 0
            ? Text('保活状态：暂无已评估成员（点播洛林歌曲后显示）', style: theme.textTheme.bodySmall)
            : Text(
                '保活状态 · 共 $total 首：'
                'A稳定 ${counts[LinAliveLevel.a] ?? 0} · '
                'B关注 ${counts[LinAliveLevel.b] ?? 0} · '
                'C失联 ${counts[LinAliveLevel.c] ?? 0} · '
                'D待确认 ${counts[LinAliveLevel.d] ?? 0}',
                style: theme.textTheme.bodySmall,
              ),
      ),
    );
  }

  /// [Luolin] F-016 一键全源体检汇总：统计实测 OK/FAIL 数。

  Widget _buildCheckSummary(ThemeData theme) {
    final ok = _liveStatus.values.where((s) => s.startsWith('OK')).length;

    final fail = _liveStatus.values.where((s) => s.startsWith('FAIL')).length;

    final total = _liveStatus.length;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),

      child: Row(
        children: [
          Expanded(
            child: Text(
              total == 0
                  ? '一键全源体检：点右上刷新开始'
                  : '一键全源体检：可播 ' +
                        ok.toString() +
                        ' / 失败 ' +
                        fail.toString() +
                        ' / 共 ' +
                        total.toString(),

              style: theme.textTheme.bodySmall,
            ),
          ),

          FilledButton.tonal(
            onPressed: _checking ? null : _runCheck,

            child: Text(_checking ? '体检中…' : '一键体检'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final svc = LuolinSourceService.instance;
    final scripts = svc.loadedScripts;
    return Scaffold(
      appBar: AppBar(
        title: const Text('全源可用性'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '重新体检',
            onPressed: _checking ? null : _runCheck,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              '只读视图：展示各洛林源的声明能力与健康度。点右上刷新用样本歌曲逐源实测。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          // [Luolin] T-012 保活状态分布（成员级 A/B/C/D）
          _buildAliveSummary(theme),
          // [Luolin] F-016 一键全源体检汇总
          _buildCheckSummary(theme),
          if (_checking) const LinearProgressIndicator(),
          Expanded(
            child: scripts.isEmpty
                ? const Center(child: Text('暂无已加载的洛林源'))
                : ListView.builder(
                    itemCount: scripts.length,
                    itemBuilder: (context, i) {
                      final id = scripts.keys.elementAt(i);
                      final caps = scripts[id]!;
                      final platforms = caps.keys.join(' / ');
                      final hKg = svc.healthOf(id, 'kg');
                      final rate = (hKg.successRate * 100).toStringAsFixed(0);
                      final live = _liveStatus[id] ?? '未验证';
                      final circuit = hKg.isOpen ? ' [熔断中]' : '';
                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: ListTile(
                          title: Text(
                            id.replaceFirst('builtin:', ''),
                            maxLines: 1,
                          ),
                          subtitle: Text(
                            '平台: $platforms\n健康度(kg): $rate%$circuit\n实测: $live',
                          ),
                          isThreeLine: true,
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
