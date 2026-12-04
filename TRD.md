# TRD — XY Music 技术需求文档

> 版本 v0.2.0 ｜ 更新 2026-12-04
> 只写「怎么实现」。每条能回溯到 PRD 的 FR/NFR 编号。
> **本版按实机验证结果修订**，与 v0.0.1 的差异见 §10。

---

## 1. 总体架构

```
┌──────────────────────────────────────────────────────┐
│ 外壳层（UI 零改动）                                    │
│  md3Music (Flutter)                                   │
├──────────────────────────────────────────────────────┤
│ 桥接层（我们写的，Dart）                                │
│  XySearchBridge    搜索                                │
│  XyPlaybackBridge  取址                                │
│  XyLyricBridge     歌词                                │
│  XyPlaylistBridge  歌单（未接入，能力不兼容）            │
├──────────────────────────────────────────────────────┤
│ 治理层（我们写的，Dart + Rust 双跑）                    │
│  健康度矩阵 / 候选池 / 调度器 / 平台工具                │
│  ↓ dart:ffi                                          │
│  libxy_governance.so（Rust，7 单元，47 测试）          │
├──────────────────────────────────────────────────────┤
│ 内核层（零改动）                                       │
│  落雪 musicSdk bundle + user_api 脚本沙箱（WebView）    │
├──────────────────────────────────────────────────────┤
│ 业务数据层（保留酷狗）                                  │
│  KugouProvider + kugou_api/ + kugou_api_server(Rust)  │
└──────────────────────────────────────────────────────┘
```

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

**这决定了能力边界**：

| 能力 | 落雪 | 说明 |
| --- | --- | --- |
| 搜索 | ✅ | 脚本自身的 `search` |
| 取播放地址 | ✅ | `action: 'musicUrl'` |
| 歌词 | ✅ | `action: 'lyric'` |
| 封面 | ✅ | `action: 'pic'` |
| 解析歌单 | ⚠️ | bundle `getPlaylist`，但 ID 体系不通用 |
| **榜单** | ❌ | **bundle 未暴露 `getLeaderboard`** |
| **推荐/发现页** | ❌ | 无接口 |
| **热搜/搜索建议** | ❌ | 无接口 |
| **歌手/专辑详情** | ❌ | 无接口 |

**含义**：榜单、推荐、歌单等属于**平台业务数据**，必须保留酷狗。

### 2.2 六源的平台支持差异（实测）

每个源 `init` 返回的 `sources` 字段声明它支持的平台：

| 源 | 实测支持的平台 | 备注 |
| --- | --- | --- |
| huibq | kw, kg, tx, wy, mg | 5 平台 |
| fish | kw, kg, tx, wy, mg | 5 平台 |
| changqing | kw, kg, tx, wy, mg | 5 平台 |
| huanyin | kw, tx, wy, mg | **不支持 kg** |
| xinghai | kw, kg, tx, wy, mg | 5 平台 |
| sixyin | — | **主动拒绝 WebView 环境**（源作者保护） |
| flower | — | init 永久挂起（已加 10s 超时） |

**关键**：必须按 `(源 × 它支持的平台)` 组合调用，不能假设所有源都支持所有平台。

### 2.3 Android 承载（已验证）

| 问题 | 解法 | 验证 |
| --- | --- | --- |
| WebView 无 Buffer | Uint8Array + 自实现 base64 | ✅ |
| WebView 无 zlib | 纯 JS inflate | ✅ |
| WebView 无 crypto | Dart 桥（md5/aes/rsa） | ✅ |
| 老 WebView 缺 API | AbortSignal 垫片 | ✅ |
| CORS 限制 | 经 Dart 桥出网（`window.fetch` 被覆写） | ✅ |

运行时：`assets/lin/runtime.html` + `lin-runtime.js`(402) + `musicsdk.bundle.js`(8362)

---

## 3. 桥接层设计（TRD-02）

### 3.1 XySearchBridge（FR-01）

```
关键词 → 遍历每个源的每个支持平台 → rt.search(platform, keyword)
      → 字段映射到 KugouSongDetail
      → 去重（歌名归一化 + 歌手交集 + 时长±2s）
      → 返回干净列表
```

**实测**：19 组结果 → 去重后 32 条。

### 3.2 XyPlaybackBridge（FR-02）

```
歌名+歌手 → 多源多平台搜索 → 候选池分组
         → 选目标组 → 逐级降级(flac24bit→flac→320k→128k)
         → XyScheduler.resolve() 并发抢答
```

**音质降级链**（R-3 不虚标）：

```dart
static List<String> qualityFallback(String requested) {
  const chain = ['flac24bit', 'flac', '320k', '128k'];
  final idx = chain.indexOf(requested);
  if (idx < 0) return const ['128k'];
  return chain.sublist(idx);
}
```

### 3.3 XyLyricBridge（FR-03）

```dart
// [关键] 必须按 (源 × 平台) 逐个试
for (final src in sources) {
  for (final pf in bridge.platformsOf(src)) {
    final sr = await rt.search(pf, keyword, ...);   // 用对应平台搜索
    final r = await rt.dispatch(src, {
      'source': pf,                    // 必须与 musicInfo 同一平台
      'action': 'lyric',
      'info': {'type': '128k', 'musicInfo': hit},
    });
  }
}
```

**踩坑记录**：硬编码 `'kg'` 会导致全部源返回 `action not support`。
（M12 验证发现，已修复；修复前 0 行歌词，修复后 69 行 10343 字符）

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

**为什么必须二维**：实测 `changqing/kw` 只要 78ms，但 `changqing/kg` 会卡死 98 秒。
按源整体判定会把可用的组合也废掉。

### 4.2 熔断（参考 ll music）

```
连续 3 次超时 → 冷却 10 分钟（openUntil = now + 10min）
任意一次成功 → 立即解除冷却
```

**为什么用冷却而非永久毒化**：源可能恢复。永久标记让用户永远少一个源。

**自愈机制**：启动时校验 —— 有成功记录却仍被标记毒源的，自动解除。
（M8 发现 huibq 48 次成功却被误拉黑，由此加入）

### 4.3 持久化

```
位置：<AppSupport>/xy_governance/health.json
写入：内存立即生效，磁盘防抖 3 秒
恢复：XyPlaybackBridge.ensureReady() 首次调用时 load()
```

**实测**：重启后 `ok: 8 → 20` 累积，历史不丢。

### 4.4 并发抢答（参考 ll music T-022）

```
按健康度排序 → 过滤毒源/冷却 → 动态分批
→ 批内并发（Completer + 首个成功者胜出）
→ 批间串行（健康度高的先有机会）
→ 失败则下一批
```

**动态批大小**：

| 候选数 | 批大小 | 理由 |
| --- | --- | --- |
| ≤ 2 | 全部 | 无意义分批 |
| ≤ 8 | 全部 | 不值得分批 |
| > 8，强源(≥0.8) | 3 | 快速试强源 |
| > 8，中等(0.5~0.8) | 5 | 平衡 |
| > 8，全弱(<0.5) | 8 | 多试几个 |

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

---

## 5. Rust 治理层（TRD-04）

### 5.1 迁移范围

| 迁 | 不迁 |
| --- | --- |
| 治理层纯计算（7 单元） | md3Music UI（零改动） |
| | 落雪 JS 内核（需跟上游更新） |

### 5.2 桥接方案：**C FFI（不是 flutter_rust_bridge）**

参照 md3Music 已有的 `kugou_server`（libkugou_server.so + dart:ffi）。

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

**结论**：Cargo.toml 必须 `strip = false`，编译后手动 `llvm-strip --strip-debug`。

### 5.5 等价标准

**逐字节一致**（ADR-003），不放宽浮点容差。

**关键设计**：时间戳由 Dart 侧传入，Rust 不调系统时钟。
否则两个进程时间点不同，永远无法一致。

**实测**：32 项逐字节对照全一致（含浮点 `0.6400000000`）。

### 5.6 kill switch

```powershell
flutter build apk --dart-define=XY_RUST_GOV=false   # 强制 Dart
flutter build apk                                    # 默认 Rust
```

库加载失败时 `load()` 返回 null，自动回退 Dart 实现。

**注意**：Rust 必须在启动时 `warmUp()` 探活，不能只在 `score()` 里惰性加载。
（M12 发现：无数据时 `score()` 提前返回，Rust 永远不加载）

---

## 6. 外壳适配（TRD-05）

### 6.1 保留 vs 新增

| 项 | 动作 |
| --- | --- |
| md3Music UI（197 文件） | **零改动** |
| KugouProvider | **保留**（业务数据仍用） |
| kugou_api/（14 文件） | **保留** |
| kugou_api_server（Rust 116 文件） | **保留** |
| 新增 Xy*Bridge（4 个） | 搜索/取址/歌词/歌单 |
| 新增 Xy*Governance（5 个） | 健康度/候选池/调度/持久化/平台 |

### 6.2 改动点清单

| 文件 | 改动 |
| --- | --- |
| `kugou_provider.dart` | `search()` 歌曲分支改用 `XySearchBridge` |
| `player_provider.dart` | 11 处取址改用 `_resolveUrlByXy()`；歌词改用 `XyLyricBridge` |
| `full_player.dart` | 歌词改用 `XyLyricBridge` |
| `full_player_am.dart` | 同上 |
| `car_mode_lyric_bar.dart` | 同上 |
| `app.dart` | 注册 4 个自检路由 |
| `settings_page.dart` | 加「音源治理」入口 |

### 6.3 数据模型对齐

| md3Music | 落雪 | 状态 |
| --- | --- | --- |
| hash | `hash` / `FileHash` | ✅ |
| songName | `name` / `OriSongName` | ✅ |
| artistName | `singer` / `Singers` | ✅ |
| albumName | `albumName` / `AlbumName` | ✅ |
| albumId | `albumId` / `AlbumID` | ✅ |
| duration（毫秒） | `_interval`（秒）×1000 | ⚠️ 需换算 |
| hash320 | `types[].hash`（320k） | ✅ |
| sqHash | `types[].hash`（flac） | ✅ |

---

## 7. 置空机制（TRD-06，对应 FR-07）

```dart
// 登录相关
bool get isLoggedIn => false;
// 3 处登录检查改为 if (false)，onLoginRequired 调用注释

// 登录弹窗
void _showLoginRequiredDialog() {
  return;   // 直接返回，不弹
}
```

**关键**：所有 `isLoggedIn` 分支在未登录时必须功能完整。

---

## 8. 技术风险

| # | 风险 | 对策 | 现状 |
| --- | --- | --- | --- |
| R-1 | 社区脚本质量参差 | 健康度 + 冷却熔断 | ✅ 已实现 |
| R-2 | 脚本上游失效 | 自更新 + asset 兜底 | ✅ 已实现 |
| R-3 | 音质虚标 | 降级链如实返回 | ✅ 已实现 |
| R-4 | 六源字段差异 | 落雪 core 已统一，桥接层只做实体转换 | ✅ |
| R-5 | UI 改动风险 | 铁律：UI 零改动 | ✅ 遵守 |
| R-6 | Rust 符号被 strip 剥离 | `--strip-debug` 而非 `--strip-unneeded` | ✅ 已解决 |
| R-7 | Rust 加载依赖数据 | `warmUp()` 主动探活 | ✅ 已解决 |
| R-8 | 歌词平台错配 | 按 (源×平台) 逐个试 | ✅ 已解决 |

---

## 9. 技术需求追溯

| TRD | 对应 PRD | 状态 |
| --- | --- | --- |
| TRD-01 内核接入 | FR-01/02/03 | ✅ |
| TRD-02 桥接层 | FR-01/02/03 | ✅ |
| TRD-03 治理层 | FR-01/02, NFR-01/06/07 | ✅ |
| TRD-04 Rust 治理 | （技术债） | ✅ |
| TRD-05 外壳适配 | 全部 FR | ✅ |
| TRD-06 置空机制 | FR-07 | ✅ |

---

## 10. 与 v0.0.1 的差异

| 项 | v0.0.1 | v0.2.0（实测） |
| --- | --- | --- |
| 源能力矩阵 | 「kg/tx/kw/wy/mg/bd 六源都支持榜单/歌单」 | **落雪脚本只有 3 个 action，榜单无接口** |
| 调度 | 「依次尝试」 | **并发抢答 + 动态批** |
| 熔断 | 「连续 N 次失败 → 冷却 M 分钟」 | **3 次 / 10 分钟 + 自愈** |
| Rust 桥接 | flutter_rust_bridge v2 | **C FFI（dart:ffi）** |
| Rust 单元 | 「参照 ll music 的 6 个」 | **已实现 7 个，47 测试，32 项逐字节一致** |
| 歌词 | 「落雪 getLyric」 | **必须按 (源×平台) 逐个试，否则全失败** |
| 数据模型 | 「落雪 kg 字段天然对齐」 | **duration 需秒→毫秒换算** |

---

## 变更记录

| 版本 | 日期 | 变更 |
| --- | --- | --- |
| v0.0.1 | 2026-12-02 | 建立 |
| v0.2.0 | 2026-12-04 | **按实机验证修订**：能力边界、并发抢答、C FFI、7 单元、歌词平台约束、strip 陷阱 |
