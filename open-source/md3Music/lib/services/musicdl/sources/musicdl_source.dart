import '../musicdl_models.dart';

/// 一个可独立迁移的 Dart 原生源。
abstract class MusicDlSource {
  String get sourceId;
  String get platform;

  Future<List<MusicDlTrack>> search(String keyword, {int limit = 10});

  Future<MusicDlResolveResult?> resolve(
    MusicDlTrack track, {
    required String quality,
  });
}
