# DEC-0001 — Rust 迁移只做治理层，不做 UI 和内核

- **决策时间**：2026-12-04
- **决策人**：YG
- **参考**：ll music 的 ADR-001~011

---

## 背景

ll music 的终点是「Rust core + Kotlin 薄壳」（消灭 Flutter）。

XY Music 要不要跟进？

---

## 决策

**XY Music 不追求消灭 Flutter。Rust 迁移范围限定在自研治理层。**

| 层 | 规模 | 是否迁 Rust | 理由 |
| --- | --- | --- | --- |
| md3Music UI | ~24 万行 Dart | ❌ | UI 零改动是硬约束 |
| **治理层** | ~1200 行 Dart | ✅ | 我们自研，纯计算，收益最大 |
| 落雪 JS 内核 | 8362 行 bundle | ❌ | 需跟上游更新，迁了断链 |
| 酷狗 API | 116 文件 Rust | — | 本来就是 Rust |

---

## 与 ll music 的差异

| 项 | ll music | XY Music |
| --- | --- | --- |
| 终点 | Rust core + Kotlin 薄壳 | Flutter UI + Rust 治理层 |
| UI | 318 文件 Kotlin 重写 | **不重写** |
| 迁移范围 | 全量 | **仅治理层** |
| 桥接 | JNI（后期） | C FFI（dart:ffi） |

---

## 理由

### 1. UI 重写风险极高

md3Music 是成熟的第三方 UI（197 文件 / 12 万行），重写等于重新做一个产品。

而且必然降级材质细节（ll music ADR-007 也承认这点）。

### 2. 治理层才是我们的核心资产

| 组件 | 价值 |
| --- | --- |
| 健康度矩阵 | 决定选哪个源 |
| 候选池 | 决定去重正确性 |
| 调度器 | 决定播放速度 |

这些用 Rust 重写收益明确（性能 + 内存安全）。

### 3. 内核不能动

落雪 JS 需跟社区更新。迁 Rust 会导致：

- 上游升级时无法 diff
- 6 个源脚本的更新链断裂

---

## 桥接方案选择

**用 C FFI，不用 flutter_rust_bridge。**

| 方案 | 采用 | 理由 |
| --- | --- | --- |
| flutter_rust_bridge | ❌ | 需 codegen，增加构建复杂度 |
| **纯 C FFI** | ✅ | md3Music 已有 `kugou_server` 先例，接口都是简单类型 |

---

## 实施结果

| 单元 | 状态 |
| --- | --- |
| unit-001 音质降级 | ✅ 8/8 逐字节一致 |
| unit-002 平台排序 | ✅ 3/3 |
| unit-003 同名归一化 | ✅ 7/7 |
| unit-004 同曲判定 | ✅ |
| unit-005 健康度评分 | ✅ 8/8 |
| unit-006 健康度矩阵 | ✅ |
| unit-007 批调度划分 | ✅ |
| **合计** | **47 测试，32 项逐字节一致** |

编译产物：`libxy_governance.so` 4 ABI，arm64 493 KB。
真机确认加载 v0.1.0 并参与评分。

---

## 关键设计

### 状态不进 Rust

Rust 只做**纯计算**，状态由 Dart 持有（现已持久化到 SQLite `lin_governance.db`，见 TRD §4.3；
DEC 记录时还是 `health.json`，后被 `LinGovernanceDb` 取代）。

| 方案 | 问题 |
| --- | --- |
| Rust 持状态 | 需处理跨进程生命周期、并发、序列化 |
| **纯函数（采用）** | 无状态，线程安全，kill switch 零成本 |

### 时间戳外部传入

`qf_health_score` 接收 `now_ms` 参数，Rust **不调系统时钟**。

否则两个进程时间点不同，永远无法逐字节一致。

---

## kill switch

```powershell
flutter build apk --dart-define=XY_RUST_GOV=false   # 强制 Dart
flutter build apk                                    # 默认 Rust
```

库加载失败时 `load()` 返回 null，自动回退 Dart 实现。

> ⚠️ **订正（2026-12-10，保留原文以留痕）**：上面这两行命令**无效** ——
> `XY_RUST_GOV` 在代码中根本不存在（全仓库 0 命中）。实际机制是运行时加载，
> 删 `.so` 即回落 Dart。详见 `testing/rust-migration/MAP.md` 与 TRD §5.6。
