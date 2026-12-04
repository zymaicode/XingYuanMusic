# ERR-0003 — Rust 治理层加载依赖业务数据积累

- **发现时间**：2026-12-04（M12 系统化验证）
- **影响**：新装用户 / 清空数据后，Rust 完全不参与
- **严重度**：中（性能损失，非功能缺失）

---

## 现象

清空健康度后启动，**没有 Rust 加载日志**。
但之前有数据时是正常加载的。

---

## 根因

惰性加载放错了位置：

```dart
double score(String source, String platform) {
  if (isPoisoned(source)) return 0;
  if (isCooling(source, platform)) return 0;

  final c = _cells[_key(source, platform)];
  if (c == null || c.total == 0) return 0.5;   // 提前返回

  final r = XyHealthMatrix.rust;               // 永远到不了
  ...
}
```

Rust 只在 `score()` 走到最后才加载，
但 `score()` 在无数据时提前返回 0.5。

结果：**Rust 加载时机依赖业务数据积累**，这是架构缺陷。

---

## 修复

加 `warmUp()`，在启动流程主动探活：

```dart
static void warmUp() {
  final r = rust;
  if (r != null) {
    debugPrint('[XyGov] Rust 探活完成，评分将走 Rust');
  }
}
```

在 `XyGovernanceStore.load()` 里调用（启动必走路径）。

---

## 验证

```
[XyGov] Rust 治理层已加载 v0.1.0
[XyGov] Rust 探活完成，评分将走 Rust
[XyGov] 无历史数据，从零开始
```

---

## 通用教训

**惰性加载不能依赖业务数据路径。**

| 反例 | 正例 |
| --- | --- |
| 在业务方法内部首次调用时加载 | 在启动流程显式 warmUp() |
| 依赖「有数据才会走到」的代码路径 | 独立于业务数据的初始化 |

判断标准：**如果清空所有用户数据后重启，组件还加载吗？**

如果答案是否，就是加载时机有问题。
