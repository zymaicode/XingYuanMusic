# TASK-0003 把两端源码导入主代码区（冻结分叉）

- **编号**：TASK-0003 ｜ **类型**：任务点 ｜ **日期**：2026-11-09 ｜ **状态**：DONE
- **关键词（tags）**：vendor, import, fork, provenance, license
- **关联**：DEC-0007 / ARD T-038

## 做法

```powershell
pwsh -File toolchain/scripts/vendor-import.ps1 -Repo all -WhatIf   # 先看排除清单
pwsh -File toolchain/scripts/vendor-import.ps1 -Repo all -Force    # 再执行
```

脚本做五件事：读源仓库 HEAD → robocopy（排除目录/二进制）→ 自检「无编译产物泄漏」→ 写 `PROVENANCE.md` → 汇总 `PROVENANCE.json`。

## 结果

| 目标 | 文件 | 体积 | 排除产物 |
| --- | --- | --- | --- |
| `main/src/vendor/lx-music-desktop` | 812（含 PROVENANCE） | 15.57 MB | 5 |
| `main/src/vendor/lx-music-mobile` | 749 | 6.38 MB | 1 |

门禁：结构自检 13/13 PASS（新增 `vendor-provenance`）。

## 坑

0. **仓库通配规则会静默丢文件**：上游 `src/screens/.../isEnable.tsx.bak` 命中了根 `.gitignore` 的 `*.bak`，导致 vendor 实际可追踪 1564 而 PROVENANCE 记 750+813=1563+2。修：加 `!main/src/vendor/**/*.bak`，让冻结区文件数与台账严格一致（提交前用 `git ls-files -o --exclude-standard` 对比）。

1. 生成 PROVENANCE 时，把 Markdown 行内代码写成 `"…`no-tool-copy`…"` —— PowerShell 双引号里的反引号是**转义符**，`` `n `` 直接把内容变成换行，输出里那一行被截断成 "…结构门禁 
o-tool-copy…"。修：用 `$bt = [char]96` + `-f` 格式化，或全部改用单引号。
2. 排除二进制是必须的：desktop 的 `build-config/lib/` 带 5 个 `.node`，直接复制会让门禁 `no-tool-copy` 变红，并让仓库混入第三方编译产物。

## 结论

- 「整树复制 + 冻结」比 partial copy 更适合当前阶段：未知面太大，先握住全貌（DEC-0007）。
- 导入必须是**脚本化**的：手工复制无法复现、无法记录排除项、无法校验泄漏。
