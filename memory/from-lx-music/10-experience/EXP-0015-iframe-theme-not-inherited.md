# EXP-0015 —— iframe 不继承 prefers-color-scheme

- 日期：2026-11-12 ｜ 来源：基础壳 iframe 化 ｜ 关键词：iframe, prefers-color-scheme, Electron, 主题, file://

## 事件

把「基础」包用 `<iframe src="../../../pkgs/basic/index.html">` 装进壳之后，
包内用 `@media (prefers-color-scheme: dark)` 切主题。
结果：**主文档是浅色，iframe 内始终是深色**——浅色主题永远不生效。

## 实测证据

```
nativeTheme.shouldUseDarkColors = false
nativeTheme.themeSource = light

MAIN  (主文档): { mainDark: false, mainLight: true }   ← 正确
IFRAME (iframe): { iframeDark: true,  iframeLight: false }  ← 错误
```

同一个 Electron 进程，同一个窗口，主文档与 iframe 的媒体查询结果**相反**。

## 原因

Chromium 在 `file://` 的 iframe 上，媒体查询不跨文档继承系统主题。
（`http(s)://` 下是否同样表现未测，但 `file://` 是确定不继承的。）

## 修法

**不要靠 iframe 内部自己判断主题**，改成由父文档显式传递：

1. 父文档把主题写进 iframe 的 `src` query：`?theme=dark` / `?theme=light`；
2. 包内用**属性选择器**而不是媒体查询：
   ```css
   html[data-theme="dark"]  { --color-primary: rgb(150,150,150); ... }
   html[data-theme="light"] { --color-primary: rgb(77,175,124);  ... }
   ```
3. 包内脚本从 `location.search` 读 `theme` 写 `documentElement.dataset.theme`；
4. 主题切换时父文档改 `src`（最稳）或跨 frame 改 `dataset.theme`（更平滑，需同源）。

**默认值要显式写**（这里默认 `light`，因为上游默认主题是 green），
这样包被单独打开时也有正确外观，可独立测试。

## 规则

1. **任何跨文档（iframe / webview / BrowserView）的界面，不要依赖全局媒体查询**——
   把环境（主题、语言、缩放）作为**显式参数**传进去。
2. 这类 bug **DOM 尺寸断言查不出来**（尺寸全对），只有**读实际计算出的颜色变量**才能发现。
   所以主题类验收必须断言 `getComputedStyle(...).getPropertyValue('--color-primary')` 的**具体值**，
   不能只断言「有 `data-theme` 属性」。
