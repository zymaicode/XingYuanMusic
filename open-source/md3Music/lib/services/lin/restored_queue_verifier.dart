// [Luolin] T-048 恢复队列的后台重验（TRD §25）。
//
// 现状：冷启动恢复只重验「当前曲」，其余条目一律把 URL 清空后就不管了——
// 用户切过去才发现播不了，而且此时没有任何原因标签。
// TRD 要求：逐条重验、**本地文件 > 在线源（按条目原属源，不跨源）**、不阻塞 UI。
//
// 本文件只放**可单测的纯逻辑**（分类 + sourceTag 解析 + 预算裁剪），
// 真正的网络/文件访问在 PlayerProvider 的后台任务里做。
// 铁律 10（可逆）：删本文件 + 移除调用即回到「只验当前曲」原状。
import '../../data/models/song.dart';

enum QueueEntryKind {
  localFile,   // 本地文件（优先，最可靠）
  linOnline,   // 洛林条目：按 sourceTag 里的平台取链
  kugouOnline, // 酷狗在线条目
  other,
}

class RestoredQueueVerifier {
  RestoredQueueVerifier._();

  /// 单次恢复最多重验多少条（避免长队列把网络与电量打满）。
  static const int maxVerifyCount = 30;
  /// 单次恢复总预算（超出就停，剩余留到用户切歌时再验）。
  static const Duration budget = Duration(seconds: 12);

  /// 从 `lin:<platform>:<platform>` 解析平台；格式不符返回 null。
  static String? platformOfSourceTag(String? tag) {
    if (tag == null || tag.isEmpty) return null;
    final parts = tag.split(':');
    if (parts.length < 2) return null;
    if (parts[0] != 'lin') return null;
    final p = parts[1].trim();
    return p.isEmpty ? null : p;
  }

  static QueueEntryKind classify(Song song) {
    final local = song.localPath;
    if (local != null && local.isNotEmpty) return QueueEntryKind.localFile;
    if (song.sourceTag != null && song.sourceTag!.isNotEmpty) {
      return platformOfSourceTag(song.sourceTag) == null
          ? QueueEntryKind.other
          : QueueEntryKind.linOnline;
    }
    if (song.isOnline) return QueueEntryKind.kugouOnline;
    return QueueEntryKind.other;
  }

  /// 优先级：本地文件先验（便宜且确定性高），再看在线条目。
  static int priority(Song song) => switch (classify(song)) {
    QueueEntryKind.localFile => 0,
    QueueEntryKind.linOnline => 1,
    QueueEntryKind.kugouOnline => 2,
    QueueEntryKind.other => 3,
  };

  /// 选出本轮要重验的条目（已按优先级排序并裁剪到上限）。
  static List<Song> pickForVerification(List<Song> queue) {
    final indexed = <MapEntry<int, Song>>[];
    for (var i = 0; i < queue.length; i++) {
      indexed.add(MapEntry(i, queue[i]));
    }
    indexed.sort((a, b) {
      final byP = priority(a.value).compareTo(priority(b.value));
      return byP != 0 ? byP : a.key.compareTo(b.key);
    });
    return indexed.take(maxVerifyCount).map((e) => e.value).toList();
  }
}