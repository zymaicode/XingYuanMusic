import 'dart:convert';

import 'package:flutter/material.dart';

import '../../services/lin/lin_runtime.dart';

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
    final script = await DefaultAssetBundle.of(context)
        .loadString('assets/lin/sources/helloworld.js');
    _log('脚本长度: ${script.length} 字符');
    final r = await rt.loadScript('helloworld', script, info: {'name': 'helloworld', 'version': '1.0.0'});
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
    _log('search 结果: ${jsonEncode(r).substring(0, 500)}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('XY 运行时自检')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('状态: $_status', style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton(onPressed: _busy ? null : () => _run('1. 运行时初始化', _step1Ready), child: const Text('1 初始化')),
              FilledButton(onPressed: _busy ? null : () => _run('2. 加载脚本', _step2LoadScript), child: const Text('2 加载脚本')),
              FilledButton(onPressed: _busy ? null : () => _run('3. init 源', _step3Init), child: const Text('3 init')),
              FilledButton(onPressed: _busy ? null : () => _run('4. 搜索', _step4Search), child: const Text('4 搜索')),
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
                TextButton(onPressed: () => setState(_logs.clear), child: const Text('清空')),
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
