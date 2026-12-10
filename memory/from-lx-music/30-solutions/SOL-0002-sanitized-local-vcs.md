# SOL-0002 本地脱敏版本快照：bare 仓库 + 强制 sanitize

- **编号**：SOL-0002 ｜ **类型**：处理方法 ｜ **日期**：2026-11-09 ｜ **关联**：TASK-0001
- **关键词（tags）**：backup, snapshot, sanitize, git, bare

## 要解决的问题

GitHub 推送会因为网络、限流、仓库状态、账号问题而失败。**版本控制不能因为远端不可用而停止**，否则一次失败就可能丢掉一天的工作。

## 结构

```
backup/versions/
├─ lx-music-local.git/   裸仓库，充当本地 "origin"（含完整历史与 tag）
├─ _work/tree/           快照暂存工作树（git-ignored，可随时删）
└─ snapshots/            每次快照的清单（commit / tag / 文件数 / 体积）
```

## 流程（对齐 GitHub 习惯）

```
组装工作树 → 强制脱敏（rewrite）→ 复检（verify）→ 私密区泄漏检查
        → git add/commit → tag snap-<yyyyMMdd-HHmmss> → push 到本地 bare
```

一条命令：

```powershell
pwsh -File toolchain/scripts/backup-snapshot.ps1 -Label "m1-skeleton"
```

## 关键设计决定

1. **快照前脱敏，而不是快照后清理**：`backup-snapshot.ps1` 内部先调 `sanitize.ps1` 改写，再跑一次 `-CheckOnly` 复检；任一 HIGH 命中直接 `throw`，不落盘。
2. **规则外置**：`toolchain/templates/sanitize-rules.json`，新增平台字段（Cookie、uin、token）只改规则不改脚本。
3. **不读私密区**：脚本只复制 `main/ docs/ memory/ toolchain/{scripts,templates,hooks}` 和根文档，`backup/private/` 从不在复制清单里；另有泄漏检查兜底。
4. **bare 仓库而不是普通仓库**：避免「备份目录里又出现一个工作树互相污染」；检索历史用 `git --git-dir=... log`。
5. **tag 化**：每个快照一个 `snap-*` tag，回滚点明确，不依赖记 commit hash。

## 恢复/比对

```powershell
# 看历史
git --git-dir=backup/versions/lx-music-local.git log --oneline --decorate
# 看某个快照改了什么
git --git-dir=backup/versions/lx-music-local.git show snap-20261109-203000 --stat
# 导出到临时目录比对
git --git-dir=backup/versions/lx-music-local.git --work-tree=_work/checkout checkout snap-20261109-203000 -- .
```

## 边界

- 这不是「远端备份」：硬盘坏了它就没了。它的职责是**版本连续性**，不是**异地容灾**。
- 私密区不参与快照（不脱敏就备份等于把密钥写进历史，历史是很难真正删除的）。
