# ERR-0004 用绝对路径做排除/匹配，一次踩两个坑

- **编号**：ERR-0004 ｜ **类型**：错误点 ｜ **日期**：2026-11-09 ｜ **关联**：TASK-0001
- **关键词（tags）**：path, relative, absolute, exclude, false-positive, sanitize

## 症状

备份快照脚本 `backup-snapshot.ps1` 连爆两个「反直觉」问题：

1. 脱敏阶段：`scanned : 0 file(s)` —— 明明暂存树里有 28 个文本文件，一个都没扫到。
2. 泄漏检查：暂存树里**每一个文件**都被判定为 `backup/private` 泄漏，包括 `CLAUDE.md` 和 `.git`。

## 根因

两处都用了**绝对路径**做判断，而暂存树本身位于 `backup/versions/_work/tree`：

| 位置 | 写法 | 后果 |
| --- | --- | --- |
| 排除目录 | 把 `$_.FullName` 按分隔符切开，看是否含 `_work` | 绝对路径里天然含 `backup\versions\_work\...` → **所有文件都被排除**，扫描数归零 |
| 泄漏检查 | `$_.FullName -match '[\\/]backup[\\/](private\|versions)[\\/]'` | 路径前缀就带 `backup/versions/` → **所有文件都命中**，全部误报 |

关键点：**这两个 bug 恰好互相掩盖**——扫描数为 0，所以「没发现敏感信息」看起来是正常的；泄漏检查则把快照直接拦死。如果泄漏检查先修好，脱敏的 0 扫描就会被误认为「干净」而放行。

## 影响

- 最危险的一种：**脱敏静默失效**。备份「成功」了，但没脱敏，历史里留下密钥。
- 排查成本高：报错看起来是「备份区里混进了私密内容」，方向完全相反。

## 处理方法

**一切排除/匹配都基于「相对于扫描根的路径」，不要碰绝对路径。**

```powershell
$scanRoot = (Get-Item -LiteralPath $Path).FullName.TrimEnd('\','/')
$relPath  = $_.FullName.Substring($scanRoot.Length).TrimStart('\','/')
$segments = $relPath -split '[\\/]'
```

泄漏检查同理：

```powershell
$rel = $_.FullName.Substring($treeRoot.Length).TrimStart('\','/')
$rel -match '^(backup|secrets)([\\/]|$)'
```

## 复发信号

- 扫描/统计类脚本输出 `0` 或「全部命中」这类极端值 —— 先怀疑路径基准错了，别急着相信结论。
- 任何 `-match` 里出现绝对路径片段（盘符、`Users`、项目根目录名）。
- 脱敏/备份流程必须**双证据**：改写阶段报告 `scanned > 0`，复检阶段再验一次；`scanned == 0` 应当被视为失败而不是通过。
