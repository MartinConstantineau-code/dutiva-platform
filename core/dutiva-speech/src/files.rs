//! The product's own voice assets — model weights, the voice state —
//! are files in app-private storage, and each is read only after its
//! SHA-256 is checked (ADR-0003 amendment: weights and voice state are
//! product assets in app-private storage, checked by hash before use).
//! A file is never logged or copied: it is hashed where it lies and
//! handed to the loader by path.

use std::path::{Path, PathBuf};

use sha2::{Digest, Sha256};

use crate::SpeechError;

/// A file whose content is the hash the recipe named: proven in
/// [`check`], then passed to the loader. The hash is compared against
/// the recipe the voice ships with, so a file replaced or truncated in
/// place is refused before it is opened for reading as a model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckedFile {
    path: PathBuf,
}

impl CheckedFile {
    /// The file's location for loaders that open by path.
    #[must_use]
    pub fn path(&self) -> &Path {
        &self.path
    }
}

/// The files an engine loads: paths only. The hashes they are checked
/// against live in [`crate::approved`], compiled into the engine — the
/// caller cannot supply the list it is checked against, so swapped
/// files beside a swapped manifest are still refused.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VoiceAssets {
    /// The voice to speak in — must name an approved recipe
    /// (`june-pocket@1`); anything else is refused before a file opens.
    pub voice_id: String,
    /// `config.json` — the model's shape and its languages.
    pub config: PathBuf,
    /// The weights file the engine runs (safetensors or GGUF).
    pub weights: PathBuf,
    /// `tokenizer.json` — the checkpoint's own tokenizer.
    pub tokenizer: PathBuf,
    /// The voice state — a `.safetensors` embedding (June's).
    pub voice: PathBuf,
}

impl VoiceAssets {
    /// Hash every file against the voice's compiled-in recipe and hand
    /// the checked set to the loader. The first mismatch refuses the
    /// whole set — a half-verified engine is not an engine.
    ///
    /// # Errors
    /// [`SpeechError::UnknownVoice`] when `voice_id` names no approved
    /// recipe; [`SpeechError::MissingAsset`] when a file is not where
    /// it is looked for; [`SpeechError::AssetHash`] when a file is
    /// there but is not the file the recipe named.
    pub fn check(&self) -> Result<CheckedAssets, SpeechError> {
        let approved = crate::approved::approved_for(&self.voice_id)
            .ok_or_else(|| SpeechError::UnknownVoice(self.voice_id.clone()))?;
        Ok(CheckedAssets {
            config: check(&self.config, approved.config_sha256)?,
            weights: check(&self.weights, approved.weights_sha256)?,
            tokenizer: check(&self.tokenizer, approved.tokenizer_sha256)?,
            voice: check(&self.voice, approved.voice_sha256)?,
            voice_id: approved.voice_id,
            seed: approved.seed,
        })
    }
}

/// A [`VoiceAssets`] whose four files each passed their hash check.
#[derive(Debug, Clone)]
pub struct CheckedAssets {
    /// The voice's approved record id (`june-pocket@1`).
    pub voice_id: &'static str,
    /// The recipe's approved noise seed — the engine reads it from
    /// here, never from the caller.
    pub seed: u64,
    /// Checked `config.json`.
    pub config: CheckedFile,
    /// Checked weights.
    pub weights: CheckedFile,
    /// Checked `tokenizer.json`.
    pub tokenizer: CheckedFile,
    /// Checked voice state.
    pub voice: CheckedFile,
}

/// Stream `path` through SHA-256 — never read whole, never copied —
/// and compare to `expected_hex` (lower-case hex, as the recipe writes
/// it).
///
/// # Errors
/// [`SpeechError::MissingAsset`] / [`SpeechError::AssetHash`].
fn check(path: &PathBuf, expected_hex: &str) -> Result<CheckedFile, SpeechError> {
    if !path.is_file() {
        return Err(SpeechError::MissingAsset(path.display().to_string()));
    }
    let mut file = std::fs::File::open(path)
        .map_err(|_| SpeechError::MissingAsset(path.display().to_string()))?;
    let mut hasher = Sha256::new();
    std::io::copy(&mut file, &mut hasher)
        .map_err(|_| SpeechError::MissingAsset(path.display().to_string()))?;
    let got = format!("{:x}", hasher.finalize());
    if got != expected_hex.to_ascii_lowercase() {
        return Err(SpeechError::AssetHash(path.display().to_string()));
    }
    Ok(CheckedFile { path: path.clone() })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tmp(content: &[u8]) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("dutiva-speech-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let p = dir.join(format!("{}.bin", hex(content)));
        std::fs::write(&p, content).unwrap();
        p
    }

    fn hex(content: &[u8]) -> String {
        format!("{:x}", Sha256::digest(content))
    }

    #[test]
    fn a_file_loads_only_as_the_file_the_recipe_named() {
        let p = tmp(b"june-pocket");
        let good = check(&p, &hex(b"june-pocket")).unwrap();
        assert_eq!(good.path(), p.as_path());
        assert_eq!(
            check(&p, &hex(b"other")),
            Err(SpeechError::AssetHash(p.display().to_string())),
            "a replaced file is refused"
        );
        assert_eq!(
            check(&p, "ZZZ"),
            Err(SpeechError::AssetHash(p.display().to_string())),
            "case and garbage are refused alike"
        );
        let missing = p.with_file_name("nope.bin");
        assert_eq!(
            check(&missing, ""),
            Err(SpeechError::MissingAsset(missing.display().to_string()))
        );
    }
}
