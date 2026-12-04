import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../services/lin/lin_runtime.dart';
import '../../services/xy_source/xy_source_manager.dart';

/// [XY] 播放验证页 —— 端到端证明「搜索 → 取址 → 出声」
///
/// ## 目的是什么
///
/// 不是正式播放器（正式播放在 player_provider），而是**最小可验证链路**：
/// 拿到真实 URL 后，用 just_audio 播出来，证明音源方案真的能听歌。
///
/// ## 链路
///
/// ```
/// 落雪脚本搜索 → 取址(musicUrl) → just_audio.setUrl → play
/// ```
class XyPlaybackTestPage extends StatefulWidget {
  const XyPlaybackTestPage({super.key});

  @override
  State<XyPlaybackTestPage> createState() => _XyPlaybackTestPageState();
}

class _XyPlaybackTestPageState extends State<XyPlaybackTestPage> {
  final List<String> _logs = [];
  // [XY] 与 md3Music 标准构造保持一致（core/services/audio_service_io.dart:261-300）
  // 这个 fork 有自定义焦点策略，默认参数会导致「加载成功但不出声」。
  final AudioPlayer _player = AudioPlayer(
    handleInterruptions: false,
    handleAudioSessionActivation: false,
    androidApplyAudioAttributes: true, // 主播放器：请求音频焦点
    androidAuxPlayer: false,
    audioLoadConfiguration: AudioLoadConfiguration(
      androidLoadControl: AndroidLoadControl(
        minBufferDuration: Duration(seconds: 15),
        maxBufferDuration: Duration(seconds: 60),
        bufferForPlaybackDuration: Duration(seconds: 2),
        bufferForPlaybackAfterRebufferDuration: Duration(seconds: 5),
      ),
    ),
  );
  bool _busy = false;
  String? _currentUrl;
  Duration? _duration;
  Duration _position = Duration.zero;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _player.playerStateStream.listen((s) {
      if (!mounted) return;
      setState(() => _playing = s.playing);
    });
    _player.positionStream.listen((p) {
      if (mounted) setState(() => _position = p);
    });
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  void _log(String s) {
    if (!mounted) return;
    setState(
      () => _logs.add(
        '[${DateTime.now().toIso8601String().substring(11, 19)}] $s',
      ),
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  /// 完整链路：加载源 → 搜索 → 取址 → 播放
  Future<void> _runEndToEnd() async {
    if (_busy) return;
    setState(() => _busy = true);

    try {
      final rt = LinRuntime.instance;

      // 1. 运行时
      _log('1) 初始化运行时...');
      await rt.ensureReady();
      _log('   isReady=true');

      // 2. 加载源
      const srcName = 'xinghai';
      _log('2) 加载源 $srcName ...');
      final script = await XySourceManager.instance.load(srcName);
      if (script == null) {
        _log('   ❌ 脚本不可得');
        return;
      }
      await rt.loadScript(
        srcName,
        script,
        info: {'name': srcName, 'version': '1'},
      );
      final i = await rt.init(srcName);
      final srcs = (i['sources'] as Map?)?.keys.toList();
      _log('   init ok, sources=$srcs');

      // 3. 搜索
      _log('3) 搜索「晴天 周杰伦」...');
      final sr = await rt.search('kg', '晴天 周杰伦', page: 1, limit: 1);
      final list = (sr['data']?['list'] as List?) ?? [];
      if (list.isEmpty) {
        _log('   ❌ 无搜索结果');
        return;
      }
      final song = list.first as Map;
      _log('   命中: ${song['name']} - ${song['singer']}');

      // 4. 取址
      _log('4) 取址（320k）...');
      final mr = await rt.dispatch(srcName, {
        'source': 'kg',
        'action': 'musicUrl',
        'info': {'type': '320k', 'musicInfo': song},
      });
      final url =
          (mr['result']?['data']?['url'] as String?) ??
          (mr['data']?['url'] as String?);
      if (url == null || url.isEmpty) {
        _log('   ❌ 取址失败: ${jsonEncode(mr).substring(0, 200)}');
        return;
      }
      _log('   URL: ${url.substring(0, 90)}...');
      setState(() => _currentUrl = url);

      // 5. 播放
      _log('5) just_audio 加载播放...');
      final d = await _player.setUrl(url);
      setState(() => _duration = d);
      _log('   时长: ${d?.inSeconds}s');

      await _player.play();
      _log('   ✅ 已开始播放');
    } catch (e, st) {
      _log('❌ 失败: $e');
      _log(st.toString().split('\n').take(2).join(' | '));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = _duration ?? Duration.zero;
    final pct = total.inMilliseconds == 0
        ? 0.0
        : (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);

    return Scaffold(
      appBar: AppBar(title: const Text('XY 播放验证')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy ? null : _runEndToEnd,
                icon: const Icon(Icons.play_circle_outline),
                label: Text(_busy ? '运行中...' : '一键端到端（搜索→取址→播放）'),
              ),
            ),
          ),
          if (_currentUrl != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                children: [
                  LinearProgressIndicator(value: pct),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_fmt(_position)),
                      Text('${_duration == null ? '--:--' : _fmt(total)}'),
                    ],
                  ),
                ],
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                iconSize: 40,
                icon: Icon(_playing ? Icons.pause_circle : Icons.play_circle),
                onPressed: () => _playing ? _player.pause() : _player.play(),
              ),
              IconButton(
                icon: const Icon(Icons.stop_circle),
                onPressed: () => _player.stop(),
              ),
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(10),
              itemCount: _logs.length,
              itemBuilder: (c, i) => SelectableText(
                _logs[i],
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
