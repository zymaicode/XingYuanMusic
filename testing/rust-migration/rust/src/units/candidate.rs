//! unit-003/004：同名归一化 + 同曲判定
//!
//! 对应 Dart：`xy_candidate_pool.dart` 的 `normalizedName` 与 `accepts`

/// 归一化歌名：
///   1. 小写
///   2. 去掉所有括号内容（() （） [] 【】）
///   3. 去掉所有空白
///
/// 与 Dart 版一致：正则 `[（(\[【].*?[)）\]】]` + `\s+`
pub fn normalized_name(name: &str) -> String {
    let lower = name.to_lowercase();
    let mut out = String::with_capacity(lower.len());
    let mut depth: i32 = 0;
    for ch in lower.chars() {
        match ch {
            '(' | '（' | '[' | '【' => {
                depth += 1;
            }
            ')' | '）' | ']' | '】' => {
                if depth > 0 {
                    depth -= 1;
                }
            }
            _ => {
                if depth == 0 && !ch.is_whitespace() {
                    out.push(ch);
                }
            }
        }
    }
    out
}

/// 歌手名拆分：按 `/`、`、`、`&`、`,`、`，` 分隔，取小写交集用。
pub fn singer_set(singer: &str) -> std::collections::HashSet<String> {
    singer
        .split(|c| matches!(c, '/' | '、' | '&' | ',' | '，'))
        .map(|s| s.trim().to_lowercase())
        .filter(|s| !s.is_empty())
        .collect()
}

/// 同曲判定。
///
/// 必须同时满足三条：
///   1. 归一化歌名完全相同
///   2. 歌手有交集
///   3. 时长差 <= 2 秒（任一方无时长则跳过）
pub fn accepts(
    a_name: &str,
    a_singer: &str,
    a_dur: Option<i64>,
    b_name: &str,
    b_singer: &str,
    b_dur: Option<i64>,
) -> bool {
    if normalized_name(a_name) != normalized_name(b_name) {
        return false;
    }
    let sa = singer_set(a_singer);
    let sb = singer_set(b_singer);
    if sa.intersection(&sb).next().is_none() {
        return false;
    }
    if let (Some(d1), Some(d2)) = (a_dur, b_dur) {
        if (d1 - d2).abs() > 2 {
            return false;
        }
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalize_basic() {
        assert_eq!(normalized_name("晴天"), "晴天");
        assert_eq!(normalized_name("Hello World"), "helloworld");
        assert_eq!(normalized_name("  Spaces  "), "spaces");
    }

    #[test]
    fn normalize_strips_brackets() {
        assert_eq!(normalized_name("晴天 (Live)"), "晴天");
        assert_eq!(normalized_name("晴天（Live）"), "晴天");
        assert_eq!(normalized_name("晴天 [Live]"), "晴天");
        assert_eq!(normalized_name("晴天【Live】"), "晴天");
    }

    #[test]
    fn accept_same_song() {
        assert!(accepts("晴天", "周杰伦", Some(269), "晴天", "周杰伦", Some(270)));
    }

    #[test]
    fn reject_duration_diff() {
        assert!(!accepts("晴天", "周杰伦", Some(269), "晴天", "周杰伦", Some(272)));
    }

    #[test]
    fn reject_different_singer() {
        assert!(!accepts("晴天", "周杰伦", Some(269), "晴天", "蔡依林", Some(269)));
    }

    #[test]
    fn accept_singer_overlap() {
        assert!(accepts("晴天", "周杰伦", Some(269), "晴天", "周杰伦/蔡依林", Some(269)));
    }

    #[test]
    fn accept_normalized_match() {
        assert!(accepts("晴天 (Live)", "周杰伦", Some(269), "晴天", "周杰伦", Some(269)));
    }

    #[test]
    fn accept_missing_duration() {
        assert!(accepts("晴天", "周杰伦", Some(269), "晴天", "周杰伦", None));
    }
}
