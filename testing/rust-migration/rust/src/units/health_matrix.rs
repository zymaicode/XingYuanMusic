//! unit-006：健康度矩阵（有状态）
//!
//! 对应 Dart：`xy_health_matrix.dart` 的 XyHealthMatrix
//!
//! ## 状态迁移规则（与 Dart 逐条对应）
//!
//! ```
//! record_ok:   consecutiveTimeouts = 0, openUntil = None, ok++
//! record_fail(reason):
//!   fail++
//!   reason == "timeout" -> consecutiveTimeouts++
//!                          若 >= 3 -> openUntil = now + 10min
//!   其他                -> consecutiveTimeouts = 0
//! ```
//!
//! ## 时间处理
//!
//! 所有涉及时间的方法都要求传入 `now_ms`，不用系统时钟（ADR-003）。

use std::collections::HashMap;

/// 连续超时阈值（与 Dart 一致）
pub const POISON_AFTER_TIMEOUTS: i32 = 3;

/// 冷却时长（毫秒）：10 分钟
pub const COOLDOWN_MS: i64 = 10 * 60 * 1000;

/// 延迟样本上限
const MAX_SAMPLES: usize = 20;

#[derive(Debug, Clone, Default)]
pub struct Cell {
    pub ok: i64,
    pub fail: i64,
    pub consecutive_timeouts: i32,
    pub latencies: Vec<i64>,
    pub last_fail_ms: Option<i64>,
    pub last_fail_reason: Option<String>,
    pub open_until_ms: Option<i64>,
}

impl Cell {
    pub fn total(&self) -> i64 {
        self.ok + self.fail
    }

    /// 平均延迟（整数除法，与 Dart 的 ~/ 一致）
    pub fn avg_latency_ms(&self) -> i64 {
        if self.latencies.is_empty() {
            return 0;
        }
        let sum: i64 = self.latencies.iter().sum();
        sum / self.latencies.len() as i64
    }
}

#[derive(Debug, Clone, Default)]
pub struct HealthMatrix {
    /// 键："source|platform"
    cells: HashMap<String, Cell>,
    poisoned: Vec<String>,
}

impl HealthMatrix {
    pub fn new() -> Self {
        Self::default()
    }

    fn key(source: &str, platform: &str) -> String {
        format!("{}|{}", source, platform)
    }

    pub fn record_ok(&mut self, source: &str, platform: &str, latency_ms: i64) {
        let c = self
            .cells
            .entry(Self::key(source, platform))
            .or_default();
        c.consecutive_timeouts = 0;
        c.open_until_ms = None;
        c.ok += 1;
        c.latencies.push(latency_ms);
        while c.latencies.len() > MAX_SAMPLES {
            c.latencies.remove(0);
        }
    }

    pub fn record_fail(
        &mut self,
        source: &str,
        platform: &str,
        reason: &str,
        now_ms: i64,
    ) {
        let c = self
            .cells
            .entry(Self::key(source, platform))
            .or_default();
        c.fail += 1;
        c.last_fail_ms = Some(now_ms);
        c.last_fail_reason = Some(reason.to_string());

        if reason == "timeout" {
            c.consecutive_timeouts += 1;
            if c.consecutive_timeouts >= POISON_AFTER_TIMEOUTS {
                c.open_until_ms = Some(now_ms + COOLDOWN_MS);
            }
        } else {
            c.consecutive_timeouts = 0;
        }
    }

    pub fn is_poisoned(&self, source: &str) -> bool {
        self.poisoned.iter().any(|s| s == source)
    }

    pub fn clear_poison(&mut self, source: &str) {
        self.poisoned.retain(|s| s != source);
    }

    /// 是否处于冷却中。冷却过期会自动清除标记。
    pub fn is_cooling(&mut self, source: &str, platform: &str, now_ms: i64) -> bool {
        let k = Self::key(source, platform);
        let c = match self.cells.get_mut(&k) {
            Some(c) => c,
            None => return false,
        };
        match c.open_until_ms {
            None => false,
            Some(until) => {
                if now_ms < until {
                    true
                } else {
                    c.open_until_ms = None;
                    false
                }
            }
        }
    }

    pub fn cell(&self, source: &str, platform: &str) -> Option<&Cell> {
        self.cells.get(&Self::key(source, platform))
    }

    /// 计算健康分（委托 unit-005）
    pub fn score(&mut self, source: &str, platform: &str, now_ms: i64) -> f64 {
        let poisoned = self.is_poisoned(source);
        let cooling = self.is_cooling(source, platform, now_ms);
        let snap = self.cell(source, platform).map(|c| super::health_score::CellSnapshot {
            ok: c.ok,
            fail: c.fail,
            avg_latency_ms: c.avg_latency_ms(),
            last_fail_ms: c.last_fail_ms,
        });
        super::health_score::health_score(snap.as_ref(), poisoned, cooling, now_ms)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const NOW: i64 = 1_000_000_000_000;

    #[test]
    fn new_matrix_is_empty() {
        let m = HealthMatrix::new();
        assert!(m.cell("huibq", "kg").is_none());
    }

    #[test]
    fn record_ok_accumulates() {
        let mut m = HealthMatrix::new();
        for i in 0..5 {
            m.record_ok("huibq", "kg", 1000 + i);
        }
        let c = m.cell("huibq", "kg").unwrap();
        assert_eq!(c.ok, 5);
        assert_eq!(c.total(), 5);
    }

    #[test]
    fn three_timeouts_trigger_cooldown() {
        let mut m = HealthMatrix::new();
        for _ in 0..3 {
            m.record_fail("changqing", "kg", "timeout", NOW);
        }
        assert!(m.is_cooling("changqing", "kg", NOW));
    }

    #[test]
    fn two_timeouts_no_cooldown() {
        let mut m = HealthMatrix::new();
        for _ in 0..2 {
            m.record_fail("x", "kg", "timeout", NOW);
        }
        assert!(!m.is_cooling("x", "kg", NOW));
    }

    #[test]
    fn cooldown_expires() {
        let mut m = HealthMatrix::new();
        for _ in 0..3 {
            m.record_fail("x", "kg", "timeout", NOW);
        }
        assert!(m.is_cooling("x", "kg", NOW));
        // 10 分钟后
        assert!(!m.is_cooling("x", "kg", NOW + COOLDOWN_MS));
    }

    #[test]
    fn success_resets_timeout_counter() {
        let mut m = HealthMatrix::new();
        m.record_fail("x", "kg", "timeout", NOW);
        m.record_fail("x", "kg", "timeout", NOW);
        m.record_ok("x", "kg", 500);
        m.record_fail("x", "kg", "timeout", NOW);
        // 计数被成功重置，所以只有 1 次 -> 不冷却
        assert!(!m.is_cooling("x", "kg", NOW));
    }

    #[test]
    fn non_timeout_fail_resets_counter() {
        let mut m = HealthMatrix::new();
        m.record_fail("x", "kg", "timeout", NOW);
        m.record_fail("x", "kg", "timeout", NOW);
        m.record_fail("x", "kg", "http_500", NOW); // 非超时，重置
        m.record_fail("x", "kg", "timeout", NOW);
        assert!(!m.is_cooling("x", "kg", NOW));
    }

    #[test]
    fn latencies_capped_at_20() {
        let mut m = HealthMatrix::new();
        for i in 0..30 {
            m.record_ok("x", "kg", i as i64);
        }
        let c = m.cell("x", "kg").unwrap();
        assert_eq!(c.latencies.len(), 20);
        // 保留最后 20 个：10..29
        assert_eq!(c.latencies[0], 10);
        assert_eq!(c.latencies[19], 29);
    }

    #[test]
    fn avg_latency_integer_division() {
        let mut m = HealthMatrix::new();
        m.record_ok("x", "kg", 1000);
        m.record_ok("x", "kg", 1001);
        // (1000+1001)/2 = 1000.5 -> 整数除法 1000
        assert_eq!(m.cell("x", "kg").unwrap().avg_latency_ms(), 1000);
    }
}
