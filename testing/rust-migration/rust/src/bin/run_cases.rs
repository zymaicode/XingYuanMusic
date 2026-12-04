//! 用例执行器：读 JSON 用例，输出 Rust 侧结果（供逐字节对照）
use std::env;
use xy_governance::*;

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() < 2 {
        eprintln!("用法: run_cases <unit>");
        return;
    }
    match args[1].as_str() {
        "unit-001" => run_unit_001(),
        "unit-002" => run_unit_002(),
        "unit-003" => run_unit_003(),
        other => eprintln!("未知单元: {}", other),
    }
}

fn run_unit_001() {
    let cases = vec![
        "flac24bit", "flac", "320k", "128k", "unknown", "", "FLAC24BIT", "hires",
    ];
    for c in cases {
        let r = quality_fallback(c);
        println!("{}\t{}", c, r.join(","));
    }
}

fn run_unit_002() {
    // 三个固定用例，与 cases/unit-002-platform-order.json 对应
    let sets = vec![
        vec![("kg", 0.9), ("kw", 0.5), ("tx", 0.7), ("wy", 0.3), ("mg", 0.1)],
        vec![("kg", 0.1), ("kw", 0.9), ("tx", 0.5), ("wy", 0.7), ("mg", 0.3)],
        vec![("kg", 0.5), ("kw", 0.5), ("tx", 0.5), ("wy", 0.5), ("mg", 0.5)],
    ];
    for (i, s) in sets.iter().enumerate() {
        let m: std::collections::HashMap<&str, f64> = s.iter().copied().collect();
        let r = order_by_health(|p| *m.get(p).unwrap_or(&0.0));
        println!("{}\t{}", i, r.join(","));
    }
}

fn run_unit_003() {
    let names = vec![
        "晴天",
        "晴天 (Live)",
        "晴天（Live）",
        "晴天 [Live]",
        "晴天【Live】",
        "Hello World",
        "  Spaces  ",
    ];
    for n in names {
        println!("{}\t{}", n, normalized_name(n));
    }
}
