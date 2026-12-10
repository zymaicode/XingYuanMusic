// [Luolin] T-015 云操作队列（local-first outbox）—— 模型与策略。
//
// 解决什么问题：收藏/取消收藏时云写入失败（断网、服务忙、token 抖动），
// 旧实现只 debugPrint 一句就丢了——用户以为收藏成功，下次启动却没了。
// 本队列把「失败但应重试」的云操作持久化，按退避策略重试，并按账号隔离。
//
// 与铁律 9 的关系：队列只装**允许写云**的操作（单曲收藏）；
// 云歌单结构只读（R-1），落雪成员永不入队。
// 铁律 10（可逆）：删本文件 + 移除 enqueue/runner 调用即回到「失败即丢」原状。
import 'package:flutter/foundation.dart';

enum CloudOpKind { addTrack, removeTrack }

enum CloudOpStatus { pending, done, failedPermanent }

extension CloudOpKindLabel on CloudOpKind {
  String get label => this == CloudOpKind.addTrack ? '加入收藏' : '取消收藏';
}

class CloudOp {
  final String id;
  final String accountId;
  final CloudOpKind kind;
  final String listId;
  final String songId;
  /// addTrack 的请求体（buildTrackAddData 产出的字符串）：重试时原样重发，避免二次解析歌曲。
  final String? payload;
  /// removeTrack 的 fileIds（上游按 fileid 删）。
  final List<String> fileIds;
  final int attempts;
  final DateTime createdAt;
  final DateTime nextAttemptAt;
  final CloudOpStatus status;
  final String lastError;

  const CloudOp({
    required this.id,
    required this.accountId,
    required this.kind,
    required this.listId,
    required this.songId,
    this.payload,
    this.fileIds = const <String>[],
    this.attempts = 0,
    required this.createdAt,
    required this.nextAttemptAt,
    this.status = CloudOpStatus.pending,
    this.lastError = '',
  });

  CloudOp copyWith({
    int? attempts,
    DateTime? nextAttemptAt,
    CloudOpStatus? status,
    String? lastError,
  }) => CloudOp(
    id: id, accountId: accountId, kind: kind, listId: listId, songId: songId,
    payload: payload, fileIds: fileIds,
    attempts: attempts ?? this.attempts,
    createdAt: createdAt,
    nextAttemptAt: nextAttemptAt ?? this.nextAttemptAt,
    status: status ?? this.status,
    lastError: lastError ?? this.lastError,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id, 'account': accountId, 'kind': kind.name, 'listId': listId,
    'songId': songId,
    if (payload != null) 'payload': payload,
    'fileIds': fileIds,
    'attempts': attempts,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'nextAt': nextAttemptAt.millisecondsSinceEpoch,
    'status': status.name,
    'lastError': lastError,
  };

  static CloudOp? fromJson(Map<String, dynamic> j) {
    try {
      final kind = CloudOpKind.values.firstWhere((k) => k.name == j['kind']);
      final status = CloudOpStatus.values.firstWhere(
          (s) => s.name == j['status'], orElse: () => CloudOpStatus.pending);
      return CloudOp(
        id: j['id'].toString(),
        accountId: j['account'].toString(),
        kind: kind,
        listId: j['listId'].toString(),
        songId: j['songId'].toString(),
        payload: j['payload']?.toString(),
        fileIds: (j['fileIds'] as List?)?.map((e) => e.toString()).toList() ?? const <String>[],
        attempts: (j['attempts'] is num) ? (j['attempts'] as num).toInt() : 0,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
            (j['createdAt'] is num) ? (j['createdAt'] as num).toInt() : 0),
        nextAttemptAt: DateTime.fromMillisecondsSinceEpoch(
            (j['nextAt'] is num) ? (j['nextAt'] as num).toInt() : 0),
        status: status,
        lastError: j['lastError']?.toString() ?? '',
      );
    } catch (e) {
      debugPrint('[Outbox] 反序列化失败(丢弃一条): $e');
      return null;
    }
  }
}

/// 退避与刹车策略（纯函数，可单测）。TRD §7.4。
class CloudOutboxPolicy {
  CloudOutboxPolicy._();

  /// 退避序列：1s / 5s / 30s / 5m / 30m。
  static const List<Duration> backoff = <Duration>[
    Duration(seconds: 1),
    Duration(seconds: 5),
    Duration(seconds: 30),
    Duration(minutes: 5),
    Duration(minutes: 30),
  ];

  /// 上限次数（含首次）：超过即 failed_permanent。
  static const int maxAttempts = 6;

  /// 第 [attempts] 次失败后的下次重试时间；null 表示放弃。
  static DateTime? nextAttemptAfter(int attempts, DateTime now) {
    if (attempts >= maxAttempts) return null;
    final idx = (attempts - 1).clamp(0, backoff.length - 1);
    return now.add(backoff[idx]);
  }

  /// 403 直接永久失败；AUTH/RISK 也视为永久（账号态问题，重试无意义）。
  static bool isPermanent({int? httpStatus, String? failKind}) {
    if (httpStatus == 403) return true;
    final k = (failKind ?? '').toUpperCase();
    return k == 'AUTH' || k == 'RISK';
  }

  /// AUTH/RISK 需要暂停整个队列（账号态是全局的）。
  static bool shouldPauseQueue({int? httpStatus, String? failKind}) {
    final k = (failKind ?? '').toUpperCase();
    return k == 'AUTH' || k == 'RISK';
  }
}