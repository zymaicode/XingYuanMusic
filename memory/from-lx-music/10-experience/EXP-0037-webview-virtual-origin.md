# EXP-0037 —— WebView 渲染：file:// 与 ERR_CACHE_MISS 的双重坑

- 日期：2026-11-14 ｜ 关键词：WebView, 虚拟源, 混合内容, INTERNET 权限, ERR_CACHE_MISS

## 背景

手写 CSS 引擎覆盖率只有 18%（EXP-0035），改用 WebView 加载真 html。
第一次实现用 `file://` 加载，真机结果是「结构对、图片全空」。

这条路踩了 **4 个坑**，每个都表现为「静默失败」——logcat 里看不到明确报错。

## 坑 1：file:// 源被当作不透明源

```kotlin
view.loadUrl("file://" + file.absolutePath)
```

| 资源 | 结果 |
| --- | --- |
| 同目录 css | ✅ 加载成功 |
| `https://y.gtimg.cn/...` 图片 | ❌ 全部失败，且无错误日志 |

原因：Chromium 对 `file:` 源有严格跨源限制，该源被视为「不透明源」。

## 坑 2：改虚拟 https 源后，return null 变成 ERR_CACHE_MISS

改用虚拟源 `https://appassets.androidplatform.net/`，通过 `shouldInterceptRequest` 提供本地文件。

```kotlin
if (url.host != virtualHost) return null   // 以为「交给网络栈」
```

实测报错：

```
net::ERR_CACHE_MISS (code=-1)
```

**虚拟源下返回 `null` 会被解读为「本源没有这个资源」，不是「交给网络栈」。**

正确做法：**自己发一次网络请求并包装返回**。

```kotlin
if (url.host != virtualHost) return fetchRemote(url.toString())
```

## 坑 3：loading="lazy" 在滚动容器里永不触发

生成 html 时给远程图加了 `loading="lazy"`。

结果：请求**根本没发出去**（`shouldInterceptRequest` 里一条 pass-through 日志都没有）。

原因：WebView 104 对 inert 滚动容器的 intersection 判定失效。

修法：远程图不加 lazy，立即加载。

## 坑 4：缺 INTERNET 权限

加上 fetchRemote 后，日志终于说话了：

```
远程资源失败 ... → Permission denied (missing INTERNET permission?)
```

`AndroidManifest.xml` 里没声明：

```xml
<uses-permission android:name="android.permission.INTERNET" />
```

**这是唯一一条 WebView 自己不会报的错** —— 必须靠自己的 catch 打日志才发现。

## 附带修的布局问题

| 现象 | 根因 |
| --- | --- |
| 内容区顶部 340px 空白 | `.qq-bg-layer` 的 `margin-bottom:-31px`：上游是 RelativeLayout 负边距语义，CSS absolute 下会撑开父容器 |
| 排行榜被底部栏遮住 | 内容区 `padding-bottom` 不足 |
| 封面被拉成 385×451 | `.qq-card-row` 的 `align-items` 默认 `stretch` |

## 规则

### 1. WebView 提供本地文件，用虚拟 https 源

```kotlin
val virtualHost = "appassets.androidplatform.net"
view.loadUrl("https://" + virtualHost + "/index.html")
// shouldInterceptRequest 里按 url.path 从 filesDir 读文件
```

官方等价物是 `WebViewAssetLoader`；手写实现可避免引入 `androidx.webkit` 依赖。

### 2. 拦截器对非本源请求必须显式 fetch

不能 return null。这是个**反直觉的语义**：拦截器声明了对某个源的负责，
那么该源下的每个请求都必须给响应。

### 3. 失败要返回 1×1 透明 PNG，不要返回 4xx

| 返回 | 用户看到 |
| --- | --- |
| 4xx | 破图图标（很显眼，但看起来像 bug） |
| 1×1 透明 PNG | 空白（安静降级） |

选后者。破图图标会让人以为「布局错了」，而不是「图没下到」。

### 4. 网络类失败必须自己打日志

WebView 对权限缺失、DNS 失败等**不一定回调 onReceivedError**。
必须在自己的 fetch 里 catch 并打出来，否则就是纯静默。

## 落地

| 项 | 值 |
| --- | --- |
| `HtmlActivity.kt` | 虚拟源 + shouldInterceptRequest + fetchRemote + 1×1 PNG 降级 |
| `AndroidManifest.xml` | INTERNET + ACCESS_NETWORK_STATE |
| 真机 | 4 个包全部渲染成功，远程封面正常显示 |
