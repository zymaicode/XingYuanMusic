# DEC-0004 测试口径分两阶段：M0 用 node --test，M1 之后才谈 vitest

- **编号**：DEC-0004 ｜ **类型**：决策 ｜ **日期**：2026-11-09 ｜ **状态**：已采纳 ｜ **关联**：TASK-0001 / TRD §15
- **关键词（tags）**：test, runner, node-test, vitest, fixture, gate

## 背景

TRD §15 最初按目标架构写：依赖声明在 `main/package.json`，用例引用 `main/src`，运行器用 vitest + Playwright。

但 M0 结束时 `main/` 还是空骨架——没有 package.json、没有源码。此时如果坚持「用 vitest 跑测试」，结果是**测试根本跑不起来，门禁永远处于「无报告 → 阻断」状态**，规矩当场失效。

## 决策

测试体系分两阶段，**文档必须同时写明两阶段，不能把目标态写成既成事实**。

| 阶段 | 运行器 | 被测对象 | 依赖 | `-Suite` 取值 |
| --- | --- | --- | --- | --- |
| **M0/M1 现状（已落地）** | `node --test`（经 `run-tests.ps1` 封装） | `tests/_fixtures/src/*.mjs` 替身实现 | 零第三方依赖 | 子区目录名：`00-unit` … `90-sandbox`、`all` |
| **M1 之后（目标态）** | 待定（vitest / Playwright 需另行决策） | `main/src` 真实实现 | `main/package.json` | 同上，映射到 npm scripts |

两种阶段的**对外契约完全一致**（这是关键）：

- 入口：`pwsh -File toolchain/scripts/run-tests.ps1 -Suite <子区|all>`
- 报告：`tests/_reports/<yyyyMMdd-HHmm>/report.json`（schema 固定）
- 退出码：`0` = 全 PASS；非 0 = 有 FAIL/BLOCKED
- 门禁：`test-gate.ps1` 只读报告，不关心用哪个运行器

也就是说：**换运行器不换契约**，M1 迁移时门禁与报告格式零改动。

## 为什么不让 tests/ 直接引 main/src

M0 的 `main/src` 尚不存在，直接引用会让所有用例立刻变红，逼着人去「先把实现写出来再说」——这正是铁律 1（未知必测）要防的反向操作。用替身（`_fixtures`）先把**契约**钉死：字段怎么归一、缺失怎么回落、超时怎么隔离。实现出来时对着契约写，而不是反过来。

## 迁移触发条件

M1 的 T-009/T-010 完成、`main/` 有可导入模块后：

1. 用例改为 import `main/src`；`_fixtures` 只保留作为「对照实现」用于契约回归。
2. 是否引入 vitest/Playwright → 单独记一条 DEC，说明理由（否则保持 node --test）。
3. TRD §15 同步更新，ARD 记迁移任务。

## 反模式

- 先把 vitest 写进文档，然后因为跑不起来而把门禁注释掉。
- 为了「看起来在测真代码」，让用例 import 一个还没实现的模块并用 mock 假装它存在。
