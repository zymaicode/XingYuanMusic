# EXP-0026 —— 尺寸三个数不等于盒子模型：ConstraintLayout 的层要分开取

- 日期：2026-11-13 ｜ 关键词：ConstraintLayout, Guideline, 尺寸误读, 盒子模型陷阱

## 背景

实现 QQ 音乐底部区域时，我把它理解成「一个 58dp 的 tab 栏」：

- 依据：`main_desk_bottom_navigate_height = 58.0dp` 被 `b0.xml` L4 的 Guideline 引用；
- 推理：Guideline 定义了「底部导航从距底 58dp 处开始」，所以 58dp 就是这栏的高度。

**这个推理本身没错，但只覆盖了三层里的一层。**

## 实测发现

`b0.xml` L6-L8 三个 `Space` 节点，各挂一个不同的 dimen：

```xml
L6: <Space @id/l6s height="@dimen/ai7" marginBottom="@dimen/ahy" />   <!-- 46dp + 14dp -->
L7: <Space @id/gbh height="@dimen/ahy" />                              <!-- 14dp -->
L8: <Space @id/gbl height="@dimen/ai8" />                              <!-- 68dp -->
```

| dimen | 值 | 含义 |
| --- | --- | --- |
| `ai8` | 68.0dp | 底部容器**总高** |
| `ai7` | 46.0dp | 迷你播放器高度 |
| `ahy` | 14.0dp | 迷你播放器与导航条的间距 |
| `main_desk_bottom_navigate_height` | 58.0dp | 导航条**本身** |

## 陷阱：46 + 14 = 60 ≠ 58

第一反应是「那总高应该是 46 + 14 + 58 = 118dp」或「46 + 14 = 60，怎么不是 58」。

**两者都不对。** 这些数字不是可加的盒子模型：

- 它们由 **ConstraintLayout 的 Guideline 分别约束不同层**；
- `Space` 节点是**撑开约束用的占位**，不是实际渲染的元素；
- `ai8 = 68dp` 是开发者直接写的总高，与 `ai7 + ahy` 无算术关系。

**在 ConstraintLayout 里，「三个数字暗示一个和」是幻觉。**

## 正确做法

各层独立取值，不合并计算：

```css
.qq-bottom-area { display: flex; flex-direction: column; }   /* 总容器，高度由内容决定 */
.qq-minibar     { height: 46px; }  /* ai7 */
.qq-tabbar      { height: 58px; }  /* main_desk_bottom_navigate_height */
```

若硬要一个总高，就用 `ai8 = 68px`（开发者声明的值），**不要用两个分量的和**。

## 规则

### 1. 遇到多个尺寸，先问「它们各自约束谁」

不要先做算术。每个 dimen 在 XML 里都有一个**具体的宿主节点**，
先定位宿主，再判断关系。

### 2. ConstraintLayout 的 Space 不是元素

`Space` 只参与约束计算，不渲染。把它的高度加进「可见高度」是错的。

### 3. 有开发者写明的总值时，优先用总值

`ai8` 是「我就是要 68dp」，`ai7 + ahy` 是「两段各自多高」。
两者冲突时，**声明值优先**——因为它是设计意图，算术是我推的。

### 4. 「一层的证据」不能证明「整体结构」

我只查了 `main_desk_bottom_navigate_height` 就被它引用的地方说服了，
没有继续找同一区域的其他 dimen。**证据充分性要看「这块区域还有没有别的约束」**，
而不是「我找到的那条对不对」。

## 与既有经验的关联

| 条目 | 关系 |
| --- | --- |
| EXP-0021 | 文案反查要靠两层 —— 同族：**只查到一层就下结论** |
| EXP-0025 | 文件名是意图，像素是事实 —— 同族：**名字暗示 ≠ 实际用途** |
| ERR-0015 | 契约从未生效 —— 同族：**局部正确 ≠ 整体正确** |

## 落地

| 项 | 修正前 | 修正后 |
| --- | --- | --- |
| 底部结构 | 单个 58dp tab 栏 | 总容器 > 迷你播放器(46dp) + tab 栏(58dp) |
| css 类 | `.qq-tabbar` 直接挂 root | 新增 `.qq-bottom-area` / `.qq-minibar` |
| 用例 0011 | 直挂 root 查找 tabbar | 改为递归查找（结构变深了） |

---

# 附：本轮同时接入的 zc.xml

首页 tab 的外壳（`R.layout.zc`，唯一引用 `HomePageFragment.java:4803`）已按 FIND-7102 §5 接入：

| zc 节点 | desc id | 证据 |
| --- | --- | --- |
| `@id/bbo` 根 | `home-page` | §5 行 2 |
| `@id/bbt` 内容层 | `home-content` | §5 行 4，`:4806 findViewById` |
| `@id/bbs` 子 ViewPager | `home-child-pager` | §5 行 5，`marginBottom=b41=27.5dp` |
| `@id/dfj` 头部容器 | `home-header` | §5 行 8，`:4808 findViewById` |
| 子页内容 | `home-feed` | §5 运行期：`HomePageFragment.x` → 适配器 w1 → `:1503 setAdapter` |

**子页内部（7 个 Fragment 之一）本轮未取样**，标 demo 档，是当前唯一的 demo 节点。
