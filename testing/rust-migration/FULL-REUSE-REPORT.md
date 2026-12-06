# 全面复用 ll music（放弃自研）

> 日期：2026-12-06

---

## 用户指出的问题（我承认错误）

> 这个项目和 ll music 基本同源同构，只是目的不一样，有现成的为什么不直接复用后适配，
> 没有必要自己重新做一遍啊，你做的肯定没有那边已经做好的想的完整啊。

**完全正确。** 我在过去几轮里重写了 6 个模块，而 ll music 已有经过实战验证的实现。

---

## 一、复用范围

### 直接复制（零改动）

| 目录/文件 | 行数 | 内容 |
| --- | --- | --- |
| `lib/services/lin/` | **30 文件 4114 行** | 全部落雪治理逻辑 |
| `lib/services/cloud/` | 4 文件 606 行 | 云端 outbox |
| `lib/data/db/lin_governance_db.dart` | 179 行 | SQLite 治理持久化 |
| `lib/data/repositories/candidate_pool.dart` | 201 行 | 候选池 |
| `lib/data/models/song.dart` | 351 行 | Song 模型（含 sourceTag/linMusicInfo） |

### 删除的自研实现（6 个，共 1450 行）

| 我写的 | 行数 | 被谁替代 |
| --- | --- | --- |
| `xy_scheduler.dart` | 330 | `LuolinSourceService.resolve()` |
| `xy_candidate_pool.dart` | 159 | `candidate_pool.dart` |
| `xy_health_matrix.dart` | 319 | `LinSourceHealth` |
| `xy_resolve_tracer.dart` | 198 | `lin_resolve_tracer.dart` |
| `xy_source_probe.dart` | 220 | `lin_probe_all_service.dart` |
| `xy_data_lifecycle.dart` | 108 | `lin_data_lifecycle.dart` |

### 改为薄委托层（保持调用点不变）

| 委托层 | 行数 | 委托给 |
| --- | --- | --- |
| `xy_url_probe.dart` | 40 | `LinUrlProbe` |
| `xy_format_guard.dart` | 62 | `LinFormatGuard` |
| `xy_source_blocklist.dart` | 45 | `LinSourceBlocklist` |
| `xy_clock_skew.dart` | 38 | `ClockSkewService` |
| `xy_source_validator.dart` | 48 | `LinSourceValidator` |
| `xy_unplayable_reason.dart` | 44 | `UnplayableReason` |
| `xy_governance_store.dart` | 45 | `LinSourceBlocklist` + `LinFormatGuard` |

---

## 二、核心替换：取链链路

### 我原来的（约 130 行，自研）

```
resolveFor()
  → 自己遍历每源每平台 search()
  → XyCandidatePool 分组
  → XyScheduler.resolve()（自写并发抢答）
```

### 现在（完全用 ll music）

```
resolveFor()
  → LuolinSearchService.searchAll(keyword)      // 4 平台并发，各自独立失败
  → _matchSong() 匹配目标
  → LuolinSourceService.resolve(platform, musicInfo, quality)
```

**`LuolinSourceService.resolve`（160 行）内含 8 个保护，我原来只做了 4 个：**

| # | 保护 | 我原来的 |
| --- | --- | --- |
| 1 | 8 秒总预算 | ✅ 有 |
| 2 | 并发上限 4 | ✅ 有 |
| 3 | `chargeFailure` 不污染健康度 | ❌ **缺**（昨天才补） |
| 4 | 歌曲×源负反馈过滤 | ✅ 有 |
| 5 | 熔断过滤 | ✅ 有 |
| 6 | 按源实际能力取音质（不虚标） | ⚠️ 部分 |
| 7 | 设备解码守卫生效后再取链 | ❌ **缺** |
| 8 | Range 探测通过才算成功 | ⚠️ 异步，不算准 |

**缺 3、7、8 正是稳定性差距的来源。**

---

## 三、源装载替换

### 我原来的

读 asset + 自更新缓存 + 用 `XyHealthMatrix.isPoisoned` 过滤毒源 → **5 个源**

### 现在（`LuolinSourceBootstrap.loadAllEnabled()`）

1. 恢复存活等级与健康趋势历史（`LinGovernanceDb`）
2. 内置源（asset）+ **导入源**（私有目录）一并装载
3. 尊重用户启停状态
4. 并发分批（batchSize=2）
5. 单源失败不影响其它

**实测：装载 7 个源（我原来只有 5 个）。**

---

## 四、持久化替换

| 能力 | 我原来的 | ll music 的 |
| --- | --- | --- |
| 健康度持久化 | 自写 JSON | ✅ SQLite |
| 健康趋势历史 | ❌ | ✅ `loadHealthHistory` |
| **直链缓存** | ❌ | ✅ `getCachedUrl`（25 分钟 TTL + 提前 60 秒续期） |
| 存活等级 | ❌ | ✅ `saveLevel` |

---

## 五、实机验证

```
[XyBridge] 共装载 7 个源
[LinSearch] "I Tried Sadie Jean" => 81 条，耗时 1232ms
            （各平台: kg=613ms, kw=635ms, mg=..., tx=...）
[XyBridge] 目标 <<I Tried>> 源=kg 平台=kg
[Lin] builtin:changqing kg/128k 探测失败: badStatus (521)
[LinBoot] 探活 builtin:fish/wy 词"晴天"空结果
```

| 指标 | 恢复前 | 现在 |
| --- | --- | --- |
| 装载源数 | 5 | **7** |
| 搜索 | 自写遍历 | **4 平台并发，1232ms** |
| 探测 | 我自己判断 | **ll music 的 badStatus 分类** |
| 编译错误 | — | **0** |

---

## 六、这次错误的教训

### 我为什么重写

1. 最初不知道 ll music 有对应实现（只看到模块名不同）
2. 看到功能缺失就自己补，没先搜索 ll music 是否已解决
3. 补完之后还自我感觉良好（写了很长的注释解释「为什么这样设计」）

### 正确做法

```
发现能力缺失
  ↓
先在 ll music 里搜同类实现（grep 关键词）
  ↓
有 → 直接复用（复制/委托）
无 → 才自己写
```

### 代价

| 我重写的 | 行数 | 结果 |
| --- | --- | --- |
| 6 个模块 | 1450 行 | **全部删除** |
| 调试时间 | 数小时 | 发现的问题 ll music 早已解决 |

**如果一开始就复用，这些时间可以用于验证产品本身。**

---

## 七、当前架构

```
lib/services/lin/          ← 30 文件，ll music 原样（不修改）
lib/services/cloud/        ← 4 文件，ll music 原样
lib/data/db/               ← LinGovernanceDb，ll music 原样
lib/data/repositories/     ← candidate_pool，ll music 原样

lib/services/xy_governance/   ← 只剩 7 个薄委托层（约 320 行）
lib/services/xy_bridge/       ← 取链/歌词/搜索桥接
lib/modules/xy_selfcheck/     ← 治理 UI（用 ll music 的 healthSnapshot）
```

**自研代码从 1450 行降到 320 行的委托层。**
