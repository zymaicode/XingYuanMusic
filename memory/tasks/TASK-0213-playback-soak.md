# T-213 · 2026-12-30

长稳日志在测试包的 code_cache/xy_soak.log，不在 cache。测试在手机上独立运行，电脑端会话中断不影响它，接手时先查进程和日志，不要直接重装。只看 PASS 不够，须核对 state 字段确认后台阶段确实执行。该机 KEYCODE_SLEEP 未能熄屏，电源键有效，操作后用 dumpsys power 确认。见[真机报告](../../testing/rust-migration/SOAK-DEVICE-REPORT.md)。
