import 'musicdl_models.dart';

/// musicdl 的通用引擎协议。
///
/// 本地内嵌 Python、远程服务和逐源 Dart 实现都实现此接口。
/// 业务层只依赖此抽象，删除任意一种引擎不需要改动播放链路。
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
