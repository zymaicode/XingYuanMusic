# DEC-0003 以 lx-music 系实现作为参考而非基底

- **编号**：DEC-0003 ｜ **类型**：决策 ｜ **日期**：2026-11-09 ｜ **状态**：已采纳 ｜ **关联**：TASK-0001
- **关键词（tags）**：lx-music, reference, license, fork

## 决策

`opensource/lx-music-desktop` 与 `opensource/lx-music-mobile` 作为**只读参考实现**收录：

- 用于学习其音源接口约定、播放/歌词/下载流程、跨端数据结构；
- **不**作为本项目的代码基底（不 fork 后直接改，不整仓复制）；
- 需要具体文件时，**复制**到 `main/` 并登记来源。

## 锁定版本

| 仓库 | 分支 | commit | 说明 |
| --- | --- | --- | --- |
| lx-music-desktop | master | `323e4ba`（v2.12.6） | Electron 42 + Vue 3 桌面端 |
| lx-music-mobile | master | `0669d1b`（v1.9.2） | React Native 移动端 |

实际值以 `opensource/repos.lock.json` 为准（由 `bootstrap-opensource.ps1` 生成）。

## 理由

1. **责任清晰**：参考实现的问题不归我们修，我们的代码也不受上游 breaking change 影响。
2. **许可可控**：复制少量文件并在注释中标注来源与许可，比整仓分叉更容易解释与维护。
3. **避免版本泥潭**：上游迭代快，整仓分叉会在几周内积累大量无意义的 diff。

## 约束

- 复制文件必须标注：来源仓库、commit、license、原始路径。
- 分叉后不自动跟随上游；同步 = 一次显式的、经过测试的改动。
- 严禁在 `opensource/` 内安装依赖、生成 lockfile、切分支、跑构建。
