//! `dutiva_bridge` — the Flutter binding over `dutiva-core`.
#![allow(missing_docs, unsafe_code)] // generated FFI glue lives in this crate

pub mod api;

#[cfg(not(all(feature = "library", not(feature = "all-products"))))]
mod frb_generated;

// Library's product-only build carries only its generated surface (ADR-0031).
// `api/core.rs` still compiles during the migration and names `StreamSink`
// through the monolithic path, so expose the product glue under that name too.
#[cfg(all(feature = "library", not(feature = "all-products")))]
mod frb_generated_library;
#[cfg(all(feature = "library", not(feature = "all-products")))]
mod frb_generated {
    pub use crate::frb_generated_library::*;
}
