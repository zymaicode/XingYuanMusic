# ERR-0007 — 文档里的可执行开关在代码中不存在

- **发现时间**：2026-12-10（v0.1.1 准备期）
- **严重度**：中（不崩不丢数据，但会让所有照文档操作的人做无效动作）
- **相关**：TRD §5.6、README、AGENT §6、`MAP.md`、`DEC-0001`

---

## 现象

多份文档写着 Rust 治理层的编译期开关：

```powershell
flutter build apk --dart-define=XY_RUST_GOV=true    # 启用 Rust
flutter build apk --dart-define=XY_RUST_GOV=false   # 强制 Dart
```

**全仓库检索 `XY_RUST_GOV` 命中 0 次**（lib/ 与 pubspec 都没有）。
也就是说：这条命令从来不会改变任何行为，传了等于没传。

---

## 真实机制

Rust 层是**运行时加载**，不是编译期开关：

```dart
// lib/services/xy_governance/xy_rust_governance.dart
final rust = XyRustGovernance.load();   // 按平台打开 .so/.dll/.dylib
// 失败返回 null → 调用方回退 Dart 实现
```

| 想达到的效果 | 真实做法 |
| --- | --- |
| 用 Rust | 正常构建，`.so` 随 jniLibs 打包 |
| 强制 Dart | 删掉 `jniLibs/<abi>/libxy_governance.so` 再构建 |
| 确认生效 | 启动日志里的 `qf_version` |

---

## 根因

1. **设计稿写的是「计划」**：早期 ADR 里写 `bool.fromEnvironment('XY_RUST_GOV')`，属于方案设想。
2. **实现选了另一条路**：最终用「运行时加载失败即回退」，比编译期开关更省事（无需双份构建）。
3. **文档没回写**：ADR-004/ANDROID-FFI-REPORT 保留原方案描述，后续 TRD/README 直接沿用。
4. **我复用了未验证的断言**：写 v0.3.0 TRD 时把这条一并抄下来，没有 grep 验证。

---

## 教训

| # | 教训 |
| --- | --- |
| 1 | **文档里的可执行命令必须实测**，尤其是「传参就能改变行为」这类断言 |
| 2 | 跨文档引用不是验证。旧文档写着、新文档跟着写，错误会被放大成「事实」 |
| 3 | 反幻觉协议 A 要求「关于第三方源码的断言必须给路径:行号」——这一条应扩展到**本仓库自己的代码** |
| 4 | 实现方式变更时，同一提交内回写所有引用点（本次漏了 5 处） |

---

## 处理（v0.1.1 已完成）

| 文件 | 改动 |
| --- | --- |
| `TRD.md` §5.6 + 回退表 | 改为运行时加载 + 删 `.so` 的做法，并标注订正 |
| `README.md` | 同上 |
| `AGENT.md` §6 | 注明「无编译期开关」 |
| `testing/rust-migration/MAP.md` | 重写 kill switch 一节 |
| `memory/decisions/DEC-0001` | 保留原文 + 加订正注记（留痕优先于改写历史） |
| 历史报告（`ANDROID-FFI-REPORT.md`、`DECISIONS.md`） | 保留原文不改 —— 它们是当时的记录，订正以现行文档为准 |

---

## 预防

1. AGENT §9「文档同步纪律」已写明：机制变更必须同提交回写文档。
2. 建议（未做）：CI 加一步「文档命令抽查」—— 把文档里的 `--dart-define=` / 环境变量名与代码交叉比对，
   出现 0 命中的直接 fail。
3. 写文档时的自检：**凡是能粘贴进终端的，先粘一次**。
