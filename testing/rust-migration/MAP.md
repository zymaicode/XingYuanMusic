# MAP — XY Music Rust 迁移

> 目标：把**治理层**迁到 Rust，UI 与落雪内核不动（ADR-001/002/007）。
> 等价标准：**逐字节一致**（ADR-003）。
>
> **2026-12-10 复核（v0.1.1）**：本文件此前的「源文件」列指向 `xy_candidate_pool.dart` /
> `xy_health_matrix.dart` / `xy_scheduler.dart`，这三个文件已随 M25「全面复用 ll music」删除，
> 指向不存在。现已改为**现行落点**，并订正 kill switch 的真实机制（见文末）。

---

## 迁移范围

```
✅ 已迁：治理层 7 个纯计算单元（Rust 实现，Dart 侧运行时加载）
❌ 不迁：md3Music 外壳（UI 零改动）
❌ 不迁：落雪 JS 内核（第三方，需跟上游更新）
✅ 已是 Rust：kugou_api_server（116 文件，不动）
```

**范围说明（2026-12-10）**：早期规划里说的「自研治理层 8 文件 ~1200 行」已在 M25 被
ll music 的实现整体取代（`lib/services/lin/` 22 文件）。**Rust 侧 7 单元不变**，
但它们的 Dart 对照实现换了落点 —— 见下表。

---

## Units

| id | 单元 | 现行 Dart 落点 | 类型 | 状态 | gate |
| --- | --- | --- | --- | --- | --- |
| unit-001 | 音质降级链 | `xy_bridge/xy_playback_bridge.dart` `qualityFallback` | 纯函数 | ✅ done | 8/8 一致 |
| unit-002 | 平台排序 | `xy_governance/xy_platforms.dart` `orderByHealth` | 纯函数 | ✅ done | 3/3 一致 |
| unit-003 | 同名归一化 | `data/repositories/candidate_pool.dart` | 纯函数 | ✅ done | 7/7 一致 |
| unit-004 | 同曲判定 | `data/repositories/candidate_pool.dart` `sameRecording`（Dart 侧函数名） | 纯函数 | ✅ done | 8/8 rust test |
| unit-005 | 健康度评分 | `services/lin/lin_dispatch_scheduler.dart` `score`（贝叶斯平滑） | 纯函数（含时间衰减） | ✅ done | 8/8 一致 |
| unit-006 | 健康度矩阵状态 | `services/lin/luolin_source_service.dart` `LinSourceHealth` / `healthOf` | 有状态 | ✅ done | 9/9 rust test |
| unit-007 | 批调度划分 | `services/lin/luolin_source_service.dart` 取链调度（8s 预算 + 并发4） | 纯函数 | ✅ done | 7/7 rust test |

**7 单元全部实现，Rust 单测 47/47 通过。**

> unit-007 的注记：M25 之后 Dart 侧不再有独立的「批划分」模块，
> 取链调度改由 `LuolinSourceService.resolve` 承担（并发 4 + 时间预算）。
> Rust 实现保留（等价性由用例保证），但**接入点已变**，不再与 Dart 同名同构。

---

## 每个单元的推进流程

```
① Record：Dart 侧跑 ground truth，落成 JSON case 文件
② Port：写 Rust 实现
③ Gate：逐字节 diff，必须 N/N 通过
④ Wire：接入 Dart
⑤ Verify：真机验证行为一致
```

---

## 目录结构（现状）

```
testing/rust-migration/
├── DECISIONS.md              ← ADR-001~007
├── MAP.md                    ← 本文件
├── cases/                    ← ground truth 用例（JSON）
│   ├── unit-001-quality-fallback.json
│   ├── unit-002-platform-order.json
│   └── unit-003-004-candidate.json
├── dart/xy_rust_governance.dart   ← Dart FFI 绑定（193 行）
└── rust/                     ← Rust 工程（已完成）
    ├── Cargo.toml
    └── src/{lib.rs, api.rs, ffi.rs, units/}
```

---

## Kill switch（真实机制：运行时加载，无编译期开关）

```dart
// lib/services/xy_governance/xy_rust_governance.dart
// load() 打开动态库；失败返回 null，调用方回退 Dart 实现。
final rust = XyRustGovernance.load();   // 失败 = null
if (rust != null) { /* 用 Rust */ } else { /* 用 Dart */ }
```

| 想要的效果 | 实际操作 |
| --- | --- |
| 用 Rust（默认） | 正常构建：`.so` 打进 `jniLibs`，启动加载即生效 |
| 强制回退 Dart | 删掉 `jniLibs/<abi>/libxy_governance.so` 再构建 |
| 排查 FFI 问题 | 看启动日志里的 `qf_version` 是否打印 |

> ⚠️ **订正（2026-12-10）**：本文件与早期 TRD 曾写 `--dart-define=XY_RUST_GOV=true/false`。
> 全仓库检索 `XY_RUST_GOV` **命中 0 次** —— 该开关从未实现（或已被移除），
> 照文档传参不会有任何效果。真实机制只有「库在不在」。

---

## 工具链状态

| 工具 | 版本 | 状态 |
| --- | --- | --- |
| Rust | cargo 1.100.0 | ✅ 已有 |
| cargo-ndk | 已装 | ✅ 用于 4 ABI 交叉编译（见 `build_android.sh`） |
| NDK | 28.2.13676358 | ✅ `cargo ndk -t …` 直接调用 |
| flutter_rust_bridge_codegen | — | ❌ 不采用（选纯 C FFI，ADR-004） |

---

## 产物

```
Windows: xy_governance.dll              149 KB
Android: libxy_governance.so × 4 ABI   arm64-v8a 493 KB（--strip-debug）
设备:    真机确认加载 v0.1.0，参与健康度评分
```

---

## 首轮验证结果（2026-12-04，历史存档）

### Rust 单元测试

```
test result: ok. 17 passed; 0 failed     ← 首轮 3 单元
```

### 逐字节对照（Rust vs JSON ground truth）

| 单元 | 用例数 | 一致 |
| --- | --- | --- |
| unit-001 音质降级 | 8 | ✅ 8/8 |
| unit-002 平台排序 | 3 | ✅ 3/3 |
| unit-003 归一化 | 7 | ✅ 7/7 |
| **合计** | **18** | **18/18** |

### Rust 侧输出（实测）

```
=== unit-001 ===
flac24bit   flac24bit,flac,320k,128k
flac        flac,320k,128k
320k        320k,128k
128k        128k
unknown     128k
(empty)     128k
FLAC24BIT   128k
hires       128k

=== unit-002 ===
0   kg,tx,kw,wy,mg
1   kw,wy,tx,mg,kg
2   kg,kw,tx,wy,mg

=== unit-003 ===
晴天         晴天
晴天 (Live)   晴天
晴天（Live）   晴天
晴天 [Live]   晴天
晴天【Live】   晴天
Hello World  helloworld
  Spaces     spaces
```

---

## 与 ll music 的对应关系

| ll music | XY Music | 说明 |
| --- | --- | --- |
| unit-002 SongMatchProvider | unit-003/004 | 我们的同名归一化与同曲判定 |
| unit-004 CandidatePool | unit-004 | 同源 |
| unit-005 LinUrlProbe | — | 我们暂不做探测分类 |
| ADR-007 Kotlin 薄壳 | **不采用** | 我们保留 Flutter UI |
| ADR-008 JS 不动 | **采用** | 落雪内核不迁 |

---

## 桥接方案：C FFI（不用 flutter_rust_bridge）

参考 md3Music 已有的 `kugou_server`（libkugou_server.so + dart:ffi）。

| 方案 | 采用 | 理由 |
| --- | --- | --- |
| flutter_rust_bridge | ❌ | 需 codegen，增加构建复杂度 |
| **纯 C FFI（dart:ffi）** | ✅ | 项目已有先例，接口都是简单类型 |

### 导出符号（7 个）

| 函数 | 用途 |
| --- | --- |
| `qf_version` | 探活 |
| `qf_quality_fallback` | unit-001 |
| `qf_order_platforms` | unit-002 |
| `qf_normalized_name` | unit-003 |
| `qf_accepts` | unit-004 |
| `qf_health_score` | unit-005 |
| `qf_free_string` | 内存释放 |

### Dart 绑定

`dart/xy_rust_governance.dart`（193 行）+ 应用侧 `lib/services/xy_governance/xy_rust_governance.dart`

```dart
final rust = XyRustGovernance.load();  // 失败返回 null
if (rust != null) {
  final chain = rust.qualityFallback('flac24bit');
  final score = rust.healthScore(ok: 48, fail: 3, ...);
}
```

**加载失败返回 null** —— 这就是运行时 kill switch：库不存在时 Dart 实现接管。
