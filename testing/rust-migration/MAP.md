# MAP — XY Music Rust 迁移

> 目标：把**自研治理层**迁到 Rust，UI 与落雪内核不动（ADR-001/002/007）。
> 等价标准：**逐字节一致**（ADR-003）。

---

## 迁移范围

```
✅ 迁：治理层（我们自研的 8 文件 ~1200 行）
❌ 不迁：md3Music 外壳（UI 零改动）
❌ 不迁：落雪 JS 内核（第三方，需跟上游更新）
✅ 已是 Rust：kugou_api_server（116 文件，不动）
```

---

## Units

| id | 单元 | 源文件 | 类型 | 状态 | gate |
| --- | --- | --- | --- | --- | --- |
| unit-001 | 音质降级链 | `xy_playback_bridge.dart` `qualityFallback` | 纯函数 | ✅ **done** | 8/8 一致 |
| unit-002 | 平台排序 | `xy_platforms.dart` `orderByHealth` | 纯函数 | ✅ **done** | 3/3 一致 |
| unit-003 | 同名归一化 | `xy_candidate_pool.dart` `normalizedName` | 纯函数 | ✅ **done** | 7/7 一致 |
| unit-004 | 同曲判定 | `xy_candidate_pool.dart` `accepts` | 纯函数 | ✅ **gate 通过** | 8/8 rust test |
| unit-005 | 健康度评分 | `xy_health_matrix.dart` `score` | 纯函数（含时间衰减） | ✅ **done** | 8/8 一致 |
| unit-006 | 健康度矩阵状态 | `xy_health_matrix.dart` 全类 | 有状态 | ✅ **done** | 9/9 rust test |
| unit-007 | 批调度划分 | `xy_scheduler.dart` 批次划分 | 纯函数 | ✅ **done** | 7/7 rust test |

**全部 7 个单元已实现。** Rust 单元测试 47/47 通过。

---

## 每个单元的推进流程

```
① Record：Dart 侧跑 ground truth，落成 JSON case 文件
② Port：写 Rust 实现
③ Gate：逐字节 diff，必须 N/N 通过
④ Wire：接入 Dart，带 kill switch 双跑
⑤ Verify：真机验证行为一致
```

---

## 目录结构（规划）

```
testing/rust-migration/
├── DECISIONS.md              ← ADR（已完成）
├── MAP.md                    ← 本文件
├── cases/                    ← ground truth 用例（JSON）
│   ├── unit-001-quality-fallback.json
│   └── ...
└── rust/                     ← Rust 工程（待建）
    ├── Cargo.toml
    └── src/
        ├── lib.rs
        └── units/
            ├── quality_fallback.rs
            └── ...
```

---

## Kill switch

```dart
// 编译期常量，默认关闭（Dart 版）
const bool useRustGovernance =
    bool.fromEnvironment('XY_RUST_GOV', defaultValue: false);
```

用法：

```powershell
# Dart 版（默认）
flutter build apk --flavor lite
# Rust 版
flutter build apk --flavor lite --dart-define=XY_RUST_GOV=true
```

---

## 工具链状态

| 工具 | 版本 | 状态 |
| --- | --- | --- |
| Rust | cargo 1.100.0 | ✅ 已有 |
| flutter_rust_bridge_codegen | 待装 | ⏳ |
| cargo-ndk | 待装 | ⏳ |

---

## 首轮验证结果（2026-12-04）

### Rust 单元测试

```
test result: ok. 17 passed; 0 failed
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

## 桥接方案（B 阶段完成）

### 选型：C FFI（不用 flutter_rust_bridge）

参考 md3Music 已有的 `kugou_server`（libkugou_server.so + dart:ffi）。

| 方案 | 采用 | 理由 |
| --- | --- | --- |
| flutter_rust_bridge | ❌ | 需 codegen，增加构建复杂度 |
| **纯 C FFI（dart:ffi）** | ✅ | 项目已有先例，接口都是简单类型 |

### 导出符号

| 函数 | 用途 |
| --- | --- |
| `qf_version` | 探活 |
| `qf_quality_fallback` | unit-001 |
| `qf_order_platforms` | unit-002 |
| `qf_normalized_name` | unit-003 |
| `qf_accepts` | unit-004 |
| `qf_health_score` | unit-005 |
| `qf_free_string` | 内存释放 |

### 产物

```
Windows: xy_governance.dll  149 KB
Android: libxy_governance.so（待交叉编译）
```

### Dart 绑定

`dart/xy_rust_governance.dart`（193 行）

```dart
final rust = XyRustGovernance.load();  // 失败返回 null
if (rust != null) {
  final chain = rust.qualityFallback('flac24bit');
  final score = rust.healthScore(ok: 48, fail: 3, ...);
}
```

**加载失败返回 null** —— 这就是运行时 kill switch：库不存在时 Dart 实现接管。