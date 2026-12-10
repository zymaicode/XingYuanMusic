# ARD — 项目进度记录（Architecture / Activity / Roadmap Record）

> 五项文档之一。PRD 说「做什么」，TRD 说「怎么做」，**ARD 说「做到哪了」**。
> 唯一看板：任何任务的状态、证据、阻塞都只在这里登记。口头同步不算。
> 版本：v1.0.0 ｜ 最后更新：2026-11-09

---

## 1. 这份文档怎么用

| 场景 | 动作 |
| --- | --- |
| 开工前 | 查任务板找到自己的 `T-xxx`，确认「依据」「写入范围」「验收标准」 |
| 开工时 | 状态改 `DOING`，填「实际开始」 |
| 卡住时 | 状态改 `BLOCKED`，在 §7 写阻塞原因 + 解除条件 + 谁能让它解除 |
| 完成时 | 状态改 `DONE`，填「证据」（测试报告路径 / 命令+退出码），并在 §5 追加一行日志 |
| 收尾时 | 确认 `memory/` 有对应记录，否则任务不算 DONE |

**状态机**：`TODO → DOING → REVIEW → DONE`，异常态 `BLOCKED`（必须写原因）。不允许出现「差不多完成」。

---

## 2. 目标分解（WBS）

PRD 的里程碑 → 可执行任务。每条任务都能回溯到 PRD 条目与 TRD 章节。

### 2.1 M0 基线（工程地基）

| ID | 任务 | 依据 | 状态 | 写入范围 | 证据 |
| --- | --- | --- | --- | --- | --- |
| T-001 | 建立 7 大分区与 9 个测试子区（全英文） | PRD §7 约束 1-3 | DONE | 全仓库目录 | `verify-structure.ps1` → partitions PASS |
| T-002 | 编写 CLAUDE.md（项目宪法 + 五项文档索引 + 七条铁律） | — | DONE | `CLAUDE.md` | 文件 + 变更记录 |
| T-003 | 编写 AGENT.md（角色、写入范围、验证协议、自检清单） | — | DONE | `AGENT.md` | 文件 + 变更记录 |
| T-004 | 编写 PRD（定位、范围、FR/NFR、里程碑） | — | DONE | `docs/PRD.md` | v1.0.0 |
| T-005 | 编写 TRD（技术栈实测、架构、模块边界、接口与数据） | PRD FR/NFR 全部 | DONE | `docs/TRD.md`, `docs/architecture/` | v1.0.1（1359 行）：18 节 + 32 条只读区实测证据 + 追溯矩阵；架构图 4 份（overview/module-map/data-model/ipc-contract）；Lead 抽查 3 项证据与源码逐字一致 |
| T-006 | 克隆开源参考实现并加只读锁 | PRD §1.1 / §7 约束 1 | DONE | `opensource/` | desktop 848 文件 @`323e4ba`；mobile 783 文件 @`0669d1b`；`protect-opensource.ps1 -Mode check` → 2/2 PASS |
| T-007 | 工具链脚本（结构自检 / 只读保护 / 脱敏 / 快照 / 记忆检索 / 钩子） | PRD NFR-08 | DONE | `toolchain/scripts/`, `toolchain/hooks/` | 见 §6 门禁状态 |
| T-008 | 测试区体系 + 用例模板 + 测试门禁脚本 | PRD §6 成功指标「回归缺陷逃逸 0」 | DONE | `tests/` | 9 子区 + 5 份可执行用例 61 例全通过；`tests/_cases/` 模板 + 5 份用例文档；`tests/_reports/20261109-2036-all/`；门禁阳性 exit 0 / 阴性 exit 1 |

### 2.2 M1 骨架（首个可运行闭环）— 历史 WBS，已 SUPERSEDED

> **状态说明**：本节是最初的**粗粒度规划**（`T-009`~`T-016`），已在执行中被 `T-070+` 的细化任务取代。
> **实际状态请查 §12.10（M1 验收映射）与 §12.12~§12.32（M1 各轮交付），以及 §3 的进度快照。**
>
> 不把旧编号逐条映射到新编号：粒度不同（旧=能力块，新=可交付切片），强行映射会**造假**。
> 旧编号**保留不删**，避免历史引用断链。

| ID | 任务 | 依据 | 状态 | 写入范围 | 验收标准 |
| --- | --- | --- | --- | --- | --- |
| T-009 | 应用壳与进程骨架（主进程 / 渲染层 / IPC 通道） | PRD FR-60；TRD 进程模型 | SUPERSEDED | — | 见 §12.12 起各轮交付 |
| T-010 | 统一实体模型与共享类型 | PRD §4.1 实体草案 | SUPERSEDED | — | 见 §12.12 起各轮交付 |
| T-011 | Provider 抽象与注册表（含健康检查） | PRD FR-01/03/04 | SUPERSEDED | — | 见 §12.12 起各轮交付 |
| T-012 | QQ 音乐 Provider（搜索/歌单/播放地址） | PRD FR-02 | SUPERSEDED | — | 音源接入见 §12.4x；**形态复刻见 §2.10 / SPEC-QQMUSIC** |
| T-013 | 网易云 Provider（同上） | PRD FR-02 | SUPERSEDED | — | 同上 |
| T-014 | 落雪系音源脚本 Provider（沙箱执行 + 权限白名单） | PRD FR-05；NFR-06 | SUPERSEDED | — | 见 §12.4x（T-183 真实音源接入） |
| T-015 | 播放内核最小闭环（队列 / 切歌 / 失败跳过） | PRD FR-10/11 | SUPERSEDED | — | 见 §12.12 起各轮交付 |
| T-016 | 本地音乐库索引（扫描 / 增量 / 标签解析） | PRD FR-20/21 | SUPERSEDED | — | 见 §12.12 起各轮交付 |

### 2.3 M2 可用 — 历史 WBS，已 SUPERSEDED

> 同上：细粒度执行在 §12.33~§12.43（M2 各轮交付）。**实际状态见 §3 进度快照。**

| ID | 任务 | 依据 | 状态 |
| --- | --- | --- | --- |
| T-017 | 歌单增删改与拖拽排序 | PRD FR-30 | SUPERSEDED |
| T-018 | 音质切换与降级策略 | PRD FR-12 | SUPERSEDED |
| T-019 | 歌词同步与翻译 | PRD FR-13 | SUPERSEDED |
| T-020 | 批量下载、命名模板、断点续传 | PRD FR-40/41 | SUPERSEDED |
| T-021 | 设置持久化与配置导入导出（脱敏） | PRD FR-61/NFR-07 | SUPERSEDED |
| T-022 | 诊断页（音源状态、失败原因、日志） | PRD NFR-05 | SUPERSEDED |

### 2.4 M3 打磨 / M4 发布 — **现行有效**（尚未开始）

> 与 §2.2/§2.3 不同，本节**未被取代**：M3/M4 确实还没开始，保持 `TODO` 是准确的。

| ID | 任务 | 依据 | 状态 |
| --- | --- | --- | --- |
| T-023 | 桌面歌词、迷你模式、托盘、全局快捷键 | PRD FR-50/51/53 | TODO |
| T-024 | 主题与缩放 | PRD FR-52 | TODO |
| T-025 | 三平台构建、签名、更新通道 | PRD NFR-09 | TODO |
| T-026 | 性能与长播稳定性验收（对齐 NFR-01/02/03/04） | PRD NFR | TODO |

### 2.6 M0.5 逆向取证基线（reverse/）

PRD v1.1.0 §4.9（FR-70…FR-73）与 TRD v1.0.2 §19 的落地任务。

| ID | 任务 | 依据 | 状态 | 写入范围 | 证据 |
| --- | --- | --- | --- | --- | --- |
| T-027 | 建立逆向区 `reverse/`（8 个子区）+ 工具台账（TOOLS.md / tools.lock.json，EXTERNAL-ONLY） | FR-73 / NFR-10 | DONE | `reverse/00-toolbox` | `tools.lock.json`（14 项工具）+ 结构门禁 `reverse-tool-registry` PASS |
| T-028 | 三件套：`re-env.ps1`（环境装配）、`re-doctor.ps1`（16 项体检）、`re-run.ps1`（统一调用） | NFR-10 | DONE | `reverse/00-toolbox` | doctor exit 0：Node 24.13.0 / JDK 21.0.10 / Ghidra 12.1.3 / jadx 1.5.6 / apktool 3.0.3 / frida 17.17.0 / rea 6.4.0 / WSL Ubuntu-24.04 全 OK |
| T-029 | 端到端实证：Ghidra headless 分析真实 PE 样本（`better_sqlite3_win32-x64.node`） | FR-71 | DONE | `reverse/90-quarantine` | `Analysis succeeded`，111 s，临时工程自动清理，exit 0 |
| T-030 | Windows 端：ASAR 结构 + renderer 逻辑 + 更新器取证 | FR-70 | REVIEW | `reverse/10-windows` | 任务卡 RE-WIN-0001（ASAR 结构）/0002（userApi 沙箱 + IPC）/0003（.node + exe + 更新器）已就绪，含证据基线 `main.ts:83-117`；样本未落位 |
| T-031 | Android 端：APK 结构 + dex 入口 + QuickJS 原生层 + frida 动态 | FR-70/FR-72 | REVIEW | `reverse/20-android` | RE-AND-0001（APK/dex）/0002（smali 定点）/0003（so + QuickJS 7 通道）就绪；实测 `smali/` 为空目录、`frida-dexdump` 需 `python -m` |
| T-032 | 核心：`window.lx` 脚本引擎契约（暴露面/守卫/超时/回传） | FR-72 | REVIEW | `reverse/30-core` | RE-CORE-0001 就绪：暴露面 `preload.js:192-311`、守卫 2048/51200/5120/8192/1024/60000 |
| T-033 | 核心：取址与音质白名单契约（128k/320k/flac/flac24bit） | FR-70 | REVIEW | `reverse/30-core` | RE-CORE-0002 就绪：`TRY_QUALITYS_LIST` + 降级算法 `music/utils.ts:221-286` |
| T-034 | 核心：SQLite 9 表 schema + 迁移 v1→v2 契约 | FR-70 | REVIEW | `reverse/30-core` | RE-CORE-0003（歌词/歌单/搜索 + OpenAPI）/0004（9 表 + `DB_VERSION='2'`：`tables.ts:120-231`、`migrate.ts:29-48`）就绪 |
| T-035 | 协议：抓包环境 + HAR 脱敏 + 字段反推 | FR-70/FR-73 | REVIEW | `reverse/40-network` | RE-NET-0001（抓包/HAR/脱敏）/0002（字段反推 + 限流）就绪；mitmweb 在 `E:\Python\Scripts` |
| T-036 | 双端一致性基线：同一音源在 Windows/Android 的契约对照 | FR-71 | TODO | `reverse/50-findings` | 待 FIND 产出后汇总 |
| T-037 | 文档升版：PRD v1.1.0（双端 + FR-70…73 + NFR-10/11）、TRD v1.0.2（§19 逆向支撑 + TR-80…84 + TRD 双端化） | FR-70…73 | DONE | `docs/PRD.md`, `docs/TRD.md` | PRD 270 行 / TRD 1579 行，变更记录齐备 |

### 2.7 主干代码导入（main/src/vendor）

| ID | 任务 | 依据 | 状态 | 写入范围 | 证据 |
| --- | --- | --- | --- | --- | --- |
| T-038 | 两端源码整树复制进 `main/src/vendor`（冻结分叉 + PROVENANCE） | CLAUDE.md 铁律 3 / TRD §4.2 | DONE | `main/src/vendor`、`toolchain/scripts/vendor-import.ps1` | desktop 812 文件 / 15.57 MB @`323e4ba`；mobile 749 文件 / 6.38 MB @`0669d1b`；排除 6 个编译产物；门禁 `vendor-provenance` PASS |
| T-039 | 包装/适配层：`main/src/provider`、`main/src/core` 基于 vendor 契约实现 | TRD §5 / FR-01…05 | DONE | `main/src/provider`、`main/src/core` | provider 侧：新增 `contract.mjs` + 三适配器 + 合并注册表（capabilities 分取证/运行两层口径）。core 侧：新增 `search.mjs`（多源并行/去重标记/稳定排序/单源失败隔离）、`cache.mjs`（LRU+TTL）、`playback.mjs`（降级序列 + degraded 标记 + E_UNSUPPORTED 短路），22 例用例。全量 1930 全绿。见 EXP-0042 / EXP-0044 |
| T-040 | 上游升级与安全复查机制（季度） | NFR-08 / DEC-0007 | TODO | docs、`vendor-import.ps1` | 每次升级记 `DEC-`，比对 commit 与 changelog |
| T-041 | vendor 完整性测试（文件数/commit 与 PROVENANCE 一致） | 铁律 2 | TODO | `tests/00-unit` | 当前由结构门禁 `vendor-provenance` 兜底 |

### 2.8 样本级逆向（reverse/71–79）

五个真实样本的并行逆向。样本与产物全部在 `reverse/90-quarantine/`（不入库），子区编号见 DEC-0009。

| ID | 样本 | 子区 | 状态 | 负责 | 产出 |
| --- | --- | --- | --- | --- | --- |
| T-042 | QQ音乐 安卓 20.9.8.8（196 MB） | `71-android-qqmusic` | DONE | android-qqmusic | **93,321 .java / 702.4 MiB**；27 dex / 256,700 class_defs；161 so；**未加壳**（四轮扫描全阴性）；意外收获：`apktool/unknown/src` 含 TAF JCE Java 源码 → 取址协议可静态复原 |
| T-043 | 网易云 安卓 9.6.22（169 MB） | `72-android-netease` | DONE | android-netease（收尾时子代理终止，卡片由 Lead 补） | **103,517 个 .java / 570 MB**；21 dex；易盾壳（仅包 Application，业务 dex 明文）；产物 + README + FIND-7201 + 16 份 evidence |
| T-044 | 酷狗概念版 2.5.5（58 MB） | `73-android-kugou` | DONE | android-kugou | 21,288 个 .java / 126.5 MiB；8 dex / 51,314 class_defs；54 so；**未加壳**（三轮扫描 0 命中） |
| T-045 | 网易云 PC 3.1.43（159 MB） | `74-windows-netease` | DONE | windows-netease + Lead 解包 | CEF（非 Electron）；`orpheus.ntpk`=ZIP@100 → 1,345 文件 / 247 JS / 22.3 MB；beautify 8 chunk（app.chunk→188,877 行）；565 端点；**weapi/eapi 常量表复原并自测通过** |
| T-046 | QQ音乐 PC build 2281（107 MB） | `75-windows-qqmusic` | REVIEW | Lead | 314 文件解包 + 端点线索（1472 URL / 137 主机）+ FIND-7501 |

### 2.9 动态分析（reverse/40-network + 各样本子区）

| ID | 任务 | 状态 | 负责 | 结果 |
| --- | --- | --- | --- | --- |
| T-047 | 动态分析环境：emulator root + 系统 CA + 全局代理 + mitmproxy；Windows 侧 CDP + frida | DONE | Lead | 链路打通：GMS 流量可抓；CDP 拿到 94 条页面 flow；frida 可附加主进程 |
| T-051 | 统一设置页：schema 驱动 + 持久化 + 生效 | FR-02 / NFR-05 | DONE | `main/contracts/settings-schema.json`、三端 | schema v1.1.0（13 项全带 optionLabels/unit）；Android 改为解析同一份 JSON（`SettingsSchema.kt`），清零 4 处硬编码；新增 `SettingsStore.kt`（原子写/首次不写盘/坏数据不覆盖/版本迁移）与 `SettingsEffect.kt`（主题 palette/fontScale/reduceMotion）；构建期从 `main/contracts` 同步 JSON 到 assets。真机验证：点浅色→落盘→重启 loaded→bg=#FAFAFA。见 EXP-0043 / EXP-0044 |
| T-048 | Android 运行期取证（酷狗/网易云/QQ音乐） | BLOCKED | — | 酷狗 ABI 不符（仅 armeabi/x86）；网易云易盾壳在 arm 翻译层加载失败；需真机或 arm64 全模拟 |
| T-049 | 网易云 PC API 明文抓取 | DOING（路线已修正） | Lead | ❌ 原假设被证伪：`cloudmusic.dll` 中 `/eapi/`、`/api/...`、`weapi` 均 **0 命中**（见 FIND-DYN-04）→ 改为「JS 桥重打点 + Aegis 签名入参」两条新路线 | 三栈钩子全部挂上（libcurl/WinHTTP/cronet）+ ModuleObserver；**已抓到真实 URL**（httpdns/netapm）；eapi 仍未命中 → 判定为 `cloudmusic.dll` 私有栈（见 FIND-DYN-02） |
| T-050 | QQ音乐 PC 运行期抓包 | DOING | Lead | 用户已真实安装至 `D:\Program Files (x86)\Tencent\QQMusic`（32 位 + CEF）；frida spawn 成功，抓到一个 HTTPS 连接 `218.60.46.198:443`，但 libcurl/WinHTTP/cronet 与 SNI 均无域名命中 → API 疑走自研栈或 QUIC |

### 2.5 依赖关系

```
T-001..T-008 (M0, DONE)
        │
        ├─► T-009 应用壳 ──► T-010 实体模型 ──► T-011 Provider 抽象
        │                                        ├─► T-012 QQ
        │                                        ├─► T-013 网易云
        │                                        └─► T-014 落雪脚本（需 T-021 沙箱策略）
        ├─► T-015 播放内核（依赖 T-010）
        └─► T-016 本地库（依赖 T-010）

T-011 + T-012 + T-013 + T-015 ──► T-017 歌单 ──► T-018 音质 ──► T-020 下载
T-009 ──► T-022 诊断页 ──► T-025 发布

T-027/T-028 (工具就绪) ──► T-029 (实证) ──► T-030/T-031/T-032/T-035 (取证)
        └─► T-033/T-034 ──► T-036 双端一致性 ──► T-010 实体模型定稿
取证结论 (FIND) ──► T-011 Provider 抽象 ──► T-012/013/014 各音源实现
```

---

## 2.11 当前进度快照

> **固定格式，每次交付更新。** 位于 §2 之后、§3 之前，方便任何人一眼看清当前在哪。
> 最后一次更新：2026-11-12（T-192 交付后）。

| 里程碑 | 状态 | 依据 | 剩余 |
| --- | --- | --- | --- |
| M0 工程地基 | **DONE** | T-001…T-008；§6 结构自检 13/13 | — |
| M0.5 逆向取证基线 | **DONE** | T-027…T-068；`reverse/50-findings` | — |
| M1 骨架（8 条 DoD） | **DONE** | §12.10 验收映射 + §12.12~§12.32；`tests/_reports/` | — |
| M2 可用 | **DONE** | §12.33~§12.43（T-174~T-179 收口） | — |
| **M2.5 形态还原** | **DOING** | T-186~T-192（基础包）＋ EXP-0013 | **QQ 音乐 / 网易云 / 酷狗 三个包** |
| M3 打磨 | TODO | T-023…T-026 | 全部 |
| M4 发布 | TODO | — | 全部 |

### 2.11.1 子应用包还原度（**先被看到的位置**）

> 四档口径固定，可机械检索：`源码级` / `近似` / `demo` / `未开始`。
> 判定依据见 `docs/PIXEL-FIDELITY-PROTOCOL.md`；每包的逐项声明见包内 `NOTICE.md`。

| 包 | 还原度 | 包目录 | 依据 / 说明 |
| --- | --- | --- | --- |
| 落雪兜底（基础模式） | **源码级** | `main/pkgs/basic` | 尺寸/色值/图标均可指回上游源码行；量化断言 38 项全绿；浅深双主题 |
| 某子应用形态（极简） | **demo** | `main/pkgs/minimal` | 只有骨架与交互演示，未做还原（`NOTICE.md` 逐维度标「近似/缺失」） |
| 酷狗概念版 | **部分源码级** | `main/pkgs/kugou` | 逐维度见包内 `NOTICE.md`：导航 4 项 / 容器结构 / 尺寸（`a9o.xml` 105.0dp、padding 11.0dp）/ 色板 / 图标 **源码级**；导航项字号 **近似**（a9o.xml 未给文字样式）。整体未达「源码级」门槛：只覆盖导航与列表，缺二级页面 |
| QQ 音乐 | **部分源码级** | `main/pkgs/qqmusic` | 逐维度见包内 `NOTICE.md`：主壳节点结构 / 底部 5 tab 顺序 / 首页 tab 外壳（`zc.xml` 5 层）/ 子页容器 / `zt.xml` 骨架 / 底部三层高度（68/46/14/58dp）均 **源码级**（依据 `FIND-7102`）。对齐 `SPEC-QQMUSIC.md`。整体未达门槛：首页子页内容未做 |
| 网易云音乐 | **未开始** | — | 未开始 |

**M2.5 进度：源码级 1 / 4，部分源码级 2 / 4。**

> **更正说明（2026-11-14）**：本表此前把酷狗与 QQ 音乐笼统写成「未开始、包目录—」，与事实不符（D-13）。
> 两包的 `NOTICE.md` 均逐维度标了档位，且所引证据（`a9o.xml`、`FIND-7102`）实测存在。
> 现在按各包 NOTICE 的**实际声明**填写，并明确「部分源码级」不等于「源码级」——
> 前者是「若干维度可指回源码行」，后者要求**整包**可验收（含二级页面与交互）。

### 2.11.2 量化现状（可复核）

| 项 | 值 | 核对方式 |
| --- | --- | --- |
| VERSION | `0.0.3` | `Get-Content VERSION` |
| 用例总数 | **1947**（1946 PASS / 1 SKIP / 0 FAIL） | `run-tests.ps1 -Suite all` |
| 门禁 | **PASS 放行** | `test-gate.ps1` |
| 分层约束 | error 0 / warn 2（环 0） | `[layers]` |
| 文档门禁 | **PASS**（error 0 / warn 1） | `check-docs.ps1` |
| 视觉门禁 | **37/37** | `[visual-gate]` |
| 结构自检 | **13/13** | `verify-structure.ps1` |
| `main/pkgs/` | `basic`、`minimal`、`kugou`、`qqmusic`（4 个） | `ls main/pkgs` |
| `main/core-ts/src` | 32 个 `.mjs` 模块 | `ls main/core-ts/src/*.mjs` |
| `docs/` | PRD / TRD / ARD / PIXEL-FIDELITY-PROTOCOL / SPEC-QQMUSIC / QUALITY-REPORT / DECISION-QUEUE | `ls docs/*.md` |
| `memory/` | EXP **20** / ERR **13** / DEC **13** | `ls memory -Recurse` |

**已知唯一 warn**：`pkg-theme-single`（`minimal` 只有一套暗色主题、不响应 `?theme=`）。
这是**进度指示器**，不是噪音——等该包按上游 `values-night` 做双主题时自然消失。**不压制。**

### 2.11.3 当前唯一阻塞项

**M2.5 的其余三个包未开始。** 具体到 QQ 音乐：
- ✅ 可行性已验证（`docs/SPEC-QQMUSIC.md`：dimen 解析率 100%、27 条皮肤色值已取得）；
- ⬜ 首页 layout 尚未定位（5369 个混淆文件名，需按内容特征反查）；
- ⬜ 页面实现未开始。

---

## 3. 里程碑进度

> **本节是「当前进度」的唯一权威视图。** 每次交付必须更新。
> §2.2/§2.3 的历史 WBS 已标 `SUPERSEDED`，不代表状态。

| 里程碑 | 内容 | 状态 | 出口条件 | 当前完成度 |
| --- | --- | --- | --- | --- |
| M0 基线 | 分区、五项文档、开源区、门禁 | **DONE** | 结构自检全绿 + 五项文档齐备 | 100%（T-001…T-008） |
| M0.5 逆向取证 | `reverse/` 8 子区 + 三件套 + 五样本 | **DONE** | 各子区 FIND 产出 | 100%（T-027…T-068） |
| M1 骨架 | 壳、Provider、本地库、播放闭环 | **DONE** | 8 条 DoD 全绿 | 100%（§12.10 验收映射 / §12.12~§12.32 交付） |
| M2 可用 | 歌单、歌词、下载、设置、降级 | **DONE** | P0 全绿 + NFR-01/02 达标 | 100%（§12.33~§12.43） |
| **M2.5 形态还原** | **三子应用模式 + 基础兜底，源码级像素还原** | **DOING** | 见下方「出口条件」 | **1/4**（仅基础包完成） |
| M3 打磨 | 桌面歌词、快捷键、主题、诊断 | TODO | P1 主路径通过 | 0%（T-023…T-026） |
| M4 发布 | 三平台构建与更新通道 | TODO | 发布检查单全绿 | 0% |

### 3.1 M2.5 出口条件（写死，不放宽）

四个包**各自**满足全部三条，才算 M2.5 完成：

1. `main/pkgs/<mode>/` 存在且是**源码级还原**（不是近似）：每个尺寸/色值可指回上游 `dimens.xml`/`config_rule.txt` 的具体行；
2. 通过**量化视觉门禁**：DOM ±1px + 计算色值精确匹配 + 图标 id 断言 + 结构顺序断言；
3. **人眼确认**：浅/深两套截图，能认出「这就是那个平台」。

| 包 | 还原度 | 状态 | 证据 | 缺口 |
| --- | --- | --- | --- | --- |
| 落雪兜底（基础模式） | **源码级** | **DONE** | `tests/50-e2e/basic-package.e2e.test.mjs` / `basic-interaction.e2e.test.mjs` / `basic-pkgpack.test.mjs`；探针 `probes/basic-shell.mjs`（38 项量化断言全绿） | — |
| 某子应用形态（极简） | **demo** | TODO | `main/pkgs/minimal`：骨架与交互演示；`NOTICE.md` 逐维度标「近似/缺失」 | 需按上游做源码级还原 |
| QQ 音乐 | **未开始** | **DOING**（侦察） | `docs/SPEC-QQMUSIC.md`：可行性已验证（dimen 解析率 100%、27 条皮肤色值已取得） | **首页 layout 定位中（re-zone）**；定位完成前不开写 |
| 网易云音乐 | **未开始** | TODO | — | 未开始 |

**口径**：还原度四档固定 —— `源码级` / `近似` / `demo` / `未开始`。
**只有「源码级」计入 M2.5 完成**；「demo」即使能显示也不算还原（见 `NOTICE.md` 与 `PIXEL-FIDELITY-PROTOCOL.md`）。

### 3.2 为什么单列 M2.5 而不是并入 M3

PRD §11.2 把「**用户感受：这就是那个平台**」写在核心定位里——形态还原是**功能承诺**，不是打磨。
M1/M2 完成的是「能用」，M2.5 完成的是「像」。二者都是对外承诺，粒度不同故独立成段，但同属 M2 语义。

## 4. 当前迭代（Sprint 0：地基）

- **目标**：把「规矩」变成「可执行的脚本」，让后续所有任务都在门禁下推进。
- **范围**：T-001 … T-008。
- **完成定义**：
  1. 七个分区存在且命名全英文；
  2. 五项文档齐备且互相可回溯；
  3. `opensource/` 两个仓库克隆完成且**物理只读**（写/删被拒、读与 git 正常）；
  4. 测试能跑、门禁能挡；
  5. 备份能出快照且强制脱敏；
  6. 记忆取区有可检索的首批记录。
- **状态**：**Sprint 0 完成**（2026-11-09）。六条完成定义全部达成，验收证据见 §6。
- **下一迭代**：Sprint 1 = M1 骨架（T-009 → T-011 为关键路径）。

---

## 5. 进度日志（只追加，不改写）

| 日期 | 任务 | 事件 | 证据 |
| --- | --- | --- | --- |
| 2026-11-09 | T-001 | 建立 33 个目录（7 分区 + 9 测试子区 + 记忆/备份/文档子区），全英文命名 | `Get-ChildItem` 目录树 |
| 2026-11-09 | T-006 | 克隆 `lx-music-desktop`（master @323e4ba, v2.12.6）与 `lx-music-mobile`（master @0669d1b, v1.9.2），`--depth 1` | `opensource/repos.lock.json` |
| 2026-11-09 | T-007 | 首次只读保护失败：`icacls /deny (W,D)` 自动附加 SYNCHRONIZE → 只读区不可读，`git status` 误报 812 个文件被删 | 见 `memory/20-errors/ERR-0001` |
| 2026-11-09 | T-007 | 改为 .NET 显式 mask（Write+Delete+DeleteSubdirectoriesAndFiles）并排除 `.git` → 写/删被拒、读与 git 正常、工作树 clean | `protect-opensource.ps1 -Mode check`：2/2 PASS |
| 2026-11-09 | T-002/3/4/5/8 | 五项文档与测试区体系落地（TRD 技术栈取自开源区实测：Electron 42 / Vue 3.3 / RN） | `docs/`、`tests/` |
| 2026-11-09 | T-007 | 记忆取区首批记录：2 EXP / 4 ERR / 3 SOL / 3 DEC / 1 TASK | `memory/00-index/INDEX.md` |
| 2026-11-09 | T-007 | 快照脚本两处绝对路径 bug（脱敏扫描归零、泄漏全误报）修复；首次快照 `snap-20261109-202526` 产出 37 文件 / 124.3 KB | `backup/versions/snapshots/snap-20261109-202526.md` |
| 2026-11-09 | T-007 | 脱敏阳性对照通过：植入 `ghp_***` → `sanitize.ps1 -CheckOnly` 退出码 1，命中 SEC-001 HIGH | 见 §6.3 |
| 2026-11-09 | T-007 | 提交钩子三例拦截通过：私密区路径、密钥内容均被 `pre-commit` 阻断 | 见 §6.4 |
| 2026-11-09 | T-005 | Lead 抽查 TRD 证据真伪，逐条比对源码：electron 42.11.6 / vue ~3.3.13 / ts 5.9.3 / better-sqlite3 ^13.0.3 / license Apache-2.0 / engines node>=22 **全部一致** | `opensource/lx-music-desktop/package.json` |
| 2026-11-09 | T-005 | 抽查 `tables.ts`：9 张表 + 3 个索引 + `DB_VERSION='2'` 与 TRD 附录 A-05 一致（`CREATE TABLE` 出现 17 次是文件头注释里的 schema 快照，重复计数，非重复建表） | `src/main/worker/dbService/tables.ts` |
| 2026-11-09 | T-005 | 抽查 mobile：1.9.2 / react-native 0.73.11 / react 18.2.0 与附录 A-23 一致；userApi 沙箱 `contextIsolation:true, nodeIntegration:false` 与 A-09 一致 | `opensource/lx-music-mobile/package.json` |
| 2026-11-09 | T-005 | 发现 TRD §15 测试口径与实际运行器不符（文档写 vitest，实际 node --test），要求改为「M0 现状 / M1 目标态」两段式；决策记入 `memory/40-decisions/DEC-0004` | TRD §15 已修订 |
| 2026-11-09 | T-005 | TRD 升 v1.0.1：口径改为两阶段；附录 A 说明改为「ACL 误伤已修复」的事实版；新增证据 A-27~A-32，附录 B 6 项待核全部给出结论；顺带纠正参考实现 DB 自检描述 | `docs/TRD.md` 变更记录 |
| 2026-11-09 | T-008 | 测试区交付终态：9 子区 + 5 份可执行用例（61 例）+ `tests/_cases/` 模板与 5 份用例文档 + 报告归档 | `tests/_reports/20261109-2036-all/report.json` |
| 2026-11-09 | T-007 | 全量门禁复跑：`verify-structure` 10/10 PASS、`sanitize` 87 文件 0 命中、`run-tests` exit 0、`test-gate` exit 0、只读保护 2/2 PASS | 见 §6 |
| 2026-11-09 | T-007 | 第二次脱敏快照 `snap-20261109-203634`（46 文件 / 267 KB），本地 bare 仓库已有 2 个 tag 可回溯 | `backup/versions/snapshots/` |
| 2026-11-09 | T-027 | 新建逆向区 `reverse/`（00-toolbox / 10-windows / 20-android / 30-core / 40-network / 50-findings / 60-scripts / 90-quarantine）；工具台账声明 EXTERNAL-ONLY，工具根固定 `E:\vibe coding\Ghidra\tools` | `reverse/README.md`、`tools.lock.json` |
| 2026-11-09 | T-027 | 结构门禁新增两项：`reverse-tool-registry`（台账必须 EXTERNAL-ONLY 且≥5 项）与 `no-tool-copy`（仓库内出现 exe/dll/jar/so/apk/zip 即 FAIL）→ 12 项全绿 | `verify-structure.ps1` |
| 2026-11-09 | T-028 | 工具实测：jadx 1.5.6、apktool 3.0.3（launcher 内嵌 JDK21）、frida CLI 17.17.0 + frida-server arm64、rea 6.4.0（170 MCP 工具）、Ghidra 12.1.3 + JDK 21.0.10、WSL Ubuntu-24.04 | `re-doctor.ps1` exit 0 |
| 2026-11-09 | T-028 | 踩坑并修复：①`$cmdArgs` 未声明类型 → `@` 展开对字符串按字符拆分，rea 收到 `- - v e r s i o n`；改为 `[string[]]` 后 exit 0（ERR-0005）②`pwsh -File` 会把 `--flag` 拆坏 → 增加固定动作 `rea-version/rea-doctor` + 显式守卫（ERR-0006） | `memory/20-errors/ERR-0005`, `ERR-0006` |
| 2026-11-09 | T-029 | Ghidra headless 端到端跑通：分析只读区真实 PE `better_sqlite3_win32-x64.node`，`Analysis succeeded` / 111 s / exit 0；工程库落在 `90-quarantine/ghidra`（不入库） | 任务输出 + `reverse/90-quarantine/ghidra` |
| 2026-11-09 | T-030…T-035 | 逆向区交付 12 张任务卡 + 5 份子区 README + 4 份模板 + FIND 规范 + 薄脚本规范（共 22 文件 / 2244 行），全部为「证据基线 + 可执行步骤」，无伪造取证结果 | `reverse/*/cards/` |
| 2026-11-09 | T-036 | 预登记不对称事实：`preload.js:29-45` 的 `supportQualitys` 无 `xm` 键，而 `supportActions` 有 `xm:['musicUrl']` → 结论未出前 `main/` 不得假设 xm 有音质档位 | `reverse/50-findings/README.md` §8 |
| 2026-11-09 | T-027 | 复用 `%USERPROFILE%` 取代硬编码用户名：21 个逆向区文件重写，脱敏检查恢复 0 命中 | `sanitize.ps1 -CheckOnly` |
| 2026-11-09 | T-038 | 两端源码导入主代码区：`vendor-import.ps1`（robocopy 排除 .git/node_modules/dist 等 + 6 个编译产物）→ `main/src/vendor/{lx-music-desktop,lx-music-mobile}`，每仓生成 PROVENANCE.md，根级 PROVENANCE.json | 812 + 749 文件 / 21.95 MB |
| 2026-11-09 | T-038 | 结构门禁新增 `vendor-provenance`（分叉必须有 commit + 许可 + 总台账）→ 13/13 PASS | `verify-structure.ps1` |
| 2026-11-09 | T-038 | 脱敏范围纠偏：冻结区 16 条 HIGH 全为上游自带常量/测试密钥，改写会破坏 PROVENANCE → 加 `vendor` 到 excludeDirs，同时保留 `-Path main/src/vendor` 显式审计（项目级 135 文件 0 命中；显式扫描仍报 16 条） | `memory/40-decisions/DEC-0008` |
| 2026-11-09 | T-042…T-046 | 五个真实样本入库隔离区并登记 SHA256（3 APK + 2 EXE，共 ~690 MB），一样本一子区（71–75），4 名队员 + Lead 并行开工 | `reverse/90-quarantine/samples/SAMPLES.json` |
| 2026-11-09 | T-045/T-046 | 安装 7-Zip 26.06（外部工具，登记进 TOOLS.md/lock/doctor）；两个安装包解包成功：网易云 224 文件/466 MB、QQ音乐 314 文件/341.9 MB | `re-doctor.ps1` 新增 7zip OK |
| 2026-11-09 | T-045 | 关键发现：`package/orpheus.ntpk` 是 ZIP（Offset=100）→ 解出 1345 文件/67.8 MB，其中 **247 个 JS、127 CSS、5 HTML**，无 sourcemap；这是网易云 PC 可拿到的"源码"上限 | `FIND-SAMPLES` |
| 2026-11-09 | T-042 | QQ音乐 APK 完成：jadx 按 dex 拆分（27 份串行）672.6s，限堆 `-Xmx5g`；未加壳；`apktool/unknown/src` 意外带 JCE 协议 Java 源码 | `FIND-7101` |
| 2026-11-09 | T-043 | 网易云 APK 完成（核心产物齐全）；`android-netease` 子代理在最后回报阶段异常终止，`cards/RV-72-0001.md` 缺失 → 由 Lead 依据 README/FIND-7201/evidence 补齐 | `FIND-7201` |
| 2026-11-09 | T-044 | 酷狗概念版完成：apktool 28.5 s / jadx 二跑 160 s（首跑因默认 70% 堆预留 OOM，改 `-Xmx5g -XX:+UseSerialGC` 后成功）；21,288 .java；未加壳；动态阶段 BLOCKED（无 adb 设备、无 frida 模块） | `FIND-7301` |
| 2026-11-09 | T-045 | 网易云 PC 完成：形态判定为 CEF（无 asar/无 .node）；NTPK 容器逆向成功；weapi/eapi 密钥表复原（AES-128-CBC + RSA_NO_PADDING，roundTrip 自测通过）；明文端点 565 条 | `FIND-7401` |
| 2026-11-09 | T-047 | 动态环境打通：AVD `anban_emu`（android-34/x86_64）→ `-writable-system` + `disable-verity` + `remount` 成功；mitm CA 装入系统证书目录（`c8750f0d.0`）；全局代理 10.0.2.2:8080 生效（GMS 流量可抓） | `FIND-DYN-01` |
| 2026-11-09 | T-047 | Windows 侧：网易云 PC 静默安装到隔离目录并成功启动；`--remote-debugging-port=9222` → CDP 可用（Chrome/91），reload 抓到 94 条 flow；frida 附加主进程成功，模块含 WINHTTP/libcurl/cronet | `netease-cdp.json` |
| 2026-11-09 | T-048 | 安卓动态受阻（三堵墙）：酷狗 `INSTALL_FAILED_NO_MATCHING_ABIS`；网易云 `UnsatisfiedLinkError: MyJni.load`（易盾壳在 ndk_translation 下失败） | `ERR-0008` |
| 2026-11-09 | T-049 | 关键判定：网易云 PC 的 API **不走页面网络层**（搜索驱动后 CDP 0 条 API flow），桥对象 `legacyNativeCmder` 补丁后仍 0 捕获 → 需 hook 原生栈 | `FIND-DYN-01` §3 |
| 2026-11-09 | T-049 | 第二轮：frida spawn/attach + ModuleObserver 解决"模块后加载"→ libcurl 钩子生效，抓到真实 URL（httpdns.n.netease.com、netapm.music.163.com、p3/p4.music.126.net）；修正 UTF-16→UTF-8 解码乱码 | `FIND-DYN-02` |
| 2026-11-09 | T-049 | 判定：WinHTTP 与 cronet 钩子均 0 命中，eapi 既不在页面层也不在这两条公开入口 → 需从 `cloudmusic.dll` 定位私有 HTTP 客户端 | `FIND-DYN-02` §1.3 |
| 2026-11-09 | T-050 | QQ音乐 PC 静默安装失败（exit 0 但 0 文件），用户改为真实安装；frida spawn 成功，抓到 `218.60.46.198:443` 连接，三栈钩子与 SNI 均无命中 | `FIND-DYN-03` §1 |
| 2026-11-11 | T-065 | P1 等效件落地：`restore/_shared/equiv/quickjs-host.mjs`（按 71 的 QuickJSNativeImpl 26 条签名实现，用 node:vm 替代 libquickjs；17 条依赖内部对象的能力显式抛错）+ `ffmpeg-decoder.mjs`（WAV/PCM 解析，非 PCM 指向 FFmpeg）；5 用例，全量 **117 PASS** | `restore/_shared/equiv/` |
| 2026-11-11 | T-066 | 取址闭环准备：`reverse/60-scripts/verify-capture.mjs`（吃一份脱敏真实样本，校验 netease params/encSecKey、kugou 签名复算、qq module/method/filename/purl），待样本即可一键判定 | `verify-capture.mjs` |
| 2026-11-11 | T-064 | **五路源码还原全部完成**：71（463 native）、72（2,257 native / 115 类）、73（969 native / 签名链）、74（247 JS 美化 24 MB）、75（PE 210 / 1,415 URL / 195 服务名）；合计 **201,532 文件**经 junction 复用；结构门禁 13/13、测试 112 PASS | `restore/RESTORE-REPORT.md` |
| 2026-11-11 | T-067 | 补 72 的 7%：全量跑在 75% 处 **OOM**（ERR-0011）→ 改用 **per-dex**（20 个 dex 串行，-Xmx3g），5 分钟完成，**70,026 java / 498.6 MB**（较旧树 +6.4%）；restore/72 的 junction 已切到 `src-java-perdex`；结构门禁 13/13、测试 121 PASS | `ERR-0011` |
| 2026-11-11 | T-063 | 五路并行首批结果回流：71（463 条 native / 38 类 / 8 业务域）、73（969 条 native / 21 子系统）完成；**依 73 源码复核修正酷狗签名**（单侧拼接 → 双侧包裹 md5(secret+canonical+secret)，补无等号变体），记 ERR-0010；71 的 junction 由 src-java-2 改用 src-java（同名重复 2,548 vs 20,287） | ERR-0010 |
| 2026-11-11 | T-062 | 新增 `reverse/PRESERVE.md` 资产保全清单：明确"逆向只是暂停"，样本/反编译树/证据/FIND/脚本**永久保留**；只允许清理三类可重建中间产物且需 ARD 登记；确认当前基线 5.35 GB / 5 样本 / 23 FIND / 27 脚本未受影响 | `reverse/PRESERVE.md` |
| 2026-11-11 | T-061 | 新建**源码还原区** `restore/`（CLAUDE v1.3.0 分区契约）：5 目标 + `_shared`，`src/` 全部用 NTFS **junction** 指向 quarantine（227,259 文件 / 1.8 GB，**零重复占盘**）；`restore-build.ps1` 幂等重建 + 每目标 `SOURCE.md`（三档标注）；新增 JCE 等效编解码 `jce-codec.mjs` 与 3 用例；全量 **112 PASS** | `restore/README.md` |
| 2026-11-11 | T-060 | **三平台真机探测**（真实 HTTP 响应）：① QQ vkey **传输层跑通**（code:0），并从缓存命中差异反推出 **filename = songmid + "C400"**；匿名 purl 为空（需登录）② 酷狗返回 **error_code 20006 / err signature**（端点参数正确、仅缺 secret）③ 网易云 weapi 200 空体、明文 `/api/search/get` 可用（对照组）；新增 3 用例，全量 **109 PASS** | `FIND-PROBE-01` |
| 2026-11-11 | T-059 | **QQ取址协议静态复原完成**：`music.vkey.GetEVkey` + `UrlGetVkey`（正式）/`GetTempUrl`（临时），请求 `ValidateReq`（20+ 字段）、响应 `MidUrlInfo`（mid/ekey/flowurl）；新增 `provider/qq`（`buildVkeyRequest`）与 5 用例；全量 **106 PASS** | `FIND-PROTO-QQ-03` |
| 2026-11-10 | T-058 | 两条静态线补完：① QQ CGI 体系（`u.y.qq.com/cgi-bin/musicu.fcg`、ModuleRequestArgs/ModuleResp、**726 个 music.* 模块**、7 组 module→method）② 酷狗取址响应字段（hash/bitrate/extname/filesize 等 9 个，来源 `musicfees/c/a/h.java`）；新增 3 用例，全量 **101 PASS** | `FIND-PROTO-QQ-02` / `FIND-CONTRACT-KUGOU-02` |
| 2026-11-10 | T-057 | 酷狗接口契约基线：21,301 个 Java 文件中挖出 **574 条真实 URL**，锁定搜索/取址/版权/歌词 6 个端点与参数分组；新增 `kugou-contract.json` + `provider/kugou`（search/lyric 开、url/download 关）+ 4 用例；全量 **98 用例 PASS** | `FIND-CONTRACT-KUGOU-01` |
| 2026-11-10 | T-056 | 酷狗安卓端**动态走通到底**：隐私协议→引导×2→登录页→首页全部到达；证实"0 流量"根因是**等用户同意**而非崩溃；并证实**系统代理会让它断网**（清除代理立即恢复）→ 代理+系统 CA 路线判死；抓到连接画像（自有 TCP **8002** + 明文 80 + HTTPS 443） | `FIND-DYN-07` |
| 2026-11-10 | T-055 | 安卓动态突破 ABI 墙：新建 `x86_emu`（android-30 / x86 32 位），酷狗以 `--abi armeabi` 安装并**正常运行**（ARM 转译有效）；用 bind mount 免重启装入系统 CA（139 条含我方证书）；但酷狗流量 0 条（停在 Splash，疑代理未生效/证书 pinning），见 FIND-DYN-06；新增 ERR-0009（remount+reboot 致 adbd 永久 offline） | `FIND-DYN-06` |
| 2026-11-10 | T-054 | **纠错 + 契约修正**：核对 dex 字符串后确认 QQ音乐取址走 **CGI（`/cgi-bin/musicu.fcg`）**，随包 JCE 源码属于 QQ 登录 SDK 而非音乐协议；fixture 改为 CGI 口径（transport/endpoints/envelope，`verified:false` 由用例强制）；94 用例全绿 | `FIND-PROTO-QQ-01` §0/§5 |
| 2026-11-10 | T-053 | 三条静态链路齐活：① 酷狗签名 `kugouSign`（canonical+MD5，独立向量校验）② QQ音乐 TAF 信封常量 + 契约基线（编码器显式未实现）③ 网易云 weapi 已在 T-052 完成；全量 **93 用例 PASS**，门禁放行 | `FIND-SIGN-KUGOU-01` / `FIND-PROTO-QQ-01` |
| 2026-11-10 | T-052 | weapi 公钥完整复原：从 JS 的 58 项 emoji 字典按 52 个名字顺序拼出 **258 hex / 1024-bit 模数**（头部与证据逐字一致）；`keys.mjs` 落地、`encSecKey` 走真实模数、`buildSearchRequest` 端到端产出 params+encSecKey；全量 87 用例 PASS | `FIND-WEAPI-01` |
| 2026-11-10 | T-039 | Provider 能力按证据推进：搜索/歌词端点由 72 的 Android Java 取证并补入基线（83→85 条）；新增 `sign.mjs`（AES-128-CBC round-trip + 两段式 weapi 参数）与 `padSecret`（128 字节确定性填充）；RSA 段保持显式失败（`__needsRsa`/`buildEncSecKey` 抛错），全量 77 用例 PASS | `tests/_reports/` |
| 2026-11-09 | T-051 | 把逆向结论转成可执行契约：`tests/_fixtures/providers/netease-pc-contract.json`（83 条路径 + weapi/eapi 计数 + 加密常量）与 5 个契约用例；套件 20-api-contract 18/18 PASS，全量 66 PASS，门禁放行 | `tests/_reports/20260911-2348-20-api-contract/` |
| 2026-11-09 | T-049 | **假设被证伪**：`cloudmusic.dll` 36 MB 全量 ASCII 扫描 → `/eapi/` 0、`/api/song/enhance/player/url` 0、`weapi` 0；仅 `Aegis_Encrypt` 1、`orpheus` 2,143。Ghidra 扫描作业已终止（前提不成立） | `FIND-DYN-04` |
| 2026-11-09 | T-049 | 尝试从 `cloudmusic.dll` 导出打点 Aegis：ModuleObserver 后置枚举，`/Aegis|Encrypt|Sign|Net|Http/` **命中 0 导出** → 导出路不通，需 Ghidra 字符串 xref | `FIND-DYN-03` §2 |
| 2026-11-09 | — | 环境已还原：撤销系统代理、移除用户证书库 mitm CA、停止应用与模拟器（释放 ~4 GB） | — |
| 2026-11-09 | T-046 | QQ音乐 PC 静态测绘完成：184 DLL / 21 EXE，主逻辑 `QQMusic.dll` 13.62 MB；字符串提取 1472 URL / 137 主机 / 3089 路径；明文端点 2 个；源码不可恢复 | `FIND-7501` |
| 2026-11-09 | T-037 | PRD v1.1.0（双端定位 + FR-70…73 + NFR-10/11 + M0.5）、TRD v1.0.2（§19 逆向支撑全章 + TR-80…84 + Android 契约级构建 + R-11…R-13） | `docs/PRD.md` 270 行 / `docs/TRD.md` 1579 行 |

---

## 6. 质量门禁状态（实时快照）

| 门禁 | 命令 | 最近结果 |
| --- | --- | --- |
| 结构自检 | `verify-structure.ps1` | 见 §6.1 |
| 只读保护 | `protect-opensource.ps1 -Mode check` | 2/2 PASS（不可写 + 可读 + git clean） |
| 测试执行 | `run-tests.ps1 -Suite all` | 见 §6.2 |
| 合入门禁 | `test-gate.ps1` | 见 §6.2 |
| 脱敏检查 | `sanitize.ps1 -CheckOnly` | 见 §6.3 |
| 逆向工具体检 | `reverse/00-toolbox/re-doctor.ps1` | 16 项，0 critical FAIL（2026-11-09） |
| 工具未复制 | `verify-structure.ps1` → `no-tool-copy` | PASS |

### 6.1 结构自检

| 时间 | 结果 | 通过/总数 | 失败项 |
| --- | --- | --- | --- |
| 2026-11-09 20:26 | exit 1 | 9/10 | `doc:docs/TRD.md` missing（TRD 撰写中） |
| 2026-11-09 20:36 | **exit 0** | **10/10** | 无（TRD 补齐后全绿） |

### 6.2 测试与门禁

| 时间 | 报告 | PASS / FAIL / SKIP | 门禁退出码 |
| --- | --- | --- | --- |
| 2026-11-09 20:31 | `tests/_reports/20261109-2031-all/` | 用例 61 / 0 / 0；套件 PASS 5 / SKIP 4 | 0（放行） |
| 2026-11-09 20:36 | `tests/_reports/20261109-2036-all/`（交付终态） | 用例 61 / 0 / 0；套件 PASS 5 / SKIP 4 | 0（放行） |
| 2026-11-09 20:35 | 阴性对照：伪造 FAIL 报告（99991111-2359） | 1 个失败用例 | **1（阻断，列出 3 条原因）** |
| 2026-11-09 20:35 | 阴性对照：移走全部报告 | 无报告 | **1（阻断：未找到任何测试报告）** |

### 6.3 脱敏

| 时间 | 模式 | 扫描文件数 | HIGH 命中 | 退出码 |
| --- | --- | --- | --- | --- |
| 2026-11-09 20:25 | REWRITE（快照） | 28 | 0 | 0 |
| 2026-11-09 20:25 | CHECK-ONLY（复检） | 28 | 0 | 0 |
| 2026-11-09 20:27 | CHECK-ONLY（阳性对照，植入假密钥） | 1 | 1（SEC-001） | 1（按预期阻断） |

### 6.4 钩子拦截

| 用例 | 输入 | 期望 | 实测 |
| --- | --- | --- | --- |
| 私密区入库 | `backup/private/secrets/hooktest.txt` | 阻断 | 阻断，打印路径 |
| 密钥入库 | `main/src/probe-secret.ps1` 含 `ghp_***` | 阻断 | 阻断，打印命中行 |
| 开源区入库 | `opensource/...` | 阻断 | 由 `.gitignore` + 嵌套仓库语义双重拒绝，未进入暂存区 |

---

## 7. 阻塞与风险

| ID | 描述 | 影响 | 解除条件 | 负责人 | 状态 |
| --- | --- | --- | --- | --- | --- |
| B-001 | 第三方音乐平台接口无官方文档，字段与鉴权随时可变 | Provider 实现可能返工 | 以 `tests/40-unknown-behavior` 探测 + Provider 可插拔设计吸收变化 | 主代码 Agent | 长期存在（已缓解） |
| B-002 | 音源脚本来源不可控 | 本地数据风险 | 沙箱执行 + 权限白名单 + 导入前静态检查（T-014） | 主代码 Agent | 待 T-014 |
| B-003 | `opensource/` 只读保护需在更新前解除 | 更新流程多一步，易忘 | `bootstrap-opensource.ps1` 内部自动「解保护 → 更新 → 加保护」 | Lead | 已解决 |

---

## 8. 度量

| 指标 | 目标 | 当前 |
| --- | --- | --- |
| P0 用例通过率 | 100% | 基线阶段（无 P0 实现） |
| `main/` 关键模块单测覆盖 | ≥70% | 0%（尚未实现） |
| 门禁逃逸（未过测试进入 main/） | 0 | 0 |
| 日志记录完整率（任务都有证据） | 100% | 100%（T-001…T-008） |
| 敏感信息泄漏事件 | 0 | 0 |

---

## 9. 外部依赖与版本锁定

| 依赖 | 版本 | 锁定方式 |
| --- | --- | --- |
| lx-music-desktop | master @ `323e4ba`（v2.12.6） | `opensource/repos.lock.json` |
| lx-music-mobile | master @ `0669d1b`（v1.9.2） | 同上 |
| Node.js | v24.13.0 | 由 TRD 声明 engines（待定稿） |
| PowerShell | 7.x（`pwsh`） | 工具链脚本要求 |

---

## 变更记录

| 版本 | 日期 | 变更 | 作者 |
| --- | --- | --- | --- |
| v1.0.0 | 2026-11-09 | 建立任务板（T-001…T-026）、里程碑进度、门禁状态与风险登记 | Lead |
| v1.0.1 | 2026-11-09 | Sprint 0 收口：回填结构自检 10/10、测试 61 例全通过、门禁阴性对照、脱敏快照与钩子拦截证据；T-005/T-008 证据升级；补 TRD 抽查与口径纠偏记录 | Lead |
| v1.1.0 | 2026-11-09 | 新增 §2.6 M0.5 逆向取证基线（T-027…T-037）；项目定位改双端；结构门禁 10→12 项；记录 T-029 Ghidra 实证与两条 PowerShell 踩坑 | Lead |
| v1.6.0 | 2026-11-09 | 动态第三轮：QQ音乐真实安装后 frida spawn（抓到 218.60.46.198:443，无域名）；网易云 Aegis 导出探测为负 → 下一步 Ghidra 字符串 xref | Lead |
| v1.5.0 | 2026-11-09 | 动态第二轮：T-049 抓到真实 URL 并判定 eapi 走私有栈（DOING）；T-050 静默安装失败转 BLOCKED；新增 FIND-DYN-02 | Lead |
| v1.4.0 | 2026-11-09 | 新增 §2.9 动态分析（T-047…T-050）：环境打通、安卓三堵墙、网易云 PC API 走原生栈的判定；记录 jadx OOM 事故与处置 | Lead |
| v1.3.0 | 2026-11-09 | 新增 §2.8 样本级逆向（T-042…T-046）：五个样本、71–79 编号、隔离区与 SHA256 登记；T-044/T-045/T-046 完成，T-042/T-043 进行中 | Lead |
| v1.2.0 | 2026-11-09 | 新增 §2.7 主干代码导入（T-038…T-041）：两端源码冻结分叉 1561 文件、PROVENANCE 台账、脱敏范围纠偏（DEC-0008）；门禁 12→13 项 | Lead |

---

## 12. 洛林音乐任务板（2026-11-11 定稿，TRD §20 / PRD §11）

### 12.1 里程碑

| 里程碑 | 内容 | 判定 |
| --- | --- | --- |
| M1 | core 双实现骨架（contracts 单源）+ work/ref 模型 + 归一 + 网络出口 + 网易云源；Windows 壳 + 网易云子应用（提取重写） | 能搜、能播、能切源的第一条垂直切片；视觉基线 SSIM ≥ 0.92 |
| M2 | 包管理器（descriptor/catalog/签名/配额）+ 三态快照切换 + 酷狗概念版包（EchoMusic 分叉）+ 歌单导入（链接） | 能安装/卸载/切换；导入匹配率有数字 |
| M3 | Android 渲染器 + XML→描述转换器 + 酷狗概念版包（最轻，先验证方案③） | 切换 ≤300ms、内存回落、50 次切换无泄漏 |
| M4 | 网易云/QQ Android 包 + QQ PC 取证后补包 + 健康度面板 + QuickJS 选型落地 | 五前端齐 |

### 12.2 任务

| ID | 任务 | 状态 | 依赖 |
| --- | --- | --- | --- |
| T-070 | 建立 `main/contracts/`（schema/测试向量/SQL 迁移单源） | DONE | — | 实测：`main/contracts/` 13 文件（version.json / schema.json / settings-schema.json / tokens.json 等） |
| T-071 | core-ts 骨架：model / normalize / net / cache / error-code | DONE | T-070 | 实测：`main/core-ts/src/` 32 个 .mjs（含 health.mjs 290 行、settings.mjs 336 行） |
| T-072 | core-kotlin 骨架（同 T-071 口径，跑同一批用例） | DONE | T-070 | 实测：`main/core-kotlin/` 20 个 .kt；Kotlin 单测 220 例 PASS |
| T-073 | 网易云 Provider 升级为可执行（契约+签名落地） | TODO | T-071 |
| T-074 | Windows 壳：常驻外壳（播放条/窗口）+ 子应用挂载/卸载 + 快照切换 | DONE | T-071 | 实测：`main/shell-win/` 48 文件；visual-gate 37/37 SSIM=1.0000 |
| T-075 | 包管理器：descriptor/catalog/签名校验/配额/命名空间 | DONE | T-074 | 实测：`packages.mjs` + `catalog.mjs`；4 个包 descriptor.json 齐备 |
| T-076 | catalog 生成脚本 + 双密钥签名流程（CI + 离线） | TODO | T-075 |
| T-077 | 网易云子应用（阶段1：CSS/结构提取重写） | TODO | T-074 |
| T-078 | 酷狗概念版子应用（EchoMusic 分叉裁剪，接入 core） | DONE | T-075 | 实测：`main/pkgs/kugou/` 7 文件，descriptor `platforms: [windows, android]`，真机 WebView 渲染通过 |
| T-079 | 歌单导入：链接解析 → 详情 → 归一匹配 → 迁移视图 | TODO | T-071 |
| T-080 | Android 壳 + 声明式渲染器 + 预置组件库 | DONE | T-072 | 实测：`main/shell-android/` 53 文件；渲染走 WebView（EXP-0035），原生 View 渲染器保留给 JVM 单测；Android 单测 56 例 PASS |
| T-081 | XML→描述转换器（xml2desc） | DONE | T-080 | 实测：`tools/xml2desc/` 3 文件 |
| T-082 | 酷狗概念版 Android 包（XML+资源+描述） | DONE | T-081 | 实测：`main/pkgs/kugou/desc.json` 67 节点，2×2 导航对齐 `a9o.xml`（110dp/padding 11dp），真机渲染通过 |
| T-083 | QuickJS 三路 spike（阈值见 TRD §20.16） | TODO | T-072 |
| T-084 | lx.* v2 conformance 用例集（以 vendor 源码为规范） | TODO | T-071 |
| T-085 | 视觉基线/性能基线/包管理测试接入门禁 | DONE | T-074 | 实测：`tests/_baselines/` 43 文件；visual-gate 37/37 PASS。**注：Android 尚无视觉基线**（见 D-07 遗留） |
| T-086 | v1 脚本生态占比调查 | TODO | — |
| T-087 | QQ PC UI 载体取证（`Resource.rdb` / `qb.pak`） | TODO | — |

### 12.3 关键决策速查（详见 memory/50-tasks/TASK-0006）

| # | 决策 |
| --- | --- |
| 1 | 形态 = 互斥子应用（cordis 式），非聚合、非换肤 |
| 2 | core：TS(Windows) + Kotlin(Android) 双实现，`contracts/` 单源 |
| 3 | 壳：Windows Electron/CEF；Android 原生 Kotlin+XML |
| 4 | 播放器/曲库/设置/网络/账号归 core；子应用只是视图与交互 |
| 5 | 默认模式 = 酷狗概念版（双端）；内置落雪兜底 + 酷狗；QQ 不内置 |
| 6 | Windows 酷狗概念版以 `opensource/EchoMusic`（GPL-3）为基 |
| 7 | Android 包 = 资源 + 声明式描述（方案③），失败退回全内置 |
| 8 | 包格式两套、catalog 签名、双密钥（离线根 + CI 发布） |
| 9 | 数据两层 work/ref + 跨平台映射缓存；归一宁分不合 |
| 10 | 跨平台歌单迁移（导入/迁移视图/中立导出）为核心卖点 |
| 11 | 错误语义分层：core 出 code，子应用出文案 |
| 12 | lx.* v2 全量兼容；v1 待调查 |


### 12.4 本轮新增任务（2026-11-11 第二轮定稿）

| ID | 任务 | 状态 | 依赖 |
| --- | --- | --- | --- |
| T-088 | **音源健康与候选池服务**（去重/排序/500ms 探活/failover 状态机） | TODO | T-071 |
| T-089 | 候选池无缝衔接（M2 双解码预热，断音 <300ms） | TODO | T-088 |
| T-090 | 内置 4 个音源包（落雪示例 + 网易云/QQ/酷狗单源），带 NOTICE 与成功率展示 | TODO | T-075 |
| T-091 | 网络出口**域名白名单**（阻断复用资产的埋点） | TODO | T-071 |
| T-092 | 子应用**中性命名与图标**方案（内部 id 保留） | TODO | — |
| T-093 | 落雪安全模式（复用 vendor UI，仅失败自动进入） | TODO | T-074 |
| T-094 | schema 版本保护：过高 → 只读安全模式 | TODO | T-071 |

### 12.5 文档同步记录（2026-11-11）

| 文档 | 版本 | 变更 |
| --- | --- | --- |
| CLAUDE.md | v1.4.1 | 形态口径三条补充（歌曲不分平台 / 兜底=安全模式 / 命名中性） |
| AGENT.md | v1.2.1 | §5.4 五条硬规则（快捷键归 core、UI 禁平台标识、NOTICE、出口白名单、候选池变更同步） |
| PRD.md | v1.2.1 | §11.9–§11.10 修订（8 条覆盖性修订 + 不做清单补充） |
| TRD.md | v1.1.1 | §20.20 候选池/无缝衔接、§20.21 七条约束、§20.22 待定更新 |
| ARD.md | — | §12.4 新增 7 个任务、§12.5 同步记录 |


### 12.6 第三轮新增任务（2026-11-11）

| ID | 任务 | 状态 | 依赖 |
| --- | --- | --- | --- |
| T-095 | 内置 4 个音源包 + 启动自检 + 音源健康面板 | TODO | T-090 |
| T-096 | 用户自配音源流程（文本/文件/URL 导入 + 试跑校验 + 冲突管理） | TODO | T-075 |
| T-097 | 搜索惰性可用性补正（前 10 条异步探活 + 下沉角标） | TODO | T-088 |
| T-098 | 候选池故障注入夹具（403/断流/全失败/取址过期/慢候选） | TODO | T-088 |
| T-099 | 诊断包导出（脱敏 + 候选池失败明细） | TODO | T-071 |
| T-100 | 落雪出处声明文案（首启/关于页/NOTICE/README） | TODO | — |

### 12.7 文档同步（第三轮）

| 文档 | 版本 | 变更 |
| --- | --- | --- |
| PRD.md | v1.2.2 | §11.11 音源层与声明（8 条） |
| TRD.md | v1.1.2 | §20.23 音源层实现细节（首播预算/惰性补正/脚本导入/冲突/自检/诊断包/故障注入） |
| ARD.md | — | §12.6 新增 T-095…T-100，§12.7 同步记录 |


### 12.8 第四轮新增任务（2026-11-11）

| ID | 任务 | 状态 | 依赖 |
| --- | --- | --- | --- |
| T-101 | 缓存服务（三层、2GB 限额、LFU+LRU、仅 Wi-Fi 预取） | TODO | T-071 |
| T-102 | 缓存管理界面（占用/清理/按模式关闭） | TODO | T-101 |
| T-103 | 推荐特征采集与本地事件库（播放/跳过/完播/时段） | TODO | T-071 |
| T-104 | 推荐打分与候选生成（含匿名相似/榜单信号 + ε-greedy + 不感兴趣） | TODO | T-103 |
| T-105 | 推荐离线评测脚本（留一法，命中率@10/跳过率/多样性） | TODO | T-104 |
| T-106 | 子应用中性命名与图标实施（极简/赤红/经典蓝/基础） | TODO | — |

### 12.9 文档同步（第四轮）

| 文档 | 版本 | 变更 |
| --- | --- | --- |
| PRD.md | v1.2.3 | §11.12 命名/本地优先/格式范围/缓存三层/猜你想听本地化 |
| TRD.md | v1.1.3 | §20.24 缓存键与淘汰、预取配额、推荐特征与打分、双端一致、评测指标、隐私 |
| TRD.md | v1.2.0 | §16.3 发布密钥与轮换流程（双密钥链/生成/装配/四步轮换/根密钥泄露处置/私钥纪律）；§20 子应用架构重建（依据 PRD §11 + ARD + 落地实现，逐节标注来源与置信度）；版本 0.0.3 适配 |
| ARD.md | — | §12.8 新增 T-101…T-106，§12.9 同步记录 |


### 12.10 M1 验收映射（Definition of Done → 任务）

> 来源：PRD §12（8 条）。M1 完成 = 8 条全过；每条必须有可复跑的证据（报告/日志/截图基线）。

| # | 验收项 | 对应任务 | 证据载体 |
| --- | --- | --- | --- |
| 1 | 能搜（≤800ms，≥10 条） | T-071、T-073、T-079 | `tests/_reports` 计时日志 |
| 2 | 能播（≤1.2s 出声） | T-073、T-088 | 计时日志 |
| 3 | 候选池切换 + 断点续播 | T-088、T-098 | 故障注入用例报告 |
| 4 | 缓存命中（断网重播 0 请求） | T-101 | 断网重播测试 |
| 5 | 歌单导入 + 可播放率 | T-079 | 真实链接导入报告 |
| 6 | 契约一致性全绿 | T-070、T-073 | `run-tests.ps1` 报告 |
| 7 | 视觉 SSIM ≥ 0.92 | T-077、T-085 | 截图基线 diff |
| 8 | 切换 ≤300ms + 内存回落 | T-074、T-085 | 性能用例报告 |

---

## 12.3 偏离修复（2026-11-14，审计后）

> 依据：`docs/audit/deviation-report.md`（15 条偏离）+ `docs/audit/lx-android-architecture.md`。
> 用户决策：目录契约保留 `pkgs`（不迁 packages）；Android 默认入口改为渲染包。

| # | 偏离 | 严重度 | 处置 | 证据 |
| --- | --- | --- | --- | --- |
| D-01 | `tools/` 未在分区契约登记 | S2 | CLAUDE.md 分区表补一行（构建工具区） | 结构门禁仍 13/13 |
| D-02 | 铁律 3 写 `main/packages/`，实际在 `main/pkgs/` | S1 | CLAUDE.md 补 `main/pkgs/` 为子应用包实际位置；铁律 3 路径改正 | 分区表 3 行新增 |
| D-03 | **门禁空转**：`pkgs` → `other` 不受约束 | S1 | `layers.mjs` 加 `main/pkgs/`、`main/src/`；`check-layers.ps1` 的 `-ScanRoots` 同步扩 | **扫描 81 → 102 文件**；error 0 |
| D-04 | 结构门禁不认识 `pkgs` | S2 | `verify-structure.ps1` 必须目录加 `main/pkgs`、`main/src/{provider,core}` | structure 13/13 PASS |
| D-05 | `main/src/{core,provider}` 在 TRD 零命中 | S2 | TRD 新增 §4.2.1「实际落地形态」对照表 | TRD §4.2.1 |
| D-06 | provider 注册表未按 §5.6 拆 4 文件 | S2 | §4.2.1 登记「维持合并」的决定与理由 | TRD §4.2.1 首行 |
| D-07 | `health.mjs` 290 行零引用 | S2 | ①状态名对齐 TRD（`unhealthy`→`unavailable`，`disabled` 补入）②`createProviderHealthMonitor()` 接线到注册表 | 实测 monitor 可创建，6 个方法 |
| D-08 | 播放求解缺 ④⑤（只做 3/5） | S2 | `core/playback.mjs` 补 `findCrossSource()`（相似度 ≥0.9 跨源换曲）、`SkipQueue`（上限 5）、`stripQuery()` | 新增 15 例测试全通过 |
| D-09 | `KugouService.kt` 在 UI 层直连取址 | S1 | 删除直连实现；`songUrl()` 改为返回「需音源脚本」；附 TRD §5.7 引用 | `getSongInfo.php` / `pay_type` 0 处 |
| D-10 | Android 默认入口是手写 MVP | S1 | 默认改为渲染 `pkgs/kugou`；MVP 降为 `--es luolin.screen mvp` | 真机日志 `包渲染成功：pkg=kugou` |
| D-10a | （修复中发现）原生 View 渲染文字重叠 | — | 改走 WebView（EXP-0035）：包本是 HTML+CSS，原生只覆盖 18% CSS | 真机 2×2 导航 + 列表正常 |
| D-11 | Android 外壳选型无 DEC | S2 | TRD 新增 §4.2.2「D-19 决策：原生 Kotlin」 | TRD §4.2.2 |
| D-12 | ARD §12.2 整表 18 条全标 TODO | S1 | 回填 10 条为 DONE（带产物证据） | T-070/071/072/074/075/078/080/081/082/085 |
| D-13 | §2.11.1 说 kugou/qqmusic「未开始」 | S1 | 按两包 NOTICE 逐维度声明改为「部分源码级」，并说明门槛差异 | 表下加更正说明 |
| D-14 | 包数写 2，实际 4 | S3 | 更新为 4 | — |
| D-15 | 用例数 1755（历史值） | S3 | 更新为 1945 | run-tests 实测 |

### 12.3.1 附带的防线加固

TRD 重建过程中再次发生截断（第三次，见 ERR-0014），因此加了一道机械防线：

| 项 | 行为 |
| --- | --- |
| `doc-edit.mjs` 自动快照 | 每次写入前复制到 `backup/versions/_work/snapshots/`，**与是否触发守卫无关** |
| 实测 | `[doc-edit] 快照 backup/versions/_work/snapshots/TRD-2026-11-14T12-15-42.md` |

### 12.3.2 修复后门禁全貌

| 门禁 | 结果 |
| --- | --- |
| JS 用例 | **1945**（1944 PASS / 0 FAIL / 1 SKIP） |
| Kotlin | PASS（220 例） |
| 分层约束 | error 0 / warn 2（**扫描 102 文件**，此前 81） |
| 文档一致性 | PASS（error 0 / warn 4） |
| DoD 机械项 | PASSED（7/7） |
| 结构自检 | 13/13 PASS |
| 视觉门禁 | 37/37 PASS |
| test-gate | **放行** |

---

## 12.4 落雪音源 100% 复原（2026-11-14 立项）

> 用户决策：**只做落雪音源的全复原，暂时不做音源管理（健康度/候选池）；百分百复原，不适配、不重写、不近似。**
> 硬约束已写入 `CLAUDE.md` §三之二 / `TRD` §5.7.1 / `PRD` §11.14 / `AGENT.md` §6。

| 任务 | 内容 | 状态 | 依赖 | 验收 |
| --- | --- | --- | --- | --- |
| T-090 | 承载层验证 spike：Node loader 能否解析落雪的 232 处无扩展名 import + `@/` 别名 | **DONE** | — | **实测通过**：`kg/index.js` 原样加载，导出 9 项能力；搜索返回真实数据（发如雪/周杰伦/4 档音质）、榜单 57 个、歌词 1451 字符（含 krc 解压）；取址按设计抛错。10 例验收全绿（`tests/30-platform-compat/lx-restore.test.mjs`）。见 EXP-0046 |
| T-091 | `main/src/vendor-adapter/`：loader（resolve hook）+ RN 垫片 | **DONE** | T-090 | **实测通过**：`loader.mjs` + `register.mjs` + 9 个垫片（rn-env / global-lx / background-timer / pako / quick-md5 / quick-base64 / native-crypto / setting-state / he） |
| T-092 | 根 `package.json`（唯一真依赖 `crypto-js`） | TODO | — | 依赖可装。**注：kg 单源不需要它**（crypto-js 只被 songList.js 用），待 tx/kg 歌单时再补 |
| T-093 | kg 单源跑通：搜索/榜单/歌单/歌词/图片 | **DONE** | T-091 | **实测通过**：搜索 3 条真实数据、榜单 57 个、歌词 1451 字符（含 krc 解压）、取址按设计抛错 |
| T-094 | 五源全通（kw/tx/wy/mg） | **DONE** | T-093 | **实测**：kw/kg/tx/mg 搜索均返回真实数据（3/3/3/4 条）；五源全部可加载、能力面齐备；wy **加密链路已验证正确**（weapi params + encSecKey 256 字符、eapi NoPadding 补零），但搜索接口需服务端 cookie（上游限制，如实标注）。7 例验收全绿（`lx-restore-fivesrc.test.mjs`）。见 EXP-0047 |
| T-095 | `provider/<源>/lx-bridge.mjs`：边界透传（不改字段名） | TODO | T-093 | 实体原名可断言 |
| T-096 | `contract.mjs` 扩字段容纳落雪实体（`singer`/`_types`/`typeUrl`/`interval`） | TODO | T-095 | 契约用例全绿 |
| T-097 | 取址走脚本通道（Node 侧先做，便于测试） | TODO | T-095 | `getMusicUrl` 不再抛 `Api is not found` |
| T-098 | Android 接入 QuickJS 宿主（搬 `JavaScriptThread.java` + `user-api-preload.js`） | TODO | T-097 | 真机取址成功 |
| T-099 | 删除我们自写的替代实现（`kugou/api.mjs` 等） | TODO | T-093 | 无重复实现 |

### 12.4.1 明确不做（本轮）

| 不做 | 原因 |
| --- | --- |
| 音源健康度状态机接线到 UI | 用户明确「暂时不做音源管理」 |
| 候选池 / 无缝衔接 / 断点续播 | 同上 |
| 音源优先级排序策略 | 同上 |

> `health.mjs` 的接线（D-07）保留，但不扩展。

### 12.4.1b 五源可用性实测（2026-11-14）

| 源 | 加载 | 搜索 | 榜单 | 说明 |
| --- | --- | --- | --- | --- |
| kw | ✅ | ✅ | 结构不同 | 需处理 CJS 混写（`decodeLyric.js` 混用 require + export） |
| kg | ✅ | ✅ | ✅ 57 个 | 最完整 |
| tx | ✅ | ✅ | 结构不同 | 需 `pako.constants` |
| wy | ✅ | ⚠️ 需 cookie | 结构不同 | 加密链路已验证；搜索接口需服务端 cookie |
| mg | ✅ | ✅ | 结构不同 | — |

> 「榜单结构不同」不是缺陷：五个源的榜单接口本来就各不相同，
> 落雪自己也是每源一套 `filterBoardsData`。

### 12.4.2 关键实测事实（已确认，作为实现依据）

| 事实 | 证据 |
| --- | --- |
| Node 自带全局 `Buffer` / `fetch` | 本机 Node 24 实测 |
| `pako.deflateRaw` ↔ `node:zlib.deflateRawSync` 往返一致 | 实测 "hello" → 7 字节 → 还原 |
| 落雪 `musicSdk` 64 文件 / 8690 行 | 逐文件统计 |
| 232 处相对 import 无扩展名 | 正则扫描全部 `.js` |
| `@/` 别名仅 5 处，2 个指向 `.ts` | 逐文件扫描 |
| `apiList` 内置直链全注释 → 取址必抛 | `api-source.js:19-54` |

---

## 13. 项目转型（2026-11-27）

> 全面推翻改向。逆向资产迁出，产品方向改为「还原播放页 UI 及行为」。

### 13.1 转型任务

| 任务 | 内容 | 状态 | 证据 |
| --- | --- | --- | --- |
| T-100 | 逆向资产迁往 Ghidra 工作区 | **DONE** | `Ghidra/work/MusicClients/` 3858 文件 |
| T-101 | 播放页四路规格归档 | **DONE** | `specs/` 6 文件 1683 行 |
| T-102 | 五样本评估归档 | **DONE** | `analysis/00-assessments/` 1719 行 |
| T-103 | 逆向结论归档 | **DONE** | `docs/findings/` 25 份 2076 行 |
| T-104 | 开源项目区归档 | **DONE** | `project/` 3240 文件 |
| T-105 | 删除样本区（6 GB） | **DONE** | `reverse/90-quarantine` 已删 |
| T-106 | 删除落雪 vendor（290 MB） | **DONE** | `main/src/vendor` 已删 |
| T-107 | 删除核心引擎 | **DONE** | `core-ts`/`core-kotlin`/`src/core` 已删 |
| T-108 | 删除双端外壳 | **DONE** | `shell-win`/`shell-android` 已删 |
| T-109 | 删除旧子应用包 | **DONE** | `main/pkgs` 已删 |
| T-110 | 删除旧测试（126 文件） | **DONE** | 随代码作废 |
| T-111 | 五项文档写入转型说明 | **DONE** | CLAUDE §九 / AGENT §7 / 本文件 §13 |
| T-112 | 结构门禁适配新分区 | **DONE** | 13/13 PASS |
| T-113 | 转型基线测试 | **DONE** | `tests/00-unit/transition-baseline.test.mjs` 6 例 |

### 13.2 转型前后对比

| 项 | 转型前 | 转型后 |
| --- | --- | --- |
| 文件数 | 598511 | **857** |
| 体积 | 6998 MB | **20.9 MB** |
| 测试 | 1962 例（测已删代码） | **6 例基线** |

### 13.3 下一阶段待定

| # | 决策 | 状态 |
| --- | --- | --- |
| 1 | 歌词走逐字 QRC 还是逐行 | TODO |
| 2 | 播放页技术栈 | TODO |
| 3 | 音源方案（落雪已移除，需重新定） | TODO |
| 4 | 双端还是单端起步 | TODO |
