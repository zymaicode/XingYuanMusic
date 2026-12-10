# EXP-0040 —— 用 CDP 把「看起来坏了」变成「哪个盒子多宽」

- 日期：2026-11-14 ｜ 关键词：CDP, 盒模型, svg 尺寸, 高度链, 桌面布局塞窄屏

## 事件

重建 `basic` 包的手写 html 后，真机画面完全错乱：
文字竖排、播放条只有半截、右下角一个巨大绿色三角。

我先猜了 6 个原因（缺 `#root` 高度、`.btn` 类名、`popup-wrap` 结构、
`icon-sprite` 0×0、缓存、`flex` 冲突），**全部命中一部分但没找到全貌**。

转折点：**开启 WebView 远程调试，用 CDP 直接读 `getBoundingClientRect()`**。
一次就拿到完整真相。

## CDP 怎么接（Android WebView）

```kotlin
WebView.setWebContentsDebuggingEnabled(true)
```

```powershell
$adb forward tcp:9333 localabstract:webview_devtools_remote_<APP_PID>
# 然后 GET http://127.0.0.1:9333/json/list → 取 page id
# ws://127.0.0.1:9333/devtools/page/<ID>  → Runtime.evaluate
```

**注意 PID 必须取当前进程**：`pidof luolin.shell.android`。
设备上同时有小米浏览器等多个 webview socket，接错会得到别的页面（`sug.browser.miui.com`）。

## 一次 evaluate 拿到的真相

```
#player: 367x66
  pic-content      53x53   flex=0 0 auto
  info-content     20x156  flex=1 1 auto   ← 被压成 20px
  play-progress    78x4
  control-btns     88x53
  play-btn-content 153x53
svg: 393x735  ← 视口尺寸！
```

三条结论同时成立：

| 现象 | 真因 |
| --- | --- |
| 文字竖排 | `info-content` 只有 20px 宽 |
| 播放条被撑爆 | svg 没有尺寸 → 退化成**视口尺寸** 393×735 |
| 巨大绿色三角 | 同上，某个 24px 图标画成了 393×735 |

## 规则

### 1. svg 必须有确定的尺寸来源

Chromium 对没有 `width/height` 也没有 `viewBox` 约束的 `<svg>`，
会按**视口尺寸**渲染（实测 393×735）。三种有效写法：

```css
/* ① 定值 */
.icon { width: 18px; height: 18px; }
/* ② 相对已定尺寸的父级 */
.btn { width: 24px; height: 24px; }
.btn svg { width: 90%; height: 90%; }   /* 父级有宽才算得出来 */
/* ③ em（继承 font-size） */
.icon { width: 1em; height: 1em; }
```

**无效写法**：`width:0; height:0; overflow:hidden` —— `<use>` 的内容不受此裁剪，
仍会画出视口大小的图形。

### 2. `height:100%` 需要完整的高度链

```
html{height:100%} → body{height:100%} → #root{height:100%} → #container{height:100%}
```

断任意一环，下游的 `height:100%` 都退化成 `auto`。
实测断 `#root` 时，容器只有 **555px** 高（应 2150px）。

### 3. 桌面布局塞进窄屏，是**边界**不是 bug

上游播放条按 800px+ 设计。本包在移动端只有 **367px**：

```
pic 53 + info 20 + progress 78 + control 88 + playBtn 153 = 392 > 355 可用
```

正确处理：保持结构（5 个子区、顺序不变），**压缩固定项把宽度让给自适应项**。
不要改结构去迁就宽度 —— 那会破坏与上游的对应关系。

### 4. 测试通过 ≠ 渲染正确

这一轮 `basic-package` 23/23、`basic-interaction` 23/23 全绿时，
真机画面依然是坏的。**字符串断言只能验证结构，验证不了布局。**
视觉问题必须上真机截图 + 盒模型数据。

## 顺带确认的两个 CSS 陷阱

| 陷阱 | 说明 |
| --- | --- |
| 测试正则吃注释 | `/#left[^{]*\{[^}]*width:\d+px/` 会匹配到注释里的 `#left` 字样 |
| CSP 拦截内联 script | `script-src 'self'` 下 `<script>…</script>` 直接不执行，诊断脚本必须外链 |

## 落地

| 项 | 值 |
| --- | --- |
| `HtmlActivity.kt` | 开启 `setWebContentsDebuggingEnabled(true)` |
| `basic.css` | 高度链补 `#root`；图标定 18px；播放条压缩固定项 |
| `basic/index.html` | 内联 sprite（外部 `<use href="file.svg#id">` 不生效） |
| 全量 | 1896 例全绿；门禁全 PASS |
