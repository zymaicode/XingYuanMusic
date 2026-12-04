//! 跨语言对照：输出所有单元的结果，供 Dart 侧比对
use xy_governance::api::*;

fn main() {
    println!("# unit-001 quality_fallback");
    for q in ["flac24bit", "flac", "320k", "128k", "unknown", "", "FLAC24BIT", "hires"] {
        println!("{}\t{}", q, qf_quality_fallback(q.to_string()).join(","));
    }

    println!("# unit-002 order_platforms");
    let score_sets = vec![
        vec![0.9, 0.5, 0.7, 0.3, 0.1],
        vec![0.1, 0.9, 0.5, 0.7, 0.3],
        vec![0.5, 0.5, 0.5, 0.5, 0.5],
    ];
    for (i, s) in score_sets.iter().enumerate() {
        println!("{}\t{}", i, qf_order_platforms(s.clone()).join(","));
    }

    println!("# unit-003 normalized_name");
    for n in ["晴天", "晴天 (Live)", "晴天（Live）", "晴天 [Live]", "晴天【Live】", "Hello World", "  Spaces  "] {
        println!("{}\t{}", n, qf_normalized_name(n.to_string()));
    }

    println!("# unit-004 accepts");
    let cases = vec![
        ("晴天", "周杰伦", Some(269i64), "晴天", "周杰伦", Some(270i64), true),
        ("晴天", "周杰伦", Some(269), "晴天", "周杰伦", Some(272), false),
        ("晴天", "周杰伦", Some(269), "晴天", "蔡依林", Some(269), false),
        ("晴天", "周杰伦", Some(269), "晴天", "周杰伦/蔡依林", Some(269), true),
        ("晴天 (Live)", "周杰伦", Some(269), "晴天", "周杰伦", Some(269), true),
        ("晴天", "周杰伦", Some(269), "晴天", "周杰伦", None, true),
    ];
    for (i, c) in cases.iter().enumerate() {
        let r = qf_accepts(c.0.into(), c.1.into(), c.2, c.3.into(), c.4.into(), c.5);
        println!("{}\t{}\t{}", i, r, c.6);
    }

    println!("# unit-005 health_score");
    const NOW: i64 = 1_000_000_000_000;
    let hs = vec![
        (0i64, 0i64, 0i64, None::<i64>, false, false, "no_data"),
        (10, 0, 500, None, false, false, "perfect"),
        (10, 0, 500, Some(NOW - 60_000), false, false, "recent_fail"),
        (10, 0, 500, Some(NOW - 600_000), false, false, "old_fail"),
        (10, 0, 10000, None, false, false, "high_latency"),
        (7, 3, 5500, None, false, false, "partial"),
        (48, 3, 1500, None, true, false, "poisoned"),
        (48, 3, 1500, None, false, true, "cooling"),
    ];
    for h in hs {
        let s = qf_health_score(h.0, h.1, h.2, h.3, h.4, h.5, NOW);
        println!("{}\t{}", h.6, format!("{:.10}", s));
    }
}
