# 54 个「ll music 更多」文件逐项判定

> 日期：2026-12-06
> 方法：逐个 `git diff` 提取 ll music 独有的行，按「是否值得补」分类

---

## 一、应该补（稳定性/功能缺口，9 项）

### 1. `player_provider.dart`（ll 多 159 行）★最高价值

| 机制 | 说明 |
| --- | --- |
| `_LinPlayResult` 结构 | `url` / `quality` / `failLabel` / `switchedSong` |
| **T-027 换源歌词校准窗口** | 跨源切换时校准歌词位置偏差；只在跨源时开，普通切歌不开 |
| **T-048 恢复后后台逐条重验** | 先显示再验、不产生云端写入、失败只灰化不删（R-5） |
| **C方案 候选池重试** | 当前源失败时取同曲同版本强候选逐个重试，评分≥80、最多 3 个、用户无感 |
| **F-009 失败原因表** | `key = song.id`，供列表/播放页展示灰化 chip |
| **Hi-Res 映射修正** | `flac24bit` → `hires`（内置 kg 源不含 flac24bit，否则「无启用的源」） |

ll music 原注释：

> Hi-Res 曾映射 flac24bit，但内置 kg 源（xinghai/xinglan）的 kg qualitys 不含 flac24bit
> → 候选过滤后无源 → 「无启用的源」播放失败。改用 hires（各源普遍支持）更贴合实际（R-3 不虚标）。

### 2. `song_list_item.dart`（ll 多 170 行）

| 机制 | 说明 |
| --- | --- |
| **来源徽章** | `sourceTag` → 显示「洛林·kg」，复用 titleSmall/labelSmall，不引入自定义视觉 |
| **T-038 分级引导** | 点击已灰化的歌：第 1 次静默、第 2 次轻提示、第 3 次起给引导面板 |
| **用户可永久静默** | 但原因标签仍显示 |

### 3. `songs_page.dart`（ll 多 63 行）

| 机制 | 说明 |
| --- | --- |
| **排序持久化** | `SongSortBy { title, artist, dateAdded }`，切页返回后保持上次选择 |
| **一起听房主拦截** | 房主房间内本地音乐不能本地起播（本地文件无 hash 可上报） |

### 4. `favorite_lists_cache.dart`（ll 多 10 行）

> T-037：账号切换必须清理云缓存，避免 A 的云歌单显示给 B（TRD §18.2-5）。
> 只清「云端快照」，不动本地歌单（本地混合歌单是设备资产）。

**这是真实的串号风险。**

### 5. `lyrics_view.dart`（ll 多 48 行）

| 机制 | 说明 |
| --- | --- |
| **F-025 两级确认** | 单击选中（不跳转），行尾播放按钮点它才 seek |
| 叠加层实现 | 选中态变化不重建歌词 ListView |

### 6. `playlist_songs_loader.dart`（ll 多 3 行）

歌单歌曲加载的小修正。

### 7. `platform_capabilities.dart`（ll 多 6 行）

系统音效链的平台能力判定补充（均衡器/音效库/响度归一的 Root 原因说明）。

### 8. `import_playlist_page.dart`（ll 多 144 行）

| 机制 | 说明 |
| --- | --- |
| 第三方分享链接解析 | WebView 跑落雪 `songList` + 酷狗音源探测 |
| 源选择模式应用 | 全酷狗/全落雪/auto 恢复默认/custom 不动 |
| 导入到本地混合歌单 | |

### 9. `favorites_provider.dart`（ll 多 63 行）

> T-037/T-015：当前账号标识（与 `LocalPlaylistRepository.accountResolver` 同口径）。

账号切换相关，与第 4 项配套。

---

## 二、不补（纯 UI 微调 / 我们已有更完整实现，45 项）

### A 类：纯间距微调（无功能变化）

| 文件 | 差异内容 |
| --- | --- |
| `user_center_page.dart` | `Gap(AppSpacing.lg)` / `SizedBox(width: 3)` 等间距调整 |
| `home_page.dart` | `SliverToBoxAdapter` 包裹、`Text('暂无数据')` |
| `equalizer_settings_page.dart` | `_BandSlider` 参数微调 |
| `playback_center_sheet.dart` | 0 关键行 |
| `player_playlist_view.dart` | 0 关键行 |
| `car_mode_exit.dart` | 0 关键行 |
| `playlist_swipe_driver.dart` | 0 关键行 |
| `player_cover_morph*.dart`（3 个） | 0 关键行 |
| `am_artist_photo_cover.dart` | 0 关键行 |
| `player_panel_frame.dart` | 0 关键行 |
| `comments_view.dart` / `comment_compose_sheet.dart` | UI 微调 |
| 其余 20+ 个 | 3~9 行 UI 调整 |

### B 类：我们已有更好的实现

| 文件 | ll music 的 | 我们的 |
| --- | --- | --- |
| `theme_provider.dart` | `PlayerStyle { md3, am, lin }` 三选一 | **液态玻璃 + 更多风格** |
| `apple_lyrics/*` | 基础歌词渲染 | **对唱布局 + 背景增透赋色 + 歌词选中** |
| `responsive_layout.dart` | 1180 行 | **1831 行**（更完整） |
| `settings_page.dart` | 8757 行 | **9544 行** |

### C 类：落雪专属，与我们的「单一去重」设计冲突

| 文件 | 说明 |
| --- | --- |
| `launchpad_page.dart` | 隐藏 tab 长按启用（2 秒），依赖落雪 tab 体系 |
| `guest_play_confirm_dialog.dart` | 一起听访客确认 |
| `ai_recommend_sheet.dart` | ll music 的 AI 推荐，我们无对应后端 |
| `mcp_agent_section.dart` | ll music 的 MCP 接入 |

### D 类：平台专属（Android 不适用）

| 文件 | 说明 |
| --- | --- |
| `github_release_client.dart` | Windows 更新器 |
| `remote_storage_page.dart` | 桌面端远程存储 |
| `offline_banner.dart` | 桌面端离线提示 |
| `onboarding_content.dart` | 引导页文案（9 行） |

---

## 三、判定汇总

| 分类 | 数量 | 处理 |
| --- | --- | --- |
| **应该补** | **9** | 本轮实施 |
| 纯 UI 微调 | ~30 | 不补 |
| 我们更好 | ~8 | 不补 |
| 架构冲突 | ~4 | 不补 |
| 平台专属 | ~3 | 不补 |

### 9 项的实施优先级

| 优先 | 项 | 理由 |
| --- | --- | --- |
| **P0** | `player_provider` 的 4 个机制 | 播放稳定性核心 |
| **P0** | `favorite_lists_cache` 账号切换清缓存 | **真实串号风险** |
| **P1** | `song_list_item` 来源徽章 + 分级引导 | 用户理解「为什么不能播」 |
| **P1** | `lyrics_view` 两级确认 | 防误触跳转 |
| **P2** | `songs_page` 排序持久化 | 体验一致性 |
| **P2** | `platform_capabilities` 能力说明 | 诊断清晰度 |
| **P3** | `import_playlist_page` | 功能补齐 |
