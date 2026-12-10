# PIXEL-FIDELITY-PROTOCOL —— 像素级还原可执行规程

> 版本：v1.0.0 ｜ 日期：2026-11-12 ｜ 作者：platform-docs
> 依据任务：T-186（基础包按上游源码重做）、T-187（打包验证）、T-188（交互验证）
> 适用范围：**所有需要「近像素还原」的子应用模式**（基础模式已完成，后续三个模式复用）

---

## 0. 一句话原则

**还原 = 抄规格 + 量出来 + 看一眼。三者缺一，都不算还原。**

- 只抄规格 → 抄错了不知道；
- 只量数值 → 可以全绿而画面错（本项目已发生两次）；
- 只看图 → 无法回归，改坏了下一次看不出来。

---

## 1. 第一步：从源码提取什么（不许估算）

打开上游组件源码，**逐项抄成表**。任何「大概是」都是缺陷来源。

### 1.1 尺寸常量

| 来源 | 提取什么 | 本项目实例 |
| --- | --- | --- |
| `variables.less` | 布局常量 | `@width-app-left: 6.6%`（**百分比**，不是 px）、`@height-toolbar: 54px`、`@height-player: 66px`、`@radius-border: 4px`、`@form-radius: 3px` |
| 组件 `<style>` | 各元素 width/height/padding/gap | 搜索框 `width:35%`、`height:@height-toolbar * 0.52`（=28.08px） |
| 组件 `<style>` | 伪元素撑高比例 | 导航项 `.navItem:before { padding-bottom:84% }` → 高宽比 0.84 |
| 组件 `<style>` | 图标相对尺寸 | `useIconSize(dom_menu, 0.32)` → svg 宽高 = 容器宽 × 0.32 |

**关键**：Less 里的算式要**先算成具体值**再写进 CSS，并在注释里保留算式（`/* 54*0.52 = 28.08 */`），否则后人无法回溯。

### 1.2 颜色（含 alpha）

| 来源 | 提取什么 |
| --- | --- |
| `src/common/theme/index.json` | 每个主题的 `config.themeColors`，**全部 `-alpha-N` 值** |
| `src/common/theme/createThemes.js` | 主题对 `index.less` 的**覆盖值**（`--color-main-background` 等） |
| `assets/styles/index.less` | **静态默认值**（仅当主题未覆盖时生效） |

**坑（已踩）**：`index.less` 里 `--color-main-background: rgba(255,255,255,.9)` 是静态默认，
但 `createThemes.js` 的 `black` 主题覆盖成 `rgba(19,19,19,.9)`。**只看 index.less 会把深色做成白底。**

**纪律**：
- **绝不用主色自己算 alpha**（`rgba(primary, 0.3)` 是错的，实际值可能是另一个 RGB 加 0.3）；
- 必须 `node -e` 从 json 里读出来，逐值写入；
- 派生变量用**别名链**（`--color-button-background-hover: var(--color-primary-light-300-alpha-600)`），不要拍平成字面值——这样两套主题自动切换。

### 1.3 图标（SVG path）

上游通常是 `<g id="icon-xxx" fill="currentColor"><path d="..."/></g>` 的 sprite。

```js
// 按 <g> 嵌套深度精确切块，不要用正则粗略匹配
let depth = 0, i = start
while (i < text.length) {
  const open = text.indexOf("<g", i), close = text.indexOf("</g>", i)
  if (open >= 0 && open < close) { depth++; i = open + 2; continue }
  depth--; i = close + 4
  if (depth === 0) { found = text.slice(start, close + 4); break }
}
```

**验收**：断言每个图标的 `<path>` 数量与源码一致；用 `d="..."` 长度分布证明是真实 path 而非手绘。

**陷阱**：
- 有些图标 id 与语义不符（`#icon-album` 是"歌单"、`#icon-love` 是"我的收藏"）——**按 id 抄，别按名字猜**；
- 同一语义可能有多个图标（`#icon-search` 用于搜索按钮、`#icon-search-2` 用于导航），**不可混用**；
- 部分图标（如 volume 系列）由外部库注入，**不在本仓库**，需如实说明复用替代方案。

### 1.4 结构顺序

DOM 顺序是规格的一部分，**顺序错就是没还原**。

```
播放条：#picContent → #infoContent → play-progress → control-btns → playBtnContent(prev/play/next)
容器：#container > #left + #right{#toolbar, #view, #player}
```

**做法**：进探针断言，用 `player.children` 的真实 className 数组逐项比对。

### 1.5 条件渲染分支

**读默认配置**，不要照抄模板里所有分支。

本项目实例：`Toolbar` 模板里既有 `<ControlBtns />` 也有 `<div>L X</div>`，
但 `defaultSetting.ts:20` 是 `controlBtnPosition: isMac ? 'left' : 'right'`，
**Windows 下渲染的是 ControlBtns**。「L X」只在 Aside 顶部。

---

## 2. 第二步：定量验收（缺一项不算过）

### 2.1 DOM 尺寸断言（±1px）

```js
const r = el.getBoundingClientRect()
ok("#left 宽 = 容器×6.6%", Math.abs(r.width - container.width * 0.066) <= 1)
```

**必须量的项**（本项目已实现，可直接复用 `probes/basic-shell.mjs`）：
- 左侧栏宽度（**百分比**，要拿容器宽换算）；
- 工具条高度、播放条高度；
- 导航项 `height/width ≈ 0.84`（±0.01）；
- 搜索框宽（相对**内容盒**，注意父级 padding）、高；
- 封面块 `aspect-ratio: 1`；
- **`#view` 撑满**（防止被遗留规则挤窄）；
- 伪元素：`getComputedStyle(el, "::before").width`（激活竖条 3px）。

### 2.2 计算色值精确匹配

```js
const cs = getComputedStyle(document.documentElement)
assert.equal(cs.getPropertyValue("--color-primary").trim(), "rgb(77, 175, 124)")
assert.equal(getComputedStyle(document.body).backgroundColor, "rgb(255, 255, 255)")
```

**两套主题都要跑**，不能只测一套。

### 2.3 图标与结构断言

```js
assert.deepEqual(navIconIds, ["#icon-search-2","#icon-album","#icon-leaderboard","#icon-love","#icon-download-2","#icon-setting"])
assert.deepEqual(playerKids, ["pic-content","info-content","play-progress","control-btns","play-btn-content"])
```

### 2.4 状态语义断言

```js
// active 态下安全壳必须完全不可见（PRD §11.9）
assert.equal(activeState.display, "none")
assert.equal(activeState.rect.h, 0)
```

### 2.5 人眼看图（**不可省**）

**每一轮改完都必须看整页截图**，不是只看局部数值。

本项目因「只量数值不看图」漏掉过的问题：
- 主色对了但**底色错了**（断言读的变量对，渲染用的是另一个变量）；
- 布局结构对了但**内嵌在页面中间只有 150px 高**（iframe 默认高度，`degraded` 规则没命中）；
- 截到的是**设置页而非基础壳**（相位被状态机改回 `active`）。

**清单**：截图 → 打开图片 → 逐项确认「能不能认出这是上游的样子」。

---

## 3. 已踩坑清单（每条都有实例）

### 3.1 双份布局必然分叉

**现象**：包里的布局做对了，壳里内联的第二份是旧的。
**原因**：同一份规格手写两遍。**不是操作失误，是结构的必然。**
**正确做法**：单一事实源（包），壳用 `iframe` 装载，**绝不在壳里再写一遍布局**。
**验证**：断言壳的安全壳内**不存在** `#left/#toolbar/#view/#player`。

### 3.2 iframe 不继承 `prefers-color-scheme`

**现象**：主文档浅色，iframe 内媒体查询恒为 `dark`。
**原因**：Chromium 在 `file://` iframe 上的已知行为，媒体查询不跨文档继承主题。
**正确做法**：主题由壳通过 **URL 参数**传给包；包内用 `html[data-theme="dark"]` 属性选择器。

### 3.3 同一个状态有两个写入者

**现象**：主题时对时错、相位被改回 `active`、缓存面板刷新被覆盖。**这是本项目复发次数最多的一类 bug。**
**正确做法**：
- 列出所有会写这个状态的地方；
- 只留**一个**写入者，其余改为读；
- 在代码注释里写明「唯一写入者」约束，防止后人再加一条。

本项目已修：`data-phase`（transition 探针 vs renderer）、主题（壳 vs 包）、安全壳主题（跨 frame 写 vs URL 参数）。

### 3.4 遗留 CSS 规则的作用域扩大

**现象**：`#view` 被挤成 760px。
**原因**：早期「居中骨架页」的 `main { width: min(760px, 90vw) }`，后来 `#container` 也被包进 `main`。
**正确做法**：给旧内容加专属类（`.shell-skeleton`），选择器收窄；**新增全局元素时检查有没有被宽泛选择器命中**。

### 3.5 残缺注释静默吞掉整段 CSS

**现象**：`#safe-shell` 的 `display:none` / `position:fixed` 全部失效。
**原因**：某处注释以 `*/` 结尾但缺开头的 `/*`（`/*` 28 个、`*/` 29 个），后续规则被当成注释吞掉。
**CSS 不报错**，只能靠肉眼或工具发现。
**检查**：改动 CSS 后跑 `/*` 与 `*/` 配对计数、`{}` 配对计数。

### 3.6 内联 `style` 被 CSP 拦

**现象**：图标 sprite 的 `style="display:none"` 被 `style-src 'self'` 阻止。
**正确做法**：用 class + 外部 CSS，不写内联 style。

### 3.7 打包后跑不起来（目录能跑、zip 不能）

**现象**：包在目录里正常，打成 zip 装上就失效。
**检查项**：相对引用无 `../`、无绝对路径、图标是**同文档内联 sprite**（跨文档 `<object>` 的 `<use>` 不生效）、入口是 `index.html` 而非源码默认 `main.js`。
**验证**：`tests/30-platform-compat/basic-pkgpack.test.mjs` 已覆盖（逐字节比对 + 相对引用检查 + 真实安装验签）。

---

## 3.8 上游自身缺陷清单（集中记录，避免重复调查）

**复刻时要预期：上游自己就不完整。**遇到「引用了但找不到定义」时，先查这张表。

| # | 缺陷 | 证据 | 影响 | 我们的处置 |
| --- | --- | --- | --- | --- |
| 1 | `icon-volume-*` 五个图标**引用存在、定义缺失** | `common/VolumeBtn.vue` L41-51 引用；全仓库搜 `<g id="icon-volume` **零命中**；`layout/Icons.vue` 51 个图标里只有 `icon-sound`；`renderer-lyric/Icons.vue` 13 个也没有；依赖无图标库 | 音量按钮无法按原样渲染 | 用 `icon-sound` + **opacity 五档**近似（mute/off/low/medium/high = .25/.35/.5/.75/1），mute 叠 CSS 对角线；**NOTICE.md 明确标注「近似，非原样」** |

### 处置原则（重要）

1. **先穷尽搜索**：全仓库搜 `<g id="...">` 定义，不只搜 `.vue`；检查 `renderer-lyric` 等第二套 sprite；检查依赖里有没有图标库；
2. **找不到就如实报告**，并在 `NOTICE.md` + 用例注释里写明「上游缺定义，此处近似」；
3. **绝不手绘假图标冒充**——假装对上比承认没对上危害更大（EXP-0009 / EXP-0012 的教训）；
4. **验收断言不写图标 id**（因为我们用了替代方案），改为断言 `opacity` 档位、`aria-label` 语义。

**后续每发现一条就往这张表加一行**，不要留在对话里。

---

## 3.9 截图的两种失准模式

**① 旧帧**：`capturePage()` 在 `show:false` 下可能返回缓存帧，拍不到刚改的 DOM。  
**对策**：DOM 改动后等 **双 `requestAnimationFrame` + 额外 300ms**，或改用 `desktopCapturer`（见 EXP-0009）。

**② 被 transform 缩放**：量 `getBoundingClientRect()` 拿到的是**缩放后**的值。
弹层默认 `transform: scale(.8)` 时，140px 宽的面板能量成 112px，
会被误判成「CSS 宽度写错了」。**对策**：断言用 `getComputedStyle(el).width`（布局值），
或先展开（`.force-open`）再量 rect，并在报告里注明用的是哪一种。

---

## 3.10 「CSS 里写了」≠「浏览器应用了」

**本项目实测踩到的两个真缺陷，都是这一类：**

| 症状 | 真实原因 | 用 grep CSS 能发现吗 |
| --- | --- | --- |
| 滑块背景透明 | `var(--color-primary-alpha-700)` **变量从未定义**（漏抄），且有错误的 fallback | ❌ grep 能看到 `var(...)` 那一行，看不出变量没定义 |
| 滑块圆角 0px | 同一条规则因变量问题整块失效 | ❌ 同上 |

**对策（必须做）**：

1. **断言读 `getComputedStyle()` 的实际值**，不是 grep CSS 文本；
2. **变量引用完整性检查**：遍历 CSS，收集所有 `var(--x)` 与 `--x:` 定义，求差集。本项目已用它一次性发现 2 个漏抄变量（`--color-primary-alpha-700`、`--color-primary-light-600-alpha-700`）；
3. **定位"哪条规则赢了"**：用 `document.styleSheets` 遍历 + `el.matches(selectorText)`，打印命中的规则原文（跳过 `::` 伪元素选择器，否则 `matches` 抛错）。

```js
// 变量完整性检查（可直接复用）
const defined = new Set([...css.matchAll(/(--[a-z0-9-]+)\s*:/g)].map(m => m[1]))
const used = new Set([...css.matchAll(/var\((--[a-z0-9-]+)/g)].map(m => m[1]))
const missing = [...used].filter(v => !defined.has(v))  // 必须为空
```

---

## 3.11 验证状态类样式前必须禁用 transition

**症状**：读 `opacity` / `transform` / `color` 时，值**总是落后一档**，或**全是初始值**。

**原因**：元素有 `transition: opacity .3s ease`，改变状态后**立刻**读 `getComputedStyle`，拿到的是**渐变起始帧**。
本项目五档音量 opacity 全读成 `1`，差点被判定为「CSS 规则没生效」。

**对策（三选一，按可靠性排序）**：
1. `insertCSS('* { transition: none !important; animation: none !important }')`（CDP，最彻底）；
2. 分步执行 + `await sleep(transitionDuration + 余量)`（本项目最终采用，420ms > 300ms）；
3. 轮询到值稳定。

**注意**：**页面内注入 `<style>` 会被 CSP `style-src 'self'` 拦掉**，这条路走不通（本项目实测）。

**判别口诀**：值在变但总是慢一档 → transition 没走完；值恒等于初始值 → 规则真没生效。

---

## 3.12 图标颜色与激活色可能同源

上游 `--color-nav-font: var(--color-primary)` —— **所有导航图标本身就是主色**。
`.link.active` 只改 `background-color`，**图标颜色不变**。

因此：**不要用「图标变绿」判断激活**。验收必须断言 `backgroundColor` 的具体值
（green: `rgba(164, 214, 188, 0.3)`），并确认激活项只有 1 个。

---

## 3.13 还原度必须四档标注，且可机械检索

**背景**：本项目发生过「配色对、结构错」被当成「已还原」，也发生过「能显示」被当成「已还原」。
根因是**「还原」没有分档**——只要不是 100%，就都叫「做了」，无法区分差多远。

### 四档口径（固定用词，不得自创）

| 档位 | 含义 | 是否计入完成 |
| --- | --- | --- |
| **源码级** | 逐项对照上游源码；尺寸/色值/图标可指回具体行；量化断言 ±1px；双主题 | ✅ 计入 |
| **近似** | 结构与尺寸参照上游，但有替代方案（上游缺失或不可得），**必须在 NOTICE 逐维度标注** | ❌ |
| **demo** | 只有骨架与交互演示，未做还原 | ❌ |
| **未开始** | 无包 | ❌ |

### 为什么要「可机械检索」

用词统一后才能写门禁、写报表、做跨包对比。**自创用词（如「基本完成」「差不多了」）会让这一切失效。**

### 落地位置（两处，缺一不可）

1. `docs/ARD.md` **§2.11.1**（进度快照，最先被看到的位置）；
2. `docs/ARD.md` **§3.1**（M2.5 出口条件表）。

### 附带收益：warn 有了归属

`pkg-theme-single` 这类 warn 原本像噪音，标了还原度后它变成**进度指示器**：
「这个包还是 demo 档，所以只有单主题」——读者不用读 NOTICE 就知道差多远。

**推论**：warn 不该被压制，该被**定性**。压制 = 掩盖进度。
---

## 4. 交付前自检清单（照抄执行）

```
□ 尺寸常量全部来自源码，且注释里保留算式
□ 颜色用 node 从 theme json 读出，含全部 -alpha-N；派生变量用别名链
□ 图标 path 按 <g> 深度精确抽取，path 数与源码一致
□ DOM 顺序与源码一致，并有断言
□ 条件渲染分支按**默认配置**选，不是照抄模板
□ DOM 尺寸断言 ±1px 全绿（含伪元素）
□ 两套主题的计算色值精确匹配
□ 状态语义断言（该隐藏时 display:none 且尺寸为 0）
□ 交互真机点击验证（不是只调函数）
□ **整页截图人眼确认**（浅/深各一张）
□ 打包 → 安装 → 验签 → 重启读回 全链路通过
□ 单一事实源：壳里没有第二份布局
□ 单一写入者：每个可变状态只有一个写入点，且有注释
□ 还原度已按四档标注（源码级/近似/demo/未开始），且 ARD 两张表同步
□ **已确认该包在目标平台有渲染路径**（不只是能安装）——见 ARD §3.1 / TRD §20.17.1
□ 该包的 platform 已显式列出**已验证**平台，未用 any 含糊通过
□ 若包同时声称 Windows 与 Android：两端各有渲染用例（HTML 与 desc.json 都齐）
□ CSS 注释与括号配对计数通过
□ 无内联 style（CSP）
```

---

## 5. 可复用的工具与用例

| 用途 | 路径 |
| --- | --- |
| 定量探针（尺寸/色值/图标/顺序/交互） | `main/shell-win/src/probes/basic-shell.mjs` |
| 包静态契约断言 | `tests/50-e2e/basic-package.e2e.test.mjs` |
| 交互契约断言 | `tests/50-e2e/basic-interaction.e2e.test.mjs` |
| 打包+安装链路断言 | `tests/30-platform-compat/basic-pkgpack.test.mjs` |
| 图标抽取脚本思路 | 见本文 §1.3 |

后续三个子应用模式复用本规程：**换的是数据、图标与布局常量，流程不变**。