//! unit-001：音质降级链
//!
//! 对应 Dart：`xy_playback_bridge.dart` 的 `qualityFallback()`
//!
//! 规则：从请求档位开始，按固定链向后降级。
//! 未知档位一律回退到 128k。

/// 降级链（顺序即优先级）
const CHAIN: [&str; 4] = ["flac24bit", "flac", "320k", "128k"];

/// 给定请求音质，返回降级链（含自身）。
///
/// 与 Dart 版逐字节一致：
/// - 精确匹配（大小写敏感）
/// - 不匹配则返回 ["128k"]
pub fn quality_fallback(requested: &str) -> Vec<String> {
    match CHAIN.iter().position(|&q| q == requested) {
        Some(idx) => CHAIN[idx..].iter().map(|s| s.to_string()).collect(),
        None => vec!["128k".to_string()],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flac24bit_degrades_to_all() {
        assert_eq!(
            quality_fallback("flac24bit"),
            vec!["flac24bit", "flac", "320k", "128k"]
        );
    }

    #[test]
    fn flac_degrades_to_three() {
        assert_eq!(quality_fallback("flac"), vec!["flac", "320k", "128k"]);
    }

    #[test]
    fn k320_degrades_to_two() {
        assert_eq!(quality_fallback("320k"), vec!["320k", "128k"]);
    }

    #[test]
    fn k128_stays() {
        assert_eq!(quality_fallback("128k"), vec!["128k"]);
    }

    #[test]
    fn unknown_falls_back_to_128k() {
        assert_eq!(quality_fallback("unknown"), vec!["128k"]);
        assert_eq!(quality_fallback(""), vec!["128k"]);
        assert_eq!(quality_fallback("hires"), vec!["128k"]);
    }

    #[test]
    fn case_sensitive() {
        // Dart 版是精确匹配，大写不匹配 -> 回退 128k
        assert_eq!(quality_fallback("FLAC24BIT"), vec!["128k"]);
    }
}
