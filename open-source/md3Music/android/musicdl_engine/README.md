# Embedded Python engine (A route, isolated)

此目录不属于 Flutter 正式构建的 sourceSets，因此当前不会增加 APK 体积，也不会影响
v0.3.5 及现有 Android 构建。

启用路线：

1. 先做 Chaquopy / Python 依赖兼容性 PoC；
2. 把 `python/musicdl_worker.py` 与可用的 musicdl 依赖打包进独立 Android module；
3. 实现 Kotlin MethodChannel `com.md3music.md3music/musicdl_engine`，把
   `search / resolve / sources` 转给 `handle_json`；
4. Dart 侧只需启用 `--dart-define=MUSICDL_ENGINE=embedded_python`。

删除路线：

- 删除本目录；
- 删除 `lib/services/musicdl/engines/local_python_engine.dart`；
- 移除构建配置中的 Chaquopy 与 module 依赖；
- 不改播放器、落雪内核和桥接层。

当前的状态：协议与 Python worker 已准备；Chaquopy 集成尚未接入，因此
`--dart-define=MUSICDL_ENGINE=embedded_python` 在未有原生 channel 时会
优雅降级为不可用。
