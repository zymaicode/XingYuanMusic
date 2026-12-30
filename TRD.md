# TRD — XY Music 技术需求文档

> 版本 v0.5.26 ｜ 更新 2026-12-30 ｜ 对应已发布产品 **v0.6.0**
> 只写「怎么实现」。每条能回溯到 PRD 的 FR/NFR 编号。
> 本版新增 §14 曲目归一与指纹验证（已实现、后置接入）；其余按 v0.1.0 之后实际实现持续修订。
> 关键数字与路径均可在仓库内复核，标注格式为 `路径:行号` 或实测值。

---

## 1. 总体架构

```
┌──────────────────────────────────────────────────────────────┐
│ 外壳层（UI 零改动）                                            │
│  md3Music Flutter（672 个 lib 文件，事实上的 fork）             │
├──────────────────────────────────────────────────────────────┤
│ 桥接层（我们写的，Dart）                                        │
│  XySearchBridge / XyPlaybackBridge / XyLyricBridge             │
│  XySearchCache（磁盘缓存）   XyDiag（统一日志出口）              │
├──────────────────────────────────────────────────────────────┤
│ 治理层（我们写的，Dart 主 + Rust 加速）                          │
│  lib/services/lin/（22 文件，复用 ll music）                    │
│  lib/services/xy_governance/（9 文件，薄委托 + Rust 绑定）       │
│  candidate_pool.dart ／ lin_governance_db.dart（SQLite）        │
│  ↓ dart:ffi                                                    │
│  libxy_governance.so（7 单元 / 47 测试 / 4 ABI）                │
├──────────────────────────────────────────────────────────────┤
│ 内核层（零改动）                                                │
│  落雪 musicSdk bundle 300.8KB + user_api 脚本沙箱（WebView）    │
│  构建可复现：tools/lin-bundle（vendor + esbuild + 校验）         │
├──────────────────────────────────────────────────────────────┤
│ 业务数据层（保留酷狗）                                          │
│  KugouProvider + kugou_api/ + kugou_api_server（Rust）          │
├──────────────────────────────────────────────────────────────┤
│ 发布层                                                          │
│  release-both.ps1 → GitHub / Gitee（同一签名 APK） │
└──────────────────────────────────────────────────────────────┘
```

| 层 | 落点 | 规模（实测） |
| --- | --- | --- |
| 桥接 | `lib/services/xy_bridge/` | 5 文件，约 48 KB |
| 治理（Dart） | `lib/services/lin/` + `lib/services/xy_governance/` | 22 + 9 文件 |
| 治理（数据） | `lib/data/db/lin_governance_db.dart`、`lib/data/repositories/candidate_pool.dart` | schema v3 |
| 治理（Rust） | `testing/rust-migration/rust/` | 7 单元，47 测试 |
| 内核资产 | `open-source/md3Music/assets/lin/` | bundle 300.8 KB + 10 个源脚本 |
| 管理界面 | `lib/modules/lin_source/`（6 页）+ `lib/modules/xy_selfcheck/`（5 页） | 主导航第 5 位 |

---

## 2. 内核接入（TRD-01，对应 FR-01/02/03）

### 2.1 落雪的真实能力边界（关键事实）

**落雪 user_api 脚本只暴露 3 个 action**：

```ts
case 'musicUrl':   // 取播放地址
case 'lyric':      // 取歌词
case 'pic':        // 取封面
```

证据：`lx-music-mobile/src/core/init/userApi/index.ts:87,115,143`

| 能力 | 落雪 | 说明 |
| --- | --- | --- |
| 搜索 | ✅ | 脚本自身的 `search` |
| 取播放地址 | ✅ | `action: 'musicUrl'` |
| 歌词 | ✅ | `action: 'lyric'` + bundle `getLyric` |
| 封面 | ✅ | `action: 'pic'`（**我们尚未接入**） |
| 解析歌单 | ⚠️ | bundle `getPlaylist`，但 ID 体系不通用（仅支持导入，不支持替换收藏体系） |
| **榜单** | ❌ | **bundle 未暴露 `getLeaderboard`** |
| **推荐/发现页** | ❌ | 无接口 |
| **热搜/搜索建议** | ❌ | 无接口 |
| **歌手/专辑详情** | ❌ | 无接口 |

### 2.2 导出面（v0.1.0 修复的真实缺口）

`musicsdk.bundle.js` 的 `entry_exports` 必须与我们调用的一一对应。v0.1.0 之前缺两个：

| 缺口 | 后果 | 修法 |
| --- | --- | --- |
| 未导出 `getLyric` | 各平台歌词实现都在 bundle 里，但取不出来 → 整条歌词链路死 | entry.js 补导出 |
| `lyric-utils-kg.js` 的 `decodeKrc` 是占位 `throw` | 内置 kg 歌词无法解码 | 移植真实实现（zlib inflate + XOR） |

**约束**：改 bundle 必须走 `tools/lin-bundle` 重新构建，禁止手工补丁（不可复现，且下次重建就回退）。

### 2.3 源 × 平台差异（实测）

每个源 `init` 返回的 `sources` 声明它支持的平台，**必须按组合调用**：

| 源脚本 | 实测支持 | 备注 |
| --- | --- | --- |
| xinghai / xinghai2 | kw, kg, tx, wy, mg | 5 平台 |
| fish | kw, kg, tx, wy, mg | 5 平台 |
| changqing | kw, kg, tx, wy, mg | 5 平台 |
| huibq | kw, kg, tx, wy, mg | 5 平台 |
| huanyin | kw, tx, wy, mg | **不支持 kg** |
| xinglan / flower | 视脚本而定 | 需逐个探测 |
| sixyin | — | 主动拒绝 WebView 环境（作者保护） |
| helloworld | — | **上游已失效**，启动探测约 8s 超时后排除 |

### 2.4 Android 承载（已验证）

| 问题 | 解法 | 验证 |
| --- | --- | --- |
| WebView 无 Buffer | Uint8Array + 自实现 base64 | ✅ |
| WebView 无 zlib | 纯 JS inflate（`zlib.js` 垫片） | ✅ |
| WebView 无 crypto | Dart 桥（md5/aes/rsa） | ✅ |
| 老 WebView 缺 API | AbortSignal 垫片 | ✅ |
| CORS 限制 | 经 Dart 桥出网（`_bridgeHttp` 覆写 `window.fetch`） | ✅ |

运行时资产（`open-source/md3Music/assets/lin/`）：

| 文件 | 体积 | 作用 |
| --- | --- | --- |
| `runtime.html` | 22.4 KB | WebView 宿主页 |
| `lin-runtime.js` | 18.5 KB | 运行时（`rt.search` / `rt.dispatch` 等） |
| `musicsdk.bundle.js` | 300.8 KB | 落雪 musicSdk 六平台实现 |
| `musicsdk-shim/`（5 个） | aes / crypto / dns / zlib / lyric-utils-kg | 环境垫片 |
| `sources/`（10 个） | 源脚本（fish 639 KB 最大） | 社区音源 |

---

## 3. 桥接层设计（TRD-02）

### 3.1 文件清单

| 文件 | 职责 |
| --- | --- |
| `xy_search_bridge.dart` | 调 `LuolinSearchService`，字段映射 + 流式回调 |
| `xy_search_cache.dart` | 搜索磁盘缓存（7 天 / 200 词 LRU） |
| `xy_playback_bridge.dart` | 取链主路径：候选池 → 调度 → 缓存 → 失败分类 |
| `xy_lyric_bridge.dart` | 歌词取词（路径 A/B），LRC 透传 |
| `xy_diag.dart` | 统一日志出口（debug/release 双通道） |

### 3.2 搜索（FR-01）—— **纯单源**

```
关键词 → 内存缓存（5min，md3 原有）
      → 磁盘缓存（7 天 / 200 条 LRU，XySearchCache）
      → LuolinSearchService：每源 × 每支持平台并发搜索
      → 归一化去重 → 字段映射为 KugouSongDetail
      → 流式回调首批 → 后台补齐
```

**硬约束（v0.1.0 修正）**：搜索**只走落雪**，不得再提供「酷狗源 / 落雪源」分段。

| 改动点 | 原因 |
| --- | --- |
| `search_page.dart` 顶部分段高度 56 → 0，内容返回 `SizedBox.shrink()` | 复用 ll music 时带入了它的「双源同级并列」设计，与单源去重定位冲突 |
| 停用 `kugouProvider.search`（搜索分支） | 避免同一关键词出现两套结果 |
| 移除 `_showLin` 筛选按钮 | 只剩唯一内容，筛选无意义 |
| `_sourceTabIndex` 固定落落雪面板 | 防止默认停在酷狗面板 |

失败可见：全源无结果时，列表项标注「全源失联」（`XyUnplayableReason.allSourcesGone`），不返回静默空列表。

### 3.3 取链（FR-02）

```
目标歌曲 → 直链缓存（25min TTL，提前 60s 续期）
         → 搜索结果缓存（10min，key=归一化名|歌手，上限 200）
         → 候选池分组（去重 + 同曲判定）
         → 选目标组 → 音质降级链
         → 调度器并发抢答（动态批 3/5/8）
         → 失败分类 → 决定是否降批 / 换源 / 跳过
```

**音质降级链**（PRD R-1 不虚标）：

```dart
static List<String> qualityFallback(String requested) {
  const chain = ['flac24bit', 'flac', '320k', '128k'];
  final idx = chain.indexOf(requested);
  if (idx < 0) return const ['128k'];
  return chain.sublist(idx);
}
```

**缓存四层**（每层都有独立 TTL 与上限，互不替代）：

| 层 | TTL | 位置 | 作用 |
| --- | --- | --- | --- |
| 搜索结果内存缓存 | 5 min | md3 原有 `_searchCache` | 同一次会话内 |
| 搜索磁盘缓存 | 7 天 / 200 条 | `<AppSupport>/xy_search_cache/*.json` | 跨会话 |
| 取链结果缓存 | 10 min / 200 条 | `xy_playback_bridge.dart` `_searchHitCache` | 同一首歌不重复全平台搜索 |
| 直链缓存 | 25 min（提前 60s 续期） | `lin_governance.db` 表 `lin_url_cache` | 直接播放 |
| musicInfo 缓存 | 30 min | `xy_playback_bridge.dart` `_kMusicInfoTtl` | 元数据跨脚本升级失效 |

**失败分类**（7 类，`xy_unplayable_reason.dart`）：

| 类型 | 文案 | 可重试 |
| --- | --- | --- |
| `needVip` | 需要会员 | ❌ |
| `needAccount` | 需登录账号 | ❌ |
| `kugouRemoved` | 已下架 | ❌ |
| `deviceUnsupported` | 设备不支持 | ❌ |
| `allSourcesGone` | 全源失联 | ✅ |
| `networkError` | 网络异常 | ✅ |
| `unknown` | 暂不可用 | ✅ |

**禁止**：用酷狗登录态推断落雪失败原因（取链已 100% 走落雪，未登录酷狗时会把任何失败误判成鉴权失败 → 不重试、直接跳歌）。v0.1.0 已改为 `authenticationRequired: false`。

### 3.4 歌词（FR-03）

```
player_provider / full_player / full_player_am / car_mode_lyric_bar
  → XyLyricBridge.fetchLrc(name, artist, kgHash, musicInfo?, platform?, scriptId?)
  → 路径 A：有 musicInfo 直连 dispatch（零搜索）
  → 路径 B：无 musicInfo 才搜索（每源只试它声明的第一个平台）
  → 三级链路：内置 kg（getLyric + kgHash） → 音源脚本（action: lyric） → 酷狗兜底
```

**四条硬约束**：

| # | 约束 | 违反后果 |
| --- | --- | --- |
| 1 | `source` 必须与 `musicInfo` 同平台 | 全部源返回 `action not support` |
| 2 | 必须先拿到 musicInfo 再取词 | 只有歌名时源内部报 `Cannot read properties of null` |
| 3 | 在线歌曲必须传 `kgHash` | 内置 kg 按歌名匹配会命中翻唱版本 |
| 4 | KRC 必须真实解码 | 占位 `throw` 会让内置链路整体失效（v0.1.0 之前的 P0） |

**旧实现为什么慢**：对「每源 × 每平台」都 `rt.search()` 一次，8 源 × 5 平台 = 最坏 40 次搜索、3~5 秒。现改为路径 A 优先。

**偏移校准**：换源成功后开校准窗口，采样播放位置与歌词时间差；同一源内换音质不校准（无起点差）。

### 3.5 诊断出口（FR-08）

```dart
class XyDiag {
  static void log(String m) {
    if (kDebugMode) { debugPrint(m); return; }   // debug：logcat + 文件
    DiagnosticLogger.instance.d(m);              // release：轮转日志文件
  }
  static void warn(String m) { ... }             // 失败/异常，release 也留痕
  static void onLog(String m) => log(m);         // 直接传给 onLog 回调
}
```

| 项 | 规则 |
| --- | --- |
| 落点 | `<AppSupport>/diagnostic_logs/`（有大小与数量上限） |
| release 行为 | 不污染 logcat，但文件可查、可导出 |
| 接入点 | 取链 `onLog` 3 处 + 歌词 `onLog` 1 处 + `[XyLyric]` 失败 4 处 |
| 不做的 | 不无差别包裹全部 `catch`（87 处同类静默不是同一类问题，盲目加会变噪声） |

---

## 4. 治理层设计（TRD-03，对应 FR-01/02、NFR-01/06/07）

### 4.1 健康度矩阵

```
键：(源, 平台)  ← 必须二维，不能按源聚合
存：ok / fail / latencies[] / consecutiveTimeouts / openUntil
分：successRate × 0.7 + latencyScore × 0.3
    latencyScore: <1s 满分，>10s 归零，中间线性
    近期失败 5 分钟内 × 0.8（新鲜度衰减）
```

**为什么必须二维**：实测 `changqing/kw` 只要 78ms，但 `changqing/kg` 会卡死 98 秒。按源整体判定会把可用组合一起废掉。

### 4.2 熔断与自愈

```
连续 3 次超时 → 冷却 10 分钟（openUntil = now + 10min）
任意一次成功 → 立即解除冷却
启动校验：有成功记录却仍被标记毒源的 → 自动解除（自愈）
```

**为什么用冷却而非永久毒化**：源会恢复。永久标记让用户永远少一个源。（M8 实测 huibq 48 次成功却被误拉黑，由此加入自愈）

### 4.3 持久化（SQLite，v0.1.0 换掉 JSON）

```
库：<AppSupport>/lin_governance.db（sqflite，schema v3，单向升级）
表：alive_level(song_id, level, updated_at)        歌曲×源存活等级（负反馈）
    lin_url_cache(song_id, url, quality, created_at) 直链缓存（25min）
    health_history(hkey, rates, updated_at)        健康度趋势历史
不入库：候选池 / 健康度快照 —— 可重建，不入库（避免脏状态）
写入：内存立即生效，磁盘异步
加载：XyPlaybackBridge.ensureReady() 首次取链前预热
```

| 版本 | 变更 |
| --- | --- |
| v0.2.0 及以前 | 自写 `health.json` 持久化健康度矩阵 |
| **v0.1.0（现行）** | 改用 `LinGovernanceDb`（SQLite），额外获得直链缓存与趋势历史 |

### 4.4 并发抢答（调度器）

```
按健康度排序 → 过滤毒源/冷却 → 动态分批
→ 批内并发（首个成功者胜出，其余丢弃）
→ 批间串行（健康度高的先有机会）
→ 失败则下一批
```

| 候选数 | 批大小 | 理由 |
| --- | --- | --- |
| ≤ 8 | 全部 | 不值得分批 |
| > 8，强源（≥0.8） | 3 | 快速试强源 |
| > 8，中等（0.5~0.8） | 5 | 平衡 |
| > 8，全弱（<0.5） | 8 | 多试几个 |

**实测**：59~95ms 命中（串行最坏 375s）。

### 4.5 候选池去重

```dart
// 归一化：小写 + 去括号内容 + 去空白
String normalizedName(String name);

// 同曲判定：三条同时满足
bool accepts(a, b) {
  return normalizedName(a.name) == normalizedName(b.name)
      && singerSet(a.singer).intersection(singerSet(b.singer)).isNotEmpty
      && (a.dur == null || b.dur == null || (a.dur - b.dur).abs() <= 2);
}
```

### 4.6 附加守卫（全部 fail-open，不误伤正常播放）

| 机制 | 行为 | 失败时 |
| --- | --- | --- |
| URL 内容级探测 | 取链后异步探真实字节，死链不虚高健康度 | 判为失败但不阻断 |
| 格式守卫 `LinFormatGuard` | 设备解码能力快照，超能力格式降级 | 无快照 → 全部放行 |
| 源脚本校验 | 拦内网地址、非法协议 | 校验异常 → 放行 |
| 网络护栏 | 接在 `_bridgeHttp`，拦内网目标 | 规则不命中 → 放行 |
| 负反馈 `LinSourceBlocklist` | 同曲同源 3 次失败 / 7 天绕开，成功即清 | 加载失败 → 不拦截 |

### 4.7 可逆性

治理层每一件都能整体摘除：删 `xy_*` 文件 + 移除调用点 → 回到纯酷狗行为（铁律 10）。

---

### 调度结束条件与统计（T-208 / T-209）

按原评分选最多四个源。首批最多两个，350ms 后或首批全败时拉起余下候选，以先发生者为准。成功、候选耗尽和预算超时互斥。耗尽时沿用旧超时的后续回退路径，不重复对同一批源空等。lin.dispatch 分开记录候选数、实际启动数、补位和结束原因。lin.attempt 仅统计计入健康度的调度，未胜出且被提前结束的请求单列，不推断失败。winner / failed / timeout / superseded 分别记录胜出、失败、截止和其他候选已胜出。设备不支持的跳过项不计入单源样本。动态导入脚本在新事件中归入 other。报告见 [T-208](testing/rust-migration/SOURCE-AUDIT-20261230.md)。

### 跨引擎、预热与媒体轨道（T-210 至 T-212）

前台普通取链优先落雪，失败立即补位，慢请求 2200ms 后允许本地云渡补位，并发总预算 30 秒。缓存仅采纳胜出结果，预取和远端引擎不主动并发。仅 flower 与 sixyin 连续预热失败两次后退避 6 小时，手动启用可清除，不更改用户禁用集合。Android 首次有效推进后由 getSourceFormat 读取轨道编码与码率，按请求和曲目隔离，读取上限 2 秒。见[实现边界与真机报告](testing/rust-migration/COORDINATION-DEVICE-REPORT.md)。

### v0.6.0 稳定性预验收（T-213）

独立 Android 包运行真实 PlayerProvider 与 Media3，以本地静音样本构造三首循环队列。默认连续 1800 秒，每 5 秒采集平台位置、曲序、生命周期、进程 RSS，连续 3 次无推进判失败。前半程在前台，后半程切后台并熄屏，以采样中的生命周期字段为证。与真实网络、可听性和发布签名验收分开。结果见[真机报告](testing/rust-migration/SOAK-DEVICE-REPORT.md)。

## 5. Rust 治理层（TRD-04）

### 5.1 迁移范围

| 迁 | 不迁 |
| --- | --- |
| 治理层纯计算（7 单元） | md3Music UI（零改动） |
| | 落雪 JS 内核（需跟上游更新） |
| | 网络与 IO（留在 Dart） |

### 5.2 桥接方案：**C FFI（不是 flutter_rust_bridge）**

参照 md3Music 已有的 `kugou_server`（`libkugou_server.so` + dart:ffi）。

| 方案 | 采用 | 理由 |
| --- | --- | --- |
| flutter_rust_bridge | ❌ | 需 codegen，增加构建复杂度 |
| **纯 C FFI** | ✅ | 项目已有先例，接口都是简单类型 |

### 5.3 导出符号（7 个）

```c
const char* qf_version();
void        qf_free_string(char* ptr);
const char* qf_quality_fallback(const char* requested);
const char* qf_order_platforms(double kg, double kw, double tx, double wy, double mg);
const char* qf_normalized_name(const char* name);
int32_t     qf_accepts(const char* an, const char* as, int64_t ad,
                       const char* bn, const char* bs, int64_t bd);
double      qf_health_score(int64_t ok, int64_t fail, int64_t avg,
                            int64_t lastFail, int32_t poisoned,
                            int32_t cooling, int64_t now);
```

### 5.4 交叉编译（关键坑）

| 操作 | 体积 | 符号 | 结果 |
| --- | --- | --- | --- |
| Cargo `strip = true` | 343 KB | ❌ | dart:ffi 找不到函数 |
| Cargo `strip = false` | 4457 KB | ✅ | 太大 |
| `llvm-strip --strip-unneeded` | 339 KB | ❌ | 剥离导出符号 |
| **`llvm-strip --strip-debug`** | **493 KB** | ✅ | **正确** |

**结论**：`Cargo.toml` 保持 `strip = false`，编译后手动 `llvm-strip --strip-debug`。
产物：4 个 ABI（arm64-v8a / armeabi-v7a / x86_64 / x86），真机确认加载 v0.1.0。

### 5.5 等价标准

**逐字节一致**（ADR-003），不放宽浮点容差。

**关键设计**：时间戳由 Dart 侧传入，Rust 不调系统时钟；否则两进程时间点不同，永远无法一致。

**实测**：7 单元 47 测试通过；逐字节对照项逐条比对一致（含浮点 `0.6400000000`），明细见 `testing/rust-migration/MAP.md`。

### 5.6 装载与 kill switch

```dart
// 按平台打开动态库
if (Platform.isAndroid) return DynamicLibrary.open('libxy_governance.so');
if (Platform.isWindows) return DynamicLibrary.open('xy_governance.dll');
```

**机制：运行时加载，没有编译期开关。**

```dart
final rust = XyRustGovernance.load();   // 打开动态库；失败返回 null
```

| 想要的效果 | 操作 |
| --- | --- |
| 用 Rust（默认） | 正常构建，`.so` 随 `jniLibs` 打包，启动加载即生效 |
| 强制回退 Dart | 删掉 `jniLibs/<abi>/libxy_governance.so` 后重建 |
| 确认是否生效 | 启动日志里的 `qf_version` 是否打印 |

> ⚠️ **订正（v0.1.1 核实）**：早期文档与 `MAP.md` 写的 `--dart-define=XY_RUST_GOV`
> 在代码里**并不存在**（全仓库检索命中 0 次），照文档传参不会有任何效果。
> 真实的 kill switch 只有「动态库在不在」。
**注意**：必须在启动时 `warmUp()` 主动探活，不能只在 `score()` 里惰性加载（无数据时 `score()` 提前返回，Rust 永远不加载 —— M12 的真实 bug）。

---

## 6. 可复现构建（TRD-05）

### 6.1 bundle 构建（v0.1.0 补回，此前是手工补丁）

```
open-source/md3Music/tools/lin-bundle/
├── vendor/lx-kernel-desktop/   落雪内核源码（93 文件，0.43 MB，含 LICENSE/NOTICE）
├── shims/                      process-shim / renderer-store / renderer-utils
├── entry.js                    还原导出面：search/getLyric/getPic/getPlaylist/searchPlaylists/sources
├── build.mjs                   esbuild 配置（node:zlib / crypto / dns / @common / @renderer 别名）
└── package.json
```

| 约束 | 说明 |
| --- | --- |
| 内核源码一字不改 | 差异全部在 entry/shims 层 |
| 产物固定 | `assets/lin/musicsdk.bundle.js`（300.8 KB） |
| 校验脚本 | `testing/rust-migration/verify-lin-bundle.mjs`，10 项检查 |

### 6.2 防复发脚本（提交前必跑）

```powershell
node testing/rust-migration/verify-lin-bundle.mjs
```

检查 5 类：6 个导出齐全 / KRC 解码非占位 / 解码为真实实现 / zlib inflate 存在 / 平台 `getLyric` ≥ 5。

### 6.3 Rust 交叉编译

```powershell
cd testing/rust-migration/rust
$env:ANDROID_NDK_HOME = "<NDK>"
cargo ndk -t arm64-v8a build --release
llvm-strip --strip-debug target/aarch64-linux-android/release/libxy_governance.so
```

---

## 7. 发布工程（TRD-06）

### 7.1 版本单一来源

| 来源 | 值 | 规则 |
| --- | --- | --- |
| `open-source/md3Music/pubspec.yaml` | `0.1.0+1` | **唯一事实源**；`+N` 是 Android versionCode，必须递增 |
| 根 `VERSION` | `0.1.0` | 与之同步 |
| git tag | `v0.1.0` | 必须等于 `v` + pubspec 主版本，CI 强校验 |

### 7.2 签名

| 项 | 位置 | 说明 |
| --- | --- | --- |
| 私钥 | `backup/private-sensitive/release.jks`（+ `android/` 副本） | **不入库**，`.gitignore` 覆盖，历史无记录 |
| 密码 | `backup/private-sensitive/keystore.properties` | 同上；CI 用 Secrets `KEYSTORE_PROPERTIES` / `KEYSTORE_BASE64` |
| 解析 | `app/build.gradle.kts` 用 `rootProject.file()` | 相对 `android/` 解析；用 `file()` 会解析到 `android/app/` 而报错 |
| 证书 | `CN=XingYuan Music, OU=Release, O=XingYuan` | SHA-256 `7A:7B:33:50:...:E2:47` |

**红线**：私钥丢失 = 已安装用户永久无法升级（Android 只允许同签名覆盖）。必须离线备份。

### 7.3 CI（`.github/workflows/release.yml`）

```
触发：push tag 'v*'  或  workflow_dispatch（手填 tag）
步骤：checkout → 版本一致性校验 → JDK 17 → Flutter 3.50.0
      → pub get → 恢复签名（缺失则回退 debug 并 warning）
      → build apk --release --flavor lite
      → 改名 + sha256 → 上传构建产物（标签构建到此结束）
仅手动 workflow_dispatch 且 publish=true 时由 CI 创建 GitHub Release。
常规双渠道发布用 release-both.ps1 分发同一 APK，避免摘要不一致。
```

| 指标 | 值 |
| --- | --- |
| 首次构建 | 20m53s |
| 有 Gradle 缓存 | **10m0s** |
| 本机 release 构建 | 约 90~180s |

### 7.3.1 播放回归（开发检查）

按 PRD FR-02、FR-07 与 NFR-04，播放器测试按实例注入 XY 取链桥，生产默认仍使用单例。按桥接调用统计恢复次数，不依赖下游 HTTP 重试次数。游客在线歌曲允许恢复，付费长音频和本地文件不发起普通在线恢复。离线测试不替代真机验收。

#### 起播与音质（T-206 / T-207）

直接装载完成后若请求失效，复用用户暂停检查，仅最新意图仍为暂停且无新请求时补发暂停。沿用 player.firstProgress（结构化事件 player，event 字段为 firstProgress）。按 session 和 request 关联请求，装载期间不消费进度；指定起点或装载期改定位时更新基线。位置推进仅代表平台信号，不能证明扬声器出声。记录档位时仅用已知枚举，不增加歌曲、链接或用户字段。
预取按请求档位判断是否过期，按相同链接的返回档位展示。缺档缓存不得回填偏好，手动改档及限速降档通过 refreshUrl 跳过旧直链读取，保留新结果写入。在线非 MV 的首次有效进度附带 qualityPreference 和 reportedQuality，分别表示事件发生时的偏好与音源报告档位；后者只允许已知档位或 unknown，未经音频解码验证。汽水源仅根据 URL 路径末尾的 .flac 推断 FLAC，查询串或高码率不足以证明无损。

### 7.4 发布前检查（发布版专用）

| 检查 | 方法 |
| --- | --- |
| 版本一致 | tag 与 pubspec 主版本相等（CI 自动） |
| 静态分析 | `flutter analyze lib` → 0 error |
| bundle 完好 | `verify-lin-bundle.mjs` 10/10 |
| release 真机回归 | 冷启动 / 搜索 / 播放 / 歌词 / FFI 加载 / 崩溃 |
| R8 与资源压缩 | 实测未破坏核心功能（`isMinifyEnabled` + `isShrinkResources` 已开启） |
| 脱敏 | 文档与本机路径不得含开发者绝对路径 |

### 7.5 回退与诊断

| 场景 | 做法 |
| --- | --- |
| 新版本有问题 | 暂停分发，逆序 revert 问题提交，验证后发布更高版本。服务端变更单独评估 |
| 用户报障 | 设置 → 关于 → 导出诊断包（脱敏，不含账号数据） |
| Rust 异常 | 删掉对应 ABI 的 `libxy_governance.so` 后重建，`load()` 返回 null 即回落 Dart |

---

## 8. 外壳适配（TRD-07）

### 8.1 保留 vs 新增

| 项 | 动作 |
| --- | --- |
| md3Music UI（672 个 lib 文件） | **零改动**（品牌文案除外，见 8.2） |
| KugouProvider | **保留**（业务数据仍用） |
| kugou_api/ | **保留** |
| kugou_api_server（Rust） | **保留** |
| 新增 `xy_bridge/`（5 文件） | 搜索/取链/歌词/缓存/诊断 |
| 新增 `xy_governance/`（9 文件） | 健康度存储/平台/格式守卫/负反馈/Rust 绑定等 |
| 新增 `xy_source/`（3 文件） | 源导入/管理/更新 |

### 8.2 改动点清单（全部带 `[XY]` 标记，可检索）

| 文件 | 改动 |
| --- | --- |
| `search_page.dart` | 移除双源分段与酷狗搜索分支，只走落雪 |
| `kugou_provider.dart` | 搜索歌曲分支改走 `XySearchBridge` |
| `player_provider.dart` | 12 处取址收敛到 `_resolveUrlByXy()`；歌词走三级链路；失败分类脱离登录态；歌词偏移校准 |
| `full_player.dart` / `full_player_am.dart` / `car_mode_lyric_bar.dart` | 歌词走 `XyLyricBridge`，补 `kgHash` |
| `song_list_item.dart` | 来源徽章 + 不可播放分级提示 |
| `lyrics_view.dart` | 两级确认（单击选中不跳转） |
| `app.dart` | 注册 `/xy_selfcheck`、`/xy_governance` 等自检路由 |
| `settings_page.dart` | 加「音源管理 / 音源治理」入口 |
| `build.gradle.kts` | `applicationId` / `resValue(app_name)` 可覆盖；`signingConfigs` 修 `rootProject.file` |

### 8.3 数据模型对齐

| md3Music | 落雪 | 状态 |
| --- | --- | --- |
| hash | `hash` / `FileHash` | ✅ |
| songName | `name` / `OriSongName` | ✅ |
| artistName | `singer` / `Singers` | ✅ |
| albumName | `albumName` / `AlbumName` | ✅ |
| albumId | `albumId` / `AlbumID` | ✅ |
| duration（毫秒） | `_interval`（秒）× 1000 | ⚠️ 需换算 |
| hash320 | `types[].hash`（320k） | ✅ |
| sqHash | `types[].hash`（flac） | ✅ |

---

## 9. 登录与置空边界（TRD-08，对应 FR-06/07）

自 v0.1.16 起使用酷狗登录。账号相关操作通过 `login_required_sheet` 引导登录，搜索、取链、播放和歌词不依赖登录。歌单由 `LocalPlaylistRepository` 按 `kg:<userid>` 或 `local:guest` 隔离。仅对双方均无能力的入口按总纲 §4 置空。

**补充**：账号切换时必须清云端缓存（`clearAll`），否则会出现串号。

---

## 10. 技术风险与已发生事故

### 10.1 常态化风险

| # | 风险 | 对策 | 现状 |
| --- | --- | --- | --- |
| R-1 | 社区脚本质量参差 | 健康度 + 冷却熔断 + 自愈 | ✅ |
| R-2 | 脚本上游失效 | 自更新 + asset 兜底 | ✅ |
| R-3 | 音质虚标 | 降级链如实返回 | ✅ |
| R-4 | 六源字段差异 | 落雪 core 已统一，桥接层只做实体转换 | ✅ |
| R-5 | UI 改动风险 | 铁律：UI 零改动 | ✅ |
| R-6 | Rust 符号被 strip 剥离 | `--strip-debug` | ✅ |
| R-7 | Rust 加载依赖数据 | `warmUp()` 主动探活 | ✅ |
| R-8 | 歌词平台错配 | 按 (源×平台) 逐个试 | ✅ |

### 10.2 已经发生过的三起事故（防复发要点）

| 事故 | 成因 | 防复发 |
| --- | --- | --- |
| **歌词整条链路静默死亡**（潜伏数个版本） | bundle 未导出 `getLyric` + shim 解码是占位 `throw` + 全程 `catch (_) {}` | `verify-lin-bundle.mjs` 10 项 + `XyDiag` release 留痕 |
| **release 版本无任何日志** | `if (kDebugMode) debugPrint(...)` 在 release 恒假 | `XyDiag` 双通道 + 诊断包导出 |
| **复用 ll music 带进双源并列** | 整体搬 `search_page.dart` 时带入其 R35 设计 | 定位红线写进 PRD §8 + 该文件改动留 `[XY]` 标记 |

### 10.3 已知技术债（不阻塞发布）

| 项 | 量 | 说明 |
| --- | --- | --- |
| 静默 `catch (_) {}` | 92 处 | 只修了歌词链路 4 处；其余非同一类问题 |
| 首页酷狗依赖 | 41 处调用 | 产品决策「保留」，但耦合面大 |
| `helloworld` 源失效 | 启动 8s 探测 | 可选默认禁用 |

---

## 11. 技术需求追溯

| TRD | 对应 PRD | 状态 |
| --- | --- | --- |
| TRD-01 内核接入 | FR-01/02/03 | ✅ |
| TRD-02 桥接层 | FR-01/02/03/08 | ✅ |
| TRD-03 治理层 | FR-01/02, NFR-01/06/07 | ✅ |
| TRD-04 Rust 治理 | NFR-01/03 | ✅ |
| TRD-05 可复现构建 | NFR-09 | ✅ |
| TRD-06 发布工程 | FR-08 | ✅ |
| TRD-07 外壳适配 | 全部 FR | ✅ |
| TRD-08 置空机制 | FR-07 | ✅ |
| TRD-09 musicdl B+C 补充音源 | FR-09 | 🟡 进行中 |

---

## 12. 与 v0.2.0 的差异（历史记录，云渡接入后见 §13）

| 项 | v0.2.0 | **v0.3.0（现行）** |
| --- | --- | --- |
| 健康度持久化 | 自写 `health.json` | **SQLite `lin_governance.db`（schema v3）** |
| 直链缓存 | 无 | **25 min TTL + 提前 60s 续期** |
| 搜索结果缓存 | 无 | 磁盘 7 天 / 200 条 + 结果缓存 10 min |
| 搜索定位 | 单一列表但仍有双源分段 | **纯单源，分段控件移除** |
| 歌词 | LRC 透传；逐字取决于源 | **三级链路 + 真实 decodeKrc + `kgHash`** |
| bundle 构建 | 无（手工补丁） | **`tools/lin-bundle` 可复现 + 校验脚本** |
| release 诊断 | 无日志 | **`XyDiag` + 诊断包** |
| 失败分类 | 依赖酷狗登录态（误判） | 脱离登录态；7 类 + 可重试标记 |
| 分发 | 未定义 | **GitHub Release + 正式签名 + CI** |
| 治理层规模 | Dart 5 文件 / Rust 7 单元 | Dart 31 文件（复用 ll music）+ Rust 7 单元不变 |

---

## 13. musicdl B+C 补充音源（TRD-09，实验）

- **目标**：在落雪之外增加可插拔补充解析引擎；仅保留 B 逐源 Dart（默认启用 `native_dart`）、C 服务端 musicdl 双路；A 本地内嵌 Python 已按用户决策删除。
- **业务入口**：`lib/services/musicdl/musicdl_bridge.dart`，仅通过 `MusicDlEngine` 接口调用；`xy_playback_bridge.dart` 只在落雪全部失败后的 fallback 调用，默认 `MUSICDL_ENGINE=native_dart`；传 `disabled` 可回滚。
- **统一协议**：`search(keyword, sources, limit)` / `resolve(track, quality)`；统一字段 `source/platform/identifier/title/artist/durationSec/quality/downloadUrl/headers/cookies`，搜索与解析均有 `musicdl.*` 日志。
- **A 路（已删除）**：用户决策删除本地 Python；已移除 `local_python_engine.dart`、`android/musicdl_engine/`、embedded_python 配置分支及 Chaquopy PoC 工作树。历史 PoC 证明完整依赖被 `pycryptodomex>=3.23` 阻塞且体积开销大；不再支持该路线。
- **B 路**：`lib/services/musicdl/sources/` 已注册 7 个国内源：`MiguSource`、`FiveSingSource`、`NeteaseSource`、`KuwoSource`、`KugouSource`、`QQSource`、`SodaSource`，均通过真实网络搜索+取链验证。`KuwoSource` 使用搜索列表 + `KuwoCrypto` 加密 mobi 查询；`KugouSource` 优先签名 `/v5/url`，回落 `getSongInfo`（付费/VIP 曲目按上游返回失败，音质按 bitRate 标注）；`QQSource` 搜索走 musicu，取链走 vkeys 公开接口并按 kbps/后缀标注实际音质（320k/flac 已验证）；`SodaSource` 搜索走匿名 `/luna/sug` 联想并经 `/luna/h5/track_v2?device_platform=web` 补全元数据，解析使用 H5 `video_model.video_list` 并按其实际 bitrate 标注音质；当 `video_duration` 明显小于 `track.duration`（试听片段）时返回失败，不冒充整曲，交由桥接层继续匹配。`NativeDartEngine` 对每个源的搜索加 8 秒超时（构造函数可注入覆盖），超时记录 `timeout` 并返回空结果，不阻塞其他源；`SodaSource` 的 H5 详情使用 8 分钟/64 条内存缓存，搜索后解析复用详情并按 `expiresAtMs` 提前 30 秒失效。多源结果按源轮询合并，避免首个源占满 limit；同曲同音质并发解析做 in-flight 去重；真机 native fallback 已命中咪咕 FLAC 与网易云 128k；`QianqianSource` 搜索可用但 tracklink 对主流曲目无播放路径，暂未注册。默认引擎 `native_dart`，`MUSICDL_ENGINE=disabled` 可回滚。
- **C 路**：`server/musicdl_engine/server.py` 已部署到 `/opt/xy-musicdl`（systemd + Caddy `/xy-musicdl/*`）；生产默认 `KuwoDirect,SodaDirect`（直连源搜索并行、结果按源轮询合并），使用 keep-alive `requests.Session`、300 秒/128 条搜索缓存及 `MUSICDL_MAX_CONCURRENCY=4`。新增 `/resolve_song` 服务端单次完成搜索、匹配、解析，Dart `RemoteMusicDlEngine` 通过 `MusicDlMetadataResolver` 接入合并路径，减少设备到服务端的第二次往返；真机热路径约 2.5–3.5 秒（首次冷路径可能 6–10 秒），已确认播放器 ready、播放命令接受与进度推进。直连适配含 `KuwoDirect`、`NeteaseDirect`、`SodaDirect`（汽水匿名联想 + H5 整曲详情，详情缓存复用搜索缓存 TTL/最多 256 条，试听片段拒绝）；`/resolve_song` 支持可选 `source`/`sources`，按候选直连源顺序逐个搜索-匹配-解析并在首个成功时返回。保留 `/search` + `/resolve` 的客户端匹配回退；可选 `KuwoMusicClient`、`FiveSingMusicClient`。`MiguMusicClient` 在 VPS 返回空结构；服务端已禁用 musicdl logging；remote 搜索超时 90 秒。
- **产品命名与页面**：musicdl 对外名 **云渡音源**；主页面 `/lin_sources` 定名 **洛林音源**，展示落雪 + 云渡的合计音源数、已启用数、统一成功率和累计请求，并声明统一调度口径“落雪优先、落雪失败后云渡补位”。二级页 `/luoxue_source`（落雪音源，原池页）与 `/yundu_source`（云渡音源）；治理层分开为 `/lin_governance`（落雪治理）与 `/yundu_governance`（云渡治理，自身成功率/耗时/源统计）。云渡治理指标由 `MusicDlBridge.governanceSnapshot` 维护，独立于落雪健康度。
- **歌曲标签**：UI 徽章使用洛林短码 `lx`+平台码（落雪：`lxkg/lxkw/lxwy/lxmg/lxtx` 等）与 `yd`+平台码（云渡：`ydkg/ydkw/ydwy/ydmg/yd5s/ydsd` 等），统一映射实现于 `lib/services/xy_governance/xy_source_labels.dart`；内部 `sourceTag` 仍保留 `lin:<platform>:<platform>` 等格式以兼容既有取链与数据。
- **云渡音源页（2026-12-19）**：`YunduSourcePage` 对齐 `LuoxueSourcePage` 的产品结构，复用 `LinSectionHeader` 并新增云渡健康度环形仪表、源卡片（标签/补位统计/启停/排序/一键检测）与治理入口。`MusicDlBridge` 新增总开关 `userEnabled`（偏好键 `yundu_source_enabled`）、逐源禁用集合（`yundu_source_disabled`）、顺序列表（`yundu_source_order`）、`configRevision` 与 `loadPreferences/setUserEnabled/setSourceEnabled/saveSourceOrder/orderedSources/enabledSources/probeSources`；B 路 `_resolveForSongImpl` 通过 `NativeDartEngine.search(sources: enabledOrdered)` 应用启停与顺序，引擎按传入 sources 顺序执行并轮询合并；`probeSources` 仅做每源一次轻量搜索并记录 `musicdl.probe.source`。C 路源清单由服务端托管，本页只读展示；洛林统一总览监听 `configRevision` 并同步已启用数量。
- **搜索并列（2026-12-19）**：`SearchPage` 在歌曲搜索提交时并发调用 `LuolinSearchService.searchAll`、歌单搜索与 `MusicDlBridge.search(keyword, limit:20)`；新增 `_yunduResults/_yunduSearching/_currentYunduQuery` 与 `search.yundu` 埋点。歌曲类型页的 pinned 源分段改为「落雪源 / 云渡源」（`_sourceTabIndex` 1/2），云渡结果独立列表、按 `id + sourceTag` 去重，空结果/加载态各自展示；`Song.sourceTag` 使用 `yd:<source>:<platform>`，通过 `XySourceLabels` 继续显示 `yd<平台码>`。非歌曲类型保持落雪/酷狗既有路径。播放器仍走洛林统一取链（落雪优先、云渡补位），云渡全局开关关闭时不发起云渡搜索。
- **云渡播放四项修复（2026-12-19）**：
  - 排序：新增 `musicdl_ranking.dart` 的 `MusicDlRanker`，按标题/歌手匹配、版本标签（原版优先，query 命中 Live/DJ/伴奏/Cover 时对应版本优先）和时长打分；`NativeDartEngine.search` 收集全部源候选后统一排序并截断，`MusicDlBridge.search` 再按业务查询过滤无关结果；同标题同歌手去重。
  - 直连点播：`Song` 新增 `yunduTrack`（`MusicDlTrack.toJson`，随队列序列化）；`MusicDlBridge.resolveTrack` 直接解析指定曲目；`XyPlaybackBridge.resolveFor` 接收 `yunduTrack` 时先直连原源，日志 `musicdl.track.resolve`，失败才回退统一链路。
  - 歌词：`YunduLyricService` 按内联歌词 → 原始平台 musicSdk（`LinRuntime.getLyric`）→ 酷狗歌词候选匹配的顺序获取；`LyricCandidateRanker` 按标题/歌手/时长/版本选候选，明显错版本返回空；`KugouApiClient.getLyricResult`/`KugouProvider.getLyricResult` 新增可选 `title/artist/durationMs` 参数；`full_player`、`full_player_am`、`car_mode_lyric_bar`、`player_provider` 的歌词链路接入云渡分支并记录 `musicdl.lyric`。
  - 评论：`LinCommentService.resolveSource` 识别 `yd:<source>:<platform>` 并映射到 kg/kw/tx/wy/mg，使用 `yunduTrack.identifier/raw` 构造评论所需 `hash/songmid/audioId/contentId/copyrightId`；`showSongCommentsSheet` 传入 `song`；`CommentsView` 对不支持平台（汽水/5sing）按标题/歌手/时长匹配酷狗同曲后回退 kg 评论。
- **云渡歌词/时长与原 musicdl 对齐（2026-12-19）**：对照参考 `musicdl/modules/sources/migu.py`、`fivesing.py`，原项目在播放解析阶段取源歌词（咪咕 `search.lyricUrl` 或 `listen/v1.0.data.lrcUrl` 下载 LRC；5sing `song/newget.data.dynamicWords`）并用 `listen-url.data.song.duration` 回填真实时长；本移植搜索阶段未保留咪咕 `lyricUrl`、咪咕搜索 `duration` 为空导致 `Song.duration=0`，酷狗候选匹配无法用时长筛选从而选中短版本歌词。修复：`MiguSource.raw` 保留 `lyricUrl`；`YunduLyricService.fetch` 按内联歌词 → 咪咕直取 → 5sing 直取 → 原平台 musicSdk → 酷狗候选顺序，并新增 `musicdl.lyric src=migu_direct/fivesing_direct` 埋点；`MusicDlResolveResult.durationSec` 与 `XyResolveResult.durationSec` 透传，`MiguSource.resolve` 从 listen 响应解析实际时长，`PlayerProvider` 两处播放成功分支回填 `Song.duration`。
- **可逆性**：B/C 任一路均可独立删除；接入前快照为 `snapshot/pre-musicdl-20261218` / tag `pre-musicdl-20261218`。构建开关仅剩 `disabled|native_dart|remote`。

## 14. 曲目归一与指纹验证（TRD-10，方案 B；已实现、后置接入）

- **状态**：独立模块已实现并通过测试，**按用户决策暂不接入搜索、播放、歌词、评论或候选池**；正常使用链路不调用本模块，分布式曲库指纹采集计划同步后置。详细设计/阈值见 [docs/plans/SONG-IDENTITY.md](docs/plans/SONG-IDENTITY.md)。
- **模块落点**：`open-source/md3Music/lib/services/xy_identity/`
  - `xy_identity_models.dart`：`IdentityVerdict`（confirmedSameRecording / probableSameRecording / sameWorkDifferentVariant / sameWorkDifferentRecording / differentWork / insufficientEvidence）、证据、`SongIdentityInput`、`AudioFingerprint`、`PcmAudio`、`IdentityDecision`。
  - `xy_song_normalizer.dart`：全角/大小写/标点归一；括号与尾部版本词解析；版本词表（Live/伴奏/Cover/DJ/Remix/加速/慢放/降调/Nightcore/钢琴/ acoustic/吉他/八音盒/Demo/Radio Edit/Extended/Remaster/女声/男声等）；歌手拆分与 feat 区分；ISRC 12 位与 MusicBrainz Recording UUID 校验。
  - `xy_metadata_identity_engine.dart`：纯元数据判定，策略 `xy-id-meta-v1`；时长一致阈值 `Δ≤2000ms 且 Δ/max≤2%`、边缘阈值 `Δ≤4000ms 且 Δ/max≤4%`；2:04 vs 2:05 只到 `probableSameRecording`；版本冲突为不同版本；同 ISRC/MBID 为确认；时长/歌手/未知版本缺失进入 `insufficientEvidence`。
  - `xy_audio_fingerprint.dart`：`xy-fp-v1`；PCM 重采样至 11025Hz，FFT 1024 / hop 512，32 个对数频带（80–3800Hz），帧内去均值+时间平滑，3×3 局部峰值，相邻峰对哈希；比对用时间差投票，初始阈值 minMatchedHashes=18 / minAlignedRatio=8% / maxOffset=±64 帧 / minOverlap=80 帧；阈值待真实曲库校准。
  - `xy_recording_identity_verifier.dart` / `xy_fingerprint_provider.dart`：元数据 + 指纹总入口；`verifyWithAudio` 只在元数据为 probable/insufficient/sameWorkDifferentRecording 且两侧 URL 齐全时按需解码；版本冲突、权威 ID 已确认或作品不同不触发解码。
  - `xy_pcm_head_decoder.dart`：复用 Android `automix_analysis` 通道的 `decodeHead`，新增可选 `headers`（Referer/User-Agent）；非 Android 或解码失败返回 null 并回退元数据结论；未新增 APK 依赖。
  - `xy_song_identity_adapter.dart`：`Song` / `MusicDlTrack` → `SongIdentityInput` 字段搬运。
- **测试证据（2026-12-20）**：`test/services/xy_identity/` 52 项单测全部通过，模块行覆盖率 98.1%（561/572）；`flutter analyze` No issues found；Android 真机 `integration_test/xy_identity_smoke_test.dart` 通过（MediaExtractor/MediaCodec 解码本地 WAV → 指纹匹配同录音变体成功、不同旋律失败、provider 端到端通过）。
- **性能实测（Redmi M2104K10AC / 天玑 1200，debug 构建，40 秒 44.1kHz PCM）**：首次指纹提取 99ms、重复 68ms（1,754 哈希）、自匹配 15ms；本地 WAV 原生解码 501ms、RSS 增量约 7.7MiB；1,000 对元数据比较 198ms。接入前必须补指纹缓存、后台 isolate 与并发限制。
- **后置的曲库指纹计划**：未来只能以 opt-in、去标识、本地去重、异步批量上报方式收集归一化元数据+紧凑指纹，服务端保存观测并做版本化校验/聚类/抽样复核；默认不采集，不关联账号/搜索词/URL/Token；数据量、阈值与误合并率达标且用户明确批准后才讨论候选池接入。
- **可逆性**：模块均为新增文件，Android 原生改动仅新增可选 `headers` 参数并带 `[XY]` 标记；删除模块目录并还原该参数即回到原状。

---

## 15. 网页 AI 指令 DSL（F-024，独立于 MCP）

### 15.1 模块与文件

| 文件 | 职责 |
| --- | --- |
| `lib/services/xy_instruction/xy_instruction_models.dart` | 指令、操作、解析结果、快照、计划、diff、撤销模型 |
| `lib/services/xy_instruction/xy_instruction_parser.dart` | 从代码块/说明文字提取 JSON；严格 Schema 校验；未知字段/op 拒绝 |
| `lib/services/xy_instruction/xy_instruction_engine.dart` | 纯函数操作引擎；当前支持 `merge`/`dedupe`/`rename`/`sort`；生成 dry-run diff |
| `lib/services/xy_instruction/xy_instruction_prompt.dart` | 生成给网页 AI 的固定规则文档与只读歌单摘要（歌曲样本上限 20） |
| `lib/services/xy_instruction/xy_instruction_service.dart` | 连接 parser/engine 与本地仓储：preview/apply/undo/prompt/context |
| `lib/modules/user/playlist_instruction_page.dart` | 「我的」页独立入口页；复制、粘贴、预览、确认、撤销 |
| `lib/data/models/playlist_edit_snapshot.dart` | 编辑快照、冲突异常、校验异常 |

不依赖 `lib/modules/mcp/` 与任何网络/LLM API；后续 MCP 下批次接入时保持独立演进。

### 15.2 指令协议 v1

- 顶层固定字段：`version: 1`、`intent`（非空描述）、`ops`（非空，最多 20 条）；未知字段拒绝。
- 歌单以名称引用；不存在或重名均整批报错，不猜测。
- `merge`：`sources[]`、`target`（必须不存在）、`dedupe`（默认 true）；按来源顺序合并并保留完整 `Song` 对象；去重键为 `Song.id + sourceTag`。
- `dedupe`：对已有歌单原地精确去重，保留首次出现顺序。
- `rename`：重命名普通本地歌单；与其他歌单重名报错。
- `sort`：按 `title/artist/album/duration` 与 `asc/desc` 稳定排序。
- 虚拟「我喜欢」受保护；当前账号操作范围仅包含设备资产与当前账号本地歌单。

### 15.3 执行与一致性

- `LocalPlaylistRepository.captureEditSnapshot()`：捕获当前账号可编辑歌单，基于完整歌单 JSON 的 SHA-256 生成 fingerprint。
- `XyInstructionEngine.plan()`：仅操作内存快照，生成 `XyInstructionPlan`（errors/warnings/changes/upserts）。
- `LocalPlaylistRepository.applyEditBatch()`：写前对比 fingerprint；拒绝修改其他账号/虚拟歌单；upsert/delete 一次性替换缓存并单次持久化；持久化失败恢复原缓存。
- `XyPlaylistInstructionService.apply()`：成功后记录本地埋点 `playlist.instruction.apply`（仅数量/批次），返回撤销信息；`undo()` 以 post-apply fingerprint 校验后删除新建歌单并恢复更新前歌单。
- UI 在输入变更时清空旧预览；确认前重新校验快照；冲突时要求重新生成预览。

### 15.4 验证

- 单元/服务测试：`test/services/xy_instruction/`，15 项通过（解析、Schema、merge 去重、dedupe、rename、sort、目标冲突、重名、受保护歌单、快照冲突、撤销、其他账号保留、规则文档脱敏）。
- 组件测试：`test/widgets/playlist_instruction_page_test.dart`，1 项通过（预览不写库 → 确认执行 → 撤销）。
- 静态分析相关文件无 error/warning。
- 首版范围不含跨源同曲去重、split/filter/remove_tracks、删除整单、LLM API 调用与 MCP 共用执行层。

### 15.5 可用性修复（2026-12-20，已随 v0.5.2 发布）

- **解析器兼容**：未知字段忽略；兼容字符串形式 version / 布尔值、顶层 target 回退、单个 sources 字符串、大小写 order；未知 op 与缺失/非法必填字段仍严格报错。
- **网页 AI 规则**：明确只输出 JSON、需在同一条消息补充整理需求，避免 AI 直接输出示例；歌单摘要样本从 20 首降到 5 首，控制提示词长度。
- **页面引导**：顶部 3 步操作说明 + 「使用说明」弹窗（支持操作、限制、常见错误、隐私）；展示可操作歌单名与数量、支持查看全部/刷新；无普通本地歌单时明确提示。
- **操作反馈**：新增「填入示例」「清空」；生成预览后自动滚动到结果并提示；解析/校验失败展示原因、修复建议和重新复制规则按钮。
- **测试**：解析器兼容测试 + 空歌单/使用说明组件测试；DSL 相关测试共 18 项通过；已随 v0.5.2 发布。

### 15.6 功能扩展与健壮性（2026-12-20，已随 v0.5.2 发布）

- **新操作**：create / delete / append / remove_songs / extract / reverse / shuffle；支持按顺序组合，delete 与 remove_songs 可在预览中查看并在执行后撤销；extract 无匹配歌曲时报错而非创建空歌单。
- **筛选器 where**：title_contains / artist_contains / album_contains、title_equals / artist_equals / album_equals、source_tag、source_tag_prefix、min_duration / max_duration（AND 语义，remove_songs 必填，其他可选）。
- **输入与结构限制**：原始输入 ≤ 256 KB；JSON 嵌套 ≤ 32 层；单次 ops ≤ 20；merge/append 来源 ≤ 20 且不可重复；limit 1..50000；新歌单/追加后歌单 ≤ 50000 首；歌单名 1..200 字符且拒绝控制字符；intent ≤ 500 字符；description ≤ 500 字符。
- **解析健壮性**：JSON 提取最多尝试 64 个对象起点；平衡扫描在超深嵌套时提前停止；版本支持 1.0；未知字段忽略但未知 op、缺失/非法必填字段仍报错；append/extract 的 where 至少一个条件，min_duration 不得大于 max_duration。
- **引擎/服务**：重复来源、自追加、删除受保护歌单、空提取、目标重名、超限来源/歌曲数量均返回明确错误；删除歌单写入 deletes 并通过 applyEditBatch 原子提交，撤销恢复被删除歌单。
- **提示词/界面**：网页 AI 规则与使用说明同步 11 种 op、筛选字段和限制；歌单摘要新增 sourceTags 供来源筛选；页面预览卡支持删除歌单展示。
- **复查修复**：`sourceTag` 为空按 `kugou` 归一，与摘要 `sourceTags` 及筛选器一致；op 名称兼容大小写/首尾空格；引擎直接调用时拒绝空 `where`、空来源和非法 `limit`；畸形输入只返回错误、不抛异常；删除撤销恢复原歌单与曲目。
- **验证**：29 项 DSL 相关测试通过；静态分析无问题；已随 v0.5.2 发布。

### 15.7 全链路日志埋点（2026-12-20，已随 v0.5.2 发布）

- **统一入口**：新增 `xy_instruction_telemetry.dart`，事件前缀 `playlist.instruction.*`，默认写入 `XyEvent`（进入现有诊断上报队列），测试可注入内存 sink；埋点异常全部静默。
- **解析器**：parse.begin / parse.end（ok、ms、len、ops、errs、错误 paths）。
- **引擎**：plan.begin / op（idx、op、ok、ms、错误 path/err 类型）/ plan.end（changes、creates、updates、renames、deletes、added、removed、reorders、warnings、errs、paths）。
- **服务层**：preview.begin/end/fail、snapshot、prompt.build、context.build、playlists.load、apply.begin/end/fail（stage=validate/repo/post_snapshot）、undo.begin/end/fail；保留并增强原有 `playlist.instruction.apply` / `.undo` 成功事件（ms、ok、updated/deleted 计数）。
- **页面动作**：page_open / page_close（停留 ms）、copy_prompt、paste、preview、apply、undo、fill_example、open_guide、open_playlists、refresh_playlists、clear_input；覆盖成功、空输入、无歌单、冲突、异常与加载失败分支。
- **隐私边界（R-5）**：只记录计数、耗时、长度、op 名称、错误路径、错误类型、ok/reason；不记录原始 JSON、剪贴板文本、歌单名、歌曲/歌手/专辑、账号或提示词全文；错误消息不进入日志。
- **验证**：新增解析器/服务全链路埋点与隐私脱敏测试、页面动作断言；DSL 相关 32 项测试通过，静态分析无问题，debug APK 构建成功。

## 16. 线上日志审计修复（2026-12-20，服务端已生效，客户端已随 v0.5.1 发布）

- **诊断上报隐私**：客户端账号头只发送类别 `guest`/`member`/`unknown`；服务端 `xy-logs` 写入 meta 前再次归一化，历史 729 份 meta 已清理，剩余原始 `kg:<uid>` 为 0（R-5）。
- **日志服务稳定性与容量**：`xy-logs` 忽略 BrokenPipe/ConnectionReset；`XY_LOGS_KEEP_DAYS=14`；`journald` 增加 `SystemMaxUse=200M`，日志由 631MB 降至约 191.5MB。
- **服务鉴权与 SSH**：`xy-musicdl` token 为空时 fail-closed（无 token 返回 401）；SSH `PermitRootLogin prohibit-password`，密码认证保持关闭。
- **客户端遥测与回退**：诊断上报阈值 3KB→16KB、周期 5→15 分钟；远程 `musicdl` 搜索超时 90→20 秒、HTTP receive 95→35 秒；远程失败日志补 `stage`（timeout/connection/http 状态）。
- **自动领取 VIP**：领取接口空响应/异常时写入 24 小时本地退避，避免每次启动/登录重复触发 502。
- **源预热与启动诊断**：默认禁用 `builtin:sixyin`、`builtin:flower`；`startup.restore` 补齐 `reason`（restored / resolve_failed / exception）。
- **当前实测**：`/opt/xy-musicdl` 新服务 `/search` 约 0.85–1.01 秒；历史 12.5 秒级延迟主要来自旧部署/旧客户端样本。
- **QQ 原生源**：`musicu` 搜索常返回 module code 2001 且结果为空；`QQSource.search()` 已增加 QQ 智能框公开搜索回退（返回带 songmid 的候选，沿用 vkeys 取链），3 项单测通过；已随 v0.5.1 发布，真实设备成功率观察中。
- **遗留**：8787/8099 公网暴露面需通过云防火墙或维护窗口收紧。

## 17. 更新面板进度显示修复（2026-12-20，已随 v0.5.3 发布）

- **根因**：Gitee Release API 的资产列表没有 `size` 字段；Gitee 兜底返回的 `ReleaseInfo.androidApkSize` 为 null，`UpdateDownloadController.total` 变为 0，面板 `_progressText` 因此一直显示“准备中…”。实际下载走未知总长单流，完成后仍可安装。
- **Gitee 兜底**：资产缺少 size 时用 HEAD 探测 Content-Length（支持 `content-range` 兜底，失败返回 null 不阻断更新检查）；实测 v0.5.2 Gitee 资产 HEAD 返回 `Content-Length: 59734102`。
- **控制器/面板**：新增共享 `formatUpdateProgress`；总大小未知且收到字节后显示“已下载 X MB · 速度”，未收到字节显示“正在连接下载线路…”，不再停留在“准备中”；通知栏未知总大小以 0 表示不确定进度。
- **下载器**：总大小未知时强制单流并跳过段长度校验；服务器返回 200 且已有部分文件时从头重写，避免追加脏数据；已知大小路径保持分片/断点续传逻辑。
- **验证**：新增 `update_progress_text_test` 2 项、`github_release_client_gitee_test` 2 项，连同更新检查测试共 12 项通过；待发版。

## 18. AI 指令 DSL 下一阶段扩展（2026-12-20，已随 v0.5.3 发布）

- **P0 对话死循环修复**：规则区分查询类与整理类；查看/检查/统计/列表类直接中文回答，不输出 JSON；摘要只有前 5 首时提示复制“完整歌单内容”；增加禁止重复同一句 fallback 的规则；页面新增“复制完整歌单”（全量歌曲）与执行后“复制最新歌单摘要”。
- **P1 只读与歌曲级操作**：新增 `inspect`（别名 `list`，范围 playlists / playlist / favorites，输出歌单统计、来源分布、重复数、筛选歌曲，不产生可执行计划）；新增 `keep_songs`、`clear`、`move`、`restore_order`、`trim`、`split`；`sort` 支持 `fields` 多字段排序；筛选器新增 not_contains、`source_tag_in` 与 `any` OR 子条件组（不支持嵌套）。
- **P2 收藏与清单**：新增 `favorite_add` / `favorite_remove` 与 `inspect` favorites 范围；服务层将收藏纳入快照、冲突校验、应用与撤销（仅本地「我喜欢」，不触发酷狗云端同步）；`merge`/`dedupe` 支持显式 `match=identity`（复用 `xy_identity` 元数据归一，非声学指纹）；新增 `export`（M3U/JSON）与页面导入 M3U/JSON 清单（导入可撤销）；撤销历史持久化最近 5 批（SharedPreferences），跨重启可撤销上一批。
- **边界**：favorite 操作只改本地 `FavoritesRepository`，页面执行/撤销后尝试刷新 `FavoritesProvider`；identity 去重仅在显式指定时启用，默认仍为 `id + sourceTag`；导入 M3U 的 URL/本地路径按原样保存，可播性取决于原资源；完整歌单上下文可能较大，由用户主动复制。
- **验证**：DSL 解析/引擎/服务/埋点/页面测试共 49 项通过，`flutter analyze` 相关文件无问题；待发版。

## 19. 功能反馈与改进建议渠道（2026-12-21，已随 v0.5.3 发布 / 服务端已部署）

- **客户端**：新增 `lib/services/xy_feedback/xy_feedback_service.dart` 与 `lib/modules/settings/feature_feedback_page.dart`；我的页 AI 指令入口下方新增“功能反馈与改进建议”入口；支持功能反馈/改进建议两种类型、可选标题与联系方式、5~2000 字正文。
- **账户识别**：默认附带账户尾号（`CloudOutboxRunner.currentAccountId()` 末 4 位，游客为 guest）、Android 标识（`MediaStoreService.getDiagnosticIdentity()['androidId']`，取不到回退 `DiagnosticReporter.deviceId()` 安装标识）、客户端生成的反馈编号 `FB<yyyyMMdd>-<6位hex>`；识别码由 `A<尾号>-<Android/安装标识前8位>-<反馈编号>` 组成；可关闭识别信息，改发 `ANON-<反馈编号>`。应用版本、机型、系统、平台随反馈附带。
- **接口**：`POST /xy-logs/feedback`（复用 X-Xy-Token，JSON 上限 32KB，类型/正文/长度校验，按 Android/安装标识限流 10 次/10 分钟，同反馈编号幂等返回，落盘 `data/feedback/<日期>/<编号>.json`，文件权限 600）；`GET /xy-logs/feedback/list` 与 `GET /xy-logs/feedback/get` 提供 Token 鉴权的查询。Caddy 现有 `/xy-logs/*` 路由直接生效。
- **隐私**：反馈正文、联系方式由用户主动填写并明确告知；不自动附带登录凭据、歌单、搜索词、播放历史；服务端不保存 IP，反馈按 `XY_FEEDBACK_KEEP_DAYS`（默认 180 天）清理。
- **验证**：服务层 4 项、页面组件 2 项测试通过；线上 `POST /feedback`、`GET /feedback/get`、`GET /feedback/list` 自测通过并清理测试记录；公网端点无 Token 返回 401。

## 变更记录

| 版本 | 日期 | 变更 |
| --- | --- | --- |
| v0.5.26 | 2026-12-30 | v0.6.0 发布同步：双渠道同一 APK，sha256 闭环验证通过 |
| v0.5.20 | 2026-12-21 | v0.5.3 发布同步：更新面板进度修复、DSL 下一阶段扩展、功能反馈与改进建议渠道随版本发布 |
| v0.5.19 | 2026-12-21 | 新增 §19 功能反馈与改进建议：客户端表单与识别码（账户尾号+Android标识+反馈编号）、匿名选项、服务端 /xy-logs/feedback 及查询接口 |
| v0.5.18 | 2026-12-20 | 新增 §18 DSL 下一阶段扩展：查询分流/防循环、inspect/list、keep_songs/clear/move/restore_order/trim/split、多字段排序、筛选 OR 组、收藏本地增删、identity 去重、M3U/JSON 导入导出、持久化撤销历史 |
| v0.5.17 | 2026-12-20 | 新增 §17 更新面板进度修复：Gitee HEAD 补 APK 大小、未知总大小进度文案、下载器未知长度单流与通知栏不确定进度 |
| v0.5.16 | 2026-12-20 | v0.5.2 发布同步：产品版本对齐 v0.5.2；§15.5-15.7 DSL 可用性/功能扩展/全链路埋点随版本发布 |
| v0.5.15 | 2026-12-20 | 新增 §15.7 DSL 全链路日志埋点：解析/计划/逐操作/预览/执行/撤销/提示词/页面动作，隐私脱敏与 32 项测试 |
| v0.5.14 | 2026-12-20 | DSL 复查修复：sourceTag 归一、op 大小写、引擎直接调用边界、畸形输入不抛异常；测试 29 项 |
| v0.5.13 | 2026-12-20 | 新增 §15.6 DSL 功能扩展与健壮性：11 种操作、where 筛选器、输入/深度/数量上限与删除撤销 |
| v0.5.12 | 2026-12-20 | 新增 §15.5 AI 指令 DSL 可用性修复：解析兼容、页面引导、自动滚动与示例/错误提示 |
| v0.5.11 | 2026-12-20 | v0.5.1 发布同步：产品版本对齐 v0.5.1；§16 日志审计/隐私/QQ 源修复随版本发布 |
| v0.5.10 | 2026-12-20 | QQ 原生源增加智能框搜索回退（musicu 2001 时）并补 3 项单测 |
| v0.5.9 | 2026-12-20 | 新增 §16 线上日志审计修复：账号脱敏、保留/容量策略、鉴权与 SSH 加固、客户端超时/退避/预热默认源 |
| v0.5.8 | 2026-12-20 | v0.5.0 发布同步：产品版本对齐 v0.5.0；§15 AI 指令 DSL 随版本发布 |
| v0.5.7 | 2026-12-20 | 新增 §15 网页 AI 指令 DSL（F-024）：独立模块、协议 v1、快照 fingerprint、原子批量提交、撤销与测试证据 |
| v0.5.6 | 2026-12-20 | 新增 §14 曲目归一与指纹验证（方案 B）：模块/阈值/解码适配/测试/性能与后置接入约束 |
| v0.5.5 | 2026-12-19 | 对齐原 musicdl 咪咕/5sing 歌词直取与咪咕真实时长回填，修复歌词进度漂移 |
| v0.5.4 | 2026-12-19 | 云渡播放四项修复：相关度排序去重、yunduTrack 直连取链、歌词版本时长匹配、评论原平台映射与酷狗回退 |
| v0.5.3 | 2026-12-19 | 搜索页歌曲结果新增落雪源/云渡源并列双源分段，云渡结果独立并发加载、来源标签与点播；更新搜索与云渡页面口径 |
| v0.5.2 | 2026-12-19 | 云渡音源页对齐落雪源页：健康度仪表、源卡片、总开关、逐源启停/排序/一键检测与治理入口；MusicDlBridge 配置持久化并作用于 B 路取链，C 路源清单服务端托管 |
| v0.5.1 | 2026-12-19 | B 路新增单源 8 秒搜索超时与汽水 H5 详情缓存；C 路新增 SodaDirect、直连源并行搜索、`/resolve_song` 多源顺序回退，线上默认 `KuwoDirect,SodaDirect` |
| v0.5.0 | 2026-12-19 | B 路新增汽水 `SodaSource` 并注册（匿名联想搜索 + H5 整曲详情/取链）；试听片段过滤不冒充整曲；默认引擎达 7 个国内源 |
| v0.4.9 | 2026-12-19 | B 路新增酷我/酷狗/QQ 三个 Dart 原生源并注册；真实网络搜索/取链验证通过 |
| v0.4.8 | 2026-12-19 | musicdl 定名云渡音源；音源入口改为洛林统一总览 + 落雪/云渡二级页与独立治理；歌曲标签改为 lx*/yd* 短码 |
| v0.4.7 | 2026-12-19 | C 路服务端长连接/缓存 + `/resolve_song` 单请求合并路径，Dart remote 接入；真机热路径约 2.5–3.5 秒 |
| v0.4.6 | 2026-12-19 | C 路服务端新增 KuwoDirect 直连适配（搜索约 4 秒、解析约 2 秒），真机 remote 搜索/匹配/解析约 6–8 秒 |
| v0.4.5 | 2026-12-19 | B 路默认启用 native_dart 并加并发去重；C 路默认酷我，真机 remote 完成匹配/取链/播放器 ready |
| v0.4.4 | 2026-12-19 | B 路多源合并改轮询并补单元测试；真机 native fallback 命中网易云 128k |
| v0.4.3 | 2026-12-19 | B 路新增网易云 Dart 原生源（公开搜索 + enhance player url），按实际 br 标注音质 |
| v0.4.2 | 2026-12-19 | 按用户决策删除 A 路本地 Python；TRD-09 收敛为 B 路 Dart + C 路服务端双路 |
| v0.4.1 | 2026-12-19 | 补 TRD-09 实测：Chaquopy PoC 依赖与体积、服务端部署与日志脱敏、5sing Dart 源、真机 native/remote fallback 结果 |
| v0.4.0 | 2026-12-18 | 新增 TRD-09：musicdl ABC 通用引擎协议、默认关闭 fallback、A/B/C 隔离实现与清理边界 |
| v0.0.1 | 2026-12-02 | 建立 |
| v0.2.0 | 2026-12-04 | 按实机验证修订：能力边界、并发抢答、C FFI、7 单元、歌词平台约束、strip 陷阱 |
| v0.3.0 | 2026-12-10 | **对齐 v0.1.0 实现**：SQLite 持久化、四层缓存、纯单源、歌词三级链路与解码、bundle 可复现构建、`XyDiag`、CI 发布工程、三起事故的防复发 |
