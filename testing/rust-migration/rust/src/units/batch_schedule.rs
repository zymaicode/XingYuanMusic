//! unit-007：批调度（分批划分纯逻辑）
//!
//! 对应 Dart：`xy_scheduler.dart` 的批次划分部分
//!
//! ## 为什么只迁「划分」不迁「并发」
//!
//! Dart 版的并发抢答依赖 `Completer` + `Future.any`，是 Dart 事件循环的产物。
//! Rust 侧的并发（tokio）与 Dart 语义不同，强行迁移无法做到逐字节等价。
//!
//! 所以本单元只迁**纯逻辑部分**：
//!   - 按健康分过滤（毒源、冷却）
//!   - 按批大小切分
//!
//! 真正的并发调度留在 Dart 侧。

/// 候选的调度视图（只含调度需要的字段）
#[derive(Debug, Clone, PartialEq)]
pub struct CandidateView {
    /// 源名，如 "huibq"
    pub source: String,
    /// 平台，如 "kg"
    pub platform: String,
    /// 健康分 0.0~1.0
    pub score: f64,
}

/// 分批结果
#[derive(Debug, Clone, PartialEq)]
pub struct BatchPlan {
    /// 被跳过的（毒源或冷却），格式 "source/platform:reason"
    pub skipped: Vec<String>,
    /// 分批后的候选（每批最多 batch_size 个）
    pub batches: Vec<Vec<CandidateView>>,
}

/// 规划批次。
///
/// 与 Dart 版一致：
///   1. 过滤毒源（is_poisoned）
///   2. 过滤冷却中（is_cooling）
///   3. 按健康分降序（稳定排序，同分保持原顺序）
///   4. 按 batch_size 切分
///
/// `is_poisoned` / `is_cooling` 接收 (source, platform) 返回是否命中。
pub fn plan_batches<P, C>(
    candidates: Vec<CandidateView>,
    batch_size: usize,
    mut is_poisoned: P,
    mut is_cooling: C,
) -> BatchPlan
where
    P: FnMut(&str) -> bool,
    C: FnMut(&str, &str) -> bool,
{
    let mut skipped = Vec::new();
    let mut usable: Vec<(usize, CandidateView)> = Vec::new();

    for (idx, c) in candidates.into_iter().enumerate() {
        if is_poisoned(&c.source) {
            skipped.push(format!("{}/{}:poisoned", c.source, c.platform));
            continue;
        }
        if is_cooling(&c.source, &c.platform) {
            skipped.push(format!("{}/{}:cooling", c.source, c.platform));
            continue;
        }
        usable.push((idx, c));
    }

    // 稳定排序：分数降序，同分保持原索引
    usable.sort_by(|a, b| {
        b.1.score
            .partial_cmp(&a.1.score)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then(a.0.cmp(&b.0))
    });

    let sorted: Vec<CandidateView> = usable.into_iter().map(|(_, c)| c).collect();

    let mut batches = Vec::new();
    if batch_size > 0 {
        let mut i = 0;
        while i < sorted.len() {
            let end = (i + batch_size).min(sorted.len());
            batches.push(sorted[i..end].to_vec());
            i = end;
        }
    }

    BatchPlan { skipped, batches }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn cv(s: &str, p: &str, score: f64) -> CandidateView {
        CandidateView {
            source: s.to_string(),
            platform: p.to_string(),
            score,
        }
    }

    #[test]
    fn splits_into_batches_of_4() {
        let cands = vec![
            cv("a", "kg", 1.0), cv("b", "kg", 0.9), cv("c", "kg", 0.8),
            cv("d", "kg", 0.7), cv("e", "kg", 0.6), cv("f", "kg", 0.5),
        ];
        let plan = plan_batches(cands, 4, |_| false, |_, _| false);
        assert_eq!(plan.batches.len(), 2);
        assert_eq!(plan.batches[0].len(), 4);
        assert_eq!(plan.batches[1].len(), 2);
    }

    #[test]
    fn sorts_by_score_desc() {
        let cands = vec![cv("a", "kg", 0.3), cv("b", "kg", 0.9), cv("c", "kg", 0.6)];
        let plan = plan_batches(cands, 4, |_| false, |_, _| false);
        assert_eq!(plan.batches[0][0].source, "b");
        assert_eq!(plan.batches[0][1].source, "c");
        assert_eq!(plan.batches[0][2].source, "a");
    }

    #[test]
    fn skips_poisoned() {
        let cands = vec![cv("bad", "kg", 1.0), cv("good", "kg", 0.5)];
        let plan = plan_batches(cands, 4, |s| s == "bad", |_, _| false);
        assert_eq!(plan.skipped, vec!["bad/kg:poisoned"]);
        assert_eq!(plan.batches[0].len(), 1);
        assert_eq!(plan.batches[0][0].source, "good");
    }

    #[test]
    fn skips_cooling() {
        let cands = vec![cv("x", "kg", 1.0), cv("x", "kw", 0.9)];
        let plan = plan_batches(cands, 4, |_| false, |s, p| s == "x" && p == "kg");
        assert_eq!(plan.skipped, vec!["x/kg:cooling"]);
        assert_eq!(plan.batches[0][0].platform, "kw");
    }

    #[test]
    fn equal_scores_keep_original_order() {
        let cands = vec![cv("a", "kg", 0.5), cv("b", "kg", 0.5), cv("c", "kg", 0.5)];
        let plan = plan_batches(cands, 4, |_| false, |_, _| false);
        assert_eq!(plan.batches[0][0].source, "a");
        assert_eq!(plan.batches[0][1].source, "b");
        assert_eq!(plan.batches[0][2].source, "c");
    }

    #[test]
    fn empty_input() {
        let plan = plan_batches(vec![], 4, |_| false, |_, _| false);
        assert!(plan.batches.is_empty());
        assert!(plan.skipped.is_empty());
    }

    #[test]
    fn all_filtered_out() {
        let cands = vec![cv("a", "kg", 1.0), cv("b", "kg", 0.9)];
        let plan = plan_batches(cands, 4, |_| true, |_, _| false);
        assert!(plan.batches.is_empty());
        assert_eq!(plan.skipped.len(), 2);
    }
}
