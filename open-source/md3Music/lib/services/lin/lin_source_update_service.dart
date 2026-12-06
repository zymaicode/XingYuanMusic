// [Luolin] 导入源更新检查（T-055 / TRD §22.3「更新」）。
//
// 规则（TRD 明确）：**必须用户确认，禁止静默更新**。
//   1. 只对「链接导入」的源可检查（文件导入没有回访地址）；
//   2. 重新下载后先做结构校验（LinSourceValidator），再比对 hash / version / 体积；
//   3. 把差异摘要交给 UI，用户点「更新」才落盘；落盘后更新注册表并写审计。
// 铁律 10：本文件独立，删除后端到「无更新检查」原状。
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'lin_source_audit.dart';
import 'lin_source_registry.dart';
import 'lin_source_validator.dart';
import 'lin_source_verifier.dart';

class LinUpdateCheck {
  final bool ok;
  final bool hasUpdate;
  final String error;
  /// 差异摘要（给用户看的，逐行）。
  final List<String> diffLines;
  /// 新脚本正文（hasUpdate=true 时用于落盘）。
  final String? newScript;
  final LinScriptInfo? newInfo;
  const LinUpdateCheck({
    required this.ok,
    this.hasUpdate = false,
    this.error = '',
    this.diffLines = const <String>[],
    this.newScript,
    this.newInfo,
  });
}

class LinSourceUpdateService {
  LinSourceUpdateService._();

  /// 检查某个导入源是否有更新（不落盘）。
  static Future<LinUpdateCheck> check({
    required String sourceId,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final rec = await LinSourceRegistry.get(sourceId);
    if (rec == null || !rec.canCheckUpdate) {
      return const LinUpdateCheck(
        ok: false,
        error: '该源没有来源地址（文件导入），无法检查更新。请重新以链接方式导入。',
      );
    }
    final urlError = LinSourceValidator.validateImportUrl(rec.sourceUrl);
    if (urlError != null) {
      return LinUpdateCheck(ok: false, error: '来源地址不可用：$urlError');
    }
    try {
      final client = HttpClient()..connectionTimeout = timeout;
      try {
        final req = await client.getUrl(Uri.parse(rec.sourceUrl)).timeout(timeout);
        req.headers.set('user-agent', 'luolin/0.0.1');
        final resp = await req.close().timeout(timeout);
        if (resp.statusCode != 200) {
          return LinUpdateCheck(ok: false, error: '下载失败：HTTP ${resp.statusCode}');
        }
        final text = await resp.transform(utf8.decoder).join().timeout(timeout);
        final v = LinSourceValidator.validate(text);
        if (!v.ok || v.info == null) {
          return LinUpdateCheck(ok: false, error: '新脚本校验未通过：${v.firstError}');
        }
        final info = v.info!;
        // 运行时验证新脚本确实可用，避免把用户从「能用」更新成「不能用」
        final ver = await LinSourceVerifier.verify(scriptId: sourceId, script: text);
        if (!ver.ok) {
          return LinUpdateCheck(ok: false, error: '新脚本运行验证未通过：${ver.error}');
        }
        final diff = <String>[];
        if (info.version.isNotEmpty || rec.version.isNotEmpty) {
          diff.add('版本：${rec.version.isEmpty ? '(未知)' : rec.version} → ${info.version.isEmpty ? '(未知)' : info.version}');
        }
        diff.add('体积：${rec.sizeBytes} B → ${info.sizeBytes} B');
        final oldHash = rec.sha256.isEmpty ? '(未知)' : rec.sha256.substring(0, 12);
        final newHash = info.sha256.substring(0, 12);
        diff.add('哈希：$oldHash → $newHash');
        diff.add('平台：${ver.platforms.join(', ')}');
        final changed = rec.sha256.isEmpty || rec.sha256 != info.sha256;
        return LinUpdateCheck(
          ok: true,
          hasUpdate: changed,
          diffLines: diff,
          newScript: changed ? text : null,
          newInfo: info,
        );
      } finally {
        client.close(force: true);
      }
    } catch (e) {
      debugPrint('[LinUpdate] 检查失败 $sourceId: $e');
      return LinUpdateCheck(ok: false, error: '检查失败：$e');
    }
  }

  /// 用户确认后应用更新：写文件 + 更新注册表 + 审计。
  static Future<bool> apply({
    required String sourceId,
    required String filePath,
    required LinUpdateCheck check,
    String name = '',
  }) async {
    final script = check.newScript;
    final info = check.newInfo;
    if (script == null || info == null) return false;
    try {
      await File(filePath).writeAsString(script);
      final rec = await LinSourceRegistry.get(sourceId);
      await LinSourceRegistry.record(LinSourceRecord(
        sourceId: sourceId,
        sourceUrl: rec?.sourceUrl ?? '',
        name: info.name,
        version: info.version,
        sizeBytes: info.sizeBytes,
        sha256: info.sha256,
        importedAt: DateTime.now(),
      ));
      await LinSourceAudit.log(
        LinAuditAction.update,
        sourceId: sourceId,
        name: name.isNotEmpty ? name : info.name,
        sizeBytes: info.sizeBytes,
        sha256: info.sha256,
        detail: check.diffLines.join(' | '),
      );
      debugPrint('[LinUpdate] 已应用更新 $sourceId (${info.shortHash})');
      return true;
    } catch (e) {
      debugPrint('[LinUpdate] 应用失败 $sourceId: $e');
      return false;
    }
  }
}