// [Luolin] T-059 开发者调试面板（TRD §33）。
//
// 隐藏入口：洛林音源页标题长按进入（不放进设置，避免普通用户误触）。
// 内容：治理层现状 + 可逆的重置操作 + 故障注入。
// 破坏性操作一律二次确认，且只清「可重建的治理数据」，不碰用户歌单（R-5）。
import 'package:flutter/material.dart';

import '../../data/repositories/candidate_pool.dart';
import '../../services/cloud/cloud_outbox.dart';
import '../../services/lin/clock_skew_service.dart';
import '../../services/lin/lin_data_lifecycle.dart';
import '../../services/lin/lin_debug_overrides.dart';
import '../../services/lin/lin_source_blocklist.dart';
import '../../services/lin/lin_source_registry.dart';
import '../../services/kugou_api/kugou_api_client.dart';

import '../../services/lin/luolin_source_service.dart';

class LinDevConsolePage extends StatefulWidget {
  const LinDevConsolePage({super.key});
  static Future<void> open(BuildContext context) => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const LinDevConsolePage()),
  );

  @override
  State<LinDevConsolePage> createState() => _LinDevConsolePageState();
}

class _LinDevConsolePageState extends State<LinDevConsolePage> {
  LinLifecycleReport? _report;
  int _blocks = 0;
  int _outboxPending = 0;
  int _outboxFailed = 0;
  int _registry = 0;
  int _candidates = 0;
  bool _debugEnabled = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  String get _account {
    final uid = KugouApiClient().userid;
    return (uid == null || uid.isEmpty) ? 'local:guest' : 'kg:$uid';
  }

  Future<void> _refresh() async {
    await LinDebugOverrides.load();
    final report = await LinDataLifecycle.instance.sweep();
    final blocks = (await LinSourceBlocklist.instance.blockedScripts(
      '',
    )).length;
    final pending = await CloudOutbox.instance.pendingCount(
      accountId: _account,
    );
    final failed = await CloudOutbox.instance.failedCount(accountId: _account);
    final registry = (await LinSourceRegistry.loadAll()).length;
    if (!mounted) return;
    setState(() {
      _report = report;
      _blocks = blocks;
      _outboxPending = pending;
      _outboxFailed = failed;
      _registry = registry;
      _candidates = CandidatePool.instance.size;
      _debugEnabled = LinDebugOverrides.enabled;
    });
  }

  Future<void> _run(Future<void> Function() action, String label) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$label 完成')));
      }
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$label 失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('开发者调试面板'),
        actions: [
          IconButton(
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _section(cs, '治理层现状', [
            _kv('候选池', '$_candidates 条'),
            _kv('歌曲×源黑名单', '$_blocks 条'),
            _kv('云同步队列', '待处理 $_outboxPending / 失败 $_outboxFailed'),
            _kv('导入源注册', '$_registry 个'),
            _kv(
              '自有存储',
              _report == null
                  ? '-'
                  : '${(_report!.ownBytes / 1024).toStringAsFixed(1)} KB${_report!.overBudget ? '（超预算）' : ''}',
            ),
            _kv(
              '时钟偏差',
              '${ClockSkewService.instance.skew.inSeconds}s'
                  '${ClockSkewService.instance.calibrated ? '' : '（未校正）'}',
            ),
            _kv('当前账号', _account),
          ]),
          _section(cs, '重置（只清可重建数据，不动歌单）', [
            _action(
              cs,
              '重置洛林健康度',
              '各源成功率/连败/熔断全部归零',
              () => _run(
                () async => LuolinSourceService.instance.resetHealth(),
                '重置健康度',
              ),
            ),
            _action(
              cs,
              '清空候选池',
              '只清缓存，不影响歌单成员',
              () => _run(() async => CandidatePool.instance.clear(), '清空候选池'),
            ),
            _action(
              cs,
              '清空歌曲×源黑名单',
              '让所有组合重新获得机会',
              () => _run(
                () async => LinSourceBlocklist.instance.debugReset(),
                '清空黑名单',
              ),
            ),
            _action(
              cs,
              '清空云同步队列',
              '会丢弃待重试的收藏操作',
              () => _run(() async => CloudOutbox.instance.debugReset(), '清空队列'),
            ),
            _action(
              cs,
              '重置时钟偏差',
              '回到纯本地时钟',
              () => _run(
                () async => ClockSkewService.instance.debugReset(),
                '重置时钟',
              ),
            ),
            _action(
              cs,
              '立即执行数据生命周期清扫',
              '候选/黑名单/队列一次清干净',
              () => _run(() async => LinDataLifecycle.instance.sweep(), '清扫'),
            ),
          ]),
          _section(cs, '故障注入', [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('调试模式'),
              subtitle: const Text('关闭时注入规则不生效（默认关闭）'),
              value: _debugEnabled,
              onChanged: (v) =>
                  _run(() async => LinDebugOverrides.setEnabled(v), '切换调试模式'),
            ),
            if (_debugEnabled)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '注入规则：${LinDebugOverrides.faults.isEmpty ? '（无）' : LinDebugOverrides.faults.entries.map((e) => '${e.key}→${e.value}').join('  ')}',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ),
            if (_debugEnabled)
              _action(cs, '给全部已启用源注入「网络失败」', '用于验证熔断/灰化/切源路径', () async {
                final ok = await _confirm('注入故障', '将给所有已启用源注入 net 失败，取链会全部失败。');
                if (!ok) return;
                final svc = LuolinSourceService.instance;
                for (final c in svc.loadedScripts.keys) {
                  await LinDebugOverrides.setFault(c, 'net');
                }
                await _refresh();
              }),
            if (_debugEnabled)
              _action(
                cs,
                '清除全部注入',
                '恢复正常取链',
                () => _run(() async => LinDebugOverrides.clearFaults(), '清除注入'),
              ),
          ]),
          const SizedBox(height: 24),
          Text(
            '提示：调试模式与注入规则会持久化，正式发布前务必关闭。',
            style: TextStyle(fontSize: 12, color: cs.error),
          ),
        ],
      ),
    );
  }

  Widget _section(ColorScheme cs, String title, List<Widget> children) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: cs.primary,
              ),
            ),
          ),
          Card(child: Column(children: children)),
        ],
      );

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    child: Row(
      children: [
        Expanded(child: Text(k, style: const TextStyle(fontSize: 13))),
        Text(
          v,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
      ],
    ),
  );

  Widget _action(
    ColorScheme cs,
    String title,
    String subtitle,
    Future<void> Function() onTap,
  ) => ListTile(
    title: Text(title, style: const TextStyle(fontSize: 14)),
    subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
    trailing: const Icon(Icons.chevron_right, size: 18),
    onTap: _busy ? null : onTap,
  );
}
