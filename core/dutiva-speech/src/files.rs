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

    #[test]
    fn a_whole_set_fails_with_its_typed_kind_before_any_load() {
        let dir = std::env::temp_dir().join(format!("dutiva-assets-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let assets = |d: &Path| VoiceAssets {
            voice_id: "june-pocket@1".into(),
            config: d.join("config.json"),
            weights: d.join("model.safetensors"),
            tokenizer: d.join("tokenizer.json"),
            voice: d.join("june-pocket.safetensors"),
        };
        // An empty directory: the first file looked for is missing,
        // before any model code runs.
        assert!(matches!(
            assets(&dir).check(),
            Err(SpeechError::MissingAsset(ref p)) if p.ends_with("config.json")
        ));
        // A voice no recipe approved: refused before a file opens.
        let mut stranger = assets(&dir);
        stranger.voice_id = "someone-else@1".into();
        assert!(matches!(
            stranger.check(),
            Err(SpeechError::UnknownVoice(ref v)) if v == "someone-else@1"
        ));
        // Files are there but not the recipe's: hash, not presence.
        for name in [
            "config.json",
            "model.safetensors",
            "tokenizer.json",
            "june-pocket.safetensors",
        ] {
            std::fs::write(dir.join(name), b"not june").unwrap();
        }
        assert!(matches!(
            assets(&dir).check(),
            Err(SpeechError::AssetHash(ref p)) if p.ends_with("config.json")
        ));
    }

    /// The real assets, tampered: a weights file one byte changed, a
    /// missing file, an altered `manifest.json`, an empty directory.
    /// Each fails with its typed kind before the model loads — and the
    /// manifest one does not change the answer at all, because the
    /// recipe the files are checked against is compiled in
    /// ([`crate::approved`]), never read from the directory. Opt in
    /// with `DUTIVA_POCKET_ASSETS=<dir>` and `--ignored`.
    #[test]
    #[ignore = "needs the real weights: DUTIVA_POCKET_ASSETS=<dir>"]
    fn tampered_assets_fail_with_their_typed_kind() {
        let src = std::path::PathBuf::from(std::env::var("DUTIVA_POCKET_ASSETS").unwrap());
        let work = std::env::temp_dir().join(format!("dutiva-tamper-{}", std::process::id()));
        std::fs::create_dir_all(&work).unwrap();
        let names = [
            "config.json",
            "model.safetensors",
            "tokenizer.json",
            "june-pocket.safetensors",
        ];
        let copy = |d: &Path| {
            for name in names {
                std::fs::copy(src.join(name), d.join(name)).unwrap();
            }
        };
        let assets = |d: &Path| VoiceAssets {
            voice_id: "june-pocket@1".into(),
            config: d.join("config.json"),
            weights: d.join("model.safetensors"),
            tokenizer: d.join("tokenizer.json"),
            voice: d.join("june-pocket.safetensors"),
        };

        // Untouched copy: passes (and proves the copy is complete).
        copy(&work);
        assets(&work).check().unwrap();

        // An altered manifest changes nothing — it is never read.
        std::fs::write(work.join("manifest.json"), b"{\"weights_sha256\": \"0\"}").unwrap();
        assets(&work).check().unwrap();

        // One byte changed in the weights.
        let weights = work.join("model.safetensors");
        let mut bytes = std::fs::read(&weights).unwrap();
        bytes[0] ^= 0xFF;
        std::fs::write(&weights, &bytes).unwrap();
        assert!(
            matches!(
                assets(&work).check(),
                Err(SpeechError::AssetHash(ref p)) if p.ends_with("model.safetensors")
            ),
            "a changed byte must fail the weights' hash"
        );

        // A missing file, with the rest intact.
        std::fs::copy(src.join("model.safetensors"), &weights).unwrap();
        std::fs::remove_file(work.join("tokenizer.json")).unwrap();
        assert!(
            matches!(
                assets(&work).check(),
                Err(SpeechError::MissingAsset(ref p)) if p.ends_with("tokenizer.json")
            ),
            "a missing file is its own kind"
        );

        // An empty directory.
        let empty = work.join("empty");
        std::fs::create_dir_all(&empty).unwrap();
        assert!(matches!(
            assets(&empty).check(),
            Err(SpeechError::MissingAsset(ref p)) if p.ends_with("config.json")
        ));
        std::fs::remove_dir_all(&work).ok();
    }
}
