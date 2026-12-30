# T-205 播放器测试（2026-12-30）

播放取链测试通过 PlayerProvider 的 playbackBridge 注入 ControlledBridge。恢复次数按 resolveFor 统计。游客登录状态不决定在线歌曲能否恢复。改动后运行 [回归脚本](../../toolchain/scripts/test-playback.ps1)，验证范围与局限见[报告](../../testing/rust-migration/PLAYBACK-REGRESSION-REPORT.md)。
