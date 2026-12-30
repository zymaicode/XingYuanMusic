# AGENT.md — XY Music 协作规范

> 版本 v1.33.0 ｜ 更新 2026-12-30 ｜ 下辖于 [CLAUDE.md](CLAUDE.md)。冲突以 CLAUDE.md 为准。
> 对齐产品 v0.6.0。发布流程以 release-both.ps1 和 .github/workflows/release.yml 为准。

## 1. 角色分工

| 角色 | 职责 | 产出位置 | 当前状态 |
| --- | --- | --- | --- |
| 文档 Agent | 写 CLAUDE / AGENT / PRD / TRD / ARD | 项目根 + `docs/` | 现行 v0.3.0 / v1.1.0 |
| 内核 Agent | 落雪 musicSdk 接入、bundle 构建、源校验 | `assets/lin/` + `tools/lin-bundle/` | ✅ 已完成 |
| 治理 Agent | 健康度 / 候选池 / 调度 / 熔断 / 负反馈 | `lib/services/lin/` + `xy_governance/` | ✅ 已完成 |
| 外壳 Agent | md3Music 适配（**唯一允许改 `open-source/` 的角色**） | `open-source/md3Music/` | ✅ 已发布 |
| Rust Agent | Rust 治理层（独立子区） | `testing/rust-migration/` | ✅ 7 单元 47 测试 |
| 发布 Agent | 版本 / 签名 / CI / Release / 脱敏 | `.github/workflows/` + `dist/` | ✅ v0.1.0 已上线 |

> **现实校正**：本项目代码**没有进 `main-code/`**（该区为空）。除文档与 Rust 外，所有产出都落在
> `open-source/md3Music/` 这个 fork 里。规则见 CLAUDE §6.1 与铁律 2。

## 2. 工作流

```
① 读 CLAUDE.md + AGENT.md → ② 查 ARD 任务板 → ③ 在 TRD 找依据
→ ④ 写代码（md3Music fork 内，带 [XY] 标记）
→ ⑤ flutter analyze + 真机回归 + verify-lin-bundle
→ ⑥ 报告落 testing/rust-migration/<主题>-REPORT.md
→ ⑦ ARD 回写（任务板 + 变更日志）→ ⑧ memory/ 沉淀
```

**报告不可省**：ARD 只记结论与证据指针，过程数据（实测数字、失败尝试、根因分析）写在报告里。
v0.1.0 的进度之所以要回头补记，就是因为一个月的产出只留在报告与 commit 里。

## 3. 交付自检（八项）

1. **证据**：每条结论有路径/行号/实测数字？
2. **未确认**：拿不到的标注了吗？
3. **位置**：改动放在正确的分区了吗？（md3Music fork 还是 testing）
4. **可逆**：删掉新增文件 + 移除调用点，能否回到原状？
5. **分析**：`flutter analyze lib` 是否 0 error？
6. **真机**：release 包是否跑过搜索 / 播放 / 歌词 / 冷启动？
7. **bundle**：动过 shim 或内核，是否跑了 `verify-lin-bundle.mjs`（应 10/10）？
8. **脱敏**：文档里有没有本机绝对路径、密钥、账号信息？

播放改动先运行 `toolchain/scripts/test-playback.ps1`，记录失败样本与独立复测。区分取链、装载、首个有效位置和真机可听结果；禁止用请求档位或偏好证明返回音质。日志中 qualityPreference 代表偏好，reportedQuality 代表来源档位，两者均不能证明解码后的实际码率。

线上审计使用 `toolchain/scripts/audit_sources.py` 在日志主机就地汇总，限定日期与版本。仅纳入日期分区，不读取反馈目录。只提交汇总值，脚本胜出占比不得解释为该脚本成功率。更新审计工具后运行 `python toolchain/scripts/test_audit_sources.py` 验证脱敏、去重与计数。

真机验证使用独立测试包名与本地静音样本，核对包名后安装，测试后只清理本轮测试包。分别记录原生轨道格式、播放进度与可听验证。长稳测试须包含后台熄屏阶段，并从采样的生命周期字段核对。接手中断的测试先查手机进程与日志，再决定是否重跑。

## 4. 常见越界

| 越界 | 正确做法 |
| --- | --- |
| 直接改 `open-source/` 中的只读上游（md3Music 例外见 CLAUDE §6.1） | 复制到 `testing/` 或 `main-code/` 再改 |
| 未验证就并入 `main-code/` | 先在 `testing/` 跑通 |
| 改 UI 让功能跑通 | UI 零改动是铁律；改适配层 |
| 用推测填补空白 | 写「未确认」并给验证方法 |
| 改落雪源码 | 写适配层/垫片 |
| 上来就自研 | **先查 ll music 有没有**：M25/M29 的教训是「缺的往往不是实现，是调用」 |
| 手工补丁 bundle | 必须走 `tools/lin-bundle`（esbuild）重建；手工补丁下次重建就回退 |
| 给关键链路加 `catch (_) {}` | 至少 `XyDiag.warn` 一行；歌词 P0 就是这样潜伏了数个版本 |
| 把尚未校准的曲目归一/指纹验证接入搜索、播放或候选池 | 保持独立模块与实验验证状态；按 PRD FR-10 / TRD §14 的后置条件执行，真实曲库阈值、误合并率、缓存/性能与用户明确批准都满足后再接入 |
| 默认被动采集用户曲目元数据/指纹 | 曲库指纹计划后置；将来先做 opt-in、去标识、异步批量上报与服务端校验聚类，不关联账号/搜索词/URL/Token |
| 让 AI 指令绕过预览直接执行或耦合 MCP | F-024 DSL 保持独立本地：严格校验 → dry-run diff → 用户确认 → 单次批量写本地；不调用 LLM API、不上传上下文、不依赖 MCP；默认按 `id + sourceTag` 精确去重；merge/dedupe 可显式 `match=identity` 复用后置元数据归一模块跨来源去重（非声学指纹） |

## 5. 派任务模板

```markdown
# 任务：<一句话目标>

## 背景
## 样本/输入
## 必须先读
## 交付（精确路径 + 格式）
## 硬约束
- 只读 / 只写哪个区
- 每条结论带证据
- 未确认要标注
## 优先级（时间有限时按此顺序）
```

## 6. Rust 子区协作

| 项 | 约定 |
| --- | --- |
| 位置 | `testing/rust-migration/`（`rust/` + `dart/` + `cases/`） |
| 桥接 | **纯 C FFI（dart:ffi）**，不用 flutter_rust_bridge（ADR-004） |
| 等价标准 | **逐字节一致**（不放宽容差，浮点也不） |
| 迁移顺序 | 纯函数优先 → 有状态 → IO |
| **禁止** | 迁 UI（UI 留 Flutter）；迁网络/IO |
| 现状 | 7 单元 47 测试，4 ABI，真机确认加载 v0.1.0；kill switch = **运行时加载**（库缺失即回退 Dart），**无编译期开关**（`XY_RUST_GOV` 已核实不存在） |

## 7. 与其他项目的边界

| 项目 | 关系 |
| --- | --- |
| `ll music` | 可复用的前期探索，**代码可直接搬** |
| `LX Music` | 上一代项目（已转型），仅作历史参考 |
| `Ghidra` | 逆向取证在那，本仓库不做逆向 |

## 8. 发布规范（v1.1.0 新增）

| 项 | 规则 |
| --- | --- |
| 版本 | 只改 `open-source/md3Music/pubspec.yaml` 的 `version:`（`X.Y.Z+N`，N 必须递增），同步根 `VERSION` |
| tag | 必须等于 `v` + pubspec 主版本；CI 强校验，不一致直接失败 |
| 签名 | 私钥只在 `backup/private-sensitive/` 与 `android/` 副本，**永不入库**；CI 从 Secrets 取 |
| 发布 | 推送版本标签只触发构建。正式双渠道发布使用 `release-both.ps1` |
| 产物 | 本地归档 `dist/vX.Y.Z/`（已 gitignore）；GitHub 与 Gitee 分发同一 APK |
| 发布前 | `flutter analyze` + `verify-lin-bundle.mjs` + release 真机回归 + 脱敏检查 |
| 回退 | 代码按提交逆序 git revert，保留历史。已安装客户端通过更高版本修复，服务端单独处理 |

## 9. 文档同步纪律（v1.1.0 新增）

改了什么就同步对应文档，**不要留到「下次一起补」**：

| 改动 | 必须同步 |
| --- | --- |
| 能力边界变化（能接 / 不能接） | PRD §4 + TRD §2 + CLAUDE §4 |
| 新增或删除机制、缓存、持久化 | TRD 对应章节 + ARD 任务板 |
| 新增/调整音源引擎或可插拔适配层 | TRD §13 + ARD 任务板 + CLAUDE §12 |
| musicdl 引擎范围 | 仅保留 B 路 Dart 与 C 路远程 HTTP；不再引入本地 Python 运行时或 Chaquopy |
| 里程碑推进 | ARD（里程碑 + 任务板 + 变更日志） |
| 踩坑与决策 | `memory/errors` / `lessons` / `decisions` |
| 曲目归一/指纹验证与曲库指纹采集计划 | PRD FR-10 + TRD §14 + ARD 任务板 + CLAUDE §12；未接入时明确保持「已实现、后置」状态 |
| 网页 AI 指令 DSL（F-024） | PRD FR-11 + TRD §15 + ARD 任务板 + CLAUDE §12；保持独立于 MCP，明确本地执行、dry-run、确认与撤销边界 |
| 架构或铁律变化 | CLAUDE + AGENT 同版本号 |

## 变更记录

| 版本 | 日期 | 变更 |
| --- | --- | --- |
| v1.0.0 | 2026-12-02 | 建立 |
| v1.33.0 | 2026-12-30 | **v0.6.0 发版同步**：本地构建一次后同一 APK 分发 GitHub 与 Gitee；发布脚本须用 pwsh 执行 |
| v1.23.2 | 2026-12-21 | **v0.5.3 发版同步**：更新面板进度修复、DSL 下一阶段扩展、功能反馈与改进建议渠道随版本发布；反馈入口在我的页 AI 指令下方 |
| v1.23.1 | 2026-12-21 | 新增功能反馈与改进建议渠道：设置入口、反馈表单、账户尾号+Android标识+反馈编号识别码、匿名选项；服务端 /xy-logs/feedback 提交/查询接口已部署；客户端待发版 |
| v1.23.0 | 2026-12-20 | 补记 DSL 下一阶段扩展：查询分流/防循环、inspect/list、keep_songs/clear/move/restore_order/trim/split、多字段排序、OR 筛选、本地收藏增删、identity 去重 opt-in、M3U/JSON 导入导出、持久化撤销历史；49 项测试通过（待发版） |
| v1.22.0 | 2026-12-20 | **v0.5.2 发版同步**：AI 指令 DSL 可用性修复、11 种操作/where 筛选器/健壮性、全链路日志埋点随 v0.5.2 发布 |
| v1.21.0 | 2026-12-20 | **v0.5.1 发版同步**：日志隐私/容量/鉴权修复、客户端遥测与超时/VIP 退避/预热默认源、QQ 源智能框回退随 v0.5.1 发布 |
| v1.20.0 | 2026-12-20 | **v0.5.0 发版同步**：AI 指令 DSL 随 v0.5.0 发布；保留独立于 MCP、本地执行与 dry-run 确认边界 |
| v1.19.0 | 2026-12-20 | 补记 AI 指令 DSL 协作边界：独立于 MCP、本地无网络、严格校验与 dry-run 后确认执行；精确去重 |
| v1.18.0 | 2026-12-20 | 补记曲目归一与曲库指纹验证后置规则：实验模块保持不接入主链路，分布式采集需 opt-in 与去标识 |
| v1.17.0 | 2026-12-19 | 对齐原 musicdl：咪咕/5sing 歌词按源协议直取（lyricUrl / newget dynamicWords），咪咕 listen-url 真实时长回填 `Song.duration`；修复歌词进度漂移的根因 |
| v1.16.0 | 2026-12-19 | 云渡搜索相关度排序/去重、云渡曲目直连点播、歌词原平台+酷狗候选版本时长匹配、评论原平台映射（汽水/5sing 酷狗回退）；修复歌词缺失/漂移、结果混乱、评论不可用 |
| v1.15.0 | 2026-12-19 | 搜索页新增落雪源/云渡源并列双源分段；云渡歌曲结果并发检索、独立展示与点播；来源标签 `yd:<source>:<platform>` |
| v1.14.0 | 2026-12-19 | 云渡音源页按落雪源页重做：健康度仪表、总开关、逐源启停/排序/一键检测与治理入口；B 路配置持久化并作用于取链，C 路源清单服务端托管；统一总览同步启用数量 |
| v1.13.0 | 2026-12-19 | B 路单源搜索 8 秒超时、汽水详情缓存；C 路新增 SodaDirect、直连源搜索并行、`/resolve_song` 多源顺序回退；线上切换 `KuwoDirect,SodaDirect` 并验证 |
| v1.12.0 | 2026-12-19 | Dart B 路新增并注册汽水（SodaSource）：匿名联想搜索 + H5 整曲详情/取链，试听片段拒绝；默认引擎达 7 个国内源 |
| v1.11.0 | 2026-12-19 | Dart B 路新增酷我、酷狗、QQ 源并注册，默认引擎达 6 个国内源；真实网络搜索/取链验证通过 |
| v1.10.0 | 2026-12-19 | 新音源定名云渡；主页面洛林音源统一总览，下分落雪/云渡二级页和独立治理；歌曲标签改 lx*/yd* 短码 |
| v1.9.0 | 2026-12-19 | C 路服务端长连接/缓存 + `/resolve_song` 单请求合并路径；真机 remote 热路径约 2.5–3.5 秒 |
| v1.8.0 | 2026-12-19 | C 路服务端新增 KuwoDirect 直连适配，真机 remote 搜索/匹配/解析缩短到约 6–8 秒 |
| v1.7.0 | 2026-12-19 | B 路默认启用 native_dart、musicdl 请求去重；C 路服务端默认酷我刚打通真机 remote 播放链路 |
| v1.6.0 | 2026-12-19 | B 路多源结果改轮询合并并补单元测试；真机 native fallback 命中网易云 |
| v1.5.0 | 2026-12-19 | B 路新增网易云 Dart 原生源；musicdl 仅保留 B+C 的范围不变 |
| v1.4.0 | 2026-12-19 | 记录用户决策：删除 A 路本地 Python，后续 musicdl 仅保留 B 路 Dart + C 路远程服务端 |
| v1.3.0 | 2026-12-19 | 补 ABC 第二层验证记录：服务端部署、5sing Dart 源、真机 native fallback；记录 Chaquopy 完整依赖受阻与 A 路待决策 |
| v1.2.0 | 2026-12-18 | 补 musicdl ABC 接入与可插拔源引擎的文档同步纪律；明确各引擎可独立删除、默认关闭 |
| v1.1.0 | 2026-12-10 | 对齐已发布 v0.1.0：角色表补状态与发布 Agent、校正「代码不在 main-code」的现实；工作流改为「报告 + ARD 双落点」；自检从 3 项扩到 8 项；越界表补 3 条（先查 ll music / 禁手工补丁 bundle / 禁静默 catch）；Rust 子区改为 C FFI 与真实现状；新增 §8 发布规范、§9 文档同步纪律 |
