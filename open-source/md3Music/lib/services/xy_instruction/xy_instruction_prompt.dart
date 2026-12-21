import 'dart:convert';

import 'xy_instruction_models.dart';

/// 生成给网页 AI 使用的规则文档与本地歌单摘要。
class XyInstructionPromptBuilder {
  XyInstructionPromptBuilder._();

  static const int maxSampleSongs = 5;

  static String buildRules() => '''
你是一个歌单查看与整理助手。根据我的请求，选择下面两种回复方式之一：

【A. 查看 / 检查 / 统计 / 列表类请求】
例如“检查歌单列表”“给我歌单列表”“有哪些歌”“统计来源”“检查重复”。
- 直接用简洁中文回答，不要输出 JSON。
- 只使用我提供的歌单摘要，不要编造不存在的歌单或歌曲。
- 如果摘要只有 sampleSongs（每张歌单前 5 首），而我要完整歌曲列表，明确说明“摘要只包含前 5 首样本”，并提示我复制“完整歌单内容”后再问。
- 不要回复“请告诉我如何整理歌单”；不要重复同一句回答。若重复提问，直接给出当前已知信息，或说明缺少的具体信息。

【B. 整理 / 修改 / 导出 / 结构化查询请求】
只输出一个 JSON 对象，不要输出解释文字。顶层字段：version（必须为 1）、intent（非空字符串）、ops（非空数组，按顺序执行，最多 20 条）。

允许的 op：
- create：新建空歌单。字段：target（新歌单名）、description（可选说明，最多 500 字）。
- delete：删除普通歌单。字段：playlist。执行后可撤销恢复。
- merge：按顺序合并多个歌单到新歌单。字段：sources（非空数组，最多 20 个）、target（新歌单名，不能已存在）、dedupe（默认 true）、match（exact 或 identity；exact 按相同曲目 ID 和来源去重，identity 按归一化歌名/歌手/版本标签/时长跨来源去重，默认 exact）。
- dedupe：对已有歌单原地去重。字段：playlist、match（exact/identity，默认 exact）。
- rename：重命名。字段：playlist、newName（不能重名）。
- sort：排序。字段：playlist、by（title/artist/album/duration）、order（asc/desc，默认 asc）；或 fields（最多 4 项，如 [{"by":"artist","order":"asc"},{"by":"title"}]）。
- reverse：反转顺序。字段：playlist。
- shuffle：随机打乱。字段：playlist、seed（可选整数，便于复现）。
- append：把来源歌曲追加到已有歌单。字段：playlist、sources（来源歌单名或数组，最多 20 个，不能包含目标自己）、where（可选筛选）、dedupe（默认 true）、limit（可选）。
- remove_songs：移除匹配歌曲。字段：playlist、where（必填）、limit（可选）。全部移除后歌单保留为空。
- keep_songs：只保留匹配歌曲（与 remove_songs 相反）。字段：playlist、where（必填）、limit（可选，最多保留前 N 首匹配歌曲）。没有匹配歌曲时整体失败，不修改歌单。
- clear：清空歌单全部歌曲。字段：playlist。执行后可撤销。
- extract：从来源歌单筛选歌曲创建新歌单。字段：source、target（不能已存在）、where（可选；省略则复制全部）、dedupe（默认 true）、limit（可选）。无匹配歌曲时不创建空歌单。
- inspect（别名 list）：只读查询，不修改数据。字段：scope（playlists / playlist / favorites；默认 playlists）、playlist（scope=playlist 时必填）、where（playlist 或 favorites 范围可用）、limit（可选）。
- export：只读导出歌单文本。字段：playlist、format（m3u 或 json，默认 m3u）。导出结果不会修改数据。
- favorite_add：把来源歌单中匹配的歌曲加入本地「我喜欢」。字段：sources（歌单名或数组，最多 20 个）、where（可选）、limit（可选）。
- favorite_remove：从本地「我喜欢」移除匹配歌曲。字段：where（必填）、limit（可选）。
- move：把匹配的唯一一首歌移动到指定位置。字段：playlist、where（必须只匹配一首歌）、position（1 开始的位置）。
- restore_order：按原始快照顺序恢复当前歌曲顺序；后来追加的歌曲排在末尾。字段：playlist。
- trim：裁剪歌单，只保留前 N 首或后 N 首。字段：playlist、keep（0 到 50000）、from（start 或 end，默认 start）。
- split：按字段拆分成多个新歌单。字段：playlist、by（artist/album/source_tag）、targetPrefix（可选前缀；默认“原歌单名 · ”）。超过 30 组会失败。

where 筛选对象（所有顶层条件按 AND 匹配；remove_songs/keep_songs/move 必须提供且至少一个条件）：
- title_contains / artist_contains / album_contains：不区分大小写子串匹配。
- title_not_contains / artist_not_contains / album_not_contains：不包含。
- title_equals / artist_equals / album_equals：不区分大小写完整匹配。
- source_tag：来源标签精确匹配；source_tag_prefix：来源标签前缀；source_tag_in：来源标签数组（最多 20 个）。空 sourceTag 按 kugou 处理。
- min_duration / max_duration：歌曲时长范围（秒，非负整数，min 不能大于 max）。
- any：OR 子条件数组（最多 10 个），至少一个子条件匹配；子条件内不支持嵌套 any。例如 {"title_contains":"Live","any":[{"artist_contains":"周杰伦"},{"artist_contains":"林俊杰"}]}。

规则：
1. 歌单名必须来自上下文摘要，逐字一致；不要使用内部 ID；不要猜测不存在的歌单名。
2. 找不到歌单、重名、目标已存在、来源重复、来源与目标相同、受保护歌单、没有匹配歌曲等情况会整体失败，不猜测、不覆盖。
3. 限制：单次最多 20 条 op；merge/append 来源最多 20 个；新歌单或追加后的歌单最多 50000 首；limit/position/keep 不超过 50000；trim keep 可为 0；split 最多 30 组。
4. 不支持：播放控制、从网络搜索添加新歌、标签/歌词/音质修改、跨来源同名歌曲在未指定 identity 时自动合并。favorite_add/favorite_remove 只修改本地「我喜欢」列表，不触发酷狗云端收藏同步。
5. 删除歌单、移除歌曲、清空、裁剪、拆分等会修改本地数据，但用户确认前会看到预览，并可在执行后撤销。
6. 歌单摘要中的 sampleSongs 仅用于理解歌单；sourceTags 可用于来源筛选；如果我说“完整歌单”而摘要标记 songsComplete=false，说明只有样本，提醒我复制完整歌单内容。
7. 只有我明确要求查看/检查/列表/统计时按【A】直接中文回答；我要求整理、修改、导出或结构化查询时按【B】输出 JSON。
8. 不要重复同一句回复；如果无法满足，请说明缺少的具体信息或限制，不要循环回复“请告诉我如何整理歌单”。
9. 只输出如下结构（op 可按需要替换）：
{
  "version": 1,
  "intent": "merge_and_clean",
  "ops": [
    {"op": "merge", "sources": ["歌单A", "歌单B"], "target": "合并结果", "dedupe": true},
    {"op": "remove_songs", "playlist": "合并结果", "where": {"title_contains": "Live"}}
  ]
}
''';

  static String buildContextJson(
    XyPlaylistSnapshot snapshot, {
    bool includeAllSongs = false,
  }) {
    final playlists = <Map<String, Object?>>[];
    for (final playlist in snapshot.playlists) {
      if (snapshot.protectedIds.contains(playlist.id)) continue;
      final songs = <Map<String, Object?>>[];
      final iterable = includeAllSongs
          ? playlist.songs
          : playlist.songs.take(maxSampleSongs);
      for (final song in iterable) {
        songs.add(<String, Object?>{
          'title': song.title,
          'artist': song.artist,
          if (includeAllSongs) ...<String, Object?>{
            'album': song.album,
            'durationSec': song.duration.inSeconds,
            'sourceTag': song.sourceTag ?? 'kugou',
          },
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
        if (includeAllSongs) 'songs': songs else 'sampleSongs': songs,
        'songsComplete': includeAllSongs,
        'sourceTags': <Map<String, Object?>>[
          for (final entry in tags.take(6))
            <String, Object?>{'tag': entry.key, 'count': entry.value},
        ],
      });
    }
    final payload = <String, Object?>{
      'playlists': playlists,
      'note': includeAllSongs
          ? 'songs 为完整歌曲列表；指令中引用歌单时只使用 name。'
          : 'sampleSongs 仅含前 5 首样本（songsComplete=false）；完整列表需复制“完整歌单内容”。',
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static String build(
    XyPlaylistSnapshot snapshot, {
    bool includeRules = true,
    bool includeContext = true,
    bool includeAllSongs = false,
  }) {
    final parts = <String>[];
    if (includeRules) parts.add(buildRules().trim());
    if (includeContext) {
      final title = includeAllSongs ? '完整歌单内容（只读上下文）：' : '歌单摘要（只读上下文）：';
      parts.add(
        '$title\n${buildContextJson(snapshot, includeAllSongs: includeAllSongs)}',
      );
    }
    return parts.join('\n\n');
  }
}
