# 播放回归 T-205 · 2026-12-30

在 md3Music 完成 flutter pub get 后，在仓库根运行：

```powershell
./toolchain/scripts/test-playback.ps1
```

Flutter 未加入 PATH 时用 -Flutter 指定 flutter.bat 的绝对路径。脚本运行十个测试文件，失败返回非零。覆盖实际音质显示、试听片段拒绝、候选排序、歌词、引擎、音频就绪、冷启动、缓冲、暂停及并发恢复。

## 基线与修复

初测 45/55 通过。9 项超时，旧测试拦截酷狗 /song/url，但播放器已通过 XyPlaybackBridge.resolveFor 取链。另 1 项错误地把游客当作鉴权失败。改用播放器实例级 ControlledBridge 控制回包顺序，未注入时仍按需取单例。恢复预算按桥接请求计数，首次播放报错与重试耗尽后的全源失联分别断言。游客允许重试，付费长音频和本地解码失败不进入普通在线恢复。

增加时长缺失时 Live、伴奏、DJ 目标拒绝原版歌词的三个用例。工作区与从 Git 暂存区独立导出的副本均 58/58 通过，独立副本使用 flutter pub get --offline。verify-lin-bundle.mjs 通过。Dart 对 5 个变更文件分析，0 错误、10 警告、52 提示，均位于 player_provider.dart。

## 边界与恢复

测试使用模拟音频服务。宿主机未注册的插件会打印 MissingPluginException，未验证系统组件、真机出声、线上可用率和 P95。发布前仍需 release 真机验证。未更改 APK 版本。若需撤销本轮，先 revert T-205 提交，再按需 revert 文档提交 8a12a43。起点 snapshot/pre-regression-20261230 指向 4450988，禁止用硬重置覆盖工作区。
