# TASK-0002 建立逆向区：工具只引用不复制 + 双端取证基线

- **编号**：TASK-0002 ｜ **类型**：任务点 ｜ **日期**：2026-11-09 ｜ **状态**：DONE
- **关键词（tags）**：reverse, rea, ghidra, android, windows, external-tools
- **关联**：ARD `T-027`…`T-037` / DEC-0005 / DEC-0006 / EXP-0003 / ERR-0005 / ERR-0006

## 目标

在既有分区之外新增**逆向区 `reverse/`**，把外部工具（`E:\vibe coding\Ghidra\tools`）接进来做 Windows / Android / 落雪核心底层的契约取证，同时保证：**工具不复制进仓库、样本不混入源码、结论有唯一出口**。

## 做了什么

| # | 事项 | 产物 |
| --- | --- | --- |
| 1 | 8 个子区：00-toolbox / 10-windows / 20-android / 30-core / 40-network / 50-findings / 60-scripts / 90-quarantine | `reverse/` |
| 2 | 工具台账（人读 + 机读） | `TOOLS.md`、`tools.lock.json`（13 项，policy=EXTERNAL-ONLY） |
| 3 | 三件套脚本 | `re-env.ps1`（环境装配）、`re-doctor.ps1`（16 项体检）、`re-run.ps1`（统一调用） |
| 4 | 12 张任务卡 + 5 份子区 README + 4 份模板 | `reverse/*/cards/`、`reverse/*/README.md` |
| 5 | 门禁扩展 | `verify-structure.ps1` 新增 `reverse-tool-registry`、`no-tool-copy` |
| 6 | 文档接入 | CLAUDE.md 分区表/铁律 8/命令表、AGENT.md 逆向角色与流程、PRD v1.1.0、TRD v1.0.2 §19 |

## 实测结果

| 项 | 结果 |
| --- | --- |
| `re-doctor.ps1` | 16 项，0 critical FAIL：Node 24.13.0 / JDK 21.0.10 / Ghidra 12.1.3 / jadx 1.5.6 / apktool 3.0.3 / frida 17.17.0 / rea 6.4.0 / WSL Ubuntu-24.04 |
| `re-run.ps1 ghidra`（真实 PE） | `Analysis succeeded`，111 s，exit 0，工程库自动清理，样本在只读区未被修改 |
| `re-run.ps1 rea-version` | 6.4.0，exit 0 |
| 结构门禁 | 12/12 PASS（含 `no-tool-copy`） |

## 遇到的坑

1. **[ERR-0005]** `$cmdArgs` 未声明类型 + `@` 展开 → 字符串被按字符拆开，rea 收到 `- - v e r s i o n`。修：`[string[]]`。
2. **[ERR-0006]** `pwsh -File` 会把 `--flag` 拆坏（`$Extra` 只剩 `-`）。修：固定动作 `rea-version/rea-doctor` + 参数守卫。
3. **平台限制**（不是 bug，是事实）：win32 的 Ghidra provider 只吃 PE，Android ELF/arm64 必须走 `rea-wsl.ps1`；REA 用 `execFile` 调 apktool，Windows 的 `.cmd` 起不来 → WSL 内 `/usr/bin/apktool`。
4. 硬编码本机用户名会持续触发脱敏告警（PII-003）→ 统一改 `%USERPROFILE%`，21 个文件重写后归零。

## 结论

- 「只引用不复制」不是洁癖：它同时解决了体积、版本治理、许可责任与污染界定（DEC-0005）。
- 逆向区必须有**唯一出口**（`50-findings`）和三档置信度，否则推断会被当成契约（DEC-0006）。
- 工具可用性必须**可自检**（`re-doctor`），否则每次换机都要重新猜一遍环境。

## 后续

- T-030…T-035 的 12 张卡全部 `TODO`：样本（桌面 2.12.6 安装包 / 移动 1.9.2 APK）落位 `90-quarantine/samples` 后即可开跑。
- T-036 双端一致性待各 FIND 产出后汇总。
