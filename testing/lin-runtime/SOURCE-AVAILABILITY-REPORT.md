# 源可用性分析报告（C 阶段）

> 日期：2026-12-04

---

## 一、各源真实状态（实机数据）

| 源 | 大小 | 状态 | 原因 |
| --- | --- | --- | --- |
| **fish** | 624 KB | ✅ 可用 | 5 平台全支持 |
| **changqing** | 27 KB | ✅ 可用 | 5 平台全支持 |
| **huanyin** | 7 KB | ✅ 可用 | **不支持 kg**，支持 kw/tx/wy/mg |
| **xinghai** | 24 KB | ✅ 可用 | 5 平台全支持 |
| **sixyin** | 325 KB | ❌ 主动拒绝 | 见下 |
| **flower** | 9.8 KB | ❌ init 挂起 | 见下 |
| **huibq** | 2.7 KB | ⚠️ 被误拉黑 | 见下 |

---

## 二、失败原因逐个分析

### sixyin：主动拒绝 WebView 环境

```
[LinScript] [script] name sixyin, desc undefined, version 1
[LinScript] [load-failed] sixyin :: 脚本错误，加载音源信息失败，
                              请前往 http://www.sixyin.com 下载最新版本！
```

**这不是技术故障，是源作者的反滥用保护。**

sixyin 检测运行环境，不是官方客户端就拒绝加载。这是源作者的明确意愿，
**应该尊重，不绕过**。该源在我们的场景下不可用。

### flower：init 永久挂起

```
[XySource] flower 来自 asset（10051 字符）
（之后 30 秒无任何日志，直到超时）
```

脚本加载成功，但 `init` 不返回。可能内部有同步阻塞逻辑或等待某个外部条件。

已加 10 秒超时保护，不会拖累启动，但该源实际不可用。

### huibq：**被旧逻辑误拉黑**（关键发现）

```json
{"poisoned": ["huibq"],
 "cells": {"huibq|kg": {"ok": 48, "fail": 3, "consecutiveTimeouts": 3}}}
```

**48 次成功、仅 3 次失败，却被永久标记毒源。**

#### 根因

第一版熔断逻辑（M5）是**永久毒化**：

```dart
if (c.consecutiveTimeouts >= 3) {
  _poisoned.add(source);   // ← 永久，写入 health.json
}
```

M6 参考 ll music 改成**冷却熔断**后，新代码不再写 `poisoned`，
但**旧的 poisoned 记录还在文件里**，每次启动都恢复，huibq 永远被跳过。

#### 修复

1. 一次性清理：删除 health.json 里的 `poisoned` 数组
2. 永久修复：启动时校验 —— 毒源如果近期有成功记录，自动解除

---

## 三、实际可用能力

### 4 个源 × 5 个平台 = 20 个组合

| 源 | kg | kw | tx | wy | mg |
| --- | --- | --- | --- | --- | --- |
| fish | ✅ | ✅ | ✅ | ✅ | ✅ |
| changqing | ✅ | ✅ | ✅ | ✅ | ✅ |
| huanyin | ❌ | ✅ | ✅ | ✅ | ✅ |
| xinghai | ✅ | ✅ | ✅ | ✅ | ✅ |
| ~~huibq~~ | ⚠️ | ⚠️ | ⚠️ | ⚠️ | ⚠️ |

**修好 huibq 后可达 5 源 × 5 平台。**

### 实测延迟（并发抢答后）

| 源/平台 | 延迟 |
| --- | --- |
| **changqing/kw** | **78ms** |
| fish/mg | 285ms |
| fish/kw | 726ms |
| fish/tx | 1214ms |
| huibq/kg | 1290ms |

---

## 四、结论

| 项 | 结论 |
| --- | --- |
| sixyin | **不可修** —— 源作者主动拒绝，应尊重 |
| flower | 可加超时绕过，但该源本身可能有问题 |
| huibq | **必修** —— 误拉黑，修好后是最好的源（48 次成功） |
