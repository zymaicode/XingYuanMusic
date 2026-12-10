# EXP-0036 —— 「内容由代码构建」是错误判断：174 种 Cell 布局全在 XML 里

- 日期：2026-11-13 ｜ 关键词：Cell 体系, 布局映射表, 静态可还原, 误判

## 背景

用户第二次质问：

> "现在虽说有文字了，但是这哪像其中任意一个模式的 UI？？？"

我此前的解释是：

> "首页列表内容由 `MusicHallCellRecyclerView` 在代码里构建，XML 里没有"

**这个判断是错的，而且错了整整两轮工作。**

## 真相：三层必须分开看

| 层 | 在哪 | 能否静态取 |
| --- | --- | --- |
| 内容**顺序** | 服务端 `RecommendClassifyConfigSrv` | 不能 |
| 内容**布局** | `res/layout/*.xml`，174 种 Cell 各一个 | **能，零缺失** |
| Cell **类型映射** | `configs/views/x7.java` | **能，174 条完整** |
| Cell **组装逻辑** | `CellRecyclerViewAdapter` | 代码，但只是按类型分发 |

我把「顺序不可得」错误泛化成了「内容不可得」。

## 决定性证据

`x7.java`（5677 行）里有 174 条这样的映射：

```java
new u1(6055, TopRecommendViewHolder.class, Integer.valueOf(R.layout.by6), ...)
new u1(6056, TopRecommendV2ViewHolder.class, Integer.valueOf(R.layout.by5), ...)
new u1(6057, GuessYouLikeViewHolder.class, Integer.valueOf(R.layout.bwq), ...)
```

**174 条映射对应的 layout 文件：174 / 174 全部存在。**

复跑命令：

```powershell
Select-String -LiteralPath ".../configs/views/x7.java" `
  -Pattern "new u1\((\d+), ([A-Za-z0-9_]+)\.class, Integer\.valueOf\(R\.layout\.([a-z0-9_]+)\)"
```

## 已还原的四个核心 Cell

| Cell | type | layout | 关键尺寸（逆向原值） |
| --- | --- | --- | --- |
| TopRecommend | 6055 | `by6.xml` | 封面 140.0dp 方图 + 标题 marginTop 6.0dp |
| GuessYouLike | 6057 | `bwq.xml` | 圆角卡 186.0×124.0dp，`a3d=4.0dp` |
| V13RankHall | 6054 | `by2.xml` | 卡宽 290.0dp，圆角 `i3=4.0dp`，3 行 `cys.xml` |
| NewAlbum | 6011 | `bv_.xml` | 封面 60.0dp + marginLeft 8.0dp |
| 排行榜行 | — | `cys.xml` | 行高 56.0dp，封面 56.0dp，标题 textSize 18.0dp，间距 17.0dp |

## 修复的四个真机缺陷

| # | 缺陷 | 根因 | 修法 |
| --- | --- | --- | --- |
| 1 | 卡片封面被拉成长方形（385×451） | 父容器 `align-items` 默认 `stretch` | `.qq-card-row { align-items: flex-start }` |
| 2 | 封面被 flex 拉伸 | `.qq-card` 只有 `flex: 0 0 auto` 没有硬宽 | 补 `width/min-width/max-width: 140px` |
| 3 | 底部 tabbar 被顶出屏幕 | `.qq-hall-feed` 内容撑高父容器 | 补 `min-height: 0` + `overflow-y: auto` |
| 4 | 排行榜卡被裁切 | 硬写 290px 在 360dp 屏上溢出 | 改 `width: 100%`，保留圆角与内边距 |

## 一个被证据门禁拦住的疏漏

加完 32 个新节点后，`evidence-run` 立刻报：

```
[ERROR] ANCHOR_MISSING — 这些节点没有证据锚点：
  home-recommend-section-cards, rec-1, rec-2, rec-2-cover, ...（16 个）
[ERROR] DEPTH_EXCEEDED — 层级深度 11 超过证据声明的 8
```

**这是门禁在正确工作。** 补全 64 个锚点、更新 `maxDepth` 后通过，demo 占比仅 3%。

## 规则

### 1. 「代码构建」要问清是哪一层在构建

| 说法 | 实际含义 |
| --- | --- |
| "由 XxxRecyclerView 在代码里构建" | **通常是「顺序/数量由数据驱动」** |
| "布局由代码构建" | 才真的意味着没有 XML |

**判据**：去找 `XxxViewHolder` 类，看它 `inflate` 了哪个 `R.layout.*`。有 layout 就能还原。

### 2. 不可得的是数据，不是结构

| 不可得 | 可得 |
| --- | --- |
| 顺序、数量、文案 | 布局、尺寸、颜色、层级 |

表述必须区分这两类，否则会误判整个模块都做不了。

### 3. 还原内容区要先建立「类型 → 布局」映射表

174 条映射一次提取，然后按优先级挑最核心的几个做。
比「逐个猜哪个 layout 是首页卡片」快得多。

## 落地

| 项 | 值 |
| --- | --- |
| 新增文档 | `reverse/50-findings/FIND-7103.md`（139 行，174 条 Cell 全表） |
| desc 节点 | 32 → **64** |
| 证据锚点 | 32 → **64**（1:1 覆盖） |
| 新增用例 | `qqmusic-home-content.e2e.test.mjs` 10 例 |
| 真机 | 三个分区、卡片行、排行榜卡全部正确渲染 |
| 全量 | JS 1880 → **1890** |
