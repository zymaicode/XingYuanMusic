import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../xy_governance/xy_source_validator.dart';

/// Android 端洛林运行时：用隐藏 WebView 承载第三方落雪音源脚本。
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
  final StreamController<String> _logStream =
      StreamController<String>.broadcast();

  /// callId -> 等待结果
  final Map<String, Completer<String>> _callWaiters =
      <String, Completer<String>>{};

  /// JS 桥请求 reqId -> 等待 Dart 处理完
  final Map<String, Completer<String>> _bridgePending =
      <String, Completer<String>>{};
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
      ..addJavaScriptChannel(
        'LinBridge',
        onMessageReceived: _handleBridgeMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (url) => debugPrint('[LinRuntime] page finished'),
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) {
              debugPrint('[LinRuntime] web error: ${error.description}');
              _fail(StateError('WebView 加载失败: ${error.description}'));
            }
          },
        ),
      );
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
      c.completeError(
        error is Exception ? error : StateError(error.toString()),
      );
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
      case 'fetch':
        {
          final payload = args?.toString() ?? '{}';
          debugPrint(
            '[LinRuntime] fetch -> ' +
                payload.substring(0, payload.length.clamp(0, 100)),
          );
          try {
            final out = await _bridgeHttp(payload);
            debugPrint(
              '[LinRuntime] fetch <- ' +
                  out.substring(0, out.length.clamp(0, 150)),
            );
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
  Future<String> _cryptoOp(
    String op, {
    String data = '',
    String key = '',
    String iv = '',
  }) async {
    if (kugouApiBaseUrl.isEmpty) {
      throw StateError('宿主 Rust 服务地址未设置（LinRuntime.kugouApiBaseUrl）');
    }
    final params = <String, String>{'op': op, 'data': data};
    if (key.isNotEmpty) params['key'] = key;
    if (iv.isNotEmpty) params['iv'] = iv;
    final resp = await _bridgeHttp(
      jsonEncode({
        'url': '${kugouApiBaseUrl}/lin/crypto',
        'method': 'POST',
        'headers': {'content-type': 'application/json'},
        'body': jsonEncode(params),
        'timeout': 10000,
      }),
    );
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
    final timeoutMs = (payload['timeout'] is num)
        ? (payload['timeout'] as num).toInt()
        : 60000;
    final headers = <String, String>{};
    final rawHeaders = payload['headers'];
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) => headers[k.toString()] = v.toString());
    }

    final client = HttpClient()
      ..connectionTimeout = Duration(milliseconds: timeoutMs);
    if (debugProxyUrl.isNotEmpty) {
      final proxy = Uri.parse(debugProxyUrl);
      client.findProxy = (uri) => 'PROXY ${proxy.host}:${proxy.port}';
      debugPrint('[LinRuntime] using proxy $debugProxyUrl for $url');
    }
    try {
      // [XY] 网络目标护栏：阻止源脚本访问内网
      //
      // 源脚本跑在 WebView，通过本桥出网。不加限制的话恶意脚本可以：
      //   fetch('http://127.0.0.1:8080/admin')      打本地服务
      //   fetch('http://192.168.1.1/config')        打路由器
      //   fetch('http://169.254.169.254/...')       打云元数据
      //
      // 豁免：宿主自己的 kugou_api_server（127.0.0.1:5xxxx）
      final blockReason = XySourceValidator.networkBlockReason(
        url,
        hostApiBaseUrl: kugouApiBaseUrl,
      );
      if (blockReason != null) {
        debugPrint('[LinRuntime] 拦截: ' + blockReason);
        return jsonEncode({
          'statusCode': 403,
          'statusMessage': 'Blocked',
          'headers': <String, String>{},
          'bytes': 0,
          'body': blockReason,
          'bodyBase64': '',
        });
      }

      final uri = Uri.parse(url);
      final req = await client
          .openUrl(method, uri)
          .timeout(Duration(milliseconds: timeoutMs));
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
      final respBytes = await resp.fold<List<int>>(
        <int>[],
        (p, e) => p..addAll(e),
      );
      final respHeaders = <String, String>{};
      resp.headers.forEach(
        (name, values) => respHeaders[name] = values.join(', '),
      );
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

  /// 通过 callId 等待 JS 回传结果
  Future<Map<String, dynamic>> _call(String jsCall) async {
    await ensureReady();
    final callId = 'c${++_seq}';
    final completer = Completer<String>();
    _callWaiters[callId] = completer;
    // [XY] runJavaScript 本身可能永久阻塞（实测 changqing 源卡死主 isolate）。
    // 原实现只给 completer 加超时，runJavaScript 没保护 -> 整页卡住。
    await _controller!
        .runJavaScript(jsCall.replaceFirst('__CALLID__', jsonEncode(callId)))
        .timeout(
          const Duration(seconds: 8),
          onTimeout: () {
            _callWaiters.remove(callId);
            throw TimeoutException('runJavaScript 阻塞超时: ' + jsCall.toString());
          },
        );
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

  Future<Map<String, dynamic>> loadScript(
    String id,
    String script, {
    Map<String, String>? info,
  }) {
    final infoJson = jsonEncode(info ?? const <String, String>{});
    return _call(
      '__linLoadScript(${jsonEncode(id)}, ${jsonEncode(script)}, ${jsonEncode(infoJson)}, __CALLID__)',
    );
  }

  Future<Map<String, dynamic>> init(String id) =>
      _call('__linInit(${jsonEncode(id)}, __CALLID__)');

  Future<Map<String, dynamic>> dispatch(
    String id,
    Map<String, dynamic> msg,
  ) => _call(
    '__linDispatch(${jsonEncode(id)}, ${jsonEncode(jsonEncode(msg))}, __CALLID__)',
  );

  /// 诊断：在 JS 环境里发一次 fetch 并回传响应体头部。
  Future<Map<String, dynamic>> probeFetch(String url) =>
      _call('__linProbeFetch(' + jsonEncode(url) + ', __CALLID__)');

  /// 诊断：读取最近一次 Buffer.from 的入参特征（定位跨 realm 问题）。
  Future<Map<String, dynamic>> probeBufDiag() async {
    await ensureReady();
    final raw = await _controller!.runJavaScriptReturningResult(
      '__linBufDiag()',
    );
    var text = raw;
    if (text is String && text.startsWith('"') && text.endsWith('"')) {
      try {
        text = jsonDecode(text);
      } catch (_) {}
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
    final raw = await _controller!.runJavaScriptReturningResult(
      '__linKbShape()',
    );
    var text = raw;
    if (text is String && text.startsWith('"') && text.endsWith('"')) {
      try {
        text = jsonDecode(text);
      } catch (_) {}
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

  /// 调用洛林搜索源（musicSdk bundle）。
  ///
  /// 这是「双源同级并列」中洛林那一半：与酷狗搜索**并发**调用，
  /// 结果由调用方并列合并，不做替换、不做去重（决策 R35 / PRD §4.1）。
  Future<Map<String, dynamic>> search(
    String platform,
    String keyword, {
    int page = 1,
    int limit = 30,
  }) => _call(
    '__linSearch(' +
        jsonEncode(platform) +
        ', ' +
        jsonEncode(keyword) +
        ', ' +
        page.toString() +
        ', ' +
        limit.toString() +
        ', __CALLID__)',
  );

  /// [XY] 搜索歌单（WebView 调 bundle 的 searchPlaylist）。
  Future<Map<String, dynamic>> playlistSearch(
    String platform,
    String keyword, {
    int page = 1,
    int limit = 20,
  }) => _call(
    '__linPlaylistSearch(' +
        jsonEncode(platform) +
        ', ' +
        jsonEncode(keyword) +
        ', ' +
        page.toString() +
        ', ' +
        limit.toString() +
        ', __CALLID__)',
  );

  /// [Luolin] 智能导入：解析第三方歌单（WebView 调落雪 songList）。
  Future<Map<String, dynamic>> getPlaylist(String platform, String id) => _call(
    '__linSongList(' +
        jsonEncode(platform) +
        ', ' +
        jsonEncode(id) +
        ', __CALLID__)',
  );

  /// [Luolin] 补取封面（落雪搜索结果常无img字段）。
  Future<String?> getPic(
    String platform,
    Map<String, dynamic> musicInfo,
  ) async {
    try {
      final res = await _call(
        '__linPic(' +
            jsonEncode(platform) +
            ', ' +
            jsonEncode(musicInfo) +
            ', __CALLID__)',
      );
      if (res['ok'] == true && res['url'] != null) return res['url'].toString();
    } catch (_) {}
    return null;
  }

  Future<void> dispose() async {
    _controller = null;
    _ready = false;
    _readyCompleter = null;
    _callWaiters.clear();
    _bridgePending.clear();
    await _logStream.close();
  }
}
