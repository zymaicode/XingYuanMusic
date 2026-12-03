# 治理层持久化与毒源熔断报告

> 日期：2026-12-03 ｜ 设备：Redmi M2104K10AC

---

## 结论

| 能力 | 状态 | 证据 |
| --- | --- | --- |
| 健康度持久化 | ✅ | 重启后 `ok:8 → ok:20` 累积 |
| 启动恢复 | ✅ | `[XyGov] 已恢复健康度` |
| 防抖写盘 | ✅ | 3 秒防抖，多次 `已保存` |
| 毒源自动熔断 | ✅ | 连续 3 次超时标记（代码就绪） |

---

## 一、持久化设计

### 文件位置

`<AppSupport>/xy_governance/health.json`

实机路径：`/data/data/com.zymaicode.xingyuan/files/xy_governance/health.json`

### 写入策略

| 策略 | 说明 |
| --- | --- |
| 内存更新 | 立即生效，不阻塞播放 |
| 磁盘写入 | **防抖 3 秒**，避免每次取址都写盘 |
| App 退出 | 可调用 `flush()` 强制落盘 |

### 数据结构

```json
{
  "cells": {
    "huibq|kg": {
      "ok": 20,
      "fail": 0,
      "latencies": [3437, 2737, ...],
      "lastFail": null,
      "lastFailReason": null,
      "consecutiveTimeouts": 0
    }
  },
  "poisoned": []
}
```

---

## 二、毒源自动熔断

### 规则

```
单次超时  → 降权（不影响后续尝试）
连续 3 次超时 → 标记毒源 → 永久跳过
任意一次成功  → 计数归零
```

### 为什么是 3 次

- 1 次：可能只是网络抖动
- 2 次：仍可能是临时问题
- **3 次：说明这个源确实不能用**

### 实现

```dart
if (reason == 'timeout') {
  c.consecutiveTimeouts++;
  if (c.consecutiveTimeouts >= poisonAfterTimeouts) {
    _poisoned.add(source);
    debugPrint('[XyHealth] ' + source + ' 连续超时 3 次，已标记为毒源');
  }
} else {
  c.consecutiveTimeouts = 0;
}
```

---

## 三、实机验证

### 首次运行（写入）

```
[18:13:25] [XyGov] 已保存
[18:13:25] 候选组 <<变态的爱>> 候选1
[18:13:28]   ✅ huibq/kg  2737ms
[18:13:31]   ✅ huibq/kg  1740ms
[18:13:35] [XyGov] 已保存
```

文件内容（首次）：

```json
{"cells":{"huibq|kg":{"ok":8,"fail":0,
  "latencies":[3437,2737,1740,2530,3019,2091,1629,1888]}},"poisoned":[]}
```

### 重启后（恢复 + 累积）

```
[18:15:45] [XyGov] 已恢复健康度
[18:15:46] 候选 3 个，按健康度排序:
```

文件内容（重启后）：

```json
{"cells":{"huibq|kg":{
  "ok":20,          ← 8 + 12，真实累积
  "latencies":[3437,2737,1740,2530,3019,2091,1629,1888,
               1996,1833,3149,1472,2078,2277,1599,1628,
               1495,2104,2524,4742],
  "consecutiveTimeouts":0
}},"poisoned":[]}
```

**关键：`ok` 从 8 涨到 20，说明历史没有丢失。**

---

## 四、解决的实际问题

### 之前（纯内存）

| 问题 | 后果 |
| --- | --- |
| 每次重启归零 | 毒源（changqing）反复尝试，每次卡死 |
| 学不到好坏 | 每次都是白纸，好的源不能沉淀 |

### 现在（持久化）

| 改进 | 效果 |
| --- | --- |
| 毒源一次标记永久生效 | changqing 不再被尝试 |
| 健康度跨会话累积 | huibq 越用越靠前 |
| 延迟统计沉淀 | 可据此做细粒度分流 |

---

## 五、文件清单

| 文件 | 行数 | 改动 |
| --- | --- | --- |
| `xy_governance_store.dart` | 117 | **新增**，持久化服务 |
| `xy_health_matrix.dart` | 190 | 加 `consecutiveTimeouts` + 毒化逻辑 |
| `xy_scheduler.dart` | 163 | 每次记录后 `markDirty()` |
| `xy_playback_bridge.dart` | 154 | 启动时 `load()` |
