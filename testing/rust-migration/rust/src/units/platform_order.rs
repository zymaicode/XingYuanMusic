//! unit-002：平台排序
//!
//! 对应 Dart：`xy_platforms.dart` 的 `orderByHealth()`
//!
//! 规则：按健康分降序；同分保持原顺序（稳定排序）。

/// 全部平台（默认顺序）
pub const ALL_PLATFORMS: [&str; 5] = ["kg", "kw", "tx", "wy", "mg"];

/// 按健康分排序平台。
///
/// `score_of` 接收平台名，返回 0.0~1.0 的健康分。
///
/// 与 Dart 版一致：使用稳定排序，同分保持 [ALL_PLATFORMS] 的原始顺序。
pub fn order_by_health<F>(score_of: F) -> Vec<String>
where
    F: Fn(&str) -> f64,
{
    let mut list: Vec<(usize, &str)> = ALL_PLATFORMS.iter().copied().enumerate().collect();
    // 稳定排序：sort_by 在 Rust 中是稳定的
    list.sort_by(|a, b| {
        let sa = score_of(a.1);
        let sb = score_of(b.1);
        // 降序：b 与 a 比较
        sb.partial_cmp(&sa).unwrap_or(std::cmp::Ordering::Equal)
    });
    list.into_iter().map(|(_, p)| p.to_string()).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;

    fn make(scores: &[(&str, f64)]) -> HashMap<String, f64> {
        scores.iter().map(|(k, v)| (k.to_string(), *v)).collect()
    }

    #[test]
    fn sorts_by_score_desc() {
        let m = make(&[("kg", 0.9), ("kw", 0.5), ("tx", 0.7), ("wy", 0.3), ("mg", 0.1)]);
        let got = order_by_health(|p| *m.get(p).unwrap_or(&0.0));
        assert_eq!(got, vec!["kg", "tx", "kw", "wy", "mg"]);
    }

    #[test]
    fn second_case() {
        let m = make(&[("kg", 0.1), ("kw", 0.9), ("tx", 0.5), ("wy", 0.7), ("mg", 0.3)]);
        let got = order_by_health(|p| *m.get(p).unwrap_or(&0.0));
        assert_eq!(got, vec!["kw", "wy", "tx", "mg", "kg"]);
    }

    #[test]
    fn equal_scores_keep_original_order() {
        let got = order_by_health(|_| 0.5);
        assert_eq!(got, vec!["kg", "kw", "tx", "wy", "mg"]);
    }
}
