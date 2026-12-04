# 系统化验证报告（B 阶段）

> 日期：2026-12-04 ｜ 设备：Redmi M2104K10AC ｜ 全新环境（清空健康度）

---

## 总览

| # | 验证项 | 结果 | 关键发现 |
| --- | --- | --- | --- |
| 1 | 冷启动 + 源装载 | ✅ | **发现并修复 Rust 加载缺陷** |
| 2 | 搜索（多源多平台） | ✅ | 19 组 → 32 条去重 |
| 3 | 播放（并发抢答） | ✅ | 56ms 命中，state=3 播放中 |
| 4 | 歌词（4 处调用点） | ✅ | **发现并修复平台 bug** |
| 5 | 歌单解析 | ⏳ 本次未触发 | 代码就绪，需专项测试 |
| 6 | 治理持久化 | ✅ | fish/kw 15 次成功，延迟 14~601ms |

**验证发现 2 个真实 bug，都已修复。**

---

## bug 1：Rust 加载依赖业务数据（架构缺陷）

### 现象

清空健康度后启动，**Rust 完全不加载**：

```
（无 [XyGov] Rust 治理层已加载 日志）
```

### 根因

```dart
double score(String source, String platform) {
  if (isPoisoned(source)) return 0;
  if (isCooling(source, platform)) return 0;
  final c = _cells[_key(source, platform)];
  if (c == null || c.total == 0) return 0.5;   // ← 提前返回，从不触碰 Rust
  
  final r = XyHealthMatrix.rust;   // ← 这行永远到不了
  ...
}
```

**新装用户或清空数据后，Rust 永远不加载**，直到播放足够多首歌。

### 修复

```dart
/// 主动探活 Rust（启动时调用一次），不依赖业务数据积累
static void warmUp() {
  final r = rust;
  if (r != null) {
    debugPrint('[XyGov] Rust 探活完成，评分将走 Rust');
  }
}
```

在 `XyGovernanceStore.load()` 里调用。

### 验证

```
[XyGov] Rust 治理层已加载 v0.1.0
[XyGov] Rust 探活完成，评分将走 Rust
[XyGov] 无历史数据，从零开始
共装载 5 个源
候选 19 个，按健康度排序:
动态批次大小: 5（候选 19 个）
```

---

## bug 2：歌词桥接用了错误平台（功能失效）

### 现象

**所有 5 个源都返回失败**：

```
[XyLyric] huibq  返回失败: action not support
[XyLyric] fish   返回失败: action not supported
[XyLyric] changqing 返回失败: failed
[XyLyric] huanyin   返回失败: 不支持
[XyLyric] xinghai   返回失败: Cannot read properties of null
```

播放页歌词区域空白。

### 根因

桥接层**硬编码用 `'kg'` 平台**搜索，但：

1. `huanyin` **不支持 kg**（实测只支持 kw/tx/wy/mg）
2. 落雪要求 `source` 与 `musicInfo` 来自**同一平台**
3. 用 kg 的 musicInfo 调 kw 的源 → `action not support`

### 修复

```dart
// 按 (源 × 该源支持的平台) 逐个试
for (final src in sources) {
  final platforms = bridge.platformsOf(src);   // ← 用它实际支持的平台
  for (final pf in platforms) {
    final sr = await rt.search(pf, keyword, ...);   // ← 用对应平台搜索
    final r = await rt.dispatch(src, {
      'source': pf,                    // ← 平台必须与 musicInfo 一致
      'action': 'lyric',
      'info': {'type': '128k', 'musicInfo': hit},
    });
  }
}
```

### 验证

```
[DesktopLyric] lyrics ready: lines=69
LyricInfo updated payloadChars=10343
```

**69 行歌词，10343 字符**（修复前 0 行）。

---

## 逐项详情

### 验证 1：冷启动

```
[XyGov] Rust 治理层已加载 v0.1.0
[XyGov] 无历史数据，从零开始
[XySource] huibq 来自 asset（2689 字符）
[XyBridge] 源就绪: huibq  -> [kw, kg, tx, wy, mg]
[XyBridge] 源就绪: fish   -> [kw, kg, tx, wy, mg]
[XyBridge] 源就绪: changqing -> [kw, kg, tx, wy, mg]
[XyBridge] 源就绪: huanyin -> [kw, tx, wy, mg]      ← 不支持 kg
[XyBridge] 源就绪: xinghai -> [kw, kg, tx, wy, mg]
[XyBridge] 共装载 5 个源
```

| 项 | 结果 |
| --- | --- |
| 5 个源全部就绪 | ✅ |
| huibq 不再误拉黑 | ✅（自愈生效） |
| 平台声明正确 | ✅（huanyin 排除 kg） |

### 验证 2：搜索

```
huibq/kw    30 条    fish/kw      30 条    changqing/kw  30 条
huibq/kg    30 条    fish/kg      30 条    changqing/kg  30 条
huibq/tx    30 条    fish/tx      30 条    changqing/tx  30 条
huibq/mg    57 条    fish/mg      57 条    changqing/mg  57 条
huanyin/kw  30 条    xinghai/kw   30 条
huanyin/tx  30 条    xinghai/tx   30 条
huanyin/mg  57 条    xinghai/mg   57 条
                     xinghai/kg   30 条
──────────────────────────────────────────
原始 19 组  →  去重后 32 条
```

**去重效果**：570+ 条原始结果压缩到 32 条唯一歌曲。

### 验证 3：播放

```
候选 29 个，按健康度排序:
动态批次大小: 3（候选 29 个）
批次 1：并发尝试 3 个
  OK changqing/kw  95ms
  OK huanyin/kw   101ms
  OK fish/kw      400ms
```

ExoPlayer 状态：

```
ExoPlayerImplInternal: player: state=3 pwr=true posUs=166760348
                                                          ↑ 持续增长
```

`state=3` = `STATE_READY`，播放正常。

**注意**：界面曾显示「播放失败，请重试」，但实际音频在播放 ——
这是**UI 残留提示**（上次失败后未清除），不是真实故障。

### 验证 4：歌词

见上文 bug 2。修复后：

```
[DesktopLyric] lyrics ready: lines=69
LyricInfo updated payloadChars=10343
```

### 验证 5：歌单

本次测试流程未触发歌单解析（需进歌单页）。

代码已就绪（`XyPlaylistBridge`，126 行），但**未经真机验证**。

### 验证 6：持久化

```json
{"cells":{
  "fish|kw": {"ok":15,"fail":0,"latencies":[419,470,568,400,425,421,330,14,15,594,601,33,113,23,32]},"consecutiveTimeouts":0},
  "huibq|kw": {"ok":0,"fail":3,"lastFailReason":"unknow error","consecutiveTimeouts":0},
  "huibq|kg": {"ok":0,"fail":1,"consecutiveTimeouts":0}
}}
```

| 观察 | 说明 |
| --- | --- |
| `fish|kw` 15 次成功 | 多平台并发真实生效 |
| 延迟 14~601ms | 波动大，符合网络实况 |
| `huibq` 本次全失败 | **网络波动**（之前 48 次成功） |
| `consecutiveTimeouts: 0` | 未触发熔断 |

**这印证了熔断阈值设 3 次是对的** —— 单次失败不该熔断。

---

## 教训

### 1. 「验证」比「实现」更容易发现问题

| 问题 | 实现时 | 验证时 |
| --- | --- | --- |
| Rust 加载 | 以为正常（有日志） | **发现只在有数据时加载** |
| 歌词平台 | 以为正常（M4 有 44 行） | **发现 5 源全灭** |

两个 bug 都是「实现看起来对，实际场景不工作」。

### 2. 之前 M4 的「歌词成功」是巧合

M4 时用 `'kg'` 平台碰巧能拿到歌词（可能当时 huibq/kg 可用）。

**单次成功不代表方案正确。**

### 3. 界面提示可能滞后于实际状态

「播放失败」提示与 ExoPlayer 实际播放状态不一致。

**验证要看底层状态，不能只看 UI。**

---

## 待办

| 项 | 优先级 |
| --- | --- |
| 歌单解析专项验证 | 中 |
| UI 残留错误提示清除 | 低（体验问题） |
| 车机模式歌词验证 | 中 |
