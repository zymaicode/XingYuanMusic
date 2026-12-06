// [Luolin] 洛林运行时自检页（testing 阶段用，验证 WebView 承载 lx.* 是否可行）
//
// 用途：进入页面后自动
//   1) 初始化 LinRuntime（隐藏 WebView + Dart 桥）
//   2) 加载内置 fixture 源脚本
//   3) 触发 inited，打印声明的能力
//   4) 派发一次 musicUrl（fixture 内部会真实出网到酷狗搜索）
// 所有结果通过 debugPrint 输出，可用 adb logcat -s flutter 观察。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:flutter/services.dart' show rootBundle;

import '../../services/kugou_api/kugou_endpoints.dart';
import '../../services/lin/lin_runtime.dart';
import '../../services/lin/luolin_search_service.dart';
import '../../services/lin/luolin_source_service.dart';

class LinSelfCheckPage extends StatefulWidget {
  const LinSelfCheckPage({super.key});

  @override
  State<LinSelfCheckPage> createState() => _LinSelfCheckPageState();
}

class _LinSelfCheckPageState extends State<LinSelfCheckPage> {
  final List<String> _lines = <String>[];
  bool _running = false;

  void _log(String s) {
    debugPrint('[LinSelfCheck] $s');
    if (mounted) setState(() => _lines.add(s));
  }

  Future<void> _run() async {
    if (_running) return;
    setState(() => _running = true);
    try {
      _log('宿主 Rust 服务: ${KugouEndpoints.baseUrl}');
      LinRuntime.bindHostApi(KugouEndpoints.baseUrl);
      // 调试：USB 供网时设代理（生产为空）
      LinRuntime.debugProxyUrl =
          const String.fromEnvironment('LUOLIN_PROXY', defaultValue: '');
      _log('代理: ${LinRuntime.debugProxyUrl.isEmpty ? "未设置" : LinRuntime.debugProxyUrl}');
      _log('步骤 1/4：初始化运行时…');
      await LinRuntime.instance.ensureReady();
      _log('运行时就绪');

      final sub = LinRuntime.instance.logs.listen((m) => _log('[runtime] $m'));

      _log('步骤 2/4：加载 fixture 源…');
      // fixture 源：声明支持 kg/musicUrl，内部用 lx.request 真实出网取 hash
      final loaded = await LinRuntime.instance.loadScript(
        'fixture',
        _fixtureScript,
        info: const {'name': '洛林夹具源', 'version': '0.0.1'},
      );
      _log('loadScript => $loaded');

      _log('步骤 3/4：inited…');
      final initRes = await LinRuntime.instance.init('fixture');
      _log('init => $initRes');

      _log('步骤 4/4：派发 musicUrl…');
      final dispatchRes = await LinRuntime.instance.dispatch('fixture', {
        'source': 'kg',
        'action': 'musicUrl',
        'info': {
          'type': '128k',
          'musicInfo': {
            'name': '晴天',
            'singer': '周杰伦',
            'source': 'kg',
            'songmid': '',
            'interval': '04:29',
            'albumName': '叶惠美',
            'img': '',
            'typeUrl': <String, dynamic>{},
            'albumId': '',
            'types': <dynamic>[],
            '_types': <String, dynamic>{},
            'hash': '',
            'albumAudioId': '',
          },
        },
      });
      _log('dispatch => $dispatchRes');

      _log('步骤 5/5：crypto 语义验证（md5 必须同步）…');
      // 用一个专门脚本验证：lx.utils.crypto.md5 是否返回字符串（而非 Promise）
      final cryptoScript = r"""
/** @name crypto-probe @version 0.0.1 */
lx.send('inited', { sources: { kg: { type: 'music', actions: ['musicUrl'], qualitys: ['128k'] } } });
lx.on('request', async function (req) {
  var m = lx.utils.crypto.md5('luolin');
  var isSync = typeof m === 'string';
  var expected = '0759cd7e869c69c9e5069234bad69b05';
  if (!isSync) throw new Error('md5 返回非字符串: ' + Object.prototype.toString.call(m) + ' (需要同步)');
  if (m !== expected) throw new Error('md5 结果错误: ' + m);
  return 'https://example.invalid/ok/' + m + '.mp3';
});
""";
      await LinRuntime.instance.loadScript('crypto-probe', cryptoScript, info: const {'name': 'crypto-probe'});
      await LinRuntime.instance.init('crypto-probe');
      final cryptoRes = await LinRuntime.instance.dispatch('crypto-probe', {
        'source': 'kg', 'action': 'musicUrl', 'info': {'type': '128k'},
      });
      _log('crypto => $cryptoRes');

      _log('步骤 6/6：真实社区源（huibq）取链…');
      final srcText = await rootBundle.loadString('assets/lin/sources/huibq.js');
      final loaded2 = await LinRuntime.instance.loadScript('huibq', srcText, info: const {'name': 'Huibq_lxmusic源', 'version': 'v1.2.0'});
      _log('loadScript(huibq) => $loaded2');
      final init2 = await LinRuntime.instance.init('huibq');
      _log('init(huibq) => $init2');
      // 用《晴天》kg hash
      final realRes = await LinRuntime.instance.dispatch('huibq', {
        'source': 'kg',
        'action': 'musicUrl',
        'info': {
          'type': '128k',
          'musicInfo': {
            'name': '晴天', 'singer': '周杰伦', 'source': 'kg',
            'hash': 'B3A52A7A958BF0AED0EBFBA2E9A818B7',
            'songmid': 'B3A52A7A958BF0AED0EBFBA2E9A818B7',
            'interval': '04:29', 'albumName': '叶惠美', 'albumId': '', 'img': '',
            'albumAudioId': '', 'typeUrl': <String, dynamic>{}, 'types': <dynamic>[],
            '_types': <String, dynamic>{},
          },
        },
      });
      _log('真实取链 => $realRes');

      _log('步骤 7：HTTP 探针（确认 lx.request 的真实状态码）…');
      const probeScript = r"""
/** @name http-probe @version 0.0.1 */
lx.send('inited', { sources: { kg: { type: 'music', actions: ['musicUrl'], qualitys: ['128k'] } } });
lx.on('request', async function (req) {
  if (req.action !== 'musicUrl') throw new Error('bad action');
  var out = [];
  // 1) huibq 上游
  try {
    var r1 = await new Promise(function (res, rej) {
      lx.request('https://lxmusicapi.onrender.com/url/kg/B3A52A7A958BF0AED0EBFBA2E9A818B7/128k',
        { method: 'GET', headers: { 'X-Request-Key': 'share-v3', 'User-Agent': 'lx-music-desktop/v2.11.0' } },
        function (e, r, b) { e ? rej(e) : res(r) });
    });
    out.push('huibq:' + r1.statusCode + ' bytes=' + (r1.bytes || 0));
  } catch (e) { out.push('huibq:ERR ' + e.message); }
  // 2) 酷狗搜索（已知可用）
  try {
    var r2 = await new Promise(function (res, rej) {
      lx.request('http://songsearch.kugou.com/song_search_v2?platform=AndroidFilter&keyword=' + encodeURIComponent('晴天') + '&pagesize=1&page=1',
        { method: 'GET' }, function (e, r, b) { e ? rej(e) : res(r) });
    });
    out.push('kugou-search:' + r2.statusCode + ' bytes=' + (r2.bytes || 0));
  } catch (e) { out.push('kugou-search:ERR ' + e.message); }
  throw new Error(out.join(' | '));
});
""";
      await LinRuntime.instance.loadScript('probe', probeScript, info: const {'name': 'http-probe'});
      await LinRuntime.instance.init('probe');
      final probeRes = await LinRuntime.instance.dispatch('probe', {'source': 'kg', 'action': 'musicUrl', 'info': {'type': '128k'}});
      _log('探针 => $probeRes');

      _log('步骤 8：并列源服务验证（R35 语义）…');
      final svc = LuolinSourceService.instance;
      _log('默认 enabled=${svc.enabled}（R35 后应为 true）');
      // 1) 无源时：必须返回失败结果且带原因，不能静默 null
      final noSrc = await svc.resolve(
        platform: 'kg',
        musicInfo: <String, dynamic>{'hash': 'X'},
      );
      _log('无源 resolve => ok=${noSrc.ok} failure=${noSrc.failure?.name} detail=${noSrc.failureDetail}');
      // 2) 注册 huibq 后应识别出候选
      final declared = await svc.loadScript('huibq-svc', srcText);
      _log('loadScript(huibq-svc) => ${declared.keys.join(",")}');
      _log('已加载脚本: ${svc.loadedScripts.keys.join(",")}');
      _log('hasSourceFor(kg) = ${svc.hasSourceFor('kg')}');
      // 3) 有源但上游 503：必须返回失败原因（不是 null，UI 要如实展示）
      final withSrc = await svc.resolve(
        platform: 'kg',
        musicInfo: <String, dynamic>{'hash': 'B3A52A7A958BF0AED0EBFBA2E9A818B7', 'name': '晴天', 'singer': '周杰伦'},
        quality: '128k',
      );
      _log('有源 resolve => ok=${withSrc.ok} failure=${withSrc.failure?.name} detail=${withSrc.failureDetail}');
      // 4) 健康度应记账（失败计入）
      final h = svc.healthOf('huibq-svc', 'kg');
      _log('健康度: ok=${h.totalOk} fail=${h.totalFail} 连续失败=${h.consecutiveFails} 熔断=${h.isOpen}');
      svc.unregister('huibq-svc');
      _log('A4/R35 验证完成');

      // ---- 步骤 9：musicSdk bundle（洛林搜索源） ----
      _log('步骤 9：musicSdk bundle 搜索验证…');
      final depRes = await LinRuntime.instance.checkDeps();
      _log('依赖检查 => ' + depRes.toString());
      // 诊断：JS 环境下取一次 kg 响应体，确认 Dart 返回的 body 可解析
      final probe = await LinRuntime.instance.probeFetch(
        'http://songsearch.kugou.com/song_search_v2?platform=AndroidFilter&iscorrection=1&keyword='
        '${Uri.encodeComponent('晴天')}&hifiquality=0&pagesize=2&page=1',
      );
      _log('JS 侧 fetch 探针 => $probe');
      // 先看 Buffer.from 收到了什么（跨 realm 定位）
      for (final p in const ['kg']) {
        await LinRuntime.instance.search(p, '晴天', limit: 1)
            .catchError((Object e) => <String, dynamic>{'e': e.toString()});
      }
      final bufDiag = await LinRuntime.instance.probeBufDiag();
      _log('Buffer 入参诊断 => $bufDiag');

      final kgShape = await LinRuntime.instance.probeKgShape();
      _log('kg 结构 => $kgShape');
      final kgProbe = await LinRuntime.instance.probeKgSearch()
          .catchError((Object e) => <String, dynamic>{'probeError': e.toString()});
      _log('kg 解析探针 => $kgProbe');

      for (final p in const ['kg', 'kw', 'tx', 'mg']) {
        final sw = Stopwatch()..start();
        final sr = await LinRuntime.instance.search(p, '晴天', limit: 2);
        _log('  ' + p + ' => ' + sw.elapsedMilliseconds.toString() + 'ms ' + sr.toString());
      }
      // ---- 步骤 11：并列搜索服务（A-3 核心，与搜索页同一条代码路径） ----
      _log('步骤 11：并列搜索（洛林源）…');
      try {
        final songs = await LuolinSearchService.instance.searchAll('晴天');
        _log('  并列结果 => ${songs.length} 条');
        for (final s in songs.take(4)) {
          _log('    · ${s.title} - ${s.artist} | sourceTag=${s.sourceTag}');
        }
        final tagged = songs.where((s) => s.sourceTag != null).length;
        _log('  带 sourceTag 的条目: $tagged / ${songs.length}'
            '（必须全部带，否则 UI 无法如实标源）');
        _log('  各平台耗时: ${LuolinSearchService.instance.lastLatencyMs}');
        _log('  各平台错误: ${LuolinSearchService.instance.lastErrors}');
      } catch (e) {
        _log('  并列搜索异常: $e');
      }

      // ---- 步骤 10：纯 Dart HttpClient 出网（排除 WebView 因素） ----
      _log('步骤 10：Dart HttpClient 直连验证…');
      try {
        final c = HttpClient()..connectionTimeout = const Duration(seconds: 8);
        if (LinRuntime.debugProxyUrl.isNotEmpty) {
          final px = Uri.parse(LinRuntime.debugProxyUrl);
          c.findProxy = (uri) => 'PROXY ${px.host}:${px.port}';
        }
        final req = await c.getUrl(Uri.parse('http://songsearch.kugou.com/song_search_v2?platform=AndroidFilter&keyword=%E6%99%B4%E5%A4%A9&pagesize=1&page=1'));
        final res = await req.close();
        final body = await res.transform(const Utf8Decoder(allowMalformed: true)).join();
        _log('  Dart 直连 kg => HTTP ' + res.statusCode.toString() + ' body=' + body.length.toString() + 'B');
        c.close(force: true);
      } catch (e) {
        _log('  Dart 直连 kg 失败: ' + e.toString());
      }

      await sub.cancel();
      _log('完成');
    } catch (e, st) {
      _log('异常：$e');
      debugPrint('[LinSelfCheck] stack: $st');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  static const String _fixtureScript = r"""
/** 
 * @name 洛林夹具源
 * @description 仅用于验证运行时管道，不提供真实音频
 * @author luolin
 * @version 0.0.1
 */
lx.send('inited', {
  sources: { kg: { type: 'music', actions: ['musicUrl'], qualitys: ['128k'] } },
}).catch(function (e) { console.error('inited failed: ' + e.message) });

lx.on('request', async function (req) {
  var source = req.source, action = req.action, info = req.info;
  if (action !== 'musicUrl') throw new Error('unsupported action: ' + action);
  var mi = info && info.musicInfo;
  var hash = mi && mi.hash;
  if (!hash) {
    var kw = [mi && mi.name, mi && mi.singer].filter(Boolean).join(' ');
    var body = await new Promise(function (resolve, reject) {
      lx.request(
        'http://songsearch.kugou.com/song_search_v2?platform=AndroidFilter&iscorrection=1&keyword=' +
          encodeURIComponent(kw) + '&hifiquality=0&pagesize=1&PrivilegeFilter=0&page=1',
        { method: 'get' },
        function (err, resp, payload) { err ? reject(err) : resolve(payload) }
      );
    });
    hash = body && body.data && body.data.lists && body.data.lists[0] && body.data.lists[0].FileHash;
    if (!hash) throw new Error('no hash found');
  }
  return 'https://example.invalid/luolin-fixture/' + hash + '.mp3';
});
""";

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('洛林运行时自检')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                FilledButton(
                  onPressed: _running ? null : _run,
                  child: Text(_running ? '运行中…' : '开始自检'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '结果同时输出到 adb logcat（tag: flutter）',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _lines.length,
              itemBuilder: (ctx, i) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: SelectableText(
                  _lines[i],
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}