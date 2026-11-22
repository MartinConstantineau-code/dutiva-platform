//! June in a browser (ADR-0004, the web's parity with the phone,
//! ADR-0008): the same Pocket TTS model and voice state as the device
//! engine, driven one frame at a time so the worker it runs in can hear
//! a stop between frames. A browser has no threads to spawn, so `ptts`'s
//! threaded `Synth` is not here; this is its single-thread loop
//! (`run_inline`) over the same model calls: the voice primed once, each
//! sentence prompted from a copy of it, the same seed per sentence, the
//! same end-of-speech rule and the same ending, track and checks
//! ([`crate::part`]).
//!
//! The files arrive as bytes (a browser has no file paths) and are each
//! checked against the compiled-in recipe before anything loads. The
//! weights may be the shipped file or Kyutai's own at the pinned
//! revision ([`crate::approved::ApprovedVoice::upstream_weights_sha256`]):
//! the shipped file differs only in one tensor's name, renamed here as
//! the weights load.

use sha2::{Digest, Sha256};

use ptts::flow_lm::{FlowLMState, NormalRng, StepInput};
use ptts::mimi::MimiDecoderState;
use ptts::plan::EosPolicy;
use ptts::transformer::LayerAttentionState;
use ptts::tts_model::{TTSConfig, TTSModel, TTSState};
use xn::nn::VB;
use xn::{CPU, CpuDevice, Tensor, Unquantized};

use crate::engine::{SpeakOutcome, SpeechError, refuse};
use crate::gate::FitGate;
use crate::{Ending, engine_text};

/// The weights as the CPU runs them: `f32`, as on a device.
type Q = Unquantized<f32, CpuDevice>;

/// The noise the flow LM samples: as on a device (`pocket.rs`).
const TEMPERATURE: f32 = 0.3;

/// June's files, as bytes.
pub struct WebAssets {
    /// The voice to speak in (`june-pocket@1`).
    pub voice_id: String,
    /// `config.json`.
    pub config: Vec<u8>,
    /// The weights: the shipped file or Kyutai's own.
    pub weights: Vec<u8>,
    /// `tokenizer.json`.
    pub tokenizer: Vec<u8>,
    /// The voice state (`.safetensors`).
    pub voice: Vec<u8>,
}

fn model(e: impl std::fmt::Display) -> SpeechError {
    SpeechError::Model(e.to_string())
}

fn sha_hex(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

/// The shipped weights carry `flow_lm.bos_before_voice` as the prefix
/// sink `ptts` reads (`tool/pocket_voice`); Kyutai's own file carries the
/// old name. Both load the same tensor under the same name.
fn weights_key(name: &str) -> Option<String> {
    if name == "flow_lm.bos_before_voice" {
        return ptts::loader::remap_key(
            "flow_lm.condition_provider.conditioners.speaker_wavs.sink",
        );
    }
    ptts::loader::remap_key(name)
}

/// The sentence being spoken.
struct Line {
    sentence: String,
    index: u32,
    state: TTSState<Q>,
    mimi: MimiDecoderState<f32, CpuDevice>,
    prev: Option<Tensor<f32, CpuDevice>>,
    rng: NormalRng,
    eos: EosPolicy,
    /// Frames it may still take.
    left: usize,
    pcm: Vec<f32>,
    done: bool,
}

/// Pocket TTS with June's voice primed, stepped by its caller.
pub struct WebEngine {
    model: TTSModel<Q>,
    /// The voice prompt run once; every sentence starts from a copy.
    base: TTSState<Q>,
    seed: u64,
    ending: Ending,
    gate: FitGate,
    line: Option<Line>,
}

impl WebEngine {
    /// Checks every file against the voice's recipe, loads the model and
    /// primes the voice.
    ///
    /// # Errors
    /// [`SpeechError::UnknownVoice`], [`SpeechError::AssetHash`] (named
    /// by file), [`SpeechError::Model`] for a file the runtime refuses.
    pub fn load(assets: WebAssets) -> Result<Self, SpeechError> {
        let approved = crate::approved::approved_for(&assets.voice_id)
            .ok_or_else(|| SpeechError::UnknownVoice(assets.voice_id.clone()))?;
        let check = |bytes: &[u8], name: &str, ok: &[&str]| {
            let got = sha_hex(bytes);
            if ok.iter().any(|h| h.eq_ignore_ascii_case(&got)) {
                Ok(())
            } else {
                Err(SpeechError::AssetHash(name.to_owned()))
            }
        };
        check(&assets.config, "config.json", &[approved.config_sha256])?;
        check(
            &assets.weights,
            "model.safetensors",
            &[approved.weights_sha256, approved.upstream_weights_sha256],
        )?;
        check(
            &assets.tokenizer,
            "tokenizer.json",
            &[approved.tokenizer_sha256],
        )?;
        check(
            &assets.voice,
            "june-pocket.safetensors",
            &[approved.voice_sha256],
        )?;

        let cfg: TTSConfig = serde_json::from_slice(&assets.config).map_err(model)?;
        // The device engine conditions on nothing but the voice; a config
        // that asks for more is not the one June was approved on.
        if !cfg.conditioners.is_empty() || !cfg.voices.is_empty() {
            return Err(model("this config conditions on more than the voice"));
        }
        let frame_rate = cfg.mimi.frame_rate;
        let tokenizer = ptts::tok::Tok::from_bytes(&assets.tokenizer).map_err(model)?;
        let vb =
            VB::from_bytes_with_key_map(vec![assets.weights], CPU, weights_key).map_err(model)?;
        let root = vb.root();
        let model_ = TTSModel::<Q>::load(
            &root,
            Box::new(tokenizer),
            &cfg,
            &std::collections::HashMap::new(),
        )
        .map_err(model)?;
        let emb = ptts::loader::load_voice_emb_from_bytes(
            &assets.voice,
            cfg.embeddings_ext.as_deref(),
            model_.speaker_proj(),
            &CPU,
        )
        .map_err(model)?;
        let frames = model_.voice_prompt_len(emb.dim(1usize).map_err(model)?);
        let mut base = model_.init_flow_lm_state(1, frames).map_err(model)?;
        model_.prompt_audio(&mut base, &emb).map_err(model)?;
        let prompt_len = base
            .flow_lm_state
            .transformer_state
            .layer_states
            .iter()
            .find_map(|l| match l {
                LayerAttentionState::FlowLm(mha) => Some(mha.current_end),
                LayerAttentionState::Mimi(_) => None,
            })
            .unwrap_or(0);
        let gate = FitGate::new(
            ptts::tok::Tok::from_bytes(&assets.tokenizer).map_err(model)?,
            prompt_len,
            FitGate::primed_budget(frame_rate),
            frame_rate,
        );
        Ok(Self {
            model: model_,
            base,
            seed: approved.seed,
            ending: crate::ending::ENDING,
            gate,
            line: None,
        })
    }

    /// The gate's numbers, for a second gate where `fits` must answer at
    /// once (the page's thread, while this engine runs in a worker).
    #[must_use]
    pub fn gate(&self) -> &FitGate {
        &self.gate
    }

    /// Whether `sentence` would speak (see [`FitGate::fits`]).
    #[must_use]
    pub fn fits(&self, sentence: &str) -> bool {
        self.gate.fits(sentence)
    }

    /// Starts a sentence: the checks every `speak` answers, then the
    /// text prompted from a copy of the primed voice.
    ///
    /// # Errors
    /// [`SpeechError`], per [`refuse`]; `Model` past the budget or when
    /// the model fails.
    pub fn start(
        &mut self,
        sentence: &str,
        lang: &str,
        index: u32,
        safety: bool,
    ) -> Result<(), SpeechError> {
        self.line = None;
        refuse(sentence, lang, safety)?;
        if !self.gate.fits(sentence) {
            return Err(model("over the session's budget"));
        }
        let (prepared, _) = ptts::tts_model::prepare_text_prompt(&engine_text(sentence, "en"));
        let tokens = self
            .model
            .flow_lm
            .conditioner
            .tokenize(&prepared)
            .map_err(model)?;
        if tokens.is_empty() {
            return Err(SpeechError::NothingToSay);
        }
        let frame_rate = self.gate.frame_rate();
        let frame_budget = ptts::plan::frame_budget(tokens.len(), frame_rate);
        let needed = self.gate.prompt_len() + tokens.len() + frame_budget;
        let transformer_state = self
            .base
            .flow_lm_state
            .transformer_state
            .with_seq_budget(needed)
            .map_err(model)?;
        let mut state = TTSState {
            flow_lm_state: FlowLMState {
                transformer_state,
                conditions: self.base.flow_lm_state.conditions.clone(),
            },
        };
        self.model.prompt_text(&mut state, &tokens).map_err(model)?;
        self.line = Some(Line {
            sentence: sentence.to_owned(),
            index,
            state,
            mimi: self.model.init_mimi_state(1).map_err(model)?,
            prev: None,
            rng: NormalRng::new(TEMPERATURE, self.seed.wrapping_add(u64::from(index)))
                .map_err(model)?,
            eos: EosPolicy::new(self.ending.frames_after_eos as usize),
            left: frame_budget,
            pcm: Vec::new(),
            done: false,
        });
        Ok(())
    }

    /// Up to `frames` frames (80 ms each) of the sentence; `true` while
    /// more remain.
    ///
    /// # Errors
    /// [`SpeechError::Model`]; the sentence is dropped.
    pub fn step(&mut self, frames: usize) -> Result<bool, SpeechError> {
        let Some(line) = self.line.as_mut() else {
            return Ok(false);
        };
        let result = (|| -> xn::Result<()> {
            for _ in 0..frames {
                if line.done || line.left == 0 {
                    line.done = true;
                    break;
                }
                let input = match &line.prev {
                    None => StepInput::Bos { batch: 1 },
                    Some(t) => StepInput::Latent(t),
                };
                let (next, is_eos) =
                    self.model
                        .generate_step(&mut line.state, input, &mut line.rng)?;
                let pcm = self
                    .model
                    .decode_latent(&next, &mut line.mimi)?
                    .narrow(0, ..1)?
                    .contiguous()?
                    .to_vec()?;
                line.pcm.extend_from_slice(&pcm);
                line.left -= 1;
                if line.eos.should_stop(is_eos) {
                    line.done = true;
                    break;
                }
                line.prev = Some(next);
            }
            Ok(())
        })();
        if let Err(e) = result {
            self.line = None;
            return Err(model(e));
        }
        Ok(!line.done)
    }

    /// The finished sentence as a part; `gen_ms` is how long it took.
    ///
    /// # Errors
    /// [`SpeechError::Model`] when no finished sentence is waiting or its
    /// track fails its checks.
    pub fn finish(&mut self, gen_ms: f64) -> Result<SpeakOutcome, SpeechError> {
        let line = match self.line.take() {
            Some(l) if l.done => l,
            _ => return Err(model("no finished sentence")),
        };
        let part = crate::part::finish_part(&line.sentence, line.index, &line.pcm, &self.ending)?;
        Ok(SpeakOutcome {
            part,
            gen_ms,
            pad_ms: self.ending.pad_ms,
        })
    }

    /// Drops the sentence under way (a stop).
    pub fn stop(&mut self) {
        self.line = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(feature = "local-voice")]
    fn assets(dir: &std::path::Path, weights: &str) -> WebAssets {
        let read = |f: &str| std::fs::read(dir.join(f)).unwrap();
        WebAssets {
            voice_id: "june-pocket@1".into(),
            config: read("config.json"),
            weights: read(weights),
            tokenizer: read("tokenizer.json"),
            voice: read("june-pocket.safetensors"),
        }
    }

    #[test]
    fn a_file_that_is_not_the_recipes_is_refused_before_anything_loads() {
        let refused = |a: WebAssets| WebEngine::load(a).err();
        let bytes = || WebAssets {
            voice_id: "june-pocket@1".into(),
            config: b"{}".to_vec(),
            weights: Vec::new(),
            tokenizer: Vec::new(),
            voice: Vec::new(),
        };
        assert_eq!(
            refused(bytes()),
            Some(SpeechError::AssetHash("config.json".into()))
        );
        assert_eq!(
            refused(WebAssets {
                voice_id: "june@1".into(),
                ..bytes()
            }),
            Some(SpeechError::UnknownVoice("june@1".into()))
        );
    }

    #[test]
    fn kyutais_name_for_the_sink_loads_as_the_shipped_name() {
        assert_eq!(
            weights_key("flow_lm.bos_before_voice"),
            weights_key("flow_lm.condition_provider.conditioners.speaker_wavs.sink")
        );
        assert_eq!(weights_key("mimi.model.x"), Some("mimi.x".into()));
    }

    #[cfg(feature = "local-voice")]
    fn speak(engine: &mut WebEngine, sentence: &str, index: u32) -> SpeakOutcome {
        engine.start(sentence, "en", index, false).unwrap();
        while engine.step(4).unwrap() {}
        engine.finish(1.0).unwrap()
    }

    /// Two parts of the same sentence: the same length and track, the
    /// samples within rounding (the device decodes frames in batches,
    /// the browser one at a time; the sums round differently, a sample
    /// at most a few steps of 32,767 apart).
    #[cfg(feature = "local-voice")]
    fn same(a: &dutiva_core::speech::SpeechPart, b: &dutiva_core::speech::SpeechPart, what: &str) {
        let pcm = |p: &[u8]| -> Vec<i32> {
            p.chunks(2)
                .map(|c| i32::from(i16::from_le_bytes([c[0], c[1]])))
                .collect()
        };
        let (x, y) = (pcm(&a.pcm), pcm(&b.pcm));
        assert_eq!(x.len(), y.len(), "{what}: length");
        assert_eq!(a.track, b.track, "{what}: track");
        let worst = x
            .iter()
            .zip(&y)
            .map(|(p, q)| (p - q).abs())
            .max()
            .unwrap_or(0);
        assert!(worst <= 8, "{what}: a sample {worst} steps apart");
    }

    /// The browser's engine says what the device's says, within
    /// rounding: the same model calls, seed, end of speech and ending. With
    /// Kyutai's own weights beside the shipped ones (`upstream/`), the
    /// same again. Opt in as the device test does.
    #[test]
    #[cfg(feature = "local-voice")]
    #[ignore = "needs the real weights: DUTIVA_POCKET_ASSETS=<dir>"]
    fn speaks_as_the_device_engine_does() {
        use crate::engine::Engine as _;
        let dir = std::path::PathBuf::from(std::env::var("DUTIVA_POCKET_ASSETS").unwrap());
        let checked = crate::files::VoiceAssets {
            voice_id: "june-pocket@1".into(),
            config: dir.join("config.json"),
            weights: dir.join("model.safetensors"),
            tokenizer: dir.join("tokenizer.json"),
            voice: dir.join("june-pocket.safetensors"),
        }
        .check()
        .unwrap();
        let mut device = crate::PocketEngine::load(&checked).unwrap();
        let mut web = WebEngine::load(assets(&dir, "model.safetensors")).unwrap();
        assert_eq!(web.gate().prompt_len(), device.fit_gate().prompt_len());
        assert_eq!(web.gate().seq_budget(), device.fit_gate().seq_budget());
        for (i, s) in [
            "Take a slow breath.",
            "The time is 7:30, and you did well today.",
        ]
        .iter()
        .enumerate()
        {
            let i = u32::try_from(i).unwrap();
            let issued = device.generation().issue();
            let a = device.speak(s, "en", i, false, issued).unwrap().part;
            let b = speak(&mut web, s, i).part;
            same(&a, &b, s);
        }
        let upstream = dir.join("upstream/model.safetensors");
        if upstream.is_file() {
            let mut web = WebEngine::load(assets(&dir, "upstream/model.safetensors")).unwrap();
            let issued = device.generation().issue();
            let a = device
                .speak("Take a slow breath.", "en", 0, false, issued)
                .unwrap()
                .part;
            same(
                &a,
                &speak(&mut web, "Take a slow breath.", 0).part,
                "upstream",
            );
        }
    }
}
