//! The engine's surface: one sentence in, one [`SpeechPart`] out, in
//! June's voice on the device. The model runtime lands behind
//! `local-voice` — pinned `ptts` (Gradium's `xn-ptts`, MIT OR Apache-2.0)
//! at the revision Kyutai's own Rust CLI uses; the shapes below compile
//! and hold the rules everywhere.
//!
//! Refusals are typed, never silent: a language the engine has no voice
//! for, a safety reply (the core never routes one here — this is the
//! backstop), a sentence that is empty or too long, concurrent use, a
//! cancelled run, a missing or unverifiable asset.

use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};

use dutiva_core::speech::SpeechPart;

/// Why the engine would not, or could not, speak.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SpeechError {
    /// The language has no voice on this engine (French waits for a
    /// native voice — ADR-0004 amendment, rule 5). Carries the tag.
    UnsupportedLang(String),
    /// A reply the server marked `safety` was handed to a generated
    /// voice. The core's `line_source` never routes one here; the engine
    /// refuses anyway — the rule does not rest on a caller.
    SafetyMarked,
    /// Nothing to say after `spoken_text`: empty or whitespace.
    NothingToSay,
    /// Over the service's own text cap (`MAX_SPEAK_CHARS`).
    TooLong,
    /// The model or voice state is not installed where it was looked for.
    MissingAsset(String),
    /// An installed asset failed its hash check before use.
    AssetHash(String),
    /// The voice the caller named is not one the engine may load
    /// ([`crate::approved::APPROVED`]).
    UnknownVoice(String),
    /// A run was already speaking — the engine speaks one line at a time.
    Busy,
    /// The caller cancelled the run.
    Cancelled,
    /// A tuning value outside its bounds (NaN, negative, out of range);
    /// carries which number was refused.
    BadTune(String),
    /// The model failed (load or synthesize); the text is not kept.
    Model(String),
}

impl std::fmt::Display for SpeechError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::UnsupportedLang(l) => write!(f, "no voice for {l}"),
            Self::SafetyMarked => write!(f, "a safety reply never reaches a generated voice"),
            Self::NothingToSay => write!(f, "nothing to say"),
            Self::TooLong => write!(f, "over the speak limit"),
            Self::MissingAsset(p) => write!(f, "missing asset: {p}"),
            Self::AssetHash(p) => write!(f, "asset failed its check: {p}"),
            Self::UnknownVoice(v) => write!(f, "not an approved voice: {v}"),
            Self::Busy => write!(f, "already speaking"),
            Self::Cancelled => write!(f, "cancelled"),
            Self::BadTune(n) => write!(f, "tuning value out of range: {n}"),
            Self::Model(e) => write!(f, "the model failed: {e}"),
        }
    }
}

impl std::error::Error for SpeechError {}

impl SpeechError {
    /// Its stable wire code for the bindings (lower-case, `_` — the same
    /// alphabet the server's codes use), so a client maps it to its own
    /// en/fr copy without the text that was refused.
    #[must_use]
    pub fn code(&self) -> &'static str {
        match self {
            Self::UnsupportedLang(_) => "unsupported_lang",
            Self::SafetyMarked => "safety",
            Self::NothingToSay => "nothing_to_say",
            Self::TooLong => "too_long",
            Self::MissingAsset(_) => "missing_asset",
            Self::AssetHash(_) => "asset_hash",
            Self::UnknownVoice(_) => "unknown_voice",
            Self::Busy => "busy",
            Self::Cancelled => "cancelled",
            Self::BadTune(_) => "bad_tune",
            Self::Model(_) => "model",
        }
    }
}

/// What [`Engine::speak`] measured, beside the part itself.
#[derive(Debug, Clone)]
pub struct SpeakOutcome {
    /// The speech part, ready for `LipsyncLine::exact`.
    pub part: SpeechPart,
    /// How long the synthesis took (device-check and the warm-up read
    /// this — audio seconds per generation second is `part.audio_ms()
    /// / gen_ms / 1000`).
    pub gen_ms: f64,
    /// The silent pad the ending appended, in ms — not speech.
    pub pad_ms: f64,
}

impl SpeakOutcome {
    /// Audio seconds per generation second — the device check's speed.
    /// Counted on the audio that sounds: the silent pad tail is the
    /// part's ending, not speech the engine produced, so a slow device
    /// cannot pad its way past the check.
    #[must_use]
    pub fn speed(&self) -> f64 {
        (self.part.audio_ms() - self.pad_ms).max(0.0) / self.gen_ms.max(1.0)
    }
}

/// The engine's cancellation epoch, shared with its bindings as a
/// clonable token. `cancel` bumps it; a `speak` *issued* under an older
/// epoch returns [`SpeechError::Cancelled`] before the model runs — a
/// sentence queued on the binding's lock while `stop` ran never spends
/// CPU on a turn that already ended, however the lock wakes it.
#[derive(Debug, Clone, Default)]
pub struct Generation(Arc<AtomicU64>);

impl Generation {
    /// The epoch a `speak` is issued under — read it before the call
    /// waits on the engine's lock, not after.
    #[must_use]
    pub fn issue(&self) -> u64 {
        self.0.load(Ordering::SeqCst)
    }

    /// Ends the queue, not only the running chunk: the epoch moves, so
    /// every earlier issue is stale and the in-flight chunk fails.
    pub fn cancel(&self) {
        self.0.fetch_add(1, Ordering::SeqCst);
    }

    /// Whether `issued` predates a `cancel` since.
    #[must_use]
    pub fn is_stale(&self, issued: u64) -> bool {
        self.0.load(Ordering::SeqCst) != issued
    }
}

/// An on-device voice engine: the contract every local engine answers
/// to (Pocket TTS today). One `speak` at a time; the caller holds the
/// engine between lines so a call's voice does not reload.
pub trait Engine {
    /// One sentence in, one speech part out, in the engine's voice.
    /// `safety` is the server's mark carried by the core — `true`
    /// refuses, always: safety replies never reach a generated voice.
    /// `issued` is the [`Generation::issue`] the caller stamped before
    /// it may have waited on a lock — stale means `Cancelled`.
    ///
    /// # Errors
    /// [`SpeechError`], per its kinds.
    fn speak(
        &mut self,
        sentence: &str,
        lang: &str,
        index: u32,
        safety: bool,
        issued: u64,
    ) -> Result<SpeakOutcome, SpeechError>;

    /// The engine is busy on a line (`Busy` if asked again).
    fn busy(&self) -> bool;

    /// End the running line and every line still queued behind it: the
    /// next generated chunk returns [`SpeechError::Cancelled`], and so
    /// does a `speak` issued before this call, however late it starts.
    /// No-op when nothing runs.
    fn cancel(&self);

    /// Tune the ending (the debug surface: change the numbers without
    /// rebuilding; the defaults stay [`crate::ending::ENDING`]). The
    /// value is checked first — [`crate::ending::Ending::checked`] — so
    /// a NaN or a negative span can never reach the sample math.
    ///
    /// # Errors
    /// [`SpeechError::BadTune`] for a value outside its bounds.
    fn tune(&mut self, ending: crate::ending::Ending) -> Result<(), SpeechError>;
}

/// The checks every `speak` answers before the model runs: the safety
/// backstop, the language, something to say and its bound. Shared so
/// the Pocket engine, the bindings and the tests hold one rule.
///
/// # Errors
/// [`SpeechError`], per its kinds.
pub fn refuse(sentence: &str, lang: &str, safety: bool) -> Result<(), SpeechError> {
    if safety {
        return Err(SpeechError::SafetyMarked);
    }
    if !matches!(lang, "en") {
        return Err(SpeechError::UnsupportedLang(lang.to_owned()));
    }
    // The same text generation reads — say-as plus respellings —
    // measured unbounded: a respelling that lengthens the sentence past
    // the cap is refused, never cut silently at 2,000 characters.
    let said = crate::engine_text_full(sentence, lang);
    if said.trim().is_empty() {
        return Err(SpeechError::NothingToSay);
    }
    if said.chars().count() > dutiva_core::pronounce::MAX_SPEAK_CHARS {
        return Err(SpeechError::TooLong);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_gate_refuses_before_any_model() {
        assert_eq!(
            refuse("Take care.", "en", true),
            Err(SpeechError::SafetyMarked),
            "a marked reply never reaches the engine"
        );
        assert_eq!(
            refuse("Bonjour.", "fr", false),
            Err(SpeechError::UnsupportedLang("fr".into())),
            "French has no voice yet"
        );
        assert_eq!(refuse("   ", "en", false), Err(SpeechError::NothingToSay));
        assert_eq!(
            refuse(&"x".repeat(2_001), "en", false),
            Err(SpeechError::TooLong)
        );
        // A respelling that lengthens past the cap is refused, not cut:
        // 400×"Mira " is 2,000 written but 2,400 as said ("Meera").
        assert_eq!(
            refuse(&"Mira ".repeat(400), "en", false),
            Err(SpeechError::TooLong)
        );
        assert_eq!(refuse("Hello.", "en", false), Ok(()));
    }

    #[test]
    fn a_speak_issued_before_cancel_is_stale() {
        // The queue case: a sentence waits on the binding's lock while
        // stop() runs. Its issue epoch predates the cancel, so when the
        // lock finally wakes it the epoch has moved — Cancelled before
        // the model runs. A sentence issued after stays fresh.
        let g = Generation::default();
        let queued = g.issue();
        g.cancel();
        assert!(g.is_stale(queued), "queued before cancel is stale");
        let next_turn = g.issue();
        assert!(!g.is_stale(next_turn), "a new turn's speak still runs");
    }

    #[test]
    fn tuning_is_bounded_never_panicked() {
        use crate::ending::Ending;
        let ok = Ending {
            frames_after_eos: 6,
            sound_level: 4,
            fade_ms: 24.0,
            pad_ms: 200.0,
        };
        assert!(ok.checked().is_ok());
        for bad in [
            Ending {
                fade_ms: f64::NAN,
                ..ok
            },
            Ending {
                pad_ms: f64::INFINITY,
                ..ok
            },
            Ending {
                fade_ms: -1.0,
                ..ok
            },
            Ending { pad_ms: -0.5, ..ok },
            Ending {
                pad_ms: 60_000.0,
                ..ok
            },
            Ending {
                sound_level: 200,
                ..ok
            },
            Ending {
                frames_after_eos: 10_000,
                ..ok
            },
        ] {
            assert!(
                matches!(bad.checked(), Err(SpeechError::BadTune(_))),
                "refused: {bad:?}"
            );
        }
        // The approved ending always passes.
        assert!(crate::ending::ENDING.checked().is_ok());
    }
}
