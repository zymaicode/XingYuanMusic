# 格式守卫 + 歌曲源负反馈报告（A + B）

> 日期：2026-12-04

---

## A：设备解码能力守卫

### 解决的问题

取链只按「源声明的音质」选档，不看「这台设备能不能解」。

后果链：

```
设备不支持 flac24bit
  → 取到 24bit URL
  → 解码失败
  → 记为该源失败
  → 连续 3 次熔断一个本来好用的源
  → 之后所有歌都少一个源
```

ll music 注释：**「这类误判 analyze/单测都发现不了，只有真机撞上特定格式才暴露。」**

### 一个有利发现

md3Music **已经有** `audio_decoder_capabilities.dart`（707 行，与 ll music 同源），
含完整三态模型（supported/unsupported/unknown）+ 本地缓存 + 设备指纹。

**不需要重造轮子，直接对接。**

### 实现：`xy_format_guard.dart`（139 行）

```dart
bool? canDecode(String quality) {
  final fmt = requiredFormat(quality);
  if (fmt == null) return true;              // 压缩格式全设备支持
  final snap = _snapshot;
  if (snap == null) return null;             // 无快照 → 未知
  final cap = snap.byFormat[fmt];
  if (cap == null) return null;              // 表里没这个格式 → 未知
  // 三态：supported / unsupported / unknown
}
```

### 关键策略：fail-open

| 情况 | 判定 |
| --- | --- |
| 探测快照缺失 | **放行**（视为可解码） |
| 格式不在表里 | **放行** |
| 位深未知 | **放行** |
| 明确 unsupported | 跳过 |

**为什么**：一次探测失败不该导致完全没歌可播。

### 实机验证

```
[XyFormat] 无解码能力快照（按 fail-open 全部放行）
  OK fish/kw  4770ms      ← 播放正常，未被误伤
```

当前设备无解码快照（快照需要设备探测流程生成），守卫按设计 fail-open。

---

## B：歌曲×源负反馈

### 解决的问题

健康度是**按源聚合**的，感知不到「这首歌在这个源上每次都失败」。

```
某首冷门歌在某源无版权
  → 每次播放都先试它（健康度看起来没问题）
  → 每次白等 12~25 秒
  → 用户觉得「这首歌唱不出来」
```

### 与健康度的区别

| 维度 | 回答什么 |
| --- | --- |
| 健康度 | 这个源**整体**行不行 |
| 本表 | 这首歌在**这个源**行不行 |

二者互不覆盖：某源整体健康度很好，仍可能对个别冷门曲目无解。

### 实现：`xy_source_blocklist.dart`（244 行）

| 参数 | 值 | 理由 |
| --- | --- | --- |
| 阈值 | 3 次失败 | 与健康度熔断一致 |
| 屏蔽期 | 7 天 | 版权问题通常不会短期变化 |
| 上限 | 500 条 | LRU 淘汰 |
| 成功即清 | ✅ | 源恢复后不该永久背锅 |

### 接入点

```dart
// 1. 查询被屏蔽的源
final blockedSources = await XySourceBlocklist.instance.blockedSources(songId);

// 2. 过滤候选
if (blockedSources.contains(cand.source)) {
  log('  跳过（本曲在此源失败过）: ' + cand.source);
  continue;
}

// 3. 成功时清除
await XySourceBlocklist.instance.recordSuccess(songId, cand.source);
```

### 数据流

```
player_provider._resolveUrlByXy(song)
  → resolveFor(songId: song.id)
    → XyScheduler.resolve(songId: ...)
      → 查黑名单，过滤候选
      → 成功后清除该组合
```

---

## 两项的共同设计原则

**都不阻塞用户，都 fail-open。**

| 项 | 失败时的行为 |
| --- | --- |
| 格式守卫 | 无快照 → 全部放行（不误伤） |
| 负反馈 | 无记录 → 不屏蔽（不误伤） |

这与 URL 探测的三态设计一致：

| 探测结果 | 处理 |
| --- | --- |
| `true` | 确认可用 |
| `false` | 确认不可用 |
| `null` | **按可用处理**（不误伤） |

**核心原则：宁可漏判，不可误判。**

误判的代价（熔断好源、屏蔽正常组合）远大于漏判（多试一个死链）。

---

## 能力对标更新

| ll music 模块 | 我们的对应 | 状态 |
| --- | --- | --- |
| `lin_url_probe` | `xy_url_probe.dart` | ✅ M18 |
| `lin_format_guard` | `xy_format_guard.dart` | ✅ **M19** |
| `lin_source_blocklist` | `xy_source_blocklist.dart` | ✅ **M19** |
| `lin_source_validator` | — | ⏳ |
| `lin_alive_state_machine` | 部分由健康度覆盖 | ⏳ |
| 其余 7 个 | — | 低优先级 |
