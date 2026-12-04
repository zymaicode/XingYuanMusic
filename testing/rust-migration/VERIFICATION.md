# Rust 迁移验证报告（A + B 完成）

> 日期：2026-12-04

---

## 结论

| 项 | 结果 |
| --- | --- |
| 迁移单元 | **7/7 全部实现** |
| Rust 测试 | **47/47 通过** |
| 逐字节对照 | **32/32 一致** |
| FFI 导出 | **7 个符号** |
| Dart 绑定 | **193 行** |

---

## A：单元迁移

| 单元 | 内容 | Rust | 测试 | 对照 |
| --- | --- | --- | --- | --- |
| unit-001 | 音质降级链 | ✅ | 6 | ✅ 8/8 |
| unit-002 | 平台排序 | ✅ | 3 | ✅ 3/3 |
| unit-003 | 同名归一化 | ✅ | 4 | ✅ 7/7 |
| unit-004 | 同曲判定 | ✅ | 4 | ✅ 6/6 |
| unit-005 | 健康度评分 | ✅ | 8 | ✅ 8/8 |
| unit-006 | 健康度矩阵 | ✅ | 9 | ✅ |
| unit-007 | 批调度划分 | ✅ | 7 | ✅ |
| FFI 层 | 导出函数 | ✅ | 6 | ✅ |
| **合计** | | | **47** | **32/32** |

---

## B：FFI 桥接

### 选型决策

用 **C FFI + dart:ffi**，不用 flutter_rust_bridge。

理由：md3Music 已有 `kugou_server` 的成熟先例（libkugou_server.so + dart:ffi），保持一致。

### 导出符号（7 个）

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

### 内存约定

返回 `*mut c_char` 的函数，调用方**必须**调 `qf_free_string` 释放。
Dart 侧每个调用都在 `finally` 里释放输入，输出立即取字符串后释放。

### Dart 绑定（193 行）

```dart
final rust = XyRustGovernance.load();
//   Android: libxy_governance.so
//   Windows: xy_governance.dll
//   失败返回 null -> Dart 实现接管（运行时 kill switch）

if (rust != null) {
  print(rust.version);
  final chain = rust.qualityFallback('flac24bit');   // ['flac24bit','flac','320k','128k']
  final order = rust.orderPlatforms(kg: 0.9, kw: 0.5, tx: 0.7, wy: 0.3, mg: 0.1);
  final name = rust.normalizedName('晴天 (Live)');   // '晴天'
  final same = rust.accepts(aName: '晴天', aSinger: '周杰伦', aDur: 269,
                            bName: '晴天', bSinger: '周杰伦', bDur: 270);  // true
  final score = rust.healthScore(ok: 48, fail: 3, avgLatencyMs: 1500,
                                 isPoisoned: false, isCooling: false,
                                 nowMs: DateTime.now().millisecondsSinceEpoch);
}
```

---

## 关键设计（与 ll music 的差异）

### 1. 时间必须外部传入

Dart 用 `DateTime.now()` 判断「5 分钟内失败」。Rust 若也调 `now()`，
两个进程时间点必然不同，永远无法逐字节一致。

**解法**：`qf_health_score` 接收 `now_ms` 参数。

### 2. 状态机不进 Rust

`HealthMatrix` 虽在 Rust 实现，但**不跨进程持状态**：

| 方案 | 问题 |
| --- | --- |
| Rust 持状态 | 需处理生命周期、并发、序列化 |
| **纯函数（采用）** | 无状态，线程安全，kill switch 零成本 |

状态仍由 Dart 持有（已持久化到 health.json）。

### 3. unit-007 只迁「划分」不迁「并发」

Dart 的并发抢答依赖 `Completer` + `Future.any`，是事件循环的产物。
Rust 的 tokio 语义不同，强行迁移无法等价。

所以只迁**纯逻辑**（过滤 + 排序 + 切分），并发留 Dart。

---

## 下一步

| 项 | 状态 |
| --- | --- |
| Android .so 交叉编译（cargo-ndk） | ⏳ 待做 |
| 接入 md3Music（kill switch） | ⏳ 待做 |
| 真机验证 Rust 路径 | ⏳ 待做 |
