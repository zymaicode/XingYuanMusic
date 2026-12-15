import 'dart:async';
import 'lin_source_validator.dart';
import 'clock_skew_service.dart'; // [Luolin] T-047 时钟校正
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Android 端落雪运行时：用隐藏 WebView 承载第三方落雪音源脚本。
///
/// 关键约束（实测得出）：
///  1. webview_flutterAndroid 的 runJavaScriptReturningResult **无法解析 Promise**，
///     只会拿到 "Promise" 字符串。因此所有异步结果必须通过 JavaScriptChannel 回传。
///  2. JS 侧访问 Dart 只有 LinBridge.postMessage（单向），
///     Dart 侧回填用 controller.runJavaScript('__linBridgeResolve(...)')。
class LinRuntime {
  LinRuntime._();
  static final LinRuntime instance = LinRuntime._();

  WebViewController? _controller;
  bool _ready = false;
  Completer<void>? _readyCompleter;
  final StreamController<String> _logStream = StreamController<String>.broadcast();

  /// callId -> 等待结果
  final Map<String, Completer<String>> _callWaiters = <String, Completer<String>>{};
  /// JS 桥请求 reqId -> 等待 Dart 处理完
  final Map<String, Completer<String>> _bridgePending = <String, Completer<String>>{};
  int _seq = 0;

  Stream<String> get logs => _logStream.stream;
  bool get isReady => _ready;

  Future<void> ensureReady() async {
    if (_ready) return;
    if (_readyCompleter != null) return _readyCompleter!.future;
    final completer = Completer<void>();
    _readyCompleter = completer;

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel('LinBridge', onMessageReceived: _handleBridgeMessage)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (url) => debugPrint('[LinRuntime] page finished'),
        onWebResourceError: (error) {
          if (error.isForMainFrame == true) {
            debugPrint('[LinRuntime] web error: ${error.description}');
            _fail(StateError('WebView 加载失败: ${error.description}'));
          }
        },
      ));
    await controller.loadFlutterAsset('assets/lin/runtime.html');
    _controller = controller;

    return completer.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        _fail(StateError('运行时初始化超时（20s）：未收到 ready'));
        throw TimeoutException('LinRuntime 初始化超时');
      },
    );
  }

  void _fail(Object error) {
    final c = _readyCompleter;
    if (c != null && !c.isCompleted) {
      c.completeError(error is Exception ? error : StateError(error.toString()));
    }
  }

  Future<void> _handleBridgeMessage(JavaScriptMessage message) async {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(message.message) as Map<String, dynamic>;
    } catch (_) {
      debugPrint('[LinRuntime] bad payload');
      return;
    }
    final kind = data['kind']?.toString() ?? '';

    switch (kind) {
      case 'ready':
        _ready = true;
        final c = _readyCompleter;
        if (c != null && !c.isCompleted) c.complete();
        debugPrint('[LinRuntime] ready');
        return;
      case 'log':
        final text = data['text']?.toString() ?? '';
        if (text.isNotEmpty) {
          debugPrint('[LinScript] $text');
          if (!_logStream.isClosed) _logStream.add(text);
        }
        return;
      case 'result':
        final callId = data['callId']?.toString() ?? '';
        final payload = data['payload']?.toString() ?? '';
        final waiter = _callWaiters.remove(callId);
        if (waiter != null && !waiter.isCompleted) waiter.complete(payload);
        return;
      case 'cancel':
        return;
    }

    // 其余为桥调用（http / md5 / aes / rsa）
    final reqId = data['reqId']?.toString();
    if (reqId == null || reqId.isEmpty) return;
    try {
      final result = await _handleBridgeCall(kind, data['args']);
      await _controller?.runJavaScript(
        '__linBridgeResolve(${jsonEncode(reqId)}, ${jsonEncode(result)})',
      );
    } catch (e) {
      await _controller?.runJavaScript(
        '__linBridgeReject(${jsonEncode(reqId)}, ${jsonEncode(e.toString())})',
      );
    }
  }

  /// 调试用 HTTP 代理（USB 供网时有值，形如 'http://127.0.0.1:18080'）。
  /// 生产环境为空，不产生任何额外行为。
  static String debugProxyUrl = '';

  /// 宿主 Rust 服务地址。直接复用宿主的 [KugouEndpoints.baseUrl]
  /// （md3 在启动后把随机端口写入该静态字段），不额外引入配置。
  static String kugouApiBaseUrl = '';

  /// 由宿主在 Rust 服务就绪后调用，把地址同步给运行时。
  static void bindHostApi(String baseUrl) {
    kugouApiBaseUrl = baseUrl;
    debugPrint('[LinRuntime] host api bound: $baseUrl');
  }

  Future<String> _handleBridgeCall(String kind, Object? args) async {
    switch (kind) {
      case 'http':
        return _bridgeHttp(args?.toString() ?? '{}');
      case 'fetch': {
        final payload = args?.toString() ?? '{}';
        debugPrint('[LinRuntime] fetch -> ' + payload.substring(0, payload.length.clamp(0, 100)));
        try {
          final out = await _bridgeHttp(payload);
          debugPrint('[LinRuntime] fetch <- ' + out.substring(0, out.length.clamp(0, 150)));
          return out;
        } catch (e, st) {
          debugPrint('[LinRuntime] fetch !! $e');
          debugPrint('$st'.substring(0, 200));
          rethrow;
        }
      }
      case 'md5':
        return _cryptoOp('md5', data: args?.toString() ?? '');
      case 'aesEncrypt':
        return _cryptoFromJson('aes_encrypt', args?.toString() ?? '{}');
      case 'aesDecrypt':
        return _cryptoFromJson('aes_decrypt', args?.toString() ?? '{}');
      case 'rsaEncrypt':
        return _cryptoFromJson('rsa_encrypt', args?.toString() ?? '{}');
      default:
        throw UnsupportedError('未知桥方法: $kind');
    }
  }

  /// 调宿主 Rust 服务的 /lin/crypto（纯计算，不联网）
  Future<String> _cryptoOp(String op, {String data = '', String key = '', String iv = ''}) async {
    if (kugouApiBaseUrl.isEmpty) {
      throw StateError('宿主 Rust 服务地址未设置（LinRuntime.kugouApiBaseUrl）');
    }
    final params = <String, String>{'op': op, 'data': data};
    if (key.isNotEmpty) params['key'] = key;
    if (iv.isNotEmpty) params['iv'] = iv;
    final resp = await _bridgeHttp(jsonEncode({
      'url': '${kugouApiBaseUrl}/lin/crypto',
      'method': 'POST',
      'headers': {'content-type': 'application/json'},
      'body': jsonEncode(params),
      'timeout': 10000,
    }));
    final decoded = jsonDecode(resp) as Map<String, dynamic>;
    final bodyText = decoded['body']?.toString() ?? '{}';
    Map<String, dynamic> body;
    try {
      body = jsonDecode(bodyText) as Map<String, dynamic>;
    } catch (_) {
      throw StateError('crypto 端点返回非 JSON: $bodyText');
    }
    if (body['ok'] != true) {
      throw StateError('crypto 失败: ${body['error']}');
    }
    return body['result']?.toString() ?? '';
  }

  Future<String> _cryptoFromJson(String op, String argsJson) async {
    final a = jsonDecode(argsJson) as Map<String, dynamic>;
    return _cryptoOp(
      op,
      data: a['data']?.toString() ?? a['b']?.toString() ?? '',
      key: a['key']?.toString() ?? a['k']?.toString() ?? '',
      iv: a['iv']?.toString() ?? '',
    );
  }

  Future<String> _bridgeHttp(String payloadJson) async {
    final payload = jsonDecode(payloadJson) as Map<String, dynamic>;
    final url = payload['url']?.toString() ?? '';
    final method = (payload['method']?.toString() ?? 'GET').toUpperCase();
    final timeoutMs = (payload['timeout'] is num) ? (payload['timeout'] as num).toInt() : 60000;
    final headers = <String, String>{};
    final rawHeaders = payload['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) => headers[k.toString()] = v.toString());
    }

    // [Luolin] T-045 沙箱网络护栏（TRD §22.3）：
    //   ① 协议审计：http 记录但不拦截（kg/kw 搜索接口原生是 http，强制会打死搜索）；
    //   ② 禁止回环/内网/链路本地（防脚本探测本机服务与云元数据 169.254.169.254）。
    // 拦截结果以 403 空体返回给脚本，脚本按其自身逻辑报错，不影响宿主。
    // 裁决集中在 LinSourceValidator.networkBlockReason（可单测），此处只做拦截落地。
    final blockReason = LinSourceValidator.networkBlockReason(url, hostApiBaseUrl: kugouApiBaseUrl);
    if (blockReason != null) {
      debugPrint('[LinRuntime] fetch 拒绝：$blockReason  $url');
      final code = blockReason == 'bad url' ? 400 : 403;
      return jsonEncode(<String, dynamic>{'statusCode': code, 'statusMessage': blockReason, 'headers': <String,String>{}, 'bytes': 0, 'body': '', 'bodyBase64': ''});
    }
    final guardUri = Uri.parse(url);
    // 协议：实测 kg/kw 的搜索接口本身就是 http（search.kuwo.cn、songsearch.kugou.com），
    // 若强制 HTTPS 会直接打死这两个平台的搜索（真机实测拦截 36 次）。
    // 故只记录不拦截；真正的安全边界是下面的内网/回环拦截。TRD §22.3 该条已修订。
    if (guardUri.scheme.toLowerCase() == 'http') {
      debugPrint('[LinRuntime] fetch 明文 http（放行，仅记录）${guardUri.host}');
    }

    final client = HttpClient()..connectionTimeout = Duration(milliseconds: timeoutMs);
    if (debugProxyUrl.isNotEmpty) {
      final proxy = Uri.parse(debugProxyUrl);
      client.findProxy = (uri) => 'PROXY ${proxy.host}:${proxy.port}';
      debugPrint('[LinRuntime] using proxy $debugProxyUrl for $url');
    }
    try {
      final uri = Uri.parse(url);
      final req = await client.openUrl(method, uri).timeout(Duration(milliseconds: timeoutMs));
      headers.forEach((k, v) {
        try {
          req.headers.set(k, v);
        } catch (_) {}
      });
      final body = payload['body'];
      if (body != null) {
        final text = body is String ? body : jsonEncode(body);
        final bytes = utf8.encode(text);
        req.headers.contentLength = bytes.length;
        req.add(bytes);
      }
      final resp = await req.close().timeout(Duration(milliseconds: timeoutMs));
      final respBytes = await resp.fold<List<int>>(<int>[], (p, e) => p..addAll(e));
      final respHeaders = <String, String>{};
      resp.headers.forEach((name, values) => respHeaders[name] = values.join(', '));
      // [Luolin] T-047：用服务端 Date 头校正本地时钟（直链有效期判断依赖它）
      ClockSkewService.instance.calibrateFromHeaders(respHeaders);
      // 两条**同时**返回：
      //   body        文本（.text()/.json() 用）
      //   bodyBase64  原始字节（musicSdk 走 Buffer.from(await res.arrayBuffer())，必须有）
      // 之前按 content-type 二选一，导致 bundle 的 arrayBuffer() 永远为空。
      return jsonEncode({
        'statusCode': resp.statusCode,
        // reasonPhrase 在 dart:io 中是非空 String，无需 ?? ''（原先多余）
        'statusMessage': resp.reasonPhrase,
        'headers': respHeaders,
        'bytes': respBytes.length,
        'body': utf8.decode(respBytes, allowMalformed: true),
        'bodyBase64': base64Encode(respBytes),
      });
    } finally {
      client.close(force: true);
    }
  }

  // [Luolin] T-045 沙箱宽限期（TRD §22.3）：单脚本调用频率上限 + 超限冷却。
  // 目的：脚本狂发请求时不拖垮宿主（合约脚本正常取链远低于此阈值）。
  // 未实现项：内存上限——Dart 侧无法对 WebView JS 堆做硬限制（已在 TRD 标注）。
  static const int _maxCallsPerWindow = 120;
  static const Duration _callWindow = Duration(minutes: 1);
  static const Duration _throttleCooldown = Duration(seconds: 20);
  final Map<String, int> _winCalls = <String, int>{};
  final Map<String, DateTime> _winStart = <String, DateTime>{};
  final Map<String, DateTime> _throttledUntil = <String, DateTime>{};

  /// 是否放行本次脚本调用；超限则设置冷却并返回 false。
  bool _allowScriptCall(String id) {
    final now = DateTime.now();
    final until = _throttledUntil[id];
    if (until != null && now.isBefore(until)) return false;
    final start = _winStart[id];
    if (start == null || now.difference(start) > _callWindow) {
      _winStart[id] = now;
      _winCalls[id] = 1;
      return true;
    }
    final n = (_winCalls[id] ?? 0) + 1;
    _winCalls[id] = n;
    if (n > _maxCallsPerWindow) {
      _throttledUntil[id] = now.add(_throttleCooldown);
      debugPrint('[LinRuntime] 脚本 $id 调用超限，冷却 ${_throttleCooldown.inSeconds}s');
      return false;
    }
    return true;
  }

  /// 通过 callId 等待 JS 回传结果
  Future<Map<String, dynamic>> _call(String jsCall) async {
    await ensureReady();
    final callId = 'c${++_seq}';
    final completer = Completer<String>();
    _callWaiters[callId] = completer;
    await _controller!.runJavaScript(jsCall.replaceFirst('__CALLID__', jsonEncode(callId)));
    final payload = await completer.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        _callWaiters.remove(callId);
        throw TimeoutException('JS 调用超时: $jsCall');
      },
    );
    try {
      final obj = jsonDecode(payload);
      if (obj is Map) return Map<String, dynamic>.from(obj);
    } catch (_) {}
    return {'ok': false, 'error': 'non-json payload: $payload'};
  }

  Future<Map<String, dynamic>> loadScript(String id, String script, {Map<String, String>? info}) {
    final infoJson = jsonEncode(info ?? const <String, String>{});
    return _call(
      '__linLoadScript(${jsonEncode(id)}, ${jsonEncode(script)}, ${jsonEncode(infoJson)}, __CALLID__)',
    );
  }

  Future<Map<String, dynamic>> init(String id) =>
      _call('__linInit(${jsonEncode(id)}, __CALLID__)');

  Future<Map<String, dynamic>> dispatch(String id, Map<String, dynamic> msg) {
    // [Luolin] T-045：沙箱频率护栏（超限直接返回失败，不进入 JS 执行）
    if (!_allowScriptCall(id)) {
      return Future<Map<String, dynamic>>.value(<String, dynamic>{
        'ok': false,
        'error': '该脚本调用过于频繁，已暂时限制（${_throttleCooldown.inSeconds}s 后恢复）',
      });
    }
    return _call('__linDispatch(${jsonEncode(id)}, ${jsonEncode(jsonEncode(msg))}, __CALLID__)');
  }


  /// 诊断：在 JS 环境里发一次 fetch 并回传响应体头部。
  Future<Map<String, dynamic>> probeFetch(String url) =>
      _call('__linProbeFetch(' + jsonEncode(url) + ', __CALLID__)');

  /// 诊断：读取最近一次 Buffer.from 的入参特征（定位跨 realm 问题）。
  Future<Map<String, dynamic>> probeBufDiag() async {
    await ensureReady();
    final raw = await _controller!.runJavaScriptReturningResult('__linBufDiag()');
    var text = raw;
    if (text is String && text.startsWith('"') && text.endsWith('"')) {
      try { text = jsonDecode(text); } catch (_) {}
    }
    if (text is String) {
      try {
        final o = jsonDecode(text);
        if (o is Map) return Map<String, dynamic>.from(o);
      } catch (_) {}
      return {'raw': text};
    }
    return {'raw': raw.toString()};
  }

  /// 诊断（同步）：检查 bundle 里 kg 模块的结构，不解网络。
  Future<Map<String, dynamic>> probeKgShape() async {
    await ensureReady();
    final raw = await _controller!.runJavaScriptReturningResult('__linKbShape()');
    var text = raw;
    if (text is String && text.startsWith('"') && text.endsWith('"')) {
      try { text = jsonDecode(text); } catch (_) {}
    }
    if (text is String) {
      try {
        final o = jsonDecode(text);
        if (o is Map) return Map<String, dynamic>.from(o);
      } catch (_) {}
      return {'raw': text};
    }
    return {'raw': raw.toString()};
  }

  /// 诊断：直调 kg 底层 musicSearch + handleResult，逐步定位解析失败点。
  Future<Map<String, dynamic>> probeKgSearch() =>
      _call('__linKbProbe(__CALLID__)');

  /// 检查 musicSdk bundle 的依赖是否齐全（Buffer/hash/zlib/aes/sdk）。
  Future<Map<String, dynamic>> checkDeps() =>
      _call('__linCheckDeps(__CALLID__)');

  /// 调用落雪搜索源（musicSdk bundle）。
  ///
  /// 这是「双源同级并列」中落雪那一半：与酷狗搜索**并发**调用，
  /// 结果由调用方并列合并，不做替换、不做去重（决策 R35 / PRD §4.1）。
  Future<Map<String, dynamic>> search(
    String platform,
    String keyword, {
    int page = 1,
    int limit = 30,

  }) =>
      _call(
        '__linSearch(' +
            jsonEncode(platform) + ', ' +
            jsonEncode(keyword) + ', ' +
            page.toString() + ', ' +
            limit.toString() + ', __CALLID__)',
      );

  /// [Luolin] 智能导入：解析第三方歌单（WebView 调落雪 songList）。
  Future<Map<String, dynamic>> getPlaylist(String platform, String id) =>
      _call('__linSongList(' + jsonEncode(platform) + ', ' + jsonEncode(id) + ', __CALLID__)');

  /// [Luolin] 歌单搜索（各平台 songList.search）。
  Future<Map<String, dynamic>> searchPlaylists(String platform, String keyword,
      {int page = 1, int limit = 20}) async {
    return _call('__linPlaylistSearch(' + jsonEncode(platform) + ', ' +
        jsonEncode(keyword) + ', ' + page.toString() + ', ' + limit.toString() +
        ', __CALLID__)');
  }
  /// [Luolin] 补取封面（落雪搜索结果常无img字段）。
  Future<String?> getPic(String platform, Map<String, dynamic> musicInfo) async {
    try {
      final res = await _call('__linPic(' + jsonEncode(platform) + ', ' +
          jsonEncode(musicInfo) + ', __CALLID__)');
      if (res['ok'] == true && res['url'] != null) return res['url'].toString();
    } catch (_) {}
    return null;
  }

  /// [XY] 用落雪内置 musicSdk 取歌词（真实平台实现 + KRC 解码）。
  ///
  /// 对应 lx-music 的 `musicSdk[platform].getLyric(songInfo)`：
  /// kg 走 `lyrics.kugou.com` 的 search + download 两步，
  /// 返回的 KRC 由 `decodeKrc` 解成 `{lyric, tlyric, rlyric, lxlyric}`。
  ///
  /// 与音源脚本的 `lyric` action 不同：这层不需要预热缓存。
  Future<Map<String, dynamic>> getLyric(
    String platform,
    Map<String, dynamic> musicInfo,
  ) =>
      _call(
        '__linLyric(' +
            jsonEncode(platform) + ', ' +
            jsonEncode(musicInfo) + ', __CALLID__)',
      );

  /// [XY] v0.2.2：落雪内核评论读取。
  ///
  /// 对应 musicSdk[platform].comment.getComment / getHotComment / getReplyComment。
  /// 平台来源：Song.sourceTag（lin:<platform>:<platform>）或酷狗默认 kg。
  Future<Map<String, dynamic>> getComment(
    String platform,
    Map<String, dynamic> musicInfo, {
    int page = 1,
    int limit = 20,
  }) =>
      _call(
        '__linComment(' +
            jsonEncode(platform) + ', ' +
            jsonEncode(musicInfo) + ', ' +
            page.toString() + ', ' +
            limit.toString() + ', __CALLID__)',
      );

  Future<Map<String, dynamic>> getHotComment(
    String platform,
    Map<String, dynamic> musicInfo, {
    int page = 1,
    int limit = 20,
  }) =>
      _call(
        '__linHotComment(' +
            jsonEncode(platform) + ', ' +
            jsonEncode(musicInfo) + ', ' +
            page.toString() + ', ' +
            limit.toString() + ', __CALLID__)',
      );

  Future<Map<String, dynamic>> getReplyComment(
    String platform,
    Map<String, dynamic> musicInfo,
    String replyId, {
    int page = 1,
    int limit = 100,
  }) =>
      _call(
        '__linReplyComment(' +
            jsonEncode(platform) + ', ' +
            jsonEncode(musicInfo) + ', ' +
            jsonEncode(replyId) + ', ' +
            page.toString() + ', ' +
            limit.toString() + ', __CALLID__)',
      );

  Future<void> dispose() async {
    _controller = null;
    _ready = false;
    _readyCompleter = null;
    _callWaiters.clear();
    _bridgePending.clear();
    await _logStream.close();
  }
}