# 转型归档方案（Arc plan）

> 制定：2026-11-27 ｜ 状态：**待用户确认后执行**
> 背景：项目转型、全面推翻改向。已有资产归档，删除不必要部分。

---

## 0. 总量现状

| 分区 | 文件 | 体积 |
| --- | --- | --- |
| reverse | 547248 | **5998 MB** |
| main | 42255 | **686 MB** |
| tests | 3223 | 172 MB |
| opensource | 3240 | 57 MB |
| restore | 521 | 49 MB |
| backup | 1839 | 35 MB |
| 其余 | ~200 | 1 MB |
| **合计** | **598511** | **6998 MB** |

---

## 1. 保留（KEEP）—— 你明确要求的四类

### K1 五项文档（不可动）

| 文件 | 行数 |
| --- | --- |
| `CLAUDE.md` | 项目宪法 |
| `AGENT.md` | 协作规范 |
| `docs/PRD.md` | 493 |
| `docs/TRD.md` | 1977 |
| `docs/ARD.md` | 668 |

### K2 项目架构文档（`docs/` 其余 9 份）

| 文件 | 行数 | 性质 |
| --- | --- | --- |
| `PIXEL-FIDELITY-PROTOCOL.md` | 350 | 架构方法论 |
| `overview.md` | 191 | 架构总览 |
| `module-map.md` | 82 | 模块地图 |
| `data-model.md` | 146 | 数据模型 |
| `ipc-contract.md` | 156 | IPC 契约 |
| `SPEC-QQMUSIC.md` | 297 | UI 规格 |
| `PROTO-001-desc-without-reference.md` | 107 | 协议 |
| `DECISION-QUEUE.md` | 80 | 决策队列 |
| `QUALITY-REPORT.md` | 156 | 质量报告 |
| `deviation-report.md` | 107 | 偏离报告 |
| `lx-android-architecture.md` | 383 | 落雪架构取证 |

### K3 经验记忆（`memory/` 全部 88 文件）

| 子区 | 数量 |
| --- | --- |
| `00-index` | 1 |
| `10-experience` | 47（EXP 系列） |
| `20-errors` | 16（ERR 系列） |
| `30-solutions` | 3 |
| `40-decisions` | 14 |
| `50-tasks` | 6 |

### K4 已有资产（本次转型的核心价值）

| 资产 | 位置 | 体积 | 说明 |
| --- | --- | --- | --- |
| **播放页四路规格** | `tests/80-refactor-lab/specs/` | 122 KB | 1683 行，A 级不可再生 |
| 四路资产评估 | `tests/80-refactor-lab/audit/reverse/` | 200 KB | 1719 行 |
| 资产登记 | `tests/80-refactor-lab/ASSETS.md` | 70 行 | — |
| 代码基线 | `tests/80-refactor-lab/baseline/` | 0.76 MB | 102 文件 |
| 逆向结论 | `reverse/50-findings/` | 0.1 MB | 25 份，2076 行 |
| 逆向子区文档 | `reverse/{00,10,20,30,40,60}` | ~0.3 MB | 58 文件 |
| 样本评估卡 | `reverse/71~75-*` | 0.3 MB | 44 文件 |

### K5 工具链与契约（转型后仍要用）

| 项 | 位置 |
| --- | --- |
| 门禁脚本 | `toolchain/scripts/` |
| 契约定义 | `main/contracts/` |
| 构建工具 | `tools/` |
| 核心引擎 | `main/core-ts/` + `main/core-kotlin/` + `main/src/core/` |

---

## 2. 删除（DELETE）—— 不必要

| # | 目标 | 体积 | 依据 |
| --- | --- | --- | --- |
| D1 | `reverse/90-quarantine/` | **5997 MB** | 6.7GB 样本，转型后不再需要；可按需重新获取 |
| D2 | `main/shell-win/node_modules/` | **369 MB** | 依赖，可 `npm i` 重建 |
| D3 | `tests/_reports/` 历史快照 | **165 MB** | 400+ 个历史测试报告，已过期 |
| D4 | `restore/74-windows-netease/` | **48 MB** | 解包的 JS 产物 |
| D5 | `opensource/` | 57 MB | 开源参考，可重新 clone |
| D6 | `backup/versions/_work/` | 35 MB | 历史快照 |
| D7 | `main/src/vendor/` | **290 MB** | 落雪上游源码，转型后不再适配 |
| D8 | `main/shell-android/` 构建产物 | 21 MB | apk/build 缓存 |
| D9 | `main/pkgs/` 子应用包 | 0.3 MB | 旧形态（四模式），转型后推翻 |
|
**预计释放：约 6.9 GB / 59 万文件**

---

## 3. 需要你裁决的（AMBIGUOUS）

这些我**不擅自决定**：

| # | 项 | 问题 |
| --- | --- | --- |
| A1 | `main/core-ts/` + `core-kotlin/` + `src/core/` | 核心引擎要留吗？转型后是否复用？ |
| A2 | `main/src/vendor/`（落雪 290MB） | 转型还做落雪音源吗？ |
| A3 | `main/shell-win/` + `shell-android/` 源码 | 双端外壳要留吗？ |
| A4 | `tests/` 其余子区（00~70） | 旧测试要不要留？ |
| A5 | `restore/` 71/72/73/75 | 4 个空壳目录（各 4 文件） |
| A6 | `reverse/90-quarantine/dynamic` + `samples` | 6.6MB + 690MB 小样本 |

---

## 4. 执行顺序（确认后）

```
1. 建归档区 backup/versions/archive-2026-11-27/
2. 把 K4 资产 + K3 记忆 + K1/K2 文档 复制进去（保险）
3. 逐项删除 D1~D9
4. 更新五项文档：转型说明 + 新方向占位
5. 跑门禁验证未破坏
```

**先归档再删除，任何一步可回滚。**
