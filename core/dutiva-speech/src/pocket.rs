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
}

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
            generation: Generation::default(),
            seed,
            ending: crate::ending::ENDING,
        })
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

    /// Cancel latency, bounded by one chunk. The stream loop checks the
    /// generation epoch before consuming each chunk, so a `cancel`
    /// during a run returns after at most the one chunk already in
    /// flight — never after the whole sentence. Opt in with
    /// `DUTIVA_POCKET_ASSETS=<dir>` and `--ignored`; the chunk duration
    /// it measures is printed (a chunk is one 80 ms frame of audio —
    /// its wall time is the generation speed's).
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

        // One stream chunk's wall-clock time, measured on a warm-up
        // line spoken through the same stream path `generate` uses: a
        // chunk is what `stream_tokens` yields, several 80 ms frames —
        // the epoch is checked once per chunk, so one chunk's wall
        // time is the cancel bound.
        let (chunks, warm_ms) = {
            let engine = engine.lock().unwrap();
            let (prepared, _) =
                ptts::tts_model::prepare_text_prompt(&engine_text("A short walk.", "en"));
            let tokens = engine.session.tokenize(&prepared).unwrap();
            let rng = Box::new(ptts::flow_lm::NormalRng::new(TEMPERATURE, engine.seed).unwrap());
            let at = Instant::now();
            let mut chunks = 0usize;
            for chunk in engine
                .session
                .stream_tokens(tokens, engine.ending.frames_after_eos as usize, rng)
                .unwrap()
            {
                chunk.unwrap();
                chunks += 1;
            }
            (chunks, at.elapsed().as_secs_f64() * 1000.0)
        };
        let chunk_ms = warm_ms / crate::ending::f64_of(chunks.max(1));
        assert!(chunk_ms > 0.0);

        // A long sentence mid-run: cancel from outside while the model
        // generates. `speak` must return Cancelled after at most the
        // in-flight chunk. (The session's KV budget is primed at ~800
        // tokens — a ~1,100-char sentence already overruns it and fails
        // typed `Model`, so this stays well under: the gate allows
        // longer sentences than the primed session can hold.)
        let long = "A short walk after lunch can help you feel more settled \
                    through the afternoon and sleep a little better tonight. "
            .repeat(3);
        let generation = engine.lock().unwrap().generation();
        let issued = generation.issue();
        let worker =
            std::thread::spawn(move || engine.lock().unwrap().speak(&long, "en", 1, false, issued));
        // Let it reach the stream loop, then cancel.
        std::thread::sleep(std::time::Duration::from_secs_f64(
            (chunk_ms * 5.0).clamp(200.0, 5_000.0) / 1_000.0,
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
            "cancel latency {latency_ms:.1} ms; chunk {chunk_ms:.1} ms \
             (bound: the in-flight chunk, so ≤ 3× here for scheduler slack)"
        );
        assert!(
            latency_ms <= chunk_ms * 3.0,
            "cancel waited {latency_ms:.1} ms over a {chunk_ms:.1} ms chunk"
        );
    }
}
