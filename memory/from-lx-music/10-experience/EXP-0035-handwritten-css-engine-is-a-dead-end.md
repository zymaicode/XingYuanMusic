# EXP-0035 —— 手写 CSS 引擎走不通：113 个属性只实现了 20 个

- 日期：2026-11-13 ｜ 关键词：CSS 引擎, WebView, desc→html, 复用真浏览器

## 用户的原话（第二次，更准确）

> "现在虽说有文字了，但是这哪像其中任意一个模式的 UI？？？"

**这句话是对的。有文字 ≠ 有 UI。**

## 决定性证据：源码级资产也渲染不出来

`basic` 是**源码级**资产（完整 index.html 309 行 + basic.css 23KB + icons.svg 22 图标），
不是逆向骨架。但它在 Android 原生渲染下是这样：

```
文字纵向堆叠
按钮变成灰色方块
SVG 图标全部消失
布局完全没有层次
```

**这排除了「逆向资产不够」这个解释。问题在渲染方式。**

## 量化根因

| 项 | 数量 |
| --- | --- |
| 本仓 4 个包的 CSS 一共用到 | **113 个属性**（不含变量） |
| AndroidViewHandle 实现的 | **约 20 个（18%）** |

缺的正是决定「像不像 UI」的那些：

```
grid-template-areas   grid-template-columns   grid-area
border-radius         box-shadow              transform
position:absolute     background-image        overflow
opacity               transition              aspect-ratio
```

**basic 的主布局就是 CSS Grid，Android LinearLayout 表达不了。**

## 错误的路线

我试图「用 Android 原生 View 复刻 CSS」。这条路的问题是：

1. CSS 是 600+ 属性的声明式语言，等价物是**一个浏览器引擎**；
2. 每补一个属性都要写映射 + 单测 + 真机验证；
3. 永远补不完，且每补一个都可能引入新的「同名不同义」（EXP-0034 已经踩了 5 个）。

**这不是「还差一点」，是方向本身不对。**

## 正确方案：复用真浏览器引擎

| 平台 | 引擎 | 一致？ |
| --- | --- | --- |
| Windows | Electron `BrowserView`（Chromium） | ✅ |
| Android | `WebView`（Chromium） | ✅ **同一个引擎** |

**一份 html+css，两端渲染结果一致。** 这才是「跨平台描述层」的正确实现。

## 落地三步

### ① 新增 `HtmlActivity`（WebView 容器）

```kotlin
val file = File(filesDir, "packages/" + pkgId + "/" + entry)
view.loadUrl("file://" + file.absolutePath)
```

用 `file://` 加载：同目录的 css/js/图片由 WebView 直接解析，
**不需要自己实现资源映射**。

### ② 新增 `gen-html.mjs`（desc → html）

`qqmusic` / `kugou` 原本只有 desc.json。要让它们走 WebView，必须先从 desc 生成 html。

与 `gen-desc.mjs` 构成**双向**：

```
gen-desc.mjs : index.html → desc.json    （校验结构一致性）
gen-html.mjs : desc.json  → index.html   （让只有 desc 的包也能渲染）
```

### ③ 修两个生成缺陷

| 缺陷 | 表现 | 修法 |
| --- | --- | --- |
| 缺 `html,body{height:100%}` | 内容只占上半屏，tabbar 飘在中间 | 生成时注入基础 reset |
| `src="main_bg"` 指向不存在的文件 | 左上角破图图标 | 只对真实存在的资源写 `src`，否则写 `data-src-placeholder` |

## 效果对比（真机）

| 包 | 原生渲染 | WebView 渲染 |
| --- | --- | --- |
| basic（源码级） | 文字堆叠 + 灰块按钮 | **完整 UI**：图标栏、搜索框、列表、播放器、配色圆角全对 |
| qqmusic | 7 个文本，无图标 | **完整 UI**：底部 5 tab 带图标，深色主题，占满整屏 |
| kugou | 5 个文本 | 待验证（同样走 WebView） |
| minimal | 24 个文本 | 待验证 |

## 保留 native 渲染的原因

`AndroidViewHandle` **不删**，它仍有用：

| 场景 | 用哪个 |
| --- | --- |
| 渲染包界面 | WebView（完整 CSS） |
| 需要原生性能的关键控件（未来的播放控制条） | native |
| JVM 单测里验证「desc 结构是否正确」 | native（不需要真实绘制） |

## 规则

### 1. 「渲染不出来」先问「渲染器能力够不够」

不是先怀疑资产。`basic` 是源码级资产仍然渲染不出来 —— 那就不是资产问题。

### 2. 缺的能力超过 20% 就该换方案，而不是继续补

| 缺口 | 该做 |
| --- | --- |
| < 5%（个别属性） | 补映射 |
| **> 20%（整体能力）** | **换渲染器** |

### 3. 同一份资源在两端用同一引擎，是最省心的「一致性」

不需要写「Windows 这样、Android 那样」的双份实现，
也不需要为「两端渲染结果不同」写对拍测试。

## 代价（如实记录）

| 项 | 成本 |
| --- | --- |
| 内存 | +30～80MB（WebView 进程） |
| 冷启动 | +100～300ms |
| APK | +约 5MB（WebView 由系统提供，不计入） |

**这是界面层的取舍，不影响音频/曲库/设置等 core 能力。**

## 落地

| 项 | 值 |
| --- | --- |
| 新增 | `HtmlActivity.kt`（WebView 容器 + 生命周期管理） |
| 新增 | `toolchain/scripts/gen-html.mjs`（desc → html，含 --check） |
| 新增 | `main/pkgs/qqmusic/index.html`、`main/pkgs/kugou/index.html`（生成物） |
| 改动 | `AndroidManifest.xml` 注册 HtmlActivity |
| 改动 | `pkg-render.test.mjs` 的 0013：qqmusic/kugou 现在走 desktop |
| 真机 | basic / qqmusic 已完整渲染 |
