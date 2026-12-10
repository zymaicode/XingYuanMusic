# EXP-0002 参考开源实现的正确姿势：只读 + 复制分叉

- **编号**：EXP-0002 ｜ **类型**：经验 ｜ **日期**：2026-11-09 ｜ **关联**：TASK-0001
- **关键词（tags）**：opensource, fork, reference, vendor, license

## 结论

参考别人的开源实现，只有两种状态是安全的：

- **完全不碰**（只读参考，用于读代码、抄思路、对齐接口约定）；
- **完全拥有**（复制进自己的仓库，从此自己维护，自己负责）。

危险的中间状态是「就地改一点」：既失去了上游可同步性，又让本地仓库变成无法解释的混合物。

## 本项目规则

1. `opensource/` 由 ACL 拒绝写入与删除（`protect-opensource.ps1`），物理上改不动。
2. 需要复用时，复制到 `main/packages/<name>/` 或 `main/src/vendor/<name>/`。
3. 复制处顶部注释固定四要素：**来源仓库 / commit / license / 原始路径**。
4. 在 `memory/40-decisions/` 写 `DEC-` 记录：为什么分叉、后续如何维护、与上游的关系。
5. 分叉后不再自动跟随上游；需要同步时，人工比对后作为一次独立改动提交。

## 为什么不用 git submodule

submodule 能锁定 commit，但解决不了「我要改」的问题：一旦要改就必须 fork，而 fork 之后与 submodule 的版本锁定语义冲突，协作成本反而更高。本项目采用「只读副本 + 显式复制分叉」，链路更短、责任更清晰。

## 复发信号

- 有人在 `opensource/` 里 `npm install`（会生成 node_modules 与 lockfile，属污染）。
- 有人在 `opensource/` 里 `git checkout` 切分支做实验。
- 主代码里出现 `require('../../opensource/...')` 这类跨区引用。
