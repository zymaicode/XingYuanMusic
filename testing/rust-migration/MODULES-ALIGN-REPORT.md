# B + C：modules 逐目录对齐完成

> 日期：2026-12-06

---

## 前置澄清：播放页不复用

用户明确要求：**播放页使用 md3Music 原版，不采用 ll music 的自研播放页。**

### 核实结果

| 项 | 文件 | 行数 |
| --- | --- | --- |
| ll music 有、我方缺 | `lin_disc_artwork.dart`（黑胶唱片） | 215 |
| 我方独有 | `cover_swipe_flip_physics.dart` | 190 |

我方 player 目录 **53 文件 37172 行**，与 ll music **37915 行**基本持平。

**结论：播放页保持 md3 原版，`lin_disc_artwork.dart` 不复制。**

---

## B：逐目录对齐

### 扫描范围

排除已完成的 `player` / `lin_source` / `search` / `playlist`，逐个目录对比文件集合。

### 结果：只缺 1 个文件

| 目录 | 缺失 |
| --- | --- |
| `lin_selfcheck` | `lin_selfcheck_page.dart`（343 行） |
| 其余 20+ 个目录 | **无缺失** |

### 已补齐

`lin_selfcheck_page.dart`（343 行）—— ll music 的运行时自检页。

它逐步验证：

```
宿主服务 → 运行时初始化 → fixture 源加载 → init
  → dispatch → crypto 同步语义 → 真实社区源取链
```

**这正是我此前排查 ERR-0002（歌词平台错配）、ERR-0003（Rust 懒加载）时缺的工具。**

已接入路由 `/lin_selfcheck`。

---

## C：settings 目录对齐

### 文件集合：完全一致

12 个文件逐一对应，无缺失、无独有。

### 内容差异：我方反而更多

| 文件 | ll music | 我方 | 差 |
| --- | --- | --- | --- |
| `settings_page.dart` | 8757 | **9544** | **+787** |
| `settings_search_index.g.dart` | 245 | **1032** | **+787** |
| `lyric_animation_settings_page.dart` | 1121 | **1275** | **+154** |
| `desktop_lyric_settings_panel.dart` | 1149 | **1281** | **+132** |

多出的部分是我方独有能力（液态玻璃、XY 桥接等）。

### 设置搜索索引精确对比

```
ll music: 235 条
我方:    251 条
ll 有但我们缺: 1 条
  → 镜像下载网站
```

### 这一个差异不该补（关键判断）

| 项 | ll music | 我方 |
| --- | --- | --- |
| 常量 | `updateMirrorWebsiteUrl` | `updateOfficialWebsiteUrl` |
| 地址 | **`git.hiwiki.org`**（第三方镜像站） | `md3music.ccwu.cc`（官方站） |

`git.hiwiki.org` 是 **ll music 作者自己的镜像站**，指向的项目正是 md3music 的一个 fork。

**给我们的应用加一个指向别人镜像站的入口没有意义。** 我们的官方站更合适。

---

## 验证

| 项 | 结果 |
| --- | --- |
| 编译错误 | **0** |
| 构建 | ✅ 成功 |
| 首帧 | 3129ms |
| 崩溃 | 无 |

---

## 累计复用总览

| 类别 | 规模 |
| --- | --- |
| `services/lin/` | 30 文件 4114 行 |
| `services/cloud/` | 4 文件 606 行 |
| `modules/lin_source/` | 6 文件 1936 行 |
| `modules/playlist/` | 4 文件 3402 行 |
| `modules/search/` | 4 文件 2780 行 |
| `modules/lin_selfcheck/` | 1 文件 343 行 |
| `data/` | 5 文件 1300 行 |
| `widgets/` | 1 文件 231 行 |
| **合计** | **55 文件 14712 行** |

### 保持原样不复用的

| 项 | 原因 |
| --- | --- |
| `modules/player/`（53 文件 37172 行） | **用户明确要求用 md3 原版** |
| `lin_disc_artwork.dart`（215 行） | ll music 自研黑胶唱片组件 |
| `settings_repository.dart` | 我方有液态玻璃等独有能力 |
| `updateMirrorWebsiteUrl` | 指向 ll music 作者镜像站，无意义 |
