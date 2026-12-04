//! XY Music 治理层 Rust 实现

pub mod api;
pub mod ffi;
pub mod units;

pub use units::batch_schedule::{plan_batches, BatchPlan, CandidateView};
pub use units::candidate::{accepts, normalized_name, singer_set};
pub use units::health_matrix::{HealthMatrix, COOLDOWN_MS, POISON_AFTER_TIMEOUTS};
pub use units::health_score::{health_score, CellSnapshot};
pub use units::platform_order::{order_by_health, ALL_PLATFORMS};
pub use units::quality_fallback::quality_fallback;
