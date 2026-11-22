//! Compute June's Pocket TTS voice state once, offline, and write the
//! asset set `dutiva-speech` loads: `config.json`, `model.safetensors`,
//! `tokenizer.json`, `june-pocket.safetensors`, the recipe and a
//! manifest of every file's SHA-256.
//!
//! ```text
//! HF_TOKEN=… cargo run -p pocket-voice -- \
//!     --approve "founder listening test 2026-11-…" --out assets/june-pocket
//! ```
//!
//! `HF_TOKEN` stays in the environment (the gated `kyutai/pocket-tts`
//! needs it only for the speaker encoder the shipped weights zero out);
//! it is never an argument, a log or a file.

use anyhow::Context as _;
use std::collections::HashMap;
use std::path::{Path, PathBuf};

use clap::Parser;
use sha2::{Digest, Sha256};

/// The pinned `kyutai/pocket-tts-without-voice-cloning` revision the
/// shipped weights and tokenizer come from (ungated).
const MODEL_REV: &str = "a7056f505a4a8ca72d8b5fb1440071d6f1a35739";

/// The pinned `kyutai/pocket-tts` revision the speaker-encoder weights
/// come from (gated — the only thing the token buys).
const ENCODER_REV: &str = "db04f0e653473e5c7333c69686ac92b7460b0c1d";

/// The donor clip in `kyutai/tts-voices` (CC0, ungated), pinned.
const CLIP: &str = "voice-donations/3973_enhanced.wav";
const CLIP_REV: &str = "323332d33f997de8394f24a193e1a76df720e01a";

/// The config's name in the recipe.
const CONFIG: &str = "english_2026-10";

/// The voice the state stands for (never `june@1` — two engines, two
/// voices: ADR-0004 amendment, rule 3).
const VOICE_ID: &str = "june-pocket@1";

/// `english_2026-10`'s `config.json` in xn-ptts's schema — the same
/// translation Kyutai's own Rust CLI makes of
/// `pocket_tts/config/english_2026-10.yaml` (`insert_bos_before_voice`
/// becomes the `speaker_wavs` prefix sink and `cfg_null_audio_empty`).
const CONFIG_JSON: &str = r#"{
  "flow_lm": {
    "d_model": 1024, "num_heads": 16, "num_layers": 6,
    "dim_feedforward": 4096, "max_period": 10000.0,
    "n_bins": 4000, "lut_dim": 1024,
    "flow_dim": 512, "flow_depth": 6, "ldim": 32,
    "flow_type": "lsd",
    "z_dim": null, "attn_dim": null, "num_kv_heads": null, "lut_rank": null
  },
  "mimi": {
    "channels": 1, "sample_rate": 24000, "frame_rate": 12.5,
    "dimension": 512,
    "quantizer_dimension": 32, "quantizer_output_dimension": 512,
    "n_filters": 64, "n_residual_layers": 1, "ratios": [6, 5, 4],
    "kernel_size": 7, "last_kernel_size": 3, "residual_kernel_size": 3,
    "dilation_base": 2, "compress": 2,
    "transformer_d_model": 512, "transformer_num_heads": 8,
    "transformer_num_layers": 2, "transformer_layer_scale": 0.01,
    "transformer_context": 249, "transformer_max_period": 10000.0,
    "transformer_dim_feedforward": 2048,
    "downsample_channel_wise": false, "inner_dim": 32
  },
  "prefix_sinks": {"speaker_wavs": {}},
  "cfg_null_audio_empty": true,
  "lsd_decode_steps": 1,
  "eos_threshold": -4.0,
  "model_id": null
}"#;

#[derive(Parser, Debug)]
#[command(
    name = "pocket-voice",
    about = "June's Pocket TTS voice state and asset set"
)]
struct Args {
    /// The gated checkpoint file holding the speaker encoder
    /// (`tts_*.safetensors` at the repo root), local or absent to fetch
    /// it at [`ENCODER_REV`] — the download reads `HF_TOKEN` from the
    /// environment.
    #[arg(long)]
    encoder_weights: Option<PathBuf>,

    /// A local clip instead of the pinned donor file's download.
    #[arg(long)]
    clip: Option<PathBuf>,

    /// The noise seed the recipe records and the engine derives per
    /// sentence from.
    #[arg(long, default_value = "4242424242424242")]
    seed: u64,

    /// The listening-test approval note. Without it the recipe is
    /// written as a candidate.
    #[arg(long)]
    approve: Option<String>,

    /// Where the asset set is written.
    #[arg(long, default_value = ".")]
    out: PathBuf,

    /// Check-only mode: read `manifest.json` + `june-pocket@1.recipe.json`
    /// in this asset dir, regenerate the engine's `approved.rs` and
    /// compare it to the checked-in file. No downloads, no writing —
    /// exits non-zero on a drift.
    #[arg(long)]
    check: Option<PathBuf>,
}

fn sha256_file(path: &Path) -> anyhow::Result<String> {
    let mut file = std::fs::File::open(path)?;
    let mut hasher = Sha256::new();
    std::io::copy(&mut file, &mut hasher)?;
    Ok(format!("{:x}", hasher.finalize()))
}

/// One file of `owner/repo` at `revision` (the Hub cache answers
/// repeat runs).
fn fetch(owner: &str, repo: &str, file: &str, revision: &str) -> anyhow::Result<PathBuf> {
    let client = hf_hub::HFClientSync::new()?;
    Ok(client
        .model(owner, repo)
        .download_file()
        .filename(file.to_owned())
        .revision(revision.to_owned())
        .send()?)
}

#[allow(clippy::too_many_lines)] // the pipeline is one story; its steps are marked
/// Render `approved.rs` from a manifest + recipe — deterministic, so
/// `--check` is a byte comparison, not a parse.
fn render_approved(voice_id: &str, seed: u64, m: &serde_json::Map<String, serde_json::Value>) -> String {
    let sha = |k: &str| m[k].as_str().unwrap();
    format!(
        r#"//! The voices the engine may load, compiled in: the recipe's own
//! manifest, as constants in the binary. The app hands the engine
//! paths, never hashes — so swapped files plus a swapped manifest can
//! no longer pass the check ([`crate::files::VoiceAssets::check`]).
//!
//! @generated by `tool/pocket_voice` from `manifest.json` +
//! `{{voice_id}}.recipe.json` (`--check` regenerates and diffs).

/// One recipe's approved record: its voice id, the noise seed it
/// approved, and each file's SHA-256 as the recipe's manifest wrote it.
#[derive(Debug, Clone, Copy)]
pub struct ApprovedVoice {{
    /// The voice id the recipe named (`{voice_id}`).
    pub voice_id: &'static str,
    /// The noise seed the recipe approved.
    pub seed: u64,
    /// `config.json`'s SHA-256, hex.
    pub config_sha256: &'static str,
    /// The weights file's SHA-256, hex.
    pub weights_sha256: &'static str,
    /// The same weights as Kyutai publishes them, at the pinned
    /// revision: what a browser downloads, renaming the one tensor the
    /// shipped file carries renamed (`flow_lm.bos_before_voice`) as it
    /// loads.
    pub upstream_weights_sha256: &'static str,
    /// `tokenizer.json`'s SHA-256, hex.
    pub tokenizer_sha256: &'static str,
    /// The voice state's SHA-256, hex.
    pub voice_sha256: &'static str,
}}

/// `{voice_id}` — the recipe `{{recipe id}}`'s approved set.
pub const {const_name}: ApprovedVoice = ApprovedVoice {{
    voice_id: "{voice_id}",
    seed: {seed},
    config_sha256: "{config}",
    weights_sha256: "{weights}",
    upstream_weights_sha256: "{upstream}",
    tokenizer_sha256: "{tokenizer}",
    voice_sha256: "{voice}",
}};

/// Every voice the engine may load. A new voice lands here by recipe —
/// never by what a caller says its files hash to.
pub const APPROVED: &[ApprovedVoice] = &[{const_name}];

/// The approved record for `voice_id`, or `None` when the voice is not
/// one the engine may load.
#[must_use]
pub fn approved_for(voice_id: &str) -> Option<ApprovedVoice> {{
    APPROVED.iter().copied().find(|v| v.voice_id == voice_id)
}}
"#,
        const_name = voice_id.to_uppercase().replace(['-', '@', '.'], "_"),
        seed = seed,
        config = sha("config.json"),
        weights = sha("model.safetensors"),
        upstream = sha("upstream/model.safetensors"),
        tokenizer = sha("tokenizer.json"),
        voice = sha("june-pocket.safetensors"),
    )
}

/// `--check`: rebuild `approved.rs` from the asset dir and compare.
fn run_check(dir: &Path) -> anyhow::Result<()> {
    let manifest: serde_json::Map<String, serde_json::Value> =
        serde_json::from_str(&std::fs::read_to_string(dir.join("manifest.json"))?)?;
    let recipe: serde_json::Value = serde_json::from_str(&std::fs::read_to_string(
        dir.join("june-pocket@1.recipe.json"),
    )?)?;
    let voice_id = recipe["id"].as_str().context("recipe id")?;
    let seed = recipe["seed"].as_u64().context("recipe seed")?;
    let expected = render_approved(voice_id, seed, &manifest);
    // The generated file embeds the recipe id in one doc line; normalize
    // it the way the checked-in file writes it before comparing.
    let expected = expected.replace("the recipe `{recipe id}`'s approved set", "the approved recipe's set");
    let target = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../core/dutiva-speech/src/approved.rs");
    let actual = std::fs::read_to_string(&target)
        .with_context(|| format!("read {}", target.display()))?;
    anyhow::ensure!(
        actual == expected,
        "approved.rs drifted — rerun the tool or fix the manifest ({})",
        target.display()
    );
    println!("approved.rs matches manifest.json + recipe for {voice_id}");
    Ok(())
}

fn main() -> anyhow::Result<()> {
    let args = Args::parse();
    if let Some(dir) = &args.check {
        return run_check(dir);
    }
    let out = &args.out;
    std::fs::create_dir_all(out)?;

    // 1. The donor clip is fetched, hashed, encoded.
    let clip = match args.clip {
        Some(p) => p,
        None => fetch("kyutai", "tts-voices", CLIP, CLIP_REV)?,
    };
    let clip_sha = sha256_file(&clip)?;
    println!("clip: {} ({clip_sha})", clip.display());

    // 2. The config the assets are built against — emitted, not
    //    downloaded, so the translation is reviewable in one place.
    let config_path = out.join("config.json");
    std::fs::write(&config_path, CONFIG_JSON)?;
    let config: ptts::tts_model::TTSConfig =
        serde_json::from_str(CONFIG_JSON).map_err(|e| anyhow::anyhow!("config.json: {e}"))?;

    // 3. The shipped weights + tokenizer (ungated, encoder zeroed) —
    //    the files the app carries.
    let weights_src = fetch(
        "kyutai",
        "pocket-tts-without-voice-cloning",
        "languages/english_2026-10/model.safetensors",
        MODEL_REV,
    )?;
    // pocket-tts stores `insert_bos_before_voice` as the learnt
    // `flow_lm.bos_before_voice` row; xn-ptts models the same position
    // as the `speaker_wavs` prefix sink. Kyutai's own CLI renames it at
    // load (`weights.rs`); the shipped file carries the rename so the
    // app's runtime never remaps anything.
    let weights = out.join("model.safetensors");
    {
        let mut tensors = xn::safetensors::load_from_file(&weights_src, &xn::CpuDevice)?;
        let bos = tensors
            .remove("flow_lm.bos_before_voice")
            .ok_or_else(|| anyhow::anyhow!("flow_lm.bos_before_voice not in the weights"))?;
        tensors.insert(
            "flow_lm.condition_provider.conditioners.speaker_wavs.sink".to_string(),
            bos,
        );
        xn::safetensors::save_with_data_info(&tensors, None, &weights)?;
    }
    let tok_src = fetch(
        "kyutai",
        "pocket-tts-without-voice-cloning",
        "languages/english_2026-10/tokenizer.json",
        MODEL_REV,
    )?;
    let tokenizer = out.join("tokenizer.json");
    std::fs::copy(&tok_src, &tokenizer)?;

    // 4. June's voice: the gated encoder weights encode the clip.
    let enc_weights = match args.encoder_weights {
        Some(p) => p,
        None => fetch(
            "kyutai",
            "pocket-tts",
            "languages/english_2026-10/model.safetensors",
            ENCODER_REV,
        )?,
    };
    let dev = xn::CpuDevice;
    let vb = ptts::loader::load_weights::<xn::Unquantized<f32, xn::CpuDevice>>(&enc_weights, &dev)?;
    let mimi_enc: ptts::tts_model::MimiEnc<xn::Unquantized<f32, xn::CpuDevice>> =
        ptts::tts_model::MimiEnc::load(&vb, &config)?;

    let speaker_sr = config.speaker_mimi_cfg().sample_rate;
    let (mut pcm, sr) = ptts::audio::decode_file(&clip)?;
    ptts::utils::normalize_loudness(&mut pcm, sr)?;
    let pcm = ptts::audio::resample(pcm, sr as usize, speaker_sr)?;
    let pcm = if pcm.len() > speaker_sr * 10 {
        pcm[..speaker_sr * 10].to_vec()
    } else {
        pcm
    };
    let emb = mimi_enc.encode_audio(&xn::Tensor::from_vec(pcm, (1, 1, ()), &dev)?)?;

    let state_path = out.join("june-pocket.safetensors");
    let tensors = HashMap::from([("emb".to_string(), xn::TypedTensor::F32(emb))]);
    let data_info = HashMap::from([(
        "model_ext".to_string(),
        config.model_ext().unwrap_or("unknown".to_owned()),
    )]);
    xn::safetensors::save_with_data_info(&tensors, Some(data_info), &state_path)?;

    // 5. The manifest — every asset's SHA-256, what the app checks
    //    against — and the recipe the core's rule reads.
    let sha = |name: &str| sha256_file(&out.join(name));
    let manifest = serde_json::json!({
        "config.json": sha("config.json")?,
        "model.safetensors": sha("model.safetensors")?,
        "upstream/model.safetensors": sha256_file(&weights_src)?,
        "tokenizer.json": sha("tokenizer.json")?,
        "june-pocket.safetensors": sha("june-pocket.safetensors")?,
    });
    std::fs::write(
        out.join("manifest.json"),
        serde_json::to_string_pretty(&manifest)?,
    )?;

    let recipe = dutiva_core::speech::VoiceRecipe {
        id: VOICE_ID.to_owned(),
        clip_sha256: clip_sha,
        model: "pocket-tts".to_owned(),
        model_version: format!("{CONFIG}@{MODEL_REV}"),
        settings: serde_json::json!({
            "temperature": 0.3,
            "frames_after_eos": dutiva_speech::FRAMES_AFTER_EOS,
            "weights_repo": format!("kyutai/pocket-tts-without-voice-cloning@{MODEL_REV}"),
            "encoder_repo": format!("kyutai/pocket-tts@{ENCODER_REV}"),
            "clip": format!("kyutai/tts-voices/{CLIP}@{CLIP_REV}"),
        })
        .as_object()
        .cloned()
        .unwrap_or_default()
        .into_iter()
        .collect(),
        seed: args.seed,
        approval: args.approve.unwrap_or_default(),
    };
    let recipe_json = recipe.to_json();
    std::fs::write(out.join("june-pocket@1.recipe.json"), &recipe_json)?;

    let problems = dutiva_core::speech::recipe_problems(Some(&recipe_json), VOICE_ID);
    println!("assets in {}", out.display());
    println!("{manifest}");
    if problems.is_empty() {
        println!("recipe approved — the voice may be reported as {VOICE_ID}");
    } else {
        println!("recipe problems (the core refuses it): {problems:?}");
    }
    Ok(())
}
