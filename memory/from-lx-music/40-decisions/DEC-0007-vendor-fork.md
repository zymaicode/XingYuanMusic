# DEC-0007 两端源码整树复制进 main/src/vendor（冻结分叉）

- **编号**：DEC-0007 ｜ **类型**：决策 ｜ **日期**：2026-11-09 ｜ **状态**：已采纳 ｜ **关联**：T-038 / CLAUDE.md 铁律 3
- **关键词（tags）**：vendor, fork, copy, license, frozen, provenance

## 决策

把 `opensource/` 的两个上游项目**整树复制**到主代码区，作为冻结分叉：

| 目标 | 上游 | commit | 文件 | 体积 | 许可 |
| --- | --- | --- | --- | --- | --- |
| `main/src/vendor/lx-music-desktop` | lyswhut/lx-music-desktop | `323e4ba`（v2.12.6） | 812 | 15.57 MB | Apache-2.0 |
| `main/src/vendor/lx-music-mobile` | lyswhut/lx-music-mobile | `0669d1b`（v1.9.2） | 749 | 6.38 MB | Apache-2.0 |

导入只由 `toolchain/scripts/vendor-import.ps1` 执行，产 `PROVENANCE.md`（每个仓库）+ `PROVENANCE.json`（总台账）。

## 备选与否决理由

| 方案 | 结论 | 理由 |
| --- | --- | --- |
| 继续只读引用 `opensource/` | 否决 | 该区被根仓库忽略、且物理只读；构建/测试不能依赖不在版本控制里的目录 |
| git submodule | 否决 | 要改就得 fork，fork 后子模块语义失效；两套历史叠加，协作成本高 |
| 软链 / 目录联接 | 否决 | 跨机失效、git 不跟踪、Windows 权限方案下极易断裂 |
| 只复制需要的文件 | 否决（现阶段） | 先不知道要哪些；部分复制会让人误以为"其余部分不存在"，反而重复踩坑 |
| **整树复制 + 冻结** | **采纳** | 一次把契约、数据模型、IPC、脚本引擎约定全部握在手里；责任边界一次性转移清楚 |

## 硬约束（写进 PROVENANCE 与 CLAUDE.md）

1. **冻结**：不改 vendor 内上游代码。改造写在 `main/src/` 包装层或 `main/packages/` 分叉包，并在 `memory/DEC-` 登记。
2. **排除二进制**：`.node/.exe/.dll/.jar/.so/.a/.dylib/.apk/.pdb/.msi/.zip/.7z/.tar/.gz` 与 `.git/node_modules/dist/build/out/coverage/release/.cache` 一律不复制（源仓库里命中 5 + 1 个编译产物）。
3. **可追溯**：结构门禁 `vendor-provenance` 校验每个分叉都有 `PROVENANCE.md`（含 commit 与许可）且总台账存在。
4. **降噪**：`.gitattributes` 标 `linguist-vendored -diff`，避免语言统计与 diff 被上游代码淹没。

## 代价

| 代价 | 量化 | 缓解 |
| --- | --- | --- |
| 仓库变大 | +1561 文件 / +21.95 MB | 排除二进制；不复制历史（`.git` 12.5 MB 未入） |
| 上游安全修复不会自动进来 | 每次都要人工同步 | 导入脚本记录 commit；`docs/ARD.md` 设定期复查任务 |
| 容易"顺手改 vendor" | 违反冻结 | 门禁 + PROVENANCE 明确写死规则；审查 diff 时 vendor 不显示（-diff）反而提醒"这里本不该有改动" |

## 复发信号

- `main/src/vendor/**` 出现在`git status` 的修改列表里（说明有人在改上游代码）。
- `PROVENANCE.json` 的记录与目录实际文件数对不上（说明有人手工塞/删文件）。
- 构建脚本里出现 `../opensource/` 之类的跨区引用。
