# 对标 ll music：A+B+C 三项报告

> 日期：2026-12-05

---

## 差距定位（文件级）

### playlist

| 文件 | ll music | 我们 | 状态 |
| --- | --- | --- | --- |
| `playlist_edit_page.dart` | 465 | **0** | **完全缺失** |
| `playlist_page.dart` | 2677 | 2500 | 差 177 |
| 其余 2 个 | — | 一致 | — |

### search

| 文件 | ll music | 我们 | 状态 |
| --- | --- | --- | --- |
| `search_page.dart` | 1932 | 1581 | 差 351 |
| 其余 3 个 | — | 一致 | — |

---

## A：`lin_selfcheck` → 可编程诊断 API

### ll music 的原始形态

`lin_selfcheck_page.dart`（343 行）是**开发期 UI 工具**，逐步验证：

```
运行时初始化 → 脚本加载 → init → dispatch
  → crypto 同步语义 → 真实社区源取链
```

它救过我很多次，但只能人工跑。

### 提炼为 `xy_source_probe.dart`（205 行）

| 原能力 | 我们的形态 |
| --- | --- |
| 人工点按钮跑 | `probeAll()` 可编程调用 |
| 自由文本日志 | `XyProbeResult` 结构化 |
| 只看一个源 | 逐源逐平台批量 |
| 开发期专用 | 用户可在治理页一键自检 |

### API

```dart
// 快速自检（不发网络）
Future<XySelfCheckSummary> quickCheck();

// 逐源逐平台探测（真实取链）
Future<List<XyProbeResult>> probeAll({List<String>? sources});
```

### 治理页新增按钮

AppBar 加了 🛡 图标，点击弹出：

```
运行时自检
─────────────────────
✓ 运行时就绪
✓ 已装载 5 个源
```

---

## B：`playlist` 差距

### 已补齐：`playlist_edit_page.dart`（466 行）

直接复制（依赖全部具备：`image_picker` / `dpad` / `path_provider` 都已在 pubspec）。

功能：编辑歌单的名称、标签、简介、自定义封面，走 `/playlist/update`。

### 未迁移的部分（架构冲突）

ll music 的 177 行差异主要在**落雪成员体系**：

| 特性 | 为什么不能迁移 |
| --- | --- |
| `_linFavSongs` 混合收藏 | ll music 有「洛林源成员」概念，我们的设计是「单一去重结果」 |
| `LocalPlaylistRepository` | 依赖 ll music 的本地歌单仓库 |
| `lin_playlist_health_scanner` | 依赖 `luolin_source_service` |

**这与项目定位冲突**：我们要的是「一个干净的去重结果」，不是「两源并列」。

### 已确认无需迁移

| 特性 | 状态 |
| --- | --- |
| AppBar 折叠优化 | **我们已有**（`量化 60 档` + 仅在跨档时重建） |

---

## C：`search` 差距

### 已迁移的通用优化（2 项）

#### 1. 搜索提交防重

**问题**：快速连点历史/热搜/键盘搜索键时，每次都发起完整搜索。

我们的搜索是 **24 组并发**（源×平台），重复提交会叠加大量请求。

```dart
if (_searchInFlight == q) {
  debugPrint('[XySearchPage] 忽略重复提交: ' + q);
  return;
}
_searchInFlight = q;

// 完成后释放（try/finally，避免单次失败导致该词永久被拦）
```

#### 2. 输入态边界

**问题**：原来 `_onSearchInputChanged` 无条件 `setState`，每输入一个字符就重建整页（含结果列表），输入快时掉帧。

```dart
// 只在「空 ↔ 非空」切换时重建
final hasInput = value.trim().isNotEmpty;
if (hasInput != _hadInput) {
  _hadInput = hasInput;
  setState(() {});
}
```

### 未迁移的部分（架构冲突）

ll music 的 662 行差异核心是**双源并列**：

| 特性 | 冲突点 |
| --- | --- |
| `_sourceTabIndex` 酷狗/洛林分段 | 我们要单一结果 |
| `luolin_search_service` | 落雪专属 |
| `_linPlaylists` | 落雪歌单 |
| `_showLinInSearch` 开关 | 双源开关 |

**这些如果照搬，就违背了「一个干净去重结果」的核心设计。**

---

## 实机验证

```
[XyBridge] 源就绪: huibq     -> [kw, kg, tx, wy, mg]
[XyBridge] 源就绪: fish      -> [kw, kg, tx, wy, mg]
[XyBridge] 源就绪: changqing -> [kw, kg, tx, wy, mg]
[XyBridge] 源就绪: huanyin   -> [kw, tx, wy, mg]
[XyBridge] 源就绪: xinghai   -> [kw, kg, tx, wy, mg]
[XyBridge] 共装载 5 个源

  OK fish/kw  540ms
[XyTrace] 觅 Pursue -> fish/kw 606ms      ← title 修复生效
[XyProbe] OK 206 audio/mpeg               ← 后台探测正常
```

**5 个源全部就绪，取链 540ms，追踪带歌名，探测正常。**

---

## 一个重要判断：不是所有差距都该补

对比下来发现，ll music 的大部分「额外代码」来自它的**双源并列架构**：

```
ll music：酷狗源 + 洛林源 并列展示，各自独立列表
我们：    所有源合并去重，只出一个结果
```

**这 662 + 177 行差异里，真正有价值的是通用体验优化（防重/输入边界），不是双源并列那一套。**

照搬双源并列会毁掉我们的核心差异化。

### 该补 vs 不该补

| 项 | 判断 | 理由 |
| --- | --- | --- |
| 搜索防重 | ✅ 补 | 通用问题 |
| 输入态边界 | ✅ 补 | 通用问题 |
| 歌单编辑页 | ✅ 补 | 功能缺失 |
| 诊断探针 | ✅ 补（改写） | 通用价值 |
| 双源并列 | ❌ 不补 | **架构冲突** |
| 落雪成员体系 | ❌ 不补 | 架构冲突 |
