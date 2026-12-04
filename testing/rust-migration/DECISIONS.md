# ADR 决策记录 — XY Music Rust 迁移

> 方法论沿用 ll music 的 `android-rust-full-migration`（ADR-001~011）。
> **事实由我们查证，决策由 YG 定。**

---

## ADR-001: 迁移的起点与边界

Status: accepted (2026-12-04)

Context:

XY Music 当前的代码构成：

| 层 | 来源 | 规模 | 是否迁 Rust |
| --- | --- | --- | --- |
| 外壳层 | md3Music（第三方） | ~24 万行 Dart | ❌ 不迁 |
| 治理层 | **我们自研** | 8 文件 ~1200 行 Dart | ✅ **迁移目标** |
| 内核层 | 落雪 musicSdk（第三方 JS） | 8362 行 bundle | ❌ 不迁（ADR-002） |
| 业务数据 | 酷狗 API（Rust 已有） | 116 文件 Rust | ✅ 已是 Rust |

Decision:

**Rust 迁移范围 = 我们自研的治理层 + 桥接层。**

具体清单：

| 模块 | 文件 | 迁 Rust 的理由 |
| --- | --- | --- |
| 健康度矩阵 | `xy_health_matrix.dart` | 纯计算，无 IO，易等价验证 |
| 候选池 | `xy_candidate_pool.dart` | 纯函数（归一化/同曲判定/评分） |
| 调度器 | `xy_scheduler.dart` | 并发逻辑，Rust 更安全 |
| 平台工具 | `xy_platforms.dart` | 常量与排序，纯函数 |
| 源管理 | `xy_source_manager.dart` | 涉及 IO，优先级低 |
| 自更新 | `xy_source_updater.dart` | 涉及网络，优先级低 |

Consequences:

- 不动 md3Music 外壳（UI 零改动铁律）
- 不动落雪 JS 内核（ADR-002）
- 治理层迁完后，Dart 侧只做 UI 桥接

---

## ADR-002: JS 内核资产不动

Status: accepted (2026-12-04) ← 沿用 ll music ADR-008

Context:

落雪 musicSdk 是 8362 行的打包 JS，运行在 WebView 里。我们的 `assets/lin/` 有 16 个文件。

Decision:

**不迁 JS 内核资产。**

理由：

| 理由 | 说明 |
| --- | --- |
| 铁律：第三方源码零改动 | 迁 Rust 等于重写，违反该铁律 |
| 社区源更新链 | 6 个源脚本需要跟上游更新，迁 Rust 会断链 |
| 生态依赖 | 源脚本用 `globalThis.lx` API，是落雪定义的事实标准 |

Consequences:

内核层保持 WebView 承载原状。Rust 迁移**不触碰** `assets/lin/`。

---

## ADR-003: 等价标准 = 逐字节一致

Status: accepted (2026-12-04) ← 沿用 ll music ADR-003

Context:

治理层的输出直接影响播放决策（选哪个源、哪个候选）。
如果 Rust 版和 Dart 版算出的分数有一点点不同，行为就会漂移。

Decision:

**所有迁移单元以 byte-for-byte 等价为 gate 标准。**

具体：

- 不使用 float tolerance
- 不做归一化
- Record 阶段捕获 Dart 原输出作为 ground truth，diff 必须 N/N

Consequences:

浮点排序、Map 遍历顺序、错误文本差异都要在 Rust 侧精确复现。
ll music 的 unit-002 就踩过 Unicode lowercasing 和 `double.toString` 的差异坑。

---

## ADR-004: 桥接方案 = flutter_rust_bridge v2

Status: accepted (2026-12-04) ← 沿用 ll music ADR-001

Context:

md3Music 已有 `kugou_api_server`（Rust，116 文件）通过手写 JNI + MethodChannel 桥接。

Decision:

新迁的治理层用 **flutter_rust_bridge v2**，不扩展手写 JNI。

理由：

| 方案 | 优点 | 缺点 |
| --- | --- | --- |
| flutter_rust_bridge | 自动生成 Dart 胶水，类型安全 | 需引入 codegen |
| 手写 JNI | 无额外依赖 | 每加一个函数都要手写两边 |

已迁的 `kugou_api_server` 保持现状（不动它）。

---

## ADR-005: cutover = 双跑 + kill switch

Status: accepted (2026-12-04) ← 沿用 ll music ADR-009

Decision:

逐个单元切换，Rust 与原 Dart 双跑。

开关方式：`const bool useRustGovernance = bool.fromEnvironment('XY_RUST_GOV', defaultValue: false)`

启动时读编译期常量：

```dart
// Dart 版
final score = XyHealthMatrix.instance.score(src, pf);
// Rust 版（开关打开时）
final score = useRustGovernance ? rustApi.healthScore(...) : dartScore;
```

Consequences:

- 迁移期间 App 不中断
- 每个单元可独立回滚
- 全部 gate 通过后由 YG 决定是否默认开启

---

## ADR-006: 迁移顺序

Status: accepted (2026-12-04)

Decision:

按「纯函数优先 → 有状态 → IO」推进：

| 序 | 单元 | 类型 | 难度 |
| --- | --- | --- | --- |
| 1 | 音质降级链（`qualityFallback`） | 纯函数 | ⭐ |
| 2 | 平台排序（`orderByHealth`） | 纯函数 | ⭐ |
| 3 | 候选池同曲判定（`accepts`） | 纯函数 | ⭐⭐ |
| 4 | 健康度评分（`score`） | 纯函数（含时间衰减） | ⭐⭐ |
| 5 | 健康度矩阵状态 | 有状态 | ⭐⭐⭐ |
| 6 | 调度器并发抢答 | 并发 | ⭐⭐⭐⭐ |

**先做 1~4**，验证桥接链路与等价标准；5~6 视情况推进。

---

## ADR-007: 与 ll music 的差异

Status: accepted (2026-12-04)

Context:

ll music 的终点是「Rust core + Kotlin 薄壳」（ADR-007），要消灭 Flutter。
XY Music 的目标不同。

Decision:

**XY Music 不追求消灭 Flutter。**

| 项 | ll music | XY Music |
| --- | --- | --- |
| 终点 | Rust core + Kotlin 薄壳 | **Flutter UI + Rust 治理层** |
| UI 重写 | 318 文件 Kotlin 重写 | **不重写，UI 零改动** |
| 迁移范围 | 全量 | **仅自研治理层** |
| 桥接 | JNI（后期） | flutter_rust_bridge |

理由：

1. md3Music 是成熟的第三方 UI（197 文件 / 12 万行），重写风险极高
2. 你定的「UI 零改动」是硬约束
3. 治理层是我们的核心资产，Rust 化收益最大（性能/安全）

Consequences:

迁完后架构：

```
md3Music Flutter UI（不动）
  ↓
Dart 桥接层（薄）
  ↓ flutter_rust_bridge
Rust 治理层（健康度/候选池/调度）
  ↓
WebView（落雪内核，不动）
```
