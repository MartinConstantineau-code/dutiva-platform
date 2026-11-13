//! The Pocket TTS engine (Kyutai, CC BY 4.0 weights; `ptts`, MIT OR
//! Apache-2.0, pinned to the revision Kyutai's own 4.0.1 Rust CLI
//! uses). Loads the model and June's voice state from checked files,
//! speaks one sentence at a time, and hands out a core [`SpeechPart`]
//! whose track the lips already know how to read.
//!
//! Generation is what the runtime's `stream_tokens` gives the caller:
//! tokens prepared the way `say` prepares them
//! ([`ptts::tts_model::prepare_text_prompt`]), but
//! [`crate::ending::FRAMES_AFTER_EOS`] frames past the predicted end of
//! speech instead of the runtime's one or three — the envelope cut in
//! [`crate::ending`] then decides where sound really stops.

use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Instant;

use dutiva_core::lipsync::track_problems;
use dutiva_core::speech::SpeechPart;

use crate::engine::{Engine, SpeakOutcome, SpeechError, refuse};
use crate::files::CheckedAssets;
use crate::{JUNE_POCKET, SAMPLE_RATE, engine_text, finish_ending};

/// The noise the flow LM samples: the runtime's own defaults
/// (temperature `0.3`, seeded — every call would otherwise draw the
/// same noise, so each sentence derives `seed + index`). The recipe
/// records the seed.
const TEMPERATURE: f32 = 0.3;

/// A `ptts` failure becomes a [`SpeechError::Model`]; the text being
/// spoken is not kept in it.
fn model(e: impl std::fmt::Display) -> SpeechError {
    SpeechError::Model(e.to_string())
}

/// Pocket TTS loaded and June's voice primed: a `ptts` session (the
/// voice conditioned once, its KV budget pinned) behind the [`Engine`]
/// contract.
pub struct PocketEngine {
    session: ptts::synth::Session,
    /// One `speak` at a time — a session refuses a second run anyway;
    /// the flag makes the refusal ours and typed.
    busy: AtomicBool,
    /// The seed the recipe approved; sentence `index` derives each
    /// call's noise so two sentences never repeat a draw.
    seed: u64,
}

impl PocketEngine {
    /// Load the checked assets and prime the voice. Nothing here
    /// downloads: `ptts` is built without `hub`, and every file arrived
    /// hash-checked through [`crate::files::VoiceAssets::check`].
    ///
    /// # Errors
    /// [`SpeechError::Model`] for a config, weights, tokenizer or voice
    /// state the runtime refuses.
    pub fn load(assets: &CheckedAssets, seed: u64) -> Result<Self, SpeechError> {
        let config = ptts::checkpoint::read_config(assets.config.path()).map_err(model)?;
        let synth =
            ptts::synth::Synth::builder(config, assets.weights.path(), ptts::preprocess::Lang::En)
                .tokenizer_file(assets.tokenizer.path())
                .add_voice("june", assets.voice.path())
                .voice("june")
                .seed(seed)
                .build()
                .map_err(model)?;
        let session = synth
            .session_default(&ptts::synth::SpeechOptions::default().voice("june"))
            .map_err(model)?;
        Ok(Self {
            session,
            busy: AtomicBool::new(false),
            seed,
        })
    }

    /// The synthesis `speak` runs once the gate has passed. The model
    /// hears the engine's text ([`engine_text`] — say-as and respell),
    /// prepared as the runtime's own `say` prepares it; the track and
    /// the part's caption keep the written sentence.
    fn generate(&self, sentence: &str, index: u32) -> Result<SpeakOutcome, SpeechError> {
        let started = Instant::now();
        let (prepared, _) = ptts::tts_model::prepare_text_prompt(&engine_text(sentence, "en"));
        let tokens = self.session.tokenize(&prepared).map_err(model)?;
        let rng = Box::new(
            ptts::flow_lm::NormalRng::new(TEMPERATURE, self.seed.wrapping_add(u64::from(index)))
                .map_err(model)?,
        );
        let stream = self
            .session
            .stream_tokens(tokens, crate::ending::FRAMES_AFTER_EOS as usize, rng)
            .map_err(model)?;
        let mut pcm = Vec::new();
        for chunk in stream {
            pcm.extend_from_slice(&chunk.map_err(model)?);
        }
        // The cut lands after the last real sound, a fade on it, a
        // silence behind it — never mid-sound, never a stray tail.
        let pcm = finish_ending(&pcm, SAMPLE_RATE);
        let track = crate::track::build_track(sentence, &pcm, SAMPLE_RATE, JUNE_POCKET);
        if let Some(problem) = track_problems(&track).first() {
            return Err(SpeechError::Model(format!(
                "the track failed its checks: {problem}"
            )));
        }
        let part = SpeechPart {
            index,
            voice: JUNE_POCKET.to_owned(),
            track,
            pcm: pcm
                .iter()
                .flat_map(|&s| f32_to_i16(s).to_le_bytes())
                .collect(),
            sample_rate: SAMPLE_RATE,
        };
        #[allow(clippy::cast_precision_loss)] // a sentence's worth of ms
        Ok(SpeakOutcome {
            part,
            gen_ms: started.elapsed().as_secs_f64() * 1000.0,
        })
    }
}

impl Engine for PocketEngine {
    fn speak(
        &mut self,
        sentence: &str,
        lang: &str,
        index: u32,
        safety: bool,
    ) -> Result<SpeakOutcome, SpeechError> {
        refuse(sentence, lang, safety)?;
        if self.busy.swap(true, Ordering::SeqCst) {
            return Err(SpeechError::Busy);
        }
        let out = self.generate(sentence, index);
        self.busy.store(false, Ordering::SeqCst);
        out
    }

    fn busy(&self) -> bool {
        self.busy.load(Ordering::SeqCst)
    }
}

/// A `ptts` sample (`-1.0..=1.0`) as 16-bit PCM, clamped.
#[allow(clippy::cast_possible_truncation)] // clamped into range just above
fn f32_to_i16(s: f32) -> i16 {
    (s.clamp(-1.0, 1.0) * 32_767.0).round() as i16
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Loads the real model and June's voice state and speaks: the
    /// whole pipeline the app runs, proven on the desktop. Opt in with
    /// `DUTIVA_POCKET_ASSETS=<dir>` (a `tool/pocket_voice --out` dir)
    /// and `--ignored`; without weights the test skips. Nothing it
    /// speaks is written anywhere — the PCM lives and dies in memory.
    #[test]
    #[ignore = "needs the real weights: DUTIVA_POCKET_ASSETS=<dir>"]
    fn speaks_a_sentence_with_junes_voice() {
        let dir = std::env::var("DUTIVA_POCKET_ASSETS").expect("DUTIVA_POCKET_ASSETS");
        let dir = PathBuf::from(dir);
        let manifest: std::collections::HashMap<String, String> =
            serde_json::from_str(&std::fs::read_to_string(dir.join("manifest.json")).unwrap())
                .unwrap();
        let at = |name: &str| (dir.join(name), manifest[name].clone());
        let assets = crate::files::VoiceAssets {
            config: at("config.json"),
            weights: at("model.safetensors"),
            tokenizer: at("tokenizer.json"),
            voice: at("june-pocket.safetensors"),
        }
        .check()
        .unwrap();
        let mut engine = PocketEngine::load(&assets, 42_424_242_424_242_42).unwrap();
        let out = engine.speak("The time is 7:30.", "en", 0, false).unwrap();
        assert_eq!(out.part.voice, JUNE_POCKET);
        assert_eq!(out.part.sample_rate, 24_000);
        assert!(!out.part.pcm.is_empty());
        assert!(track_problems(&out.part.track).is_empty());
        // The ending holds: sound does not run to the last sample, and
        // the pad is real silence.
        let tail = &out.part.pcm[out.part.pcm.len() - 9_600..];
        assert!(tail.iter().all(|&b| b == 0));
    }
}
