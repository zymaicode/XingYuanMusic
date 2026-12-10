# ERR-0001 icacls 的 deny 会自动带上 Synchronize，把只读区锁成不可读

- **编号**：ERR-0001 ｜ **类型**：错误点 ｜ **日期**：2026-11-09 ｜ **关联**：TASK-0001
- **关键词（tags）**：acl, icacls, readonly, synchronize, opensource
- **处理方法**：[SOL-0001](../30-solutions/SOL-0001-readonly-acl.md)

## 症状

用 `icacls <dir> /deny "<user>:(OI)(CI)(W,D)"` 给只读区加保护后：

```
Get-Content package.json   -> Access to the path ... is denied
git rev-parse --short HEAD -> fatal: not a git repository
git status                 -> 每一行都是 " D <file>"（812 个文件全部显示为已删除）
```

即：**本该只能读的区域，变成了完全读不了**。更隐蔽的是 `git status` 不会报权限错误，而是静默把无法 stat 的文件当作已删除，极易误判为「仓库被清空」。

## 根因

`icacls` 在写 deny ACE 时会自动追加 `SYNCHRONIZE`（使用简单权限 `W` 时还会追加 `READ_CONTROL`）。实测得到的 ACL：

```
FileSystemRights : Write, Delete, Synchronize
```

而 **几乎每一次文件句柄打开都会请求 SYNCHRONIZE**（Windows 的同步 I/O 语义），deny 一旦包含它，等于拒绝了所有打开操作——读、stat、甚至目录枚举都一起挂掉。

## 影响

- 「只读保护」变成「不可用」，误以为克隆失败而重新下载。
- `git status` 的静默误报会让人以为需要 `git checkout .` 修复，从而在受保护区里执行写操作（此时会失败，进一步混淆）。
- 若脚本只检查「是否可写」，会**通过**这个有缺陷的状态——保护看起来生效了，其实把区域锁死了。

## 处理方法

见 SOL-0001：改用 `.NET` 的 `System.Security.AccessControl` 显式构造 mask（只含 `Write, Delete, DeleteSubdirectoriesAndFiles`），并排除 `.git`。

## 复发信号

1. 校验脚本必须**同时**检查「不可写」和「仍可读」，缺少任何一半都会漏掉这类缺陷。
2. 看到 `git status` 大量 ` D` 且工作树看起来正常 → 先查权限，不要先 checkout。
3. 任何 `icacls` 产生的 ACE，都用 `(Get-Acl).Access` 打印真实 mask 核对，不要相信命令行写法。

## 证据

```
deny ACE mask (icacls 版): FileSystemRights : Write, Delete, Synchronize
deny ACE mask (.NET 版)  : 仅 Write, Delete, DeleteSubdirectoriesAndFiles（无 Synchronize）
```
