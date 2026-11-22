//! June in the browser (ADR-0004, ADR-0008): [`dutiva_speech::WebEngine`]
//! for a worker, through `wasm-bindgen`. Nothing here holds a rule: the
//! checks, the voice, the ending, the track and the gate are the
//! engine's. The worker (`apps/wellness/web/june/worker.js`) hands it
//! June's files as bytes and steps it a few frames at a time, so a stop
//! is heard between steps; the page keeps a [`Gate`] of its own, so
//! `fits` answers at once while the worker speaks.

use dutiva_speech::{FitGate, SpeechError, WebAssets, WebEngine};
use wasm_bindgen::prelude::*;

/// A refusal as its stable code (`asset_hash`, `too_long`, `model`…),
/// never the sentence it refused.
fn refused(e: &SpeechError) -> JsError {
    JsError::new(e.code())
}

/// June loaded, her voice primed.
#[wasm_bindgen]
pub struct June {
    engine: WebEngine,
    started: f64,
}

/// One sentence as speech: what the bridge's `SpeechPart` carries, and
/// the speed it was made at (audio seconds per second).
#[wasm_bindgen(getter_with_clone)]
pub struct Part {
    /// Its sentence's place in the line.
    pub index: u32,
    /// The voice (`june-pocket@1`).
    pub voice: String,
    /// Its speech track, as JSON.
    pub track: String,
    /// 16-bit little-endian mono PCM.
    pub pcm: Vec<u8>,
    /// Samples per second.
    pub sample_rate: u32,
    /// The decoder's padding in front of the speech (s).
    pub skew: f64,
    /// Audio seconds made per second.
    pub speed: f64,
}

#[wasm_bindgen]
impl June {
    /// Checks June's files against her recipe and loads her.
    ///
    /// # Errors
    /// The engine's code: `unknown_voice`, `asset_hash`, `model`.
    pub fn load(
        voice_id: String,
        config: Vec<u8>,
        weights: Vec<u8>,
        tokenizer: Vec<u8>,
        voice: Vec<u8>,
    ) -> Result<June, JsError> {
        let engine = WebEngine::load(WebAssets {
            voice_id,
            config,
            weights,
            tokenizer,
            voice,
        })
        .map_err(|e| refused(&e))?;
        Ok(Self {
            engine,
            started: 0.0,
        })
    }

    /// The slots her voice prompt takes (for the page's [`Gate`]).
    #[wasm_bindgen(js_name = promptLen)]
    #[must_use]
    pub fn prompt_len(&self) -> usize {
        self.engine.gate().prompt_len()
    }

    /// The session's budget (for the page's [`Gate`]).
    #[wasm_bindgen(js_name = seqBudget)]
    #[must_use]
    pub fn seq_budget(&self) -> usize {
        self.engine.gate().seq_budget()
    }

    /// The model's frame rate (for the page's [`Gate`]).
    #[wasm_bindgen(js_name = frameRate)]
    #[must_use]
    pub fn frame_rate(&self) -> f64 {
        self.engine.gate().frame_rate()
    }

    /// Whether `sentence` would speak.
    #[must_use]
    pub fn fits(&self, sentence: &str) -> bool {
        self.engine.fits(sentence)
    }

    /// Starts a sentence; `now_ms` is the worker's clock.
    ///
    /// # Errors
    /// The engine's code: `safety`, `unsupported_lang`, `nothing_to_say`,
    /// `too_long`, `model`.
    pub fn start(
        &mut self,
        sentence: &str,
        lang: &str,
        index: u32,
        safety: bool,
        now_ms: f64,
    ) -> Result<(), JsError> {
        self.started = now_ms;
        self.engine
            .start(sentence, lang, index, safety)
            .map_err(|e| refused(&e))
    }

    /// Up to `frames` frames; `true` while more remain.
    ///
    /// # Errors
    /// `model`; the sentence is dropped.
    pub fn step(&mut self, frames: usize) -> Result<bool, JsError> {
        self.engine.step(frames).map_err(|e| refused(&e))
    }

    /// The finished sentence; `now_ms` is the worker's clock.
    ///
    /// # Errors
    /// `model`.
    pub fn finish(&mut self, now_ms: f64) -> Result<Part, JsError> {
        let out = self
            .engine
            .finish(now_ms - self.started)
            .map_err(|e| refused(&e))?;
        let speed = out.speed();
        let p = out.part;
        Ok(Part {
            index: p.index,
            track: dutiva_core::lipsync::track_json(&p.track),
            skew: p.skew(),
            voice: p.voice,
            pcm: p.pcm,
            sample_rate: p.sample_rate,
            speed,
        })
    }

    /// Drops the sentence under way.
    pub fn stop(&mut self) {
        self.engine.stop();
    }
}

/// The budget gate on the page's own thread: the same tokenizer and the
/// numbers the worker's engine reported, so `fits` never waits on a
/// sentence being spoken.
#[wasm_bindgen]
pub struct Gate(FitGate);

#[wasm_bindgen]
impl Gate {
    /// A gate over `tokenizer.json` and the engine's numbers.
    ///
    /// # Errors
    /// `model` for a tokenizer that does not load.
    #[wasm_bindgen(constructor)]
    pub fn new(
        tokenizer: &[u8],
        prompt_len: usize,
        seq_budget: usize,
        frame_rate: f64,
    ) -> Result<Gate, JsError> {
        let tok = ptts::tok::Tok::from_bytes(tokenizer).map_err(|_| JsError::new("model"))?;
        Ok(Self(FitGate::new(tok, prompt_len, seq_budget, frame_rate)))
    }

    /// Whether `sentence` would speak.
    #[must_use]
    pub fn fits(&self, sentence: &str) -> bool {
        self.0.fits(sentence)
    }
}
