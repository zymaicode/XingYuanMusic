import 'playlist.dart';

/// 本地歌单指令编辑使用的只读快照。
class PlaylistEditSnapshot {
  final String fingerprint;
  final List<Playlist> playlists;
  final String currentAccount;
  final Set<String> protectedIds;

  const PlaylistEditSnapshot({
    required this.fingerprint,
    required this.playlists,
    required this.currentAccount,
    required this.protectedIds,
  });
}

class PlaylistEditConflictException implements Exception {
  final String message;
  const PlaylistEditConflictException([this.message = '歌单内容已变化，请重新生成预览']);

  @override
  String toString() => message;
}

class PlaylistEditValidationException implements Exception {
  final String message;
  const PlaylistEditValidationException(this.message);

  @override
  String toString() => message;
}
