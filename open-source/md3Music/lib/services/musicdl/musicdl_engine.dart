import 'musicdl_models.dart';

/// musicdl 的通用引擎协议。
///
/// 远程服务和逐源 Dart 实现都实现此接口。
/// 业务层只依赖此抽象，删除任意一种引擎不需要改动播放链路。
/// 可选能力：按歌曲元数据一次完成服务端 search + match + resolve。
/// 不修改 [MusicDlEngine] 的必需契约，只有支持的引擎才实现。
abstract class MusicDlMetadataResolver {
  Future<MusicDlResolveResult?> resolveByMetadata({
    required String name,
    required String artist,
    int? durationSec,
    required String quality,
    String songId = '',
  });
}

abstract class MusicDlEngine {
  String get id;
  bool get isAvailable;

  Future<List<String>> sources();

  Future<List<MusicDlTrack>> search(
    String keyword, {
    List<String>? sources,
    int limit = 10,
  });

  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  });

  Future<void> dispose() async {}
}
