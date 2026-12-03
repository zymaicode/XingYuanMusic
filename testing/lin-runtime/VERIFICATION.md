# lin-runtime 验证报告

> 日期：2026-12-03 ｜ 设备：Redmi M2104K10AC (Android 13, arm64-v8a)
> 验证方式：实机 adb 点击 + 截图取证

---

## 结论

**落雪 lx.* 运行时在 Android WebView 中完整跑通，四步全部成功。**

| 步 | 内容 | 结果 |
| --- | --- | --- |
| 1 | WebView 运行时初始化 | ✅ isReady=true，**6 项依赖全通过** |
| 2 | 加载源脚本 | ✅ 21148 字符脚本加载成功 |
| 3 | init 源 | ✅ **5 个平台源全部注册** |
| 4 | 真实搜索 | ✅ 返回周杰伦《晴天》完整数据 |

---

## 详细日志（实机截图取证）

### 步骤 1：运行时初始化

```
[12:42:18] === 1. 运行时初始化 ===
[12:42:19] 运行时就绪: isReady=true
[12:42:20] 依赖检查: {"ok":true,"deps":{
             "buf":true, "md5":true, "sha":true, "zlib":true, "aes":true, "sdk":true,
             "platforms":"kg,kw,tx,wy,mg"}}
[12:42:20] ✅ 1. 运行时初始化 完成
```

**关键**：`buf`/`md5`/`sha`/`zlib`/`aes` 五项垫片全部就绪，`sdk` 加载成功。

### 步骤 2：加载脚本

```
[12:42:37] === 2. 加载脚本 ===
[12:42:37] 脚本长度: 21148 字符
[12:42:37] loadScript: {"ok":true,"id":"helloworld"}
[12:42:37] ✅ 2. 加载脚本 完成
```

### 步骤 3：init 源

```
[12:42:42] === 3. init 源 ===
[12:42:42] init: {"ok":true,"sources":{
  "kw":   {"actions":["musicUrl"], "qualitys":["128k","320k","flac","flac24bit"]},
  "kg":   {"actions":["musicUrl"], "qualitys":["128k","320k","flac"]},
  "tx":   {"actions":["musicUrl"], "qualitys":["128k","320k","flac","flac24bit"]},
  "wy":   {"actions":["musicUrl"], "qualitys":["128k","320k","flac","flac24bit"]},
  "mg":   {"actions":["musicUrl"], "qualitys":["128k","320k","flac"]},
  "local":{"actions":["musicUrl","lyric","pic"], "qualitys":[]}}}
[12:42:42] ✅ 3. init 源 完成
```

**关键**：五个平台源全部注册，各自声明了支持的音质档位。

### 步骤 4：真实搜索

```
[12:43:00] === 4. 搜索 ===
[12:43:00] search 结果:
{"ok":true,"platform":"kg","data":{"list":[{
  "singer":"周杰伦",
  "name":"晴天",
  "albumName":"叶惠美",
  "albumId":"966846",
  "songmid":"20505418",
  "source":"kg",
  "interval":"04:29",
  "_interval":269,
  "hash":"B3A52A7A958BF0AED0EBFBA2E9A818B7",
  "types":[
    {"type":"128k", "size":"4.12 MiB",  "hash":"B3A52A7A958BF0AED0EBFBA2E9A818B7"},
    {"type":"320k", "size":"10.29 MiB", "hash":"1B56126A8A03924F1DD066259C095CBC"},
    {"type":"flac", "size":"30.17 MiB", "hash":"0A69169202D..."}
  ]}]}}
```

**关键**：真实网络请求成功，返回落雪标准实体（含三档音质各自的 hash）。

---

## 架构验证

```
md3Music (Flutter)
  ↓ 自检页调用
LinRuntime.instance (Dart)
  ↓ JavaScriptChannel
WebView (runtime.html)
  ├ lin-buffer.js       (Uint8Array + base64)
  ├ lin-md5.js          (md5)
  ├ lin-sha.js          (sha)
  ├ musicsdk-shim/aes.js
  ├ lin-runtime.js      (lx.* 注入面)
  └ musicsdk.bundle.js  (8362 行，落雪 musicSdk)
  ↓ window.fetch 覆盖
Dart HttpClient (绕过 CORS)
  ↓
真实网络 → 酷狗 API
```

**关键设计**：`runtime.html` 在 bundle 加载前覆盖 `window.fetch`，走 Dart 桥出网。**bundle 源码零改动。**

---

## 遇到的问题及解法

| 问题 | 现象 | 解法 |
| --- | --- | --- |
| adb 点击坐标难对准 | Flutter 无原生节点，uiautomator 拿不到；坐标偏差导致点错 | **临时改 initialRoute 直接进自检页** |
| 重装后要重走引导 | 每次 install -r 后回到用户协议页 | 同上，改 initialRoute 绕过 |
| `search()` 签名不匹配 | 4 个位置参数报错 | 改为命名参数 `page:` / `limit:` |
| settings section 回调签名 | `Widget Function(ColorScheme)` 不是 `BuildContext` | 用 State 的 `context` 成员 |

---

## 遗留事项

| # | 项 | 说明 |
| --- | --- | --- |
| 1 | `initialRoute` 已恢复原状 | 临时改动已撤回 |
| 2 | 自检入口保留在设置页 | 开发期用，稳定后可移除 |
| 3 | 源脚本仅内置 helloworld | 正式使用时需接社区源 + 自更新 |

---

## 复现步骤

```powershell
$env:Path = "E:\dev\flutter\bin;" + $env:Path
$env:GRADLE_USER_HOME = "D:\gradle-home"
cd "E:\vibe coding\XingYuanMusic\open-source\md3Music"

flutter build apk --debug --flavor lite `
  --android-project-arg=md3ApplicationId=com.zymaicode.xingyuan `
  --android-project-arg=xyAppName=星缘音乐

adb install -r build/app/outputs/flutter-apk/app-lite-debug.apk
# 进设置 → XY 运行时自检 → 依次点 1/2/3/4
```
