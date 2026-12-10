# TRD — 技术需求文档（Technical Requirements Document）

> 项目代号：**LX Music**（以落雪核心/底层为基础的 Windows + Android 双端音乐平台）
> 文档版本：v1.2.0（2026-11-12：§16.3 发布密钥与轮换流程；§20 子应用架构重建；版本 0.0.3 适配）
> 归属：五项文档之一（CLAUDE.md / AGENT.md / PRD / TRD / ARD）
> 上位文档：[docs/PRD.md](PRD.md) v1.1.0（需求基线）、[CLAUDE.md](../CLAUDE.md) v1.0.0（宪法）、[AGENT.md](../AGENT.md) v1.0.0（协作规范）
> 配套架构文档：[docs/architecture/overview.md](architecture/overview.md)、[module-map.md](architecture/module-map.md)、[data-model.md](architecture/data-model.md)、[ipc-contract.md](architecture/ipc-contract.md)
> 状态：基线已建立（M0 出口物），随技术方案落地持续修订
> 最后更新：2026-11-12

---

## 1. 本文档的定位与回溯规则

### 1.1 只写「怎么实现」

| 文档 | 回答 | 本文件的态度 |
| --- | --- | --- |
| PRD | 做什么 / 不做什么 / 怎么算做完 | 只引用编号，不改写需求 |
| **TRD（本文）** | 怎么实现 / 模块边界 / 接口与数据 / 构建与验证 | 给出可执行契约，可被测试与代码直接引用 |
| ARD | 拆成哪些 T-xxx、做到哪一步 | 本文的模块与任务边界是 ARD 拆解依据 |

### 1.2 技术需求编号（TR-xx）

本文每条实现契约都挂一个 **TR 编号**，并在 §17 追溯矩阵中回指 PRD 的 FR/NFR。没有 TR 依据的代码不得进入 main/（CLAUDE.md 铁律 7）。

| TR 组 | 覆盖范围 | 对应 PRD |
| --- | --- | --- |
| TR-01 ~ TR-05 | 音源接入、统一检索、统一实体、健康降级、脚本导入 | FR-01 ~ FR-05 |
| TR-10 ~ TR-14 | 播放队列、失败跳过、音质降级、歌词、系统媒体控制 | FR-10 ~ FR-14 |
| TR-20 ~ TR-22 | 目录扫描与增量索引、标签解析、本地/在线合并 | FR-20 ~ FR-22 |
| TR-30 ~ TR-32 | 歌单 CRUD 与排序、外部歌单导入、我喜欢/最近播放 | FR-30 ~ FR-32 |
| TR-40 ~ TR-42 | 批量下载与续传、命名模板、元数据写入 | FR-40 ~ FR-42 |
| TR-50 ~ TR-53 | 迷你模式/托盘、全局快捷键、主题、桌面歌词窗口 | FR-50 ~ FR-53 |
| TR-60 ~ TR-62 | 数据库持久化与自检、配置脱敏导出、代理 | FR-60 ~ FR-62 |
| TR-70 ~ TR-77 | 启动/内存/响应/容错/沙箱/隐私/可维护/可移植 | NFR-01 ~ NFR-09 |
| TR-80 ~ TR-84 | 契约取证流程、双端一致性、脚本引擎双端兼容、证据可追溯、逆向区隔离 | FR-70 ~ FR-73、NFR-10 ~ NFR-11 |

### 1.3 结论先行

技术基线不是从零选择，而是**在 opensource/lx-music-desktop v2.12.6 已验证的栈上做减法与加固**：

1. **保留**：Electron + Vue 3 + TypeScript + webpack 多目标构建 + better-sqlite3(WAL) + BrowserWindow 沙箱窗口 + WebAudio 播放内核 + 可插拔脚本音源协议（lx.* v2）。
2. **加固**（与参考实现明确分叉）：音源沙箱窗口从 `sandbox: false` 改为 `sandbox: true` + 主进程代发网络；数据库自检失败从「关闭即返回 null」改为「隔离坏库 → 自动重建 → 报告诊断」；新增 schema 迁移器；新增本地曲库扫描索引（参考实现**没有**该能力）。
3. **不做**：内置平台官方音源直链解析（参考实现已把内置 `musicUrl` 全部下线，见 §5.7 实测说明）、DRM/私有加密格式、云端账号体系、内容再分发。
4. **双端**：Windows 端沿用桌面参考实现的 Electron 栈；Android 端复用移动参考实现的脚本协议与数据格式，**契约同源、外壳分治**（外壳选型见 D-19 / §13.6）。两端共用 §5 的 Provider 契约与 §6 的数据模型，差异只能落在已登记的端能力白名单。
5. **取证前置**：落雪底层能力没有公开文档，因此**任何外部契约在使用前必须被证实**。取证区 `reverse/` 的 `FIND-xxxx` 是 `main/` 唯一可采信的结论来源，工具只引用 `E:\vibe coding\Ghidra\tools`（§19）。

---

## 2. 技术选型与理由

### 2.1 运行时与框架基线（实测版本，来自只读区 package.json）

| 层 | 选型 | 版本（实测） | 事实来源 |
| --- | --- | --- | --- |
| 运行时 | Electron | **42.11.6** | opensource/lx-music-desktop/package.json devDependencies |
| 运行时约束 | Node / npm | node >= 22、npm >= 8.5.2 | 同上 engines |
| UI 框架 | Vue | **~3.3.13** | 同上 dependencies |
| 路由 | vue-router | ~4.5.1 | 同上 |
| 状态 | 无第三方状态库（ref/reactive/computed/watch 自封装） | — | src/common/utils/vueTools.ts 被 src/renderer/store/index.ts 引入 |
| 语言 | TypeScript | **5.9.3** | devDependencies |
| 打包 | webpack + webpack-cli | **5.106.2** / ^7.2.3 | devDependencies |
| 本地库 | better-sqlite3 | **^13.0.3** | dependencies |
| 媒体解析 | music-metadata | **^11.15.0** | dependencies |
| 标签写入 | node-id3 | ^0.2.9（+ 自带 flac 元数据写入实现） | dependencies / src/common/utils/musicMeta/ |
| HTTP | needle（lyswhut fork）+ tunnel + undici | github fork / ^0.0.6 / ^7.29.1 | dependencies |
| 日志 | electron-log | ^5.4.4 | dependencies |
| 打包产物 | electron-builder / electron-updater | ^26.15.7 / 6.8.9 | devDependencies |
| 原生并发 | Web Worker（new Worker(new URL(...))） | — | src/renderer/worker/utils/index.ts、src/main/worker/utils/index.ts |
| 移动参考 | react-native / react | **0.73.11** / 18.2.0 | opensource/lx-music-mobile/package.json |

本项目沿用上表作为**技术基线**，并把版本写入 main/package.json；偏差必须在 §2.3 决策表登记。

### 2.2 与开源参考实现的取舍对比

| 维度 | 参考实现（lx-music-desktop v2.12.6 / mobile v1.9.2） | 本项目（v1.0.0 决策） | 理由 |
| --- | --- | --- | --- |
| 进程模型 | main + 主渲染进程 + 歌词渲染进程 + 音源沙箱窗口；无 worker_threads | main + 主渲染 + 歌词渲染 + 沙箱窗口 + **3 个 worker_threads（db / download / indexer）** | 万级曲库索引与批量下载不得阻塞 UI 与主进程 IPC（NFR-03） |
| 主窗口隔离 | nodeIntegration: true、contextIsolation: false、sandbox: false（实测 src/main/modules/winMain/main.ts） | nodeIntegration: false、contextIsolation: true、preload 暴露 window.lx.api 白名单 | 主窗口不再直连 Node；渲染层只能走 IPC（NFR-06） |
| 脚本沙箱 | 独立 BrowserWindow：contextIsolation: true、nodeIntegration: false、sandbox: false，preload 内直接持有 needle/zlib/crypto | 独立 BrowserWindow：sandbox: true，preload 只做 IPC 桥；网络/加解密由主进程执行 | 把 needle、zlib、crypto 从 preload 移入主进程，脚本窗口不再具备任何 Node 能力；代价是每请求多一次 IPC（脚本调用频次低，可接受） |
| 内置音源 | 检索/榜单/歌词/图片等实现保留；**播放地址（musicUrl）已全部注释下线**，仅 user_api 提供地址 | 内置音源只做「检索元数据 + 榜单 + 歌词/图片」；播放地址只走 Provider（自带实现或脚本）且必须可配置、可关闭 | 见 §5.7；内置直链随平台风控失效，硬编码不可维护（PRD §7.4） |
| 本地曲库 | 仅支持单文件解析（music-metadata 解析单个文件封面/歌词），**未发现目录扫描与索引模块、未引入 chokidar 等监听库** | 新增 library 子系统：目录扫描（可中断）+ 增量索引 + FTS5 检索 | FR-20/21/22 是 P0 需求，参考实现无法直接复用，必须自研 |
| 数据库健康 | verifyDB 比对 sqlite_master 与声明 DDL；失败时 main/app.ts 弹窗提示并把 lx.data.db（含 -wal/-shm）改名为 .bak 后重建空库（有「让位重建」，但无恢复导出、无诊断入口）；迁移仅有 version 1 → 2 的单条分支 | verify 失败 → 隔离坏库（.corrupt-时间戳）→ 空库重建 + 尽力导出 recovery JSON → 诊断页告警；迁移表 schema_migration 顺序执行 + 迁移前快照 | FR-60 要求「可恢复 + 可诊断」，仅让位重建不够 |
| 配置存储 | electron-store（JSON）存设置、脚本、榜单快照；SQLite 存业务数据 | 同构：设置走 JSON（原子写），业务数据走 SQLite；**凭据单独走 safeStorage 加密文件** | FR-61/NFR-07 要求导出默认脱敏；凭据与设置分离才能保证「脱敏导出」不靠字段名单硬编码 |
| 同步 | 自带局域网同步（main/modules/sync/，ws ^8.21.3） | **v1 不做**（PRD §3.2 Out of Scope）；仅保留数据格式兼容 | 范围收敛 |
| 外部控制 API | main/modules/openApi/（HTTP 控制） | **v1 不做**（P2 再评估） | 非 PRD 需求，先降攻击面 |
| 播放内核 | 渲染进程 HTMLAudioElement + WebAudio 图（10 段 Biquad + Convolver + Panner + AudioWorklet 变速变调）+ navigator.mediaSession | 同方案保留，新增播放状态机与失败跳过策略 | 零原生依赖即可获得 SMTC/MPRIS/Now Playing 与三平台一致行为（FR-14） |
| 歌词 | 自研 lyric-font-player（common/utils/lyric-font-player/），支持 lxlyric 逐字 | 保留思路，重写为可单测的纯函数解析器 + 独立歌词窗口 | FR-13 要求偏移可调、无歌词优雅降级，解析必须可测（tests/00-unit） |
| 移动端（Android） | RN 0.73.11 + 原生 QuickJS（UserApiModule / QuickJS.java）跑脚本 | **Android 端在范围内**：复用其脚本协议、存储分片与原生 QuickJS 通道；应用外壳（RN 复用 / 原生 Kotlin / 混合）待 M1 显式 DEC（D-19） | PRD §3.1 双端；复用底层而非整仓分叉（PRD §1） |

### 2.3 关键技术决策表

| # | 决策 | 备选 | 结论 | 理由 |
| --- | --- | --- | --- | --- |
| D-01 | 桌面壳 | Electron 42 / Tauri 2 / Wails | **Electron 42.11.6** | 参考实现已验证；Chromium 媒体栈自带 MediaSession/SMTC/MPRIS；Node 生态（better-sqlite3、music-metadata、node-id3）可直接复用；Tauri 需自研媒体会话与 WebView 差异适配 |
| D-02 | UI 框架 | Vue 3 / React 18 | **Vue 3.3 + TypeScript** | 与参考实现一致，组件与交互范式可复制改造；团队无 React 存量 |
| D-03 | 构建 | webpack 5 多目标 / Vite / esbuild | **webpack 5 多目标**（main、renderer、renderer-lyric、sandbox-preload） | 参考实现已把 4 个 target 验证到可发布；主进程需 CommonJS + 原生模块 external，Vite 需额外插件且原生模块路径易错 |
| D-04 | 进程内建库 | better-sqlite3 / node:sqlite / lowdb | **better-sqlite3 ^13（WAL）** | 同步 API 适合 worker 线程内批量事务；WAL 兼顾读写；参考实现已验证可用 |
| D-05 | 主窗口隔离 | contextIsolation + preload 白名单 / 参考实现的 nodeIntegration | **contextIsolation: true + nodeIntegration: false** | 主窗口代码量最大、攻击面最大；白名单化后渲染层拿不到 require |
| D-06 | 脚本沙箱载体 | BrowserWindow(contextBridge) / node:vm / isolated-vm / QuickJS(wasm) | **BrowserWindow + contextBridge**（sandbox: true） | 进程/站点级隔离强于 vm（vm 不是安全边界）；isolated-vm 需原生编译、三平台构建成本高；QuickJS 与桌面参考协议不一致（移动端才用 QuickJS）。保留 sandbox: false 作为回退 |
| D-07 | 脚本网络出口 | 脚本窗口直连 / 主进程代发 | **主进程代发**（needle + tunnel 代理） | 统一审计点：域名/体积/超时/代理集中控制；脚本窗口无 require |
| D-08 | 脚本协议 | lx.* v2（参考实现）/ 自定义 RPC / 直接 import | **lx.* v2 兼容** | 生态脚本可直接复用（PRD §7.5）；字段与长度限制沿用实测值（§5.8） |
| D-09 | 状态管理 | 自封装 reactive / Pinia / Vuex | **自封装分片 reactive store**（src/renderer/stores/） | 与参考实现一致、零额外依赖；Pinia 引入第二套响应式语义与 devtools 依赖 |
| D-10 | 播放实现 | 渲染进程 WebAudio / 主进程 ffmpeg / mpv | **渲染进程 WebAudio** | 见 D-01；DRM 与私有加密格式不在范围 |
| D-11 | 歌词解析 | 自研纯函数解析器 / lrc-file-parser（参考移动端） | **自研纯函数 + 快照测试** | 需同时支持 LRC/TLRC/RLRC/lxlyric 逐字；纯函数可在 tests/00-unit 直接覆盖 |
| D-12 | 本地索引检索 | SQLite LIKE / FTS5 / 内存索引 | **FTS5（unicode61）+ LIKE 回退** | 万级曲库模糊检索需 <100ms（NFR-03）；FTS5 随 SQLite 内置，无额外依赖；中文分词局限用「字段前缀 + LIKE 回退」兜底 |
| D-13 | 增量扫描判定 | mtime+size / 内容 hash / inode | **mtime + size 为主，duration 抽样校验为辅** | 全量 hash 在万级无损文件上不可接受；抽样校验抵消「touch 但不改内容」误判 |
| D-14 | 下载续传 | Range + 校验末块 / 无视续传 / 外部工具 | **Range + 末块哈希校验**（参考实现已验证 resumeLastChunk） | 服务器内容不一致时能发现并重下，避免拼出坏文件 |
| D-15 | 测试框架 | node:test（内置）/ vitest / jest | **M0/M1 现状：node --test（零第三方依赖，已实测 61/61 PASS）；M1 之后是否引入 vitest 覆盖率、Playwright 浏览器级 E2E，作为一次显式 DEC 决策再定** | 现阶段 main/ 尚为空骨架，引入框架等于先造工具再等被测对象；node:test 已能覆盖替身契约测试与门禁判定（退出码）。证据：tests/_reports/20261109-2031-all/report.json |
| D-16 | 设置持久化 | electron-store / 自写 JSON / SQLite | **自写 JSON 原子写（tmp + rename）** | 设置变更频繁且需可回滚；electron-store 与 Electron 权限模型演进耦合，自写约 60 行即可满足原子性 |
| D-17 | 凭据 | safeStorage 加密文件 / 明文 JSON / 系统密钥链库 | **safeStorage（Electron）+ 独立文件 secrets.enc** | NFR-07 要求凭据仅存本地；导出按文件结构天然排除凭据 |
| D-18 | 包管理 | npm / pnpm / yarn | **npm（npm ci + lockfile）** | 参考实现 engines 标注 npm >=8.5.2；原生模块（better-sqlite3）在 pnpm hoist 下需额外配置，收益不足 |
| D-19 | Android 端外壳 | 复用 RN 0.73.11（照移动参考改）/ 原生 Kotlin + Compose / Web 壳（Capacitor 等） | **待 M1 显式 DEC**（预设：优先「原生 Kotlin 壳 + 复用移动参考的 QuickJS 脚本模块与数据契约」，避免 RN 版本锁死） | Android 端要长期维护，RN 0.73.11 已偏旧且与桌面栈（Vue/TS）不共享；原生壳能直接用 QuickJS 原生模块并控制后台播放/通知栏；在 DEC 前本节只作契约级描述（§13.6） |
| D-20 | 逆向工具接入方式 | 复制进仓库 / 只引用外部目录 | **只引用**：工具根固定 `E:\vibe coding\Ghidra\tools`，仓库内零工具本体 | NFR-10；工具量大（Ghidra 发行包 + JDK 依赖）、许可与体积都不适合入库；外部目录可独立升级 |
| D-21 | Android 原生层分析位置 | Windows 侧 Ghidra / WSL Ubuntu-24.04 / 远端 | **WSL Ubuntu-24.04**（`rea-wsl.ps1`） | 实测：Windows 侧 rea 的 Ghidra provider 只接受 PE，对 arm64 ELF 直接拒绝；apktool 在 REA 中经 Node `execFile`（无 shell）调用，无法执行 Windows 的 .cmd/.bat 启动器（§19.3） |

---

## 3. 总体架构

### 3.1 进程与线程清单

| 单元 | 类型 | 职责 | 生命周期 |
| --- | --- | --- | --- |
| main | Electron 主进程（Node 22） | 窗口/托盘/快捷键、IPC 路由、Provider 调度、网络代理出口、脚本沙箱宿主、DB worker 客户端 | 应用级 |
| renderer | BrowserWindow（Vue 3） | UI、播放内核（WebAudio）、歌词滚动、状态分片 | 应用级 |
| renderer-lyric | 独立 BrowserWindow | 桌面歌词显示（置顶、穿透、偏移） | 跟随设置开关 |
| sandbox | 独立 BrowserWindow（sandbox: true） | 执行用户音源脚本，仅 window.lx 协议 | 切换/重载音源时重建 |
| db.worker | worker_threads | SQLite 全部读写、迁移、自检、快照 | 应用级（懒启动） |
| download.worker | worker_threads | 下载队列、Range 续传、标签写入 | 应用级（懒启动） |
| indexer.worker | worker_threads | 目录遍历、元数据解析、指纹计算 | 扫描任务期间 |

ASCII 全景（详见 [architecture/overview.md](architecture/overview.md)）：

~~~
┌─────────────────────────────────────────────────────────────────────────────┐
│ Electron main (Node 22)                                                     │
│  app/bootstrap ─ paths ─ single-instance ─ protocol(lx://)                   │
│  ipc/registry ──▶ services/provider ─▶ providers/{kw,kg,tx,wy,mg}            │
│              ──▶ services/player ───▶ (命令下发给 renderer)                   │
│              ──▶ services/download ─▶ download.worker                        │
│              ──▶ services/store ────▶ db.worker (better-sqlite3, WAL)        │
│              ──▶ services/sandbox ──▶ [sandbox BrowserWindow]                │
│  net/egress (needle + tunnel 代理) ◀── 脚本请求 / Provider 请求               │
└──────────┬───────────────────────────────┬──────────────────────────────────┘
           │ ipcMain  (contextBridge 白名单) │ worker_threads postMessage
┌──────────▼───────────────┐   ┌───────────▼──────────────┐   ┌──────────────┐
│ renderer (Vue3 + TS)     │   │ renderer-lyric           │   │ sandbox      │
│  views / stores / player │   │ 置顶 / 穿透 / 偏移        │   │ 用户脚本 lx.* │
│  WebAudio + mediaSession │   └──────────────────────────┘   └──────────────┘
└──────────────────────────┘
           │ HTTPS（经 net/egress，可配代理）
┌──────────▼──────────────────────────────────────────────────────────────────┐
│ 第三方平台接口 / 脚本声明的自建服务                                            │
└─────────────────────────────────────────────────────────────────────────────┘
~~~

### 3.2 分层与依赖方向（硬约束）

~~~
shared  ←  main / renderer / renderer-lyric / worker      （只允许单向被依赖）
main    →  shared, worker(客户端)                          （不得 import renderer）
renderer→  shared                                           （不得 import main，不得 require Node）
lyric   →  shared
worker  →  shared, Node 内置模块                            （不得 import main/renderer）
~~~

- **违反依赖方向 = 构建失败**：由 main/config/eslint-rules.cjs 的 no-restricted-imports 阻断（TR-76）。
- shared/ **禁止出现** import from electron、fs、child_process；只允许纯 TS 与类型。
- renderer/ 访问系统能力一律经 window.lx.api.*（preload 白名单），禁止 @electron/remote。

### 3.3 四条关键数据流

1. **搜索（FR-02）**：renderer 发起 provider:search → main/services/provider/dispatcher 并行扇出到已启用 Provider（Promise.allSettled）→ 单源超时 8s / 全局 10s → 逐源回传（流式 provider:search-partial）→ renderer 合并展示，失败源标灰。
2. **播放（FR-10/11/12）**：播放内核请求 provider:get-url → 主进程按「首选音质 → 降级序列 → 备用源」求解 → 返回 {url, quality} → 渲染层设置 audio.src 并进入状态机。
3. **下载（FR-40）**：renderer 提交任务 → main/services/download/queue 落库 download_task → download.worker 拉取并执行 Range 续传 → 进度事件回推 → 完成后写标签。
4. **脚本音源调用（FR-05）**：main/services/provider → sandbox/rpc（requestKey + 20s 超时）→ 沙箱脚本 lx.on('request') → 脚本回传 → 主进程校验（URL 长度/协议、歌词长度）→ 结果回渲染层。

---

## 4. 目录与技术分区契约

### 4.1 仓库分区（已落地，与 CLAUDE.md 一致）

| 分区 | 路径 | 权限 | 本项目的使用规则 |
| --- | --- | --- | --- |
| 主代码区 | main/ | 读写 | 唯一可发布来源；只接受 test-gate 放行的代码 |
| 测试区 | tests/ | 读写 | 10 个子区（00-unit…90-sandbox）与 _reports/_cases/_fixtures |
| 工具链区 | toolchain/ | 读写 | scripts/（8 个已存在脚本）、hooks/、templates/、bin/ |
| 开源参考区 | opensource/ | **只读** | lx-music-desktop（2.12.6）、lx-music-mobile（1.9.2）；复制改造必须登记（§4.5） |
| 备份区 | backup/versions、backup/private | 读写 | 版本快照须脱敏；私密区永不外传 |
| 记忆区 | memory/ | 读写 | 00-index…50-tasks 六段式 |
| 文档区 | docs/ | 读写 | 本文 + architecture/ + assets/ |
| 逆向取证区 | reverse/ | 读写（**产物不入库**） | 只产出 `FIND-xxxx` 结论；工具只引用 `E:\vibe coding\Ghidra\tools`、样本只进 90-quarantine；铁律与接口见 §19 |

### 4.2 main/ 目标目录结构（本文件定义，M1 按此落地）

~~~
main/
├── package.json                  # 唯一依赖清单（含测试框架 devDeps）
├── package-lock.json             # npm ci 的锁
├── tsconfig.json                 # renderer + shared（DOM lib）
├── tsconfig.node.json            # main + worker（Node lib，无 DOM）
├── config/
│   ├── webpack.main.js           # target: electron-main
│   ├── webpack.renderer.js       # target: electron-renderer（Vue）
│   ├── webpack.lyric.js          # 歌词窗口 bundle
│   ├── webpack.sandbox.js        # 沙箱 preload + 空壳 html（renderer-scripts 等价物）
│   ├── electron-builder.yml      # 三平台 target、签名、native 模块
│   └── eslint-rules.cjs          # 依赖方向与导入白名单
├── public/                       # 托盘图标、字体、音效 IR、默认主题
└── src/
    ├── shared/                   # 进程无关：类型 / 常量 / 纯函数
    │   ├── types/                # music.ts provider.ts ipc.ts settings.ts db.ts
    │   ├── constants/            # sources.ts qualities.ts ipc-channels.ts error-codes.ts
    │   └── utils/                # result.ts normalize.ts naming.ts time.ts assert.ts
    ├── main/
    │   ├── index.ts              # 启动编排（app.whenReady → bootstrap）
    │   ├── app/                  # bootstrap.ts paths.ts single-instance.ts deeplink.ts
    │   ├── ipc/                  # registry.ts + handlers/{app,setting,provider,player,list,library,lyric,download,diag}.ts
    │   ├── services/
    │   │   ├── provider/         # registry.ts manager.ts dispatcher.ts health.ts
    │   │   ├── sandbox/          # host.ts rpc.ts script-scan.ts limits.ts
    │   │   ├── store/            # db-client.ts settings.ts secrets.ts backup.ts migrate/
    │   │   ├── player/           # controller.ts media-session.ts power-save.ts
    │   │   ├── lyric/            # service.ts desktop-lyric.ts
    │   │   ├── download/         # queue.ts naming.ts tagging.ts
    │   │   ├── library/          # scanner.ts watch.ts merge.ts
    │   │   └── diag/             # logger.ts metrics.ts report.ts
    │   ├── net/                  # egress.ts proxy.ts retry.ts（脚本与 Provider 唯一出口）
    │   └── providers/            # 内置音源实现（复制改造自 opensource，登记见 §4.5）
    │       ├── _kit/             # http.ts sign.ts crypto.ts parse.ts
    │       ├── kw/  kg/  tx/  wy/  mg/
    │       └── REGISTRY.md       # 来源/commit/许可/分叉点/同步策略
    ├── preload/
    │   ├── index.ts              # 主窗口白名单：window.lx.api
    │   └── sandbox.ts            # 沙箱协议：window.lx（lx.* v2 子集）
    ├── renderer/
    │   ├── main.ts  App.vue  router/
    │   ├── views/                # Search Playlist Library Download Settings Diagnostics
    │   ├── components/           # 播放条、列表、弹窗、图标等
    │   ├── stores/               # setting player list search download provider ui
    │   ├── composables/          # useListScroll useHotkey useMenu…
    │   ├── player/               # engine.ts queue.ts mode.ts lyric-sync.ts audio-graph.ts
    │   └── assets/  styles/
    ├── renderer-lyric/           # 桌面歌词窗口（独立 main.ts）
    ├── worker/
    │   ├── db.worker.ts          # SQLite 全部读写
    │   ├── download.worker.ts    # 下载与标签写入
    │   └── indexer.worker.ts     # 目录扫描与元数据解析
    └── lang/                     # zh-cn.json zh-tw.json en-us.json + i18n.ts
~~~

> 本树是 **Windows 端（Electron）目标结构**。Android 端不在本树内：其结构随外壳选型（D-19）在 M1 定形，当前只有契约级约定——脚本运行时复用移动参考的 QuickJS 原生模块、数据模型与字段对齐 §5.3/§6.3、配置导出格式与桌面端一致（§13.6）。

### 4.2.1 main/ 的实际落地形态（2026-11-14 登记）

§4.2 是**目标结构**，实际落地与之有差异。差异不是意外，是「先按能跑的最小形态落地、再逐步靠向目标」的结果。本节把差异**显式登记**，避免实现长期处于「无文档依据」状态（见 `docs/audit/deviation-report.md` D-05 / D-06）。

| 目标（§4.2） | 实际落地 | 差异原因 | 收敛计划 |
| --- | --- | --- | --- |
| `src/main/services/provider/{registry,manager,dispatcher,health}.ts` | `main/src/provider/{contract,index}.mjs` + `<source>/{provider,adapter}.mjs` | 契约/注册/能力分层已实现，但合并在 2 个入口文件而非 4 个 | 维持合并（4 文件在单音源规模下是过度拆分），补 `manager` 语义到 `index.mjs` 的 `selfCheck()` |
| （无对应） | `main/src/core/{search,cache,playback}.mjs` | 搜索编排 / 缓存 / 取址链在原目标里散在 `services/` 与 `renderer/player/` | 这是**新增抽象**：把「多源协作」从外壳里抽出来，供 Win/Android 共用 |
| `src/main/providers/{kw,kg,tx,wy,mg}/` | `main/src/provider/{qq,kugou,netease}/` | 只做了 3 个源，且目录名用英文全称 | 加源时按 §4.2 的短名建目录 |
| 语言：TypeScript | `.mjs`（纯 ESM） | 当前无构建链，直接跑 Node 原生 ESM，测试零配置 | M2 接 TS 构建时统一切换；**在此之前不新增 TS 文件**，避免混用 |
| `src/main/services/sandbox/` | 未落地 | 依赖 QuickJS 宿主选型（D-19） | 见 §4.2.2 |

### 4.2.2 Android 外壳的落地形态（D-19 决策：原生 Kotlin）

**决策**：Android 外壳 = **原生 Kotlin**，不采用 React Native 复刻。

| 维度 | 选择 | 依据 |
| --- | --- | --- |
| 外壳语言 | Kotlin（`main/shell-android/`） | 与 `core-kotlin` 同语言，可直接复用渲染器与校验器 |
| 界面渲染 | **WebView（Chromium）** | 包本身是 HTML+CSS；原生 View 只覆盖 18% CSS 属性（EXP-0035），flex/grid 表达不出 |
| 音源脚本执行 | **QuickJS**（`wang.harlon.quickjs:wrapper-android`） | 复用落雪移动端方案，见 `docs/audit/lx-android-architecture.md` |
| 音源能力来源 | 内置源只提供检索/榜单/歌词/图片；**播放地址只来自脚本** | §5.7 |

> 未采用 RN 的理由：RN 会引入整套 Node 生态与 Metro 构建链，而我们只需要「Kotlin 外壳 + WebView 显示 + QuickJS 跑脚本」三件事。落雪的 RN 层（`screens/`、`store/`）对我们没有复用价值——那些是**上游自己的 UI**，我们要的是三家模式的复刻，不是落雪的界面。

### 4.3 命名与路径规则

1. 目录/文件/分支全 ASCII（CLAUDE.md 铁律 6）；中文只出现在 lang/*.json 与文档正文。
2. 组件 PascalCase.vue；普通模块 kebab-case.ts；类型文件内 interface 前缀领域名。
3. IPC 通道名 domain:kebab-action，事件 domain:event-name（§12.1）。
4. 数据库表名 snake_case 单数（song、playlist_item）；索引 idx_表_列；迁移文件 NNN_slug.ts。
5. 错误码 DOMAIN_REASON 全大写（§5.9）。

### 4.4 目录级禁止项

| 位置 | 禁止 |
| --- | --- |
| src/shared | 引入 electron/fs/path（path 仅允许在 shared/utils/naming.ts 走纯字符串实现） |
| src/renderer | 引入 main/**、worker/**、fs、child_process |
| src/preload/index.ts | 暴露任何 ipcRenderer 原始对象（只暴露具名方法） |
| src/main/providers/** | 硬编码 Cookie/Token；直接发起 HTTP（必须走 net/egress） |
| 任意 | 提交 backup/private 内容、日志中的凭据（§14.3） |

### 4.5 复制改造登记（REGISTRY）

任何从 opensource/ 复制到 main/src/main/providers/ 或 main/src/renderer/player/ 的代码，必须在 main/src/main/providers/REGISTRY.md 追加一行：

| 字段 | 说明 |
| --- | --- |
| origin | lyswhut/lx-music-desktop 或 lyswhut/lx-music-mobile |
| version / commit | 实测版本号（桌面 2.12.6 / 移动 1.9.2）与提交号 |
| license | Apache-2.0（实测 package.json license 字段） |
| files | 复制范围（目录/文件清单） |
| forked | 分叉点：改了什么、为什么（必须对应 TR 编号） |
| sync | 上游同步策略（不自动同步 / 季度人工比对） |

---

## 5. 音源 Provider 抽象（TR-01 ~ TR-05）

### 5.1 Provider 能力模型

每个 Provider 声明能力矩阵，UI 与调度器据此启停入口，**不做能力探测式猜测**。

~~~ts
// src/shared/types/provider.ts
export type SourceId = 'kw' | 'kg' | 'tx' | 'wy' | 'mg' | ('user_api_' & string)
export type Quality = '128k' | '320k' | 'flac' | 'hires'   // flac24bit 归一为 hires

export interface ProviderCapabilities {
  search: boolean
  tipSearch: boolean
  songlist: boolean
  songlistDetail: boolean
  leaderboard: boolean
  hotSearch: boolean
  album: boolean
  artist: boolean
  lyric: boolean
  pic: boolean
  url: boolean                      // 是否提供播放地址
  qualities: Quality[]              // 该源可交付的音质（升序）
}
~~~

### 5.2 接口签名草案

~~~ts
export interface CallContext {
  traceId: string
  signal: AbortSignal
  timeoutMs: number                 // 默认 8000，脚本 Provider 上限 20000
}

export interface Page<T> {
  items: T[]
  total: number | null
  page: number
  pageSize: number
  hasMore: boolean
}

export interface SearchQuery { keyword: string; page: number; pageSize: number }

export interface Provider {
  readonly id: SourceId
  readonly name: string
  readonly capabilities: ProviderCapabilities
  init?(): Promise<void>
  dispose?(): void
  searchMusic(q: SearchQuery, ctx: CallContext): Promise<Page<Song>>
  searchSonglist?(q: SearchQuery, ctx: CallContext): Promise<Page<Playlist>>
  getSonglistDetail?(id: string, page: number, ctx: CallContext): Promise<Page<Song>>
  getLeaderboard?(id: string, page: number, ctx: CallContext): Promise<Page<Song>>
  getLeaderboards?(ctx: CallContext): Promise<Leaderboard[]>
  getHotSearch?(ctx: CallContext): Promise<string[]>
  getLyric?(song: Song, ctx: CallContext): Promise<LyricText>
  getPic?(song: Song, ctx: CallContext): Promise<string>
  getMusicUrl?(song: Song, quality: Quality, ctx: CallContext): Promise<MusicUrl>
  getMusicInfo?(song: Song, ctx: CallContext): Promise<Partial<Song>>
}
~~~

### 5.3 统一实体模型与字段映射（TR-03）

统一模型（本项目 v1，落库形状见 §6.3）：

~~~ts
export interface Song {
  id: string                 // <source>:<sourceId>，全局唯一
  source: SourceId
  sourceId: string
  name: string
  singers: string[]          // 拆分后数组，展示用 singers.join('、')
  album: { id: string | null, name: string | null }
  durationMs: number | null
  picUrl: string | null
  qualities: { type: Quality, size: number | null, available: boolean }[]
  extra: Record<string, string | number | null>   // 源私有字段（hash/strMediaMid/copyrightId…）
  lyricsAvailable: boolean
}

export interface Playlist { id: string; source: SourceId; sourceId: string; name: string
  cover: string | null; trackCount: number | null; creator: string | null; description: string | null }
export interface Album { id: string; source: SourceId; sourceId: string; name: string
  cover: string | null; publishDate: string | null; artist: string | null }
export interface Artist { id: string; source: SourceId; sourceId: string; name: string
  avatar: string | null; alias: string[] }
export interface QualityItem { lv: Quality; label: string; available: boolean }
~~~

映射表（源私有字段以参考实现实际字段名对齐，实测见附录 A）：

| 统一字段 | kw（酷我） | kg（酷狗） | tx（QQ） | wy（网易） | mg（咪咕） | local |
| --- | --- | --- | --- | --- | --- | --- |
| sourceId | songmid | hash | songmid / id | id | copyrightId | 文件绝对路径的 sha1 |
| name | name | name | name / title | name | name / songName | 内嵌标题 > 文件名 |
| singers[] | singer（按「、」「&」拆） | singer | singer[] | ar[].name | singer | 内嵌 artist |
| album.name | albumName | albumName | albumName / album.name | al.name | album | 内嵌 album |
| album.id | albumId | albumId | albumMid | al.id | albumId | — |
| durationMs | interval（mm:ss） | interval / duration | interval | dt | duration | 解析值 |
| picUrl | img | img | img | al.picUrl | img | 内嵌封面（缓存为文件） |
| extra | songmid | hash、albumAudioId | strMediaMid、albumMid | — | lrcUrl/mrcUrl/trcUrl | — |
| 音质 | 128k/320k/flac/flac24bit | 同左（含 hash 分档） | 同左 | 同左 | 同左 | 按文件实际（flac ≥24bit 归 hires） |

**缺失占位规范**（FR-03 验收要求）：

| 情况 | 规则 |
| --- | --- |
| 歌手缺失 | singers = ['未知歌手']；UI 灰色斜体；参与去重键时按空串处理 |
| 专辑缺失 | album = { id: null, name: null }；UI 显示「未知专辑」 |
| 时长缺失 | durationMs = null；进度条退化为不确定态；不参与去重键 |
| 音质未知 | qualities = []；capabilities.url 为 false 时前台只展示「仅歌词/仅试听」 |
| 封面缺失 | picUrl = null → 使用内置占位图 public/images/cover-default.png |
| 任何字符串字段 | 去首尾空白；null/undefined 归一为 null，**不得为空字符串** |

### 5.4 并行检索与超时隔离（TR-02）

~~~ts
// src/main/services/provider/dispatcher.ts
export async function searchAll(
  ids: SourceId[], q: SearchQuery, parent: AbortSignal, perSourceMs = 8000,
): Promise<SourceResult<Page<Song>>[]> {
  const jobs = ids.map(id => searchOne(id, q, parent, perSourceMs))
  const settled = await Promise.allSettled(jobs)
  return settled.map(settleToResult)
}
~~~

规则：

1. 单源超时 8s（脚本 Provider 放宽到 **20s**，与其 requestKey 超时一致，见 §5.8）；全局截止 10s，先到的源立即回传（provider:search-partial）。
2. 任一源失败只影响该源（status: ok / timeout / error），不 reject 整体（FR-02）。
3. 取消：renderer 发起新搜索时对旧 traceId 触发 AbortController.abort()，主进程对下游请求调用 abort()（参考实现 httpFetch(...).cancelHttp() 等价语义）。
4. 并发上限：同时活跃 Provider 请求 ≤ 6；超出排队（避免触发平台风控）。

### 5.5 健康检查与降级（TR-04）

状态机（持久化在 provider_health 表）：

~~~
disabled ──enable──▶ healthy ──连续 3 次失败──▶ degraded ──连续 5 次失败──▶ unavailable
   ▲                   ▲                          │                        │
   └──用户手动关闭──────┴────任一次成功◀───────────┴────探测成功（≤3s）◀────┘
~~~

| 项 | 取值 |
| --- | --- |
| 探测手段 | 轻量 getHotSearch 或 searchMusic(pageSize=1) |
| 探测周期 | 启动后 2s 首探；unavailable 时退避 30s → 60s → 120s（上限 300s） |
| 判定阈值 | 3s 无响应记 1 次失败（FR-04 要求 3s 内识别） |
| 播放降级 | 当前源取址失败 → 同源降音质（最多 2 级）→ 其它 healthy 源同曲（name+singer 相似度 ≥0.9）→ 失败则跳过并记录（FR-11） |
| 用户可见 | 设置页音源列表展示状态徽标 + 最近错误（码 + 时间），诊断页可看明细 |

### 5.6 Provider 注册表

~~~ts
// src/main/services/provider/registry.ts
const builtin = [kwProvider, kgProvider, txProvider, wyProvider, mgProvider]
export function resolve(id: SourceId): Provider | null
export function enabledIds(): SourceId[]          // from settings 'provider.enabled'
export function registerScript(id: SourceId, caps: ProviderCapabilities): void
~~~

- 启停状态存 settings.json 的 provider.enabled；脚本 Provider 的启用状态存 user-api.json（§6.2）。
- 注册**幂等**：重复 register 覆盖同 id 实现并 dispose 旧的。

### 5.7 内置音源与「播放地址」的现实约束（重要实测事实）

参考实现 v2.12.6 中：

- src/renderer/utils/musicSdk/api-source.js 的 allApi 内所有内置直链实现**已全部注释**，api-source-info.ts 的 sources 数组为空 → apis(source) 对内置源直接抛 Api is not found。
- 因此内置源实际只提供**检索/榜单/歌词/图片**，播放地址仅由 user_api 脚本提供。

本项目对应策略（TR-01 / TR-12）：

1. 内置 Provider 默认 capabilities.url = false，UI 对无地址的源标注「需音源脚本」。
2. 播放地址求解顺序：**当前源内置实现（若已配置且启用）→ 当前源脚本 Provider → 其它源同曲**。
3. 所有直链实现集中在 providers/源id/url.ts，允许用户级关闭；不得散落在 UI 或 store 中。
4. 内置直链属于「随平台变化的高风险区」，必须由 tests/20-api-contract 与 tests/30-platform-compat 覆盖；失效即降级为 capabilities.url=false 并在诊断页标记。

### 5.7.1 落雪音源复原原则（2026-11-14 立，优先级等同铁律）

> 本节是 §5.7 的**执行约束**，也是 `CLAUDE.md` §三之二的落地说明。

#### 单向适配

| 项 | 规定 |
| --- | --- |
| 适配方向 | **我们适配落雪**。落雪代码一行不改。 |
| 落雪位置 | `main/src/vendor/lx-music-mobile/`（只读原貌） |
| 我们的承载层 | `main/src/vendor-adapter/`（loader / 垫片 / 桥接）——**这里的代码属于我们** |
| 边界转换 | 在 `main/src/provider/<源>/lx-bridge.mjs`，落雪实体**原样透传**后再转 |

**禁止清单**（踩一条即返工）：

- ❌ 改 vendor 下任何文件（含「整理格式」「删注释」「补 import 后缀」）
- ❌ 把 `flac24bit` 改名成 `hires`、把 `singer` 拼接串改成数组
- ❌ 重写 `request.js` / `musicSdk/**` 任何文件
- ❌ 「近似实现」——凡是落雪有的能力，必须用落雪的代码

#### 运行时承载方案

落雪假设的 RN 环境，由 `main/src/vendor-adapter/` 在**运行时**满足：

| 落雪假设 | 我们的满足方式 | 类型 |
| --- | --- | --- |
| 232 处无扩展名 import | Node loader 的 `resolve` hook 补 `.js` | loader |
| `@/` 别名（5 处） | 同一 loader 映射到 `src/` | loader |
| `@/store/setting/state`（.ts） | 垫片：注入式配置对象 | 垫片 |
| `@/utils/nativeModules/crypto`（.ts） | 垫片：转发 `node:crypto` | 垫片 |
| `react-native-quick-md5` | `node:crypto` 的 md5 | 垫片 |
| `react-native-quick-base64` | `Buffer.from(x,'base64')` | 垫片 |
| `react-native-background-timer` | `setTimeout` | 垫片 |
| `pako`（deflateRaw/inflateRaw） | `node:zlib` 同名 API（实测往返一致） | 垫片 |
| `crypto-js`（1 处） | 装包（唯一真依赖） | npm |
| `Buffer`（全局 43 处） | Node 自带全局 `Buffer` | 零成本 |
| `fetch` | Node 自带全局 `fetch` | 零成本 |

#### 能力边界（实测）

| 能力 | 落雪实现 | 是否走脚本 |
| --- | --- | --- |
| 搜索 / 榜单 / 歌单 / 歌词 / 图片 / 歌手 / 专辑 / 评论 / 热搜 | `musicSdk/<源>/*.js` 本地实现 | ❌ |
| **播放地址** | 内置直链**已全部注释**（`api-source.js:19-35`） | ✅ **只走脚本** |

`apis(source)` 在非 user_api 模式下必然抛 `Api is not found`（`api-source.js:49-54`）。
这是上游**故意**的设计，不是缺陷。我们的取址必须走脚本通道。

#### 验收判据

1. `git status` 中 `main/src/vendor/**` **不得出现 M**
2. 落雪模块能通过 loader 加载并返回真实数据
3. 落雪实体字段名在边界处**保持原名**（`singer`/`_types`/`typeUrl`/`interval` 等）
4. 我们的 `contract.mjs` 扩展字段以**容纳**落雪实体，而非改造它

> 依据：用户 2026-11-14 决策「只做落雪音源的全复原，暂时不做音源管理；百分百复原，不适配、不重写、不近似」。
> 实测证据：`docs/audit/lx-android-architecture.md`；本机 Node 24 依赖实测。

### 5.8 脚本 Provider 协议（lx.* v2 兼容，TR-05）

参考实现实测协议面（src/main/modules/userApi/renderer/preload.js，version '2.0.0'、env 'desktop'）：

| 脚本可用 API | 签名 | 限制（实测） |
| --- | --- | --- |
| lx.on('request', handler) | handler({source, action, info}) → Promise | 仅支持 request 事件 |
| lx.send('inited', info) | 声明能力 | 只能一次；sources[src].type 必须为 music |
| lx.send('updateAlert', {log, updateUrl}) | 更新提示 | 只能一次；log ≤ 1024 字符 |
| lx.request(url, opts, cb) | opts: {method, timeout, headers, body, form, formData} | timeout 上限 **60000ms**，默认 60000 |
| lx.utils.crypto | aesEncrypt / rsaEncrypt / randomBytes / md5 | 无 |
| lx.utils.buffer | from / bufToString | 无 |
| lx.utils.zlib | inflate / deflate | 无 |

回传校验（主进程侧必须复刻，任何一条不满足即 SANDBOX_BAD_RESPONSE）：

| 字段 | 规则 |
| --- | --- |
| musicUrl 结果 | string、length ≤ 2048、匹配 ^https?: |
| lyric.lyric | string、length ≤ 51200 |
| lyric.tlyric / rlyric | length ≤ 5120 |
| lyric.lxlyric | length ≤ 8192 |
| pic 结果 | 同 musicUrl |
| 请求键 | requestKey 全局唯一；**20000ms 未回即超时并 reject**（实测参考实现取值） |

本项目差异（加固，对应 D-06/D-07）：脚本窗口 sandbox: true，上表所有能力均由主进程实现并经 IPC 转发；脚本侧 API 名称与语义**保持不变**以复用生态脚本。

### 5.9 错误码（TR-04/TR-05 共用）

| 码 | 含义 | 触发 | 前台表现 |
| --- | --- | --- | --- |
| PROVIDER_TIMEOUT | 单源超时 | 8s/20s 截止 | 该源标灰 + 重试按钮 |
| PROVIDER_UNAVAILABLE | 状态机 unavailable | 失败计数达阈值 | 设置页红点，自动跳过 |
| PROVIDER_PARSE_ERROR | 响应结构不符预期 | 契约校验失败 | Toast「音源返回异常」 |
| PROVIDER_RATE_LIMITED | 429/风控 | HTTP 429 或平台错误码 | 退避提示 |
| PROVIDER_URL_MISSING | 无可用地址 | capabilities.url 为 false 或全失败 | 提示切换音源 |
| SANDBOX_SCRIPT_ERROR | 脚本运行期异常 | 脚本 throw / 初始化失败 | 设置页显示脚本错误摘要 |
| SANDBOX_BAD_RESPONSE | 回传校验失败 | §5.8 校验表 | 记日志 + 视为该次失败 |
| SANDBOX_TIMEOUT | 脚本请求超时 | 20s | 同上 |

---

## 6. 数据层（TR-60）

### 6.1 存储选型与文件布局

| 数据 | 载体 | 路径（用户数据目录下） | 说明 |
| --- | --- | --- | --- |
| 业务数据 | SQLite（better-sqlite3，WAL） | data/lx.data.db | 歌单、曲目、歌词、下载、健康状态 |
| 设置 | JSON（原子写） | data/settings.json | 不含任何凭据 |
| 脚本音源 | JSON | data/user-api.json | 脚本正文 + 元信息（参考实现同名 userApi.json） |
| 凭据 | safeStorage 加密 | data/secrets.enc | Cookie/Token；导出时整体排除 |
| 日志 | 文本（electron-log） | logs/main.log、logs/renderer.log | 轮转见 §14.1 |
| 音乐库缓存 | 目录 | cache/covers/、cache/lyric/ | 可清理 |
| 快照 | 目录 | data/snapshots/lx.data.db.时间戳 | 迁移前 + 每日各保留 3 份 |

### 6.2 关键写入约定

1. 所有写操作在 db.worker 内执行，主进程只持有 client（request/response + id 关联）。
2. 多语句写操作包在 db.transaction() 中；失败整体回滚并返回 DB_WRITE_FAILED。
3. settings.json 采用 tmp + fsync + rename 原子替换；读取失败回落默认值并备份坏文件。
4. user-api.json 的脚本正文与元信息分离存储，列表接口不返回 script（对齐参考实现 UserApiInfo = Omit<..., 'script'>）。

### 6.3 表结构（DDL 即契约）

~~~sql
-- 元信息与迁移
CREATE TABLE app_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at INTEGER NOT NULL);
CREATE TABLE schema_migration (version INTEGER PRIMARY KEY, name TEXT NOT NULL, applied_at INTEGER NOT NULL);

-- 在线曲目（跨歌单去重，源私有字段进 extra）
CREATE TABLE song (
  id          TEXT PRIMARY KEY,            -- <source>:<sourceId>
  source      TEXT NOT NULL,
  source_id   TEXT NOT NULL,
  name        TEXT NOT NULL,
  singer      TEXT NOT NULL,
  album_id    TEXT,
  album_name  TEXT,
  duration_ms INTEGER,
  pic_url     TEXT,
  qualities   TEXT NOT NULL DEFAULT '[]',  -- [{type,size,available}]
  extra       TEXT NOT NULL DEFAULT '{}',
  lyrics_available INTEGER NOT NULL DEFAULT 0,
  created_at  INTEGER NOT NULL,
  updated_at  INTEGER NOT NULL,
  UNIQUE (source, source_id)
);
CREATE INDEX idx_song_name   ON song(name);
CREATE INDEX idx_song_singer ON song(singer);

-- 歌单
CREATE TABLE playlist (
  id                 TEXT PRIMARY KEY,
  name               TEXT NOT NULL,
  source             TEXT,                 -- 远程歌单来源；本地歌单为 NULL
  source_list_id     TEXT,
  cover              TEXT,
  description        TEXT,
  position           INTEGER NOT NULL,
  track_count        INTEGER NOT NULL DEFAULT 0,
  location_update_time INTEGER,
  created_at         INTEGER NOT NULL,
  updated_at         INTEGER NOT NULL
);
CREATE INDEX idx_playlist_position ON playlist(position);

-- 歌单条目（song_id 可指向 song 或 local_track）
CREATE TABLE playlist_item (
  playlist_id TEXT NOT NULL REFERENCES playlist(id) ON DELETE CASCADE,
  song_id     TEXT NOT NULL,
  position    INTEGER NOT NULL,
  added_at    INTEGER NOT NULL,
  PRIMARY KEY (playlist_id, song_id)
);
CREATE INDEX idx_playlist_item_pos ON playlist_item(playlist_id, position);

-- 本地曲目索引
CREATE TABLE local_track (
  id            TEXT PRIMARY KEY,          -- local:<sha1(path)>
  path          TEXT NOT NULL UNIQUE,
  size          INTEGER NOT NULL,
  mtime         INTEGER NOT NULL,
  title         TEXT, artist TEXT, album TEXT, album_artist TEXT,
  track_no      INTEGER, disc_no INTEGER, year INTEGER,
  duration_ms   INTEGER, bitrate INTEGER, sample_rate INTEGER, channels INTEGER,
  format        TEXT, codec TEXT,
  cover_path    TEXT, cover_hash TEXT,
  has_embedded_lyric INTEGER NOT NULL DEFAULT 0,
  fingerprint   TEXT,                      -- normalize(title)|normalize(artist)|round(duration/2)
  scan_status   TEXT NOT NULL DEFAULT 'ok',-- ok | parse_error | missing
  scan_error    TEXT,
  indexed_at    INTEGER NOT NULL
);
CREATE INDEX idx_local_fingerprint ON local_track(fingerprint);
CREATE INDEX idx_local_scan_status ON local_track(scan_status);

-- 全文检索（内容表联动；中文按 unicode61 分字 + LIKE 回退）
CREATE VIRTUAL TABLE local_track_fts USING fts5(
  title, artist, album,
  content='local_track', content_rowid='rowid', tokenize='unicode61'
);

-- 歌词缓存
CREATE TABLE lyric (
  song_id  TEXT NOT NULL,
  type     TEXT NOT NULL,                  -- lyric | tlyric | rlyric | lxlyric
  text     TEXT NOT NULL,
  source   TEXT,
  fetched_at INTEGER NOT NULL,
  PRIMARY KEY (song_id, type)
) WITHOUT ROWID;

-- 播放地址短缓存
CREATE TABLE music_url (
  song_id TEXT NOT NULL, quality TEXT NOT NULL, url TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  PRIMARY KEY (song_id, quality)
) WITHOUT ROWID;

-- 下载任务
CREATE TABLE download_task (
  id         TEXT PRIMARY KEY,
  song_id    TEXT NOT NULL,
  quality    TEXT NOT NULL,
  ext        TEXT NOT NULL,
  status     TEXT NOT NULL,                -- waiting | running | paused | done | error | canceled
  status_text TEXT,
  downloaded INTEGER NOT NULL DEFAULT 0,
  total      INTEGER NOT NULL DEFAULT 0,
  url        TEXT,
  file_name  TEXT NOT NULL,
  file_path  TEXT NOT NULL,
  retry_count INTEGER NOT NULL DEFAULT 0,
  error_code TEXT, error_message TEXT,
  created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, finished_at INTEGER
);
CREATE INDEX idx_download_status ON download_task(status, created_at);

-- 音源健康
CREATE TABLE provider_health (
  provider_id TEXT PRIMARY KEY,
  state TEXT NOT NULL,                     -- healthy | degraded | unavailable | disabled
  consecutive_failures INTEGER NOT NULL DEFAULT 0,
  last_ok_at INTEGER, last_error_at INTEGER, last_error_code TEXT, latency_ms INTEGER,
  updated_at INTEGER NOT NULL
);

-- 不喜欢
CREATE TABLE dislike (type TEXT NOT NULL, content TEXT NOT NULL, meta TEXT, PRIMARY KEY (type, content)) WITHOUT ROWID;
~~~

> 与参考实现的表结构差异：song 替代「歌单内冗余曲目 + 独立 other_source 表」的双写模型（参考实现 my_list_music_info + music_info_other_source）；playlist_item 保留顺序列；新增 local_track、schema_migration、provider_health、download_task.error_code。字段级 ER 与规范见 [architecture/data-model.md](architecture/data-model.md)。

### 6.4 迁移机制（TR-60）

~~~ts
// src/worker/migrate/index.ts
export interface Migration { version: number; name: string; up(db: Database): void }
export function migrate(db: Database): { from: number; to: number; applied: number[] }
~~~

规则：

1. app_meta('schema_version') 为当前版本；首次建库写入 SCHEMA_VERSION（本项目起始值 **1**，与参考实现 DB_VERSION='2' 无关，避免语义混淆）。
2. 迁移文件 src/worker/migrate/001_init.ts、002_add_local_fts.ts … 严格递增；up 内部不得 await（better-sqlite3 同步）。
3. 执行前复制库文件到 data/snapshots/，保留最近 3 份；每步迁移包事务；任一步失败 → 回滚该步 + 中止 + 诊断页报 DB_MIGRATION_FAILED（不静默跳过）。
4. 禁止降级：目标版本 < 库版本时拒绝启动业务逻辑，进入只读诊断模式并提示（避免数据损坏）。
5. 迁移必须附 tests/10-integration/db-migrate.spec.ts：从各历史快照库迁移到 HEAD 后校验 verify 全绿。

### 6.5 启动自检与修复（FR-60）

~~~ts
// src/worker/verify.ts
export type VerifyResult =
  | { ok: true }
  | { ok: false; missing: string[]; mismatched: string[]; action: 'repaired' | 'quarantined' }
~~~

流程：

参考实现的实际处理（实测 src/main/app.ts 的 initAppSetting）：verify 返回 null → 弹窗提示备份路径 → 把 lx.data.db（含 -wal/-shm）改名为 lx.data.db.<时间戳>.bak → 重新 init 建空库 → 继续启动。即「让位重建」：不删数据，但也没有恢复导出、没有诊断入口。

本项目在该思路上加三点（不改变「不静默删数据」前提）：

1. PRAGMA integrity_check 失败 或 DDL 比对不一致（沿用参考实现 verifyDB 的归一化比较思路）→ 判定不健康。
2. 隔离：lx.data.db → lx.data.db.corrupt-时间戳（连同 -wal/-shm），诊断页列出隔离文件的绝对路径。
3. 重建：按 SCHEMA_VERSION 建空库；把隔离库可读表尽量导出为 recovery-时间戳.json（尽力而为，失败不阻断）。
4. 结果写入诊断页与日志（可查、可导出）；**不静默删除用户数据**。

### 6.6 查询性能约束（NFR-03）

| 场景 | 目标 | 手段 |
| --- | --- | --- |
| 歌单列表首屏（≤500 歌单） | ≤50ms | idx_playlist_position + 分页 |
| 单歌单 10k 曲目滚动 | ≤16ms/帧 | 分页 + playlist_item(position) 覆盖索引 |
| 本地库模糊检索（10 万曲目） | ≤100ms | FTS5 MATCH + LIMIT；miss 则 LIKE 回退 |
| 启动时计数/状态 | ≤30ms | app_meta 缓存聚合值，避免 COUNT(*) 全表 |

---

## 7. 播放内核（TR-10 ~ TR-14）

### 7.1 组件与音频图

沿用参考实现已验证的链路（实测 src/renderer/plugins/player/index.ts）：

~~~
<audio> ──▶ MediaElementSource ──▶ [PitchShifter AudioWorklet] ──▶ Biquadx10 ──▶ Convolver(IR)
        ──▶ Panner ──▶ Gain ──▶ Analyser ──▶ destination
~~~

- 变速变调用 AudioWorklet（OLA / phase-vocoder），不改变原始文件。
- 音效（均衡器/混响）在渲染进程内完成，**不得阻塞**主线程超过 8ms/帧。
- 播放位置以 audio.currentTime 为唯一真值；歌词滚动由 requestAnimationFrame 驱动（§8.3）。

### 7.2 状态机

~~~
idle ──load──▶ loading ──canplay──▶ ready ──play──▶ playing
  ▲               │                   │               │
  │               └──error──▶ error ◀─┴──pause──▶ paused
  │                                     └──ended──▶ (next | idle)
  └──────────────── stop ◀───────────────────────────┘
~~~

- error 必须携带 { code: 'PROVIDER_URL_MISSING' | 'MEDIA_DECODE' | 'NETWORK' | 'ABORTED', detail }，并触发 §7.5 跳过策略。
- 切歌使用双 audio 元素或 preload='auto' + 预取下一条（TR-10 无缝切歌）。

### 7.3 队列与播放模式（FR-10）

| 模式 | 规则 | 边界 |
| --- | --- | --- |
| list-loop | 顺序播放，尾部回到首 | 队列空 → idle |
| single | 当前曲目循环 | 单曲失败跳过时**不**循环回该曲 |
| shuffle | Fisher–Yates 洗牌袋；当前曲目固定首位，其余洗牌；播完一轮重组并保证首曲不等于上轮末曲 | 队列 < 3 时退化为 list-loop |
| list-once | 顺序播放至尾停止 | 结束触发 idle，不自动换源 |

队列数据形状（渲染层持有，落库见 playlist_item）：

~~~ts
interface PlayQueueState {
  mode: 'list-loop' | 'single' | 'shuffle' | 'list-once'
  listId: string | null          // 来源歌单（'temp' 为临时列表）
  items: string[]                // song.id 有序数组
  index: number
  playedInRound: Set<string>     // shuffle 去重
}
~~~

### 7.4 音质选择与降级（TR-12）

| 优先级 | 依据 | 说明 |
| --- | --- | --- |
| 1 | 用户设置 play.quality（默认 320k） | 见 settings.json |
| 2 | Provider capabilities.qualities | 不支持的音质直接跳过 |
| 3 | 取址失败 → 降一级 | 最多 2 级（hires→flac→320k→128k） |
| 4 | 同源全失败 → 其它源同曲 | 相似度 ≥0.9，且该源 capabilities.url 为真 |
| 5 | 全失败 → 跳过并记录 | player_skip 日志 + 诊断页可查 |

提示策略：同一曲目仅在**首次降级**时提示一次（Toast），不重复打扰（FR-12）。

### 7.5 失败跳过与记录（TR-11）

~~~ts
interface SkipRecord { songId: string; quality: Quality; code: string; at: number; triedSources: SourceId[] }
~~~

- 单曲失败进入 skipQueue（最多 5 条），不阻塞队列推进。
- 「诊断 → 播放失败」列表展示最近 50 条，可复制为文本（脱敏：URL 去 query）。

### 7.6 媒体键与系统媒体控制（TR-14）

| 平台 | 通道 | 实现 |
| --- | --- | --- |
| Windows | SMTC | navigator.mediaSession + setActionHandler |
| macOS | Now Playing | 同上（Chromium 内置） |
| Linux | MPRIS | 同上 |
| 全局 | 快捷键 | 主进程 globalShortcut（§7.7） |

mediaSession.metadata 字段映射：title = Song.name、artist = singers.join('、')、album = album.name 或「未知专辑」、artwork = picUrl 或占位图。setPositionState 在 timeupdate 节流 1s 更新一次。

### 7.7 全局快捷键（FR-51 / TR-51）

- 配置存 settings.json: hotkey.bindings（动作 → 组合键）。
- 注册前做冲突检测：与已注册组合重复 → 返回 HOTKEY_CONFLICT（附冲突动作名）。
- 平台差异：合成键用 CommandOrControl；macOS 的 Fn 系不可注册（记入诊断）。

---

## 8. 歌词（TR-13）

### 8.1 数据形状

~~~ts
export interface LyricText { lyric: string; tlyric?: string | null; rlyric?: string | null; lxlyric?: string | null }
export interface LyricWord { startMs: number; endMs: number; text: string }
export interface LyricLine { startMs: number; endMs: number; text: string
  translation: string | null; romanization: string | null; words: LyricWord[] | null }
export interface ParsedLyric { lines: LyricLine[]; offsetMs: number; format: 'lrc' | 'qlrc' | 'lxlyric' }
~~~

### 8.2 解析器契约（纯函数，可单测）

~~~ts
export function parseLyric(text: string): ParsedLyric          // 行级
export function parseWordLyric(text: string): ParsedLyric       // lxlyric 逐字
export function mergeTranslation(base: ParsedLyric, trans: string | null): ParsedLyric
export function binarySearchLine(lines: LyricLine[], posMs: number): number   // O(log n)
~~~

规则：多时间戳行拆为多行；[offset:±ms] 叠加到全局偏移；无法解析的内容保留为纯文本行，保证「无歌词时优雅降级」（FR-13）。

### 8.3 渲染与桌面歌词窗口（TR-53）

| 项 | 契约 |
| --- | --- |
| 主窗口歌词 | rAF + binarySearchLine，仅在 currentTime 跨越行边界时滚动（避免每帧布局） |
| 桌面歌词窗口 | 独立 BrowserWindow：frame:false、transparent:true、alwaysOnTop、skipTaskbar:true、resizable:false |
| 穿透 | 默认 setIgnoreMouseEvents(true, { forward: true })；鼠标进入交互热区时临时关闭穿透 |
| 偏移 | settings.json: lyric.offsetMs（±5000）；变更即时生效，不重解析 |
| 数据通道 | 主进程 → 歌词窗口：lyric:line（当前行 + 下一行 + 进度）；歌词窗口不直连 DB |
| 关闭清理 | 窗口关闭即移除 IPC 监听，避免热重载后重复推送 |

---

## 9. 下载（TR-40 ~ TR-42）

### 9.1 任务模型与状态机

~~~
waiting ──start──▶ running ──完成──▶ done
   ▲                 │  ├─暂停──▶ paused ──继续──▶ running
   │                 │  └─失败──▶ error ──重试（≤2）──▶ running
   └─────────────────┴──取消──▶ canceled
~~~

字段见 download_task（§6.3）。并发数取 settings.json: download.maxConcurrent，默认 **3**（实测参考实现默认值 3）。

### 9.2 续传与重试

| 项 | 契约 |
| --- | --- |
| 续传 | Range: bytes=已下载-；服务端不支持 206 → 从 0 重下并更新 total |
| 一致性校验 | 保留末块哈希（参考实现 resumeLastChunk 语义），不一致则删文件重下 |
| 重试 | 最多 **2** 次（第 3 次失败转 error）；间隔 1s 起，指数退避至 8s |
| 地址过期 | 失败码 ENOTFOUND / 401 / 403 / 410 → 重新取址后重试，不消耗重试次数 |
| 写权限 | EPERM → 立即 error（DOWNLOAD_IO），提示改目录，不重试 |
| 限速 | download.maxSpeedKbps 取 0 表示不限；按块 sleep 实现 |
| 已存在文件 | download.skipExistFile 为真且文件 >100 字节 → 直接标记完成（实测参考实现阈值 100 字节） |

### 9.3 命名模板（TR-41）

支持变量：{歌手}、{专辑}、{歌名}、{序号}、{音质}、{源}。默认「{歌名} - {歌手}」（与实测默认一致）。

规则：

1. 变量值经 sanitizeFileName()：去除 Windows 非法字符与保留名（CON、PRN 等）、截断至 120 字符。
2. 目录层级用正斜杠表示；download.isSavePathGroupByListName 为真时在模板前插入歌单目录。
3. 最终路径长度：Windows ≤ 250 字符（预留 .part 后缀余量），超限截断文件名并记日志。
4. 模板非法（未知变量）→ 保存时返回 NAMING_TEMPLATE_INVALID，不静默忽略。

### 9.4 元数据写入（TR-42）

| 容器 | 封面 | 歌词 | 实现 |
| --- | --- | --- | --- |
| mp3 | ID3v2 APIC | ID3v2 USLT | node-id3（^0.2.9） |
| flac | VORBIS PICTURE | VORBIS COMMENT LYRICS | 自研写入器（main/src/main/services/download/tagging/flac.ts，参考 opensource 的 musicMeta/flac-metadata 子集，按 §4.5 登记） |
| m4a | covr | (c)lyr | 首版**不写**（仅落地文件，记 TAGGING_UNSUPPORTED 日志） |
| ogg | 不支持 | 不支持 | 同上 |

写入在 download.worker 内完成；写入失败不回滚已下载文件（保留音频，记录 TAGGING_FAILED）。

---

## 10. 本地音乐库（TR-20 ~ TR-22）

### 10.1 扫描器（TR-20）

~~~ts
// src/main/services/library/scanner.ts
export interface ScanOptions { roots: string[]; followSymlink: boolean; concurrency: number }
export interface ScanProgress { scanned: number; indexed: number; skipped: number; failed: number; currentPath: string }
export async function scan(opts: ScanOptions, onProgress: (p: ScanProgress) => void, signal: AbortSignal): Promise<ScanSummary>
~~~

| 项 | 契约 |
| --- | --- |
| 遍历 | indexer.worker 内 fs.opendir 迭代，跳过 .git/node_modules/隐藏目录 |
| 支持扩展名 | .mp3 .flac .m4a .ogg .wav（FR-21 四类 + wav） |
| 增量判定 | 已存在 path 且 size、mtime 未变 → 跳过（D-13）；变化则重解析 |
| 可中断 | AbortSignal 每 200 个文件检查一次；中断后已提交批次有效（分批事务，每批 200 条） |
| 断点续扫 | 扫描进度写 app_meta('library.scan.<rootHash>')，重启后可续 |
| 并发 | 解析并发 min(4, cpus/2)（首次全量）；music-metadata.parseFile 在 worker 内 |
| 失败 | scan_status='parse_error' + scan_error 摘要（≤200 字符），不阻断整批 |
| 文件消失 | 扫描后本次未见到的 path 标记 missing（保留记录 7 天再清理） |

### 10.2 标签解析（TR-21）

music-metadata（^11.15.0，实测参考实现已用）产出映射：common.title → title、common.artist → artist、common.album → album、format.duration → duration_ms、format.bitrate/sampleRate/numberOfChannels、common.picture[0] → 写 cache/covers/<sha1>.<ext> 并记 cover_path/cover_hash。

- 缺失标题时回落文件名（去前导序号前缀）。
- 内嵌歌词（common.lyrics）存在时 has_embedded_lyric = 1，优先于在线歌词（设置可覆盖）。

### 10.3 与在线结果合并与去重（TR-22）

~~~ts
export function fingerprint(t: { title: string | null; artist: string | null; durationMs: number | null }): string
// normalize: 小写、去括号内容、去 feat./remix 前后缀、全角转半角、去空白
// 结构: <titleKey>|<artistKey>|<round(durationMs/2000)>
~~~

| 场景 | 行为 |
| --- | --- |
| 搜索命中本地 | 结果行并列展示「本地 / 在线」，本地优先播放（无网络依赖） |
| 时长差 ≤2s 且 title+artist 归一相等 | 视为同曲，展示「同曲 N 个来源」可切换 |
| 仅 title 相等 | 不做自动合并，只提示「可能相同」 |
| 用户手动「合并」 | 写 song.extra.mergedFrom，下次直接命中 |

---

## 11. 插件沙箱安全模型（TR-74，NFR-06）

### 11.1 威胁模型

| # | 威胁 | 载体 | 缓解 |
| --- | --- | --- | --- |
| T1 | 脚本读用户文件/凭据 | require('fs')、preload 泄漏 | 沙箱窗口 nodeIntegration:false、sandbox:true、preload 仅暴露 lx 白名单（无 fs/process） |
| T2 | 脚本外联任意地址（回传/扫描内网） | lx.request | 主进程代发 + 域名策略（默认仅 http/https，可配 sandbox.allowHosts）；禁止 file:/ftp: |
| T3 | 内存/CPU 打满 | 死循环、超大响应 | 20s 请求超时；响应体上限 8MB；脚本请求限流（≤20 req/s） |
| T4 | 弹窗/跳转/新窗口钓鱼 | window.open、导航 | setWindowOpenHandler 一律 deny；will-navigate/will-redirect 阻止 |
| T5 | 权限提升（摄像头/通知/剪贴板） | 权限请求 | setPermissionRequestHandler 一律返回 false |
| T6 | 持久化凭据窃取 | localStorage/IndexedDB | 关闭时 clearStorageData + clearCache + clearAuthCache |
| T7 | 恶意脚本伪装更新 | updateAlert | 只允许一次；URL 协议校验 + 长度上限；点击后经系统浏览器打开且需用户确认 |

### 11.2 方案对比与结论

| 方案 | 隔离强度 | 构建成本 | 生态兼容 | 结论 |
| --- | --- | --- | --- | --- |
| BrowserWindow + contextBridge（sandbox:true） | 强（独立渲染进程/站点隔离） | 低 | 高（可执行任意 JS，lx.* 协议不变） | **采用** |
| BrowserWindow（sandbox:false，参考实现） | 中（preload 有 Node） | 低 | 高 | 回退方案 |
| node:vm | 弱（非安全边界，逃逸简单） | 低 | 中 | 否决 |
| isolated-vm | 强 | 高（原生编译、三平台 ABI） | 中（无 DOM，脚本用 fetch/document 会挂） | 否决 |
| QuickJS（wasm/原生） | 强 | 中高 | 低（参考移动端协议不同） | v2 再评估 |

### 11.3 沙箱窗口配置（逐项契约）

| webPreferences | 值 | 说明 |
| --- | --- | --- |
| contextIsolation | true | 与参考实现一致 |
| nodeIntegration | false | 与参考实现一致 |
| nodeIntegrationInWorker | false | 与参考实现一致 |
| sandbox | true | **本项目分叉点**（参考实现为 false） |
| webgl / images | false | 减少攻击面与内存 |
| disableDialogs | true | 禁止 alert/confirm |
| enableWebSQL | false | 关闭 WebSQL |
| spellcheck | false | — |
| show | false | 不创建可见窗口 |
| 窗口事件 | will-navigate / will-redirect / will-attach-webview / will-prevent-unload / media-started-playing 全部 preventDefault | 对齐参考实现 denyEvents |
| 加载方式 | data:text/html;charset=UTF-8,空壳（不落盘 html） | 对齐参考实现 |
| 关闭清理 | clearAuthCache + clearStorageData + clearCache 后 destroy | 对齐参考实现 |

### 11.4 暴露面清单（window.lx）

| 成员 | 允许 | 约束 |
| --- | --- | --- |
| lx.version / lx.env | 是 | 常量 '2.0.0' / 'desktop' |
| lx.currentScriptInfo | 是 | 只读元信息（不含其它脚本内容） |
| lx.on('request') | 是 | 单 handler，重复注册覆盖 |
| lx.send('inited' 或 'updateAlert') | 是 | 各一次 |
| lx.request(url, opts, cb) | 是 | 经主进程；协议/超时/体积/限流见上 |
| lx.utils.crypto / buffer / zlib | 是 | 主进程实现；randomBytes 上限 1MB |
| 其它（fetch、XMLHttpRequest、localStorage、process、require、Buffer） | **否** | window 上下文不提供；fetch/XHR 在 CSP 层封禁 |

CSP（沙箱空壳 html）：default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'; style-src 'unsafe-inline'; img-src data:

### 11.5 导入前静态检查（脚本准入）

main/src/main/services/sandbox/script-scan.ts：用 acorn 解析 AST，命中以下模式即**警告并要求二次确认**（不硬阻断，避免误杀正常签名逻辑）：

| 规则 | 模式 | 判定 |
| --- | --- | --- |
| S-01 | 出现 eval / new Function | 警告 |
| S-02 | 出现 document.cookie / localStorage | 警告 |
| S-03 | atob 后接超长 eval（混淆特征） | 警告 |
| S-04 | 字符串中出现明文 http:// 且域名不在白名单 | 提示 |
| S-05 | 脚本 > 512KB | 警告（正常脚本量级远小于此） |
| S-06 | 语法解析失败 | 阻断导入（SANDBOX_SCRIPT_PARSE） |

### 11.6 运行时资源限制

| 资源 | 上限 | 超限行为 |
| --- | --- | --- |
| 单次请求 | 20s | SANDBOX_TIMEOUT，reject 并计数 |
| 响应体 | 8MB | 主进程截断并报错 |
| musicUrl 长度 | 2048 | 拒绝回传 |
| 歌词长度 | 51200 / tlyric 5120 / lxlyric 8192 | 截断为 null（对齐参考实现） |
| 请求速率 | 20 req/s | 令牌桶排队 |
| 脚本内存 | 由渲染进程隔离（无硬上限） | 诊断页展示进程内存；>300MB 警告并建议重载 |

---

## 12. IPC 与状态管理

### 12.1 通道规范

- 命名：渲染层调用主进程 domain:kebab-action；主进程推送 domain:event-name。
- 模式：需要返回用 ipcRenderer.invoke；纯通知用 ipcRenderer.send。
- 统一响应信封（invoke）：

~~~ts
export type Result<T> = { ok: true; data: T } | { ok: false; error: { code: string; message: string; detail?: unknown } }
~~~

完整通道清单见 [architecture/ipc-contract.md](architecture/ipc-contract.md)，核心分组如下：

| 分组 | 通道（示例） | 模式 |
| --- | --- | --- |
| app | app:get-env、app:get-paths、app:open-external | invoke |
| setting | setting:get-all、setting:patch、setting:export、setting:import | invoke |
| provider | provider:list、provider:search、provider:get-url、provider:health、provider:import-script、provider:reload-script | invoke |
| provider（推） | provider:search-partial、provider:health-changed | send |
| player | player:play、player:pause、player:seek、player:set-mode、player:skip | invoke |
| player（推） | player:state-changed、player:position、player:error | send |
| list | list:get-all、list:create、list:update、list:remove、list:add-songs、list:reorder | invoke |
| library | library:scan-start、library:scan-cancel、library:query、library:reindex | invoke |
| library（推） | library:scan-progress | send |
| lyric | lyric:get、lyric:set-offset、lyric:open-desktop | invoke |
| lyric（推） | lyric:line | send |
| download | download:add、download:pause、download:resume、download:remove、download:open-dir | invoke |
| download（推） | download:progress、download:status | send |
| diag | diag:snapshot、diag:export-logs、diag:db-check | invoke |

**禁止**：ipcMain.handle('*') 通配、渲染层传函数、通道名拼接用户输入。

### 12.2 preload 白名单（主窗口）

~~~ts
// src/preload/index.ts（示意）
contextBridge.exposeInMainWorld('lx', {
  api: {
    app: { getEnv: () => ipcRenderer.invoke('app:get-env') },
    setting: { getAll: () => ipcRenderer.invoke('setting:get-all'), patch: (p: SettingPatch) => ipcRenderer.invoke('setting:patch', p) },
    provider: { search: (q: SearchQuery) => ipcRenderer.invoke('provider:search', q) },
    // …每域只暴露具名方法
  },
  on: (channel: AllowedEvent, cb: (payload: unknown) => void) => subscribe(channel, cb), // 只允许 §12.1 推送通道
})
~~~

### 12.3 状态管理（渲染层分片）

| 分片 | 文件 | 关键状态 | 写入方 |
| --- | --- | --- | --- |
| setting | stores/setting.ts | appSetting（provider/play/download/lyric/hotkey/theme） | setting:patch 成功后本地合并 |
| provider | stores/provider.ts | list、health、enabled、current | provider:* 推送 |
| player | stores/player.ts | queue、index、state、quality、volume、mode | 播放内核事件 |
| list | stores/list.ts | lists、activeListId、items（分页缓存） | list:* |
| search | stores/search.ts | keyword、perSource、loading | provider:search-partial |
| download | stores/download.ts | tasks（Map）、activeCount | download:* 推送 |
| ui | stores/ui.ts | 主题、弹窗栈、Toast、迷你模式 | 用户交互 |

数据流单向：**用户操作 → IPC → 主进程服务 → 推送/结果 → store 合并 → 视图**。视图不得直接改持久状态；store 不得直接读 fs/localStorage。

---

## 13. 构建与打包

### 13.1 版本与命令基线

| 项 | 值 |
| --- | --- |
| Node | >= 22（与实测参考 engines 对齐） |
| npm | >= 8.5.2 |
| Electron | 42.11.6（锁死，不跟随 latest） |
| TypeScript | 5.9.3 |
| 构建 | webpack 5.106.2 + webpack-cli ^7 |
| 打包 | electron-builder ^26.15.7 |
| 原生模块 | better-sqlite3 ^13.0.3（按 Electron ABI rebuild） |
| JDK（逆向/Android 构建） | **21**（Ghidra 12.x 与 AGP 均要求；本机 `C:\Program Files\Java\latest\jdk-21`） |
| Android SDK | 待 M1 定（本机已装 `E:\Program Files\Android\SDK`）；minSdk 29（Android 10） |

### 13.2 main/package.json 脚本契约

| 脚本 | 命令（示意） | 用途 |
| --- | --- | --- |
| dev | cross-env NODE_ENV=development webpack --config config/webpack.main.js --watch + electron 启动器 | 开发热更 |
| build | 依次 4 target 生产构建 | 产出 dist/ |
| build:main / build:renderer / build:lyric / build:sandbox | 单目标 | 分目标调试 |
| typecheck | tsc -b tsconfig.json tsconfig.node.json | 双 tsconfig 全量类型检查 |
| lint | eslint --ext .ts,.vue src | 含依赖方向规则 |
| test:unit | node --test ../tests/00-unit/*.test.mjs | tests/00-unit |
| test:integration | node --test ../tests/10-integration/*.test.mjs | tests/10-integration |
| test:e2e | node --test ../tests/50-e2e/*.test.mjs（Playwright 仅在 DEC 决策后引入） | tests/50-e2e |
| test | 等价于 run-tests.ps1 -Suite all（见 §15.1） | 门禁入口 |
| pack:win / pack:mac / pack:linux | electron-builder --win --x64 --arm64 等 | 三平台产物 |

> 依赖归属：M0 阶段测试**零第三方依赖**（tests/ 自带 .mjs 用例 + tests/_fixtures/src 替身，Node 内置 test runner）；main/ 建包后业务依赖声明在 main/package.json。测试侧如需 vitest / Playwright / 覆盖率工具，必须走一次显式技术决策（登记 docs/ARD.md + memory/40-decisions 的 DEC-编号），不得先引入后补文档。

### 13.3 打包目标（对齐参考实现 target 矩阵）

| 平台 | 产物 | 备注 |
| --- | --- | --- |
| Windows | nsis（setup）、portable、7z（green） | x64 / arm64 |
| macOS | dmg | x64 / arm64，需签名 + 公证 |
| Linux | AppImage、deb、rpm、pacman | x64 |
| **Android** | apk（debug/sideload）、aab（上架预留） | ABI：arm64-v8a 优先，armeabi-v7a 视体积再定；签名 keystore 只存 `backup/private/`，**绝不入库**（§13.6） |

排除项：opensource/**、tests/**、docs/**、backup/**、reverse/**、生产 sourcemap。

> 桌面与 Android 的产物矩阵是**两套独立流水线**：桌面走 electron-builder，Android 走 Gradle（§13.6）。二者共用同一份契约与数据模型，但**不共用构建产物**。

### 13.4 原生模块与代理

- better-sqlite3 必须针对 Electron ABI 重建：npx electron-rebuild -f -w better-sqlite3（postinstall 调用）。
- 内网/镜像环境代理：ELECTRON_GET_USE_PROXY=true、GLOBAL_AGENT_HTTPS_PROXY=http://127.0.0.1:端口（与实测参考脚本同名变量）。
- node-loader 处理 .node 资源；产物中保留 build/Release/better_sqlite3.node（参考实现按 __dirname 相对定位，本项目改为 asarUnpack 目录 + app.getAppPath() 解析）。

### 13.5 门禁命令（与 AGENT.md 一致）

~~~powershell
pwsh -File toolchain/scripts/verify-structure.ps1
pwsh -File toolchain/scripts/run-tests.ps1 -Suite all
pwsh -File toolchain/scripts/test-gate.ps1
pwsh -File toolchain/scripts/sanitize.ps1 -Path . -CheckOnly
~~~

run-tests.ps1 -Suite 的取值是**子区目录名**（00-unit…90-sandbox、all），执行体为 node --test tests/<子区>/*.test.mjs；all 依次跑全部子区，fixtures 缺失的子区自动 SKIP。报告落 tests/_reports/<yyyyMMdd-HHmm>/report.json（机器可读），退出码 0 = PASS、非 0 = 阻断。详见 §15.1 两阶段口径。

### 13.6 Android 端构建（契约级，M1 定形）

> 状态：**契约级描述**。外壳选型（D-19）与具体 Gradle 版本、模块划分由 M1 的一次显式 DEC 决定；本节只锁定双端并行构建必须成立的最小约定，防止「先写代码再补构建」。
> 证据基线：移动参考实现为 lx-music-mobile 1.9.2（A-23），其脚本由**原生 QuickJS**（UserApiModule / QuickJS.java / JavaScriptThread / JsHandler）执行（A-25、A-26），与桌面端的 BrowserWindow 沙箱载体不同。

| 项 | 契约 |
| --- | --- |
| 构建入口 | `android/gradlew`（Wrapper 入库，Gradle 发行包不入库）；**不**挂在 `main/package.json`，避免与桌面 webpack 流水线互相污染 |
| 工具链 | JDK 21；Android SDK 由 `ANDROID_HOME` 指定；minSdk 29、targetSdk 随 M1 决策 |
| 脚本运行时 | 复用移动参考的 QuickJS 原生模块与其 `user-api-preload` 长度守卫（1MB / 2MB，A-25）；脚本协议必须与桌面端 lx.* v2 子集一致（§5.8） |
| 数据契约 | 字段对齐 §5.3 统一实体模型、表结构对齐 §6.3；差异只允许「端能力白名单」内（§19.3） |
| 配置导出 | 与桌面端同一份 JSON schema（FR-61），跨端可互相导入；凭据同样不入导出 |
| 模型与资源 | 模型/字体等大体积资源按需下载，不进 Git；产物体积预算 M1 定 |
| 签名 | keystore 与口令只存 `backup/private/`；APK 签名校验作为发布检查单一项（§16.2） |
| 门禁 | 双端共用 `tests/20-api-contract` 的 fixture 对照；Android 侧新增用例在 M1 起纳入 `run-tests.ps1 -Suite all` 的子区扩展（如 `tests/30-platform-compat`） |
| 当前不做 | iOS、Play 上架流程、多 ABI 分包优化、原生播放器替换（D-10 的移动等价决策见 M1） |

**双端构建并列的判定口径**：一次「发布候选」必须同时产出桌面三平台产物与 Android 产物，且两端契约测试全绿；只有一端可构建时不得打发布标签。

---

## 14. 可观测性与诊断（TR-73）

### 14.1 日志

| 项 | 契约 |
| --- | --- |
| 库 | electron-log ^5.4.4 |
| 文件 | logs/main.log（主进程/worker）、logs/renderer.log（渲染层） |
| 级别 | error > warn > info > verbose > debug；默认 info，设置页可切 debug |
| 轮转 | 单文件 5MB，最多 5 个（main.old.log …） |
| 结构 | 单行 JSON：{ ts, level, scope, traceId?, msg, data? } |

### 14.2 诊断页指标

| 指标 | 来源 |
| --- | --- |
| 启动分段时间 | bootstrap / db-ready / renderer-interactive 打点（performance.mark） |
| 音源健康 | provider_health 表 + 最近错误码 |
| 播放失败 | skipQueue 最近 50 条 |
| 数据库自检 | verify 结果、schema_version、库文件大小、WAL 大小 |
| 进程内存 | process.getProcessMemoryInfo() + 渲染进程 performance.memory |
| 下载队列 | 活跃/等待/失败计数 |
| 沙箱 | 当前脚本 id、最近 20 条脚本错误、请求/超时计数 |

导出：diag:export-logs 打包日志 + 指标 JSON 到用户选择目录（**先经脱敏函数**，§14.3）。

### 14.3 脱敏字段清单（日志/报告/导出强制）

键名命中即替换为 <REDACTED>：cookie、set-cookie、authorization、token、access_token、refresh_token、uin、csrf、phone、mobile、email、password、secret、session、key（查询参数形式如 ?key=）。

URL 处理：仅保留 origin + path。对象深度 ≤6，超限截断。

---

## 15. 测试策略对接（tests/ 子区）

### 15.1 两阶段口径（M0/M1 现状 vs M1 之后目标态）

测试体系不把「目标态」写成现状，按两阶段表述：

| 阶段 | 运行器 | 被测对象 | 依赖 | 报告 | 判定 |
| --- | --- | --- | --- | --- | --- |
| **M0/M1 现状（已落地）** | pwsh -File toolchain/scripts/run-tests.ps1 -Suite <子区或 all>，内部用 node --test 执行 tests/<子区>/*.test.mjs | tests/_fixtures/src/*.mjs 的替身实现（entity-model / provider-contract / platform-adapt / search-orchestrator / unknown-provider） | 零第三方依赖（Node 内置 test runner + assert） | tests/_reports/<yyyyMMdd-HHmm>/report.json | 退出码 0 = PASS；非 0 = 阻断 |
| **M1 之后（目标态）** | 同一入口脚本；用例改为引用 main/src 的真实实现 | main/src/** 的真实模块 | 业务依赖进 main/package.json；vitest / Playwright 是否引入属**显式 DEC 决策** | 同上（可另出 junit.xml） | 同上 |

M0 实测基线（qa-harness 交付、Lead 复验）：用例 61 PASS / 0 FAIL；套件 9 个（PASS 5 / SKIP 4）；报告 tests/_reports/20261109-2031-all/report.json；退出码 0。门禁阴性对照：伪造 FAIL 报告 → exit 1；无报告 → exit 1。

-Suite 的取值是**子区目录名**（00-unit、10-integration、20-api-contract、30-platform-compat、40-unknown-behavior、50-e2e、60-performance、70-security、90-sandbox、all），不是 npm 脚本名。

### 15.2 子区 ↔ 模块 ↔ 用例映射

| 子区 | 目标覆盖模块（M1 之后） | 关键用例（示例） | M0 现状 |
| --- | --- | --- | --- |
| tests/00-unit | shared/utils/*、renderer/player/mode.ts、shared/utils/naming.ts、歌词解析器、fingerprint | 洗牌袋不重复且当前曲固定；命名模板非法变量报错；LRC 多时间戳拆行；FTS 中文回退 | 替身已覆盖：track-normalize.test.mjs（14 例 PASS） |
| tests/10-integration | services/provider/dispatcher + player/controller + worker/db | 单源超时不影响其它源；取址失败按 2 级降音质再换源；迁移 001→HEAD 后 verify 全绿 | 替身已覆盖：multi-source-search.test.mjs（8 例 PASS） |
| tests/20-api-contract | 每个 providers/源id/ 的 musicSearch、lyric、songList | 真实响应快照 fixture 的字段齐全性、缺失字段归一、错误码映射；**双端同源 fixture 对照**（Windows / Android 字段与错误码一致，FR-71） | 替身已覆盖：provider-contract.test.mjs（13 例 PASS）；双端对照用例随 M0.5 FIND 结论接入 |
| tests/30-platform-compat | kw/kg/tx/wy/mg 差异 | 音质可用矩阵、时长格式差异、歌手分隔符差异 | 替身已覆盖：platform-adapt.test.mjs（17 例 PASS） |
| tests/40-unknown-behavior | 任意未验证接口 | 探针：记录原始响应/边界（空结果、限流、字段改名）；**每条结论必须回指 `reverse/50-findings/FIND-xxxx`**，并把 findings 的脱敏快照变成可复跑断言（§19.5） | 替身已覆盖：unknown-provider.test.mjs（9 例 PASS） |
| tests/50-e2e | 全链路 | 搜索→播放→加歌单→下载→重启后数据仍在 | SKIP（main/ 尚无产物） |
| tests/60-performance | 启动、内存、长播 | 冷启动 ≤3s；空闲内存 ≤300MB；2h 播放内存斜率 ≤0.5MB/min（8h 全量另跑） | SKIP（无构建产物可测） |
| tests/70-security | 沙箱、凭据、注入面 | 脚本取 require/fetch 必失败；超长回传被拒；导出不含凭据；CSP 生效 | SKIP（沙箱实现未落地） |
| tests/90-sandbox | 一次性试验 | 任意 | 不入库（report 中标 SKIP） |

### 15.3 门槛与规则

1. **M0 阶段**：以 run-tests.ps1 -Suite all 退出码 0 为唯一门槛（当前 61/61 用例 PASS），不统计覆盖率（无实现可统计，避免制造假指标）。
2. **M1 起**：main/ 关键模块（shared/utils、services/provider、download/naming、歌词解析、worker/migrate）单测覆盖 **≥70%**（AGENT.md §7）；覆盖率工具需 DEC 决策后接入。
3. 一个用例只验一个行为，必须含失败路径（CLAUDE.md 铁律 1）。
4. 契约测试使用**脱敏 fixture**，禁止把 Cookie/Token 落盘（NFR-07）。
5. 未通过 test-gate.ps1 的代码不得进 main/。
6. 性能用例在 M2 起进入门禁（all 含轻量 perf 子集；8h 长跑仅在发布前手动执行）。

---

## 16. 版本与发布

### 16.1 版本策略

| 阶段 | 版本 | 出口 |
| --- | --- | --- |
| M1 骨架 | 0.1.0 | P0 搜索/播放闭环 |
| M2 可用 | 0.5.0 | P0 全绿 + NFR-01/02 达标 |
| M3 打磨 | 0.9.0 | P1 主路径 |
| M4 发布 | 1.0.0 | 发布检查单全绿 |

规则：语义化版本；CHANGELOG.md 按 Added/Changed/Fixed/Removed 分类；破坏性数据结构变更必须附迁移与迁移测试。

### 16.2 发布检查单

1. npm ci 干净安装 → npm run build → 桌面三平台 pack:* 全成功；Android 产物按 §13.6 校验（双端齐备才允许打发布标签）。
2. run-tests.ps1 -Suite all 退出码 0，报告归档。
3. sanitize.ps1 -CheckOnly 无 HIGH 命中；git status 干净；opensource/ 零改动。
4. 8h 长播内存与崩溃检查通过（NFR-04）。
5. 签名：Windows 代码签名证书、macOS Developer ID + 公证、Linux 校验和清单。
6. 快照：backup-snapshot.ps1 -Label vX.Y.Z（脱敏）。
7. 更新通道：electron-updater 首发**关闭**（无自有更新源），保留开关与文档；开启条件 = 有签名产物 + 更新源可用 + 回滚方案（TR-73）。

---

## 17. 技术需求追溯矩阵

| TR | 内容 | PRD 来源 | 主要落点 | 验证 |
| --- | --- | --- | --- | --- |
| TR-01 | Provider 注册与启停 | FR-01 | §5.6 | 10-integration |
| TR-02 | 并行统一搜索与超时隔离 | FR-02 | §5.4 | 10-integration、60-performance |
| TR-03 | 统一实体模型与映射 | FR-03 | §5.3 | 00-unit、20-api-contract |
| TR-04 | 健康检查与降级 | FR-04 | §5.5 | 10-integration、30-platform-compat |
| TR-05 | 脚本导入与沙箱加载 | FR-05 | §5.8、§11 | 70-security |
| TR-10 | 队列与四种模式 | FR-10 | §7.3 | 00-unit |
| TR-11 | 失败跳过与记录 | FR-11 | §7.5 | 10-integration |
| TR-12 | 音质切换与降级 | FR-12 | §7.4 | 30-platform-compat |
| TR-13 | 歌词解析/翻译/偏移 | FR-13 | §8 | 00-unit |
| TR-14 | 媒体键与系统控制 | FR-14 | §7.6 | 50-e2e（人工核对三平台） |
| TR-20 | 目录扫描与增量索引 | FR-20 | §10.1 | 10-integration、60-performance |
| TR-21 | 标签解析 | FR-21 | §10.2 | 00-unit、20-api-contract |
| TR-22 | 本地/在线合并去重 | FR-22 | §10.3 | 00-unit、10-integration |
| TR-30 | 歌单 CRUD 与排序 | FR-30 | §6.3、§12 | 10-integration、50-e2e |
| TR-31 | 外部歌单导入与失败清单 | FR-31 | §5.2 getSonglistDetail + §10.3 | 20-api-contract |
| TR-32 | 我喜欢/最近播放 | FR-32 | §6.3（dislike / playlist 特殊列表） | 10-integration |
| TR-40 | 批量下载/并发/限速/续传 | FR-40 | §9.1、§9.2 | 10-integration |
| TR-41 | 命名模板与目录 | FR-41 | §9.3 | 00-unit |
| TR-42 | 元数据写入 | FR-42 | §9.4 | 10-integration |
| TR-50 | 迷你模式/置顶/托盘 | FR-50 | §7、§12 | 50-e2e |
| TR-51 | 全局快捷键与冲突 | FR-51 | §7.7 | 50-e2e |
| TR-52 | 主题/字号/缩放 | FR-52 | §12.3（ui 分片） | 50-e2e |
| TR-53 | 桌面歌词窗口与穿透 | FR-53 | §8.3 | 50-e2e |
| TR-60 | 数据持久化/自检/迁移 | FR-60 | §6 | 10-integration |
| TR-61 | 配置导出脱敏 | FR-61 | §6.1、§14.3 | 70-security |
| TR-62 | 代理配置 | FR-62 | §13.4、net/egress | 10-integration |
| TR-70 | 启动性能 | NFR-01 | §13、§14.2 | 60-performance |
| TR-71 | 内存与长播稳定 | NFR-02/04 | §7.1、§14.2 | 60-performance |
| TR-72 | 交互与搜索响应 | NFR-03 | §5.4、§6.6 | 60-performance |
| TR-73 | 容错与诊断页 | NFR-05 | §14 | 50-e2e |
| TR-74 | 沙箱安全 | NFR-06 | §11 | 70-security |
| TR-75 | 隐私与凭据 | NFR-07 | §6.1、§14.3 | 70-security、sanitize.ps1 |
| TR-76 | 目录/门禁/可维护 | NFR-08 | §4、§13.5 | verify-structure.ps1 |
| TR-77 | 跨平台 | NFR-09 | §13.3 | 发布检查单 |
| TR-80 | 契约取证流程（未证实不得用） | FR-70 | §19.1、§19.4 | 40-unknown-behavior、20-api-contract |
| TR-81 | 双端契约一致性 | FR-71 | §19.3、§15.2、§13.6 | 20-api-contract、30-platform-compat |
| TR-82 | lx.* v2 脚本双端兼容 | FR-72 | §19.3、§5.8、§11 | 70-security、20-api-contract |
| TR-83 | 证据可追溯（FIND ↔ TR ↔ DEC） | FR-73 | §19.4、§19.6 | ARD 追溯、sanitize.ps1 |
| TR-84 | 逆向区隔离与工具只引用 | NFR-10、NFR-11 | §19.2、§19.7 | verify-structure.ps1、sanitize.ps1 |

---

## 18. 技术风险与对策

| # | 风险 | 影响 | 概率 | 对策 | 触发信号 |
| --- | --- | --- | --- | --- | --- |
| R-01 | 平台接口风控/改签名 | 检索或取址全挂 | 高 | Provider 能力矩阵 + 健康降级 + 脚本热更新（§5.5） | PROVIDER_PARSE_ERROR 突增 |
| R-02 | 内置直链实现持续失效 | 无地址播放 | 高 | 默认 capabilities.url=false，脚本优先（§5.7） | 契约测试红灯 |
| R-03 | 沙箱逃逸（脚本滥用主进程代理） | 数据/隐私 | 中 | 代理层域名白名单 + 体积/速率限制 + 70-security 用例 | 异常请求量/大响应 |
| R-04 | SQLite 迁移失败导致数据不可用 | 用户数据 | 中 | 迁移前快照 + 事务 + 只读诊断模式（§6.4） | DB_MIGRATION_FAILED |
| R-05 | 万级曲库首扫过慢 | NFR-03/04 | 中 | worker 并发 4 + 分批事务 + 可中断续扫（§10.1） | 首扫 >10min/万曲 |
| R-06 | FTS5 中文分词效果差 | 检索体验 | 中 | unicode61 + LIKE 回退 + 字段前缀匹配（D-12） | 召回率测试 |
| R-07 | 长播内存增长（WebAudio/封面缓存） | NFR-02/04 | 中 | 封面缓存上限 300MB + LRU；skipQueue 定长；60-performance 斜率门禁 | 斜率 >0.5MB/min |
| R-08 | 三平台媒体键差异 | FR-14 | 中 | MediaSession 为主 + globalShortcut 兜底；发布前人工核对 | 平台回归清单 |
| R-09 | 原生模块 ABI 不匹配 | 启动即崩 | 中 | electron-rebuild + CI 三平台验证 + asarUnpack | 启动 MODULE_NOT_FOUND |
| R-10 | 只读区被误改 | 合规事故 | 低 | protect-opensource.ps1 + 提交钩子 + 门禁校验 git status | 钩子阻断 |
| R-11 | 双端契约漂移（同一音源两端字段/错误码分叉） | FR-71 失效、双端体验割裂 | 中 | 双端同源 fixture 对照 + 端能力白名单（新增差异必须有 FIND 依据）+ 契约测试进门禁 | 20-api-contract 双端对照红灯 |
| R-12 | 逆向结论过期（上游改版、接口字段改名、工具升级导致复现失败） | 实现基于过时事实 | 高 | FIND 必带工具版本/样本 SHA256/日期；季度复核 + 运行时证据优先（冲突时运行时行为胜出） | 探针失败率上升、findings 复核超期 |
| R-13 | 工具或样本污染仓库 | 仓库膨胀、许可与合规风险、脱敏失效 | 中 | 工具只引用外部目录 + 90-quarantine 被 .gitignore 排除 + verify-structure 与 sanitize 双检（§19.7） | 提交中出现 .exe/.apk/.so/.jar |

---

## 19. 逆向工程支撑（TR-80 ~ TR-84，FR-70 ~ FR-73 / NFR-10 ~ NFR-11）

> 本节定义 `reverse/`（逆向取证区）的技术契约：**工具怎么引用、双端怎么分析、结论怎么进入 `main/`、怎样被测试验证**。
> 前提事实（Lead 实测，2026-11-09）：落雪的脚本引擎、取址与音质白名单、歌词/歌单/搜索接口、数据模型与迁移**没有公开文档**；双端参考实现只提供行为，不提供规格。因此外部契约必须取证（FR-70）。
> 边界：本区**只产出结论**，不产出可发布代码；工具在 `E:\vibe coding\Ghidra\tools`，**只引用、不复制**（NFR-10）。

### 19.1 六条硬约束（违反即返工）

| # | 约束 | 判定 |
| --- | --- | --- |
| 1 | **工具只引用，不复制** | 工具根固定 `E:\vibe coding\Ghidra\tools`；本仓库零工具本体（exe/dll/jar/zip/镜像），工具目录内零项目文件、日志、抓包 |
| 2 | **样本只进隔离区** | apk/so/exe/asar/抓包原文件一律 `reverse/90-quarantine/`，被 .gitignore 排除、不进备份 |
| 3 | **结论只进 50-findings** | `main/` 只采信 `reverse/50-findings/FIND-xxxx`，不引用取证脚本与样本 |
| 4 | **脱敏先于归档** | Cookie / uin / token / 手机号 / 本机路径一律占位符化（键名清单见 §14.3）；命中即视为未完成 |
| 5 | **只读取证** | 不修改被分析文件；Ghidra 用临时数据库；frida 只做观测，不改目标行为 |
| 6 | **可复现** | 每条结论含「命令 + 工具版本 + 样本 SHA256」，第二人可原样重跑 |

### 19.2 工具台账与引用方式

外部工具根：`E:\vibe coding\Ghidra\tools`（**14 项**，下表与实测目录一致）。

| 工具 | 版本 / 形态 | 引用路径（相对工具根） | 履职场景 | 本机限制（实测） |
| --- | --- | --- | --- | --- |
| Ghidra 发行包 | **12.1.3**，入口 `support/analyzeHeadless` | `ghidra_12.1.3_PUBLIC` | 原生二进制静态分析（PE / ELF） | 需 **JDK 21**；Windows 侧 provider **只接受 PE** |
| Ghidra 源码 | 上游镜像 | `ghidra` | 读实现、写自定义脚本 | 只读参考，不参与构建 |
| jadx | 见上游 README | `jadx` | dex → Java 反编译 | 混淆/加固包需配合 smali 对照 |
| apktool | **3.0.3** | `apktool` | 资源与清单还原、重打包对照 | Windows 侧启动器为 .cmd/.bat，REA 用 `execFile` 无法直调（§19.3） |
| frida | **17.17.0** + frida-server arm64 + frida-dexdump | `frida` | 动态插桩、内存观测、dex dump | 设备需 root 或可调试 |
| blutter | 补丁版（含 `README-patch.md`） | `blutter` | Flutter `libapp.so` 函数级反汇编 | 仅 Dart AOT 产物 |
| smali | 上游 | `smali` | 字节码级对照、补丁差异核验 | 只做对照，不改目标包 |
| web 套件 | mitmproxy / Playwright / JS 反混淆 / CyberChef | `web` | 协议抓包、前端逻辑还原 | 证书需自签；只抓自己的会话 |
| crawler 套件 | 15 项目 + katana | `crawler` | 站点发现与采集（契约对账用） | 速率自律，不压测第三方 |
| mtkclient | 上游 | `mtkclient` | 联发科设备取证 / 刷写 | 需特定设备与驱动 |
| xposed | dumpDex 通道 | `xposed` | 运行时 dex dump（与 frida-dexdump 互补） | 当前**只落源码**，未编译未装 |
| **rea** | **rea-agents 6.4.0 CLI**（本地快照 6.3.0），**170 个 MCP 工具** | `rea` | 编排层：原生 / JS·Electron / .NET / 网站逆向，带证据留痕 | Node 要求 `^22.19 \|\| ^24.11 \|\| >=26`（本机 v24.13.0 ✓）；**Ghidra 只是它的一个 provider** |
| rea-wsl 启动器 | PowerShell 封装 | `rea-wsl.ps1` | 在 WSL Ubuntu-24.04 内跑 rea（Android 必需） | 见 §19.3 |
| 工具区索引 | — | `README.md` | 版本、许可、环境与网络前提 | 与本节互为参照 |

**环境变量（rea 找到 Ghidra 的唯一途径）**：

| 变量 | 取值 | 作用 |
| --- | --- | --- |
| `GHIDRA_INSTALL_DIR` | `E:\vibe coding\Ghidra\tools\ghidra_12.1.3_PUBLIC` | rea 据此定位 `support/analyzeHeadless` |
| `JAVA_HOME` | `C:\Program Files\Java\latest\jdk-21` | Ghidra 12.x 需 JDK 21 |
| `REA_APKTOOL_COMMAND` | `/usr/bin/apktool`（WSL 内） | 让 rea 能执行 apktool |
| `REA_GHIDRA_STARTUP_TIMEOUT_MS` | 按需 | 大文件分析超时 |
| `REA_GHIDRA_LANGUAGE_ID` / `REA_GHIDRA_COMPILER_SPEC_ID` | 按需 | 指定处理器语言 / 编译器规格 |
| `GHIDRA_HEADLESS_MAXMEM`（其次 `GHIDRA_MAXMEM`） | 按需 | headless 内存上限 |

**引用纪律**：

1. `reverse/00-toolbox/` 只放台账（`TOOLS.md` 人读 / `tools.lock.json` 机读）+ 薄封装（`re-env.ps1` / `re-doctor.ps1` / `re-run.ps1`），**不落任何可执行本体**。
2. `re-env.ps1` 装配环境变量与 PATH，可 dot-source；环境变量优先于 PATH。
3. 任何会启动重型工具的调用，先打印完整命令行；`-WhatIf` 只打印不执行。
4. **构建不得耦合 `tools/` 路径**：缺少外部目录时，桌面与 Android 构建必须仍然成立（CLAUDE.md 分区契约）。
5. 台账版本一改，即触发相关 FIND 复核（R-12）。

### 19.3 双端分析路径差异（实测事实）

| 分析目标 | Windows 端 | Android 端 | 依据 / 原因 |
| --- | --- | --- | --- |
| Electron 主进程 / 渲染层 JS（asar） | rea(js) / wakaru / asar 解包 | 同一份业务逻辑，结论互用 | 双端共享契约层代码 |
| 原生 `.node` / exe / 更新器 | Ghidra 12.1.3（PE）+ frida attach | — | 桌面独有二进制 |
| APK / dex / 资源 | — | apktool 3.0.3（资源+清单）→ jadx（dex→Java）→ smali（字节码对照） | 顺序不可颠倒，否则资源名与混淆名对不上 |
| `.so`（arm64 ELF） | **不可**：rea 的 Ghidra provider 只接受 PE，对 ELF 直接拒绝 | **WSL Ubuntu-24.04 + `rea-wsl.ps1`**，同一套 Ghidra 12.1.3 | Lead 实测拒绝（非配置问题） |
| 脚本运行时（QuickJS 原生层） | BrowserWindow 沙箱窗口 | 原生 QuickJS（UserApiModule / JavaScriptThread / JsHandler，A-26） | 两端载体不同，契约必须对照（FR-72） |
| 运行时行为观测 | frida（Node/Electron attach） | frida-server arm64 + frida-dexdump | 设备需 root / 可调试 |
| 协议抓包 | mitmproxy（`web/` 套件） | 同左 + 设备代理指向本机 | 只抓自己的会话，凭据一律占位 |

**为什么 Android 必须走 WSL**（两条独立原因，缺一不可）：

1. Windows 侧的 rea **Ghidra provider 只支持 PE**，Android 的 arm64 ELF 会被直接拒绝 → 必须在 Linux 侧跑同一套 Ghidra。
2. REA 通过 Node `execFile`（**无 shell**）调用 apktool，而 Windows 上的 apktool 是 `.cmd/.bat` 启动器，无法直接执行 → WSL 内的 `/usr/bin/apktool` 可执行。

**调用方式**（启动器内部已固定三件套环境变量）：

~~~powershell
# 一次分析：Android arm64 ELF
& 'E:\vibe coding\Ghidra\tools\rea-wsl.ps1' analyze /tmp/sample.so --provider ghidra --format json

# 体检
& 'E:\vibe coding\Ghidra\tools\rea-wsl.ps1' doctor --format json
~~~

启动器行为（实测读过实现）：

1. 参数逐项单引号转义后拼成 bash 命令行，路径含空格也安全。
2. 生成的临时脚本按 **LF** 换行写入（CRLF 会让 bash 报错）。
3. 以 `wsl.exe -d Ubuntu-24.04 -- bash <临时脚本>` 执行，脚本内固定：

~~~bash
export GHIDRA_INSTALL_DIR='/mnt/e/vibe coding/Ghidra/tools/ghidra_12.1.3_PUBLIC'
export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-amd64
export REA_APKTOOL_COMMAND=/usr/bin/apktool
exec rea "$@"
~~~

样本路径约定：放 WSL 可读位置（`/mnt/e/...` 或 `/tmp`），分析产物留在 WSL `/tmp` 或回拷到 `reverse/90-quarantine/`（**不入库**）。

### 19.4 结论进入 `main/` 的唯一通道

~~~text
未知接口/行为 ──取证卡──► 证据（脱敏） ──归纳──► FIND-xxxx ──决策──► DEC-xxxx ──► TR-xx / DDL / 字段表 ──► main/ 实现
                                                                                    └──► tests/40-unknown-behavior 断言（可复跑）
~~~

| 环节 | 产物 | 位置 | 谁能写 |
| --- | --- | --- | --- |
| 任务卡 | RE-<WIN\|AND\|CORE\|NET>-<4位> | `reverse/<子区>/_tasks/` | 取证执行者（开工前填目标/样本 SHA256/允许工具/只读约束） |
| 证据 | 原始输出（已脱敏） | `reverse/<子区>/_evidence/RE-XXX-000n/` | 同上 |
| 结论 | `FIND-xxxx.md`（结论 + 置信度 + 命令 + 版本 + SHA256） | `reverse/50-findings/` | 同上 |
| 决策 | `DEC-xxxx`（为什么采信、落到哪条 TR） | `memory/40-decisions` | Lead |
| 契约 | TR 条目 / DDL / 字段映射表 | 本文 §5.3、§6.3 等 | 文档负责人 |
| 实现 | 代码 + 用例 | `main/` + `tests/` | 开发者 |

**硬规则**：

1. `main/` **不得** import/require `reverse/` 下任何文件，也不得在运行时读取 `reverse/90-quarantine/`。
2. 置信度为「推断 / 待验」的 FIND 只能支撑实验代码（`tests/90-sandbox`），不得进 `main/`。
3. FIND 与运行时行为冲突时，**以运行时证据为准**并回写 FIND（附录 B 的同一纪律）。
4. 一条 FIND 至少绑一条 TR 编号；找不到 TR 落点的结论，先补 TRD 再实现（CLAUDE.md 铁律 7）。

### 19.5 与 `tests/40-unknown-behavior` 的接口

| 阶段 | 动作 | 落点 |
| --- | --- | --- |
| 探测 | 按任务卡写最小探针（最小请求 / 最小样本），记录原始响应与边界：空结果、限流、字段改名、超时、错误码 | `tests/40-unknown-behavior` |
| 归档 | 原始响应脱敏后存 fixture，SHA256 写进 FIND | `tests/_fixtures` + `reverse/50-findings` |
| 断言 | 把结论写成可复跑断言：字段存在性、归一结果、错误码映射、长度上限 | `tests/40-unknown-behavior` |
| 固化 | 结论稳定后升级为契约用例，并做双端对照 | `tests/20-api-contract`、`tests/30-platform-compat` |
| 回归 | 上游变更 / 工具升级 → 复核 FIND；断言红灯即结论失效（R-12） | 同上 + `reverse/50-findings` |

**规则**：

1. 探针禁止把 Cookie / Token 直接落盘（NFR-07、§14.3），fixture 一律占位符化。
2. 一个 FIND 至少对应一条断言；找不到断言方式的结论视为未完成（CLAUDE.md 铁律 1）。
3. 用例命名 `40-<源>-<主题>-<期望>.test.mjs`，用例头注释写 FIND 编号与证据路径，便于双向追溯（FR-73）。
4. 探测不得触碰用户真实账号数据；需要登录态的接口，用用户自备且在 `backup/private/` 的凭据做一次性会话，结论中不得留痕。

### 19.6 子区、编号与产物目录

| 子区 | 干什么 | 典型输入 | 主要工具 |
| --- | --- | --- | --- |
| `00-toolbox` | 工具台账、环境装配、体检、统一调用入口 | — | `re-env` / `re-doctor` / `re-run` |
| `10-windows` | Windows 端逆向：asar、`.node`、exe、更新器 | asar / node / exe | rea(js)、Ghidra、frida |
| `20-android` | Android 端逆向：APK、dex、so、QuickJS 原生层 | apk / dex / so | apktool、jadx、blutter、frida、rea-wsl |
| `30-core` | 落雪核心/底层：脚本引擎、取址、歌词、歌单、DB schema、IPC | 脚本协议 / DDL | rea、静态阅读、抓包对照 |
| `40-network` | 协议与流量：抓包、HAR、限流观测 | 请求 / 响应 | mitmproxy、CyberChef |
| `50-findings` | **结论产出**（唯一可被 `main/` 采信） | 证据 | — |
| `60-scripts` | 我方薄脚本（只调外部工具） | — | PowerShell |
| `90-quarantine` | 样本、提取物、临时产物（**不入库**） | 任意二进制 | — |

编号规则：任务卡 `RE-<子区代码>-<4位>`（`WIN` / `AND` / `CORE` / `NET`），全局递增不复用；结论 `FIND-<4位>` 同样全局递增。

产物目录契约：

| 内容 | 路径 | 是否入库 |
| --- | --- | --- |
| 样本 / 提取物 / 临时产物 | `reverse/90-quarantine/<任务号>/` | **否**（.gitignore 排除） |
| 脱敏证据 | `reverse/<子区>/_evidence/RE-XXX-000n/` | 是 |
| 结论 | `reverse/50-findings/FIND-xxxx.md` | 是 |
| 工具台账 | `reverse/00-toolbox/TOOLS.md` + `tools.lock.json` | 是 |
| 报告（可选） | `reverse/<子区>/_reports/` | 是（只增不改） |

### 19.7 门禁、红线与追溯

1. `verify-structure.ps1` 增判：仓库内不得出现工具本体或样本（`.exe` / `.dll` / `.jar` / `.apk` / `.so` / 工具 `.zip`），`reverse/90-quarantine` 必须被 .gitignore 覆盖。
2. `sanitize.ps1 -CheckOnly` 覆盖 findings 与 evidence，键名清单同 §14.3；命中 HIGH 即阻断提交。
3. 构建与打包（§13）不得依赖 `reverse/` 或 `tools/` 路径。
4. 取证只服务于**接口契约与兼容性**：不修改被分析文件、不破解付费/授权/风控机制、不把样本或提取物再分发。
5. 追溯：`FIND-xxxx` ↔ ARD 的 `T-xxx` ↔ memory 的 `DEC-xxxx` ↔ 本文 `TR-xx` 四方互引，缺一视为未完成（TR-83）。
6. 复核节奏：工具版本变更、参考实现升版、发布候选前，各复核一次相关 findings 的有效期。

---

## 附录 A：本次勘察的实测证据（只读区）

> 说明：勘察期间（约 20:20-20:22）只读区曾被只读 ACL 误伤而短暂无法读取（icacls 的 deny 附带了 SYNCHRONIZE 权限，Lead 已于 20:22 修复并复测：读正常、写/删被拒、git log 正常，protect-opensource.ps1 -Mode check 2/2 PASS）。下表全部是**读访问正常期间实际读取**的结果；仍未核实的内容见附录 B。

| # | 证据路径（opensource/lx-music-desktop） | 实测结论 |
| --- | --- | --- |
| A-01 | package.json | 版本 2.12.6；electron 42.11.6；vue ~3.3.13；better-sqlite3 ^13.0.3；webpack 5.106.2；typescript 5.9.3；electron-builder ^26.15.7；electron-updater 6.8.9；engines node >= 22；license Apache-2.0 |
| A-02 | package.json scripts | 4 个 webpack 构建目标（main/renderer/renderer-lyric/renderer-scripts）；打包 target 覆盖 setup/portable/green/win7_setup/win7_green/dmg/deb/rpm/appImage/pacman |
| A-03 | src/ 目录统计 | renderer 444 文件、main 144、common 78、renderer-lyric 35、static 22、lang 10 |
| A-04 | src/main/modules/ | commonRenderers / hotKey / openApi / sync / userApi / winLyric / winMain + appMenu.ts / tray.ts |
| A-05 | src/main/worker/dbService/tables.ts | 9 张表 + 3 个索引（db_info、my_list、my_list_music_info、my_list_music_info_order、music_info_other_source、lyric、music_url、download_list、dislike_list）；DB_VERSION = '2' |
| A-06 | src/main/worker/dbService/db.ts | 库文件 lx.data.db；fileMustExist 首启失败即建表；journal_mode = WAL；启动 PRAGMA optimize；verifyDB 失败即 db.close() |
| A-07 | src/main/worker/dbService/migrate.ts | 仅 version '1' → '2' 一条分支（补建 dislike_list），版本号存 db_info.version |
| A-08 | src/main/worker/dbService/verifyDB.ts | 归一化（去换行/空白/分号/注释）比对 sqlite_master.sql 与声明 DDL |
| A-09 | src/main/modules/userApi/main.ts | 沙箱为独立 BrowserWindow：contextIsolation:true、nodeIntegration:false、sandbox:false、webgl:false、images:false、show:false；loadURL 使用 data:text/html；5 个 denyEvents；权限请求一律 false；setWindowOpenHandler 为 deny；关闭时清 authCache/storageData/cache |
| A-10 | src/main/modules/userApi/renderer/preload.js（377 行） | 暴露 window.lx（EVENT_NAMES、request、send、on、utils.crypto/buffer/zlib、currentScriptInfo、version '2.0.0'、env 'desktop'）；校验 URL ≤2048 且匹配 ^https?:、lyric ≤51200、tlyric/rlyric ≤5120、lxlyric ≤8192、timeout ≤60000（默认 60000）、updateAlert log ≤1024；allSources = kw,kg,tx,wy,mg,local；音质白名单 128k/320k/flac/flac24bit |
| A-11 | src/main/modules/userApi/rendererEvent/rendererEvent.ts | 每请求 requestKey，超时 20000ms 自动取消（cancelRequest） |
| A-12 | src/renderer/core/useApp/useInitUserApi.ts | 脚本回传按 actions（musicUrl/lyric/pic）动态装配 userApi.apis[source] 并写入 qualityList |
| A-13 | src/renderer/utils/musicSdk/api-source.js 与 api-source-info.ts | 内置直链实现全部注释、sources 为空 → apis() 抛 Api is not found（播放地址只能来自 user_api） |
| A-14 | src/renderer/utils/musicSdk/index.js | 音源清单 kw 酷我 / kg 酷狗 / tx QQ / wy 网易 / mg 咪咕 / xm 虾米（bd 注释） |
| A-15 | src/common/types/music.d.ts | 统一模型按源特化：meta 含 qualitys/_qualitys/songId/albumName/picUrl；kg 增 hash/albumAudioId；tx 增 strMediaMid/albumMid；mg 增 copyrightId/lrcUrl/mrcUrl/trcUrl；MusicInfoLocal.meta 含 filePath/ext |
| A-16 | src/common/defaultSetting.ts | download.maxDownloadNum 为 3；download.fileName 为「歌名 - 歌手」；skipExistFile true；isEmbedPic true；isEmbedLyricLx true；lrcFormat utf8；savePath 默认桌面 |
| A-17 | src/renderer/worker/download/download.ts（326 行） | 重试上限 2 次（retryNum 超过 2 终止）；Resume failed 删文件重下；ENOTFOUND 触发 refreshUrl；EPERM 直接报写权限错误；已完成文件判定 size 大于 100 |
| A-18 | src/common/utils/download/Downloader.ts | 断点续传并保留 resumeLastChunk 做末块哈希比对，不一致报 The resource cannot be resumed download |
| A-19 | src/renderer/plugins/player/index.ts | HTMLAudioElement + AudioContext + MediaElementAudioSourceNode + AnalyserNode + 10 段 BiquadFilter + ConvolverNode（IR wav）+ PannerNode + AudioWorkletNode（pitch-shifter 的 ola-processor.js / phase-vocoder.js） |
| A-20 | src/main/modules/winMain/main.ts | 主窗口 nodeIntegration: true、nodeIntegrationInWorker: true、contextIsolation: false、sandbox: false（本项目分叉点：全部收紧） |
| A-21 | src/common/ipcNames.ts（195 行） | 通道按 common/player/dislike/winMain 等分组，名称为 snake_case 字符串常量 |
| A-22 | build-config/ | 4 套 webpack 配置 + build-pack.js；lib/ 内置 5 个平台 better_sqlite3*.node（linux-arm/arm64/x64、win32-ia32/x64） |
| A-23 | opensource/lx-music-mobile/package.json | 版本 1.9.2（versionCode 79）；react-native 0.73.11；react 18.2.0；react-native-track-player 为 fork；AsyncStorage ~2.1.2；react-native-navigation 7.39.2；engines node >= 18 |
| A-24 | opensource/lx-music-mobile/src/plugins/storage.ts | AsyncStorage 分片存储：单键上限 500000 字符，分片键前缀 @___PART___ 与 @___PART_A___，兼容旧分隔符方案 |
| A-25 | mobile src/utils/nativeModules/userApi.ts 与 android/.../assets/script/user-api-preload.js（594 行） | 移动端脚本由原生 QuickJS 执行（UserApiModule.sendAction 传 request/response 等），preload 收紧 __lx_native_call__ 并做长度守卫（1MB/2MB） |
| A-26 | mobile android/app/src/main/java/.../userApi/ | 原生模块 QuickJS.java、JavaScriptThread.java、JsHandler.java、UserApiModule.java（桌面端无对应实现，两端沙箱载体不同） |
| A-27 | src/main/app.ts（337 行） | 便携模式：win32 且 exe 同级存在 portable 目录时 appData/userData 改指 portable/userData；数据目录为 userData/LxDatas；deeplink scheme 为 lxmusic；applyElectronEnvParams 支持 cmdParams（dha 关硬件加速、dhmkh 关媒体键、proxy-server 走 Chromium 开关）；verify 失败时弹窗并把 lx.data.db（含 -wal/-shm）改名 .bak 后重建空库；web-contents-created 统一安全策略：will-navigate 白名单、setWindowOpenHandler 外链交给 shell.openExternal 且 action=deny、will-attach-webview 剥 preload 且 nodeIntegration=false、禁用拼写词典下载 |
| A-28 | src/common/utils/lyric-font-player/ | 目录存在 4 个文件：font-player.js（11455B）、index.js（7767B）、line-player.js（7573B）、utils.js（1513B）；逐字渲染细节未逐行核（见 B-04） |
| A-29 | build-config/build-pack.js（311 行） | electron-builder 配置：appId cn.toside.music.desktop、productName lx-music-desktop、protocols lxmusic、files 白名单（dist/** 与 better-sqlite3 等原生 .node）、asar.smartUnpack=false、extraResources ./licenses、publish 为 github provider（lyswhut/lx-music-desktop）；**未见 hardenedRuntime / entitlements / notarize 配置** |
| A-30 | src/main/modules/sync/ | 同步 = node:http + WebSocket（ws）+ message2call RPC；客户端鉴权 hello → /id → /ah（key = MD5(authCode) 前 16 位再 base64，AES 包裹 RSA 公钥交换）；服务端每 3 分钟轮换授权码；主窗口关闭即 stopServer / disconnectServer；合并方向按 merge_local_remote、merge_remote_local、overwrite_local_remote、overwrite_remote_local 命名 |
| A-31 | src/main/modules/openApi/index.ts（297 行） | 外部控制为 node:http 服务，响应头 Access-Control-Allow-Origin 为 *，按播放器状态键（status/name/singer 等）订阅推送；接口清单未逐条抄录 |
| A-32 | src/renderer/utils/musicSdk/kw/musicSearch.js（126 行） | 单页 30 条；请求 search.kuwo.cn/r.s；原始行关键字段 MUSICRID 与 N_MINFO（按分号切分后用正则解析 level/bitrate/format/size）；缺失 N_MINFO 时返回 null |

## 附录 B：待核与已核清单（状态 / 计划）

| # | 条目 | 状态 | 结论 / 计划 |
| --- | --- | --- | --- |
| B-01 | sync 协议（服务端/客户端、鉴权、合并策略） | 已核（骨架） | 见 A-30：HTTP + WebSocket + message2call，AES/RSA 握手，3 分钟授权码轮换。**剩余**：四种合并方向的逐字段规则未核 → P2 做同步设计时再读，不阻塞 M1 |
| B-02 | openApi 控制面 | 已核（形态） | 见 A-31：node:http + CORS 全开 + 状态键订阅。**剩余**：接口清单未抄录 → P2 若做外部控制再补 |
| B-03 | app.ts 数据目录与启动初始化 | 已核 | 见 A-27：便携模式、userData/LxDatas、deeplink lxmusic、verify 失败让位重建、web-contents 安全策略，均已写入 §6.1 / §6.5 / §11 |
| B-04 | lyric-font-player 逐字渲染实现 | 已核（存在性 + 文件清单） | 见 A-28：4 个文件确认存在。**剩余**：逐行算法与性能特征未读 → 复制改造前必须完整阅读并按 §4.5 登记 |
| B-05 | 各源 musicSearch 字段差异 | 部分已核（1/5） | 见 A-32：kw 已核（30 条/页、MUSICRID、N_MINFO 正则）。**剩余**：kg/tx/wy/mg 四源未逐行 → 在 20-api-contract 采集 fixture 阶段补齐，本文件不预填猜测字段 |
| B-06 | 打包签名 / 公证参数 | 已核（无公证配置） | 见 A-29：仅 appId/productName/protocols/files/asar/publish(github)。**剩余**：三平台签名与 macOS 公证无现成配置可抄 → 由本项目自建（§13.3 / §16.2），M4 前定方案 |

> 纪律：标「已核」的条目可直接作为实现依据；标「部分已核 / 剩余」的条目在动工前必须按 AGENT.md §4.3（未知内容处理流程）先探测、再结论、再实现，**不得**凭印象写进 main/。

## 附录 C：术语

| 术语 | 含义 |
| --- | --- |
| Provider | 音源提供者实现，含内置与脚本两类 |
| 脚本 Provider / user_api | 用户导入的 lx.* v2 脚本，经沙箱执行 |
| 统一实体模型 | 跨源归一化后的 Song/Playlist/Album/Artist/Quality |
| 能力矩阵 | ProviderCapabilities，声明可用动作与音质 |
| 沙箱窗口 | 执行脚本的独立 BrowserWindow |
| 快照 | 迁移前/每日的数据库文件副本 |
| 门禁 | test-gate.ps1 对 typecheck/lint/test/脱敏/只读区的放行判定 |
| rea | 智能体化逆向工具（npm `rea-agents`，6.4.0 CLI，170 个 MCP 工具）；Ghidra 只是它的一个 provider |
| FIND | 逆向结论条目 `FIND-xxxx`，含证据路径、命令、版本、样本 SHA256 与置信度 |
| 隔离区 | `reverse/90-quarantine/`，存放样本与提取物，被 .gitignore 排除、不入库 |
| 端能力白名单 | 双端允许存在的差异清单（如桌面 hires、移动离线缓存字段），新增项必须有 FIND 依据 |

---

## 20. 洛林音乐：子应用形态与音源层（重建版）← 作废

> **本节已归档**：见 [`docs/archive/TRD-20-rebuild-superseded.md`](archive/TRD-20-rebuild-superseded.md)。
>
> 作废原因：2026-11-27 项目转型，落雪 vendor 已删除，本节技术前提不复存在。
> 现行方案见 §21。

---

## 21. 项目转型（2026-11-27）

> **本章取代 §20 的重建版方案**。§20 依据的落雪 vendor 已删除，作废保留供追溯。

### 21.1 技术方向变更

| 项 | 转型前 | 转型后 |
| --- | --- | --- |
| 内核 | 落雪 vendor（290 MB） | **自研** |
| 外壳 | Electron + Kotlin 双端 | **待定** |
| 音源 | 落雪 musicSdk 五源 | **待定** |
| 重点 | 四模式子应用 | **播放页 UI + 行为** |

### 21.2 逆向资产位置变更

```
本仓库   →   E:\vibe coding\Ghidra\work\MusicClients/
reverse/     docs/findings/          25 份结论
             analysis/               五样本评估
             specs/player/           播放页四路规格 ★
             project/                开源项目（EchoMusic/落雪两端）
```

### 21.3 播放页技术要点（从规格提取）

#### 版面骨架（四家一致）

```
顶栏 → 封面 → 歌名/歌手 → 歌词 → 进度 → 控制 → 底栏
```

#### 关键数值（实测，可直接用）

| 项 | 值 | 来源 |
| --- | --- | --- |
| 唱片旋转周期 | **20000 ms/圈** | 网易云 `RotationRelativeLayout.java:344-352` |
| 暂停保角 | 存 `mRotationOffset` 再 stop | 同上 L216-224 |
| 变速保角 | `setCurrentPlayTime((cur/360)*duration)` | 同上 L483-487 |
| 唱针反向补偿 | 子 view 反向旋转 `-angle` | 同上 L187-212 |
| 切碟横移 | **400 ms** + DecelerateInterpolator | 同上 L21/L189 |
| 甩动切歌阈值 | **±1.7 px/ms** | `PlayerDiscViewFlipper.java:292/303` |
| 滑块缩放 | 200 ms | `PlayerSeekBarNew.java:337` |
| 缓冲指示 | 800 ms | 同上 L336 |
| 歌词滚动 | **420 ms** + PathInterpolator(0.3,0.98,1,1) | QQ音乐 `PlayerFrameLayout:704/711` |
| 歌词刷新 | **40 ms** | QQ音乐 `BaseLyricView:232` |
| 吸顶/回弹 | 200/300 ms FastOutSlowIn | QQ音乐 L131/140 |
| 控制区高 | 102.0 dp | 酷狗 `aa1.xml` |
| 播放按钮 | 104.0 dp | 同上 |
| 上/下一首 | 85.0 dp | 同上 |

#### 歌词两条路线

| 路线 | 平台 | 实现要点 |
| --- | --- | --- |
| **逐行** | 酷狗 | `onDraw` 按行索引取当前行+下一行，`o%2` 交替 |
| **逐字 QRC** | QQ音乐/网易云/QQ音乐PC | 每字带 `startTime` + `duration`，独立染色 |

**决策待定**：逐字视觉效果更好，但依赖音源提供 QRC 格式。

### 21.4 遗留技术债

| # | 项 | 说明 |
| --- | --- | --- |
| 1 | 音源方案 | 落雪已删，需重新定 |
| 2 | 技术栈 | 外壳与 UI 框架待定 |
| 3 | 双端策略 | 先做一端还是并行 |

---

## 变更记录

| 版本 | 日期 | 变更 |
| --- | --- | --- |
| v1.0.0 | 2026-11-09 | 建立 19 章技术需求 |
| v1.2.0 | 2026-11-11 | 新增 §20 重建版（子应用形态与音源层），20 章 |
| v2.0.0 | 2026-11-27 | **项目转型**：§20 归档（落雪 vendor 已删），新增 §21 新方向；TRD 由 2044 行降至 1730 行 |