//! Library's sealed collection metadata plaintext and compression envelope.
//! The person-hosted (`own`) and Dutiva-hosted (`synced`) routes share this
//! collection format under the library key; transport and ordering remain
//! separate. Item records remain `own`-local until hosted item sync exists.

use serde::{Deserialize, Serialize};

use crate::error::{CoreError, Result};
use crate::shelf::invalid;

/// The sealed collection record: `v` pins the shape.
#[derive(Serialize, Deserialize)]
pub(crate) struct CollRecord {
    pub(crate) v: u8,
    pub(crate) id: String,
    pub(crate) name: String,
    pub(crate) created_at: String,
    pub(crate) updated_at: String,
}

/// A record's plaintext before sealing. JSON is compressible, and the
/// hex inside it carries only half its entropy in a byte, so a large
/// film's manifest would otherwise cross the member-endpoint response
/// ceiling. `1` marks zstd; an uncompressed record still starts with `{`.
pub(crate) fn record_json<T: Serialize>(record: &T) -> Result<Vec<u8>> {
    let json = serde_json::to_vec(record)?;
    let compressed = zstd::bulk::compress(&json, 3).map_err(|_| CoreError::Store("zstd".into()))?;
    if compressed.len() + 1 < json.len() {
        Ok([&[1], compressed.as_slice()].concat())
    } else {
        Ok(json)
    }
}

/// `record_json`'s inverse. The authenticated encryption has already
/// proven this came from a key holder before anything decompresses.
pub(crate) fn record_opened(plain: &[u8]) -> Result<Vec<u8>> {
    if plain.first() == Some(&1) {
        // 128 MiB is past a 64 GiB item's manifest encoded as hex. This
        // is a memory ceiling, not a security boundary: the plaintext was
        // authenticated before decompression.
        zstd::bulk::decompress(&plain[1..], 128 * 1024 * 1024).map_err(|_| invalid("unreadable"))
    } else {
        Ok(plain.to_vec())
    }
}
