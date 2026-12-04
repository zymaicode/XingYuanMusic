import 'dart:convert';

import 'package:flutter/material.dart';

import '../../services/lin/lin_runtime.dart';
import '../../services/xy_governance/xy_candidate_pool.dart';
import '../../services/xy_governance/xy_health_matrix.dart';
import '../../services/xy_governance/xy_scheduler.dart';
import '../../services/xy_source/xy_source_manager.dart';
import '../../services/xy_source/xy_source_updater.dart';

/// [XY] 治理层验证页
///
/// 验证三件事：
///   1. 候选池去重（多源结果合并成一条）
///   2. 健康度矩阵打分
///   3. 智能调度（按健康度依次尝试）
class XyGovernancePage extends StatefulWidget {
  const XyGovernancePage({super.key});

  @override
  State<XyGovernancePage> createState() => _XyGovernancePageState();
}

class _XyGovernancePageState extends State<XyGovernancePage> {
  final List<String> _logs = [];
  bool _busy = false;
  String _phase = '空闲';

  @override
  void initState() {
    super.initState();
    // [XY] 开发期：进入页面自动跑一次，避免 adb 点击坐标不准
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) _run();
    });
  }

  static const _keyword = '晴天 周杰伦';
  static const _quality = '320k';

  void _log(String s) {
    if (!mounted) return;
    final ts = DateTime.now().toIso8601String().substring(11, 19);
    setState(() => _logs.add('[' + ts + '] ' + s));
  }

  Future<void> _run() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _phase = '运行中';
    });

    try {
      final rt = LinRuntime.instance;
      final pool = XyCandidatePool();
      final health = XyHealthMatrix.instance;

      _log('=== 1. 初始化 ===');
      await rt.ensureReady();
      _log('运行时就绪');

      // 只测已知可靠的源
      final sources = ['huibq', 'fish', 'xinghai'];
      _log('=== 2. 多源搜索，灌入候选池 ===');

      for (final name in sources) {
        if (health.isPoisoned(name)) {
          _log(name + ': 毒源，跳过');
          continue;
        }
        try {
          final script = await XySourceManager.instance.load(name);
          if (script == null) {
            _log(name + ': 脚本不可得');
            continue;
          }
          await rt.loadScript(
            name,
            script,
            info: {'name': name, 'version': '1'},
          );
          final i = await rt.init(name);
          if (i['ok'] != true) {
            _log(name + ': init 失败');
            continue;
          }

          final sr = await rt
              .search('kg', _keyword, page: 1, limit: 5)
              .timeout(
                const Duration(seconds: 25),
                onTimeout: () => <String, dynamic>{'ok': false},
              );
          final list = (sr['data']?['list'] as List?) ?? [];
          _log(name + ': 搜索到 ' + list.length.toString() + ' 条');

          for (final s in list) {
            if (s is Map) {
              pool.add(
                XyCandidate.fromSearch(source: name, platform: 'kg', song: s),
              );
            }
          }
        } catch (e) {
          _log(name + ': 异常 ' + e.toString());
        }
      }

      _log('');
      _log('=== 3. 候选池去重 ===');
      _log('原始候选: ' + pool.candidates.length.toString() + ' 条');
      final groups = pool.group();
      _log('合并后: ' + groups.length.toString() + ' 组（用户看到的结果数）');

      for (final g in groups) {
        _log(
          '  《' +
              g.title +
              '》 - ' +
              g.artist +
              '  候选=' +
              g.candidateCount.toString() +
              '  来源=' +
              g.sources.join(','),
        );
      }

      if (groups.isEmpty) {
        _log('无结果，终止');
        return;
      }

      _log('');
      _log('=== 4. 智能调度取址 ===');
      final target = groups.first;
      _log(
        '目标: 《' +
            target.title +
            '》 候选 ' +
            target.candidateCount.toString() +
            ' 个',
      );

      final result = await XyScheduler.instance.resolve(
        group: target,
        quality: _quality,
        onLog: _log,
      );

      _log('');
      _log('=== 5. 结果 ===');
      if (result.ok) {
        _log('✅ 成功: ' + result.source + '/' + result.platform);
        _log('   耗时: ' + result.elapsedMs.toString() + 'ms');
        final u = result.url!;
        _log('   URL: ' + (u.length > 80 ? u.substring(0, 80) : u));
      } else {
        _log('❌ 失败: ' + (result.failure ?? '未知'));
      }

      _log('');
      _log('=== 6. 健康度矩阵 ===');
      final dump = health.dump();
      for (final line in dump.split('\n')) {
        if (line.trim().isNotEmpty) _log('  ' + line);
      }
    } catch (e, st) {
      _log('❌ 异常: ' + e.toString());
      _log(st.toString().split('\n').take(2).join(' | '));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _phase = '完成';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('XY 治理层验证')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _run,
                icon: const Icon(Icons.account_tree_outlined),
                label: Text(_busy ? '运行中...' : '验证治理层（去重 + 健康度 + 调度）'),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Text(
                  '状态: ' + _phase,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Text(_logs.length.toString() + ' 行'),
              ],
            ),
          ),
          const Divider(height: 8),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: _logs.length,
              itemBuilder: (c, i) => SelectableText(
                _logs[i],
                style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
