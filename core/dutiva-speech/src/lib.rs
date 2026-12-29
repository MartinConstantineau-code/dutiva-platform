//! Mira's voice on the member's own device
//! ([ADR-0004](../../../docs/archive/adr/0004-voice-sources.md), decision 6, and
//! the 2026-11-13 amendment): Pocket TTS (Kyutai) first, English first,
//! natively on Android and iOS, behind the `local-voice` feature, and in
//! a browser, behind `web-voice` (the same model, stepped by a worker).
//!
//! The crate depends on `dutiva-core` — the rules it answers to —
//! never the reverse: `dutiva-core` keeps no model runtime, platform
//! SDK or binding generator, and Wear OS never builds this crate.
//!
//! One sentence in, one [`dutiva_core::speech::SpeechPart`] out: 24 kHz
//! PCM16 mono and a version-1 speech track (its times estimated, scaled
//! to the real audio, its envelope and onset measured from it) in the
//! engine's voice — `june-pocket@1`, never `june@1`: two engines are
//! two voices until a listening test pairs them.
//!
//! Privacy (ADR-0003, amended): a sentence exists for the call alone —
//! nothing spoken is written to disk, logs, crash reports, analytics or
//! caches. The model weights and the voice state are the product's own
//! files, checked by hash before use, stored only in app-private data.

// Pinned to the version `ptts` uses (its tensors cross the boundary),
// not used by name here: named so Cargo counts it as used.
use xn as _;

pub mod approved;
pub mod ending;
pub mod engine;
pub mod files;
#[cfg(any(feature = "local-voice", feature = "web-voice"))]
mod gate;
#[cfg(any(feature = "local-voice", feature = "web-voice"))]
mod part;
#[cfg(feature = "local-voice")]
mod pocket;
mod text;
mod track;
#[cfg(feature = "web-voice")]
mod web;

pub use ending::{
    ENDING, Ending, FADE_MS, FRAMES_AFTER_EOS, PAD_MS, SOUND_LEVEL, finish_ending,
    finish_ending_with, last_sound_ms,
};
pub use engine::{Engine, Generation, SpeakOutcome, SpeechError};
pub use files::{CheckedAssets, CheckedFile, VoiceAssets};
#[cfg(any(feature = "local-voice", feature = "web-voice"))]
pub use gate::FitGate;
#[cfg(feature = "local-voice")]
pub use pocket::PocketEngine;
pub use text::{engine_text, engine_text_full};
pub use track::build_track;
#[cfg(feature = "web-voice")]
pub use web::{WebAssets, WebEngine};

/// The voice Pocket's June speaks with: `june-pocket@1` — a different
/// voice than `june@1` (Chatterbox's) until a listening test pairs them
/// (ADR-0004 amendment, rule 3).
pub const JUNE_POCKET: &str = "june-pocket@1";

/// The engine's output rate: Pocket TTS yields 24 kHz mono.
pub const SAMPLE_RATE: u32 = 24_000;
