# musicdl ABC 接入方案

目标：三条路线并行，不动落雪内核；后续按体积/成功率删减。

## 共用层

`lib/services/musicdl/`

- `musicdl_models.dart`：统一 Track / ResolveResult
- `musicdl_engine.dart`：通用引擎接口
- `musicdl_bridge.dart`：统一 search / resolveForSong，带日志
- `sources/`：逐源 Dart 引擎（B 路）
- `engines/native_dart_engine.dart`：B 路编排
- `engines/remote_engine.dart`：C 路 HTTP 引擎
- `engines/local_python_engine.dart`：A 路 MethodChannel 适配（唯一 Dart 侧引用）

业务接入点只有 `xy_playback_bridge.dart` 在落雪全部失败后的 fallback，
默认关闭。

构建开关：

```
MUSICDL_ENGINE=disabled|native_dart|embedded_python|remote
MUSICDL_REMOTE_URL=...
MUSICDL_REMOTE_TOKEN=...
```

## A 路：本地内嵌 Python

- 协议与 worker：`android/musicdl_engine/python/musicdl_worker.py`
- Kotlin 协议入口：`android/musicdl_engine/kotlin/MusicDlEngineBridge.kt`
- 尚未接入 Chaquopy；当前默认 disabled，不增加 APK 体积。
- 删除方式：删 `android/musicdl_engine/`、`local_python_engine.dart` 及 Gradle 依赖。

## B 路：逐源 Dart

- 已验证：`MiguSource`（搜索 + listen-url + 响应解密 + flac 取链）在 Windows 临时网络探测通过。
- `QianqianSource` 协议已写，但当前 tracklink 返回 `sign无效`，暂不注册。
- 删除/替换单源不影响业务层。

## C 路：服务端 musicdl

- `server/musicdl_engine/server.py`
- API：`/health`、`/sources`、`/search`、`/resolve`
- `RemoteMusicDlEngine` 通过 HTTP 调用；独立部署，不进入 APK。

## 删除本地 Python 时的清理清单

1. 删除 `android/musicdl_engine/`
2. 删除 `lib/services/musicdl/engines/local_python_engine.dart`
3. 从 `musicdl_bridge.dart` 移除 embedded_python 分支
4. 移除构建脚本中的 Chaquopy / module 引用
5. 不需要修改 `xy_playback_bridge.dart`、播放器、落雪内核
