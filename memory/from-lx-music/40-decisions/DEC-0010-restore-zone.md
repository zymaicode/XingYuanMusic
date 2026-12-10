# DEC-0010 —— 源码还原区用 junction + 三档标注，不复制反编译树

- **日期**：2026-11-11 ｜ **决策者**：Lead ｜ **关联**：T-061 / CLAUDE.md v1.3.0

## 背景

用户要求“各路并行还原源码”，但五个目标的反编译树合计 227,259 文件 / 1.8 GB。如果复制进 `restore/`：
1. 磁盘直接翻倍；2. 后续 quarantine 更新会与副本漂移；3. 与“避免中间产物堆积”的要求冲突。

## 决策

1. `restore/<target>/src` 用 **NTFS junction** 指向 `reverse/90-quarantine/<target>/<tree>`，零复制；
2. 每个目标必须有 `SOURCE.md`，用**三档**标注：A 真实（反编译可得）/ B 等效（契约等价实现）/ C 不可得（只有二进制）；
3. 等效件集中在 `restore/_shared/equiv/`，主代码区已有的等效实现只在 `MAP.md` 里索引，**不复制代码**；
4. `restore-build.ps1` 幂等：重复运行只重建 junction 与 SOURCE.md。

## 后果

- 好处：磁盘零增长、单一事实源、可随时重建；
- 代价：在 `restore/` 内编辑等同改原件（已在 README 与 SOURCE.md 双处警告）；跨机器迁移需重新建 junction（脚本已支持）。