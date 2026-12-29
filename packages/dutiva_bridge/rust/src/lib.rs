//! `dutiva_bridge` — the Flutter binding over `dutiva-core`.
#![allow(missing_docs, unsafe_code)] // generated FFI glue lives in this crate

pub mod api;

mod web_transport;

#[cfg(any(
    feature = "all-products",
    not(any(
        feature = "library",
        feature = "careers",
        feature = "press",
        feature = "sentinel",
        feature = "ops",
        feature = "hr",
        feature = "invest",
        feature = "wellness",
        feature = "economie"
    ))
))]
mod frb_generated;

// Library's product-only build carries only its generated surface (ADR-0031).
// `api/core.rs` still compiles during the migration and names `StreamSink`
// through the monolithic path, so expose the product glue under that name too.
#[cfg(all(feature = "library", not(feature = "all-products")))]
mod frb_generated_library;
#[cfg(all(feature = "library", not(feature = "all-products")))]
mod frb_generated {
    // The product facade reaches this glue through the monolithic module
    // path; whether items are also named locally depends on the feature.
    #[allow(unused_imports)]
    pub use crate::frb_generated_library::*;
}

// Careers' product-only build carries only its generated surface (ADR-0031).
#[cfg(all(feature = "careers", not(feature = "all-products")))]
mod frb_generated_careers;
#[cfg(all(feature = "careers", not(feature = "all-products")))]
mod frb_generated {
    // The product facade reaches this glue through the monolithic module
    // path; whether items are also named locally depends on the feature.
    #[allow(unused_imports)]
    pub use crate::frb_generated_careers::*;
}

// Press's product-only build carries only its generated surface (ADR-0031).
#[cfg(all(feature = "press", not(feature = "all-products")))]
mod frb_generated_press;
#[cfg(all(feature = "press", not(feature = "all-products")))]
mod frb_generated {
    // The product facade reaches this glue through the monolithic module
    // path; whether items are also named locally depends on the feature.
    #[allow(unused_imports)]
    pub use crate::frb_generated_press::*;
}

// Sentinel's product-only build carries only its generated surface (ADR-0031).
#[cfg(all(feature = "sentinel", not(feature = "all-products")))]
mod frb_generated_sentinel;
#[cfg(all(feature = "sentinel", not(feature = "all-products")))]
mod frb_generated {
    // The product facade reaches this glue through the monolithic module
    // path; whether items are also named locally depends on the feature.
    #[allow(unused_imports)]
    pub use crate::frb_generated_sentinel::*;
}

// Wellness's product-only build carries only its generated surface (ADR-0031).
#[cfg(all(feature = "wellness", not(feature = "all-products")))]
mod frb_generated_wellness;
#[cfg(all(feature = "wellness", not(feature = "all-products")))]
mod frb_generated {
    // The product facade reaches this glue through the monolithic module
    // path; whether items are also named locally depends on the feature.
    #[allow(unused_imports)]
    pub use crate::frb_generated_wellness::*;
}

// Invest's product-only build carries only its generated surface (ADR-0031).
#[cfg(all(feature = "invest", not(feature = "all-products")))]
mod frb_generated_invest;
#[cfg(all(feature = "invest", not(feature = "all-products")))]
mod frb_generated {
    // The product facade reaches this glue through the monolithic module
    // path; whether items are also named locally depends on the feature.
    #[allow(unused_imports)]
    pub use crate::frb_generated_invest::*;
}

// HR's product-only build carries only its generated surface (ADR-0031).
#[cfg(all(feature = "hr", not(feature = "all-products")))]
mod frb_generated_hr;
#[cfg(all(feature = "hr", not(feature = "all-products")))]
mod frb_generated {
    // The product facade reaches this glue through the monolithic module
    // path; whether items are also named locally depends on the feature.
    #[allow(unused_imports)]
    pub use crate::frb_generated_hr::*;
}

// Ops's product-only build carries only its generated surface (ADR-0031).
#[cfg(all(feature = "ops", not(feature = "all-products")))]
mod frb_generated_ops;
#[cfg(all(feature = "ops", not(feature = "all-products")))]
mod frb_generated {
    // The product facade reaches this glue through the monolithic module
    // path; whether items are also named locally depends on the feature.
    #[allow(unused_imports)]
    pub use crate::frb_generated_ops::*;
}

// Économie's product-only build carries only its generated surface (ADR-0031).
#[cfg(all(feature = "economie", not(feature = "all-products")))]
mod frb_generated_economie;
#[cfg(all(feature = "economie", not(feature = "all-products")))]
mod frb_generated {
    // The product facade reaches this glue through the monolithic module
    // path; whether items are also named locally depends on the feature.
    #[allow(unused_imports)]
    pub use crate::frb_generated_economie::*;
}
