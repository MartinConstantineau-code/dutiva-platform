//! Mira's voice and ears on the member's own provider (Wellness;
//! [ADR-0014](../../../docs/archive/adr/0014-wellness-own-voice.md)).
//!
//! The member may set a speech service of their own: any that speaks the
//! `OpenAI` audio API (`POST {base}/audio/speech`,
//! `POST {base}/audio/transcriptions`), on their own computer or network
//! (`http` only at a private address, [`crate::assistant::private_endpoint`])
//! or in the cloud at an `https` address with their own key (`OpenRouter`,
//! `OpenAI`, others). The rules live here:
//!
//! - **The key is theirs.** Typed by the member, kept in the vault's
//!   `meta` (never synced, never sent to Dutiva's server, never returned:
//!   [`OwnVoice::has_key`] only), sent only to that provider's host.
//!   Forgetting the provider forgets it.
//! - **Two switches, both off until turned on:** her voice (`speak`) and
//!   her ears (`listen`).
//! - **One voice per call (ADR-0004):** the member's voice is
//!   [`OWN_VOICE`]; [`Core::voice_server_voice`] reports it, so the
//!   speaking plan and the player work unchanged. A safety reply never
//!   plays in it: the plan's safety sources never list the service.
//! - **Each sentence is asked for on its own**, as 16-bit PCM (`pcm`, read
//!   at [`PCM_RATE`]) or a WAV, and its lip track is estimated from its
//!   words ([`crate::lipsync::estimate_track`]).
//! - **No Dutiva cloud AI is involved:** the member pays their provider,
//!   so the invite list (ADR-0011) does not apply.

use std::time::Duration;

use crate::error::{CoreError, Result};
use crate::http::{Client, Method, Request};
use crate::lipsync::{estimate_track, next_sentence, spoken_text, track_json};
use crate::model_api::{authority_host, private_endpoint, valid_authority};
use crate::wellness_work::WellnessCoreRef;

pub use dutiva_types::wellness::OwnVoice;

/// The member's own voice: a voice of its own for the call (ADR-0004).
pub const OWN_VOICE: &str = "own@1";

/// The rate a provider's raw `pcm` answer is read at (the `OpenAI` audio
/// API's, which `OpenRouter` passes through).
pub const PCM_RATE: u32 = 24_000;

const URL_KEY: &str = "own_voice_url";
const KEY_KEY: &str = "own_voice_key";
const TTS_MODEL_KEY: &str = "own_voice_tts_model";
const VOICE_KEY: &str = "own_voice_voice";
const STT_MODEL_KEY: &str = "own_voice_stt_model";
const SPEAK_KEY: &str = "own_voice_speak";
const LISTEN_KEY: &str = "own_voice_listen";

/// One sentence's synthesis, or one phrase's transcription.
const CALL_TIMEOUT: Duration = Duration::from_secs(30);
/// What one sentence's audio may weigh (about a minute of 24 kHz PCM).
const MAX_AUDIO_BYTES: u64 = 3_000_000;
/// The longest line sent to a provider, as the service's own limit.
const MAX_SAY_CHARS: usize = 4_000;

/// The address a member's provider may have: `https` anywhere, or `http`
/// at a private address only. The base is kept without a trailing `/`.
///
/// # Errors
/// [`CoreError::Rejected`] `bad_address` for anything else, or
/// `not_private` for `http` to a public address.
pub fn own_endpoint(url: &str) -> Result<String> {
    let u = url.trim().trim_end_matches('/');
    let lower = u.to_ascii_lowercase();
    if lower.starts_with("https://") {
        let rest = &u["https://".len()..];
        let authority = rest.split('/').next().unwrap_or("");
        if !valid_authority(authority) || u.contains(['?', '#']) {
            return Err(CoreError::Rejected("bad_address".into()));
        }
        return Ok(u.to_owned());
    }
    if lower.starts_with("http://") {
        // The private check only: it drops a trailing `/v1`, which the
        // audio API's address keeps.
        private_endpoint(u)?;
        return Ok(u.to_owned());
    }
    Err(CoreError::Rejected("bad_address".into()))
}

fn host_of(url: &str) -> String {
    let authority = url
        .split_once("://")
        .map_or(url, |(_, r)| r)
        .split('/')
        .next()
        .unwrap_or("");
    authority_host(authority).to_owned()
}

/// A provider's answer as a WAV: a WAV as it came, or raw 16-bit PCM read
/// at [`PCM_RATE`].
fn as_wav(audio: Vec<u8>) -> Vec<u8> {
    if audio.starts_with(b"RIFF") {
        audio
    } else {
        let even = audio.len() - audio.len() % 2;
        crate::voice::wav(&audio[..even], PCM_RATE)
    }
}

/// The sentences of what Mira says, as the call speaks them.
fn sentences(text: &str) -> Vec<String> {
    let said: String = spoken_text(text).chars().take(MAX_SAY_CHARS).collect();
    let mut out = Vec::new();
    let mut rest = said.as_str();
    while let Some((s, used)) = next_sentence(rest) {
        let s = s.trim();
        if !s.is_empty() {
            out.push(s.to_owned());
        }
        rest = &rest[used..];
    }
    let tail = rest.trim();
    if !tail.is_empty() {
        out.push(tail.to_owned());
    }
    out
}

/// A `multipart/form-data` body: the phrase's WAV and the plain fields.
fn multipart(boundary: &str, fields: &[(&str, &str)], wav: &[u8]) -> Vec<u8> {
    let mut body = Vec::with_capacity(wav.len() + 512);
    for (name, value) in fields {
        body.extend_from_slice(
            format!(
                "--{boundary}\r\nContent-Disposition: form-data; name=\"{name}\"\r\n\r\n{value}\r\n"
            )
            .as_bytes(),
        );
    }
    body.extend_from_slice(
        format!(
            "--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"phrase.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
        )
        .as_bytes(),
    );
    body.extend_from_slice(wav);
    body.extend_from_slice(format!("\r\n--{boundary}--\r\n").as_bytes());
    body
}

/// Standard base64 with padding (RFC 4648), for a provider that takes
/// the phrase inside JSON.
fn base64(bytes: &[u8]) -> String {
    const ABC: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let n = (u32::from(chunk[0]) << 16)
            | (u32::from(*chunk.get(1).unwrap_or(&0)) << 8)
            | u32::from(*chunk.get(2).unwrap_or(&0));
        for (i, shift) in [18, 12, 6, 0].into_iter().enumerate() {
            if i <= chunk.len() {
                out.push(char::from(ABC[((n >> shift) & 63) as usize]));
            } else {
                out.push('=');
            }
        }
    }
    out
}

fn upstream(status: u16) -> CoreError {
    match status {
        401 | 403 => CoreError::Rejected("own_voice_key".into()),
        402 | 429 => CoreError::Rejected("own_voice_limit".into()),
        s => CoreError::Server(format!("own_voice_http_{s}")),
    }
}

impl WellnessCoreRef<'_> {
    fn own_product(&self) -> Result<()> {
        if self.remote.domain() == "wellness" {
            Ok(())
        } else {
            Err(CoreError::InvalidMessage)
        }
    }

    fn own_meta(&self, key: &str) -> Result<Option<String>> {
        self.db().meta_get(key)
    }

    /// The member's own provider, if one is kept.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product; a vault read.
    pub(crate) fn own_voice(&self) -> Result<Option<OwnVoice>> {
        self.own_product()?;
        let Some(url) = self.own_meta(URL_KEY)? else {
            return Ok(None);
        };
        let get = |k| self.own_meta(k).map(Option::unwrap_or_default);
        Ok(Some(OwnVoice {
            host: host_of(&url),
            url,
            has_key: self.own_meta(KEY_KEY)?.is_some_and(|k| !k.is_empty()),
            tts_model: get(TTS_MODEL_KEY)?,
            voice: get(VOICE_KEY)?,
            stt_model: get(STT_MODEL_KEY)?,
            speak: self.own_meta(SPEAK_KEY)?.as_deref() == Some("1"),
            listen: self.own_meta(LISTEN_KEY)?.as_deref() == Some("1"),
        }))
    }

    /// Keeps the member's own provider: its address ([`own_endpoint`]),
    /// the speaking and listening models and the voice's name; a key if it
    /// wants one (`None` keeps the one kept for the same address,
    /// `Some("")` forgets it). Both switches go off on a new address.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `bad_address` / `not_private`;
    /// [`CoreError::InvalidMessage`] for no model at all, a name over 200
    /// characters, or another product; a vault write.
    pub(crate) fn set_own_voice(
        &self,
        url: &str,
        key: Option<String>,
        tts_model: &str,
        voice: &str,
        stt_model: &str,
    ) -> Result<()> {
        self.own_product()?;
        let base = own_endpoint(url)?;
        let (tts_model, voice, stt_model) = (tts_model.trim(), voice.trim(), stt_model.trim());
        let long = |s: &str| s.chars().count() > 200;
        if (tts_model.is_empty() && stt_model.is_empty())
            || long(tts_model)
            || long(voice)
            || long(stt_model)
        {
            return Err(CoreError::InvalidMessage);
        }
        let db = self.db();
        if db.meta_get(URL_KEY)?.as_deref() != Some(base.as_str()) {
            // Another provider: the key kept for the last one never goes
            // to this one, and nothing is used before the member says so.
            db.meta_set(KEY_KEY, None)?;
            db.meta_set(SPEAK_KEY, None)?;
            db.meta_set(LISTEN_KEY, None)?;
        }
        db.meta_set(URL_KEY, Some(&base))?;
        db.meta_set(TTS_MODEL_KEY, (!tts_model.is_empty()).then_some(tts_model))?;
        db.meta_set(VOICE_KEY, (!voice.is_empty()).then_some(voice))?;
        db.meta_set(STT_MODEL_KEY, (!stt_model.is_empty()).then_some(stt_model))?;
        if let Some(k) = key {
            let k = k.trim();
            db.meta_set(KEY_KEY, (!k.is_empty()).then_some(k))?;
        }
        Ok(())
    }

    /// Turns her voice (`speak`) and her ears (`listen`) on or off. A
    /// switch needs its model.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `no_own_voice` with no provider kept, or
    /// `no_model` for a switch whose model is not set;
    /// [`CoreError::InvalidMessage`] for another product.
    pub(crate) fn set_own_voice_use(&self, speak: bool, listen: bool) -> Result<()> {
        let Some(own) = self.own_voice()? else {
            return Err(CoreError::Rejected("no_own_voice".into()));
        };
        if (speak && own.tts_model.is_empty()) || (listen && own.stt_model.is_empty()) {
            return Err(CoreError::Rejected("no_model".into()));
        }
        let db = self.db();
        db.meta_set(SPEAK_KEY, speak.then_some("1"))?;
        db.meta_set(LISTEN_KEY, listen.then_some("1"))?;
        Ok(())
    }

    /// Forgets the member's provider, its key and both switches.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product; a vault write.
    pub(crate) fn clear_own_voice(&self) -> Result<()> {
        self.own_product()?;
        let db = self.db();
        for k in [
            URL_KEY,
            KEY_KEY,
            TTS_MODEL_KEY,
            VOICE_KEY,
            STT_MODEL_KEY,
            SPEAK_KEY,
            LISTEN_KEY,
        ] {
            db.meta_set(k, None)?;
        }
        Ok(())
    }

    /// Her voice is the member's provider (a provider kept, its switch on).
    pub(crate) fn own_speaks(&self) -> bool {
        self.own_voice().ok().flatten().is_some_and(|o| o.speak)
    }

    /// Her ears are the member's provider.
    pub(crate) fn own_listens(&self) -> bool {
        self.own_voice().ok().flatten().is_some_and(|o| o.listen)
    }

    /// The voice the service speaks a call in: [`OWN_VOICE`] while the
    /// member's provider speaks, else `portal-voice`'s configured voice for
    /// the language, or none.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product or language; the
    /// online errors when the product service must be asked.
    pub(crate) fn voice_server_voice(&self, lang: &str) -> Result<String> {
        self.own_product()?;
        if !matches!(lang, "en" | "fr") {
            return Err(CoreError::InvalidMessage);
        }
        if self.own_speaks() {
            return Ok(OWN_VOICE.to_owned());
        }
        let session = match self.fresh_session() {
            Ok(session) => session,
            Err(CoreError::SignedOut) => return Ok(String::new()),
            Err(error) => return Err(error),
        };
        let ask = |token: &str| self.remote.voice_status(token);
        let (_, _, en, fr) = match ask(&session.access_token) {
            Err(CoreError::SignedOut) => match self.renew(&session) {
                Ok(session) => ask(&session.access_token),
                Err(CoreError::SignedOut) => return Ok(String::new()),
                Err(error) => Err(error),
            },
            other => other,
        }?;
        Ok(if lang == "en" { en } else { fr })
    }

    fn own_request(&self, own: &OwnVoice, path: &str) -> Result<Request> {
        let mut req = Request::new(Method::Post, format!("{}{path}", own.url));
        if let Some(k) = self.own_meta(KEY_KEY)?.filter(|k| !k.is_empty()) {
            req = req.header("Authorization", format!("Bearer {k}"));
        }
        Ok(req)
    }

    /// What Mira says, in the member's voice: one part per sentence, each
    /// its lip track (JSON, version 1) and its WAV, in order.
    ///
    /// # Errors
    /// [`CoreError::Rejected`] `no_own_voice` while her voice is not the
    /// member's; `own_voice_key` (refused key) or `own_voice_limit` (out of
    /// credit or rate-limited); [`CoreError::Offline`] when the provider
    /// doesn't answer; [`CoreError::Server`] for its other refusals;
    /// [`CoreError::InvalidMessage`] for nothing to say.
    pub(crate) fn own_speech(&self, text: &str, lang: &str) -> Result<Vec<(String, Vec<u8>)>> {
        let own = self.own_voice()?.filter(|o| o.speak);
        let Some(own) = own else {
            return Err(CoreError::Rejected("no_own_voice".into()));
        };
        let said = sentences(text);
        if said.is_empty() || !matches!(lang, "en" | "fr") {
            return Err(CoreError::InvalidMessage);
        }
        let client = Client::new_own(CALL_TIMEOUT);
        let mut parts = Vec::with_capacity(said.len());
        for sentence in said {
            let mut body = serde_json::json!({
                "model": own.tts_model,
                "input": sentence,
                "response_format": "pcm",
            });
            if !own.voice.is_empty() {
                body["voice"] = serde_json::json!(own.voice);
            }
            let req = self.own_request(&own, "/audio/speech")?.json(&body);
            let resp = client.send(req).map_err(|()| CoreError::Offline)?;
            if !(200..300).contains(&resp.status) {
                return Err(upstream(resp.status));
            }
            let audio = resp
                .bytes(MAX_AUDIO_BYTES)
                .map_err(|()| CoreError::Server("own_voice_audio".into()))?;
            if audio.len() < 2 {
                return Err(CoreError::Server("own_voice_audio".into()));
            }
            parts.push((track_json(&estimate_track(&sentence)), as_wav(audio)));
        }
        Ok(parts)
    }

    /// One phrase to text through the member's provider: `wav` as the
    /// product's own transcription takes it.
    pub(crate) fn own_transcribe(&self, wav: &[u8], lang: &str) -> Result<String> {
        let own = self.own_voice()?.filter(|o| o.listen);
        let Some(own) = own else {
            return Err(CoreError::Rejected("no_own_voice".into()));
        };
        let boundary = format!("dutiva{}", uuid::Uuid::new_v4().simple());
        let body = multipart(
            &boundary,
            &[("model", own.stt_model.as_str()), ("language", lang)],
            wav,
        );
        let req = self
            .own_request(&own, "/audio/transcriptions")?
            .header(
                "Content-Type",
                format!("multipart/form-data; boundary={boundary}"),
            )
            .bytes(&body);
        let client = Client::new_own(CALL_TIMEOUT);
        let mut resp = client.send(req).map_err(|()| CoreError::Offline)?;
        if matches!(resp.status, 400 | 415 | 422) {
            // A provider that wants the audio as JSON (`OpenRouter`'s
            // documented form) rather than the `OpenAI` upload.
            resp.discard();
            let body = serde_json::json!({
                "model": own.stt_model,
                "language": lang,
                "input_audio": { "data": base64(wav), "format": "wav" },
            });
            let req = self.own_request(&own, "/audio/transcriptions")?.json(&body);
            resp = client.send(req).map_err(|()| CoreError::Offline)?;
        }
        if !(200..300).contains(&resp.status) {
            return Err(upstream(resp.status));
        }
        let v = resp.json_value();
        Ok(v.get("text")
            .and_then(serde_json::Value::as_str)
            .unwrap_or_default()
            .trim()
            .to_owned())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn https_anywhere_http_only_at_home() {
        assert_eq!(
            own_endpoint(" https://openrouter.ai/api/v1/ ").unwrap(),
            "https://openrouter.ai/api/v1"
        );
        assert_eq!(
            own_endpoint("http://localhost:8880/v1").unwrap(),
            "http://localhost:8880/v1"
        );
        assert_eq!(
            own_endpoint("http://192.168.1.20:8000/v1").unwrap(),
            "http://192.168.1.20:8000/v1"
        );
        assert_eq!(
            own_endpoint("https://[2001:db8::1]:8443/v1").unwrap(),
            "https://[2001:db8::1]:8443/v1"
        );
        for bad in [
            "ftp://x",
            "openrouter.ai",
            "https://",
            "https://a b",
            "https://x/?k=1",
            "https://member@example.com/v1",
            "https://:443/v1",
            "https://example.com:/v1",
            "https://example.com:0/v1",
            "https://example.com:65536/v1",
            "https://2001:db8::1/v1",
            "https://[2001:db8::1x/v1",
            "https://[2001:db8::1]x/v1",
        ] {
            assert!(own_endpoint(bad).is_err(), "{bad}");
        }
        assert!(matches!(
            own_endpoint("http://api.openai.com/v1"),
            Err(CoreError::Rejected(c)) if c == "not_private"
        ));
    }

    #[test]
    fn the_host_is_named_for_the_screen() {
        assert_eq!(host_of("https://openrouter.ai/api/v1"), "openrouter.ai");
        assert_eq!(host_of("http://localhost:8880/v1"), "localhost");
        assert_eq!(host_of("https://[2001:db8::1]:8443/v1"), "2001:db8::1");
    }

    #[test]
    fn raw_pcm_is_read_at_the_api_rate_and_a_wav_kept_as_it_came() {
        let pcm = vec![0u8, 1, 2, 3, 4];
        let w = as_wav(pcm);
        assert!(w.starts_with(b"RIFF"));
        assert_eq!(u32::from_le_bytes([w[24], w[25], w[26], w[27]]), PCM_RATE);
        let wav = crate::voice::wav(&[0, 0], 16_000);
        assert_eq!(as_wav(wav.clone()), wav);
    }

    #[test]
    fn a_reply_is_said_sentence_by_sentence() {
        assert_eq!(
            sentences("**Hello.** How are you today? I'm here"),
            ["Hello.", "How are you today?", "I'm here"]
        );
        assert_eq!(sentences("   "), Vec::<String>::new());
    }

    #[test]
    fn the_form_carries_the_fields_and_the_phrase() {
        let body = multipart("b", &[("model", "whisper-1")], b"RIFFxx");
        let s = String::from_utf8_lossy(&body);
        assert!(s.starts_with(
            "--b\r\nContent-Disposition: form-data; name=\"model\"\r\n\r\nwhisper-1\r\n"
        ));
        assert!(s.contains("filename=\"phrase.wav\""));
        assert!(s.ends_with("RIFFxx\r\n--b--\r\n"));
    }

    #[test]
    fn base64_is_the_standard_alphabet_with_padding() {
        assert_eq!(base64(b""), "");
        assert_eq!(base64(b"f"), "Zg==");
        assert_eq!(base64(b"fo"), "Zm8=");
        assert_eq!(base64(b"foo"), "Zm9v");
        assert_eq!(base64(b"foobar"), "Zm9vYmFy");
        assert_eq!(base64(&[0xfb, 0xff]), "+/8=");
    }

    #[test]
    fn the_member_voice_is_a_voice_of_its_own() {
        assert!(crate::speech::VoiceId::parse(OWN_VOICE).is_ok());
        assert!(!crate::speech::voices_match(OWN_VOICE, "june@1"));
    }
}
