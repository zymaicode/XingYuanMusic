import 'dart:convert';

import 'xy_instruction_models.dart';

/// 生成给网页 AI 使用的短规则文档与本地歌单摘要。
class XyInstructionPromptBuilder {
  XyInstructionPromptBuilder._();

  static const int maxSampleSongs = 20;

  static String buildRules() => '''
你是一个歌单整理指令生成器。只输出一个 JSON 对象，不要输出解释、Markdown 之外的文字或代码。

规则：
1. JSON 顶层固定字段：version（必须为 1）、intent（非空字符串，描述目的）、ops（非空数组，按顺序执行）。
2. 只允许以下 op，不要生成其他 op：
   - merge：按顺序合并多个歌单到新歌单。字段：sources（非空歌单名数组）、target（新歌单名，不能已存在）、dedupe（布尔值，默认 true；true 时按相同曲目 ID 和来源精确去重）。
   - dedupe：对已有歌单原地去重。字段：playlist（歌单名）。
   - rename：重命名已有普通歌单。字段：playlist、newName（不能与其他歌单重名）。
   - sort：对已有歌单排序。字段：playlist、by（title/artist/album/duration）、order（asc/desc，默认 asc）。
3. 歌单名必须来自上下文中提供的“歌单摘要”，逐字一致；没有提供摘要时不要猜测歌单名，也不要使用内部 ID。
4. 如果有重名歌单、找不到歌单、目标名已存在，指令会整体失败，不会猜测或覆盖。
5. 不支持删除歌单、向歌单添加新歌曲、跨来源同曲合并、标签或播放控制。
6. 歌单摘要中的歌曲只用于理解歌单内容，指令中引用歌单只需写名称。
7. 单次最多生成 20 条 op。
8. 只输出如下结构：
{
  "version": 1,
  "intent": "merge_playlists",
  "ops": [
    {"op": "merge", "sources": ["歌单A", "歌单B"], "target": "合并结果", "dedupe": true}
  ]
}
''';

  static String buildContextJson(XyPlaylistSnapshot snapshot) {
    final playlists = <Map<String, Object?>>[];
    for (final playlist in snapshot.playlists) {
      if (snapshot.protectedIds.contains(playlist.id)) continue;
      final samples = <Map<String, String>>[];
      for (final song in playlist.songs.take(maxSampleSongs)) {
        samples.add(<String, String>{
          'title': song.title,
          'artist': song.artist,
        });
      }
      playlists.add(<String, Object?>{
        'name': playlist.name,
        'songCount': playlist.songCount,
        'sampleSongs': samples,
      });
    }
    final payload = <String, Object?>{
      'playlists': playlists,
      'note': 'sampleSongs 仅用于理解歌单内容；指令中引用歌单时只使用 name。',
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static String build(
    XyPlaylistSnapshot snapshot, {
    bool includeRules = true,
    bool includeContext = true,
  }) {
    final parts = <String>[];
    if (includeRules) parts.add(buildRules().trim());
    if (includeContext) {
      parts.add('歌单摘要（只读上下文）：\n${buildContextJson(snapshot)}');
    }
    return parts.join('\n\n');
  }
}
