# MEMORY 索引

> 按任务点记录的经验、错误、决策。每条可检索。

---

## 编号规则

| 前缀 | 含义 |
| --- | --- |
| `ERR-` | 错误点（踩过的坑） |
| `SOL-` | 处理方法（针对具体 ERR） |
| `EXP-` | 经验（正向总结） |
| `DEC-` | 决策（为什么这么做） |
| `TASK-` | 任务点（复杂任务的拆解） |
| `LESSON-` | 教训（通用方法论） |

---

## errors（错误点）

| 编号 | 标题 | 严重度 | 关键点 |
| --- | --- | --- | --- |
| [ERR-0001](errors/ERR-0001-gradle-daemon-oom.md) | Gradle daemon OOM | 高 | `-Xmx8G` 改 `-Xmx3G` |
| [ERR-0002](errors/ERR-0002-lyric-platform-mismatch.md) | 歌词桥接硬编码平台 | 高 | `source` 必须与 `musicInfo` 同平台 |
| [ERR-0003](errors/ERR-0003-rust-lazy-load-timing.md) | Rust 加载依赖业务数据 | 中 | 惰性加载不能依赖数据路径 |
| [ERR-0004](errors/ERR-0004-android-strip-symbols.md) | strip 剥掉 FFI 符号 | 高 | 用 `--strip-debug` 不是 `--strip-unneeded` |
| [ERR-0005](errors/ERR-0005-process-log-confusion.md) | 新旧进程日志混淆 | 低 | 排查前先确认 PID 和前台包 |
| [ERR-0006](errors/ERR-0006-validator-too-strict.md) | 校验规则误杀混淆脚本 | 高 | 混淆是常态，校验要宽松 |
| [ERR-0007](errors/ERR-0007-doc-claims-nonexistent-switch.md) | 文档里的开关代码中不存在 | 中 | 可执行命令必须实测；跨文档引用不是验证 |

---

## lessons（通用教训）

| 编号 | 标题 | 关键点 |
| --- | --- | --- |
| [LESSON-0001](lessons/LESSON-0001-verification-beats-implementation.md) | 验证比实现更容易发现问题 | 从零状态 + 全组合 + 底层状态 |
| [LESSON-0002](lessons/LESSON-0002-luoxue-capability-boundary.md) | 落雪的能力边界 | 音源能力 → 落雪；平台业务 → 酷狗 |

---

## decisions（决策）

| 编号 | 标题 | 关键点 |
| --- | --- | --- |
| [DEC-0001](decisions/DEC-0001-rust-migration-scope.md) | Rust 迁移只做治理层 | 不做 UI、不做内核；用 C FFI |
| [DEC-0002](decisions/DEC-0002-md3music-fork.md) | md3Music 以 fork 维护，不搬 main-code | 同树编译 + 上游可 diff；铁律 2 附三条约束 |
| [DEC-0003](decisions/DEC-0003-kugou-home-retained.md) | 首页发现页保留酷狗接口 | 落雪无推荐/榜单接口；酷狗只供展示，不参与播放决策 |

---

## 按关键词检索

### 落雪相关

| 关键词 | 记录 |
| --- | --- |
| 平台错配 | ERR-0002 |
| 能力边界 | LESSON-0002 |
| action not support | ERR-0002 |
| getLeaderboard 缺失 | LESSON-0002 |
| 歌单 ID 不兼容 | LESSON-0002 |
| 首页酷狗依赖 | DEC-0003 |
| 推荐/榜单无接口 | DEC-0003 |

### Rust 相关

| 关键词 | 记录 |
| --- | --- |
| strip 符号丢失 | ERR-0004 |
| 惰性加载时机 | ERR-0003 |
| 迁移范围 | DEC-0001 |
| kill switch | DEC-0001, ERR-0003 |
| 交叉编译 | ERR-0004 |

### 工程结构

| 关键词 | 记录 |
| --- | --- |
| 分区契约 | DEC-0002 |
| main-code 为空 | DEC-0002 |
| md3Music fork / [XY] 标记 | DEC-0002 |
| open-source 能否改 | DEC-0002 |

### 调试方法

| 关键词 | 记录 |
| --- | --- |
| 验证方法 | LESSON-0001 |
| 进程混淆 | ERR-0005 |
| 日志误导 | ERR-0005, LESSON-0001 |
| UI 误报 | LESSON-0001 |

### 构建环境

| 关键词 | 记录 |
| --- | --- |
| Gradle OOM | ERR-0001 |
| Android NDK | ERR-0004 |
| llvm-strip | ERR-0004 |

---

## 快速命令

```powershell
# 按关键词搜索
Get-ChildItem memory -Recurse -File -Filter '*.md' | Select-String '歌词'

# 按编号查
Get-Content memory/errors/ERR-0002-lyric-platform-mismatch.md
```

## 导入的经验（上一轮项目）

[`from-lx-music/`](from-lx-music/) —— 90 条来自 LX Music 那轮的经验/错误/决策，
只取教训不取做法，详见其 [README](from-lx-music/README.md)。
