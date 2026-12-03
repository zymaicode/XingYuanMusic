# 多源对比测试报告（C 阶段）

> 日期：2026-12-03 ｜ 设备：Redmi M2104K10AC (Android 13, arm64-v8a)
> 测试参数：关键词「晴天 周杰伦」，平台 kg/kw/tx/wy/mg，音质 320k

---

## 一、已测数据（6/7 源完成）

| 源 | 大小 | 加载 | init | 平台 | 取址成功 | 健康度 | 搜索耗时 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **huibq** | 2.7 KB | ✅ | ✅ | 5/5 | **5/5** | **100%** | 298ms |
| **fish** | 624 KB | ✅ | ✅ | 5/5 | **5/5** | **100%** | 357ms |
| sixyin | 325 KB | ❌ | ❌ | 0 | — | 0% | 347ms |
| flower | 9.8 KB | ✅ | ❌ 超时 | 0 | — | 0% | — |
| changqing | 27 KB | ✅ | ✅ | 5/5 | **卡死** | ? | 449ms |
| huanyin | 7 KB | 未测到 | | | | | |
| xinghai | 24 KB | 未测到 | | | | | |

---

## 二、取址延迟明细

### huibq（100% 成功）

```
kg: 2408ms / 3732ms
kw: 2643ms / 2130ms
tx: 3890ms / 2257ms
wy: 2149ms / 1327ms
mg: 1843ms / 1438ms
```

**特点**：延迟稳定 1.3~3.9s，无异常。

### fish（100% 成功）

```
kg: 21346ms / 3940ms / 13876ms   ← 波动巨大
kw: 706ms / 612ms / 687ms        ← 快
tx: 13605ms / 14757ms / 13344ms  ← 慢且稳定
wy: 2534ms / 2063ms / 2283ms
mg: 285ms / 189ms / 284ms        ← 最快
```

**特点**：mg 极快（<300ms），kg/tx 极慢（13~21s），延迟差异达 70 倍。

---

## 三、发现的问题

### P1：sixyin 加载失败

```
[15:09:48] --- sixyin ---
[15:09:48]   加载: 失败 (332677 字符)
[15:09:48]   init: 失败, 平台=
```

脚本 332KB 成功读到，但 `loadScript` 执行失败（语法/兼容问题）。

**待查**：是混淆代码用了 WebView 不支持的语法，还是依赖缺失的 API。

### P2：flower init 超时

```
[15:10:00] 加载: ok (10051 字符)
[15:10:30] init 异常: TimeoutException: JS 调用超时: __linInit
```

加载成功但 init 30s 超时。可能是脚本内部有同步阻塞逻辑。

### P3：changqing 取址永久卡死（严重）

```
[15:11:02] init: ok, 平台=kw/kg/tx/wy/mg
[15:11:03] 搜索: 晴天 - 周杰伦 (449ms)
之后无输出，实测卡了 98 秒以上
```

**根因**：`WebViewController.runJavaScript()` 本身被阻塞。

`lin_runtime.dart` 的 `_call()` 原本只给 `completer.future` 加了 30s 超时，
但 **`runJavaScript` 这一步没有超时保护**。如果 JS 侧同步死循环，
Dart 侧的 `.timeout()` 根本不会触发——因为 Future 永远不会创建完成。

**已修复**（`lin_runtime.dart:261`）：

```dart
await _controller!
    .runJavaScript(jsCall.replaceFirst('__CALLID__', jsonEncode(callId)))
    .timeout(
      const Duration(seconds: 8),
      onTimeout: () {
        _callWaiters.remove(callId);
        throw TimeoutException('runJavaScript 阻塞超时');
      },
    );
```

**但修复后仍卡住** → 说明超时也没生效。可能原因：

1. `runJavaScript` 在 platform channel 层阻塞，Dart 的 timeout 无法打断原生调用
2. 需要从**原生侧**加超时，或把每次调用放到独立 isolate

---

## 四、对治理层的启示

### 1. 源质量差异极大

| 类型 | 表现 | 处置 |
| --- | --- | --- |
| 优质源 | huibq / fish：100% 成功，延迟可控 | 主力 |
| 慢源 | fish 的 kg/tx：13~21s | 降权或按平台分流 |
| 坏源 | sixyin / flower | 熔断排除 |
| **毒源** | changqing：永久卡死 | **必须硬隔离** |

### 2. 必须有平台级分流

fish 的 mg 只要 285ms，但 kg 要 21s。**不能用一个源统一处理所有平台**，
应建立「源 × 平台」的细粒度健康度矩阵。

### 3. 毒源隔离是硬需求

changqing 卡死会拖垮整个测试流程。治理层必须有：

- 每源独立超时（不是全局）
- 卡死后标记为 poisoned，永久跳过
- 最好在**独立 isolate 或独立 WebView** 里跑，避免相互影响

---

## 五、结论

| 项 | 结果 |
| --- | --- |
| 可用源 | **2 个**（huibq、fish） |
| 不可用 | 2 个（sixyin、flower） |
| 毒源 | 1 个（changqing） |
| 未测 | 2 个（huanyin、xinghai） |

**2 个 100% 可用的源已经足够支撑播放。** 但治理层必须能处理毒源。
