//! unit-005：健康度评分
//!
//! 对应 Dart：`xy_health_matrix.dart` 的 `score()`
//!
//! ## 关键：时间衰减不可用 `now()`
//!
//! Dart 版用 `DateTime.now()` 判断「最近 5 分钟内失败」。
//! 如果 Rust 也调 `now()`，两边时间点不同会产生差异，违背 ADR-003。
//!
//! 所以 Rust 版**要求传入当前时间戳**（毫秒），由调用方保证一致。

/// 单格健康数据（对应 Dart 的 _Cell 里评分相关字段）
#[derive(Debug, Clone, Default)]
pub struct CellSnapshot {
    /// 成功次数
    pub ok: i64,
    /// 失败次数
    pub fail: i64,
    /// 平均延迟（毫秒），0 表示无数据
    pub avg_latency_ms: i64,
    /// 最后失败时间（Unix 毫秒），None 表示从未失败
    pub last_fail_ms: Option<i64>,
}

impl CellSnapshot {
    pub fn total(&self) -> i64 {
        self.ok + self.fail
    }
}

/// 计算健康分（0.0 ~ 1.0）
///
/// `now_ms` 是当前时间（Unix 毫秒），由调用方传入以保证与 Dart 一致。
///
/// 与 Dart 版逐条对应：
///   1. 毒源 -> 0
///   2. 冷却中 -> 0
///   3. 无数据 -> 0.5
///   4. successRate * 0.7 + latencyScore * 0.3
///   5. 最近 5 分钟失败 -> × 0.8
///   6. clamp(0, 1)
pub fn health_score(
    cell: Option<&CellSnapshot>,
    is_poisoned: bool,
    is_cooling: bool,
    now_ms: i64,
) -> f64 {
    if is_poisoned {
        return 0.0;
    }
    if is_cooling {
        return 0.0;
    }
    let c = match cell {
        Some(c) if c.total() > 0 => c,
        _ => return 0.5,
    };

    let success_rate = c.ok as f64 / c.total() as f64;

    let avg = c.avg_latency_ms;
    let latency_score = if avg <= 0 {
        0.5
    } else {
        (1.0 - ((avg as f64 - 1000.0) / 9000.0)).clamp(0.0, 1.0)
    };

    let mut s = success_rate * 0.7 + latency_score * 0.3;

    if let Some(lf) = c.last_fail_ms {
        let diff_ms = now_ms - lf;
        // 5 分钟 = 300000 毫秒
        if diff_ms >= 0 && diff_ms < 300_000 {
            s *= 0.8;
        }
    }

    s.clamp(0.0, 1.0)
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOW: i64 = 1_000_000_000_000;

    #[test]
    fn poisoned_returns_zero() {
        let c = CellSnapshot { ok: 48, fail: 3, ..Default::default() };
        assert_eq!(health_score(Some(&c), true, false, NOW), 0.0);
    }

    #[test]
    fn cooling_returns_zero() {
        let c = CellSnapshot { ok: 48, fail: 3, ..Default::default() };
        assert_eq!(health_score(Some(&c), false, true, NOW), 0.0);
    }

    #[test]
    fn no_data_returns_half() {
        assert_eq!(health_score(None, false, false, NOW), 0.5);
        let empty = CellSnapshot::default();
        assert_eq!(health_score(Some(&empty), false, false, NOW), 0.5);
    }

    #[test]
    fn perfect_score() {
        // 100% 成功率 + 延迟 < 1s（满足条件时 latency_score = 1.0）
        // 但 avg<=0 时 latency_score 固定 0.5，所以要给一个真实延迟
        let c = CellSnapshot {
            ok: 10,
            fail: 0,
            avg_latency_ms: 500,
            last_fail_ms: None,
        };
        let s = health_score(Some(&c), false, false, NOW);
        // successRate=1.0, latencyScore = 1-(500-1000)/9000 = 1.0555... -> clamp 1.0
        // s = 1.0*0.7 + 1.0*0.3 = 1.0
        assert!((s - 1.0).abs() < 1e-9, "got {}", s);
    }

    #[test]
    fn recent_fail_decays() {
        let c = CellSnapshot {
            ok: 10,
            fail: 0,
            avg_latency_ms: 500,
            last_fail_ms: Some(NOW - 60_000), // 1 分钟前
        };
        let s = health_score(Some(&c), false, false, NOW);
        assert!((s - 0.8).abs() < 1e-9, "got {}", s);
    }

    #[test]
    fn old_fail_no_decay() {
        let c = CellSnapshot {
            ok: 10,
            fail: 0,
            avg_latency_ms: 500,
            last_fail_ms: Some(NOW - 600_000), // 10 分钟前
        };
        let s = health_score(Some(&c), false, false, NOW);
        assert!((s - 1.0).abs() < 1e-9, "got {}", s);
    }

    #[test]
    fn high_latency_lowers_score() {
        // avg = 10000ms -> latencyScore = 1 - 9000/9000 = 0
        let c = CellSnapshot {
            ok: 10,
            fail: 0,
            avg_latency_ms: 10000,
            last_fail_ms: None,
        };
        let s = health_score(Some(&c), false, false, NOW);
        assert!((s - 0.7).abs() < 1e-9, "got {}", s);
    }

    #[test]
    fn partial_success() {
        let c = CellSnapshot {
            ok: 7,
            fail: 3,
            avg_latency_ms: 5500, // latencyScore = 1-(4500/9000)=0.5
            last_fail_ms: None,
        };
        let s = health_score(Some(&c), false, false, NOW);
        // 0.7*0.7 + 0.5*0.3 = 0.49 + 0.15 = 0.64
        assert!((s - 0.64).abs() < 1e-9, "got {}", s);
    }
}
