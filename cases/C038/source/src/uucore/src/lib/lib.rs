mod features; // feature-gated code modules

#[cfg(target_os = "linux")]
pub use crate::features::safe_traversal;
