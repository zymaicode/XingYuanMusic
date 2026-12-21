import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/services/diagnostic_reporter.dart';
import '../../core/services/media_store_service.dart';
import '../../core/services/xy_event.dart';
import '../cloud/cloud_outbox_runner.dart';

/// 反馈类型：功能反馈（问题/异常）与功能改进建议。
enum XyFeedbackType { featureFeedback, improvementSuggestion }

extension XyFeedbackTypeWire on XyFeedbackType {
  String get wireName => switch (this) {
    XyFeedbackType.featureFeedback => 'feature_feedback',
    XyFeedbackType.improvementSuggestion => 'improvement_suggestion',
  };

  String get label => switch (this) {
    XyFeedbackType.featureFeedback => '功能反馈',
    XyFeedbackType.improvementSuggestion => '改进建议',
  };
}

/// 提交反馈时展示、附带的账户/设备识别信息。
class XyFeedbackIdentity {
  final String feedbackNo;
  final String accountTail;
  final String androidId;
  final String installId;
  final String platform;
  final String model;
  final String os;
  final String appVersion;
  final String appBuild;
  final bool includeIdentity;

  const XyFeedbackIdentity({
    required this.feedbackNo,
    required this.accountTail,
    required this.androidId,
    required this.installId,
    required this.platform,
    required this.model,
    required this.os,
    required this.appVersion,
    required this.appBuild,
    required this.includeIdentity,
  });

  /// 账户尾号展示：登录用户为 A+尾号，游客为游客标识。
  String get accountLabel {
    if (!includeIdentity) return '匿名';
    return accountTail == 'guest' ? '游客' : 'A$accountTail';
  }

  /// Android 标识（取不到时回退安装标识）。
  String get deviceLabel {
    if (!includeIdentity) return '不附带';
    final raw = androidId.isNotEmpty ? androidId : installId;
    return raw.isEmpty ? '未获取' : raw;
  }

  /// 账户尾号 + Android 标识 + 反馈编号组成的账户识别码。
  String get identifier {
    if (!includeIdentity) return 'ANON-$feedbackNo';
    final accountPart = accountTail == 'guest'
        ? 'A-guest'
        : (accountTail.isEmpty ? 'A-unknown' : 'A$accountTail');
    final deviceRaw = androidId.isNotEmpty ? androidId : installId;
    final devicePart = deviceRaw.isEmpty
        ? 'unknown'
        : deviceRaw.substring(0, min(8, deviceRaw.length));
    return '$accountPart-$devicePart-$feedbackNo';
  }
}

class XyFeedbackSubmitResult {
  final String feedbackNo;
  final String ticketNo;
  final String identifier;
  final bool duplicate;
  const XyFeedbackSubmitResult({
    required this.feedbackNo,
    required this.ticketNo,
    required this.identifier,
    this.duplicate = false,
  });
}

class XyFeedbackException implements Exception {
  final String message;
  const XyFeedbackException(this.message);
  @override
  String toString() => message;
}

/// 功能反馈/改进建议提交服务。
///
/// 端点：POST https://chuanyunyunzang.art/xy-logs/feedback
/// 附带账户尾号、Android 标识/安装标识、反馈编号、应用版本与机型系统；
/// 不上传登录凭据、歌单、搜索词或播放历史。
class XyFeedbackService {
  XyFeedbackService({
    Dio? dio,
    String Function()? accountResolver,
    Future<Map<String, dynamic>?> Function()? identityLoader,
    Future<String> Function()? installIdLoader,
    DateTime Function()? now,
    this._random,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 12),
               receiveTimeout: const Duration(seconds: 15),
               sendTimeout: const Duration(seconds: 15),
               validateStatus: (_) => true,
             ),
           ),
       _accountResolver = accountResolver ?? CloudOutboxRunner.currentAccountId,
       _identityLoader =
           identityLoader ?? MediaStoreService.getDiagnosticIdentity,
       _installIdLoader =
           installIdLoader ?? (() => DiagnosticReporter.instance.deviceId()),
       _now = now ?? DateTime.now;

  static final XyFeedbackService instance = XyFeedbackService();

  static const String endpoint = 'https://chuanyunyunzang.art/xy-logs/feedback';

  final Dio _dio;
  final String Function() _accountResolver;
  final Future<Map<String, dynamic>?> Function() _identityLoader;
  final Future<String> Function() _installIdLoader;
  final DateTime Function() _now;
  final Random? _random;

  /// 从账号 ID 提取尾号；游客固定为 guest，其他账号取末 4 位字母数字。
  static String accountTailOf(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty || value == 'guest' || value == 'local:guest') {
      return 'guest';
    }
    final cleaned = value.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    if (cleaned.isEmpty) return 'unknown';
    return cleaned.length <= 4
        ? cleaned
        : cleaned.substring(cleaned.length - 4);
  }

  static String _dateStamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}';
  }

  String _newFeedbackNo() {
    final t = _now();
    final random = _random ?? Random.secure();
    final hex = random
        .nextInt(1 << 24)
        .toRadixString(16)
        .padLeft(6, '0')
        .toUpperCase();
    return 'FB${_dateStamp(t)}-$hex';
  }

  Future<XyFeedbackIdentity> buildIdentity({
    bool includeIdentity = true,
  }) async {
    final platform = Platform.isAndroid
        ? 'android'
        : Platform.isWindows
        ? 'windows'
        : Platform.operatingSystem;
    String androidId = '';
    String installId = '';
    String model = '';
    String os = platform;
    try {
      final info = await _identityLoader();
      if (info != null) {
        androidId = (info['androidId'] ?? '').toString().trim();
        final manufacturer = (info['manufacturer'] ?? '').toString().trim();
        final deviceModel = (info['model'] ?? '').toString().trim();
        model = '$manufacturer $deviceModel'.trim();
        final release = (info['release'] ?? '').toString().trim();
        final sdk = (info['sdkInt'] ?? '').toString().trim();
        if (release.isNotEmpty || sdk.isNotEmpty) {
          os = 'Android $release (API $sdk)'.trim();
        }
      }
    } catch (_) {}
    if (includeIdentity) {
      try {
        installId = (await _installIdLoader()).trim();
      } catch (_) {}
    }
    String appVersion = '';
    String appBuild = '';
    try {
      final info = await PackageInfo.fromPlatform().timeout(
        const Duration(seconds: 2),
      );
      appVersion = info.version;
      appBuild = info.buildNumber;
    } catch (_) {}
    final rawAccount = includeIdentity ? _accountResolver() : '';
    final tail = includeIdentity ? accountTailOf(rawAccount) : '';
    return XyFeedbackIdentity(
      feedbackNo: _newFeedbackNo(),
      accountTail: tail,
      androidId: includeIdentity ? androidId : '',
      installId: includeIdentity ? installId : '',
      platform: platform,
      model: model,
      os: os,
      appVersion: appVersion,
      appBuild: appBuild,
      includeIdentity: includeIdentity,
    );
  }

  Future<XyFeedbackSubmitResult> submit({
    required XyFeedbackType type,
    required String title,
    required String content,
    String contact = '',
    required XyFeedbackIdentity identity,
  }) async {
    final t = title.trim();
    final c = content.trim();
    final ct = contact.trim();
    if (c.length < 5) {
      throw const XyFeedbackException('反馈内容至少需要 5 个字');
    }
    if (c.length > 2000) {
      throw const XyFeedbackException('反馈内容最多 2000 个字');
    }
    if (t.length > 80) {
      throw const XyFeedbackException('标题最多 80 个字');
    }
    if (ct.length > 120) {
      throw const XyFeedbackException('联系方式最多 120 个字');
    }
    final sw = Stopwatch()..start();
    final payload = <String, Object?>{
      'feedback_no': identity.feedbackNo,
      'type': type.wireName,
      'title': t,
      'content': c,
      'contact': ct,
      'include_identity': identity.includeIdentity,
      'account_tail': identity.accountTail,
      'android_id': identity.androidId,
      'install_id': identity.installId,
      'app_version': identity.appVersion,
      'app_build': identity.appBuild,
      'platform': identity.platform,
      'model': identity.model,
      'os': identity.os,
      'client_time_ms': _now().millisecondsSinceEpoch,
    };
    try {
      final resp = await _dio.post<dynamic>(
        endpoint,
        data: payload,
        options: Options(
          contentType: Headers.jsonContentType,
          headers: <String, Object?>{
            'X-Xy-Token': DiagnosticReporter.apiToken,
            'X-Xy-Version': identity.appVersion,
            'X-Xy-Platform': identity.platform,
          },
        ),
      );
      final data = resp.data;
      if (resp.statusCode == 200 && data is Map && data['ok'] == true) {
        final ticket =
            (data['ticket_no'] ?? data['feedback_no'] ?? identity.feedbackNo)
                .toString();
        final identifier = (data['identifier'] ?? identity.identifier)
            .toString();
        XyEvent.log('feedback.submit', <String, Object?>{
          'ok': true,
          'type': type.wireName,
          'chars': c.length,
          'ms': sw.elapsedMilliseconds,
          'identity': identity.includeIdentity,
        });
        return XyFeedbackSubmitResult(
          feedbackNo: identity.feedbackNo,
          ticketNo: ticket,
          identifier: identifier,
          duplicate: data['dup'] == true,
        );
      }
      final message = _errorMessage(resp.statusCode, data);
      _logFailure(type, identity, c, sw, resp.statusCode);
      throw XyFeedbackException(message);
    } on XyFeedbackException {
      rethrow;
    } on DioException catch (e) {
      _logFailure(type, identity, c, sw, e.response?.statusCode);
      throw XyFeedbackException(_networkMessage(e));
    } catch (e) {
      _logFailure(type, identity, c, sw, null);
      throw const XyFeedbackException('提交失败，请稍后重试');
    }
  }

  void _logFailure(
    XyFeedbackType type,
    XyFeedbackIdentity identity,
    String content,
    Stopwatch sw,
    int? status,
  ) {
    final fields = <String, Object?>{
      'ok': false,
      'type': type.wireName,
      'chars': content.length,
      'ms': sw.elapsedMilliseconds,
      'identity': identity.includeIdentity,
    };
    if (status != null) fields['status'] = status;
    XyEvent.log('feedback.submit', fields);
  }

  String _errorMessage(int? status, dynamic data) {
    final err = data is Map ? (data['err'] ?? '').toString() : '';
    if (status == 429) return '提交过于频繁，请稍后再试';
    if (status == 401 || status == 403) return '反馈通道鉴权失败，请稍后重试';
    if (status == 413) return '反馈内容过长，请精简后重试';
    if (status == 400) {
      return switch (err) {
        'content' => '反馈内容长度不符合要求',
        'title' => '标题过长',
        'contact' => '联系方式过长',
        'type' => '反馈类型不正确',
        _ => '反馈内容格式不正确，请检查后重试',
      };
    }
    if (status != null && status >= 500) return '反馈服务器暂时不可用，请稍后重试';
    return '提交失败，请稍后重试';
  }

  String _networkMessage(DioException e) {
    return switch (e.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout => '网络超时，请稍后重试',
      DioExceptionType.connectionError => '网络连接失败，请检查网络后重试',
      DioExceptionType.badCertificate => '网络证书校验失败，请检查网络环境',
      _ => '网络异常，请稍后重试',
    };
  }
}
