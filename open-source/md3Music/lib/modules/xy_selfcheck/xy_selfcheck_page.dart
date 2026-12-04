import 'dart:convert';

import 'package:flutter/material.dart';

import '../../services/lin/lin_runtime.dart';
import '../../services/xy_source/xy_source_manager.dart';
import '../../services/xy_source/xy_source_updater.dart';

/// [XY] 落雪运行时自检页（最小验证）
///
/// 目的：验证 WebView 能否承载落雪 lx.* 注入面并跑通一个源脚本。
///
/// 这不是正式 UI —— 正式 UI 由 md3Music 提供，本页仅用于开发期验证。
class XySelfCheckPage extends StatefulWidget {
  const XySelfCheckPage({super.key});

  @override
  State<XySelfCheckPage> createState() => _XySelfCheckPageState();
}

class _XySelfCheckPageState extends State<XySelfCheckPage> {
  final List<String> _logs = [];
  bool _busy = false;
  String _status = '未开始';

  void _log(String s) {
    if (!mounted) return;
    setState(() {
      _logs.add('[${DateTime.now().toIso8601String().substring(11, 19)}] $s');
    });
  }

  Future<void> _run(String label, Future<void> Function() body) async {
    if (_busy) return;
    setState(() => _busy = true);
    _log('=== $label ===');
    try {
      await body();
      _log('✅ $label 完成');
    } catch (e, st) {
      _log('❌ $label 失败: $e');
      _log(st.toString().split('\n').take(3).join('\n'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _step1Ready() async {
    final rt = LinRuntime.instance;
    _log('初始化 WebView 运行时...');
    await rt.ensureReady();
    _log('运行时就绪: isReady=${rt.isReady}');
    final deps = await rt.checkDeps();
    _log('依赖检查: ${jsonEncode(deps)}');
  }

  Future<void> _step2LoadScript() async {
    final rt = LinRuntime.instance;
    final script = await DefaultAssetBundle.of(
      context,
    ).loadString('assets/lin/sources/helloworld.js');
    _log('脚本长度: ${script.length} 字符');
    final r = await rt.loadScript(
      'helloworld',
      script,
      info: {'name': 'helloworld', 'version': '1.0.0'},
    );
    _log('loadScript: ${jsonEncode(r)}');
  }

  Future<void> _step3Init() async {
    final rt = LinRuntime.instance;
    final r = await rt.init('helloworld');
    _log('init: ${jsonEncode(r)}');
  }

  Future<void> _step4Search() async {
    final rt = LinRuntime.instance;
    final r = await rt.search('kg', '周杰伦', page: 1, limit: 3);
    final s4 = jsonEncode(r);
    _log('search 结果: ${s4.length > 500 ? s4.substring(0, 500) : s4}');
  }

  /// 5. 自更新：从上游拉取全部源
  Future<void> _step5Update() async {
    _log('拉取上游源列表（${XySourceUpdater.sources.length} 个）...');
    for (final e in XySourceUpdater.sources.entries) {
      _log('  · ${e.key}');
    }
    final n = await XySourceUpdater.instance.refreshAll(force: true);
    _log('更新完成: $n / ${XySourceUpdater.sources.length}');
    final cached = await XySourceManager.instance.cachedNames();
    _log('本地缓存: ${cached.join(", ")}');
  }

  /// 6. 加载真实社区源
  Future<void> _step6RealSource() async {
    final rt = LinRuntime.instance;
    const name = 'xinghai';
    final script = await XySourceManager.instance.load(name);
    if (script == null) {
      _log('❌ $name 脚本不可得');
      return;
    }
    _log('$name 脚本长度: ${script.length}');
    final r = await rt.loadScript(
      name,
      script,
      info: {'name': name, 'version': '1'},
    );
    _log('loadScript: ${jsonEncode(r)}');
    final i = await rt.init(name);
    final is0 = jsonEncode(i);
    _log('init: ${is0.length > 800 ? is0.substring(0, 800) : is0}');
  }

  /// 7. 用真实源搜索
  Future<void> _step7RealSearch() async {
    final rt = LinRuntime.instance;
    final r = await rt.search('kg', '周杰伦', page: 1, limit: 3);
    final s = jsonEncode(r);
    _log('search: ${s.length > 900 ? s.substring(0, 900) : s}');
  }

  /// 8. 取址（核心验证）
  Future<void> _step8MusicUrl() async {
    final rt = LinRuntime.instance;
    final r = await rt.search('kg', '晴天 周杰伦', page: 1, limit: 1);
    final list = (r['data']?['list'] as List?) ?? [];
    if (list.isEmpty) {
      _log('❌ 搜索无结果，无法取址');
      return;
    }
    final song = list.first as Map;
    _log('候选: ${song['name']} - ${song['singer']}');
    // 落雪 dispatch 格式（core/init/userApi/index.ts:94-103）：
    //   data: { source, action: 'musicUrl', info: { type, musicInfo } }
    final res = await rt.dispatch('xinghai', {
      'source': 'kg',
      'action': 'musicUrl',
      'info': {'type': '320k', 'musicInfo': song},
    });
    final s = jsonEncode(res);
    _log('取址结果: ${s.length > 700 ? s.substring(0, 700) : s}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('XY 运行时自检')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              '状态: $_status',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(
                onPressed: _busy ? null : () => _run('1. 运行时初始化', _step1Ready),
                child: const Text('1 初始化'),
              ),
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run('2. 加载脚本', _step2LoadScript),
                child: const Text('2 加载脚本'),
              ),
              FilledButton(
                onPressed: _busy ? null : () => _run('3. init 源', _step3Init),
                child: const Text('3 init'),
              ),
              FilledButton(
                onPressed: _busy ? null : () => _run('4. 搜索', _step4Search),
                child: const Text('4 搜索'),
              ),
              FilledButton(
                onPressed: _busy ? null : () => _run('5. 自更新', _step5Update),
                child: const Text('5 自更新'),
              ),
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run('6. 真实源', _step6RealSource),
                child: const Text('6 真实源'),
              ),
              FilledButton(
                onPressed: _busy
                    ? null
                    : () => _run('7. 真实搜索', _step7RealSearch),
                child: const Text('7 真实搜索'),
              ),
              FilledButton(
                onPressed: _busy ? null : () => _run('8. 取址', _step8MusicUrl),
                child: const Text('8 取址'),
              ),
            ],
          ),
          const Divider(),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(8),
              itemCount: _logs.length,
              itemBuilder: (c, i) => SelectableText(
                _logs[i],
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                TextButton(
                  onPressed: () => setState(_logs.clear),
                  child: const Text('清空'),
                ),
                const Spacer(),
                Text('${_logs.length} 行'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
