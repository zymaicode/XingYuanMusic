# EXP-0041 —— 电脑端和手机端必须分开验证，不能互推

- 日期：2026-11-14 ｜ 关键词：平台分离, visual-gate, SSIM 基准, 调试面板 vs 产品界面

## 错误

用户问：「为什么手机上的布局这么奇怪，像电脑端的？你是不是弄错了？」

**用户是对的，我确实弄错了。** 我把两个平台混在一起：

| 我做错的 | 应该做的 |
| --- | --- |
| 在手机上渲染 `basic` / `minimal` | 这两个包 `platforms=["windows"]`，手机不该加载 |
| 为了「让手机看着正常」往 `basic.css` 加了 4 块移动端补丁 | 手机端不渲染它，就不需要这些补丁 |
| 用 `adb + WebView` 验证电脑端的包 | 电脑端用 `visual-gate.ps1` + SSIM 基准验证 |

## 事实澄清

**证据一：包自己声明了平台**

```
basic    platforms=[windows]
minimal  platforms=[windows]
qqmusic  platforms=[windows,android]
kugou    platforms=[windows,android]
```

`basic.css` 头部写着尺寸来源：`lx-music-desktop/.../variables.less`，
`@width-app-left: 6.6%`、`@height-toolbar: 54px`、`@height-player: 66px` —— **桌面尺寸**。

**证据二：电脑端本来就有 37 张 SSIM 基准**

```
[visual-gate] 汇总: 共 37 / 通过 37 / 失败 0 → PASS
[visual-gate] [PASS] subapp-minimal-1200  SSIM=1.0000
```

`tests/_baselines/subapp-minimal-1200.png` 是完整的桌面界面：
左侧栏（发现/推荐/歌单/本地/最近/我的）+ 三列卡片网格。
300px 到 1200px 三档宽度都有基准。

**证据三：我看到的「奇怪布局」是调试面板**

直接 `electron .` 启动，渲染的是 `src/renderer/index.html` ——
那是**开发调试面板**：搜索框、状态表、日志、设置、歌词、下载全竖排堆在一页，
自然溢出 700px 视口。它**不是产品界面**。

产品界面由 `BrowserView` 加载包的 `index.html`，
只在探针/正常挂载流程里出现，不在裸启动时出现。

## 规则

### 1. 验证平台归属，再决定在哪验证

```
descriptor.platforms 含 android → 用 adb + WebView 在手机验证
descriptor.platforms 含 windows → 用 visual-gate + SSIM 在电脑验证
两者都不含 → 拒绝加载（不是「凑合跑」）
```

### 2. 不要为一个平台去改另一个平台的资产

`basic.css` 是「严格对齐上游桌面源码」的参照包，它的价值就在于**逐值照抄**。
往里加移动端补丁，等于毁掉它的参照价值。

正确做法：**加护栏拒绝加载**，而不是改资产迁就。

### 3. 裸启动 ≠ 产品界面

Electron 直接 `electron .` 看到的是脚手架调试页。
要看产品界面必须走探针（`LUOLIN_GUI_SUBAPP=1`）或正常挂载流程。
**用脚手架截图判断产品外观，是判断错对象。**

### 4. 基线是资产，不是装饰

`tests/_baselines/` 里 37 张 PNG 是逐像素回归基准（SSIM）。
改动前先跑 `visual-gate.ps1 -Mode check`，就知道有没有真破坏。

## 落地

| 项 | 值 |
| --- | --- |
| `HtmlActivity.kt` | 加 `rejectReason()`：`platforms` 不含 android 则拒绝加载并显示原因 |
| `basic.css` | 撤销我加的 7 块移动端补丁，恢复原始桌面尺寸 |
| 电脑端 | `visual-gate.ps1` 37/37 PASS，SSIM=1.0000 |
| 手机端 | 只有 qqmusic / kugou 可加载；basic / minimal 显示「此包不支持 Android」 |
