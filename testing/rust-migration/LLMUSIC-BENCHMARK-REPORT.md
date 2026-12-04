# ll music 对标分析 + 优化报告

> 日期：2026-12-04

---

## 一、ll music 规模（对照）

| 目录 | dart 文件 |
| --- | --- |
| core | 167 |
| modules | 205 |
| widgets | 115 |
| services | 58 |
| providers | 35 |
| data | 22 |
| **合计** | **约 24.7 万行** |

其中 `services/lin/`（落雪相关）有 **25 个模块**。

---

## 二、能力对标

### 我们已有（8 个）

| 能力 | 我们的实现 |
| --- | --- |
| 健康度矩阵 | `xy_health_matrix.dart` |
| 候选池 | `xy_candidate_pool.dart` |
| 调度器（并发抢答） | `xy_scheduler.dart` |
| 持久化 | `xy_governance_store.dart` |
| 平台常量 | `xy_platforms.dart` |
| 源自更新 | `xy_source_updater.dart` |
| 源管理 | `xy_source_manager.dart` |
| Rust 绑定 | `xy_rust_governance.dart` |

### ll music 有但我们缺（12 个）

| 模块 | 行数 | 价值 | 优先级 |
| --- | --- | --- | --- |
| `lin_url_probe` | 72 | **URL 真能播吗** | ★★★ |
| `lin_format_guard` | 86 | 设备能否解码该格式 | ★★★ |
| `lin_source_blocklist` | 193 | 歌曲×源负反馈 | ★★☆ |
| `lin_source_validator` | 196 | 源脚本合法性校验 | ★★☆ |
| `lin_source_audit` | 98 | 源审计 | ★☆☆ |
| `lin_resolve_tracer` | 80 | 取链追踪 | ★☆☆ |
| `lin_debug_overrides` | 108 | 调试注入 | ★☆☆ |
| `lin_playlist_health_scanner` | 100 | 歌单健康巡检 | ★☆☆ |
| `lin_probe_all_service` | 76 | 批量探测 | ★☆☆ |
| `lin_alive_state_machine` | 112 | 存活状态机 | ★★☆ |
| `lin_dispatch_scheduler` | 84 | 分发调度 | ★☆☆ |
| `lin_candidate_discovery` | 73 | 候选发现 | ★☆☆ |

---

## 三、本轮优化：URL 内容级探测（★★★）

### 我们原来的漏洞

```dart
if (ok && url != null && url.isNotEmpty) {
  _health.recordOk(...);   // 只要 URL 非空就记成功
}
```

**问题：源脚本返回 URL ≠ 真能播。**

ll music 的注释记录过这个坑：

> `helloworld 曾拿到 URL 但链接 ServerTimeout，ExoPlayer 卡死，
> 健康度却因 recordOk 虚高到 88%`

后果链：

```
死链 URL → 记成功 → 健康度虚高 → 一直优先试它 → 每次白等 → 用户觉得「卡」
```

### 实现

`xy_url_probe.dart`（108 行），记健康度前发一次 **Range 请求**：

```dart
final res = await http.get(
  Uri.parse(url),
  headers: {'Range': 'bytes=0-1023', 'User-Agent': 'Mozilla/5.0'},
).timeout(Duration(seconds: 5));

// 判定：状态 200/206 + content-type 含 audio/video/octet-stream
```

### 三态语义（关键设计）

| 探测结果 | 含义 | 处理 |
| --- | --- | --- |
| `true` | 确认可用 | 记成功 |
| `false` | 确认不可用 | 记失败（`reason: 'url_dead'`） |
| `null` | 无法判定（超时/异常） | **按原逻辑记成功**（不误伤慢源） |

**为什么 `null` 不记失败**：探测超时可能只是网络波动，
不该因此惩罚一个本来可用但响应慢的源。

### 实机验证

```
[XyProbe] OK 206 audio/mpeg
  OK fish/kw  3034ms
```

探测确实执行了，并确认了 `206 Partial Content` + `audio/mpeg`。

---

## 四、发现一个新的成本问题

### 数据对比

| 阶段 | 耗时 |
| --- | --- |
| 探测前（M16） | `OK fish/kw 529ms` |
| **探测后（M18）** | **`OK fish/kw 3034ms`** |

**探测增加约 2.5 秒。**

### 为什么会这么慢

探测是**串行**的 —— 每个候选成功取址后都要探测一次。

而并发抢答已经并发了取址，但探测夹在中间、逐个 await。

### 权衡

| 方案 | 优点 | 缺点 |
| --- | --- | --- |
| 不做探测 | 快 | 死链被记成功，健康度失真 |
| **每次都探测（当前）** | 准确 | 慢 2.5s |
| 只探测可疑 URL | 平衡 | 需要判断「可疑」 |
| 异步探测（不阻塞播放） | 快 + 准 | 需要延迟修正健康度 |

### 已实施：改为异步探测

```
取址成功 → 立即返回给播放器（用户零等待）
         ↓ 后台（unawaited）
         探测 → 若失败则修正健康度（下次不被优先选中）
```

**实测对比**：

| 版本 | 用户等待 | 探测时机 |
| --- | --- | --- |
| 无探测（M16） | 529ms | 无 |
| 同步探测 | **3034ms** | 阻塞用户 |
| **异步探测（现在）** | **609ms** | 后台 |

```
OK fish/kw  609ms              ← 用户等待
[XyProbe] OK 206 audio/mpeg    ← 后台探测，不阻塞
```

**代价**：死链要等一次播放失败才会被降权（延迟一个周期）。
**收益**：用户感知零成本，健康度最终依然准确。

---

## 五、尚未实施的高价值项

### 1. 设备解码能力守卫（★★★）

`lin_format_guard.dart` 解决的问题：

```
设备不支持 flac24bit → 取到 24bit → 解码失败
→ 记为该源失败 → 连续 3 次熔断一个本来好用的源
→ 之后所有歌都少一个源
```

**这类误判单测发现不了，只有真机撞上特定格式才暴露。**

策略是 fail-open：探测快照缺失/格式不在表里/位深未知 → 一律视为可解码。

### 2. 歌曲×源负反馈（★★☆）

`lin_source_blocklist.dart` 解决的问题：

健康度是**按源聚合**的，感知不到「这首歌在这个源上每次都失败」。

典型场景：某首冷门歌在某源无版权 → 每次播放都先试它 → 每次白等。

按 `(songId, scriptId)` 记失败次数，达阈值后 7 天内优先排除；成功一次即清除。
