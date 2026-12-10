# Release 就绪排查（第一轮）

> 日期：2026-12-10
> 方法：**真的构建 release APK 并在真机跑功能回归**（不是只看 debug）

---

## 一、Release 实测结果

| 项 | 结果 |
| --- | --- |
| 构建 | ✅ `app-lite-release.apk` **55.1MB** |
| 构建耗时 | ~90–180 秒 |
| 冷启动 | **988ms**（debug 约 2900ms，快 2.9 倍） |
| 启动崩溃 | 无 |
| 原生 FFI 服务 | ✅ `dlopen_ms=0 lookup_ms=0 start_server_ms=0`，端口 22999 就绪 |
| 搜索 | ✅ 84 条结果，单源列表，带「落雪·KG」徽章 |
| 播放 | ✅ 正常（0:38 / -3:10） |
| 歌词 | ✅ 中文歌词完整滚动、当前行高亮、词曲信息正确 |
| 失败标记 | ✅ 搜索列表出现「全源失联」红色标注（功能生效） |
| 字体 tree-shaking | ✅ MaterialIcons 1.6MB → 48KB |

### 结论：R8 / 资源压缩**没有**破坏核心功能

这是最担心的部分（`isMinifyEnabled = true` + `isShrinkResources = true`）。
`proguard-rules.pro` 已经为 flac / USB / TFLite / SuperLyric 写了针对性 keep 规则，实测有效。

---

## 二、本轮修掉的 release 缺陷

### 1. 品牌文案仍是上游的（P1，用户可见）

| 位置 | 原值 | 改为 |
| --- | --- | --- |
| 用户协议标题 | `MD3Music` | `星缘音乐` |
| 引导页标题 | `MD3Music` | `星缘音乐` |
| 桌面标题 / 首页 | `MD3Music` | `星缘音乐` |
| TV 退出确认 | `退出 MD3Music？` | `退出星缘音乐？` |
| 设置页播放页切换说明 | `MD3Music 播放页` | `星缘音乐播放页` |
| 诊断包文件名 | `MD3Music_diagnostics_*.zip` | `星缘音乐_diagnostics_*.zip` |
| 画廊保存文件名 | `MD3Music_*` | `星缘音乐_*` |
| MCP 服务描述 | `MD3Music 播放器控制接口` | `星缘音乐播放器控制接口` |

共 46 处，改完剩 29 处**故意保留**：

- `MD3MusicSans`（字体族名 / 资源文件名）—— 改了会加载不到字体
- `// MD3Music fork vXX` 注释 —— 上游改动历史，不做无意义改写
- `[MD3Music][carwith]` 日志标签 —— 内部调试用

### 2. 用户协议内容与实现不符（P1，合规相关）

原文（已失效）：

```
「本应用 MD3Music ... 不是酷狗音乐的官方软件」
「均通过调用网络上酷狗音乐公开的 API 接口获取」
「版权归酷狗原公司及原创作者所有」
「应用内所有内容直接请求酷狗官方接口」
```

现在实际是**社区第三方音源脚本（内核来自落雪 LX Music）**，协议里的表述会误导用户。

已改为：

```
「本应用「星缘音乐」是个人独立维护的音乐播放器，不是任何音乐平台的官方软件」
「均通过社区第三方音源脚本（音源内核来自开源项目落雪 LX Music）从各音乐平台获取」
「版权归各音乐平台及原创作者所有」
```

### 3. Release 下 lin 链路完全无日志（P1，线上不可诊断）

这是本轮最有价值的发现。

**现象**：release 里搜索/取链/歌词的关键日志一条都没有。

**原因**：所有 `onLog` 回调都写成

```dart
onLog: (s) { if (kDebugMode) debugPrint(s); },
```

`kDebugMode` 在 release 恒为 false → 全部静默。而歌词 P0 能潜伏那么久，正是因为没有痕迹。

**修复**：新增 `XyDiag`（`services/xy_bridge/xy_diag.dart`）

```dart
class XyDiag {
  static void log(String message) {
    if (kDebugMode) { debugPrint(message); return; }   // debug：走 logcat（被 DiagnosticLogger 捕获）
    DiagnosticLogger.instance.d(message);              // release：写轮转日志文件
  }
  static void warn(String message) { ... }
  static void onLog(String message) => log(message);
}
```

接入点：

| 位置 | 数量 |
| --- | --- |
| `player_provider` 取链 `onLog` | 3 处 |
| `full_player` 歌词 `onLog` | 1 处 |
| `[XyLyric]` 四类失败日志 | 4 处 |

**效果**：

- debug：行为不变（logcat + 文件）
- release：不污染 logcat，但写入 `应用支持目录/diagnostic_logs/`，用户可导出诊断包
- 日志有大小/数量上限，不会无限增长

---

## 三、扫描确认「非问题」

| 项 | 结论 |
| --- | --- |
| `assert` 用于逻辑 | 6 处全是参数校验，release 移除无副作用 |
| `kDebugMode` 夹带功能 | 21 处全是调试自检/计数器/纯日志，无功能逻辑 |
| 版本号 | `6.4.1+56`，正常 |
| 原生 FFI | release 正常加载 |
| 资源压缩破坏 assets | 无（`musicsdk.bundle.js` / `sources/*.js` 均正常加载） |

---

## 四、Release 前仍必须解决（需要你决定）

### 1. 签名：当前用 debug 密钥（阻塞发布）

```
android/keystore.properties    ✗ 不存在
→ build.gradle.kts 回退 signingConfigs.getByName("debug")
```

debug 密钥签的包**不能上架、也不能作为正式分发版本**（升级会失败、指纹不被信任）。

需要你提供：`keystore.properties` + `.jks` 文件，或确认只做内测分发。

### 2. 首页全部依赖酷狗 API（与「酷狗暂不用」矛盾）

发现页的**每日推荐 / 新歌速递 / 热门搜索 / 排行榜 / 推荐歌单**全部来自 `KugouApiClient`。

release 实测这些都能正常加载。但按你的定位「只做落雪源，酷狗 API 暂不用」，
**首页现在是纯酷狗内容，与产品定位不一致**。

需要决策：

| 选项 | 结果 |
| --- | --- |
| A. 保留 | 首页可用，但内容来自酷狗接口 |
| B. 换成落雪源推荐 | 需要落雪侧提供推荐数据（当前 5 个平台 SDK 没有推荐接口） |
| C. 首页置空 | 符合「接不上就置空」，但首屏会空 |

### 3. `helloworld` 源探测超时 8 秒（可接受）

```
[Lin] builtin:helloworld 异常: TimeoutException after 0:00:07.997
```

这是**真实的社区源**（作者 hello world），上游已失效。
断路器会把它标记失败并在生效率上排除，不影响其他源。

可选项：默认禁用该源，省掉每次启动的 8 秒探测。

---

## 五、仍欠的技术债（不阻塞发布）

| 项 | 量 | 说明 |
| --- | --- | --- |
| 静默 `catch` | 87 处 | 本次只修了歌词链路 4 处 |
| `KugouApiClient` 依赖 | 首页/我的/评论 | 与产品定位冲突，见上 |

---

## 六、Release 基线数据（供后续对比）

| 指标 | 值 |
| --- | --- |
| APK 体积 | 55.1MB (lite) |
| 冷启动 | 988ms |
| 首帧（debug 对照） | ~2900ms |
| 搜索（4 平台并发） | ~0.8–1.7s |
| 歌词（内置 kg） | 命中 1051 字符 |
| 源装载 | 7–8 个 |
