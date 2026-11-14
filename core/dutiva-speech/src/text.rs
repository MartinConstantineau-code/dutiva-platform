//! The text the engine reads — and only the engine. Captions and the
//! track's `text` keep the written sentence; what the model sees is the
//! said form: the core's `say_as` forms (`9-8-8` → "nine eight eight")
//! then its respellings (`Mira` → `Meera`), both from
//! [`dutiva_core::pronounce`]. Nothing is normalized beyond that —
//! whitespace, case outside a respell match, and unknown words pass
//! through.

use dutiva_core::lipsync::spoken;
use dutiva_core::pronounce::{respell_full, respell_text};

/// What the engine is given for `sentence` in `lang`: written forms in
/// said words first, then respellings (whole words, ASCII case-blind).
/// Bounded to the service's `MAX_SPEAK_CHARS` by `respell_text` —
/// [`crate::engine::refuse`] checks the unbounded form first, so a
/// sentence that fits is never cut here.
#[must_use]
pub fn engine_text(sentence: &str, lang: &str) -> String {
    respell_text(&spoken(sentence, lang), lang)
}

/// The same transformation [`engine_text`] applies, unbounded: refusal
/// measures this so a respelling that lengthens a sentence past
/// `MAX_SPEAK_CHARS` is refused, never silently cut.
#[must_use]
pub fn engine_text_full(sentence: &str, lang: &str) -> String {
    respell_full(&spoken(sentence, lang), lang)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_engine_hears_the_said_form() {
        assert_eq!(
            engine_text("Call 9-8-8. Ask Mira.", "en"),
            "Call nine eight eight. Ask Meera."
        );
        // Captions are untouched: French keeps the written "Mira".
        assert_eq!(engine_text("Demande Mira.", "fr"), "Demande Mira.");
        assert_eq!(engine_text("plain", "en"), "plain");
    }
}
