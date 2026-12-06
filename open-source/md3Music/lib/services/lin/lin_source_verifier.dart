// [Luolin] 导入源运行时验证（T-045）。
//
// 为什么需要：落雪社区脚本大量**混淆**（如内置 fish.js 用 _0x 前缀 + globalThis['lx'] 解构），
// 用正则判断「有没有 lx.on / module.exports」既会误杀也会漏过。
// 因此结构校验（LinSourceValidator）之后，必须真正加载一次并询问它支持哪些平台——
// 只有 init 返回非空 sources 才算「可用的源」，否则拒绝导入并清理落盘文件。
//
// 铁律 10：本文件独立，删除后导入流程退回「只做结构校验」。
import 'package:flutter/foundation.dart';

import 'lin_runtime.dart';

class LinSourceVerification {
  final bool ok;
  final String error;
  /// platform -> {actions, qualitys}；ok=true 时非空。
  final Map<String, dynamic> sources;
  const LinSourceVerification({
    required this.ok,
    this.error = '',
    this.sources = const <String, dynamic>{},
  });

  List<String> get platforms => sources.keys.toList();
}

class LinSourceVerifier {
  LinSourceVerifier._();

  /// 真实加载脚本并读取其声明的平台能力。
  /// [scriptId] 用 `import:<短哈希>` 保证稳定且不与内置源冲突。
  static Future<LinSourceVerification> verify({
    required String scriptId,
    required String script,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    try {
      final loaded = await LinRuntime.instance
          .loadScript(scriptId, script)
          .timeout(timeout);
      if (loaded['ok'] != true) {
        final err = loaded['error']?.toString() ?? '未知错误';
        debugPrint('[LinVerify] 加载失败 $scriptId: $err');
        return LinSourceVerification(ok: false, error: '脚本加载失败：$err');
      }
      final inited = await LinRuntime.instance.init(scriptId).timeout(timeout);
      if (inited['ok'] != true) {
        final err = inited['error']?.toString() ?? '未知错误';
        debugPrint('[LinVerify] 初始化失败 $scriptId: $err');
        return LinSourceVerification(ok: false, error: '脚本初始化失败：$err');
      }
      final srcs = inited['sources'];
      if (srcs is! Map || srcs.isEmpty) {
        debugPrint('[LinVerify] 未声明平台 $scriptId');
        return LinSourceVerification(
          ok: false,
          error: '脚本未声明任何音源平台（init 返回空 sources）',
        );
      }
      final map = Map<String, dynamic>.from(srcs);
      debugPrint('[LinVerify] 通过 $scriptId 平台=${map.keys.join(',')}');
      return LinSourceVerification(ok: true, sources: map);
    } catch (e) {
      debugPrint('[LinVerify] 异常 $scriptId: $e');
      return LinSourceVerification(ok: false, error: '验证超时或异常：$e');
    }
  }
}