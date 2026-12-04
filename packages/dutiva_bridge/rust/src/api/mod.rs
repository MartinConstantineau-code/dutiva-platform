//! Everything under `api` becomes Dart. Keep it a thin adapter: types that
//! translate well, no logic of its own.

pub mod core;

#[cfg(feature = "library")]
pub mod library;
