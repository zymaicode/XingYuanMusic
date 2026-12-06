// [Luolin] T-015 outbox 消费者：把待处理云操作真正发出去。
//
// 触发点：① 应用启动后；② 每次入队后；③ 定时（默认 30s，仅在有 pending 时）。
// 约束：只消费**当前账号**的 op；AUTH/RISK 后整体暂停，等用户重新登录或手动重试。
// 铁律 10（可逆）：删本文件 + 移除 start() 调用即回到「不消费」原状。
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../services/kugou_api/kugou_api_client.dart';
import 'cloud_outbox.dart';
import 'cloud_outbox_policy.dart';

class CloudOutboxRunner {
  CloudOutboxRunner._();
  static final CloudOutboxRunner instance = CloudOutboxRunner._();

  Timer? _timer;
  bool _ticking = false;

  /// 当前账号（与 LocalPlaylistRepository.accountResolver 同源口径）。
  static String currentAccountId() {
    final uid = KugouApiClient().userid;
    return (uid == null || uid.isEmpty) ? 'local:guest' : 'kg:$uid';
  }

  void start({Duration interval = const Duration(seconds: 30)}) {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => unawaited(tick()));
    unawaited(tick());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// 消费一轮当前账号的到期操作。返回成功条数。
  Future<int> tick() async {
    if (_ticking) return 0;
    final api = KugouApiClient();
    final account = currentAccountId();
    // 未登录时游客队列没有可写的云端目标，跳过（避免无意义失败计数）
    if (account == 'local:guest' || !api.isLoggedIn) return 0;
    _ticking = true;
    var okCount = 0;
    try {
      final box = CloudOutbox.instance;
      final due = await box.due(accountId: account);
      if (due.isEmpty) return 0;
      debugPrint('[OutboxRunner] 本轮 ${due.length} 条');
      for (final op in due) {
        try {
          Map<String, dynamic>? resp;
          switch (op.kind) {
            case CloudOpKind.addTrack:
              final payload = op.payload;
              if (payload == null) {
                await box.markFailure(op.id, failKind: 'BAD_OP', error: '缺少 payload');
                continue;
              }
              resp = await api.addPlaylistTracks(op.listId, payload);
              break;
            case CloudOpKind.removeTrack:
              resp = await api.deletePlaylistTracks(op.listId, op.fileIds.join(','));
              break;
          }
          // 上游成功判据：返回非空且 status==1（缺 status 时以非空视为成功）
          final status = resp?['status'];
          final success = resp != null && (status == null || status == 1);
          if (success) {
            await box.markSuccess(op.id);
            okCount++;
          } else {
            await box.markFailure(op.id, error: 'resp=$resp');
          }
        } catch (e) {
          await box.markFailure(op.id, error: '$e');
        }
      }
    } finally {
      _ticking = false;
    }
    debugPrint('[OutboxRunner] 成功 $okCount 条');
    return okCount;
  }

  @visibleForTesting
  bool get isTicking => _ticking;
}