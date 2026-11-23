//! Dutiva HR's public signing page (ADR-0020): a counterparty opens the
//! link in their invitation and signs without a Dutiva account, as the
//! web's `/sign/<token>` page does.
//!
//! The link's token is the only key: every call is one of the server's
//! token-scoped functions (`*_by_token`, the HR repo's migrations 0080 and
//! 0085), sent with the project's public key and no session. The server
//! decides everything: whether the link is good, whose turn it is, what
//! a signature completes and how often a link may be tried. Nothing is
//! kept on the device.

use std::collections::BTreeMap;

use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::hr_documents::{HrDocBlock, draw_stored};
use crate::hr_work::invalid;

/// Stored on the recipient's row with the signature; bumped when the
/// consent's words change (the web's `signingConsent.ts`).
pub const CONSENT_VERSION: &str = "2026-08-23";

/// The largest signature image accepted (a drawn PNG is far smaller).
const IMAGE_LIMIT: usize = 1024 * 1024;
/// The longest signed name.
const NAME_LIMIT: usize = 200;

/// What a signing link opens.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HrSigningPackage {
    /// The document's reference (`DOC-…`).
    pub reference: String,
    /// Its title, in the document's language.
    pub title: String,
    /// The document's language (`en` or `fr`).
    pub language: String,
    /// Its frozen content, drawn.
    pub blocks: Vec<HrDocBlock>,
    /// The person the link was sent to.
    pub signer_name: String,
    /// Their email.
    pub signer_email: String,
    /// Their part: `pending`, `viewed`, `signed` or `declined`.
    pub status: String,
    /// Whether they may sign now: their turn, and not yet done.
    pub can_sign: bool,
    /// The signer whose turn it is, when it is someone else's.
    pub waiting_name: Option<String>,
    /// Their email.
    pub waiting_email: Option<String>,
    /// Whether every signer has signed.
    pub document_signed: bool,
}

/// A token is a UUID; anything else is a bad link, never sent.
fn token_of(token: &str) -> Result<String> {
    Uuid::parse_str(token.trim())
        .map(|u| u.to_string())
        .map_err(|_| invalid("bad_link"))
}

/// The server's refusals, in the words the page uses: too many tries is
/// its own, any other refusal of the link is a bad link.
fn refused(e: CoreError) -> CoreError {
    match e {
        CoreError::Rejected(m) if m.starts_with("Too many") => invalid("sign_limit"),
        CoreError::Rejected(m) if m.contains("already completed") => invalid("already_done"),
        CoreError::Rejected(_) | CoreError::SignedOut => invalid("bad_link"),
        other => other,
    }
}

fn str_of<'a>(v: &'a Value, key: &str) -> &'a str {
    v.get(key).and_then(Value::as_str).unwrap_or_default()
}

fn order_of(v: &Value) -> Option<i64> {
    v.get("order").and_then(Value::as_i64)
}

/// The package as the server sends it; `None` when it is not one.
fn package_of(v: &Value) -> Option<HrSigningPackage> {
    let doc = v.get("document")?;
    let recipient = v.get("recipient")?;
    let language = match str_of(doc, "language") {
        "fr" => "fr",
        _ => "en",
    }
    .to_owned();
    let content = doc.get("content")?;
    let values: BTreeMap<String, String> = content
        .get("values")
        .and_then(Value::as_object)
        .map_or_else(BTreeMap::new, |o| {
            o.iter()
                .filter_map(|(k, v)| v.as_str().map(|s| (k.clone(), s.to_owned())))
                .collect()
        });
    let blocks = content
        .get("blocks")
        .and_then(Value::as_array)
        .map_or_else(Vec::new, |bs| {
            bs.iter()
                .filter_map(|b| draw_stored(b, &language, &values))
                .collect()
        });
    let status = str_of(recipient, "status").to_owned();
    let turn = v.get("turn_order").and_then(Value::as_i64);
    let mine = order_of(recipient)?;
    let done = status == "signed" || status == "declined";
    let waiting = turn.filter(|t| *t != mine).and_then(|t| {
        v.get("recipients")?
            .as_array()?
            .iter()
            .find(|r| order_of(r) == Some(t))
    });
    let title = if language == "fr" {
        str_of(doc, "title_fr")
    } else {
        str_of(doc, "title_en")
    };
    Some(HrSigningPackage {
        reference: str_of(doc, "ref").to_owned(),
        title: title.to_owned(),
        blocks,
        signer_name: str_of(recipient, "name").to_owned(),
        signer_email: str_of(recipient, "email").to_owned(),
        can_sign: !done && turn == Some(mine),
        waiting_name: waiting.map(|r| str_of(r, "name").to_owned()),
        waiting_email: waiting.map(|r| str_of(r, "email").to_owned()),
        document_signed: str_of(doc, "signature_status") == "signed",
        status,
        language,
    })
}

/// Standard base64, padded: a PNG as the data URL the server keeps.
pub(crate) fn base64(bytes: &[u8]) -> String {
    const ABC: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let b = [
            chunk[0],
            chunk.get(1).copied().unwrap_or(0),
            chunk.get(2).copied().unwrap_or(0),
        ];
        let n = (u32::from(b[0]) << 16) | (u32::from(b[1]) << 8) | u32::from(b[2]);
        for i in 0..4 {
            if i <= chunk.len() {
                out.push(char::from(ABC[((n >> (18 - 6 * i)) & 63) as usize]));
            } else {
                out.push('=');
            }
        }
    }
    out
}

impl Core {
    /// What a signing link opens: the document and the signer's part.
    /// No session is needed or used.
    ///
    /// # Errors
    /// `InvalidHr` (`bad_link` for a link that is malformed, unknown,
    /// revoked, expired or voided; `sign_limit` when the server has seen
    /// too many tries); `Offline`; `Server`.
    pub fn hr_signing_package(&self, token: &str) -> Result<HrSigningPackage> {
        let token = token_of(token)?;
        let v = self
            .remote
            .public_rpc(
                "get_hr_signing_package_by_token",
                &json!({ "p_token": token }),
            )
            .map_err(refused)?;
        package_of(&v).ok_or_else(|| invalid("bad_link"))
    }

    /// Notes on the document's trail that the signer opened it. Best
    /// effort: the page carries on whatever it answers.
    ///
    /// # Errors
    /// As `hr_signing_package`.
    pub fn hr_signing_viewed(&self, token: &str) -> Result<()> {
        let token = token_of(token)?;
        self.remote
            .public_rpc(
                "record_hr_document_signature_view_by_token",
                &json!({ "p_token": token }),
            )
            .map_err(refused)?;
        Ok(())
    }

    /// Signs with the signer's typed name and the PNG of their signature
    /// (drawn or typed), having agreed to sign electronically. Returns
    /// whether the document is now signed by everyone.
    ///
    /// # Errors
    /// `InvalidHr` (`blank_name`, `too_long`, `no_signature` for an image
    /// that is not a PNG or is too large, `already_done`, `bad_link`,
    /// `sign_limit`); `Offline`; `Server`.
    pub fn hr_sign_by_token(&self, token: &str, signed_name: &str, png: &[u8]) -> Result<bool> {
        let token = token_of(token)?;
        let name = signed_name.trim();
        if name.is_empty() {
            return Err(invalid("blank_name"));
        }
        if name.chars().count() > NAME_LIMIT {
            return Err(invalid("too_long"));
        }
        if !png.starts_with(b"\x89PNG\r\n\x1a\n") || png.len() > IMAGE_LIMIT {
            return Err(invalid("no_signature"));
        }
        let v = self
            .remote
            .public_rpc(
                "apply_hr_document_signature_by_token",
                &json!({
                    "p_token": token,
                    "p_signed_name": name,
                    "p_signature_image": format!("data:image/png;base64,{}", base64(png)),
                    "p_signature_text": Value::Null,
                    "p_consent_version": CONSENT_VERSION,
                }),
            )
            .map_err(refused)?;
        Ok(str_of(&v, "signature_status") == "signed")
    }

    /// Declines to sign.
    ///
    /// # Errors
    /// `InvalidHr` (`already_done`, `bad_link`, `sign_limit`); `Offline`;
    /// `Server`.
    pub fn hr_decline_by_token(&self, token: &str) -> Result<()> {
        let token = token_of(token)?;
        self.remote
            .public_rpc(
                "decline_hr_document_signature_by_token",
                &json!({ "p_token": token, "p_reason": Value::Null }),
            )
            .map_err(refused)?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn base64_matches_the_standard_alphabet_and_padding() {
        assert_eq!(base64(b""), "");
        assert_eq!(base64(b"f"), "Zg==");
        assert_eq!(base64(b"fo"), "Zm8=");
        assert_eq!(base64(b"foo"), "Zm9v");
        assert_eq!(base64(b"foobar"), "Zm9vYmFy");
        assert_eq!(base64(&[0xff, 0xfe, 0x80]), "//6A");
    }

    #[test]
    fn a_token_must_be_a_uuid() {
        assert!(matches!(token_of("nope"), Err(CoreError::InvalidHr(c)) if c == "bad_link"));
        assert_eq!(
            token_of(" 6F1C1F9E-3B55-4D8A-9A52-0C7D1F0D4A11 ").unwrap(),
            "6f1c1f9e-3b55-4d8a-9a52-0c7d1f0d4a11"
        );
    }

    #[test]
    fn the_servers_refusals_read_as_the_pages_words() {
        let code = |m: &str| match refused(CoreError::Rejected(m.into())) {
            CoreError::InvalidHr(c) => c,
            e => panic!("{e:?}"),
        };
        assert_eq!(
            code("Too many signing requests. Please try again shortly."),
            "sign_limit"
        );
        assert_eq!(code("Signing link has expired"), "bad_link");
        assert_eq!(
            code("Recipient has already completed this envelope"),
            "already_done"
        );
        assert!(matches!(refused(CoreError::Offline), CoreError::Offline));
    }
}
