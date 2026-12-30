# v0.6.0 双渠道发布 · 2026-12-30

标签 v0.6.0 指向 a5c3f0d。版本 0.6.0+84。酷我车机源改动未纳入。

## 流程

按 AGENT §8 与 TRD §7：先改 pubspec 与 VERSION，写 CHANGELOG，推送 main 与标签。标签只触发 CI 构建。正式分发使用 release-both.ps1，本地构建一次，同一 APK 上传 GitHub 与 Gitee，再下载两处文件实算 sha256。

Windows PowerShell 5.1 无法解析该脚本的 UTF-8 正文，改用 pwsh 执行成功。

## 产物

| 项 | 值 |
| --- | --- |
| 包名 | com.zymaicode.xingyuan |
| 应用名 | 星缘音乐 |
| 大小 | 57.2 MB |
| 签名 SHA-256 | 7a7b3350c82c94ca7f1b5f4792b9aeaa324f78115faf926fc1493679c946e247 |
| APK sha256 | b0c51c27f92dc8be1a2b9a845fefde12c817323cc1a88e4d3c050285437606d7 |

本地归档、GitHub、Gitee 三处哈希一致。Gitee 按保留最近 5 个版本清理了 v0.4.1 与 v0.4.0。

## 发布前检查

- 干净目录 flutter analyze lib：0 error
- 离线播放回归：103/103
- verify-lin-bundle.mjs：通过
- 静音长稳：1802 秒通过，见 SOAK-DEVICE-REPORT.md

## 未完成

release 包冷启动、搜索、播放、歌词与 FFI 真机回归未做。测试机停在系统解锁确认，独立测试包安装被取消。正式安装仍为 0.4.1，本轮未覆盖。
