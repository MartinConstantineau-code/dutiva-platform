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

use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Instant;

use dutiva_core::lipsync::track_problems;
use dutiva_core::speech::SpeechPart;

use crate::engine::{Engine, Generation, SpeakOutcome, SpeechError, refuse};
use crate::files::CheckedAssets;
use crate::{JUNE_POCKET, SAMPLE_RATE, engine_text};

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
    /// The cancellation epoch, shared with the binding: `cancel` bumps
    /// it, so a `speak` issued before — however long it waited on the
    /// binding's lock — is `Cancelled` before the model runs.
    generation: Generation,
    /// The seed the recipe approved; sentence `index` derives each
    /// call's noise so two sentences never repeat a draw.
    seed: u64,
    /// The ending's numbers — the approved ones until `tune`.
    ending: crate::ending::Ending,
    /// Everything `fits` needs, kept outside the engine's lock so the
    /// gate can answer while a `speak` runs (see [`FitGate`]).
    gate: std::sync::Arc<FitGate>,
}

/// What [`PocketEngine::fits`] needs, held beside the engine rather than
/// inside it. A `speak` holds the engine's lock for the whole
/// generation — a `fits` that took the same lock would stall its caller
/// for a sentence (the Flutter bridge's `#[frb(sync)]` call lands on the
/// UI thread, and the queue asks about the next line while the last is
/// still generating). Everything here is read-only and fixed at
/// [`PocketEngine::load`], so the gate answers without touching the
/// engine.
pub struct FitGate {
    /// A second tokenizer over the same checked `tokenizer.json`: the
    /// session's own sits behind its lock, and tokenizing is read-only,
    /// so a twin answers the same ids.
    tokenizer: ptts::tok::Tok,
    /// The KV slots the primed voice prompt occupies — the load-time
    /// probe's `SeqBudgetExceeded.needed` arithmetic.
    prompt_len: usize,
    /// The session's primed budget, fixed when it was built.
    seq_budget: usize,
    /// The model's frame rate — `frame_budget`'s second input.
    frame_rate: f64,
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

/// The probe [`PocketEngine::load`] runs once to read `prompt_len`: a
/// chunk of this many tokens can never fit a primed session, so
/// `stream_tokens` answers `SeqBudgetExceeded` before any work starts —
/// and `needed` is `prompt_len + tokens + frame_budget`, the session's
/// own arithmetic rather than a copy of it.
const PROBE_TOKENS: usize = 1_000_000;

/// The text-token room a primed session reserves after the voice
/// prompt's headroom: 1,000 covers `MAX_SPEAK_CHARS` (2,000 chars) at
/// the tokenizer's densest real input (~2 chars a token); `fits`
/// refuses whatever exceeds it before the model runs.
const PRIMED_TOKEN_ROOM: usize = 1_000;

impl PocketEngine {
    /// Load the checked assets and prime the voice. Nothing here
    /// downloads: `ptts` is built without `hub`, and every file arrived
    /// hash-checked through [`crate::files::VoiceAssets::check`].
    ///
    /// # Errors
    /// [`SpeechError::Model`] for a config, weights, tokenizer or voice
    /// state the runtime refuses.
    pub fn load(assets: &CheckedAssets) -> Result<Self, SpeechError> {
        let seed = assets.seed;
        let config = ptts::checkpoint::read_config(assets.config.path()).map_err(model)?;
        let frame_rate = config.mimi.frame_rate;
        let synth =
            ptts::synth::Synth::builder(config, assets.weights.path(), ptts::preprocess::Lang::En)
                .tokenizer_file(assets.tokenizer.path())
                .add_voice("june", assets.voice.path())
                .voice("june")
                .seed(seed)
                .build()
                .map_err(model)?;
        // Prime the session's KV budget for the app's whole char gate:
        // `MAX_SPEAK_CHARS` (2,000) chars is ~1,000 tokens at the
        // tokenizer's densest real speech input (≈2 chars a token —
        // `word word…` runs 5). `session_default` would size for
        // `MAX_FIT_TOKENS` (200) and let a long gate-passing line fail
        // `Model` mid-call. This budget is the policy the 2 GB-free
        // device fact buys: ~5,700 slots, ~270 MB KV at ~48 KB a slot
        // on the 31M checkpoint. `fits` still answers on the session's
        // own arithmetic for whatever exceeds it.
        let session = synth
            .session(
                &ptts::synth::SpeechOptions::default().voice("june"),
                ptts::plan::PROMPT_SEQ_HEADROOM
                    + PRIMED_TOKEN_ROOM
                    + ptts::plan::frame_budget(PRIMED_TOKEN_ROOM, frame_rate),
            )
            .map_err(model)?;
        let rng = Box::new(ptts::flow_lm::NormalRng::new(TEMPERATURE, seed).map_err(model)?);
        let prompt_len = match session.stream_tokens(vec![0; PROBE_TOKENS], 0, rng) {
            Err(ptts::error::Error::SeqBudgetExceeded { needed, .. }) => needed
                .saturating_sub(PROBE_TOKENS + ptts::plan::frame_budget(PROBE_TOKENS, frame_rate)),
            _ => return Err(model("the KV-budget probe was not refused")),
        };
        let seq_budget = session.seq_budget();
        Ok(Self {
            session,
            busy: AtomicBool::new(false),
            generation: Generation::default(),
            seed,
            ending: crate::ending::ENDING,
            gate: std::sync::Arc::new(FitGate {
                // The session's own tokenizer stays behind the lock;
                // the same checked file builds a twin for the gate.
                tokenizer: ptts::tok::Tok::open(assets.tokenizer.path()).map_err(model)?,
                prompt_len,
                seq_budget,
                frame_rate,
            }),
        })
    }

    /// The gate `fits` answers through, shared so a binding can hold it
    /// beside the locked engine and never wait on a running `speak`.
    #[must_use]
    pub fn fit_gate(&self) -> std::sync::Arc<FitGate> {
        std::sync::Arc::clone(&self.gate)
    }

    /// Whether [sentence] would actually speak — the [`FitGate`]'s own
    /// answer; a caller holding the engine's lock can ask it directly.
    #[must_use]
    pub fn fits(&self, sentence: &str) -> bool {
        self.gate.fits(sentence)
    }

    /// The cancellation epoch — clonable so a binding can stamp a
    /// `speak`'s issue and `cancel` while the engine is locked inside
    /// the previous `speak`.
    #[must_use]
    pub fn generation(&self) -> Generation {
        self.generation.clone()
    }

    /// The synthesis `speak` runs once the gate has passed. The model
    /// hears the engine's text ([`engine_text`] — say-as and respell),
    /// prepared as the runtime's own `say` prepares it; the track and
    /// the part's caption keep the written sentence.
    fn generate(
        &self,
        sentence: &str,
        index: u32,
        issued: u64,
    ) -> Result<SpeakOutcome, SpeechError> {
        let started = Instant::now();
        let (prepared, _) = ptts::tts_model::prepare_text_prompt(&engine_text(sentence, "en"));
        let tokens = self.session.tokenize(&prepared).map_err(model)?;
        let rng = Box::new(
            ptts::flow_lm::NormalRng::new(TEMPERATURE, self.seed.wrapping_add(u64::from(index)))
                .map_err(model)?,
        );
        let stream = self
            .session
            .stream_tokens(tokens, self.ending.frames_after_eos as usize, rng)
            .map_err(model)?;
        let mut pcm = Vec::new();
        for chunk in stream {
            if self.generation.is_stale(issued) {
                return Err(SpeechError::Cancelled);
            }
            pcm.extend_from_slice(&chunk.map_err(model)?);
        }
        // The cut lands after the last real sound, a fade on it, a
        // silence behind it — never mid-sound, never a stray tail.
        let pcm = crate::ending::finish_ending_with(&pcm, SAMPLE_RATE, &self.ending);
        let track = crate::track::build_track(
            sentence,
            "en",
            &pcm,
            SAMPLE_RATE,
            self.ending.pad_ms,
            JUNE_POCKET,
        );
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
            pad_ms: self.ending.pad_ms,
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
        issued: u64,
    ) -> Result<SpeakOutcome, SpeechError> {
        refuse(sentence, lang, safety)?;
        // Issued before the last cancel() — the caller's turn ended
        // while this call waited on the binding's lock. Refuse before
        // the model runs; the turn's result would be thrown away.
        if self.generation.is_stale(issued) {
            return Err(SpeechError::Cancelled);
        }
        if self.busy.swap(true, Ordering::SeqCst) {
            return Err(SpeechError::Busy);
        }
        let out = self.generate(sentence, index, issued);
        self.busy.store(false, Ordering::SeqCst);
        out
    }

    fn busy(&self) -> bool {
        self.busy.load(Ordering::SeqCst)
    }

    fn cancel(&self) {
        self.generation.cancel();
    }

    fn tune(&mut self, ending: crate::ending::Ending) -> Result<(), SpeechError> {
        self.ending = ending.checked()?;
        Ok(())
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
    use std::fmt::Write as _;
    use std::io::Write;

    /// Loads the real model and June's voice state and speaks: the
    /// whole pipeline the app runs, proven on the desktop. Opt in with
    /// `DUTIVA_POCKET_ASSETS=<dir>` (a `tool/pocket_voice --out` dir)
    /// and `--ignored`; without weights the test skips. Nothing it
    /// speaks is written anywhere — the PCM lives and dies in memory.
    #[test]
    #[ignore = "needs the real weights: DUTIVA_POCKET_ASSETS=<dir>"]
    fn speaks_a_sentence_with_junes_voice() {
        let dir = std::env::var("DUTIVA_POCKET_ASSETS").expect("DUTIVA_POCKET_ASSETS");
        let dir = std::path::PathBuf::from(dir);
        let assets = crate::files::VoiceAssets {
            voice_id: "june-pocket@1".into(),
            config: dir.join("config.json"),
            weights: dir.join("model.safetensors"),
            tokenizer: dir.join("tokenizer.json"),
            voice: dir.join("june-pocket.safetensors"),
        }
        .check()
        .unwrap();
        let mut engine = PocketEngine::load(&assets).unwrap();
        let issued = engine.generation().issue();
        let out = engine
            .speak("The time is 7:30.", "en", 0, false, issued)
            .unwrap();
        assert_eq!(out.part.voice, JUNE_POCKET);
        assert_eq!(out.part.sample_rate, 24_000);
        assert!(out.part.pcm.len() > 9_600);
        assert_eq!(track_problems(&out.part.track), Vec::<String>::new());
        // The ending holds: sound does not run to the last sample, and
        // the pad is real silence.
        let tail = &out.part.pcm[out.part.pcm.len() - 9_600..];
        assert!(tail.iter().all(|&b| b == 0));
    }

    /// Dumps the five listening-test sentences as PCM16 WAVs under
    /// `<assets>/../parity/` for the Python pocket-tts 4.0.1 comparison
    /// (D1). Opt-in like the e2e above; developer-run measurement, the
    /// files stay on the developer's machine.
    #[test]
    #[ignore = "needs the real weights: DUTIVA_POCKET_ASSETS=<dir>"]
    fn dumps_listening_set_for_python_parity() {
        let dir = std::path::PathBuf::from(std::env::var("DUTIVA_POCKET_ASSETS").unwrap());
        let assets = crate::files::VoiceAssets {
            voice_id: "june-pocket@1".into(),
            config: dir.join("config.json"),
            weights: dir.join("model.safetensors"),
            tokenizer: dir.join("tokenizer.json"),
            voice: dir.join("june-pocket.safetensors"),
        }
        .check()
        .unwrap();
        let mut engine = PocketEngine::load(&assets).unwrap();
        let out_dir = dir.join("..").join("parity");
        std::fs::create_dir_all(&out_dir).unwrap();
        let mut meta = String::from("[\n");
        for (index, sentence) in crate::ending::LISTENING_SET.iter().enumerate() {
            // A twin stream on the same seed counts the model's own
            // generated frames, so the report carries rust_eos_frame
            // beside py_eos_frame — deterministic, since the seed is
            // fixed per sentence.
            let (prepared, _) = ptts::tts_model::prepare_text_prompt(&engine_text(sentence, "en"));
            let tokens = engine.session.tokenize(&prepared).unwrap();
            let rng = Box::new(
                ptts::flow_lm::NormalRng::new(TEMPERATURE, engine.seed.wrapping_add(index as u64))
                    .unwrap(),
            );
            let stream = engine
                .session
                .stream_tokens(tokens, engine.ending.frames_after_eos as usize, rng)
                .unwrap();
            let mut raw = 0usize;
            for chunk in stream {
                raw += chunk.unwrap().len();
            }
            let frames = crate::ending::f64_of(raw) * 12.5 / f64::from(SAMPLE_RATE);
            // The said form goes into the report too: the listening
            // checks (WER, last word) compare the transcript against
            // what the engine was asked, never the written caption.
            let said = crate::engine_text_full(sentence, "en");
            writeln!(
                meta,
                "  {{\"index\": {index}, \"engine_text\": {said:?}, \"samples\": {raw}, \"frames\": {frames:.1}, \"eos_frame\": {:.1}}},",
                frames - f64::from(engine.ending.frames_after_eos),
            )
            .unwrap();
            let issued = engine.generation().issue();
            let out = engine
                .speak(sentence, "en", u32::try_from(index).unwrap(), false, issued)
                .unwrap();
            let path = out_dir.join(format!("rust-{index}.wav"));
            let mut w = std::fs::File::create(&path).unwrap();
            let n = u32::try_from(out.part.pcm.len()).unwrap();
            w.write_all(b"RIFF").unwrap();
            w.write_all(&(36 + n).to_le_bytes()).unwrap();
            w.write_all(b"WAVEfmt \x10\0\0\0\x01\0\x01\0").unwrap();
            w.write_all(&24_000u32.to_le_bytes()).unwrap();
            w.write_all(&48_000u32.to_le_bytes()).unwrap();
            w.write_all(&2u16.to_le_bytes()).unwrap();
            w.write_all(&16u16.to_le_bytes()).unwrap();
            w.write_all(b"data").unwrap();
            w.write_all(&n.to_le_bytes()).unwrap();
            w.write_all(&out.part.pcm).unwrap();
        }
        meta.pop();
        meta.pop();
        meta += "\n]\n";
        std::fs::write(out_dir.join("rust.json"), meta).unwrap();
    }

    /// Cancel latency, bounded by one stream chunk. `ptts`'s
    /// `SpeechStream` is an `Iterator` of chunks driven by worker
    /// threads — it offers no hook inside the prefill or per generated
    /// frame, so the generation epoch is checked once per yielded
    /// chunk, and the bound is one *steady-state* chunk (not the first:
    /// it carries the prefill). Opt in with
    /// `DUTIVA_POCKET_ASSETS=<dir>` and `--ignored`; prefill and every
    /// chunk are timed apart and printed, median beside max.
    ///
    /// Run it `--release`: the numbers are the model's, and a debug
    /// build inflates them an order of magnitude — the same machine
    /// measures ~6 s prefill / ~30 s chunks / ~11 s cancel in debug
    /// against ~950 ms chunks and a ~400 ms cancel in release. The
    /// bound (3× the slowest in-flight chunk) holds in either.
    #[test]
    #[ignore = "needs the real weights: DUTIVA_POCKET_ASSETS=<dir>"]
    fn cancel_returns_within_one_chunk() {
        let dir = std::path::PathBuf::from(std::env::var("DUTIVA_POCKET_ASSETS").unwrap());
        let assets = crate::files::VoiceAssets {
            voice_id: "june-pocket@1".into(),
            config: dir.join("config.json"),
            weights: dir.join("model.safetensors"),
            tokenizer: dir.join("tokenizer.json"),
            voice: dir.join("june-pocket.safetensors"),
        }
        .check()
        .unwrap();
        let engine = std::sync::Mutex::new(PocketEngine::load(&assets).unwrap());

        // The profile is taken on the sentence the cancel interrupts —
        // its chunks are the bound, not another line's. Prefill (the
        // voice prompt plus the first frames) is the wait for the
        // stream's first chunk; every later next() is a steady-state
        // chunk. Both are reported, times and sample counts.
        let long = "A short walk after lunch can help you feel more settled \
                    through the afternoon and sleep a little better tonight. "
            .repeat(3);
        assert!(engine.lock().unwrap().fits(&long), "the test line must fit");
        let (first_ms, steady_ms, sizes) = {
            let engine = engine.lock().unwrap();
            let (prepared, _) = ptts::tts_model::prepare_text_prompt(&engine_text(&long, "en"));
            let tokens = engine.session.tokenize(&prepared).unwrap();
            let rng = Box::new(ptts::flow_lm::NormalRng::new(TEMPERATURE, engine.seed).unwrap());
            let mut times = Vec::new();
            let mut sizes = Vec::new();
            let mut at = Instant::now();
            for chunk in engine
                .session
                .stream_tokens(tokens, engine.ending.frames_after_eos as usize, rng)
                .unwrap()
            {
                sizes.push(chunk.unwrap().len());
                times.push(at.elapsed().as_secs_f64() * 1000.0);
                at = Instant::now();
            }
            (times.remove(0), times, sizes)
        };
        let max_ms = steady_ms.iter().copied().fold(0.0, f64::max).max(1.0);
        let median_ms = {
            let mut sorted = steady_ms.clone();
            sorted.sort_by(f64::total_cmp);
            sorted.get(sorted.len() / 2).copied().unwrap_or(0.0)
        };
        eprintln!(
            "prefill+first chunk {first_ms:.1} ms; {} steady chunks median {median_ms:.1} ms, \
             max {max_ms:.1} ms (times {steady_ms:?}; samples {sizes:?})",
            steady_ms.len()
        );
        let generation = engine.lock().unwrap().generation();
        let issued = generation.issue();
        let worker =
            std::thread::spawn(move || engine.lock().unwrap().speak(&long, "en", 1, false, issued));
        // Let it reach the stream loop, then cancel: the wait is the
        // prefill plus a few steady chunks.
        std::thread::sleep(std::time::Duration::from_secs_f64(
            (first_ms + max_ms * 3.0).clamp(200.0, 10_000.0) / 1_000.0,
        ));
        let at = Instant::now();
        generation.cancel();
        let out = worker.join().unwrap();
        let latency_ms = at.elapsed().as_secs_f64() * 1000.0;
        assert!(
            matches!(out, Err(SpeechError::Cancelled)),
            "a cancelled run ends Cancelled, not with audio: {out:?}"
        );
        eprintln!(
            "cancel latency {latency_ms:.1} ms; steady chunk median {median_ms:.1} ms, \
             max {max_ms:.1} ms"
        );
        // The in-flight chunk is the bound; 3× leaves room for the
        // scheduler, as the workers' own handoff adds a little.
        assert!(
            latency_ms <= max_ms * 3.0,
            "cancel waited {latency_ms:.1} ms over a {max_ms:.1} ms steady chunk"
        );
    }

    /// The budget gate is the session's own check, asked before the
    /// model runs: the longest sentence that fits speaks; one token
    /// over is refused by `fits` and the line ends in captions — it
    /// never becomes a mid-call `Model` failure. Opt in with
    /// `DUTIVA_POCKET_ASSETS=<dir>` and `--ignored`.
    #[test]
    #[ignore = "needs the real weights: DUTIVA_POCKET_ASSETS=<dir>"]
    fn the_budget_gate_matches_the_sessions_own_check() {
        let dir = std::path::PathBuf::from(std::env::var("DUTIVA_POCKET_ASSETS").unwrap());
        let assets = crate::files::VoiceAssets {
            voice_id: "june-pocket@1".into(),
            config: dir.join("config.json"),
            weights: dir.join("model.safetensors"),
            tokenizer: dir.join("tokenizer.json"),
            voice: dir.join("june-pocket.safetensors"),
        }
        .check()
        .unwrap();
        let engine = PocketEngine::load(&assets).unwrap();
        let budget = engine.gate.seq_budget;
        let room = budget - engine.gate.prompt_len;
        eprintln!(
            "seq_budget {budget}, prompt_len {}, room {room}, \
             max tokens {}",
            engine.gate.prompt_len,
            ptts::plan::max_tokens_for(room, engine.gate.frame_rate),
        );

        // `fits` is monotone in length: a word a step, the first refusal
        // is the boundary. The primed room (~1,070 tokens) outruns the
        // char gate — 400 "word"s already pass `MAX_SPEAK_CHARS` — so
        // the boundary `fits` reports is the char limit, and every
        // natural sentence under it is one the model can really hold.
        let mut boundary = None;
        for words in 1..1500 {
            let sentence = format!("{}.", "word ".repeat(words));
            if !engine.fits(&sentence) {
                boundary = Some(words);
                break;
            }
        }
        let over = boundary.expect("a 1500-word sentence must not fit");
        let longest = "word ".repeat(over - 1);
        let too_long = "word ".repeat(over);
        assert!(engine.fits(&format!("{longest}.")));
        assert!(!engine.fits(&format!("{too_long}.")));

        // The longest sentence the gate allows speaks.
        let mut engine = engine;
        let issued = engine.generation().issue();
        let out = engine.speak(&format!("{longest}."), "en", 0, false, issued);
        assert!(out.is_ok(), "the longest fitting sentence speaks: {out:?}");

        // And `fits`'s token arm is the session's own arithmetic, not a
        // copy of it: tokenize a text past the room and the same
        // `prompt_len + tokens + frame_budget` it checks crosses
        // `seq_budget` — `stream_tokens` would refuse it up front too.
        // (Numbered words: the BPE merges a repeated "word" run to
        // ~0.3 tokens a word, so repetition alone can't outrun the
        // room.)
        let engine = engine;
        let dense: String = (0..1_500)
            .map(|i| format!("item{i}"))
            .collect::<Vec<_>>()
            .join(" ");
        let (prepared, _) =
            ptts::tts_model::prepare_text_prompt(&engine_text(&format!("{dense}."), "en"));
        let tokens = engine.session.tokenize(&prepared).unwrap();
        assert!(
            engine.gate.prompt_len
                + tokens.len()
                + ptts::plan::frame_budget(tokens.len(), engine.gate.frame_rate)
                > engine.session.seq_budget(),
            "the token arm has to fire somewhere: {} tokens",
            tokens.len()
        );
        assert!(!engine.fits(&format!("{dense}.")));
    }

    /// The gate's arithmetic without the weights: a tokenizer twin,
    /// the prompt's slots and the fixed budget answer `fits` — and
    /// `refuse`'s gates run first.
    #[test]
    fn the_gate_counts_what_the_session_would() {
        // The smallest tokenizer `tokenizers` accepts: "abc" → [1, 2].
        let gate = |seq_budget: usize| FitGate {
            tokenizer: ptts::tok::Tok::from_bytes(
                br#"{"version":"1.0","added_tokens":[],
                    "model":{"type":"Unigram","unk_id":0,
                    "vocab":[["<unk>",0.0],["ab",-1.0],["c",-2.0]]}}"#,
            )
            .unwrap(),
            prompt_len: 10,
            seq_budget,
            frame_rate: 12.5,
        };
        // "ab" → [1]: needed = 10 + 1 + frame_budget(1, 12.5) = 41.
        let needed = 10 + 1 + ptts::plan::frame_budget(1, 12.5);
        let exact = gate(needed);
        assert!(exact.fits("ab"), "needed {needed} sits at the budget");
        assert!(!gate(needed - 1).fits("ab"), "one slot short refuses");
        // `refuse` runs first: empty and over-cap lines never tokenize.
        assert!(!exact.fits(""));
        assert!(!exact.fits(&"a".repeat(2_001)));
    }

    /// How often `fits` refuses real speech: the listening set and a
    /// sample of Mira's own English replies (the listening-test corpus,
    /// `clips/pocket/manifest.json`), tokenized by the gate's twin
    /// tokenizer. Prints each line's count; asserts nothing refuses —
    /// the primed budget covers the char gate at real densities, so a
    /// refusal here means the sizing slipped. Opt in with
    /// `DUTIVA_POCKET_ASSETS=<dir>` and `--ignored`.
    #[test]
    #[ignore = "needs the real weights: DUTIVA_POCKET_ASSETS=<dir>"]
    fn the_gate_refuses_no_real_reply() {
        let dir = std::path::PathBuf::from(std::env::var("DUTIVA_POCKET_ASSETS").unwrap());
        let assets = crate::files::VoiceAssets {
            voice_id: "june-pocket@1".into(),
            config: dir.join("config.json"),
            weights: dir.join("model.safetensors"),
            tokenizer: dir.join("tokenizer.json"),
            voice: dir.join("june-pocket.safetensors"),
        }
        .check()
        .unwrap();
        let engine = PocketEngine::load(&assets).unwrap();
        // The English half of the listening-test corpus: real replies
        // Mira says, longest first. French never reaches the engine —
        // it plans as if the engine were absent.
        let replies = [
            "Whatever today holds, you don’t have to carry it alone. If you need someone now, \
             call or text 9-8-8 (Canada, 24/7), or 911 in immediate danger.",
            "When you’re ready, we could look at what made this week feel so full — gently, at \
             your pace.",
            "Say hi, tell her about your day, or ask her to explain something — she listens.",
            "Thank you for talking with me. I’ll be here whenever you want to talk again.",
            "You set aside CA$1,234.50 for the trip this month — that’s a real step.",
            "Hi, I’m Mira. I’m here to listen — what’s on your mind today?",
            "Software, not a therapist — for emergencies call or text 9-8-8.",
            "That sounds really heavy. It makes sense that you’re tired.",
            "Would you like me to check in with you at 7:30 tonight?",
            "It might help to write down one thing that went well today.",
        ];
        let mut total_chars = 0usize;
        let mut total_tokens = 0usize;
        let mut refused = 0usize;
        for sentence in crate::ending::LISTENING_SET.iter().chain(replies.iter()) {
            let (prepared, _) = ptts::tts_model::prepare_text_prompt(&engine_text(sentence, "en"));
            let tokens = engine.session.tokenize(&prepared).unwrap().len();
            let needed = engine.gate.prompt_len
                + tokens
                + ptts::plan::frame_budget(tokens, engine.gate.frame_rate);
            let fits = engine.fits(sentence);
            refused += usize::from(!fits);
            total_chars += sentence.chars().count();
            total_tokens += tokens;
            eprintln!(
                "  {:>4} chars → {:>4} tokens, needed {:>5} of {} — {}",
                sentence.chars().count(),
                tokens,
                needed,
                engine.gate.seq_budget,
                if fits { "fits" } else { "REFUSED" },
            );
        }
        eprintln!(
            "{:.3} tokens a character over {} real sentences; {refused} refused",
            crate::ending::f64_of(total_tokens) / crate::ending::f64_of(total_chars),
            5 + replies.len(),
        );
        assert_eq!(refused, 0, "a real reply must never refuse");
    }

    /// `fits` is the queue's question while the previous line is still
    /// generating: a `speak` holds the engine's lock, so the gate —
    /// tokenizer twin and fixed numbers, never the lock — must answer
    /// in milliseconds. The wait a locked `fits` imposes is a whole
    /// generation, seconds on a phone. Opt in with
    /// `DUTIVA_POCKET_ASSETS=<dir>` and `--ignored`.
    #[test]
    #[ignore = "needs the real weights: DUTIVA_POCKET_ASSETS=<dir>"]
    fn fits_answers_while_a_speak_holds_the_engine() {
        let dir = std::path::PathBuf::from(std::env::var("DUTIVA_POCKET_ASSETS").unwrap());
        let assets = crate::files::VoiceAssets {
            voice_id: "june-pocket@1".into(),
            config: dir.join("config.json"),
            weights: dir.join("model.safetensors"),
            tokenizer: dir.join("tokenizer.json"),
            voice: dir.join("june-pocket.safetensors"),
        }
        .check()
        .unwrap();
        // The binding's shape: the engine behind one lock, the gate
        // beside it. The lock held on another thread is the wait
        // `speak` imposes — for longer than the assert allows.
        let engine =
            std::sync::Arc::new(std::sync::Mutex::new(PocketEngine::load(&assets).unwrap()));
        let gate = engine.lock().unwrap().fit_gate();
        let (locked_tx, locked_rx) = std::sync::mpsc::channel::<()>();
        let (release_tx, release_rx) = std::sync::mpsc::channel::<()>();
        let holder = std::thread::spawn({
            let engine = std::sync::Arc::clone(&engine);
            move || {
                let _guard = engine.lock().unwrap();
                locked_tx.send(()).unwrap();
                // Held "forever" next to the assertion, not literally:
                // a deadlock still fails on time, never hangs the run.
                let _ = release_rx.recv_timeout(std::time::Duration::from_secs(30));
            }
        });
        locked_rx.recv().unwrap();
        let at = Instant::now();
        assert!(gate.fits("Take a slow breath."), "a fitting line fits");
        let took = at.elapsed();
        eprintln!(
            "fits answered in {:.2} ms under the engine's lock",
            took.as_secs_f64() * 1e3
        );
        assert!(
            took < std::time::Duration::from_millis(500),
            "fits waited {took:?} — a running speak would hold it for a sentence"
        );
        drop(release_tx);
        holder.join().unwrap();
    }
}
