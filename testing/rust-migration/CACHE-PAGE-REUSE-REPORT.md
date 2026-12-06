# C + B：直链缓存 + 页面全量复用

> 日期：2026-12-06

---

## C：跨会话直链缓存

### ll music 的实现

```dart
// LinGovernanceDb
static const urlCacheTtl = Duration(minutes: 25);
static const Duration urlRenewAhead = Duration(seconds: 60);

Future<String?> getCachedUrl(String songId) async {
  final now = ClockSkewService.instance.now();   // 用校正时钟
  final age = now.difference(created);
  if (age > urlCacheTtl - urlRenewAhead) return null;   // 提前 60 秒视为过期
  return url;
}
```

### 关键设计：提前续期

不是等 25 分钟整才失效，而是**第 24 分钟就当作过期重新取**。

ll music 的原注释：

> 避免「取到直链时还剩 20 秒，播到一半断流」（TRD §24 要求提前 30~60s 刷新）。

### 另一个关键：时钟校正

`getCachedUrl` 用的是 `ClockSkewService.now()` 而非 `DateTime.now()`。

设备时钟不准会误判：

| 偏差 | 后果 |
| --- | --- |
| 偏快 | 把有效直链当过期 → 反复取链 |
| 偏慢 | 把过期直链当有效 → 播一半断流 |

### 接入点

`xy_playback_bridge.resolveFor()`：

```dart
// 搜索之前先查缓存
if (songId.isNotEmpty) {
  final cached = await LinGovernanceDb.instance.getCachedUrl(songId);
  if (cached != null && cached.isNotEmpty) {
    return XyResolveResult(url: cached, source: 'cache', ...);
  }
}

// 取链成功后写缓存
if (songId.isNotEmpty) {
  unawaited(LinGovernanceDb.instance.saveUrl(songId, gotUrl, r.quality));
}
```

### 实测状态

机制已接入，但**发现页的歌曲 id 不适合做缓存键**（与落雪体系的 song.id 不同）。

真正能命中缓存的场景：

| 场景 | 能否命中 |
| --- | --- |
| 同一首歌连续播放（暂停/继续） | ✅ 播放器内部复用，不走取链 |
| 切歌再切回（25 分钟内） | ⚠️ 取决于 songId 是否稳定 |
| 冷启动后播放上次的歌 | ⚠️ 同上 |

**诚实结论：机制到位，但需要 songId 稳定才能真正发挥。**

---

## B：页面全量复用

### playlist_page（2678 行）

整体替换。ll music 比我们多 727 行，分类：

| 类别 | 行数 |
| --- | --- |
| 其它（排序/折叠/转场） | 637 |
| 落雪成员 | 55 |
| 滚动折叠 | 31 |
| 本地歌单 | 4 |

关键新增能力：

| 能力 | 说明 |
| --- | --- |
| **歌单歌曲排序保存** | `savePlaylistTrackOrder` → `/playlist/track/order` |
| **我喜欢混合成员** | 落雪成员（仅本地）前置 + 云端酷狗成员在后 |
| 顶栏折叠优化 | `ValueNotifier` 阈值切换，SliverAppBar 只重建 1-2 次/滚屏 |
| 转场优化 | `[FlashTrace]` 让路转场计时 |

### search_page（1933 行）

整体替换。带回：

| 能力 | 说明 |
| --- | --- |
| **双源并列** | 酷狗源 + 洛林源分段标签 |
| **洛林歌单搜索** | `songList.search` 归一 |
| **搜索提交防重** | `_searchInFlight` |
| **输入态边界** | 只在空↔非空切换时重建 |
| **不可播放原因标注** | `UnplayableReason` 6 类 |
| 封面补取 | `LinRuntime` |

### SettingsRepository 补两个方法

`getShowLinInSearch` / `setShowLinInSearch` —— 双源开关。

**注意**：没有整体替换 `settings_repository.dart`，因为我们的版本有 ll music 没有的**液态玻璃**功能（`getLiquidGlassEnabled` 等）。整体替换会导致 26 个错误。

---

## 验证

```
[XyBridge] 共装载 7 个源
[LinSearch] "I Tried Sadie Jean" => 81 条，耗时 988ms
            （各平台: kg=711ms, kw=752ms, ...）
[XyBridge] 目标 <<I Tried>> 源=kg 平台=kg
[LinBoot] 探活 builtin:xinglan/mg => OK (词=晴天 样本1 音质=128k)
[LinBoot] 巡检 builtin:xinglan/mg => OK
```

| 项 | 结果 |
| --- | --- |
| 编译错误 | **0** |
| 源装载 | 7 个 |
| 搜索 | 988ms（4 平台并发） |
| 后台巡检 | ✅ 自动运行 |

---

## 累计复用统计

| 类别 | 规模 |
| --- | --- |
| `services/lin/` | 30 文件 4114 行 |
| `services/cloud/` | 4 文件 606 行 |
| `modules/lin_source/` | 6 文件 1936 行 |
| `modules/playlist/` | 4 文件 3402 行 |
| `modules/search/` | 4 文件 2780 行 |
| `data/` | 5 文件 1300 行 |
| `widgets/` | 1 文件 231 行 |
| **合计** | **54 文件 14369 行** |
