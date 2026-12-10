# EXP-0003 逆向取证怎么组织：先路由、再取证、最后只留结论

- **编号**：EXP-0003 ｜ **类型**：经验 ｜ **日期**：2026-11-09 ｜ **关联**：T-028 / T-029
- **关键词（tags）**：rea, routing, evidence, ghidra, android, wsl, findings

## 结论

逆向工作的效率差异，90% 不在「会不会用工具」，而在**有没有先选对工具**。本项目沉淀出三段式：

```
① 按目标路由（选工具，而不是先打开工具再想干什么）
② 取证（样本 SHA256 + 命令 + 版本 + 原始输出）
③ 只留结论（FIND），样本与工程库全部丢进隔离区
```

## 路由表（实测有效）

| 目标 | 首选 | 关键理由 |
| --- | --- | --- |
| ASAR / Electron JS 树 | `rea analyze_javascript_application` | 直接给模块图与入口，不必先手写解包脚本 |
| 原生 PE / `.node` | `ghidra` `analyzeHeadless` | 无 GUI、可批处理、临时工程不落盘污染 |
| APK 资源 + 清单 | `apktool` | smali 与资源一次到手 |
| dex 代码 | `jadx` | 反编译可读性优于 smali（smali 用于定点核对） |
| Android so / arm64 | `rea-wsl.ps1` + ghidra | **win32 上 Ghidra provider 只吃 PE**，arm64 ELF 必须走 WSL |
| Flutter `libapp.so` | `blutter` | Dart AOT 专用，比通用反编译器恢复的结构多 |
| 运行时行为 | `frida` | 静态看不到的分支/密钥派生只能动态取 |
| 网络契约 | mitmproxy 套件 → HAR | HAR 是可复算的原始证据，截图不算 |

## 三条容易犯的错

1. **不看平台限制就开跑**：Windows 侧对 Android ELF 直接拒；REA 用 `execFile` 调 apktool，Windows 的 `.cmd` 起不来 → 白折腾半小时。现在写进 `TOOLS.md §3` 与 `re-doctor`。
2. **样本留在工作目录**：一次解包几百 MB，还带第三方二进制。结论：样本进 `90-quarantine`，且该目录 git-ignored。
3. **把工具输出当结论**：反编译出来的函数名（`FUN_180001000`）不是契约。结论必须是「输入 → 输出 → 边界」的形式，能写成测试断言才算数。

## 一次真实闭环（T-029）

```
re-env.ps1                      # GHIDRA_INSTALL_DIR + JAVA_HOME
re-doctor.ps1                   # 16 项，critical 全绿
re-run.ps1 ghidra -Target <lib> # 只读区 PE 样本，不改源文件
  -> Analysis succeeded / 111 s / exit 0
  -> 工程库落在 90-quarantine/ghidra（-deleteProject 自动清理）
```

这条链路证明：**工具可用 + 只读取证 + 产物隔离**三件事能同时成立。后续每个 `RE-*` 任务都复用这条链路，只是换 provider。
