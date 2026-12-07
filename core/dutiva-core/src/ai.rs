//! The memory embedding rung, on the device only.
//!
//! Blink is a trained static neural embedding model: one multilingual token
//! embedding table with mean pooling, not a transformer and never a network
//! service. The shared model store supplies its pinned tokenizer, weights and
//! config; the core keeps the loaded model in memory, computes vectors in the
//! vault's process, and never sends a vector anywhere.

use std::sync::{OnceLock, RwLock};

use model2vec_rs::model::StaticModel;

use crate::error::{CoreError, Result};

/// The embedder version written beside each vector.
pub(crate) const EMBEDDING_MODEL: &str = "blink-multilingual-64m-int8-v1";
/// Blink's vector width. It matches the vault width used by the first
/// embedder, so stored vector serialization does not change shape.
pub(crate) const DIMENSIONS: usize = 256;

static EMBEDDER: OnceLock<RwLock<Option<StaticModel>>> = OnceLock::new();

fn cell() -> &'static RwLock<Option<StaticModel>> {
    EMBEDDER.get_or_init(|| RwLock::new(None))
}

fn invalid_model() -> CoreError {
    CoreError::Store("invalid_embedding_model".into())
}

/// Installs the pinned embedding model's bytes for this process. The host
/// verifies the model store pin before calling; this call checks that the
/// pieces parse and produce the vector width the vault expects.
///
/// # Errors
/// A store-shaped `invalid_embedding_model` error when the bytes are not a
/// readable 256-dimensional `Model2Vec` static model.
pub fn install_embedding_model(
    tokenizer_bytes: &[u8],
    model_bytes: &[u8],
    config_bytes: &[u8],
) -> Result<()> {
    let model = StaticModel::from_bytes(tokenizer_bytes, model_bytes, config_bytes, Some(true))
        .map_err(|_| invalid_model())?;
    if model.dim() != DIMENSIONS {
        return Err(invalid_model());
    }
    *cell()
        .write()
        .unwrap_or_else(std::sync::PoisonError::into_inner) = Some(model);
    Ok(())
}

/// Whether the neural embedding model is installed in this process.
#[must_use]
pub fn embedding_model_ready() -> bool {
    cell()
        .read()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
        .is_some()
}

/// The installed embedder's version, or `none` until the host installs it.
#[must_use]
pub fn embedding_model_version() -> &'static str {
    if embedding_model_ready() {
        EMBEDDING_MODEL
    } else {
        "none"
    }
}

/// Embeds text as a unit vector. Without the model this is the zero vector:
/// every memory then ties at score zero and retrieval keeps its newest-first
/// order rather than pretending a lexical match is semantic similarity.
pub(crate) fn embed(text: &str) -> Vec<f32> {
    let guard = cell()
        .read()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    guard
        .as_ref()
        .map_or_else(|| vec![0.0_f32; DIMENSIONS], |m| m.encode_single(text))
}

/// Cosine similarity of two unit vectors (a dot product). Missing or
/// malformed vectors never match.
pub(crate) fn cosine(a: &[f32], b: &[f32]) -> f32 {
    if a.len() != DIMENSIONS || b.len() != DIMENSIONS {
        return 0.0;
    }
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}

pub(crate) fn vector_bytes(v: &[f32]) -> Vec<u8> {
    v.iter().flat_map(|x| x.to_le_bytes()).collect()
}

pub(crate) fn vector_read(bytes: &[u8]) -> Option<Vec<f32>> {
    if bytes.len() != DIMENSIONS * 4 {
        return None;
    }
    Some(
        bytes
            .as_chunks::<4>()
            .0
            .iter()
            .map(|b| f32::from_le_bytes(*b))
            .collect(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn vectors_round_trip() {
        let v = vec![0.25_f32; DIMENSIONS];
        assert_eq!(vector_read(&vector_bytes(&v)), Some(v));
    }

    #[test]
    fn malformed_vectors_do_not_match() {
        assert_eq!(cosine(&[1.0], &[1.0]), 0.0);
    }

    /// Manual validation against the pinned upstream artifacts, which are far
    /// too large to commit. Put `tokenizer.json`, `model.safetensors` and
    /// `config.json` under `/tmp/blink/` and run with `--ignored`.
    #[test]
    #[ignore = "needs the pinned 76 MB Blink artifacts under /tmp/blink"]
    fn blink_semantics_beat_an_unrelated_turn() {
        let read = |name| std::fs::read(format!("/tmp/blink/{name}")).expect(name);
        install_embedding_model(
            &read("tokenizer.json"),
            &read("model.safetensors"),
            &read("config.json"),
        )
        .expect("blink installs");
        assert!(embedding_model_ready());
        assert_eq!(embedding_model_version(), EMBEDDING_MODEL);

        let memory = embed("Je me sens plus calme quand je marche après le souper");
        let query = embed("evening walks help me feel calm");
        let unrelated = embed("quarterly revenue margin");
        assert!(
            cosine(&memory, &query) > cosine(&memory, &unrelated) + 0.2,
            "similar {} unrelated {}",
            cosine(&memory, &query),
            cosine(&memory, &unrelated)
        );
    }
}
