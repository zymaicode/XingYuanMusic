# T-210 至 T-212 · 2026-12-30

独立 Android 音频测试应与 audio_service_io.dart 保持相同焦点策略。just_audio 默认自动激活会与 Media3 抢占焦点，首次测试立即暂停，按正式配置复测通过。原生轨道信息须防切歌迟到回写。见[真机报告](../../testing/rust-migration/COORDINATION-DEVICE-REPORT.md)。
