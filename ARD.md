# ARD — XY Music 进度与任务

> 版本 v0.0.1 ｜ 更新 2026-12-02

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
| M4 | 置空功能接入（评论等显示暂不可用） | 待开始 |
| M5 | PC 端（EchoMusic） | 待开始 |
| M6 | Rust 迁移（独立推进） | 待开始 |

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
| T-007 | 治理层设计文档 | M2 | TODO | — |
| T-008 | Rust 子区立项（照 ll music ADR） | M6 | TODO | — |

## 4. 开源项目登记

| 项目 | 版本 | 许可 | 文件 | 用途 |
| --- | --- | --- | --- | --- |
| md3Music | 6.3.0 | — | 3244 | Android/TV 外壳 |
| lx-music-desktop | v2.12.7 | Apache-2.0 | 817 | 内核参考 |
| lx-music-mobile | v1.9.3 | Apache-2.0 | 751 | 内核主体 |
| EchoMusic | 2.3.3-beta.5 | GPL-3.0 | 1695 | PC 外壳 |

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
