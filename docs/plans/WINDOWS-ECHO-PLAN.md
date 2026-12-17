# Windows 端初步方案（EchoMusic 外壳）

> 状态：方案已固定，2026-12-17；实施未开始。
> 方向：仿照 Android 端 md3Music 的分层，外壳使用 EchoMusic（Electron + Vue 3 + TypeScript）。
> 说明：许可证与首版范围仍需在开工前确认；本文件是初步方案，不是已完成的 Windows PRD。

## 1. 目标与边界

- 保持 EchoMusic 的桌面 UI/交互，不重建 UI。
- 复用落雪内核脚本与 Android 已验证的搜索、取链、歌词、音质降级、源健康/熔断、诊断规则。
- 核心能力作为 EchoMusic 内置模块接入，不通过第三方插件市场分发。
- 先完成搜索 + 播放 + 歌词 + 源治理的最小闭环，再补账号、收藏、更新等完整度。

## 2. 分层映射

| Android（md3Music） | Windows（EchoMusic） | 处理方式 |
| --- | --- | --- |
| Flutter UI | Vue3 + Electron UI | 保留 EchoMusic 界面，仅做名称/图标适配 |
| lib/services/xy_bridge（Dart） | src/renderer/services/xy + src/main/xy（TS/Node） | 按行为移植搜索、取链、歌词、缓存、诊断桥接 |
| LuolinRuntime + WebView 内核 | Electron 隐藏渲染页/受控 JS 运行时 | 复用落雪 JS bundle 与源脚本，适配宿主接口 |
| lib/services/lin（Dart 治理） | TS 治理模块 + 可选 Rust N-API | 先移植并对照 Android 规则；Rust 治理优先走 N-API |
| xy_governance.dll（Dart FFI） | echo-xy-governance 原生模块 | 复用 EchoMusic 已有 Rust/N-API Windows 构建链 |
| LinGovernanceDb / SharedPreferences | EchoMusic SQLite + 本地配置 | 映射源健康、URL 缓存、偏好与日志状态 |
| XyEvent / DiagnosticReporter | TS 诊断模块 + EchoMusic 日志/更新设施 | 保留结构化事件和上传阈值 |
| GitHub/Gitee 更新 | EchoMusic 现有 updater | 修改渠道配置，不重造更新器 |

## 3. 预计目录

```text
open-source/EchoMusic/
  src/main/xy/                  # 主进程：本地服务、取链、诊断、更新
  src/renderer/services/xy/    # 渲染层：搜索、播放桥、缓存适配
  src/renderer/plugins/xy/     # audioSource 解析器接入
  src/shared/xy/               # 共享类型、事件字段
  server/module/xy/            # 如需服务端搜索/歌词模块
  native/xy-governance/        # Rust N-API 治理模块（可选）
  resources/lin/               # 落雪 bundle 与源脚本
```

以上目录是计划草案；实际改动只写 `xy_*` 文件或在既有文件用 `[XY]` 标记，保证可整体摘除。

## 4. 分阶段计划

### 阶段 0：决策与文档

- 确认是否接受 EchoMusic 的 GPL-3.0-only 许可证及衍生开源义务。
- 确认 `open-source/EchoMusic/` 是否作为与 md3Music 同等地位的受控 fork 写入区。
- 写 Windows 专属 PRD/TRD，并排 ARD 任务。

### 阶段 1：播放最小闭环

- Windows 搜索歌曲；
- 落雪多源取链和音质降级；
- 接入 EchoMusic 播放器并播放；
- 歌词获取；
- 冷启动预热与后台预取；
- 源失败、超时、熔断后换源；
- 基础播放失败诊断日志。

### 阶段 2：源治理与设置

- 源启停、导入、在线更新；
- 健康度、熔断、候选源排序；
- 源治理面板；
- SQLite 持久化健康状态和 URL 缓存；
- 诊断上报与远程配置。

### 阶段 3：应用工程与完整度

- 星缘音乐名称、图标、关于页；
- Windows 安装包（NSIS）、更新线路、签名；
- x64/arm64 构建验证；
- 账号、收藏、歌单边界；
- 与 Android 共用的回归样本和验收清单。

## 5. 关键风险与约束

- GPL-3.0 衍生版本需按许可证提供对应源码。
- Android Dart 不能直接在 Electron 中运行，桥接/治理需 TS/Node 移植；Rust 治理可通过 N-API 复用。
- 落雪运行时依赖的宿主接口需在 Electron 中适配，不能假设脚本原样运行。
- 两端逻辑需共享规则和回归样本，避免长期漂移。
- EchoMusic 自带音源解析/插件阶段，必须明确星缘源与现有源的优先级与兜底顺序。
- 原生模块需处理 Windows x64/arm64 编译、签名、打包和缺失回退。

## 6. 开工前待确认

1. 是否接受 GPL-3.0-only，并允许将 EchoMusic 作为受控 fork 写入？
2. 首版范围是否按“搜索 + 播放 + 歌词 + 源治理”开始？
3. 游客可用还是首版必须接酷狗账号？是否需要与 Android 共享歌单/收藏？
4. 先只做 Windows x64 NSIS，还是同时支持 arm64？
5. 默认更新线路选择 GitHub 还是 Gitee？
