//! XY Music 治理层 Rust 实现
//!
//! 迁移范围见 ../DECISIONS.md ADR-001：
//!   仅自研治理层，不含 UI 与落雪 JS 内核。
//!
//! 等价标准见 ADR-003：逐字节一致，不放宽容差。

pub mod units;

// 便捷重导出（供 bin 与外部调用）
pub use units::candidate::{accepts, normalized_name, singer_set};
pub use units::platform_order::{order_by_health, ALL_PLATFORMS};
pub use units::quality_fallback::quality_fallback;
