# DEC-0002 — md3Music 以 fork 形式维护，不搬进 main-code

- **决策时间**：2026-12-10
- **决策人**：YG
- **状态**：已生效（v0.1.0 即按此形态发布）
- **相关**：CLAUDE §6.1、铁律 2 例外条款、ARD 备忘 7.3-5

---

## 背景

CLAUDE §6 分区契约写的是：

| 分区 | 职责 |
| --- | --- |
| `main-code/` | 仅存放已通过测试的代码 |
| `open-source/` | 第三方开源项目，**只读** |

实际状况（2026-12-10 实测）：

| 事实 | 数据 |
| --- | --- |
| `main-code/` | **完全为空** |
| `open-source/md3Music/lib` | **672 个 Dart 文件被 git 跟踪**，其中含我方 `xy_*` 与 `[XY]` 标记改动 |
| 我方接入代码落点 | `lib/services/xy_bridge/`、`lib/services/xy_governance/`、`lib/services/xy_source/`、`lib/modules/xy_selfcheck/`、`lib/modules/lin_source/` |
| CI | 直接构建 `open-source/md3Music`（见 `.github/workflows/release.yml`） |

也就是说：**契约与现实的偏差是结构性的，不是一次疏忽**。需要一次显式决策。

---

## 决策

**md3Music 以 fork 形式维护在本仓库的 `open-source/md3Music/` 下，我方接入代码直接写入其中；`main-code/` 暂不启用。**

铁律 2（开源只读）对它开一个具名例外，但附三条约束。

---

## 理由

### 1. 「UI 零改动」要求同树编译

Flutter 的一个 app 只有一个 `lib/` 根。我方桥接层要调用外壳层的类型（`KugouSongDetail`、`Song`、`AudioPlayer` 封装），
拆到别的目录就得发布成 package 再依赖，等于给外壳加一层与上游无关的耦合。

### 2. 上游可增量同步

同树才能用 `git diff` / `merge` 看清「上游改了什么、我们改了什么」。
搬进 `main-code/` 的那一刻，上游同步就退化成手工比对 672 个文件。

### 3. 搬走不会更干净，只会更复杂

| 方案 | 后果 |
| --- | --- |
| **fork 在 open-source（采用）** | 一处代码、一条构建链、一个 CI |
| `main-code/` 放外壳副本人 | 两套外壳并存，改哪边都要同步；CI 要切目录；上游更新无从合并 |
| 抽成 Flutter 插件 | 外壳仍要改，且插件无法访问 app 内部类型 |

### 4. 迁移成本与实际收益不匹配

672 个 lib 文件 + `assets/` + `android/` 配置 + `tools/`，搬一次要重建全部相对导入与构建入口；
收益只有一个「目录名更符合契约」，不值。

---

## 约束（铁律 2 例外条款）

写入 `open-source/md3Music/` 的代码必须同时满足三条：

| # | 约束 | 检查方式 |
| --- | --- | --- |
| 1 | 只新增 `xy_*` 文件，或在既有文件用 `[XY]` 标记改动点 | `grep -rn '\[XY\]' lib/` 应能列出全部侵入点 |
| 2 | 不改变上游逻辑意图 | 改动点逐条评审；不重写上游函数、不删上游分支 |
| 3 | 可整体摘除（铁律 10） | 删 `xy_*` + 移除 `[XY]` 行 = 回到上游行为 |

品牌文案（46 处 MD3Music → 星缘音乐）与 `build.gradle.kts` 的 `applicationId`/`resValue` 属于**已批准的例外**，
依据是 PRD 的命名规范；技术标识（`MD3MusicSans` 字体族、`// MD3Music fork` 注释）不改。

---

## 后果

| 正面 | 负面 |
| --- | --- |
| 构建链唯一，CI 直接可用（10 分钟出 Release） | `open-source/` 的「只读」语义被稀释，新人会误判 |
| 上游 diff/merge 可行 | `main-code/` 空置，与契约字面不符 |
| 改动边界可用 `[XY]` 一次性枚举，可逆性可验证 | 仓库 6652 个跟踪文件中绝大多数是 `open-source/`，clone 体积偏大 |

**缓解**：

1. CLAUDE §6.1 明写「实际使用现状」与本 DEC 的指向，消除契约歧义。
2. 铁律 2 标题直接写「`md3Music` 唯一例外」，避免理解为「open-source 可以随便改」。
3. 每次提代码改动，用 `grep -rn '\[XY\]'` 自检侵入面。

---

## 什么情况下重新考虑

| 触发条件 | 届时的动作 |
| --- | --- |
| PC 端（EchoMusic）也要共用治理层 | 把**治理层**抽成独立 package（不是搬外壳），两侧各自依赖 |
| 上游 md3Music 变更频繁、冲突变多 | 把 `[XY]` 改动收敛成 patch 系列（`tools/patches/`），每次同步后重放 |
| 需要对外发布 SDK | 抽治理层 + 桥接层为包，外壳仍留在 fork |

---

## 验证证据

```powershell
# main-code 为空
Get-ChildItem main-code -Recurse -Force        # 无输出
# md3Music/lib 被跟踪的文件数
git ls-files 'open-source/md3Music/lib' | Measure-Object | % Count   # 672
# 我方改动面（示例）
git ls-files 'open-source/md3Music/lib/**/xy_*'
```
