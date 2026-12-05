//! Facade records shared by `dutiva-core` and its binding adapters.
//!
//! These types carry data only. Domain rules stay in `dutiva-core`; binding
//! adapters mirror them with their own compile-checked remote-type support,
//! so this crate never depends on a binding generator.

pub mod agent;
pub mod assistant;
pub mod careers;
pub mod hr;
pub mod invest;
pub mod memory;
pub mod ops;
pub mod press;
pub mod sentinel;
pub mod shelf;
pub mod shelf_own;
pub mod wellness;
