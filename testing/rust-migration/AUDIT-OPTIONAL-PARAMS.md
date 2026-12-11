# 审计：可选参数里藏着的功能开关（v0.1.8）

> 日期：2026-12-11 ｜ 对应版本：v0.1.8
> 起因：v0.1.6 那个「音源探测缓存永远是 0/0」—— 根因是一个 `String songId = ''` 的默认值。
> 目标：把同类隐患一次扫清，并给未来的签名设计留下判断标准。

---

## 1. 这类 bug 长什么样

```dart
Future<X?> resolveFor({
  String songId = '',     // ← 默认值
  ...
}) async {
  if (songId.isNotEmpty) {          // ← 空就「安静地什么都不做」
    await cache.save(songId, url);
  }
}
```

三个调用点都漏传 → 编译通过、分析器通过、运行时**没有任何报错**，只是：
缓存永远不写、负反馈永远记不上、统计永远是 0。

**一个默认值能静默关掉三个功能，而所有工具链都说「一切正常」。**

判据不是「参数可不可选」，而是：**漏传之后，程序是报错，还是安静地少做一件事？**

---

## 2. 怎么扫的

| 口径 | 值 |
| --- | --- |
| 扫描范围 | `lib/` 全部 677 个 dart 文件（重点 `services/` `providers/` `data/` 共 220 个） |
| 模式 A | 标识类参数带中性默认值：`String xxx = ''`、`List xxx = []` |
| 模式 B | 可空标识参数且函数体内有 null/empty 守卫 |
| 命中 | 模式 A 9 条；模式 B 60 条 |

模式 B 是重点：**参数可空 + 体内有守卫**，说明「传了做一件事、不传就不做」——正是这类 bug 的形状。

---

## 3. 结论总表

| # | 签名 | 位置 | 漏传后果 | 结论 |
| --- | --- | --- | --- | --- |
| 1 | `resolveFor(songId = '')` | `xy_playback_bridge.dart` | 直链缓存/负反馈/探测统计全静默失效 | **已改 required**（v0.1.7） |
| 2 | `fetchLrc(platform?, scriptId?, musicInfo?)` | `xy_lyric_bridge.dart` | 不报错，但每次取词**先跑一次全量搜索+取链** | **改调用顺序**（v0.1.8） |
| 3 | `resolve(songId?)` | `luolin_source_service.dart` | 无（观测性调用本就不该记负反馈） | **保留可选**（有意设计） |
| 4 | `buildCommentDeleteArgs(specialId?, tid?)` | `comment_delete.dart` | 返回 null，调用方不显示删除入口 | **保留可选**（有明确空值契约） |
| 5 | `songId = ''` ×4 | `media_notification_service.dart` | 通知栏封面/收藏态降级 | **保留**（UI 层降级可接受） |
| 6 | `String? albumId / ppageId / ...` ×47 | `kugou_api_client.dart` | 无（上游可选查询参数） | **保留**（语义就该可选） |
| 7 | `ownerUserId = '' / backgroundUrl = ''` | `listen_together_provider.dart` | 一起听（该功能已置空） | **保留**（非核心路径） |
| 8 | `artUrlOverride` | `player_provider.dart` | 封面不覆盖，用默认 | **保留**（覆盖语义） |

统计：扫描命中 69 条，**真正需要动的 2 条**，其余 67 条保留可选。

→ **命中率 3%**。这类 bug 稀缺但致命，人眼 review 基本抓不到，只能靠「编译器 + 判断标准」。

---

## 4. 第二个实例：歌词桥的「缓存建好了没人先用」

### 4.1 现象

`XyPlaybackBridge` 每次取链成功后都会写一份元数据（`xy_playback_bridge.dart:330`）：

```dart
// [XY] 缓存取链元数据，供歌词请求直连复用（不再重新搜索）
_musicInfoCache[_cacheKey(name, artist)] = _MusicInfoEntry(
  musicInfo: ..., platform: platform, scriptId: r.scriptId, at: now);
```

注释写得很清楚：给歌词请求复用。`fetchLrc` 里也确实查了它（`bridge.musicInfoOf`）。

**但顺序是反的。**

```dart
// 改之前：第一步就跑了最慢的
final primed = await _primeForLyric(name, artist, onLog);

// 第 128 行才轮到缓存
if (scriptId == null || scriptId.isEmpty) {
  final cachedInfo = bridge.musicInfoOf(name, artist);
  ...
}
```

`_primeForLyric` 内部是 `searchAll`（全量搜索）→ 逐个候选 `resolve`（完整取链）。
也就是说：**每次取歌词都先做一次全网搜索 + 一次取链**，才轮到那份早就存好的元数据。

### 4.2 改法

把顺序按「从快到慢」重排：

| 序 | 来源 | 代价 |
| --- | --- | --- |
| 1 | 调用方显式传入 `platform + scriptId + musicInfo` | 零搜索 |
| 2 | bridge 里上次取链留下的元数据 | 零搜索 |
| 3 | `_primeForLyric`（搜索 + 取链预热） | 最慢，只在前两步都空时跑 |
| 4 | 各源搜索兜底 | — |

三个来源统一成同一个 `_LyricPrime`，后续内置歌词/脚本 action 两条分支完全不变 —— **行为等价，只是不再白跑一遍**。

---

## 5. 判断标准（给未来）

新增/改动参数时按这四条判：

### 必须 `required`

- 它是**钥匙**：缓存 key、负反馈 key、账本/统计 key。漏传 = 功能静默关闭（v0.1.6 的 `songId`）。
- 它是**资源定位**：没有它，函数只能猜；猜错比报错更糟。

### 应该可选

- 它是**过滤条件**：`albumId`、`page`。不传 = 不过滤，语义完整。
- 它是**可观测性开关**：`chargeFailure`、`chargeNegativeFeedback`。默认值本身就是产品决策。
- 它有**明确的空值契约**：`buildCommentDeleteArgs` 返回 null 表示「调用方别显示入口」。

### 灰色地带：可空但会走降级路径

`fetchLrc` 的 `platform/scriptId/musicInfo` 属于这类：不传不算错，程序也能出结果，**只是变慢**。

原则：**保留可选，但必须先把「已知来源」试完再走慢路径。**

反例（改之前的 `fetchLrc`）：先跑最慢的，再查缓存 —— 缓存等于没建。

### 自检问句

> 如果这个参数传空，我是**报错**，还是**安静地少做一件事**？

若是后者，它要么改 `required`，要么必须有一个「先用已知数据」的前置分支。

---

## 6. 没改的部分与理由

| 项 | 数量 | 理由 |
| --- | --- | --- |
| 酷狗 API 可选参数 | 47 | 上游接口的可选查询条件，语义正确 |
| 通知/媒体控制 `songId` | 4 | UI 层降级可接受；改 required 会牵动整条通知链路且收益为零 |
| 一起听相关 | 2 | 该功能按产品决策已置空（CLAUDE §4） |
| 观测性 `songId` | 1 | **有意**可选：搜索着色/批量体检不该写负反馈（`luolin_source_service.dart:412` 有注释） |

---

## 7. 已知遗留

| 项 | 说明 |
| --- | --- |
| 没有自动化守卫 | 本轮靠人工扫。理想做法是加自定义 lint，或对关键桥接方法写测试断言参数非空 |
| 歌词收益未量化 | 本轮只重排顺序；到底省多少毫秒要真机对比（埋点日志：`[XyLyric] 复用取链元数据（零搜索）`） |
