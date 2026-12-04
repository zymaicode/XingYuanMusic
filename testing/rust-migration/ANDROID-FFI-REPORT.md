# Android 交叉编译 + 动态批大小报告（A + C）

> 日期：2026-12-04 ｜ 设备：Redmi M2104K10AC

---

## A：Android 交叉编译与接入

### 4 个 ABI 全部编译成功

| ABI | 大小 | 用途 |
| --- | --- | --- |
| arm64-v8a | 493 KB | 真机（主力） |
| armeabi-v7a | 350 KB | 老设备 |
| x86 | 463 KB | 模拟器 |
| x86_64 | 477 KB | 模拟器 |

### 一个关键坑：strip 会剥掉导出符号

| 操作 | 体积 | 符号 | 结果 |
| --- | --- | --- | --- |
| `strip = true`（Cargo） | 343 KB | ❌ 全部丢失 | dart:ffi 找不到函数 |
| `strip = false` | 4457 KB | ✅ 7 个 | 太大 |
| `llvm-strip --strip-unneeded` | 339 KB | ❌ 丢失 | 同第一个 |
| **`llvm-strip --strip-debug`** | **493 KB** | ✅ **7 个** | **最优** |

**结论**：

- Cargo.toml 必须 `strip = false`
- 编译后手动 `llvm-strip --strip-debug`（**不是** `--strip-unneeded`）

`--strip-debug` 只去调试信息，保留动态符号表；
`--strip-unneeded` 会把 `#[no_mangle]` 导出符号也当「无用」剥掉。

### 验证：符号确认

```
000000000001ccb8 T qf_accepts
000000000001d010 T qf_free_string
000000000001d038 T qf_health_score
000000000001d124 T qf_normalized_name
000000000001d2c8 T qf_order_platforms
000000000001db90 T qf_quality_fallback
000000000001ddb0 T qf_version
```

### 真机运行验证

```
[12:40:25] [XyGov] Rust 治理层已加载 v0.1.0
[12:40:25] 候选组 <<你在东莞还好吗（2017）>> 候选19
```

**Rust 库在 Android 上成功加载并参与评分。**

### 接入方式

```dart
// xy_health_matrix.dart
static XyRustGovernance? _rust;
static bool _rustTried = false;
static const bool _rustEnabled =
    bool.fromEnvironment('XY_RUST_GOV', defaultValue: true);

static XyRustGovernance? get rust {
  if (!_rustEnabled) return null;
  if (!_rustTried) {
    _rustTried = true;
    _rust = XyRustGovernance.load();
  }
  return _rust;
}
```

kill switch：

```powershell
flutter build apk --dart-define=XY_RUST_GOV=false   # 强制用 Dart
flutter build apk                                    # 默认用 Rust
```

---

## C：动态批大小

### 问题

固定 `batchSize = 4` 的问题：

| 场景 | 问题 |
| --- | --- |
| 只有 2 个候选 | 批 4 无意义 |
| 有 19 个候选 | 要 5 批串行，最坏 5×25s |
| 全是低分源 | 大量并发浪费，反正都慢 |
| 有高分源 | 应小批快试，别等慢的 |

### 策略

```
候选 <= 2        -> 全部并发（无意义分批）
候选 <= 8        -> 全部并发（不值得分批）
有强源（>= 0.8）  -> 批 3（快速试强源）
中等（0.5~0.8）   -> 批 5（平衡）
全弱（< 0.5）     -> 批 8（多试几个）
```

判断依据：取前 4 个候选的平均健康分作为「质量画像」。

### 实机验证

```
[12:43:01] 候选 19 个，按健康度排序:
[12:43:01] 动态批次大小: 3（候选 19 个）
[12:43:01] 批次 1：并发尝试 3 个
[12:43:01]   OK changqing/kw  59ms
[12:43:02]   OK fish/kw  645ms
```

**19 个候选 → 批 3**，因为检测到高分源（changqing/kw 59ms）。

对比固定批 4 时：

| 项 | 固定 4 | 动态 3 |
| --- | --- | --- |
| 首批并发数 | 4 | 3 |
| 命中耗时 | 78ms | **59ms** |

略快，因为强源可能在批内第 2、3 位，少等一个慢的。

---

## 遗留问题

### `[LinBoot] 探活` 日志

日志里有 `[LinBoot] 探活 builtin:fish/kg => OK`，这是 ll music 残留的探活逻辑
（md3Music 从 ll music 派生时带过来的）。

它不影响功能，但每次启动会额外跑一轮探活，增加启动时间。

**建议**：后续清理（本次不动，避免扩大改动面）。
