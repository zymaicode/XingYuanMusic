import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/lin/lin_runtime.dart';
import '../../services/xy_source/xy_source_manager.dart';
import '../../services/xy_source/xy_source_updater.dart';

/// [XY] 多源对比测试页
///
/// 目的：摸清 7 个社区源的真实可用性，为治理层提供数据基础。
/// 对每个源：加载 → init → 搜索 → 逐平台取址 → 记录成功/失败/耗时
class XySourceComparePage extends StatefulWidget {
  const XySourceComparePage({super.key});

  @override
  State<XySourceComparePage> createState() => _XySourceComparePageState();
}

class _Result {
  String source = '';
  bool loaded = false;
  bool inited = false;
  List<String> platforms = [];
  String? searchHit;
  int searchMs = 0;
  final Map<String, String> urlResults = {};
  int okCount = 0;
  int failCount = 0;

  double get health {
    final total = okCount + failCount;
    if (total == 0) return 0;
    return okCount / total;
  }
}

class _XySourceComparePageState extends State<XySourceComparePage> {
  final List<String> _logs = [];
  final List<_Result> _results = [];
  bool _busy = false;

  static const _platforms = ['kg', 'kw', 'tx', 'wy', 'mg'];
  static const _keyword = '晴天 周杰伦';

  void _log(String s) {
    if (!mounted) return;
    final ts = DateTime.now().toIso8601String().substring(11, 19);
    setState(() => _logs.add('[' + ts + '] ' + s));
  }

  Future<void> _runAll() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _results.clear();
    });

    try {
      final rt = LinRuntime.instance;
      _log('初始化运行时...');
      await rt.ensureReady();
      _log('就绪');

      final names = XySourceUpdater.sources.keys.toList();
      _log('测试 ' + names.length.toString() + ' 个源: ' + names.join(', '));

      for (final name in names) {
        final r = _Result()..source = name;
        _log('--- ' + name + ' ---');

        try {
          final script = await XySourceManager.instance.load(name);
          if (script == null) {
            _log('  脚本不可得');
            setState(() => _results.add(r));
            continue;
          }
          final lr = await rt.loadScript(
            name,
            script,
            info: {'name': name, 'version': '1'},
          );
          r.loaded = lr['ok'] == true;
          _log(
            '  加载: ' +
                (r.loaded ? 'ok' : '失败') +
                ' (' +
                script.length.toString() +
                ' 字符)',
          );
        } catch (e) {
          _log('  加载异常: ' + e.toString());
          setState(() => _results.add(r));
          continue;
        }

        try {
          final i = await rt.init(name);
          r.inited = i['ok'] == true;
          final srcs = (i['sources'] as Map?)?.keys.toList() ?? [];
          r.platforms = srcs.map((e) => e.toString()).toList();
          _log(
            '  init: ' +
                (r.inited ? 'ok' : '失败') +
                ', 平台=' +
                r.platforms.join('/'),
          );
        } catch (e) {
          _log('  init 异常: ' + e.toString());
          setState(() => _results.add(r));
          continue;
        }

        Map? song;
        try {
          final sw = Stopwatch()..start();
          final sr = await rt
              .search('kg', _keyword, page: 1, limit: 1)
              .timeout(
                const Duration(seconds: 25),
                onTimeout: () => <String, dynamic>{
                  'ok': false,
                  'error': 'timeout',
                },
              );
          sw.stop();
          r.searchMs = sw.elapsedMilliseconds;
          final list = (sr['data']?['list'] as List?) ?? [];
          if (list.isNotEmpty) {
            song = list.first as Map;
            r.searchHit =
                song['name'].toString() + ' - ' + song['singer'].toString();
            _log(
              '  搜索: ' + r.searchHit! + ' (' + r.searchMs.toString() + 'ms)',
            );
          } else {
            _log('  搜索: 无结果');
          }
        } catch (e) {
          _log('  搜索异常: ' + e.toString());
        }

        if (song != null) {
          for (final pf in _platforms) {
            if (!r.platforms.contains(pf)) {
              r.urlResults[pf] = '不支持';
              continue;
            }
            try {
              final sw = Stopwatch()..start();
              // 超时保护：某些源（如 changqing）会永久挂起，必须强断
              final mr = await rt
                  .dispatch(name, {
                    'source': pf,
                    'action': 'musicUrl',
                    'info': {'type': '320k', 'musicInfo': song},
                  })
                  .timeout(
                    const Duration(seconds: 20),
                    onTimeout: () => <String, dynamic>{
                      'ok': false,
                      'error': 'timeout 20s',
                    },
                  );
              sw.stop();
              final ok = mr['ok'] == true;
              final url =
                  (mr['result']?['data']?['url'] as String?) ??
                  (mr['data']?['url'] as String?);
              if (ok && url != null && url.isNotEmpty) {
                r.okCount++;
                r.urlResults[pf] = 'ok';
                _log(
                  '    ' +
                      pf +
                      ': OK ' +
                      sw.elapsedMilliseconds.toString() +
                      'ms',
                );
              } else {
                r.failCount++;
                final err = (mr['error'] ?? 'no url').toString();
                r.urlResults[pf] = 'fail';
                _log(
                  '    ' +
                      pf +
                      ': FAIL ' +
                      (err.length > 24 ? err.substring(0, 24) : err),
                );
              }
            } catch (e) {
              r.failCount++;
              r.urlResults[pf] = 'exception';
              _log('    ' + pf + ': EXCEPTION');
            }
          }
        }

        _log(
          '  小计: 成功 ' +
              r.okCount.toString() +
              ' / 失败 ' +
              r.failCount.toString(),
        );
        setState(() => _results.add(r));
      }

      _log('=== 全部完成 ===');
      _printSummary();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _printSummary() {
    final sorted = List<_Result>.from(_results)
      ..sort((a, b) => b.health.compareTo(a.health));
    _log('');
    _log('=== 健康度排名 ===');
    for (final r in sorted) {
      final pct = (r.health * 100).toStringAsFixed(0);
      _log(
        '  ' +
            r.source.padRight(10) +
            ' ' +
            pct +
            '%' +
            '  (' +
            r.okCount.toString() +
            '/' +
            (r.okCount + r.failCount).toString() +
            ')',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('XY 多源对比')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _runAll,
                icon: const Icon(Icons.compare_arrows),
                label: Text(_busy ? '测试中...' : '测试全部源（7 源 × 5 平台）'),
              ),
            ),
          ),
          if (_results.isNotEmpty)
            SizedBox(
              height: 150,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: _results.map((r) {
                  final pct = (r.health * 100).toStringAsFixed(0);
                  final color = r.health >= 0.8
                      ? Colors.green
                      : r.health >= 0.4
                      ? Colors.orange
                      : Colors.red;
                  return Card(
                    margin: const EdgeInsets.all(4),
                    child: Container(
                      width: 132,
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.source,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            pct + '%',
                            style: TextStyle(
                              color: color,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            r.okCount.toString() +
                                '/' +
                                (r.okCount + r.failCount).toString(),
                            style: const TextStyle(fontSize: 11),
                          ),
                          if (r.searchMs > 0)
                            Text(
                              r.searchMs.toString() + 'ms',
                              style: const TextStyle(fontSize: 10),
                            ),
                          const Spacer(),
                          Text(
                            r.urlResults.entries
                                .map(
                                  (e) =>
                                      e.key +
                                      (e.value.startsWith('ok') ? '+' : '-'),
                                )
                                .join(' '),
                            style: const TextStyle(fontSize: 9),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          const Divider(height: 1),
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
