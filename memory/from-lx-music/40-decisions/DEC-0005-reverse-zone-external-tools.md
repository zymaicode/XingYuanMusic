# DEC-0005 逆向区独立成区，外部工具只引用不复制

- **编号**：DEC-0005 ｜ **类型**：决策 ｜ **日期**：2026-11-09 ｜ **状态**：已采纳 ｜ **关联**：T-027 / PRD NFR-10 / TRD §19
- **关键词（tags）**：reverse, tooling, external, reuse, quarantine, evidence

## 决策

1. 新增独立分区 **`reverse/`**（逆向区），与 `tests/`、`toolchain/` 平级；下分 8 个子区（toolbox / windows / android / core / network / findings / scripts / quarantine）。
2. 逆向工具**常驻外部目录** `E:\vibe coding\Ghidra\tools`，本项目**只引用不复制**：路径写进 `reverse/00-toolbox/tools.lock.json`（`policy: EXTERNAL-ONLY`），由脚本解析。
3. 项目里**不得出现**任何工具二进制（exe/dll/jar/so/apk/zip/...）；由 `verify-structure.ps1` 的 `no-tool-copy` 检查硬挡。
4. 逆向**不等于**自由发挥：产出只走 `RE-*` 任务卡 → 证据 → `FIND-*` 结论 → `DEC-*` → `main/`。

## 为什么单独成区，而不是塞进 toolchain/

| 方案 | 结论 | 理由 |
| --- | --- | --- |
| 放 `toolchain/` | 否决 | toolchain 的语义是「构建/测试/备份」，可复制、可分发；逆向区的语义是「取证」，产物含样本与第三方二进制特征，性质完全不同 |
| 放 `opensource/` | 否决 | 那是只读参考源码区，不承载工具体验与结论 |
| **独立 `reverse/`** | **采纳** | 隔离样本与工具引用；结论有唯一出口（`50-findings`）；与 `tests/40-unknown-behavior` 天然衔接 |

## 为什么不复制工具（这是本条的核心）

- **体积与更新**：Ghidra 发行包 ~400MB，复制一份等于把版本治理变成两套。
- **许可与责任**：工具是第三方的，复制进仓库会让「谁负责修」变模糊。
- **可复现性**：路径 + 版本 + 校验值（写入 lock）比复制副本更可追溯；副本反而会悄悄过期。
- **污染控制**：工具目录一旦被写进项目文件（工程库、日志、抓包），就再也说不清哪个是上游、哪个是我们的。

## 代价与对策

| 代价 | 对策 |
| --- | --- |
| 换机/换盘后路径失效 | `re-doctor.ps1` 逐项体检；`-ToolRoot` 可覆盖；lock 里记绝对路径 |
| 工具版本漂移 | lock 记录版本；`re-doctor` 每次输出实际版本，与 lock 对照 |
| 有人图省事直接复制 | 门禁 `no-tool-copy` + AGENT.md 禁止项 |

## 复发信号

- 仓库里出现 `.jar` / `.exe` / `node_modules` 里的原生模块副本。
- `reverse/` 里出现「临时解包目录」并被打包进提交。
- 有人把 `GHIDRA_INSTALL_DIR` 指向仓库内部。
