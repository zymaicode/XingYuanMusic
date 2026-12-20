import 'dart:convert';

import 'xy_instruction_models.dart';

/// 生成给网页 AI 使用的短规则文档与本地歌单摘要。
class XyInstructionPromptBuilder {
  XyInstructionPromptBuilder._();

  // [XY] v0.5.2：网页 AI 只需要少量曲目样本理解歌单；5 首可显著缩短上下文，
  // 避免歌单很多时提示词过长被网页 AI 截断。
  static const int maxSampleSongs = 5;

  static String buildRules() => '''
你是一个歌单整理指令生成器。只输出一个 JSON 对象，不要输出解释文字。

规则：
1. JSON 顶层字段：version（必须为 1）、intent（非空字符串，描述目的）、ops（非空数组，按顺序执行，最多 20 条）。
2. 只允许以下 op，不要生成其他 op：
   - create：新建空歌单。字段：target（新歌单名）、description（可选说明，最多 500 字）。
   - delete：删除一个普通歌单。字段：playlist。删除后可用撤销恢复。
   - merge：按顺序合并多个歌单到新歌单。字段：sources（非空歌单名数组，最多 20 个）、target（新歌单名，不能已存在）、dedupe（布尔值，默认 true；按相同曲目 ID 和来源精确去重）。
   - dedupe：对已有歌单原地去重。字段：playlist。
   - rename：重命名已有普通歌单。字段：playlist、newName（不能与其他歌单重名）。
   - sort：对已有歌单排序。字段：playlist、by（title/artist/album/duration）、order（asc/desc，默认 asc）。
   - reverse：反转歌单曲目顺序。字段：playlist。
   - shuffle：随机打乱歌单顺序。字段：playlist、seed（可选整数，用于复现结果）。
   - append：把来源歌单的歌曲追加到已有歌单末尾。字段：playlist（目标歌单）、sources（来源歌单名或数组，最多 20 个，不能包含目标自己）、where（可选筛选条件）、dedupe（默认 true，避免追加已有曲目）、limit（可选，最多追加数量）。
   - remove_songs：从已有歌单移除匹配歌曲。字段：playlist、where（必填筛选条件）、limit（可选，最多移除数量）。歌曲全部移除后歌单仍保留为空歌单。
   - extract：从来源歌单筛选歌曲创建新歌单。字段：source（来源歌单）、target（新歌单名，不能已存在）、where（可选筛选；省略时复制全部歌曲）、dedupe（默认 true）、limit（可选，最多提取数量）。没有匹配歌曲时不会创建空歌单。
3. where 是筛选对象，所有填写的条件按 AND 匹配；remove_songs 必须提供且至少一个条件：
   - title_contains / artist_contains / album_contains：不区分大小写的子串匹配。
   - title_equals / artist_equals / album_equals：不区分大小写的完整匹配。
   - source_tag：来源标签精确匹配；source_tag_prefix：来源标签前缀匹配。
   - min_duration / max_duration：歌曲时长范围（秒，非负整数，min 不能大于 max）。
4. 歌单名必须来自上下文中提供的“歌单摘要”，逐字一致；没有提供摘要时不要猜测歌单名，也不要使用内部 ID。
5. 如果有重名歌单、找不到歌单、目标名已存在、来源重复，指令会整体失败，不会猜测或覆盖。
6. 单次限制：merge/append 最多 20 个来源；新歌单或追加后的歌单最多 50000 首；limit 为 1 到 50000 的整数。
7. 不支持：播放控制、跨来源同曲自动合并、从网络搜索添加新歌、标签、歌词或音质修改。删除歌单和移除歌曲会修改本地数据，但用户确认前会先看到预览，并可在执行后撤销。
8. 歌单摘要中的 sampleSongs 仅用于理解歌单内容；sourceTags 可用于 source_tag/source_tag_prefix 筛选；指令中引用歌单只需写名称。
9. 根据我在同一条消息中提出的整理需求生成 JSON；如果我没有说明需求，只回复“请告诉我如何整理歌单”，不要自行编造操作。
10. 只输出如下结构（op 可按需要替换）：
{
  "version": 1,
  "intent": "merge_and_clean",
  "ops": [
    {"op": "merge", "sources": ["歌单A", "歌单B"], "target": "合并结果", "dedupe": true},
    {"op": "remove_songs", "playlist": "合并结果", "where": {"title_contains": "Live"}}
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
      final tagCounts = <String, int>{};
      for (final song in playlist.songs) {
        final tag = song.sourceTag ?? 'kugou';
        tagCounts[tag] = (tagCounts[tag] ?? 0) + 1;
      }
      final tags = tagCounts.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      playlists.add(<String, Object?>{
        'name': playlist.name,
        'songCount': playlist.songCount,
        'sampleSongs': samples,
        'sourceTags': <Map<String, Object?>>[
          for (final entry in tags.take(6))
            <String, Object?>{'tag': entry.key, 'count': entry.value},
        ],
      });
    }
    final payload = <String, Object?>{
      'playlists': playlists,
      'note':
          'sampleSongs 仅用于理解歌单内容；指令中引用歌单时只使用 name；sourceTags 可用于 where.source_tag / source_tag_prefix。',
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
