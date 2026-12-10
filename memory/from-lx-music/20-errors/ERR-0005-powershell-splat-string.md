# ERR-0005 PowerShell 里对「字符串」用 @ 展开，会被按字符拆开

- **编号**：ERR-0005 ｜ **类型**：错误点 ｜ **日期**：2026-11-09 ｜ **关联**：T-028
- **关键词（tags）**：powershell, splatting, array, string, cli
- **处理方法**：声明 `[string[]]` 或显式 `@(...)` 包裹

## 症状

调用封装脚本把参数透传给 CLI：

```powershell
$cmdArgs = if ($Extra) { $Extra } else { @("--version") }
& $cmd "rea" @cmdArgs
```

结果目标 CLI 报：

```
'-' is not a command for 'rea'. Did you mean 'read-bytes'?
suggested: rea read-bytes read-bytes v e r s i o n
```

——参数 `--version` 被拆成了 `-` 和 `v e r s i o n` 逐字符传入。

## 根因

`if` **表达式返回的是标量字符串**（不是数组），而 PowerShell 的 `@` 展开（splatting）遇到标量字符串时按**可枚举序列**处理：字符串实现了 `IEnumerable<char>`，于是每个字符成为一个参数。

`$Extra` 只有一个元素时，`if` 的结果被压平为 `"string"`，类型信息丢失；只有多元素时才是 `Object[]`。

## 影响

- 参数被拆散，CLI 报"未知命令"，看起来像工具坏了或版本不兼容。
- 更危险的情形：只传一个样例路径给分析工具时会变成按字符拆，可能被误解析为多个目标。

## 处理方法

任选其一（推荐第一条）：

```powershell
[string[]]$cmdArgs = @()                 # 先声明类型
$cmdArgs = @($Extra)                     # 或显式数组包裹
& $cmd @cmdArgs
```

## 复发信号

- CLI 报错里出现被空格拆开的**单个单词的字母**（`v e r s i o n`）。
- 参数数量看起来比预期多很多。
- 脚本里出现 `$x = if (...) {...} else {...}` 之后直接 `@x` 展开。
