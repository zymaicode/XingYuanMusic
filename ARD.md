# ARD — XY Music 进度与任务

> 版本 v0.4.27 ｜ 更新 2026-12-30 ｜ 对应已发布产品 **v0.6.0**
>
> 当前发布见 M86。历史任务保留当时状态，后续变更以新里程碑为准。
>
> 事实来源：git 提交（hash 见证据列）+ `testing/rust-migration/*REPORT.md` + `testing/lin-runtime/*REPORT.md`。
> M35 之后的里程碑编号为本轮补记时归并，此前未编号的提交按阶段归入。

## 1. 总目标分解

**总目标**：以落雪音源为内核、酷狗概念版为外壳，自研治理层，做双端音乐软件。

**细化路径**：PRD 定功能 → TRD 定方案 → testing 验证 → main-code 落地 → ARD 回写 → memory 沉淀

## 2. 里程碑

| 里程碑 | 内容 | 状态 |
| --- | --- | --- |
| **M0** | 建仓 + 五项文档 + 开源项目就位 | ✅ **已完成**（2026-12-02） |
| **M0.5** | **md3Music 原始构建跑通** | ✅ **已完成**（2026-12-02） |
| **M0.6** | **实机安装验证 + 包名隔离** | ✅ **已完成**（2026-12-02） |
| **M1** | **内核跑通（落雪六源在 Android 可调）** | ✅ **已完成**（2026-12-03） |
| **M2** | **治理层（健康度 + 候选池 + 调度）** | ✅ **已完成**（2026-12-03） |
| **M3** | **核心播放闭环（落雪源真实播放）** | ✅ **已完成**（2026-12-03） |
| M4 | 搜索 + 歌词接入落雪 | ✅ 已完成（2026-12-03） |
| M5 | 治理层持久化 + 冷却熔断 | ✅ 已完成（2026-12-03） |
| M6 | 多平台取址 + 歌单 + 治理层可视化 | ✅ 已完成（2026-12-04） |
| M7 | 并发抢答 + 音质降级 | ✅ 已完成（2026-12-04） |
| M8 | 源自愈 + Rust 子区立项 | ✅ 已完成（2026-12-04） |
| M9 | Rust 全 7 单元 + C FFI 桥接 | ✅ 已完成（2026-12-04） |
| M10 | Android 交叉编译 + 真机接入 + 动态批 | ✅ 已完成（2026-12-04） |
| M11 | 歌词补完（AM 播放页 + 车机） | ✅ 已完成（2026-12-04） |
| M12 | 系统化验证（发现并修复 2 个真实 bug） | ✅ 已完成（2026-12-04） |
| M13 | 能力边界补完验证（歌单不可接入 / 车机） | ✅ 已完成（2026-12-04） |
| M14 | 文档对齐 v0.2.0 | ✅ 已完成（2026-12-04） |
| M15 | memory 沉淀 + 搜索并发化 | ✅ 已完成（2026-12-04） |
| M16 | 流式搜索 | ✅ 已完成（2026-12-04） |
| M17 | 搜索磁盘缓存 | ✅ 已完成（2026-12-04） |
| M18 | ll music 对标 + URL 内容级探测 | ✅ 已完成（2026-12-04） |
| M19 | 格式守卫 + 歌曲×源负反馈 | ✅ 已完成（2026-12-04） |
| M20 | 解码主动探测 + 源脚本校验/网络护栏 | ✅ 已完成（2026-12-04） |
| M21 | 护栏落地 + 取链追踪 | ✅ 已完成（2026-12-04） |
| M22 | 启动性能 + trace title 修复 | ✅ 已完成（2026-12-05） |
| M23 | 音源导入管理 | ✅ 已完成（2026-12-05） |
| M24 | 歌单编辑页 + 搜索优化 + 诊断探针 | ✅ 已完成（2026-12-05） |
| M25 | 全面复用 ll music（55 文件 14712 行） | ✅ 已完成（2026-12-05） |
| M26 | 音源管理 UI 全量复用（6 页面 1936 行） | ✅ 已完成（2026-12-05） |
| M27 | 直链缓存 + playlist/search 页复用 | ✅ 已完成（2026-12-05） |
| M28 | modules 逐目录对齐 | ✅ 已完成（2026-12-05） |
| M29 | 54 文件判定（9 补 / 45 不补） | ✅ 已完成（2026-12-06） |
| M30 | 歌词偏移校准 + 账号切换清云缓存 | ✅ 已完成（2026-12-09） |
| M31 | 歌曲来源徽章 + 失败标记 | ✅ 已完成（2026-12-09） |
| M32 | 歌词两级确认 + 歌单导入页 | ✅ 已完成（2026-12-09） |
| M33 | 九项全部落地（编译 0 error） | ✅ 已完成（2026-12-09） |
| M34 | 歌词根因定位（shim 占位 + 导出缺口） | ✅ 已完成（2026-12-09） |
| M35 | 歌词全链路修复（真实 decodeKrc + 导出） | ✅ 已完成（2026-12-10） |
| M36 | P0 审计 + 纯单源收敛 | ✅ 已完成（2026-12-10） |
| M37 | 性能与可复现构建（缓存 TTL / bundle 流程） | ✅ 已完成（2026-12-10） |
| M38 | 发布工程（品牌 / 协议 / 诊断 / CI） | ✅ 已完成（2026-12-10） |
| M39 | **v0.1.0 公开上线** | ✅ **已完成**（2026-12-10） |
| M40 | **v0.1.1 稳定性版**（就绪闸门 / 缓存自愈 / 可诊断） | ✅ **已完成**（2026-12-10） |
| M41 | **v0.1.2 应用内更新**（镜像测速 / 分片下载 / APK 自检 / 系统安装器） | ✅ **已完成**（2026-12-10） |
| M42 | **v0.1.3 更新面板可用性**（Markdown 渲染 / 失败分类 / 灰化标记闭环） | ✅ **已完成**（2026-12-11） |
| M43 | **v0.1.4 修搜索误报**（关闭可播性预演着色） | ✅ **已完成**（2026-12-11） |
| M44 | **v0.1.5 更新体验**（断点续传 / 剩余时间 / 预演着色恢复） | ✅ **已完成**（2026-12-11） |
| M45 | **v0.1.6 直链缓存修复 + 更新内容上首页** | ✅ **已完成**（2026-12-11） |
| M46 | **v0.1.7 songId 必填防回归** | ✅ **已完成**（2026-12-11） |
| M47 | **v0.1.8 可选参数审计 + 歌词桥顺序修正** | ✅ **已完成**（2026-12-11） |
| M48 | **v0.1.9 音源生命周期**（更新覆盖 9 源 / 镜像回退 / 一键更新 / 结果可见） | ✅ **已完成**（2026-12-11） |
| M49 | **v0.1.10 取链指标**（P50/P90/成功率/最慢源） | ✅ **已完成**（2026-12-11） |
| M50 | **v0.1.11 自有应用图标**（替换上游 md3Music 图标） | ✅ **已完成**（2026-12-11） |
| M51 | **v0.1.12 图标定稿 + alias 自愈** | ✅ **已完成**（2026-12-11） |
| M52 | **v0.1.13 下载线路实时择优**（EWMA 评分 / 段级选线 / 可扩展抽象） | ✅ **已完成**（2026-12-11） |
| M53 | **v0.1.14 线路可见**（下载面板显示当前线路） | ✅ **已完成**（2026-12-11） |
| M54 | **v0.1.15 自动检查 + 后台下载保活 + 面板重构** | ✅ **已完成**（2026-12-11） |
| M55 | **v0.1.16 账号启用**（歌单按账号归属 / 游客歌单认领 / 歌单收藏需登录） | ✅ **已完成**（2026-12-11） |
| M56 | **v0.1.17 切断酷狗云端「我喜欢」同步** | ✅ **已完成**（2026-12-11） |
| M57 | **v0.1.18 歌单切本地**（列表/新建/详情 + 云端一次性只读导入） | ✅ **已完成**（2026-12-11） |
| M58 | **v0.1.19 与酷狗云端歌单双向不通**（5 个 API 门 + 关闭导入） | ✅ **已完成**（2026-12-11） |
| M59 | **v0.1.20 虚拟「我喜欢」**（收藏入口回归） | ✅ **已完成**（2026-12-12） |
| M60 | **v0.1.21 隐私上报与用户数据写入全部置空**（21 个接口） | ✅ **已完成**（2026-12-12） |
| M61 | **v0.1.22 加歌 / 关注歌手 / 收藏专辑本地化** | ✅ **已完成**（2026-12-12） |
| M62 | **v0.1.23 删歌/改名/一起听选歌本地化** | ✅ **已完成**（2026-12-12） |
| M63 | 歌单封面本地化（边缘） | ⏳ 待定 |
| M64 | **v0.1.24 结构化日志 + 自动上报** | ✅ **已完成**（2026-12-12） |
| M65 | **v0.1.25 下载线路用户自选 + Range 校验修复** | ✅ **已完成**（2026-12-12） |
| M66 | **v0.1.26 日志分析驱动的两个修复**（歌单缓存污染 / FM 并发爆炸） | ✅ **已完成**（2026-12-12） |
| M67 | **v0.1.27 埋点一次性铺开 + 构建提速** | ✅ **已完成**（2026-12-12） |
| M68 | **v0.1.28 显示缓存未失效修复** | ✅ **已完成**（2026-12-12） |
| M69 | **v0.1.29 歌单导入静默失败修复** | ✅ **已完成**（2026-12-12） |
| M70 | **v0.1.30 导入入口写酷狗云端修复** | ✅ **已完成**（2026-12-12） |
| M71 | **v0.1.31 启动预热音源 + 超时止损** | ✅ **已完成**（2026-12-13） |
| M72 | **v0.1.32 导入跳过探测 + 三处埋点失效修复** | ✅ **已完成**（2026-12-13） |
| M73 | **v0.1.33–v0.1.34 音质映射修复 + 自动音质档** | ✅ **已完成**（2026-12-13） |
| M74 | **v0.1.35 远程配置下发 + 自建音源镜像**（路线 A 落地） | ✅ **已完成**（2026-12-13） |
| M75 | **v0.1.36 远程配置与镜像埋点** | ✅ **已完成**（2026-12-13） |
| M76 | **v0.1.37–v0.1.42 Gitee 国内分发 + 双渠道发布 + 卡顿阈值接线** | ✅ **已完成**（2026-12-13） |
| M77 | **v0.1.43–v0.1.45 配置确认面板 + 冷启动检查 + 手动按钮 + 调试触发** | ✅ **已完成**（2026-12-13） |
| M78 | **v0.1.46–v0.1.48 搜索三 TAB 补齐（专辑/歌手/歌单）** | ✅ **已完成**（2026-12-13） |
| M79 | **v0.3.4 公告功能 + 冷启动源预热修复** | ✅ 已完成（2026-12-18） |
| M80 | **v0.3.5 后台更新自动弹窗 + 设置项整理** | ✅ 已完成（2026-12-18） |
| M81 | **musicdl B+C 双路接入**（快照、通用引擎/桥接、B 咪咕/5sing、C 上线；A 已删除） | 🟡 持续投入（2026-12-19） |
| M82 | **v0.5.0 网页 AI 指令 DSL 发布** | ✅ 已完成（2026-12-20） |
| M83 | **v0.5.1 日志审计修复与 QQ 源回退发布** | ✅ 已完成（2026-12-20） |
| M84 | **v0.5.2 AI 指令 DSL 可用性/扩展/埋点发布** | ✅ 已完成（2026-12-20） |
| M85 | v0.5.3 更新进度、AI 指令与反馈渠道 | ✅ 2026-12-21，`4450988`，T-202 至 T-204 |
| M86 | v0.6.0 播放协同、音质与调度发布 | ✅ 2026-12-30，`a5c3f0d`，T-205 至 T-213 |

**原表把「置空功能 / PC 端 / Rust 迁移」挂在 M4/M5/M6，与任务板实际使用的 M4~M28 完全冲突。已按真实时间线重排，三项另行归置：**

| 原条目 | 实际状态 |
| --- | --- |
| 置空功能接入（评论等显示暂不可用） | **部分完成**：账号链路已置空（T-027/T-028）；评论 / 一起听 / 识曲 / 云盘 / 有声书等按 PRD §4 定为「保持酷狗」，不再置空 |
| PC 端（EchoMusic） | **方案已固定，待开工**（2026-12-17）。见 [docs/plans/WINDOWS-ECHO-PLAN.md](docs/plans/WINDOWS-ECHO-PLAN.md)；注意 EchoMusic 为 GPL-3.0，衍生需开源 |
| Rust 迁移（独立推进） | ✅ **已完成**（M8~M10 七单元 + 四 ABI + 真机接入），不再是独立待办 |

## 3. 任务板

| ID | 任务 | 关联 | 状态 | 证据 |
| --- | --- | --- | --- | --- |
| T-001 | 建立 GitHub 私有仓库 XingYuanMusic | — | ✅ 完成 | `zymaicode/XingYuanMusic` |
| T-002 | 建分区骨架（7 大区） | CLAUDE §6 | ✅ 完成 | main-code/testing/toolchain/open-source/backup/memory |
| T-003 | 拉取开源项目（4 个） | TRD §4 | ✅ 完成 | md3Music 3244 + 落雪两端 1568 + EchoMusic 1695 |
| T-004 | 编写五项文档 | — | ✅ 完成 | CLAUDE/AGENT/PRD/TRD/ARD |
| T-005 | 跑通 md3Music 原始构建 | M1 前置 | ✅ **完成** | `app-lite-debug.apk` 133.1 MB |
| T-006 | 落雪运行时验证（lin-runtime 方案） | M1 | ✅ **完成** | 四步全通：运行时/加载脚本/init/真实搜索 |
| T-009 | 环境摸底与修复（Flutter/内存/磁盘） | M0.5 | ✅ 完成 | 见 ENV.md |
| T-010 | Gradle 缓存迁移 D 盘（C 盘曾满） | M0.5 | ✅ 完成 | GRADLE_USER_HOME=D:\gradle-home |
| T-011 | 内存配置下调（-Xmx8G→3G） | M0.5 | ✅ 完成 | 见 ERR-0001 |
| T-012 | 包名隔离（与 ll music 共存） | M0.6 | ✅ 完成 | `com.zymaicode.xingyuan` |
| T-013 | 实机安装与启动验证 | M0.6 | ✅ 完成 | 无崩溃，UI 原样 |
| T-014 | 应用名覆盖（桌面辨认） | M0.6 | ✅ 完成 | `星缘音乐`，源码零改动 |
| T-015 | 落雪运行时植入（资产 + Dart 桥） | M1 | ✅ 完成 | 16 资产 + 379 行桥 |
| T-016 | WebView 承载实机验证 | M1 | ✅ 完成 | 见 `testing/lin-runtime/VERIFICATION.md` |
| T-017 | 自检入口（设置页 + 路由） | M1 | ✅ 完成 | `/xy_selfcheck` |
| T-018 | 音源脚本自更新服务 | M1 | ✅ **完成** | 7/7 源实机更新成功 |
| T-019 | 真实社区源接入验证 | M1 | ✅ **完成** | 星海源 init 五平台全通 |
| T-020 | **取址链路验证** | M1 | ✅ **完成** | 拿到真实 320k URL |
| T-021 | **端到端播放验证** | M3 | ✅ **完成** | 进度 00:26→02:04 持续推进，AudioTrack started |
| T-022 | 多源对比测试（C 阶段） | M2 | ✅ **完成** | 6/7 源测完，2 个 100% 可用，1 个毒源 |
| T-023 | **治理层三件套** | M2 | ✅ **完成** | 健康度矩阵 + 候选池 + 调度器，685 行 |
| T-024 | 治理层实机验证 | M2 | ✅ **完成** | 15 条候选 → 5 组，取址一次命中 |
| T-025 | 播放桥接层 | M3 | ✅ **完成** | `xy_playback_bridge.dart` 154 行 |
| T-026 | 播放器取址改落雪 | M3 | ✅ **完成** | 两处接入点，酷狗不参与取址 |
| T-027 | 账号置空（5 处登录检查） | M3 | ✅ **完成** | 不弹登录框，无账号可播放 |
| T-028 | 播放状态同步修复 | M3 | ✅ **完成** | 12 处取址收敛到 helper，实机播放成功 |
| T-029 | 统一取址 helper | M3 | ✅ **完成** | `_resolveUrlByXy()`，12 处收敛到 1 处 |
| T-030 | **搜索接入落雪** | M4 | ✅ **完成** | 实机 30 条，字段映射正确 |
| T-031 | **歌词接入落雪** | M4 | ✅ **完成** | 实机 44 行，6217 字符 |
| T-032 | 治理层持久化 | M5 | ✅ **完成** | 重启后 ok:8→20 累积 |
| T-033 | 毒源自动熔断 | M5 | ✅ **完成** | 改为冷却熔断（ll music 方案） |
| T-034 | 多平台取址 | M6 | ✅ **完成** | 候选 1→15，五平台全接 |
| T-035 | 歌单接入 | M6 | ✅ **完成** | 解析+搜索可用；榜单上游不支持 |
| T-036 | 治理层可视化 | M6 | ✅ **完成** | 设置页入口，健康分/延迟/熔断 |
| T-037 | 并发抢答 | M7 | ✅ **完成** | 4个一批并发，78ms 命中 |
| T-038 | 音质降级 | M7 | ✅ **完成** | flac24bit→flac→320k→128k |
| T-039 | 发现页接入评估 | M7 | ✅ **完成** | 落雪无推荐/榜单接口，保持酷狗 |
| T-040 | 源自愈（误拉黑修复） | M8 | ✅ **完成** | huibq 恢复，5 源全就绪，候选 19 |
| T-041 | **Rust 子区立项** | M8 | ✅ **完成** | ADR-001~007，首个 3 单元 |
| T-042 | Rust unit-001~003 | M8 | ✅ **完成** | 18/18 逐字节一致 |
| T-043 | Rust unit-004~007 | M9 | ✅ **完成** | 全 7 单元，47/47 测试 |
| T-044 | Rust FFI 桥接面 | M9 | ✅ **完成** | 7 个 C FFI + Dart 绑定 193 行 |
| T-045 | Android 交叉编译 | M10 | ✅ **完成** | 4 ABI，arm64 493KB，符号完整 |
| T-046 | Rust 真机接入 | M10 | ✅ **完成** | 设备日志确认 v0.1.0 加载 |
| T-047 | 动态批大小 | M10 | ✅ **完成** | 19 候选→批3，59ms 命中 |
| T-048 | LinBoot 残留排查 | M11 | ✅ **完成** | 确认为旧进程日志，源码无此逻辑 |
| T-049 | 歌词补完（AM页+车机） | M11 | ✅ **完成** | 4 处调用点全部走落雪 |
| T-050 | 系统化验证 | M12 | ✅ **完成** | 6 项验证，发现并修复 2 个真实 bug |
| T-051 | 修复 Rust 加载依赖数据 | M12 | ✅ **完成** | 加 warmUp()，启动主动探活 |
| T-052 | 修复歌词平台错配 | M12 | ✅ **完成** | 按(源×平台)逐个试，69行10343字符 |
| T-053 | 歌单接入验证 | M13 | ⛔ **不可接入** | 落雪/酷狗歌单ID体系不兼容 |
| T-054 | 车机歌词验证 | M13 | ✅ **完成** | 代码级验证，与主页面同一桥接 |
| T-055 | 文档对齐实现 | M14 | ✅ **完成** | PRD/TRD/README 升级 v0.2.0 |
| T-056 | 孤立代码标注 | M14 | ✅ **完成** | XyPlaylistBridge 标注未启用+原因 |
| T-057 | memory 沉淀 | M15 | ✅ **完成** | 9 份记录（5 ERR + 2 LESSON + 1 DEC + 索引） |
| T-058 | 搜索并发化 | M15 | ✅ **完成** | 12.7s → 5.8s（2.2倍） |
| T-059 | 流式搜索 | M16 | ✅ **完成** | 首批 1.75s，累计 7.3 倍提速 |
| T-060 | 搜索磁盘缓存 | M17 | ✅ **完成** | 重启后重复搜索瞬时（7天/200条/LRU） |
| T-061 | ll music 对标分析 | M18 | ✅ **完成** | 12 项能力差距，按价值排序 |
| T-062 | URL 内容级探测 | M18 | ✅ **完成** | 死链不再虚高健康度 |
| T-063 | 探测改异步 | M18 | ✅ **完成** | 用户等待 3034ms→609ms，探测转后台 |
| T-064 | 设备解码能力守卫 | M19 | ✅ **完成** | fail-open，无快照全部放行 |
| T-065 | 歌曲×源负反馈 | M19 | ✅ **完成** | 3次/7天/成功即清，pass songId 全链路 |
| T-066 | 解码能力主动探测 | M20 | ✅ **完成** | 绕过开关门槛（设备无快照，fail-open） |
| T-067 | 源脚本校验+网络护栏 | M20 | ✅ **完成** | 拦内网地址；修复误杀 fish（ERR-0006） |
| T-068 | 护栏接入真实桥接点 | M21 | ✅ **完成** | 接在 _bridgeHttp，零误拦 |
| T-069 | 取链追踪 | M21 | ✅ **完成** | 按歌曲聚合，治理页展示 |
| T-070 | trace title 修复 | M22 | ✅ **完成** | 全链路补传 songId + title |
| T-071 | 启动性能优化 | M22 | ✅ **完成** | 首帧 9405ms → 2787ms（debug 下） |
| T-072 | 对标差距定位 | M23 | ✅ **完成** | lin_source 1935 行完全缺失 |
| T-073 | 音源导入管理 | M23 | ✅ **完成** | 导入(文本/URL)+启停+删除，307 行 |
| T-074 | 歌单编辑页 | M24 | ✅ **完成** | playlist_edit_page 补齐 466 行 |
| T-075 | 搜索通用优化 | M24 | ✅ **完成** | 提交防重 + 输入态边界 |
| T-076 | 诊断探针 | M24 | ✅ **完成** | lin_selfcheck → 可编程 API（205 行） |
| T-077 | 全面复用 ll music | M25 | ✅ **完成** | 复制 30+8 文件；删除自研 1450 行；装载源 5→7 |
| T-078 | 音源管理 UI 全量复用 | M26 | ✅ **完成** | lin_source 6 页面 1936 行；主导航第 5 位 |
| T-079 | 直链缓存 + 页面复用 | M27 | ✅ **完成** | 25min TTL 提前续期；playlist/search 页全量复用 |
| T-080 | modules 逐目录对齐 | M28 | ✅ **完成** | 只缺 lin_selfcheck_page 已补；settings 我方更多；播放页保持 md3 原版 |
| T-081 | 54 文件判定 | M29 | ✅ 完成 | 9 补 / 45 不补，见 `54-FILES-JUDGMENT.md` |
| T-082 | 歌词偏移校准 | M30 | ✅ 完成 | 4 处接线；换源触发 `expected=5668ms`（见 `9-ITEMS-COMPLETION.md`） |
| T-083 | 账号切换清云缓存 | M30 | ✅ 完成 | 补齐 `clearAll`，消除串号风险 |
| T-084 | 歌曲来源徽章 + 失败标记 | M31 | ✅ 完成 | 搜索页 9 行全部显示「落雪·KG」；失败标「全源失联」 |
| T-085 | 歌词两级确认 | M32 | ✅ 完成 | `useTwoStep=true` 运行时确认 |
| T-086 | 歌单导入页 | M32 | ✅ 完成 | `import_playlist_page` 964 行整体替换；webview 跑落雪 songList |
| T-087 | M33 九项收口 | M33 | ✅ 完成 | `28d70a6`；编译 0 error，首帧 2905ms |
| T-088 | 歌词根因定位 | M34 | ✅ 完成 | `973bb28`：shim 占位 + bundle 未导出 + 源覆盖窄 + source ID 拼接错误 |
| T-089 | 歌词全链路修复 | M35 | ✅ 完成 | `d88839a`：移植真实 decodeKrc + bundle 导出 getLyric + 三级链路；命中 1238 字符 |
| T-090 | 纯单源收敛 | M36 | ✅ 完成 | `0e3e60c`：双源标签消失（kHeight 56→0），搜索只走 `LuolinSearchService` |
| T-091 | P0 审计（同类排查） | M36 | ✅ 完成 | `cbb401c`：失败分类脱酷狗登录态 + 4 入口补 kgHash + 124 处品牌 + 防复发脚本 10/10 |
| T-092 | 搜索结果缓存 | M37 | ✅ 完成 | `ed473eb`：10min TTL；修前一次播放触发 6 次目标匹配 + 7 次全平台搜索，修后该曲只搜 1 次、重复搜索 0、缓存命中 2 |
| T-093 | musicInfoCache 加 TTL | M37 | ✅ 完成 | `c02c5ea`：30min 失效；歌词链路 4 处静默 catch 留痕 |
| T-094 | bundle 构建流程补回 | M37 | ✅ 完成 | `c65dfa3`：vendor 93 文件 + esbuild，bundle 300.8KB，从此可复现 |
| T-095 | release 品牌 + 协议 + XyDiag | M38 | ✅ 完成 | `b4510c5`：46 处品牌、协议按真实实现改写、release 写轮转日志 |
| T-096 | GitHub 更新通道 + CI 发布流水线 | M38 | ✅ 完成 | `4129ae9` + `ba56cea`：tag 触发；CI 20m53s→10m0s |
| T-097 | 版本基线 v0.1.0 + 签名路径修复 | M38 | ✅ 完成 | `486c57d`：pubspec/VERSION 同源；`rootProject.file` 修 storeFile 解析 |
| T-098 | 公开前脱敏 | M39 | ✅ 完成 | `b44553b`：ENV/VERIFICATION/README 本机绝对路径→占位符 |
| T-099 | v0.1.0 端到端上线 | M39 | ✅ 完成 | `127ee05`：PUBLIC + 正式签名 APK 55.1MB + 冷启动 1051ms（release 988ms） |
| T-100 | 发版产物归档 dist/ | M39 | ✅ 完成 | `a66d09a`：APK 不入库（gitignore），目录留在项目内 |
| T-101 | 方法论 + 90 条经验并入 | M39 | ✅ 完成 | `b2c7cca`：`docs/reference/` 4 份 + `docs/archive/lx-music-era/` 5 份 + `memory/from-lx-music/` |
| T-102 | 启动就绪闸门 | M40 | ✅ 完成 | 首个源即放行（实测 268ms），helloworld 默认禁用；两处共用 `resolveDisabled` |
| T-103 | 直链缓存不再虚报音质 | M40 | ✅ 完成 | 缓存命中返回**实际** quality（旧实现回填 requestedQ，违反 R-1） |
| T-104 | 缓存失效自愈 | M40 | ✅ 完成 | 同曲 60s 重索取→作废直链；搜索缓存取链全失败→作废条目 |
| T-105 | 关键静默失败留痕 | M40 | ✅ 完成 | player_provider 12 处 + kugou_provider 1 处 `XyDiag.warn`；其余 28 处判定为合理静默 |
| T-106 | 首页错误态友好化 | M40 | ✅ 完成 | 补 `XyDiag.warn`；不再展示 SocketException 原文 |
| T-108 | 应用内更新（下载 + 自检 + 安装） | M41 | ✅ 完成 | 镜像测速择优、2 段并发、sha256 校验、`probeApk` 校验包名/签名、FileProvider + 系统安装器 |
| T-109 | 修「检查更新一直失败」 | M41 | ✅ 完成 | User-Agent 中文导致 dart:io 请求前抛异常（Dio 只报 `[unknown]: null`）；改 ASCII |
| T-110 | 更新检查镜像回退 | M41 | ✅ 完成 | 真机 `api.github.com` 不通；API 与 302 均加 `gh-proxy.com` 回退 |
| T-111 | 弱网参数调优 | M41 | ✅ 完成 | 探测失败源保留兜底、64KB/12s、分片 4→2、connect 30s / receive 150s、重试 5 次 |
| T-112 | dsh-Go 更新调研与移植 | M41 | ✅ 完成 | 见 `UPDATE-PORT-REPORT.md`；AGPL-3.0 只取设计思想 |
| T-113 | 更新说明 Markdown 渲染 | M42 | ✅ 完成 | 新增 `UpdateNotesView`：标题/表格/列表/行内代码/粗体，不引第三方解析器 |
| T-114 | 更新失败原因分类 | M42 | ✅ 完成 | 校验失败 / 包不一致 / 网络 / 存储不足，各给可行动文案 |
| T-115 | 灰化标记闭环 | M42 | ✅ 完成 | `_resolveUrlByXy` 成功清除、失败标记；`_markLinFailed` 由死代码接上 |
| T-117 | 断点续传 | M44 | ✅ 完成 | 目标文件名按摘要固定；分段保留到拼接成功；`_fetchSegment` 支持 existing 偏移 + append；换版按前缀清理 |
| T-118 | 下载剩余时间 | M44 | ✅ 完成 | 进度行补 ETA（速度稳定且 <1h 才显示） |
| T-119 | 恢复可播性预演 | M44 | ✅ 完成 | 预演前 `ensureReady()`，拿不到源直接放弃；开关重新置 true；真机复验无红字 |
| T-120 | 修直链缓存从未生效 | M45 | ✅ 完成 | 三处 `resolveFor` 漏传 `songId` → `saveUrl` 永不执行 → 缓存表恒空；真机复验探测「缓存 4/4 OK」 |
| T-121 | 更新面板先显示更新内容 | M45 | ✅ 完成 | 新增 `CHANGELOG.md` 作数据源；CI 抽当前版本段落置顶；修 awk 的 v 前缀比较 |
| T-122 | 更新内容列表续行 | M45 | ✅ 完成 | 缩进续行并回上一条，避免断成两段 |
| T-123 | `resolveFor.songId` 改必填 | M46 | ✅ 完成 | 一个默认值 `''` 静默关掉过缓存/负反馈/探测统计三件事；改由编译器盯着 |
| T-125 | 可选参数全量审计 | M47 | ✅ 完成 | 扫 677 个文件，命中 69 条，判定 2 条要改、67 条保留（报告见 `AUDIT-OPTIONAL-PARAMS.md`） |
| T-127 | 源更新覆盖 9 个内置源 | M48 | ✅ 完成 | 原表只有 fish + xinghai2，且 xinghai2 是 xinghai/3.2.18 旧快照 → 真正在用的 xinghai 从不更新 |
| T-128 | `GithubRawFetcher` 镜像回退 | M48 | ✅ 完成 | 直连 → gh-proxy → ghfast → ghproxy.net；与应用内更新策略对齐 |
| T-129 | 一键在线更新 + 结果可见 | M48 | ✅ 完成 | 音源页第一动作；独立 `_updatingScripts` 标志（不被巡检 `_busy` 拦） |
| T-133 | 图标白底改浅蓝满铺 | M51 | ✅ 完成 | `tool/fix_icon.dart`（image 包 + flood fill）；圆盘内白色星空不受影响 |
| T-135 | 下载线路实时择优 | M52 | ✅ 完成 | `UpdateRoute` 三形态抽象 + `RouteScoreboard`（EWMA α=0.45）；段 2→4、并发限 2；真机日志确认 4 条线路探测 + 初始评分 |
| T-137 | 下载前台服务（dataSync） | M54 | ✅ 完成 | `UpdateDownloadService` 钉进程 + 通知进度；下载仍在 Dart，服务不碰网络 |
| T-138 | 下载状态搬出面板 | M54 | ✅ 完成 | `UpdateDownloadController`（全局单例）；之前面板一关下载就断 |
| T-139 | 面板按钮按阶段分化 | M54 | ✅ 完成 | idle/failed→稍后/立即更新；downloading→取消/后台运行；ready→稍后/安装 |
| T-140 | 自动检查（冷启动 + 每天） | M54 | ✅ 完成 | 成功 24h / 失败 4h / 同版本每天最多弹一次；发现新版直接弹面板 |
| T-142 | 歌单账号归属接线 | M55 | ✅ 完成 | `accountResolver = CloudOutboxRunner.currentAccountId`（此前恒返回 guest） |
| T-143 | 游客歌单自动认领 | M55 | ✅ 完成 | `claimGuestPlaylists()`；幂等、只改 ownerAccount、覆盖全部登录入口（`setLoginCookies` 末尾钩子） |
| T-145 | 切断云端「我喜欢」同步 | M56 | ✅ 完成 | `kKugouCloudPlaylistSync = false`；`loadFavorites` 跳过 `_syncFavoritesFromKugou`、`loadCloudFavoriteSongs` 返回空。真机日志已确认两条阻断 |
| T-146 | 歌单切本地 + 云端只读导入 | M57 | ✅ 完成 | `asBriefs()` 投影适配（UI 零改动）+ `importFromKugou()` 每账号一次只读导入；列表/新建/详情全本地 |
| T-148 | 酷狗歌单双向切断 | M58 | ✅ 完成 | 5 个方法在客户端层拦截（`getUserPlaylist`/`createPlaylist`/`deletePlaylist`/`addPlaylistTracks`/`deletePlaylistTracks`），请求不发出去；同时关闭首登导入 |
| T-149 | 虚拟「我喜欢」入口 | M59 | ✅ 完成 | `asBriefs()` 注入 `sys:favorite`，曲目数实时；点击传 `FavoritesProvider.favorites` |
| T-150 | 隐私上报置空 | M60 | ✅ 完成 | `uploadPlayHistory`/`reportListenEvent`/`reportPersonalFmAction` 默认开启且登录即发，违反 R-5 |
| T-151 | 用户数据写入置空 | M60 | ✅ 完成 | 排序/信息/封面/收藏专辑/关注歌手/账号资料共 9 个；累计 21 个接口「置空不删」 |
| T-152 | 加歌落本地 | M61 | ✅ 完成 | `add_to_playlist_dialog` 列表读 `asBriefs()`、加歌走 `addSong()` |
| T-153 | 关注歌手本地化 | M61 | ✅ 完成 | `LocalFollowRepository`（键 `xy_followed_artists_<account>`） |
| T-154 | 收藏专辑本地化 | M61 | ✅ 完成 | `LocalFavStore`（通用，键 `xy_local_fav_<kind>_<account>`） |
| T-155 | 删歌落本地 | M62 | ✅ 完成 | `playlist_page` 批量删除分支走 `removeSong`，保留撤销窗口与乐观更新 |
| T-156 | 改名落本地 | M62 | ✅ 完成 | `playlist_edit_dialog` 走 `rename()`；tags/封面/隐私位忽略 |
| T-158 | 日志接收服务端 | M64 | ✅ 完成 | 腾讯云 `/opt/xy-logs/server.py`（Python3 零依赖）+ Caddy 路径反代 `https://chuanyunyunzang.art/xy-logs/ingest` |
| T-159 | 结构化事件层 | M64 | ✅ 完成 | `XyEvent`（JSONL）+ `DiagnosticReporter`（64KB 触发、gzip、断点续传、指数退避） |
| T-161 | Range 校验修复 | M65 | ✅ 完成 | `validateStatus` 从 200~299 收窄为 200/206；非 206 抛 `_RangeUnsupported` → 降级单流。此前代理忽略 Range 时每段都下整包，4 段×5 次 ≈ 1.1GB |
| T-163 | 歌单缓存污染修复 | M66 | ✅ 完成 | 本地模式下不再加载 `FavoriteListsCache` 的云端歌单缓存（数量真、内容空 的根因） |
| T-164 | 私人 FM 并发爆炸修复 | M66 | ✅ 完成 | `_fillPersonalFmAlbumNames` 注释写限流、代码却 `Future.wait` 全量；真机日志 50 次/分钟 → 改 3 个一批 |
| T-166 | 「我喜欢」数量与内容差 1 | M67 | ✅ 完成 | 日志实证 `listCount` 比 `songsInMemory` 恒多 1；详情页改读磁盘真值 |
| T-167 | 埋点一次性铺开 | M67 | ✅ 完成 | 更新下载（6 事件含 KB/s）、歌单 CRUD（6 事件）、首屏分项耗时、搜索缓存与关键词摘要 |
| T-170 | 歌单导入静默失败 | M69 | ✅ 完成 | `parse` 对空 `list` 仍返回 ok → 候选空 → `_importLin` 静默 return。现在 0 首判失败 + 导入按钮明确提示 |
| T-172 | 导入入口写酷狗云端 | M70 | ✅ 完成 | `ImportPlaylistPage` 的链接导入/截图导入调的是酷狗 `add_task` 云接口，歌单进酷狗账号 → 星缘列表找不到。链接导入改走落雪本地链路，截图导入暂停 |
| T-173 | 取链端到端 21–47 秒 | M71 | ✅ 完成 | 差额全在 `ensureReady()`（9 个 JS 源 WebView 分批装载）。改为启动 3 秒后后台预热 + `fetch.ready` 埋点 |
| T-175 | 导入探测 46 秒 | M72 | ✅ 完成 | `probeKugou` 结果只影响 `sourceTag`，播放时治理层自选源 → 46 秒纯白等且打出 376 次 `/search`。改为跳过探测，376 首 46s→2s |
| T-176 | `/search` 摘要恒空 | M72 | ✅ 完成 | 酷狗参数名是 `keywords`（复数），代码取 `keyword`（单数）→ 903 次一条都没记到 |
| T-178 | Hi-Res/母带映射成 128k | M73 | ✅ 完成 | `AudioQuality.hires.value='high'`、`viper='viper_tape'` 不含 `flac/hires/320` 关键字 → 全掉进 `return '128k'`。违反 R-1，已按枚举值精确匹配 |
| T-179 | 音质胶囊显示落雪码 | M73 | ✅ 完成 | `KugouQuality.labelOf` 的 key 是酷狗码，落雪码 `128k` 匹配不上就原样返回 |
| T-180 | 新增「自动（最高可用）」音质档 | M73 | ✅ 完成 | 默认 128k 让降级链退化成单档；auto 从 flac24bit 起请求 |
| T-181 | 冷启动装载两遍 | M73 | ✅ 完成 | `_ready` 无并发保护，预热与播放并发进入 → 加 `_readyFuture` 复用 |
| T-182 | 远程配置下发 | M74 | ✅ 完成 | `RemoteConfig`（prefs 缓存 + 6h TTL + 默认值兜底 + 白名单键），接入下载/探测/取链/导入四模块 |
| T-183 | 自建音源镜像 | M74 | ✅ 完成 | `/opt/xy-sources/`（live 每 6h 同步 + mirror 永久镜像 + locked.txt 锁定），Caddy `/xy-sources/*`，客户端两级更新器均优先自建、GitHub 兜底 |
| T-184 | 远程配置/镜像埋点 | M75 | ✅ 完成 |
| T-185 | Gitee 国内分发接入 | M76 | ✅ 完成 | `kUpdateRoutes` 加 gitee（template 形态）；`fetchLatest` 加 Gitee API 兜底（GitHub 全链失败时）；实测匿名下载 1892 KB/s |
| T-186 | 发布流程改「本地构建一次传两处」 | M76 | ✅ 完成 | 签名已核对一致（证书 SHA-256 `7a7b3350…`）；CI 改为只构建不发布；`release-both.ps1` 本地发布 + 闭环验证 |
| T-187 | Gitee 不支持 Range → 直接单流 | M76 | ✅ 完成 | `UpdateRoute.supportsRange` 能力标记；Gitee 标 false；`canSegment` 判断在规划分段前决定单流，不再先试错 |
| T-188 | 配置改为用户确认后生效 | M77 | ✅ 完成 | `RemoteConfig` 加 pending/confirmPending/declinePending；`config_update_dialog.dart`；首次安装静默应用；拒绝记 prefs 不再骚扰 |
| T-189 | 冷启动检查 + 手动按钮 | M77 | ✅ 完成 | 冷启动 `load(force:true)` + 5 分钟防抖；设置页「检查配置更新」 |
| MDL-01 | 创建 musicdl 接入前快照 | M81 | ✅ 完成 | `snapshot/pre-musicdl-20261218` / tag `pre-musicdl-20261218` @ `d2a37a7`；v0.3.5 @ `28145dc` 已核对 GitHub |
| MDL-02 | musicdl 通用引擎协议与默认关闭 fallback | M81 | ✅ 完成 | `lib/services/musicdl/`；双引擎接口（native_dart / remote），`xy_playback_bridge.dart` 尾部 fallback；构建开关 `MUSICDL_ENGINE` |
| MDL-03 | B 路咪咕 Dart 原生源 | M81 | ✅ 完成（首源） | `MiguSource` 搜索 + listen-url + 响应解密；临时网络测试 `tracks=20`、`resolve=flac`；千千源 tracklink sign 错误暂不注册 |
| MDL-04 | C 路服务端 musicdl HTTP 桥 | M81 | ✅ 部署完成（5sing 可用） | `/opt/xy-musicdl` + systemd + Caddy；公网 `/health` `/search` 通过；真机 remote 搜索已到线上；VPS 咪咕返回空结构 |
| MDL-05 | A 路本地内嵌 Python 隔离协议 | M81 | ❌ 已删除（用户决策） | 目录、Dart 适配器、配置分支、Chaquopy PoC 工作树均已移除；仅保留历史记录 |
| MDL-06 | 本轮五项文档同步 | M81 | ✅ 完成 | CLAUDE/AGENT/PRD/TRD/ARD 已补 musicdl ABC 状态、开关、边界和清理清单 |
| MDL-07 | Chaquopy/AGP 兼容性与体积 PoC | M81 | ✅ 完成（有阻塞） | Chaquopy 17.2 + AGP 9.1.1 + Python 3.11 可配置；完整 `musicdl==2.14.2` 缺 `pycryptodomex>=3.23`；`--no-deps` 基线 APK 52.6MB，Python 相关约 30.89MB 未压缩 / 19.09MB 压缩 |
| MDL-08 | 服务端部署与远程链路验证 | M81 | ✅ 完成（5sing 可用） | `/opt/xy-musicdl` + systemd + Caddy `/xy-musicdl/*`；公网 `/health` `/search` 通过；真机 remote 搜索已到线上；VPS 上咪咕返回空结构，服务端日志已禁用 musicdl 关键词 |
| MDL-09 | 千千 sign 修复/增加可用 Dart 源 | M81 | ✅ 完成（增源） | 新增 `FiveSingSource` 并通过真实网络搜索+取链；千千 tracklink sign 错误仍未修复、未注册 |
| MDL-10 | 真机启用 native_dart/remote fallback 验证 | M81 | ✅ 完成（remote 部分） | native_dart 真机命中咪咕搜索+FLAC 取链+预取；remote 真机命中线上 `/search`，队列无匹配不触发 `/resolve`；remote `/resolve` 已由 host 端到端测试验证 |
| MDL-11 | ABC 三路评估与本地 Python 取舍建议 | M81 | ✅ 已完成 | 评估完成：A 路完整依赖受阻、体积大；用户决策删除 A，全力投入 B+C |
| MDL-12 | 按决策删除 A 路本地 Python | M81 | ✅ 完成 | 已删除 `local_python_engine.dart`、`android/musicdl_engine/`、embedded_python 配置分支、Chaquopy PoC 工作树与临时 Python 3.11；仅保留 B+C |
| MDL-13 | 网易云 Dart 原生源 | M81 | ✅ 完成 | 新增 `NeteaseSource`（公开搜索 + enhance player url）；真实网络探测 `tracks=3`、`resolve=320k`、HTTPS 直链；已注册到 `NativeDartEngine`；真机 native fallback 命中网易云 128k 实际音质，prefetch applied=true |
| MDL-14 | B 路多源合并轮询修复 | M81 | ✅ 完成 | 原合并逻辑被首个源占满 limit，后续源结果被丢弃；改按源轮询合并，并新增 `test/services/musicdl_native_engine_test.dart` 单元测试通过 |
| MDL-15 | C 路服务器主流源与真机 remote 打通 | M81 | ✅ 完成 | 服务端默认曾为 `KuwoMusicClient`（后由 MDL-17 改为 `KuwoDirect`）、`MUSICDL_MAX_CONCURRENCY=4`；search 轮询合并、直链 resolve 复用、可选 NeteaseDirect；Dart 并发去重、多歌手归一化、remote 超时 90s；真机 remote 命中酷我并完成匹配/取链/播放器 ready 与播放入队 |
| MDL-16 | B 路默认启用与回滚开关 | M81 | ✅ 完成 | `MUSICDL_ENGINE` 默认改为 `native_dart`；仍可用 `disabled` 回滚；B 路咪咕/5sing/网易云已验证 |
| MDL-17 | C 路 KuwoDirect 直连加速 | M81 | ✅ 完成 | 服务端新增 `KuwoDirect`（直连酷我搜索列表 + mobi 取链），公网搜索约 3.9 秒、解析约 2.1 秒；真机 remote 搜索/匹配/解析约 6–8 秒并正常播放；旧 `KuwoMusicClient` 保留为可选慢路径 |
| MDL-18 | C 路合并请求与长连接/缓存优化 | M81 | ✅ 完成 | 服务端 keep-alive Session、300 秒/128 条搜索缓存、`/resolve_song` 单请求 search+match+resolve；Dart `MusicDlMetadataResolver` 接入；真机热路径约 2.5–3.5 秒（冷路径 6–10 秒），合并请求成功日志 `musicdl.combined.end` |
| MDL-20 | Dart B 路剩余国内主流源迁移 | M81 | ✅ 完成 | 新增并注册 `KuwoSource`、`KugouSource`、`QQSource`；酷我加密 mobi 取链、酷狗签名 v5/playInfo、QQ musicu 搜索 + vkeys 解析；真实网络验证：酷我 FLAC、酷狗 128k、QQ FLAC；默认引擎已注册 6 源；单测补充加密向量与六源注册断言 |
| MDL-19 | 云渡命名、洛林统一入口与短码标签 | M81 | ✅ 完成 | 新音源定名云渡；主页面定名洛林音源（统一总览：音源总数/启用/统一成功率/累计请求）；新增落雪/云渡二级页与各自治理页面；歌曲来源标签改为 lxkg/lxkw/lxwy、ydkg/ydkw/ydwy 等；真机验证统一总览、两个二级页、云渡治理页 |
| MDL-21 | Dart B 路汽水音乐源 | M81 | ✅ 完成 | 新增并注册 `SodaSource`；匿名 `/luna/sug` 候选 + `/luna/h5/track_v2?device_platform=web` 详情/取链；按实际 bitrate 标注音质；试听片段返回失败不冒充整曲；真实网络搜索 3 首整曲并可解析 HTTPS 直链；单测更新 7 源注册、ydsd 标签并新增汽水解析/试听过滤单测 |
| MDL-22 | Dart与C路性能稳定性打磨 | M81 | ✅ 完成 | B 路 `NativeDartEngine` 单源搜索超时 8 秒、`SodaSource` H5 详情缓存 8 分钟/64 条；C 路新增 `SodaDirect` 直连、直连源并行搜索、`/resolve_song` 多直连源顺序回退；VPS 部署 `MUSICDL_SOURCES=KuwoDirect,SodaDirect`，实测 SodaDirect 搜索 3 行约 0.9 秒、解析 128k HTTPS 约 0.5 秒、`/resolve_song` 回退到 SodaDirect 约 2.5 秒；单测补超时与缓存断言 |
| MDL-23 | 云渡音源页对齐落雪源页 | M81 | ✅ 完成 | `YunduSourcePage` 重做为健康度仪表、总开关、源卡片（标签/统计/启停/排序/一键检测）与治理入口；`MusicDlBridge` 补配置持久化与 `probeSources`；`NativeDartEngine` 按传入顺序取源；主页统一总览同步已启用数量；相关单测覆盖顺序与启停持久化 |
| MDL-24 | 搜索页云渡与落雪并列 | M81 | ✅ 完成 | `SearchPage` 歌曲搜索并发接入云渡；歌曲页新增「落雪源 / 云渡源」并列分段，云渡结果独立展示、`yd:<source>:<platform>` 来源标签与点播；落雪/云渡查询词防串词、空态/加载态；Yundu 页面与枢纽页文案同步更新 |
| MDL-25 | 云渡真实播放四项修复 | M81 | ✅ 完成 | 相关度排序去重；`Song.yunduTrack` 直连原曲目；`YunduLyricService`+`LyricCandidateRanker` 按版本/时长匹配歌词；云渡评论原平台映射并支持汽水/5sing 酷狗同曲回退；23 项相关单测通过，真机验证云渡直连/歌词/评论 |
| MDL-26 | 对齐原 musicdl 修复咪咕歌词漂移 | M81 | ✅ 完成 | 对照参考实现：咪咕/5sing 歌词在播放解析阶段按源协议直取（`lyricUrl`/`dynamicWords`），咪咕时长从 listen-url 回填；`MiguSource` 保留 `lyricUrl`，`MusicDlResolveResult/XyResolveResult` 增加 `durationSec`，播放器回填 `Song.duration`；真机日志 `musicdl.lyric src=migu_direct ok=true`，歌词页进度对齐 |
| T-190 | `stall.*` 配置项加了没接线 | M77 | ✅ 完成 | `player_provider` 仍读硬编码常量，改 getter 读 RemoteConfig |
| T-191 | 卡顿换源调试触发开关 | M77 | ✅ 完成 | `stall.debugForceStallAfterMs`，到位置无条件触发一次 `_handleCdnStall` |
| T-192 | 专辑/歌手搜索是摆设 | M78 | ✅ 完成 | `_performSearchByType` 整个是空的（v0.1.x 清掉酷狗搜索），专辑/歌手只能聚合。改调 `searchAlbums` / `searchArtists` |
| T-193 | 歌单卡片点不动 | M78 | ✅ 完成 | `_SearchAlbumCard` 在歌单 TAB 没传 `onTap`。改拉 `getPlaylist` → 打开 `PlaylistPage(localSongs:)` |
| T-194 | 歌单点击直接播放（逻辑错） | M78 | ✅ 完成 | v0.1.47 写成整单开播，与专辑/歌手交互不一致。v0.1.48 改为进详情页 |
| T-195 | 歌手卡片显示「0 首歌曲·0 张专辑」 | M78 | ✅ 完成 | `searchArtists` 不含统计数。`ArtistTile` 改为两计数都为 0 时不显示副标题 | `config.load` / `source.update`(含 from 字段) / `source.refresh` / `source.update.xy` |
| T-177 | `home.load` 埋点 0 条 | M72 | ✅ 完成 | 首页是 `discover_page`，之前加在 `home_page`（「我的」页）。改为 `discover.load` 带逐区块耗时 |
| T-174 | 源超时硬等音质档 | M71 | ✅ 完成 | 首档 ≥7500ms 且无 url 即 break，记 `fetch.abort`。原来同源连续 8001+7999ms 白等 |
| T-171 | 导入探测 48 秒 | M69 | ✅ 完成 | `probeKugou` 逐首 `await` + 150ms 延迟 → 4 路限流并发。**同时解开了 `/search` 高频调用的来源** |
| T-169 | 显示缓存未失效 | M68 | ✅ 完成 | `PlaylistPage` 首次 build 缓存空 `_displaySongs`，`localSongs` 赋值后未 `_invalidateDisplaySongs()` → 数据 3 条但 UI 空。已补 2 处，全文件 4 处 `_songs =` 均紧跟失效 |
| T-168 | 构建提速 | M67 | ✅ 完成 | `org.gradle.parallel/caching/configureondemand`；Gradle 任务 245.5s→185.9s（-24%）。Kotlin 增量在 Windows 含空格路径下不可用（文件锁），保持关闭 |
| T-165 | 日志分析通道 | M66 | ✅ 完成 | 服务端加 `/list` `/export`（Token 鉴权），本机 `sync.ps1` 一键拉取，不再依赖 SSH |
| T-162 | 下载线路用户自选 | M65 | ✅ 完成 | `UpdateRouteModeStore`（直链/镜像）+ 设置页两个 RadioListTile；`kSmartRouteSelection=false` 置空智能分流（代码保留） |
| T-160 | 埋点覆盖 | M64 | ✅ 完成 | 网络（`_get`）、取链（逐次尝试）、播放（`_logPlaybackEvent` 收口）、error（`DiagnosticLogger.error`） |
| T-157 | 一起听选歌器本地化 | M62 | ✅ 完成 | 我的歌单走 `asBriefs()`、我喜欢走 `favorites` | 现在往本地歌单加歌会调酷狗接口失败（不会写坏云端，但体验断） |
| T-144 | 歌单/收藏登录门 | M55 | ✅ 完成 | `FavoritesProvider.onLoginRequired` 静态回调（14 处调用零改动）+ 统一引导 `login_required_sheet` |
| T-141 | 面板内容精简 | M54 | ✅ 完成 | 只留正文改动条目，安装包元数据不进面板 |
| T-136 | 线路可见 | M53 | ✅ 完成 | dialog 只把「线路级」事件抬到 UI，逐字节日志仍走 debugPrint |
| T-134 | launcher alias 启动自愈 | M51 | ✅ 完成 | 状态由系统持久化、覆盖安装不重置；按偏好校正，一致则 no-op。真机日志 `LauncherIcon ok useLegacy=false no write` |
| T-132 | 换成自有应用图标 | M50 | ✅ 完成 | `mipmap-nodpi/ic_launcher.png`（768px）替换上游 webp；真机桌面已确认生效 |
| T-131 | 取链耗时与成功率指标 | M49 | ✅ 完成 | 新增 `LinMetrics`（环形 200 条，纯内存）；音源页展示 P50/P90/成功率/最慢源 |
| T-130 | xinghai2 默认禁用 | M48 | ✅ 完成 | 只禁用不删（R-3）；⚠️ 仅对首次运行生效，老用户需手动关（见备忘 15） |
| T-126 | 歌词取词顺序修正 | M47 | ✅ 完成 | 原来第一步跑 `_primeForLyric`（全量搜索+取链），第 128 行才查缓存；改为「显式入参→缓存→预热→搜索兜底」 |
| T-124 | 更新面板跳过 Markdown 水平线 | M46 | ✅ 完成 | `---` 之前被渲染成一条孤零零的「—」 |
| T-116 | 关闭可播性预演着色 | M43 | ✅ 完成 | 冷启动首次搜索时全屏误标「全源失联」；开关 `kPrescreenColorEnabled=false` |
| T-107 | 订正虚构开关 + MAP 过时引用 | M40 | ✅ 完成 | `XY_RUST_GOV` 全仓库 0 命中，TRD/README/AGENT/DEC-0001 四处订正；MAP 改指现行落点 |
| T-007 | 治理层设计文档 | M2 | ✅ **完成（本次补记）** | 原标 TODO 已过期：治理层设计由 `TRD.md` §4 承担，Rust 侧由 `testing/rust-migration/MAP.md` + `DECISIONS.md` 承担 |
| T-008 | Rust 子区立项（照 ll music ADR） | M6 | ⏭ **并入 T-041** | 重复条目。真实立项记录见 T-041（ADR-001~007）与 `testing/rust-migration/DECISIONS.md` |
| T-196 | 曲目归一与指纹验证（方案 B）及曲库指纹采集计划 | M79 | ⏸ **后置（模块已实现）** | `lib/services/xy_identity/` 独立模块完成：52 项单测通过、行覆盖率 98.1%、Android 真机 WAV 解码冒烟通过；按决策**暂不接入搜索/播放/候选池**；曲库指纹采集计划同步后置（opt-in/去标识/异步批量/服务端校验）；详见 `docs/plans/SONG-IDENTITY.md` |
| T-213 | v0.6.0 真机长稳回归 | M86 | ✅ 已发布。静音长稳通过；release 包冷启动、搜索、播放、歌词回归未完成 | [真机报告](testing/rust-migration/SOAK-DEVICE-REPORT.md) |
| T-212 | Android 媒体轨道核验 | M86 | ✅ 已发布（v0.6.0，2026-12-30） | [真机报告](testing/rust-migration/COORDINATION-DEVICE-REPORT.md) |
| T-211 | 失败预热退避 | M86 | ✅ 已发布（v0.6.0，2026-12-30） | [真机报告](testing/rust-migration/COORDINATION-DEVICE-REPORT.md) |
| T-210 | 落雪与云渡调度 | M86 | ✅ 已发布（v0.6.0，2026-12-30） | [真机报告](testing/rust-migration/COORDINATION-DEVICE-REPORT.md) |
| T-209 | 候选全败提前结束与逐源观测 | M86 | ✅ 已发布（v0.6.0，2026-12-30） | [91/91](testing/rust-migration/SOURCE-AUDIT-20261230.md) |
| T-208 | 服务器音源日志审计 | M85 后 | 已完成 | [报告](testing/rust-migration/SOURCE-AUDIT-20261230.md) |
| T-207 | 缓存与预取音质真实性 | M86 | ✅ 已发布（v0.6.0，2026-12-30） | [T-207](testing/rust-migration/PLAYBACK-EVIDENCE-REPORT.md)，两轮 85/85 |
| T-206 | 装载期暂停、首次进度和定位基线 | M86 | ✅ 已发布（v0.6.0，2026-12-30） | [T-206](testing/rust-migration/PLAYBACK-EVIDENCE-REPORT.md) |
| T-205 | 核心播放离线回归 | M86 | ✅ 已发布（v0.6.0，2026-12-30） | [报告](testing/rust-migration/PLAYBACK-REGRESSION-REPORT.md)，工作区与独立副本均 58/58 |
| T-204 | 功能反馈与改进建议渠道 | M85 | ✅ 已发布（v0.5.3，2026-12-21；服务端已部署） | 我的→AI 指令下方入口；反馈/建议表单；账户尾号+Android标识+反馈编号识别码；匿名选项；服务端 /xy-logs/feedback 提交/查询接口、Token 鉴权、限流、幂等、文件权限 600；服务层 4 项 + 页面 2 项测试通过 |
| T-203 | AI 指令 DSL 下一阶段扩展 | M85 | ✅ 已发布（v0.5.3，2026-12-21） | 查询/整理意图分流与防循环；复制完整歌单；inspect/list 只读查询与结果卡；keep_songs/clear/move/restore_order/trim/split；多字段排序；筛选 not_contains/source_tag_in/any OR；favorite_add/remove（本地收藏、可撤销）；identity 去重 opt-in；export/import M3U/JSON；持久化最近 5 批撤销历史；49 项 DSL/页面测试通过 |
| T-202 | 更新面板“准备中”卡住修复 | M85 | ✅ 已发布（v0.5.3，2026-12-21） | Gitee Release API 资产缺少 size 导致 total=0；Gitee 兜底 HEAD 探测 Content-Length（实测 59734102）；面板/通知栏未知总大小显示已下载量与速度；下载器未知总长单流且跳过长度校验；更新相关 12 项测试通过 |
| T-201 | AI 指令 DSL 全链路日志埋点 | M84 | ✅ 已发布（v0.5.2，2026-12-20） | 新增 `xy_instruction_telemetry.dart`；解析/引擎逐操作/服务预览执行撤销提示词/页面动作全链路事件；错误路径与耗时/计数埋点；R-5 脱敏（无原始 JSON、歌单/歌曲名、账号、剪贴板文本）；32 项 DSL 测试通过 |
| T-200 | AI 指令 DSL 功能扩展与健壮性 | M84 | ✅ 已发布（v0.5.2，2026-12-20） | 新增 create/delete/append/remove_songs/extract/reverse/shuffle 与 where 筛选器；输入 256KB/JSON 32 层/ops 20/来源 20/歌曲 50000/limit 50000 上限；重复来源、控制字符、非法筛选、超限输入、空提取、受保护歌单删除均明确报错；删除歌单可预览并撤销；复查修复 sourceTag 归一、op 大小写、引擎直接调用边界与畸形输入不抛异常；29 项 DSL 测试通过 |
| T-199 | AI 指令 DSL 可用性修复 | M84 | ✅ 已发布（v0.5.2，2026-12-20） | 解析器兼容常见 AI 输出变体（未知字段/字符串布尔与版本/顶层 target/单来源字符串）；页面新增 3 步引导、使用说明弹窗、歌单列表/空态、填入示例、自动滚动与错误修复提示；摘要样本 20→5；DSL 相关 18 项测试通过 |
| T-198 | 线上日志审计问题修复 | M83 | ✅ 已发布（v0.5.1，2026-12-20） | 服务端：xy-logs 账号脱敏并清理 729 份 meta（原始 kg uid=0）、BrokenPipe 静默、KEEP_DAYS=14；journald 631MB→191.5MB；xy-musicdl token fail-closed；SSH PermitRootLogin prohibit-password。客户端：诊断账号只传类别、批次 3KB→16KB/周期 5→15min、远程搜索 90→20s + 失败 stage、VIP 领取 24h 退避、默认禁用 sixyin/flower、startup.restore reason；新增 3 项单测；QQ 源：musicu 返回 2001 时回退智能框搜索并新增 3 项单测；公网端口隔离留后续 |
| T-197 | 网页 AI 指令执行（F-024，独立 DSL） | M81 | ✅ 已发布（v0.5.0，2026-12-20） | 新增 `lib/services/xy_instruction/`（parser/engine/prompt/service）与 `playlist_instruction_page.dart`；本地歌单快照指纹 + 单次批量提交 + 本次撤销；支持 merge/dedupe/rename/sort，精确 `id+sourceTag` 去重；我的页「签到日历」入口替换为「AI 指令」；15 项 DSL 测试 + 1 项组件测试通过；不依赖 MCP/LLM API；已随 v0.5.0 发布 |

## 4. 开源项目登记

| 项目 | 版本 | 许可 | 文件 | 用途 |
| --- | --- | --- | --- | --- |
| md3Music | 6.3.0 | — | 3244 | Android/TV 外壳 |
| lx-music-desktop | v2.12.7 | Apache-2.0 | 817 | 内核参考 |
| lx-music-mobile | v1.9.3 | Apache-2.0 | 751 | 内核主体 |
| EchoMusic | 2.3.3-beta.5 | GPL-3.0 | 1695 | PC 外壳 |
| musicdl | 2.14.2 | PolyForm Noncommercial 1.0.0（项目方已授权） | `open-source/musicdl` | ABC 补充音源协议参考 / Python 引擎候选 |

**注意**：EchoMusic 是 GPL-3.0，有传染性。PC 端衍生需开源。

## 5. 可复用资产（来自 ll music）

| 资产 | 位置 | 行数 | 复用方式 |
| --- | --- | --- | --- |
| lin-runtime.js | `ll music/testing/lin-android/assets/lin/` | 402 | 直接搬 |
| musicsdk.bundle.js | 同上 | 8354 | 直接搬 |
| lin_runtime.dart | 同上 | 386 | 直接搬 |
| luolin_source_service.dart | `ll music/main-code/lib/services/lin/` | 481 | 改造 |
| candidate_pool.dart | `ll music/main-code/lib/data/repositories/` | 193 | 直接搬 |
| lin_alive_state_machine.dart | `ll music/main-code/lib/services/lin/` | 112 | 直接搬 |
| lin_source_updater.dart | 同上 | 84 | 直接搬 |
| lin_url_probe.dart | 同上 | 72 | 直接搬 |

## 6. 变更日志

2026-12-30 v0.6.0 双渠道发布。本地构建一次，GitHub 与 Gitee 分发同一 APK，三处 sha256 一致。酷我车机源待定未纳入。release 真机回归因设备解锁确认未完成。

2026-12-30 T-213 静音长稳 1802 秒通过，自动切歌 54 次、停滞 0 次，前台与后台各约 15 分钟。

2026-12-30 T-210 至 T-212 完成，103 项回归、Android 静音轨道与两次独立包启动通过，未替换正式安装。

2026-12-30 T-209 调度首批全败立即补位、全部失败提前结束，明确区分超时与已被其他候选抢先。

2026-12-30 T-208 审计服务器日志，按上传版本区分取链、搜索、预热与调度结果。

2026-12-30 T-207 修复偏好冒充音源返回档位、切档复用旧直链和汽水源误标无损，补充首次进度音质字段。

2026-12-30 T-206 修复直接装载期间暂停后平台自动续播、旧进度及定位误计。

2026-12-30 T-205 修复失效的播放器测试替身，补充歌词版本用例。对齐 M85、账号、搜索与双渠道发布说明，修正历史性能验收结论。

| 日期 | 变更 |
| --- | --- |
| 2026-12-02 | 项目建立。定名 XY Music / 星缘音乐。建私有仓库。拉入 4 个开源项目。五项文档 v0.0.1 |
| 2026-12-02 | **md3Music 原始构建跑通**（lite flavor，133.1 MB APK）。解决三处环境问题：Flutter PATH、Gradle OOM、磁盘不足 |
| 2026-12-02 | **实机验证通过**。包名 `com.zymaicode.xingyuan` 与 ll music 的 6 个包共存无冲突 |
| 2026-12-03 | 应用名覆盖为「星缘音乐」，桌面可与 ll music 区分 |
| 2026-12-03 | **M1 内核跑通**：落雪 lx.* 运行时在 Android WebView 完整验证，五平台源全部注册，真实搜索返回数据 |
| 2026-12-03 | **完整链路打通**：7 源自更新成功 → 星海源加载 → 五平台注册 → 搜索 → **取址拿到真实 320k URL** |
| 2026-12-03 | **M3 端到端播放成功**：just_audio 真实出声，进度 00:26→02:04 持续推进。关键：必须照抄 fork 的 AudioPlayer 构造参数 |
| 2026-12-03 | **M2 治理层完成**：多源对比（2 个可用/1 个毒源）+ 三件套（685 行）+ 实机验证（15→5 组，一次命中） |
| 2026-12-03 | **落雪取址接入播放器**：桥接层完成，实机 1.6s 取址成功。酷狗 API 不再参与取址。账号链路置空 |
| 2026-12-03 | **M3 核心播放闭环完成**：12 处酷狗取址全部收敛到 `_resolveUrlByXy`，界面显示高亮+均衡器动画，AudioTrack started |
| 2026-12-03 | **M4 搜索+歌词接入落雪**：搜索实机 30 条正确映射；歌词实机 44 行 6217 字符 |
| 2026-12-03 | **M5 治理层持久化完成**：健康度跨重启累积，毒源连续 3 次超时自动熔断 |
| 2026-12-04 | **M6 多平台+歌单+可视化**：候选数 1→15；熔断改冷却；治理页上线 |
| 2026-12-04 | **M7 并发抢答+音质降级**：4个一批并发，78ms命中；降级链全接 |
| 2026-12-04 | **M8 源自愈 + Rust 立项**：huibq 误拉黑自动修复（候选19）；Rust 3单元 18/18 一致 |
| 2026-12-04 | **M9 Rust 全单元 + FFI 桥接**：7单元47测试；C FFI 7符号 + Dart 绑定 |
| 2026-12-04 | **M10 Android 交叉编译 + 真机接入**：4ABI，设备确认 Rust v0.1.0 加载；动态批大小 59ms 命中 |
| 2026-12-04 | **M11 歌词补完**：AM播放页+车机模式接入落雪，歌词链路 4/4 完成 |
| 2026-12-04 | **M12 系统化验证**：发现2个真实bug（Rust加载依赖数据、歌词平台错配），均已修复 |
| 2026-12-04 | **M13 验证补完**：歌单确认不可接入(ID体系不兼容)；车机歌词代码级验证通过 |
| 2026-12-04 | **M14 文档对齐**：PRD/TRD/README 升至 v0.2.0，如实反映能力边界 |
| 2026-12-04 | **M15 memory沉淀 + 搜索并发化**：9份记录；搜索 12.7s→5.8s |
| 2026-12-04 | **M16 流式搜索**：首批 1.75s 显示（原 5.8s），累计 7.3 倍提速 |
| 2026-12-04 | **M17 搜索磁盘缓存**：三层缓存，重启后重复搜索瞬时 |
| 2026-12-04 | **M18 对标 ll music**：补 URL 探测（死链不再虚高），发现需改异步 |
| 2026-12-04 | **M19 格式守卫 + 负反馈**：两项均 fail-open，不误伤正常播放 |
| 2026-12-04 | **M20 主动探测 + 源校验**：打通解码探测链路；网络护栏；修复误杀 fish |
| 2026-12-04 | **M21 护栏落地 + 取链追踪**：护栏接入 _bridgeHttp（零误拦）；追踪按歌曲聚合 |
| 2026-12-05 | **M22 启动性能**：debug 首帧 9405→2787ms；**澄清 release 仅 834ms，之前误判** |
| 2026-12-05 | **M23 音源管理**：补上完全缺失的导入能力（文本/URL），校验 7/7 + 护栏 17/17 |
| 2026-12-05 | **M24 A+B+C**：歌单编辑页 + 搜索防重/输入边界 + 诊断探针；确认双源并列不迁移 |
| 2026-12-05 | **M25~M28 全面复用 ll music**：55 文件 14712 行并入，删除自研 1450 行；音源管理 6 页面 1936 行；直链 25min TTL；modules 逐目录对齐 |
| 2026-12-06 | **M29 54 文件判定**：9 项值得补 / 45 项不补；结论「缺的不是实现，是调用」 |
| 2026-12-09 | **M30~M33 九项全部落地**：歌词校准 4 处接线 + 账号切换清云缓存 + 来源徽章 + 两级确认 + 歌单导入 964 行；编译 0 error，首帧 2905ms |
| 2026-12-09 | **M34 歌词根因定位**：`lyric-utils-kg.js` 的 decodeKrc/decodeTlrc 是占位抛错，bundle 也没导出 getLyric —— 歌词链路整条断在看不见的地方 |
| 2026-12-10 | **M35 歌词全链路修复**：移植真实 decodeKrc（zlib inflate + XOR）+ bundle 导出 getLyric + 三级链路（内置→脚本→酷狗兜底）；实测命中 1238 字符 |
| 2026-12-10 | **M36 P0 审计与单源收敛**：搜索页双源标签移除、失败分类脱离酷狗登录态（否则未登录时任何落雪失败都被判鉴权失败）、4 个取词入口补 kgHash、124 处「洛林」→「落雪」、新增 `verify-lin-bundle.mjs` 10/10 |
| 2026-12-10 | **M37 性能与可复现构建**：搜索结果缓存（10min，单次切歌重复搜索归零）、musicInfoCache 30min TTL、bundle 构建流程补回（vendor 93 文件 + esbuild，300.8KB）—— 这条补掉了歌词 P0 的另一半成因 |
| 2026-12-10 | **M38 发布工程**：46 处品牌文案 + 用户协议按真实实现修正 + `XyDiag`（release 写轮转日志，终结「线上无痕迹」）；GitHub 更新通道指向本仓库 + `release.yml`；CI 20m53s→10m0s；版本基线改 v0.1.0 并修 `storeFile` 解析 |
| 2026-12-13 | **M72 v0.1.32 日志全维度分析收尾**：用户要求「日志一次性读完、一次改完」。补完剩余维度（按设备/日期拆分、`kw` 摘要、player 序列完整性、资源快照、时间线空洞、埋点存在性）。**结论**：下载 6MB/s、导入 376 首成功、歌单一致、播放序列未完成 0、`audioPlayers:1` 稳定、网络失败 0、`error` 0 —— 前几版修复全部生效。**新修**：导入探测 46s→2s、`kw` 参数名、`home.load` 加错文件 |
| 2026-12-13 | **M71 v0.1.31 预热与止损**：日志全面分析（3621 事件/66 文件）。**验证结果**：下载 58MB/9.5s=6MB/s（v0.1.25 生效）、QQ音乐导入 376 首成功（v0.1.30 生效）、歌单一致（v0.1.28 生效）、网络 0 失败。**新发现**：取链端到端 21–47s 而单次仅 0.6–1.2s，差额全在 `ensureReady()` 装载 9 个 JS 源（7 次黑洞对应 7 次冷启动）→ 改启动预热；源超时后仍硬等 3 档音质 → 加止损 |
| 2026-12-12 | **M70 v0.1.30 导入入口修复**：用户怀疑「导到酷狗账号」，查证正确。`ImportPlaylistPage` 三个 Tab 中，链接导入(`importPlaylistByUrl`)与截图导入(`importPlaylistByImages`)调的是酷狗 `add_task` 云接口，歌单进酷狗账号 → 星缘只读本地所以看不到。链接导入改走落雪本地链路，截图导入暂停 |
| 2026-12-12 | **M69 v0.1.29 导入修复**：用户报「导入 QQ 音乐歌单显示成功但列表没有」。日志无 `playlist.create` 事件 → 导入未执行。三处串联：`parse` 对空 list 返回 ok、`probeKugou` 得空候选、`_importLin` 静默 return。另发现 `probeKugou` 逐首串行导致一次导入让播放请求 `totalMs` 涨到 48 秒；**并且它就是 `/search` 高频调用的真凶**（每探测一首发一次搜索） |
| 2026-12-12 | **M68 v0.1.28 显示缓存修复**：v0.1.27 修了数据源（`songsInMemory=3` 已一致）但页面仍空。真因是 `_displaySongs` 带缓存，首次 build 存了空列表，`localSongs` 赋值后未失效。**教训：埋点能看到「数据到了」，看不到「渲染没刷」**，UI 层需要独立断言 |
| 2026-12-12 | **M67 v0.1.27 埋点铺开 + 构建提速**：用户要求「一次性挖完日志、不要修一点发一版」「不要等问题出现再埋点」「查构建为什么慢」。定位「我喜欢」差 1 条（内存 vs 磁盘双源）。埋点覆盖更新下载/歌单 CRUD/首屏分项/搜索缓存。构建查出 16 核机器上 Gradle 单线程跑（`parallel` 未开），开并行 + 缓存后 245.5s→185.9s。Kotlin 增量在 Windows 含空格路径下 AssertionError，回滚保持关闭 |
| 2026-12-12 | **M66 v0.1.26 日志驱动修复**：首次用上报日志分析，发现 `/album/detail` 一分钟 50 次（`_fillPersonalFmAlbumNames` 无并发限制）。同时定位用户报的「歌单显示数量、点进去空」= `FavoriteListsCache` 缓存的是酷狗歌单，本地模式下未清理导致列表停在云端快照。服务端加 `/list` `/export` 只读接口 + 本机 `sync.ps1`，日志分析不再依赖 SSH |
| 2026-12-12 | **M65 v0.1.25 下载线路**：用户反馈「开代理直连 GitHub 仍很慢」。查出真凶是 `validateStatus` 接受 200~299 —— 代理/镜像忽略 Range 返回 200+整包时，每段都把 55MB 全写进去、长度校验失败、重试重下，4 段×5 次最多 1.1GB。修复为严格 206 + 降级单流。同时按用户要求把智能分流换成手动选择（直链/镜像），智能分流代码保留未删 |
| 2026-12-12 | **M64 v0.1.24 日志上报**：用户要求「上报完整运行日志、事无巨细」。服务端部署在腾讯云 43.134.40.182（Python3 零依赖 + Caddy 路径反代，复用 chuanyunyunzang.art 免备案免 DNS 改动）。客户端 `XyEvent` 写 JSONL、`DiagnosticReporter` 攒 64KB gzip 上报（断点续传 + 退避）。埋点四处收口覆盖全 App。踩坑：Dio `post<List<int>>` 未设 `responseType: bytes` 导致强转崩溃，报错仅显示 `[unknown]: null` |
| 2026-12-12 | **M62 v0.1.23 歌单全链路本地化收尾**：删歌（`removeSong`）、改名（`rename`）、一起听选歌器（`asBriefs`/`favorites`）。至此歌单读/写/增/删/改全部本地，不再调用任何酷狗歌单接口 |
| 2026-12-12 | **M61 v0.1.22 本地化补齐**：v0.1.21 置空后失效的功能在本地重建 —— 加歌（`add_to_playlist_dialog` 走 `asBriefs`/`addSong`）、关注歌手（`LocalFollowRepository`）、收藏专辑（`LocalFavStore`）。三个仓储的 `accountResolver` 统一接 `CloudOutboxRunner.currentAccountId` |
| 2026-12-12 | **M60 v0.1.21 隐私修复**：审计发现 `uploadPlayHistory`/`reportListenEvent`/`reportPersonalFmAction` 默认开启、登录即上报（违反 R-5）。连同 9 个写用户酷狗数据的接口一起置空，累计 21 个。全部「置空不删」，`kKugouCloudPlaylistSync=true` 可恢复。保留云盘/评论/一起听/已购/视频收藏（功能本身基于酷狗） |
| 2026-12-12 | **M59 v0.1.20 虚拟「我喜欢」**：`asBriefs()` 注入 `sys:favorite`，内容由 `FavoritesRepository` 单一真值提供，避免双写不一致 |
| 2026-12-11 | **M58 v0.1.19 双向切断**：用户澄清「酷狗只解决账号，星缘的歌单歌曲与酷狗无关，不读也不写」。v0.1.17 只切了读、v0.1.18 还做了一次导入，均不到位。本版在 API 层拦断 5 个歌单方法 + 关闭导入（`kImportKugouPlaylistsOnce=false`）。`getPlaylistSongsByListid` 保留 —— 还要服务公开歌单解析 |
| 2026-12-11 | **M57 v0.1.18 歌单切本地**：`LocalPlaylistRepository.asBriefs()` 把本地 Playlist 投影成 `KugouPlaylistBrief`（listId=本地 id），按铁律 8 用适配层替代 UI 改造；`importFromKugou()` 每账号只读导入一次（prefs 标记幂等）；列表/新建/详情全走本地，详情复用 T-093 的 `localSongs` 分支跳过云端加载 |
| 2026-12-11 | **M56 v0.1.17 切断云端收藏**：真机发现登录后自动拉取酷狗「我喜欢」整表（上游 md3Music 固有行为，酷狗概念版外壳）。新增 `kKugouCloudPlaylistSync=false` 集中开关，`loadFavorites` 跳过整表同步、`loadCloudFavoriteSongs` 返回空。歌单列表仍走 `/user/playlist`，待 v0.1.18 连导入一起做 |
| 2026-12-11 | **M55 v0.1.16 账号启用**：用酷狗账号作为星缘账号（不读酷狗云端歌单）。接线歌单账号归属；游客歌单首次登录自动并入；歌单与收藏需登录（统一引导）。关键发现：登录/多账号/收藏隔离/成员灰化/outbox 早已实现，断点只有 `accountResolver` 没接 |
| 2026-12-11 | **M54 v0.1.15 自动检查 + 后台保活**：冷启动/每日自动探测（24h 成功 / 4h 失败节流，同版本每天最多弹一次）→ 直接弹面板；下载状态搬出面板（`UpdateDownloadController`）+ `dataSync` 前台服务，关面板/切后台都不中断。参考 dsh-Go 的 `update_launch_check` / `update_state` / `update_sheet`（只借鉴设计） |
| 2026-12-11 | **M52/M53 v0.1.13/0.1.14 线路实时择优**：旧实现只在开始前测速一次排序，之后全程按那个顺序用 —— 用户实测的「前半截国内快、后半截国外快」正是它的死穴。现在每条线路有 EWMA 滚动评分，每段实测吞吐反馈回去，下一段按最新评分选线；段 2→4 提高切换粒度，并发仍限 2。线路抽象支持直链/前缀反代/模板三形态，加 Gitee、Gitlink、自建 CDN 只改一行配置。真机日志：4 条线路各自探测 + 初始评分 + 段级选线 |
| 2026-12-11 | **M51 v0.1.12**：图标白底改浅蓝满铺（flood fill）；修「换了图标却不生效」—— alias 启用状态由系统持久化，覆盖安装不重置，启动时按偏好自愈（一致则 no-op，不触发桌面刷新） |
| 2026-12-11 | **M50 v0.1.11 自有图标**：换成浅蓝唱片 + 星座心形（768px PNG 替换上游 webp）；「还原旧版本 App 图标」仍保留上游旧图作对照 |
| 2026-12-11 | **M49 v0.1.10 取链指标**：新增 `LinMetrics`（P50/P90/成功率/最慢源×平台，最近 200 次真实播放取链），音源页可见。让「点了半天才响」第一次可量化 |
| 2026-12-11 | **M48 v0.1.9 音源生命周期**：修「源更新只覆盖 2 个源、其中一个是旧快照」；更新走镜像；音源页加「在线更新脚本」。真机：更新 **9/9 成功**，重启后巡检可用组合 **4 → 13**（xinghai/xinglan 从全平台失败恢复到各 3 平台可用） |
| 2026-12-11 | **M47 v0.1.8**：可选参数全量审计（69 命中 / 2 要改）；修歌词桥顺序 —— 取链时存好的元数据本该给歌词复用，但 `fetchLrc` 第一步就跑最慢的预热，缓存等于没建 |
| 2026-12-11 | **M46 v0.1.7**：`resolveFor` 的 `songId` 由可选改必填（v0.1.6 那个「缓存恒为 0」的根因就是一个静默默认值）；更新面板跳过 Markdown 水平线。CI 的 CHANGELOG 提取本次实测正常（Release 正文顶部即 v0.1.7 改动） |
| 2026-12-11 | **M45 v0.1.6**：修「音源探测缓存永远是 0/0」—— 三处 `resolveFor` 漏传 `songId`，`saveUrl` 从未执行（跨会话直链缓存也一直没生效）。真机复验：播放后探测报「缓存 4/4 OK」。更新面板改为「更新内容优先」，数据源是仓库根 `CHANGELOG.md` |
| 2026-12-11 | **M44 v0.1.5**：断点续传（同版本同一目标文件 + 分段保留 + append 续写 + 换版清理）；下载进度补剩余时间；可播性预演恢复（先 `ensureReady()`，拿不到源就放弃预演）。真机：0.1.4 → 0.1.5 应用内升级成功，搜索无红字 |
| 2026-12-11 | **M43 v0.1.4 修搜索误报**：v0.1.3 真机复现「冷启动首次搜索整屏 85 条全标红全源失联」（预演时源未就绪 → 必然全失败）。关闭预演着色（开关保留），标注改为后验（真取链失败才标）。真机复验：搜索结果全干净，无红字 |
| 2026-12-11 | **M42 v0.1.3**：更新面板 Markdown 渲染（表格/标题不再裸奔）+ 失败原因四分类 + 灰化标记闭环（`_markLinFailed` 原是死代码，标记只写不清）。真机验证：0.1.2 → 0.1.3 应用内升级成功，下载 7.71 MB/s |
| 2026-12-10 | **M41 v0.1.2 应用内更新**：不再跳浏览器下载。镜像测速择优（直连 / ghfast.top / gh-proxy.com）+ 2 段并发 + sha256 校验 + 安装前 APK 自检（包名/签名）+ 系统安装器。真机全链路：22:50 测速 → 23:02 校验通过 → 23:03 安装完成，版本 0.1.2、本地数据保留。顺带修掉「检查更新一直都是坏的」（中文 User-Agent 让 dart:io 请求前抛异常） |
| 2026-12-10 | **M40 v0.1.1**：首个源就绪即放行（原等 helloworld 失效源 8s）；helloworld 默认禁用；直链缓存不再虚报音质；缓存失效自愈；13 处关键静默失败留痕；首页错误态友好化；订正 `XY_RUST_GOV` 虚构开关与 MAP 过时引用。CI 出包 + 覆盖安装真机回归通过 |
| 2026-12-19 | **对齐原 musicdl 修复歌词漂移**：咪咕搜索时长为空导致酷狗候选选到短版本歌词；按原项目取咪咕 `lyricUrl`/listen `lrcUrl`、5sing `dynamicWords`，咪咕 listen-url 真实时长回填播放器；真机日志 `migu_direct ok=true` |
| 2026-12-19 | **云渡真实播放四项修复**：搜索按匹配度排序去重（原唱/翻唱/伴奏/DJ/Live 按意图），点播直连原曲目，歌词原平台/酷狗候选按版本时长匹配，评论按原平台映射并支持汽水/5sing 回退；真机验证云渡 Migu 曲目直连 FLAC、歌词显示、评论 20 条加载 |
| 2026-12-19 | **搜索页云渡与落雪并列**：歌曲结果新增落雪源/云渡源双源分段；云渡结果独立并发加载、来源标签与点播；搜索与云渡页面口径统一为“搜索并列、取链落雪优先云渡补位” |
| 2026-12-19 | **云渡音源页对齐落雪源页**：健康度仪表、总开关、逐源启停/排序/一键检测与治理入口；B 路配置持久化并作用于取链，C 路源清单服务端托管；洛林统一总览同步已启用数量 |
| 2026-12-19 | **Dart与C路打磨**：B 路单源搜索 8 秒超时、汽水详情 8 分钟缓存；C 路新增 SodaDirect、并行直连搜索、`/resolve_song` 多源顺序回退；线上默认 `KuwoDirect,SodaDirect`，实测搜索 3 行约 0.9 秒、Soda 解析约 0.5 秒、默认回退 Soda 约 2.5 秒 |
| 2026-12-19 | **Dart B 路补齐汽水音乐**：新增并注册 `SodaSource`，默认云渡 B 路现含 7 个国内源（咪咕/5sing/网易云/酷我/酷狗/QQ/汽水）；真实网络验证匿名联想搜索、整曲解析 HTTPS 直链与试听片段拒绝；千千仍为未注册草稿 |
| 2026-12-19 | **Dart B 路补齐国内主流源**：新增酷我、酷狗、QQ 三个 Dart 源并注册，默认云渡 B 路现含 6 个国内源（咪咕/5sing/网易云/酷我/酷狗/QQ）；真实网络验证酷我 FLAC、酷狗 128k、QQ FLAC；千千仍为未注册草稿 |
| 2026-12-19 | **云渡命名与洛林双音源 UI 落地**：musicdl 对外名云渡；音源首页改名洛林音源并展示统一总览；落雪/云渡二级页和各自治理分开；歌曲标签改为 lx*/yd* 短码；真机 UI 验证通过 |
| 2026-12-19 | **C 路再提速**：服务端加入 keep-alive/300 秒搜索缓存与 `/resolve_song` 合并端点；Dart remote 通过 `MusicDlMetadataResolver` 单请求完成搜索-匹配-解析，真机热路径降至 2.5–3.5 秒，播放器 ready 与播放命令正常 |
| 2026-12-19 | **C 路 KuwoDirect 加速**：服务端新增直连酷我搜索/取链适配，公网搜索约 3.9 秒、解析约 2.1 秒；真机 remote 搜索约 6.3 秒、匹配成功、解析约 1.5 秒，播放进度正常推进 |
| 2026-12-19 | **B+C 双路打通**：B 路默认启用 native_dart 并补并发去重；C 路服务端默认酷我，真机 remote 已命中酷我、取链、播放器 ready 并接受播放命令；服务端支持轮询合并与直链 resolve 复用 |
| 2026-12-19 | **B 路真机验证网易云 + 多源轮询合并**：修复首源占满 limit 丢弃其他源的问题，新增单元测试；真机 native fallback 命中网易云 128k 并进入预取 |
| 2026-12-19 | **B 路新增网易云 Dart 源**：公开搜索 + enhance player url 实测搜索 3 条、解析 320k HTTPS 直链；B 路现有咪咕、5sing、网易云三源 |
| 2026-12-19 | **用户决策删除 A 路本地 Python**：移除 Dart 适配、Android 隔离目录、配置分支与 Chaquopy PoC 工作树；musicdl 后续仅保留 B 路 Dart + C 路服务端，全力投入 B+C |
| 2026-12-19 | **ABC 第二层验证**：C 路服务端上线并验证（5sing 可用，VPS 咪咕空响应）；B 路新增 5sing Dart 源；native_dart 真机 fallback 完成搜索+FLAC 取链+预取；Chaquopy PoC 确认完整依赖受阻（pycryptodomex≥3.23）；A 路是否保留交由用户决策 |
| 2026-12-20 | **网页 AI 指令 DSL 落地（F-024）**：独立 `xy_instruction` 服务与「AI 指令」独立页；我的页替换签到日历入口；规则+歌单摘要复制、JSON 严格校验、dry-run diff、确认后单次批量写本地、本次撤销；15 项单测 + 1 项组件测试通过；不依赖 MCP/LLM API；已随 v0.5.0 发布 |
| 2026-12-20 | **QQ 原生源搜索回退**：实测 musicu 搜索返回 module code 2001，智能框接口返回带 songmid 的候选且 vkeys 取链可用；`QQSource.search()` 增加先主搜索、再智能框回退、最后主搜索重试；3 项单测通过；已随 v0.5.1 发布 |
| 2026-12-21 | **v0.5.3 发布**：版本号 0.5.3+83；更新面板进度修复、DSL 下一阶段扩展、功能反馈与改进建议渠道；CHANGELOG 与五项文档同步 |
| 2026-12-21 | **功能反馈与改进建议渠道**：新增客户端反馈页与识别码（账户尾号+Android标识+反馈编号）、设置入口、匿名提交；服务端新增 /feedback 提交/查询接口并部署验证；服务层 4 项 + 页面 2 项测试通过 |
| 2026-12-20 | **DSL 下一阶段扩展（待发版）**：按评估清单完成 P0/P1/P2：提示词意图分流与防重复、完整歌单复制、inspect/list 结果卡、keep_songs/clear/move/restore_order/trim/split、多字段排序、OR 筛选、本地收藏增删与撤销、identity 去重 opt-in、M3U/JSON 导入导出、持久化 5 批撤销；49 项 DSL/页面测试通过 |
| 2026-12-20 | **更新面板“准备中”修复（待发版）**：定位 Gitee 兜底缺 APK size 导致 total=0；补 HEAD Content-Length、未知总大小进度文案与通知栏不确定进度、未知长度单流下载；新增 4 项测试并通过更新相关 12 项 |
| 2026-12-20 | **v0.5.2 发布**：版本号 0.5.2+82；AI 指令 DSL 可用性修复、11 种操作/where 筛选器/健壮性、全链路日志埋点；CHANGELOG 与五项文档同步 |
| 2026-12-20 | **AI 指令 DSL 全链路日志埋点（已随 v0.5.2 发布）**：新增统一 telemetry 层与 `playlist.instruction.*` 事件，覆盖解析/计划/逐操作/预览/执行/撤销/提示词/页面动作与失败分支；不记录原始输入与用户歌单内容；32 项测试通过 |
| 2026-12-20 | **AI 指令 DSL 复查修复（待发版）**：sourceTag 空值归一为 kugou；op 名称大小写/空格兼容；引擎直接调用拒绝空 where/空来源/非法 limit；畸形输入仅返回错误；测试增至 29 项 |
| 2026-12-20 | **AI 指令 DSL 功能扩展与健壮性（待发版）**：新增 7 种歌单/歌曲级操作与 where 筛选器；补齐极端输入与资源上限校验；删除歌单预览/撤销链路；网页 AI 规则与页面使用说明同步；25 项测试通过 |
| 2026-12-20 | **AI 指令 DSL 可用性修复（待发版）**：解析器放宽常见 AI 输出变体，页面新增使用说明/三步引导/歌单列表/空态/示例/自动滚动/错误修复提示；摘要样本 20→5；DSL 18 项测试通过；debug APK 构建通过 |
| 2026-12-20 | **v0.5.1 发布**：版本号 0.5.1+81；诊断隐私/容量/鉴权修复、客户端超时/VIP 退避/默认源调整、QQ 原生源智能框搜索回退；CHANGELOG 与五项文档同步 |
| 2026-12-20 | **线上日志审计与修复**：完整分析 xy-logs 72k 事件、xy-musicdl 179 请求、Caddy/系统/认证日志；确认云端旧部署慢与客户端旧版本样本为主；修复账号 meta 脱敏（服务端生效并随客户端 v0.5.1 发布）、日志容量/保留、token fail-closed、SSH 加固、客户端超时/退避/默认禁用失效预热源；新增 3 项单测；QQ 源已修复并随 v0.5.1 发布；公网端口隔离待后续 |
| 2026-12-20 | **v0.5.0 发布**：版本号 0.5.0+80；新增 AI 指令 DSL（我的页替换签到日历）；合入后置的曲目归一与指纹验证模块（不接入搜索/播放/推荐）及测试；CHANGELOG 与五项文档同步 |
| 2026-12-20 | **曲目归一与指纹验证后置**：方案 B 模块（元数据归一 + 声学指纹）完成并验证（52 单测/98.1% 覆盖率/真机 WAV 冒烟）；按用户决策暂不接入搜索、播放和候选池；曲库分布式指纹采集计划同步后置，要求 opt-in、去标识、异步批量上传与服务端校验聚类 |
| 2026-12-18 | **v0.3.5 发布**：公告中心移动到「我的」页、设置归类、后台更新下载完成自动重弹；更新检查超时与源预热坏源超时收尾。GitHub/Gitee 双发验证通过 |
| 2026-12-18 | **musicdl ABC 开工**：创建可溯源快照（`pre-musicdl-20261218` @ `d2a37a7`，v0.3.5 @ `28145dc`）；落地通用 `MusicDlEngine` 协议与默认关闭 fallback；B 路咪咕源真实验证通过；A 路隔离骨架与 C 路服务端桥完成初版；五项文档已同步 |
| 2026-12-10 | **M39 v0.1.0 上线**：仓库转 PUBLIC、正式签名 APK 55.1MB 进 Release、匿名三条 URL 全 200、冷启动 988ms；公开前脱敏；产物归档 `dist/`；LX Music 轮方法论 + 90 条经验并入 `docs/` 与 `memory/from-lx-music/` |

## 7. 备忘

### 7.1 当前状态（2026-12-10）

- 已发布 **v0.1.48**：搜索三 TAB 补齐（专辑/歌手/歌单全部可进详情页）。
- 版本单一来源：`open-source/md3Music/pubspec.yaml`（`0.1.48+54`）与根 `VERSION`（`0.1.48`）已同源。
- **发布流程（v0.1.38 起）**：`\.\release-both.ps1 -Tag vX.Y.Z`（本地构建一次 → 同一文件传 GitHub + Gitee → 闭环验证三处 sha256）。CI 只构建不发布。
- **Gitee 仓库**：`zymaicode/XingYuanMusic`（**必须公开**，新仓库默认私有会导致匿名下载 403）。
- **服务器**：`/opt/xy-sources/`（音源镜像 + config.json），SSH 需 Clash 规则 `IP-CIDR,43.134.40.182/32,DIRECT`。
- **远程配置端点**：`https://chuanyunyunzang.art/xy-sources/config.json`（改参数不发版）。
- **音源镜像端点**：`https://chuanyunyunzang.art/xy-sources/<name>.js`（服务器 `/opt/xy-sources/`，`locked.txt` 可锁定某源不跟上游）。
- **日志端点**：`https://chuanyunyunzang.art/xy-logs/ingest`（Token 见服务器 `/opt/xy-logs/env`）。
- **日志落盘**：`/opt/xy-logs/data/<日期>/<设备哈希>/<时间戳>-<版本>.jsonl.gz`，保留 7 天后由客户端删除本地副本。
- ✅ **歌单相关已零酷狗接口**：读列表、新建、删除、加歌、删歌、改名、排序、封面（本地不提供封面功能）。
- **本地存储清单**：`LocalPlaylistRepository`（歌单）、`FavoritesRepository`（红心）、`LocalFollowRepository`（关注歌手）、`LocalFavStore`（专辑等通用收藏），键全部带账号后缀。
- **总开关**：`lib/core/config/xy_cloud_playlist_policy.dart` 的 `kKugouCloudPlaylistSync`（false = 与酷狗云端数据隔离）。
- ⚠️ **未完成**：往本地歌单加歌/删歌尚未接上（v0.1.20）。
- **账号口径**：`kg:<userid>` / `local:guest`；歌单本地 id 形如 `local:<微秒>`。
- ⚠️ **未完成**：歌单列表/新建/改名/加歌仍写酷狗云。切本地前必须先做一次性导入（否则违反红线 R-3）。
- **账号口径**：`kg:<userid>`（已登录）/ `local:guest`（游客），与 `CloudOutboxRunner.currentAccountId()` 同源。
- 账号策略已同步至 CLAUDE §5、PRD FR-06/07 和 TRD §9。
- ⏳ **未验证**：v0.1.15 的新面板 UI（稍后/立即更新/后台运行）需要设备处于**旧版本**时才会弹出 —— 本轮设备已是最新，留待下一版发布时确认。
- **线路表**：`lib/modules/update/apk_route.dart` 的 `kUpdateRoutes`（4 条：GitHub 直链 / gh-proxy / ghfast / ghproxy.net）。加线路只改这一处。
- **图标体系**：现代图标 = `mipmap-nodpi/ic_launcher.png`（无 adaptive xml，系统按 legacy 遮罩处理）；旧版图标 = `drawable*/ic_launcher_legacy_cropped`（`.LauncherLegacyIcon` alias，供「还原旧版本 App 图标」）。
- **ABCE 进度**：A（音源生命周期）✅ v0.1.9 ｜ B（可观测化）✅ v0.1.10 ｜ C（PRD/TRD 同步）、E（关键路径 catch）**待做**。
- 发版流程新增一步：先在 `CHANGELOG.md` 写本版改动，再改版本号打 tag（CI 会读它生成 Release 正文）。
- ⚠️ **v0.1.3 有已知问题**（搜索可能整屏误标），Release 正文已加升级提示；不要停留在 0.1.3。
- 更新链路自检：`设置 → 关于 → 更新最新版本` 走 GitHub API（直连→镜像）→ 应用内下载 → 自检 → 系统安装器。
- **进度事实源**：本文件（里程碑 + 任务板）+ `testing/rust-migration/` 与 `testing/lin-runtime/` 的实测报告。其余文档不再承载进度。
- PRD / TRD 已更新到 v0.5.12 / v0.5.16（2026-12-20），头部对齐已发布 v0.5.2，并补记曲目归一/指纹验证后置方案、AI 指令 DSL、线上日志审计修复、QQ 源回退、DSL 可用性修复（T-199）、功能扩展/健壮性（T-200）与全链路日志埋点（T-201）；正文其余历史差异按需继续同步。

### 7.2 下一阶段候选（均未开工）

| 项 | 前置条件 |
| --- | --- |
| PC 端 EchoMusic（GPL-3.0，衍生需开源） | 先决定是否接受传染性许可 |
| Android TV flavor 实机验证 | 需 TV 设备或模拟器 |
| 首页与酷狗体系的边界决策 | 见 7.3 第 1 条 |

### 7.3 已知未闭事项（不阻塞已发布版本）

| # | 项 | 证据 |
| --- | --- | --- |
| 1 | 首页发现页仍全部依赖酷狗接口（每日推荐 / 新歌速递 / 热搜 / 榜单），与「只做落雪源」的表述不一致。发版按「保留」处理，**决策见 [`DEC-0003`](memory/decisions/DEC-0003-kugou-home-retained.md)** | `discover_page.dart` 33 处 + `home_discover_refill.dart` 8 处 `KugouApiClient` |
| 2 | 静默 `catch (_) {}` 仍有 92 处；`XyDiag` 只覆盖取链 3 处 + 歌词 5 处 | 本轮实测计数；`c02c5ea` 说明「其余 87 处不是同一类问题，不做盲目加日志」 |
| 3 | ~~`helloworld` 源上游已失效，每次启动白等约 8s~~ → **v0.1.1 已修**：默认禁用 + 首个源就绪即放行（实测 268ms） | `9319921` |
| 4 | `testing/rust-migration/MAP.md` 仍在引用已随 M25 删除的自研文件（`xy_candidate_pool.dart` / `xy_health_matrix.dart` / `xy_scheduler.dart`） | M25 删除 1450 行自研代码后未回写 MAP |
| 5 | 分区契约与现实不符：`main-code/` 与 `toolchain/scripts/` 为空，全部接入代码在 `open-source/md3Music/` 内（事实上的 fork，非只读上游） | 目录实测；**已由 [`DEC-0002`](memory/decisions/DEC-0002-md3music-fork.md) 定案** |
| 6 | 签名私钥只在本地两处（`backup/private-sensitive/` 与 `open-source/md3Music/android/` 副本），均已被 gitignore、git 历史无记录；**仍需离线备份**：丢失将导致已安装用户永久无法升级 | `127ee05` 记录；`git log --all -- '*.jks'` 为空；`git check-ignore` 命中 |
| 9 | ~~更新说明按纯文本显示~~ → **v0.1.3 已修**：轻量 Markdown 渲染（标题/表格/行内代码） | `UpdateNotesView` |
| 10 | 应用内更新尚未覆盖：`PackageInstaller` 会话安装（少一次系统弹窗）、极端弱网（<10KB/s） | `UPDATE-PORT-REPORT.md` §6.4 |
| 17 | **桌面图标 alias 状态跨安装保留**：`LauncherModernIcon`/`LauncherLegacyIcon` 的 enabled 由系统持久化，覆盖安装不重置。v0.1.12 加了启动自愈（以偏好为准）；但若用户**主动切过**旧图标，更新后仍是旧图 —— 那是预期行为，需自己关掉开关 | `MainActivity.syncLauncherIconFromPrefs` |
| 15 | **`kDefaultDisabledSources` 只在首次运行生效**：`resolveDisabled` 见已有 key 就直接返回用户值，所以后加的默认禁用项对老用户无效（v0.1.9 新增的 `xinghai2` 在老设备上仍会加载）。修法二选一：① 对 `retired` 集合每次强制禁用 ② 在加载层按脚本 `@name` 去重（后者更根本） | `luolin_source_bootstrap.dart:47` |
| 16 | **两套源更新器并存**：`lin_source_updater`（bootstrap 用，v0.1.9 已修）与 `xy_source_updater`（`xy_source_manager`/自检页用，走 ghproxy、7 源、`sixyin` 路径漏了 `archive/`）。应当合并成一套 | `xy_source_updater.dart:36-48` |
| 14 | **小米（HyperOS）装第三方 APK 有多层系统确认**：本轮实测依次遇到「安装未知应用」授权 → 「正尝试安装应用」确认 → **未查询到 ICP 备案信息**（继续安装）→ **未通过安全检测勾选框 + 继续更新**。这些是 OEM 行为，应用层绕不过；也说明 `PackageInstaller` 会话安装的收益有限（装自己时进程会被杀，还拿不到结果） | 2026-12-11 真机 |
| 13 | **断点续传只做了代码级验证**：当前网络 7.7 MB/s，55MB 十几秒下完，没能构造「下到一半杀进程」的真机场景。弱网升级时会自然验证；若要主动验证可把网速限到 100KB/s | v0.1.5 |
| 11 | ~~可播性预演着色被关闭~~ → **v0.1.5 已恢复**（`kPrescreenColorEnabled=true` + `ensureReady()` 门禁），真机复验无红字 | `search_page.dart` |
| 12 | 版本号语义：v0.1.4 实际是 v0.1.3 的 bug 修复（因更新检查比 versionName，同版本号发不出），Release 说明里已注明 | v0.1.4 Release |
| 7 | **失败标记未随成功清除**：搜索列表偶见某首歌标红「全源失联」，但同一首随后又能正常播放（v0.1.1 真机复现）。失败态与播放态来自两条独立链路，需统一状态源 | 真机截图：列表标红 + 底部播放条同时在播 |
| 8 | 文档曾记载**不存在的编译期开关** `XY_RUST_GOV`（全仓库 0 命中）。v0.1.1 已在 TRD/README/AGENT/DEC-0001 订正。教训：沿用旧文档的断言前必须 grep 验证 | `561431a` |
