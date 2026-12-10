# SOL-0001 正确的只读 ACL 方案：显式 mask + 排除 .git

- **编号**：SOL-0001 ｜ **类型**：处理方法 ｜ **日期**：2026-11-09 ｜ **修复**：[ERR-0001](../20-errors/ERR-0001-icacls-deny-synchronize.md)
- **关键词（tags）**：acl, readonly, dotnet, mask, git

## 目标

让 `opensource/` 满足三个条件：

1. 不能修改、不能删除（含新建文件）；
2. **仍然可读**（读代码是它存在的意义）；
3. `.git` 保持可写，让 `git log/show/status` 正常工作。

## 做法

放弃 `icacls /deny` 的简写权限，直接用 .NET ACL API 构造 mask：

```powershell
$mask = [System.Security.AccessControl.FileSystemRights]"Write, Delete, DeleteSubdirectoriesAndFiles"
$rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
    $identityName, $mask,
    [System.Security.AccessControl.InheritanceFlags]"ContainerInherit, ObjectInherit",
    [System.Security.AccessControl.PropagationFlags]"None",
    [System.Security.AccessControl.AccessControlType]"Deny")
$acl = Get-Acl -LiteralPath $path
$acl.AddAccessRule($rule)
Set-Acl -LiteralPath $path -AclObject $acl
```

要点：

- **不要**出现 `Synchronize`（会拒绝所有句柄打开 → 连读都不行）。
- **不要**用简写 `W`（会带 READ_CONTROL + SYNCHRONIZE）。
- 只对仓库的**顶层条目**加 deny（继承下去），跳过 `.git` → 一次操作覆盖整棵树，且 git 元数据可写。
- 解除保护用 `icacls <dir> /remove:d <user> /T`（兼容早期用 icacls 写入的脏 ACE）。

## 完整流程（本项目）

```powershell
# 加保护
pwsh -File toolchain/scripts/protect-opensource.ps1 -Mode protect
# 校验（必须同时满足：不可写 + 可读 + git 正常 + 工作树干净）
pwsh -File toolchain/scripts/protect-opensource.ps1 -Mode check
# 需要更新上游时
pwsh -File toolchain/scripts/protect-opensource.ps1 -Mode unprotect
git -C opensource/lx-music-desktop pull
pwsh -File toolchain/scripts/protect-opensource.ps1 -Mode protect
```

## 验收标准（缺一不可）

| 检查 | 期望 |
| --- | --- |
| 在受保护目录新建文件 | 失败（UnauthorizedAccessException） |
| 读取 `package.json` | 成功 |
| 删除受保护文件 | 失败 |
| `git -C <repo> log --oneline -1` | 成功 |
| `git -C <repo> status --porcelain` | 空（clean） |

最后一行的意义：如果只读保护把读权限也锁掉了，`status` 会把每个文件报成 ` D`。**「clean」是保护正确的重要证据**，不要忽略。
