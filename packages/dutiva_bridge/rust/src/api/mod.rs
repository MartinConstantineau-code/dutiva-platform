//! Everything under `api` becomes Dart. Keep it a thin adapter: types that
//! translate well, no logic of its own.

pub mod core;

#[cfg(feature = "invest")]
pub mod invest;

#[cfg(feature = "wellness")]
pub mod wellness;

#[cfg(feature = "library")]
pub mod library;

#[cfg(feature = "careers")]
pub mod careers;

#[cfg(feature = "press")]
pub mod press;

#[cfg(feature = "sentinel")]
pub mod sentinel;

#[cfg(feature = "ops")]
pub mod ops;

#[cfg(feature = "hr")]
pub mod hr;

#[cfg(feature = "economie")]
pub mod economie;

#[cfg(feature = "wellness")]
pub mod wellness_voice;
