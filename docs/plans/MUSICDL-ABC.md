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
- 多源搜索结果按源轮询合并，避免首个源填满 limit 导致后续源被丢弃；有单元测试覆盖。
- `MiguSource`/`FiveSingSource` 的 `auto` 档已修正为优先高品质格式。
- `QianqianSource` 协议已写，但当前 tracklink 返回 `sign无效`，暂不注册。
- 删除/替换单源不影响业务层。

## C 路：服务端 musicdl

- `server/musicdl_engine/server.py`
- API：`/health`、`/sources`、`/search`、`/resolve`
- 已部署 `/opt/xy-musicdl`（systemd），经 Caddy 暴露为 `https://chuanyunyunzang.art/xy-musicdl/*`；线上默认 `MUSICDL_SOURCES=KuwoMusicClient`、`MUSICDL_MAX_CONCURRENCY=4`；公网 `/health`、`/search` 通过。
- 服务端 `search` 多源轮询合并、带 `downloadUrl` 的 `/resolve` 直接复用；`NeteaseDirect` 可选直连适配已实现（VPS 上仅部分曲目可解析）；`MiguMusicClient` 在 VPS 返回空结构，不作为默认源。
- `RemoteMusicDlEngine` 真机已命中酷我，日志确认 `musicdl.match ok=true`、`musicdl.resolve.end ok=true`、播放器 `load.end ready` 与 `play.command` 接受；搜索较慢（约 40–60 秒），remote 超时已放宽为 90 秒。
- 同曲同音质并发解析已 in-flight 去重；多歌手匹配已扩展 `&、,，/` 归一化。
- 服务端已禁用 musicdl logging，避免搜索词写入 journal。

## 后续清理清单（仅 B/C）

1. 删除 B 路只需移除 `sources/` 注册和 `native_dart_engine.dart` 引用
2. 删除 C 路只需移除 `remote_engine.dart` 引用并停止服务端
3. 不需要修改 `xy_playback_bridge.dart`、播放器、落雪内核
