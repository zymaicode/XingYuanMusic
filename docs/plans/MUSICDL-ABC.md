# musicdl B+C 接入方案

目标：落雪之外补充解析引擎，仅保留 **B 逐源 Dart** 与 **C 服务端 musicdl** 两路；A 本地内嵌 Python 已按用户决策删除。不动落雪内核。

## 共用层

`lib/services/musicdl/`

- `musicdl_models.dart`：统一 Track / ResolveResult
- `musicdl_engine.dart`：通用引擎接口
- `musicdl_bridge.dart`：统一 search / resolveForSong，带日志
- `sources/`：逐源 Dart 引擎（B 路）
- `engines/native_dart_engine.dart`：B 路编排
- `engines/remote_engine.dart`：C 路 HTTP 引擎

业务接入点只有 `xy_playback_bridge.dart` 在落雪全部失败后的 fallback，默认 `native_dart`（B 路）；传 `MUSICDL_ENGINE=disabled` 可回滚。
真机验证可用 `--dart-define=MUSICDL_FORCE_FALLBACK=true` 跳过落雪直走补充引擎，该开关默认 false，不改变正式构建。

构建开关（默认 `native_dart`，传 `disabled` 可回滚）：

```
MUSICDL_ENGINE=disabled|native_dart|remote
MUSICDL_REMOTE_URL=...
MUSICDL_REMOTE_TOKEN=...
```

## A 路：已删除

用户已决定删除本地内嵌 Python，并已执行：

- 删除 `android/musicdl_engine/`（Python worker、Kotlin 入口、README）
- 删除 `lib/services/musicdl/engines/local_python_engine.dart`
- 移除 `musicdl_bridge.dart` 的 embedded_python 分支与文档开关
- 移除 Chaquopy PoC 工作树与临时 Python 3.11
- 不再引入 Chaquopy / Python 运行时

历史 PoC 结论仅作记录：Chaquopy 17.2 可与 AGP 9.1.1 配置，但完整 `musicdl==2.14.2` 依赖缺 `pycryptodomex>=3.23`；`--no-deps` 基线 APK 52.6MB，Python 相关约 30.89MB 未压缩 / 19.09MB 压缩。

## B 路：逐源 Dart

- 已验证：`MiguSource`（搜索 + listen-url + 响应解密 + flac 取链）、`FiveSingSource`（搜索 + getSongUrl 取链）和 `NeteaseSource`（公开搜索 + enhance player url，实测 320k HTTPS 直链）均在真实网络通过；真机 native_dart 已验证咪咕 FLAC 解析与预取，并已命中网易云 128k 实际音质、prefetch applied=true。
- 新增并注册 `KuwoSource`、`KugouSource`、`QQSource`：酷我搜索 + `KuwoCrypto` 加密 mobi 取链（实测 FLAC）；酷狗搜索 + 签名 `/v5/url`/`getSongInfo` 取链（实测 128k，受版权限制部分曲目无 URL）；QQ musicu 搜索 + vkeys 取链（实测 FLAC/320k）。
- 新增并注册 `SodaSource`（汽水音乐）：匿名 `/luna/sug` 搜索候选 + `/luna/h5/track_v2?device_platform=web` 补全详情/取链，音质按实际 bitrate 标注；仅返回整曲，试听片段（video_duration 明显小于 track.duration）不返回；真实网络验证搜索 3 首整曲与 HTTPS 直链解析。默认引擎当前共注册 7 个国内源。
- `NativeDartEngine` 为每个源的搜索加 8 秒超时（可注入覆盖），慢源超时记 `timeout` 并返回空结果，不拖住其他源；汽水 `SodaSource` H5 详情使用 8 分钟/64 条内存缓存，搜索后解析复用详情并提前 30 秒失效。
- 多源搜索结果按源轮询合并，避免首个源填满 limit 导致后续源被丢弃；有单元测试覆盖。
- `MiguSource`/`FiveSingSource` 的 `auto` 档已修正为优先高品质格式。
- `QianqianSource` 协议已写，但当前 tracklink 返回 `sign无效`，暂不注册。
- 删除/替换单源不影响业务层。

## C 路：服务端 musicdl

- `server/musicdl_engine/server.py`
- API：`/health`、`/sources`、`/search`、`/resolve`、`/resolve_song`
- 已部署 `/opt/xy-musicdl`（systemd），经 Caddy 暴露为 `https://chuanyunyunzang.art/xy-musicdl/*`；线上默认 `MUSICDL_SOURCES=KuwoDirect,SodaDirect`、`MUSICDL_MAX_CONCURRENCY=4`；直连源搜索并行、结果按源轮询合并；公网 `/health`、`/search` 通过。
- 服务端新增 `KuwoDirect`：直连酷我搜索列表 + musicdl 的 mobi 取链工具，公网搜索约 3.9 秒、解析约 2.1 秒；旧 `KuwoMusicClient` 保留为可选慢路径（约 15–60 秒）。
- 服务端 `search` 多源轮询合并、带 `downloadUrl` 的 `/resolve` 直接复用；新增 `SodaDirect`（匿名联想搜索 + H5 整曲详情、详情缓存、试听片段拒绝），直连适配现含 `KuwoDirect`、`NeteaseDirect`、`SodaDirect`；`NeteaseDirect` 在 VPS 上仅部分曲目可解析；`MiguMusicClient` 在 VPS 返回空结构，不作为默认源。
- `/resolve_song` 支持可选 `source`/`sources`，按候选直连源顺序逐个搜索-匹配-解析并在首个成功时返回；VPS 实测 SodaDirect 搜索 3 行约 0.9 秒、解析 128k HTTPS 约 0.5 秒、默认回退 SodaDirect 约 2.5 秒。
- `RemoteMusicDlEngine` 真机通过 `KuwoDirect` 已完成；新增 `/resolve_song` 服务端单请求 search+match+resolve（Dart `MusicDlMetadataResolver` 接入），服务端长连接 Session 与 300 秒/128 条搜索缓存；真机热路径约 2.5–3.5 秒（冷路径约 6–10 秒），播放器 ready 与播放命令正常。
- 同曲同音质并发解析已 in-flight 去重；多歌手匹配已扩展 `&、,，/` 归一化。
- 服务端已禁用 musicdl logging，避免搜索词写入 journal。

## 产品命名与 UI 落地（2026-12-19）

- 新音源对外名：**云渡音源**；主页面定名：**洛林音源**。
- `/lin_sources`：**洛林音源**统一总览，显示落雪 + 云渡的音源总数、已启用、统一成功率、累计请求与统一调度口径（落雪优先、云渡补位）。
- `/luoxue_source`：落雪音源二级页（原音源池页），内含落雪治理入口 `/lin_governance`。
- `/yundu_source`：云渡音源二级页，展示 B/C 引擎与可用源；云渡治理独立页面 `/yundu_governance`，指标来自 `MusicDlBridge.governanceSnapshot`。
- 歌曲来源标签：落雪 `lx` + 平台码（`lxkg/lxkw/lxwy` 等），云渡 `yd` + 平台码（`ydkg/ydkw/ydwy/ydsd` 等）；映射集中在 `lib/services/xy_governance/xy_source_labels.dart`，内部 `sourceTag` 兼容旧格式。
- 云渡二级页 `YunduSourcePage` 按落雪源页结构重做：健康度环形仪表、总开关、源卡片（`yd*` 标签、补位统计、逐源启停、排序、一键检测）与云渡治理入口；B 路配置持久化并作用于 `NativeDartEngine` 取源顺序，C 路源清单由服务端托管只读展示；洛林统一总览监听 `configRevision` 同步启用数量。
- 搜索页歌曲结果新增「落雪源 / 云渡源」并列双源分段：`SearchPage` 在 `_performSearch` 并发调用 `MusicDlBridge.search(keyword, limit:20)`，云渡结果独立保存、使用 `yd:<source>:<platform>` 来源标签并可直接点播；落雪/云渡同级切换，非歌曲类型保持原有路径。
- 云渡真实播放修复：`MusicDlRanker` 按标题/歌手/版本/时长排序去重；`Song.yunduTrack` + `MusicDlBridge.resolveTrack` 点播直连原曲目；`YunduLyricService` + `LyricCandidateRanker` 走原平台/酷狗候选版本时长匹配；`LinCommentService.resolveSource` 支持云渡平台评论映射，`CommentsView` 对汽水/5sing 走酷狗同曲回退。
- 对齐原 musicdl：`MiguSource.raw` 保留 `lyricUrl`；`YunduLyricService` 按原项目协议直取咪咕/5sing 歌词；`MusicDlResolveResult/XyResolveResult` 增加 `durationSec` 并由咪咕 listen-url 回填 `Song.duration`。

## 后续清理清单（仅 B/C）

1. 删除 B 路只需移除 `sources/` 注册和 `native_dart_engine.dart` 引用
2. 删除 C 路只需移除 `remote_engine.dart` 引用并停止服务端
3. 不需要修改 `xy_playback_bridge.dart`、播放器、落雪内核
