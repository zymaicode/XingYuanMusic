# ERR-0006 pwsh -File 会把 --flag 形态的参数拆坏

- **编号**：ERR-0006 ｜ **类型**：错误点 ｜ **日期**：2026-11-09 ｜ **关联**：T-028
- **关键词（tags）**：powershell, cli, args, dash, file-invocation

## 症状

```powershell
pwsh -NoProfile -File re-run.ps1 rea -Extra "--version"
```

脚本内打印的命令行看起来完全正确：

```
CMD: %USERPROFILE%\npm\rea.cmd --version
```

但被调 CLI 收到的却是 `-` 一个字符（`$Extra` 实际值 = `-`），报 `'-' is not a command`。

## 根因

`pwsh -File` 把命令行交给脚本时，**二次解析**：`--version` 中的 `--` 被当作「参数结束」标记，剩余部分再按参数语法切分，最终落到 `[string[]]$Extra` 里的值已经被破坏（只剩 `-`）。

同一调用在 `pwsh -Command "& '<script>' rea -Extra @('--version')"` 下正常——因为参数由 PowerShell 直接绑定，不经那层字符串重解析。

## 影响

- 所有「透传第三方 CLI 参数」的封装脚本都会中招，尤其是 `--long-flag` 形态（Ghidra、jadx、frida 普遍如此）。
- 失败信息由目标 CLI 给出，容易误判为工具/版本问题。

## 处理方法

1. **提供固定动作**，让用户不必传 `--flag`：本项目 `re-run.ps1` 增加了 `rea-version`、`rea-doctor` 两个不需要额外参数的动作。
2. **参数守卫**：检测到 `$Extra` 里出现 `-` 或 `--` 时直接 `throw`，并给出正确写法：

```powershell
pwsh -NoProfile -Command "& 'reverse/00-toolbox/re-run.ps1' rea -Extra @('analyze','TARGET','--provider','ghidra')"
```

3. 文档里同时给出「能跑」与「不能跑」两种写法，避免下一个人重复踩。

## 复发信号

- 用一个封装脚本转发另一个 CLI 的长参数。
- 用户报告「我明明传了 `--xxx`，工具却说找不到命令」。
