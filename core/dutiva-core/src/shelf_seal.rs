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

/// Opens [`seal`]; `None` means the bytes are not that key/context's envelope.
#[cfg(feature = "shelf_own")]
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
