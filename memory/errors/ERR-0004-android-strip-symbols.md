# ERR-0004 — llvm-strip 剥掉 Rust 的 FFI 导出符号

- **发现时间**：2026-12-04（M10 Android 交叉编译）
- **影响**：dart:ffi 找不到任何 Rust 函数
- **严重度**：高（阻断性）

---

## 现象

交叉编译成功，`.so` 已进 APK，但运行时找不到符号。
用 `llvm-nm` 检查，**7 个导出符号一个都没有**。

---

## 根因：三种 strip 行为差异

| 操作 | 体积 | 符号 | 结果 |
| --- | --- | --- | --- |
| Cargo `strip = true` | 343 KB | ❌ 全丢 | 不可用 |
| Cargo `strip = false` | 4457 KB | ✅ 7 个 | 太大 |
| `llvm-strip --strip-unneeded` | 339 KB | ❌ 全丢 | 不可用 |
| `llvm-strip --strip-debug` | **493 KB** | ✅ **7 个** | **正确** |

### 为什么

- `--strip-unneeded` 剥离**所有非必需符号**，包括 `#[no_mangle] pub extern` 导出的
- `--strip-debug` 只剥离**调试信息**（`.debug_*` 段），保留 `.dynsym` 动态符号表

Rust 的 `strip = true` 等价于 `--strip-unneeded`，所以同样丢符号。

---

## 正确做法

1. `Cargo.toml` 设 `strip = false`
2. 编译后手动 strip：

```bash
$NDK/toolchains/llvm/prebuilt/windows-x86_64/bin/llvm-strip \
  --strip-debug target/aarch64-linux-android/release/libxy_governance.so
```

3. 验证符号：

```bash
llvm-nm --defined-only libxy_governance.so | grep ' T qf_'
```

应看到 7 个 `T qf_*`。

---

## 体积对比

| 阶段 | 体积 |
| --- | --- |
| 未 strip | 4457 KB |
| `--strip-debug` | 493 KB |

压缩 89%，且符号完整。

---

## 通用教训

**strip 不是「越小越好」，要保留动态符号表。**

| 场景 | 用什么 |
| --- | --- |
| 有 FFI 导出的库（.so/.dylib/.dll） | `--strip-debug` |
| 纯可执行文件（无导出） | `--strip-unneeded` |
| 需要调试 | 不 strip |

---

## 检查清单

发布带 FFI 的库前：

- [ ] `Cargo.toml` 的 `strip` 不为 `true`
- [ ] strip 用 `--strip-debug`
- [ ] `llvm-nm` 确认导出符号存在
- [ ] 真机运行确认 `DynamicLibrary.open()` 成功
