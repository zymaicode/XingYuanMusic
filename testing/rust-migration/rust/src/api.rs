//! flutter_rust_bridge 暴露面
//!
//! 只暴露「无状态纯函数 + 可序列化结构」，不暴露内部状态机。
//! 状态机（HealthMatrix）由 Dart 侧持有快照传进来，Rust 做纯计算。
//!
//! 这样设计的好处：
//!   1. Rust 不需要维护跨进程状态，无并发问题
//!   2. 每次调用都是纯函数，天然符合 ADR-003 的逐字节等价
//!   3. kill switch 切换时两边状态天然一致

use crate::units::{
    candidate, health_score, platform_order, quality_fallback,
};

// ---------- unit-001：音质降级 ----------

/// 给定请求音质，返回降级链。
pub fn qf_quality_fallback(requested: String) -> Vec<String> {
    quality_fallback::quality_fallback(&requested)
}

// ---------- unit-002：平台排序 ----------

/// 按健康分排序平台（稳定排序）。
///
/// `scores` 与 `ALL_PLATFORMS` 一一对应。
pub fn qf_order_platforms(scores: Vec<f64>) -> Vec<String> {
    // 先把平台与分数配好，避免闭包捕获可变状态
    let pairs: Vec<(&str, f64)> = platform_order::ALL_PLATFORMS
        .iter()
        .enumerate()
        .map(|(i, p)| (*p, scores.get(i).copied().unwrap_or(0.0)))
        .collect();
    let lookup: std::collections::HashMap<&str, f64> = pairs.into_iter().collect();
    platform_order::order_by_health(|p| *lookup.get(p).unwrap_or(&0.0))
}

// ---------- unit-003/004：归一化与同曲判定 ----------

/// 归一化歌名（去括号、去空白、小写）。
pub fn qf_normalized_name(name: String) -> String {
    candidate::normalized_name(&name)
}

/// 同曲判定。
pub fn qf_accepts(
    a_name: String,
    a_singer: String,
    a_dur: Option<i64>,
    b_name: String,
    b_singer: String,
    b_dur: Option<i64>,
) -> bool {
    candidate::accepts(&a_name, &a_singer, a_dur, &b_name, &b_singer, b_dur)
}

// ---------- unit-005：健康度评分 ----------

/// 健康度评分。
///
/// 参数全显式传入，不使用系统时钟。
pub fn qf_health_score(
    ok: i64,
    fail: i64,
    avg_latency_ms: i64,
    last_fail_ms: Option<i64>,
    is_poisoned: bool,
    is_cooling: bool,
    now_ms: i64,
) -> f64 {
    let snap = health_score::CellSnapshot {
        ok,
        fail,
        avg_latency_ms,
        last_fail_ms,
    };
    health_score::health_score(Some(&snap), is_poisoned, is_cooling, now_ms)
}
