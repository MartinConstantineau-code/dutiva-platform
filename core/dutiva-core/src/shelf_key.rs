//! Library's recovery and device-transfer codes (ADR-0028, decision 3).
//!
//! A recovery code is the library key itself, encoded for a person to print
//! or keep in a password manager. A device transfer never puts that key in
//! a code: the receiving device shows an ephemeral X25519 public key, the
//! device already holding the library wraps the library key to it, and the
//! receiving device opens the reply. The reply is safe to copy because the
//! key inside it is sealed; the invitation is only safe to copy when both
//! devices compare the invitation check the app shows, since a substituted
//! invitation is an active key-theft attempt. Scanning plus that comparison
//! is why the app presents the codes as QR codes as well as text.

use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use chacha20poly1305::{Key, XChaCha20Poly1305, XNonce};
use x25519_dalek::{PublicKey, StaticSecret};

use crate::shelf_crypt::SecretKey;

const ALPHABET: &[u8; 32] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZ234567";
const RECOVERY_PREFIX: &str = "DLR1";
const INVITE_PREFIX: &str = "DLT1";
const OFFER_PREFIX: &str = "DLT2";
const VERSION: u8 = 1;
const RECOVERY_BYTES: usize = 1 + 32 + 4;
const INVITE_BYTES: usize = 1 + 32;
/// Version, the sender's public key, the nonce, the wrapped library key
/// and its Poly1305 tag.
const OFFER_BYTES: usize = 1 + 32 + 24 + 32 + 16;

/// Why a recovery or transfer code was refused.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum KeyProblem {
    /// The device's random source failed.
    Random,
    /// The code is malformed, mistyped or for another version.
    BadCode,
    /// A public key that contributes nothing, or a wrapped key that does
    /// not open for the waiting device.
    BadTransfer,
}

fn encode32(bytes: &[u8]) -> String {
    let mut out = String::new();
    let mut acc = 0u32;
    let mut bits = 0u8;
    for &b in bytes {
        acc = (acc << 8) | u32::from(b);
        bits += 8;
        while bits >= 5 {
            bits -= 5;
            out.push(char::from(ALPHABET[((acc >> bits) & 31) as usize]));
        }
    }
    if bits > 0 {
        out.push(char::from(ALPHABET[((acc << (5 - bits)) & 31) as usize]));
    }
    out
}

fn decode32(text: &str, bytes: usize) -> Option<Vec<u8>> {
    let mut acc = 0u32;
    let mut bits = 0u8;
    let mut out = Vec::new();
    for c in text.bytes() {
        let v = u32::try_from(ALPHABET.iter().position(|a| *a == c)?).ok()?;
        acc = (acc << 5) | v;
        bits += 5;
        if bits >= 8 {
            bits -= 8;
            out.push(((acc >> bits) & 0xff) as u8);
        }
    }
    // The final partial symbol's unused low bits must be zero, so a
    // non-canonical spelling is not a second valid encoding.
    if bits >= 5 || ((acc << (8 - bits)) & 0xff) != 0 || out.len() != bytes {
        return None;
    }
    Some(out)
}

fn grouped(prefix: &str, bytes: &[u8]) -> String {
    let body = encode32(bytes)
        .as_bytes()
        .chunks(5)
        .map(|g| std::str::from_utf8(g).unwrap_or_default())
        .collect::<Vec<_>>()
        .join("-");
    format!("{prefix}-{body}")
}

fn ungrouped(code: &str, prefix: &str) -> Option<String> {
    let compact: String = code
        .chars()
        .filter(|c| !c.is_whitespace() && *c != '-' && *c != '–' && *c != '—')
        .flat_map(char::to_uppercase)
        .collect();
    compact
        .strip_prefix(prefix)
        .map(str::to_owned)
        .filter(|body| !body.is_empty())
}

/// The `SQLCipher` store key Library derives from its library key. The two
/// stay separated by domain, while the recovery code really is enough to
/// open the library's metadata after the platform key store is lost.
pub(crate) fn store_key(key: &SecretKey) -> [u8; 32] {
    blake3::derive_key("dutiva library store v1", key.expose())
}

fn recovery_checksum(key: &SecretKey) -> [u8; 4] {
    let mut h = blake3::Hasher::new();
    h.update(b"dutiva-library-recovery-v1");
    h.update(key.expose());
    h.finalize().as_bytes()[..4].try_into().unwrap_or([0; 4])
}

/// The library key as the recovery code the person may print or keep in a
/// password manager. The four checksum bytes catch ordinary mistyping.
pub(crate) fn recovery_code(key: &SecretKey) -> String {
    let mut bytes = Vec::with_capacity(RECOVERY_BYTES);
    bytes.push(VERSION);
    bytes.extend_from_slice(key.expose());
    bytes.extend_from_slice(&recovery_checksum(key));
    grouped(RECOVERY_PREFIX, &bytes)
}

/// Decodes a recovery code.
///
/// # Errors
/// [`KeyProblem::BadCode`] for anything malformed, mistyped or another version.
pub(crate) fn recovery_key(code: &str) -> Result<SecretKey, KeyProblem> {
    let body = ungrouped(code, RECOVERY_PREFIX).ok_or(KeyProblem::BadCode)?;
    let bytes = decode32(&body, RECOVERY_BYTES).ok_or(KeyProblem::BadCode)?;
    if bytes[0] != VERSION {
        return Err(KeyProblem::BadCode);
    }
    let key = SecretKey::from_bytes(bytes[1..33].try_into().map_err(|_| KeyProblem::BadCode)?);
    if recovery_checksum(&key) != bytes[33..37] {
        return Err(KeyProblem::BadCode);
    }
    Ok(key)
}

/// A receiving device's one-time invitation, and the secret that must stay
/// in memory until its reply arrives.
pub(crate) struct TransferInvite {
    pub(crate) code: String,
    pub(crate) secret: StaticSecret,
}

/// Starts a device transfer on the receiving device.
///
/// # Errors
/// [`KeyProblem::Random`].
pub(crate) fn transfer_invite() -> Result<TransferInvite, KeyProblem> {
    let mut bytes = [0u8; 32];
    getrandom::fill(&mut bytes).map_err(|_| KeyProblem::Random)?;
    let secret = StaticSecret::from(bytes);
    let public = PublicKey::from(&secret);
    let mut encoded = Vec::with_capacity(INVITE_BYTES);
    encoded.push(VERSION);
    encoded.extend_from_slice(public.as_bytes());
    Ok(TransferInvite {
        code: grouped(INVITE_PREFIX, &encoded),
        secret,
    })
}

fn parse_public(
    code: &str,
    prefix: &str,
    bytes: usize,
) -> Result<(Vec<u8>, PublicKey), KeyProblem> {
    let body = ungrouped(code, prefix).ok_or(KeyProblem::BadCode)?;
    let raw = decode32(&body, bytes).ok_or(KeyProblem::BadCode)?;
    if raw[0] != VERSION {
        return Err(KeyProblem::BadCode);
    }
    let public: [u8; 32] = raw[1..33].try_into().map_err(|_| KeyProblem::BadCode)?;
    Ok((raw, PublicKey::from(public)))
}

fn transfer_key(shared: &[u8; 32], sender: &PublicKey, recipient: &PublicKey) -> [u8; 32] {
    let mut material = Vec::with_capacity(96);
    material.extend_from_slice(shared);
    material.extend_from_slice(sender.as_bytes());
    material.extend_from_slice(recipient.as_bytes());
    blake3::derive_key("dutiva library transfer v1", &material)
}

fn transfer_ad(sender: &PublicKey, recipient: &PublicKey) -> [u8; 64] {
    let mut ad = [0u8; 64];
    ad[..32].copy_from_slice(sender.as_bytes());
    ad[32..].copy_from_slice(recipient.as_bytes());
    ad
}

/// Wraps `library_key` for the device named by an invitation code. Runs on
/// the device already holding the library; the result may be shown as a QR
/// code or copied because the key inside it is sealed.
///
/// # Errors
/// [`KeyProblem::BadCode`] for a malformed invitation, [`KeyProblem::Random`],
/// or [`KeyProblem::BadTransfer`] for a non-contributory invitation.
pub(crate) fn transfer_offer(
    library_key: &SecretKey,
    invitation: &str,
) -> Result<String, KeyProblem> {
    let (_, recipient_public) = parse_public(invitation, INVITE_PREFIX, INVITE_BYTES)?;
    let mut sender_bytes = [0u8; 32];
    getrandom::fill(&mut sender_bytes).map_err(|_| KeyProblem::Random)?;
    let sender_secret = StaticSecret::from(sender_bytes);
    let sender_public = PublicKey::from(&sender_secret);
    let shared = sender_secret.diffie_hellman(&recipient_public);
    if !shared.was_contributory() {
        return Err(KeyProblem::BadTransfer);
    }
    let key = transfer_key(shared.as_bytes(), &sender_public, &recipient_public);
    let cipher = XChaCha20Poly1305::new(&Key::from(key));
    let mut nonce = [0u8; 24];
    getrandom::fill(&mut nonce).map_err(|_| KeyProblem::Random)?;
    let ad = transfer_ad(&sender_public, &recipient_public);
    let sealed = cipher
        .encrypt(
            &XNonce::from(nonce),
            Payload {
                msg: library_key.expose(),
                aad: &ad,
            },
        )
        .map_err(|_| KeyProblem::BadTransfer)?;
    let mut out = Vec::with_capacity(OFFER_BYTES);
    out.push(VERSION);
    out.extend_from_slice(sender_public.as_bytes());
    out.extend_from_slice(&nonce);
    out.extend_from_slice(&sealed);
    Ok(grouped(OFFER_PREFIX, &out))
}

/// Opens a transfer reply with the invitation secret still waiting on the
/// receiving device.
///
/// # Errors
/// [`KeyProblem::BadCode`] for a malformed reply, or
/// [`KeyProblem::BadTransfer`] when it does not open for this invitation.
pub(crate) fn transfer_accept(secret: &StaticSecret, offer: &str) -> Result<SecretKey, KeyProblem> {
    let body = ungrouped(offer, OFFER_PREFIX).ok_or(KeyProblem::BadCode)?;
    let raw = decode32(&body, OFFER_BYTES).ok_or(KeyProblem::BadCode)?;
    if raw[0] != VERSION {
        return Err(KeyProblem::BadCode);
    }
    let sender_public = PublicKey::from(
        <&[u8] as TryInto<[u8; 32]>>::try_into(&raw[1..33]).map_err(|_| KeyProblem::BadCode)?,
    );
    let recipient_public = PublicKey::from(secret);
    let shared = secret.diffie_hellman(&sender_public);
    if !shared.was_contributory() {
        return Err(KeyProblem::BadTransfer);
    }
    let key = transfer_key(shared.as_bytes(), &sender_public, &recipient_public);
    let cipher = XChaCha20Poly1305::new(&Key::from(key));
    let nonce: [u8; 24] = raw[33..57].try_into().map_err(|_| KeyProblem::BadCode)?;
    let ad = transfer_ad(&sender_public, &recipient_public);
    let plain = cipher
        .decrypt(
            &XNonce::from(nonce),
            Payload {
                msg: &raw[57..],
                aad: &ad,
            },
        )
        .map_err(|_| KeyProblem::BadTransfer)?;
    let key: [u8; 32] = plain.try_into().map_err(|_| KeyProblem::BadTransfer)?;
    Ok(SecretKey::from_bytes(key))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn compact(code: &str) -> String {
        code.chars().filter(|c| *c != '-').collect()
    }

    #[test]
    fn base32_is_the_canonical_unpadded_rfc4648_form() {
        for (text, encoded) in [
            ("", ""),
            ("f", "MY"),
            ("fo", "MZXQ"),
            ("foo", "MZXW6"),
            ("foob", "MZXW6YQ"),
            ("fooba", "MZXW6YTB"),
            ("foobar", "MZXW6YTBOI"),
        ] {
            assert_eq!(encode32(text.as_bytes()), encoded);
            assert_eq!(
                decode32(encoded, text.len()),
                Some(text.as_bytes().to_vec())
            );
        }
        // Z's final low bit is not zero in the one-byte form, so it is a
        // second spelling rather than a canonical encoding.
        assert_eq!(decode32("MZ", 1), None);
    }

    #[test]
    fn a_recovery_code_round_trips_and_catches_mistyping() {
        let key = SecretKey::generate().unwrap();
        let code = recovery_code(&key);
        assert!(code.starts_with("DLR1-"));
        assert_eq!(recovery_key(&code).unwrap(), key);
        assert_eq!(recovery_key(&code.to_lowercase()).unwrap(), key);
        let mut wrong: String = compact(&code);
        wrong.replace_range(
            5..6,
            if wrong.as_bytes()[5] == b'A' {
                "B"
            } else {
                "A"
            },
        );
        assert_eq!(recovery_key(&wrong), Err(KeyProblem::BadCode));
        assert_eq!(recovery_key("DLR1-AAAA"), Err(KeyProblem::BadCode));
    }

    #[test]
    fn a_transfer_round_trips_without_the_library_key_in_either_code() {
        let library = SecretKey::generate().unwrap();
        let invite = transfer_invite().unwrap();
        let offer = transfer_offer(&library, &invite.code).unwrap();
        assert!(invite.code.starts_with("DLT1-"));
        assert!(offer.starts_with("DLT2-"));
        assert!(!invite.code.contains(&encode32(library.expose())));
        assert!(!offer.contains(&encode32(library.expose())));
        assert_eq!(transfer_accept(&invite.secret, &offer).unwrap(), library);
    }

    #[test]
    fn another_invitation_does_not_open_the_transfer() {
        let library = SecretKey::generate().unwrap();
        let first = transfer_invite().unwrap();
        let second = transfer_invite().unwrap();
        let offer = transfer_offer(&library, &first.code).unwrap();
        assert_eq!(
            transfer_accept(&second.secret, &offer),
            Err(KeyProblem::BadTransfer)
        );
    }

    #[test]
    fn a_zero_invitation_is_refused() {
        let mut raw = Vec::new();
        raw.push(VERSION);
        raw.extend_from_slice(&[0u8; 32]);
        let zero = grouped(INVITE_PREFIX, &raw);
        assert_eq!(
            transfer_offer(&SecretKey::generate().unwrap(), &zero),
            Err(KeyProblem::BadTransfer)
        );
    }
}
