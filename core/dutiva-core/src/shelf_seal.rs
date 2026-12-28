//! Library's small authenticated envelopes outside `shelf@2` chunks:
//! `nonce (24) ‖ ciphertext`, XChaCha20-Poly1305 with `ad` bound. The
//! construction is shared by the member-hosted mirror records and the
//! hosted device-label ciphertext so two paths cannot drift apart.

use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use chacha20poly1305::{Key, XChaCha20Poly1305, XNonce};

use crate::shelf_crypt::SecretKey;

/// Seals `plain`, or returns `None` when the operating system cannot
/// provide a random nonce. Encryption itself is length-safe here.
pub(crate) fn seal(key: &SecretKey, ad: &str, plain: &[u8]) -> Option<Vec<u8>> {
    let mut nonce = [0u8; 24];
    getrandom::fill(&mut nonce).ok()?;
    let ct = XChaCha20Poly1305::new(&Key::from(*key.expose()))
        .encrypt(
            &XNonce::from(nonce),
            Payload {
                msg: plain,
                aad: ad.as_bytes(),
            },
        )
        .ok()?;
    Some([nonce.as_slice(), &ct].concat())
}

/// Seals one operation deterministically. `operation_id` is already a keyed
/// deterministic function of the exact semantic write, so deriving the nonce
/// from it under a separate key makes regeneration after losing an unpersisted
/// browser envelope byte-for-byte identical without making independent writes
/// share a nonce.
pub(crate) fn seal_deterministic(
    key: &SecretKey,
    ad: &str,
    plain: &[u8],
    operation_id: &str,
) -> Option<Vec<u8>> {
    let nonce_key = blake3::derive_key(
        "dutiva library deterministic envelope nonce v1",
        key.expose(),
    );
    let mut hash = blake3::Hasher::new_keyed(&nonce_key);
    hash.update(&(ad.len() as u64).to_le_bytes());
    hash.update(ad.as_bytes());
    hash.update(operation_id.as_bytes());
    hash.update(&(plain.len() as u64).to_le_bytes());
    hash.update(plain);
    let mut nonce = [0u8; 24];
    nonce.copy_from_slice(&hash.finalize().as_bytes()[..24]);
    let ct = XChaCha20Poly1305::new(&Key::from(*key.expose()))
        .encrypt(
            &XNonce::from(nonce),
            Payload {
                msg: plain,
                aad: ad.as_bytes(),
            },
        )
        .ok()?;
    Some([nonce.as_slice(), &ct].concat())
}

/// Opens [`seal`]; `None` means the bytes are not that key/context's envelope.
pub(crate) fn open(key: &SecretKey, ad: &str, sealed: &[u8]) -> Option<Vec<u8>> {
    let (nonce, ct) = sealed.split_at(24.min(sealed.len()));
    let nonce: &[u8; 24] = nonce.try_into().ok()?;
    XChaCha20Poly1305::new(&Key::from(*key.expose()))
        .decrypt(
            &XNonce::from(*nonce),
            Payload {
                msg: ct,
                aad: ad.as_bytes(),
            },
        )
        .ok()
}
