//! The budget gate both engines answer `fits` through: on a device
//! (`PocketEngine`) and in a browser (`WebEngine`).
//! Whether a sentence would speak, asked before the model runs, so the
//! caller ends a line June can't say in captions instead of failing it
//! mid-call.

use crate::engine::refuse;
use crate::engine_text;

/// What an engine's `fits` needs, held beside the engine rather than
/// inside it. A `speak` holds the engine's lock for the whole
/// generation — a `fits` that took the same lock would stall its caller
/// for a sentence (the Flutter bridge's `#[frb(sync)]` call lands on the
/// UI thread, and the queue asks about the next line while the last is
/// still generating). Everything here is read-only and fixed at
/// the engine's load, so the gate answers without touching the
/// engine.
pub struct FitGate {
    /// A second tokenizer over the same checked `tokenizer.json`: the
    /// session's own sits behind its lock, and tokenizing is read-only,
    /// so a twin answers the same ids.
    pub(crate) tokenizer: ptts::tok::Tok,
    /// The KV slots the primed voice prompt occupies — the load-time
    /// probe's `SeqBudgetExceeded.needed` arithmetic.
    pub(crate) prompt_len: usize,
    /// The session's primed budget, fixed when it was built.
    pub(crate) seq_budget: usize,
    /// The model's frame rate — `frame_budget`'s second input.
    pub(crate) frame_rate: f64,
}

impl FitGate {
    /// Whether [sentence] would actually speak — everything `speak`
    /// refuses before the model runs, asked up front so the caller can
    /// end the line in captions instead of letting it fail mid-call.
    /// Covers `refuse`'s gates (the char limit, an empty line, a marked
    /// or non-English line by the caller's flags) and the session's own
    /// KV check (`prompt_len + tokens + frames ≤ seq_budget`) on the
    /// same prepared text `generate` tokenizes. The tokenizer failing
    /// counts as not fitting.
    #[must_use]
    pub fn fits(&self, sentence: &str) -> bool {
        use ptts::Tokenizer as _;
        if refuse(sentence, "en", false).is_err() {
            return false;
        }
        let (prepared, _) = ptts::tts_model::prepare_text_prompt(&engine_text(sentence, "en"));
        let Ok(tokens) = self.tokenizer.encode(&prepared) else {
            return false;
        };
        self.prompt_len + tokens.len() + ptts::plan::frame_budget(tokens.len(), self.frame_rate)
            <= self.seq_budget
    }
}

/// The text-token room a primed session reserves after the voice
/// prompt's headroom: 1,000 covers `MAX_SPEAK_CHARS` (2,000 chars) at
/// the tokenizer's densest real input (~2 chars a token); `fits`
/// refuses whatever exceeds it before the model runs.
pub(crate) const PRIMED_TOKEN_ROOM: usize = 1_000;

impl FitGate {
    /// A gate over a tokenizer and a session's fixed numbers: the slots
    /// the voice prompt takes, the budget, the model's frame rate.
    #[must_use]
    pub fn new(
        tokenizer: ptts::tok::Tok,
        prompt_len: usize,
        seq_budget: usize,
        frame_rate: f64,
    ) -> Self {
        Self {
            tokenizer,
            prompt_len,
            seq_budget,
            frame_rate,
        }
    }

    /// The budget a session is primed for: the voice prompt's headroom,
    /// [`PRIMED_TOKEN_ROOM`] text tokens, and the frames they may take.
    #[must_use]
    pub fn primed_budget(frame_rate: f64) -> usize {
        ptts::plan::PROMPT_SEQ_HEADROOM
            + PRIMED_TOKEN_ROOM
            + ptts::plan::frame_budget(PRIMED_TOKEN_ROOM, frame_rate)
    }

    /// The slots the voice prompt takes.
    #[must_use]
    pub fn prompt_len(&self) -> usize {
        self.prompt_len
    }

    /// The session's budget.
    #[must_use]
    pub fn seq_budget(&self) -> usize {
        self.seq_budget
    }

    /// The model's frame rate.
    #[must_use]
    pub fn frame_rate(&self) -> f64 {
        self.frame_rate
    }
}
