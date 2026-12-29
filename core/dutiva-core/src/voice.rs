//! Mira's voice (Wellness): where speech is processed, what she says aloud,
//! and the product's own speech service (`portal-voice`).
//!
//! The rules live here, not in the apps
//! ([ADR-0003](../../../docs/archive/adr/0003-voice-processing.md)):
//! - listening goes to the device first, then Dutiva's own service, then
//!   the platform's cloud recognizer only with the member's consent to
//!   services outside Canada, otherwise nowhere ([`listen_route`]);
//! - who speaks is separate from where it runs
//!   ([ADR-0004](../../../docs/archive/adr/0004-voice-sources.md)): a call's
//!   sources, in the order `recorded`, `local`, `server`,
//!   `platform`, `captions` ([`speak_plan`]), one voice per call, and per
//!   line ([`line_source`]), a safety reply never in a generated voice
//!   (C1's two-way `speak_route` is gone: nothing asked it);
//! - she says the words of a reply, never its markdown ([`spoken_text`]),
//!   one finished sentence at a time while it streams ([`next_sentence`]);
//!   both live with her lips ([`crate::lipsync`]), which place a speech
//!   part by the same sentences, and are re-exported here;
//! - audio for the service is one phrase of 16-bit mono PCM, wrapped as
//!   WAV here ([`wav`]); nothing is stored, here or on the server.

use serde_json::json;

use crate::error::{CoreError, Result};
pub use crate::lipsync::{next_sentence, spoken_text};
use crate::wellness_work::WellnessCoreRef;

/// The longest phrase sent to be transcribed: a minute at 16 kHz.
pub const MAX_PCM_BYTES: usize = 60 * 16_000 * 2;
/// The longest text sent to be spoken (the service's own limit) —
/// [`crate::pronounce::MAX_SPEAK_CHARS`].
pub use crate::pronounce::MAX_SPEAK_CHARS;

/// A server-issued one-use authorization for generated speech. It carries
/// no text or audio: the permit id, route, voice and language the product
/// server bound to the exact trusted-text digest.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VoicePermit {
    /// The one-use permit's id.
    pub permit_id: String,
    /// Which speech wire it authorizes (`parts` or `legacy`).
    pub route: String,
    /// The server-chosen voice it is bound to.
    pub voice: String,
    /// The language it is bound to (`en` or `fr`).
    pub lang: String,
    /// The server-stated time to live, in seconds.
    pub expires_in_seconds: u32,
}

fn uuid_text(id: &str) -> bool {
    let parts: Vec<&str> = id.split('-').collect();
    parts.len() == 5
        && parts
            .iter()
            .zip([8_usize, 4, 4, 4, 12])
            .all(|(part, len)| part.len() == len && part.chars().all(|c| c.is_ascii_hexdigit()))
}

/// What the product's speech service can do right now.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct VoiceCaps {
    /// It turns speech into text.
    pub stt: bool,
    /// It turns text into speech.
    pub tts: bool,
}

/// Where to listen, by ADR-0003's order: `device`, `server` or
/// `platform`; `None` when nowhere may, so the app shows no control.
/// `platform` is the platform's cloud recognizer, allowed only with
/// `consent` (the member's "Let Mira use services outside Canada").
#[must_use]
#[allow(clippy::fn_params_excessive_bools)] // four independent facts, named at each call
pub fn listen_route(
    on_device: bool,
    server: bool,
    platform: bool,
    consent: bool,
) -> Option<&'static str> {
    if on_device {
        Some("device")
    } else if server {
        Some("server")
    } else if platform && consent {
        Some("platform")
    } else {
        None
    }
}

/// Where a line's sound comes from, by stable names, the same in both
/// bindings (ADR-0004, decision 2), in the speaking order.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum SpeakSource {
    /// The line is in the app's recorded pack, in the call's voice (a
    /// safety line: in any call).
    Recorded,
    /// The call's voice running on this device (`core/dutiva-speech`),
    /// when the engine's voice is installed and [`local_voice_ok`]
    /// passes — English only today (`june-pocket@1`).
    Local,
    /// The call's voice from the product's own `portal-voice`.
    Server,
    /// The platform's own voice that needs no network (C1's `device`).
    Platform,
    /// No sound: the captions alone. Always possible; the floor.
    Captions,
}

impl SpeakSource {
    /// Every source, in the speaking order.
    pub const ALL: [Self; 5] = [
        Self::Recorded,
        Self::Local,
        Self::Server,
        Self::Platform,
        Self::Captions,
    ];

    /// Its stable name.
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Recorded => "recorded",
            Self::Local => "local",
            Self::Server => "server",
            Self::Platform => "platform",
            Self::Captions => "captions",
        }
    }

    /// The source a stable name names.
    #[must_use]
    pub fn from_name(name: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|s| s.as_str() == name)
    }

    /// It speaks in a voice the core can name (`june@1`), with exact lips
    /// from speech parts; the platform voice and captions do not.
    #[must_use]
    pub const fn is_exact(self) -> bool {
        matches!(self, Self::Recorded | Self::Local | Self::Server)
    }
}

/// What the app reports when a call starts, for the call's language. The
/// app reports; the core chooses ([`speak_plan`]). A voice is an id such
/// as `june@1` ([`crate::speech::VoiceId`]); empty, or not an id, means
/// none.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct SpeakFacts {
    /// The call's language, a BCP-47 tag the app reports (`en-CA`).
    pub lang: String,
    /// The voice the app's recorded pack is in, when it has the language.
    pub pack_voice: String,
    /// The voice `portal-voice` speaks the language in, when it can speak
    /// now (configured, reachable, the member signed in).
    pub server_voice: String,
    /// The device has a platform voice for the language that needs no
    /// network.
    pub platform_voice: bool,
    /// The voice an engine on this device runs, when its model and voice
    /// are installed (`june-pocket@1` — the only voice the core approves,
    /// [`APPROVED_LOCAL_VOICE`]); else empty.
    pub local_voice: String,
    /// What the app just measured on the device ([`local_voice_ok`]) —
    /// the facts, not the verdict: the core decides, a `true` from the
    /// caller counts for nothing. `None` while no measurement ran.
    pub local_facts: Option<LocalFacts>,
}

/// The only local voice the core approves. New voices land here by
/// recipe (ADR-0004): a voice id the engine checked and the founder
/// heard, never a string an app makes up.
pub const APPROVED_LOCAL_VOICE: &str = "june-pocket@1";

/// What the app measures for the device check ([`local_voice_ok`]):
/// free memory, the ABI, power saving, the thermal state, and the speed
/// a short warm-up just measured. Facts the app reports; the rule is
/// the core's, never an adapter's.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct LocalFacts {
    /// Free RAM the OS reports, in MB.
    pub free_mem_mb: u32,
    /// A 64-bit ABI (the engine's runtime needs one).
    pub abi_64: bool,
    /// The OS is power-saving — speech synthesis loses to the battery.
    pub power_saver: bool,
    /// The OS's thermal state: 0 nominal, 1 fair, 2 serious, 3 critical
    /// (Android/iOS order).
    pub thermal: u8,
    /// Audio seconds per generation second the warm-up just measured —
    /// over 1 is faster than real time.
    pub warmup_speed: f64,
    /// The CPU has the instructions the engine build pins: dotprod and
    /// FP16 on arm64 (the kernels' `sdot`/fp16 paths compile in
    /// unconditionally — a core without them would fault, never fall
    /// back), the x86-64-v2 baseline on `x86_64`.
    pub cpu_dotprod_fp16: bool,
}

/// Free memory under which the check refuses ([`LocalFacts`]): the
/// model ran in about 1.1 GB in the listening test; anything tighter
/// risks the app itself.
pub const LOCAL_MIN_FREE_MEM_MB: u32 = 1_500;

/// The warm-up speed under which the check refuses: faster than real
/// time with a little headroom — at 1.0 exactly every line would arrive
/// exactly as it is wanted, and a crowded moment would fall behind.
pub const LOCAL_MIN_SPEED: f64 = 1.2;

/// The worst thermal state that still passes (Android/iOS `serious`
/// backs everything down).
pub const LOCAL_MAX_THERMAL: u8 = 1;

/// A tag's language part: `en-CA` → `en`, `fr` → `fr`. The core's one
/// normalization; adapters pass the tag whole.
fn lang_base(lang: &str) -> &str {
    lang.split(['-', '_']).next().unwrap_or(lang)
}

/// The device check, a pure core rule: an on-device engine may speak
/// when the phone has the memory for it, a 64-bit ABI, no power saver
/// on, a thermal state that is not backing down, and a warm-up that ran
/// faster than real time. Every threshold a named constant.
#[must_use]
pub fn local_voice_ok(f: &LocalFacts) -> bool {
    f.free_mem_mb >= LOCAL_MIN_FREE_MEM_MB
        && f.abi_64
        && !f.power_saver
        && f.thermal <= LOCAL_MAX_THERMAL
        && f.warmup_speed >= LOCAL_MIN_SPEED
        && f.cpu_dotprod_fp16
}

/// A call's speaking plan: one voice for the call, and the sources to try
/// for its lines, in order ([`line_source`] picks per line).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpeakPlan {
    /// The call's voice (`june@1`); empty when the call speaks with the
    /// platform voice or in captions.
    pub voice: String,
    /// The recorded pack's voice, when the app has a pack in the language
    /// (a safety line plays from it in any call); else empty.
    pub pack_voice: String,
    /// An ordinary line's sources, in order, ending with `captions`.
    pub sources: Vec<SpeakSource>,
    /// A safety reply's sources, in order, ending with `captions`: the
    /// recording, else the platform voice; never a generated voice.
    pub safety: Vec<SpeakSource>,
}

/// The call's plan (ADR-0004): the same voice on the device before the
/// server, the platform voice after it because it is another voice, and
/// captions always. One voice per call: a call in June's voice
/// (`server`, or `local` when the device engine may speak — the same
/// voice on the device before the server, and the two engines are two
/// voices, so a local call does not list `server`) never falls back to
/// the platform voice (a line that fails finishes in captions), and its
/// recorded lines play only when the pack is in the same voice
/// ([`crate::speech::voices_match`]). That includes the engine's own
/// gate: a line `fits` refuses before the model runs ends in captions
/// like any line June can't say — never another voice (founder,
/// 2026-11-14: one voice per call stands). A call without June speaks
/// with the platform voice, or in captions.
#[must_use]
pub fn speak_plan(facts: &SpeakFacts) -> SpeakPlan {
    use crate::speech::{VoiceId, voices_match};
    let pack = VoiceId::parse(&facts.pack_voice).is_ok();
    let server = VoiceId::parse(&facts.server_voice).is_ok();
    // The local engine speaks English only: `june-pocket@1` trained on
    // English, so fr-CA and every other language plan as if it were
    // absent — the call keeps a language-true voice.
    let local = facts.local_voice == APPROVED_LOCAL_VOICE
        && lang_base(&facts.lang) == "en"
        && facts.local_facts.is_some_and(|f| local_voice_ok(&f));
    let mut sources = Vec::new();
    let voice = if local {
        if voices_match(&facts.pack_voice, &facts.local_voice) {
            sources.push(SpeakSource::Recorded);
        }
        sources.push(SpeakSource::Local);
        facts.local_voice.clone()
    } else if server {
        if voices_match(&facts.pack_voice, &facts.server_voice) {
            sources.push(SpeakSource::Recorded);
        }
        sources.push(SpeakSource::Server);
        facts.server_voice.clone()
    } else {
        if facts.platform_voice {
            sources.push(SpeakSource::Platform);
        }
        String::new()
    };
    sources.push(SpeakSource::Captions);
    let mut safety = Vec::new();
    if pack {
        safety.push(SpeakSource::Recorded);
    }
    if facts.platform_voice {
        safety.push(SpeakSource::Platform);
    }
    safety.push(SpeakSource::Captions);
    SpeakPlan {
        voice,
        pack_voice: if pack {
            facts.pack_voice.clone()
        } else {
            String::new()
        },
        sources,
        safety,
    }
}

/// Where one line of the call is spoken: the first of the plan's sources
/// (its safety sources for a safety reply) that can say it. `recorded`
/// can only when the line is in the pack: its key ([`line_key`]) is one
/// of `pack_keys`, the keys of the pack's lines. Every other source can
/// try any line; one that then fails finishes the line in captions,
/// never in another voice. A safety reply plays from the recording in any
/// call, else the platform voice reads it, else captions: never the
/// server or a device engine, whatever the plan says.
///
/// [`line_key`]: crate::lipsync::line_key
#[must_use]
pub fn line_source(
    plan: &SpeakPlan,
    caption: &str,
    pack_keys: &[String],
    is_safety: bool,
) -> SpeakSource {
    use crate::lipsync::line_key;
    let key = line_key(caption);
    let in_pack = !key.is_empty() && pack_keys.iter().any(|k| line_key(k) == key);
    let order = if is_safety {
        &plan.safety
    } else {
        &plan.sources
    };
    order
        .iter()
        .copied()
        .find(|&s| match s {
            SpeakSource::Recorded => in_pack && !plan.pack_voice.is_empty(),
            // The call's engine speaks ordinary lines; a safety reply
            // never reaches a generated voice.
            SpeakSource::Local | SpeakSource::Server => !is_safety,
            SpeakSource::Platform | SpeakSource::Captions => true,
        })
        .unwrap_or(SpeakSource::Captions)
}

/// One phrase of 16-bit little-endian mono PCM at `sample_rate`, as a WAV
/// file (the service takes nothing else).
#[must_use]
pub fn wav(pcm: &[u8], sample_rate: u32) -> Vec<u8> {
    let data = u32::try_from(pcm.len()).unwrap_or(u32::MAX);
    let mut out = Vec::with_capacity(44 + pcm.len());
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(36 + data).to_le_bytes());
    out.extend_from_slice(b"WAVEfmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes()); // PCM
    out.extend_from_slice(&1u16.to_le_bytes()); // mono
    out.extend_from_slice(&sample_rate.to_le_bytes());
    out.extend_from_slice(&(sample_rate * 2).to_le_bytes()); // bytes per second
    out.extend_from_slice(&2u16.to_le_bytes()); // block align
    out.extend_from_slice(&16u16.to_le_bytes()); // bits per sample
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data.to_le_bytes());
    out.extend_from_slice(pcm);
    out
}

impl WellnessCoreRef<'_> {
    fn voice_product(&self) -> Result<()> {
        if self.remote.domain() == "wellness" {
            Ok(())
        } else {
            Err(CoreError::InvalidMessage)
        }
    }

    fn voice_online<T>(&self, mut call: impl FnMut(&str) -> Result<T>) -> Result<T> {
        let session = self.fresh_session()?;
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => call(&self.renew(&session)?.access_token),
            other => other,
        }
    }

    /// Issues the server-bound one-use permit for a trusted generated-text
    /// identity. The client names no text, voice, safety verdict or provider
    /// configuration: the product server and its service-only artifact own
    /// those facts.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product or malformed input;
    /// `Server` (`bad_response`) for a malformed answer; `Rejected` for the
    /// server's refusal; the online errors.
    pub(crate) fn voice_permit(
        &self,
        trusted_text_id: &str,
        route: &str,
        lang: &str,
    ) -> Result<VoicePermit> {
        self.voice_product()?;
        if !uuid_text(trusted_text_id)
            || !matches!(route, "parts" | "legacy")
            || !matches!(lang, "en" | "fr")
        {
            return Err(CoreError::InvalidMessage);
        }
        let answer = self.voice_online(|token| {
            self.remote.call_function(
                token,
                "mira-chat",
                &json!({
                    "kind": "voice_permit",
                    "trustedTextId": trusted_text_id,
                    "route": route,
                    "lang": lang,
                }),
            )
        })?;
        let permit_id = answer["permitId"].as_str().unwrap_or_default();
        let answer_route = answer["route"].as_str().unwrap_or_default();
        let voice = answer["voice"].as_str().unwrap_or_default();
        let answer_lang = answer["lang"].as_str().unwrap_or_default();
        let ttl = answer["expiresInSeconds"].as_u64().unwrap_or_default();
        if !uuid_text(permit_id)
            || answer_route != route
            || answer_lang != lang
            || voice.is_empty()
            || voice.len() > 80
            || voice.chars().any(char::is_whitespace)
            || !(15..=300).contains(&ttl)
        {
            return Err(CoreError::Server("bad_response".into()));
        }
        Ok(VoicePermit {
            permit_id: permit_id.to_owned(),
            route: route.to_owned(),
            voice: voice.to_owned(),
            lang: lang.to_owned(),
            #[allow(clippy::cast_possible_truncation)] // bounded to 300 above
            expires_in_seconds: ttl as u32,
        })
    }

    /// What the product's speech service can do (`portal-voice` status).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product; the online
    /// errors.
    pub(crate) fn voice_caps(&self) -> Result<VoiceCaps> {
        self.voice_product()?;
        // The member's own provider (ADR-0014) answers for itself; the
        // product's service is asked only for what it doesn't cover.
        let (own_stt, own_tts) = (self.own_listens(), self.own_speaks());
        if own_stt && own_tts {
            return Ok(VoiceCaps {
                stt: true,
                tts: true,
            });
        }
        match self.voice_online(|t| self.remote.voice_caps(t)) {
            Ok((stt, tts)) => Ok(VoiceCaps {
                stt: stt || own_stt,
                tts: tts || own_tts,
            }),
            Err(_) if own_stt || own_tts => Ok(VoiceCaps {
                stt: own_stt,
                tts: own_tts,
            }),
            Err(e) => Err(e),
        }
    }

    /// One phrase to text through the product's own service: `pcm` is
    /// 16-bit little-endian mono at `sample_rate`; nothing is kept.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language, no audio,
    /// more than a minute, or another product; `Server`
    /// (`voice_not_configured`) when the service has no ear; the online
    /// errors.
    pub(crate) fn transcribe(&self, pcm: &[u8], sample_rate: u32, lang: &str) -> Result<String> {
        self.voice_product()?;
        if !matches!(lang, "en" | "fr")
            || pcm.is_empty()
            || pcm.len() > MAX_PCM_BYTES
            || !(8_000..=48_000).contains(&sample_rate)
        {
            return Err(CoreError::InvalidMessage);
        }
        let audio = wav(pcm, sample_rate);
        if self.own_listens() {
            return self.own_transcribe(&audio, lang);
        }
        let text = self.voice_online(|t| self.remote.transcribe(t, &audio, lang))?;
        Ok(text.trim().to_owned())
    }

    /// A text said aloud by the product's own service: the audio, as the
    /// service sends it. The text is said as [`spoken_text`] has it.
    ///
    /// Superseded by speech parts ([`crate::speech`]): once `portal-voice`
    /// streams them, the core reads its answer into a
    /// [`crate::speech::SpeechStream`]. Kept until then; nothing plays it.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for an unknown language, nothing to
    /// say, or another product; `Server` (`voice_not_configured`) when the
    /// service has no voice; the online errors.
    pub(crate) fn synthesize(&self, text: &str, lang: &str) -> Result<Vec<u8>> {
        self.voice_product()?;
        let said: String = spoken_text(text);
        if !matches!(lang, "en" | "fr") || said.is_empty() || said.chars().count() > MAX_SPEAK_CHARS
        {
            return Err(CoreError::InvalidMessage);
        }
        self.voice_online(|t| self.remote.synthesize(t, &said, lang))
    }

    /// Generated speech through the product's service, authorized by its
    /// one-use permit. The permit's language must be this call's language;
    /// text exactness, voice, route, expiry, consent and entitlement remain
    /// server-enforced. The returned bytes are the route's wire format —
    /// NDJSON speech parts for `parts`, provider audio for `legacy`.
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for another product, malformed input,
    /// an over-cap text or a permit/language mismatch; `Rejected`
    /// (`voice_permit_refused`) when the server refuses the permit; the
    /// online errors.
    pub(crate) fn synthesize_with_permit(
        &self,
        text: &str,
        lang: &str,
        permit: &VoicePermit,
    ) -> Result<Vec<u8>> {
        let mut out = Vec::new();
        let done = self.synthesize_with_permit_stream(text, lang, permit, &mut |chunk| {
            out.extend_from_slice(chunk);
            true
        })?;
        if done {
            Ok(out)
        } else {
            Err(CoreError::Offline)
        }
    }

    /// Generated speech through the product's service, authorized by its
    /// one-use permit and streamed as the route's wire bytes. `false` from
    /// `on_chunk` stops reading and returns `false`; `true` means the
    /// answer ended whole.
    ///
    /// # Errors
    /// As [`WellnessCoreRef::synthesize_with_permit`].
    pub(crate) fn synthesize_with_permit_stream(
        &self,
        text: &str,
        lang: &str,
        permit: &VoicePermit,
        on_chunk: &mut dyn FnMut(&[u8]) -> bool,
    ) -> Result<bool> {
        self.voice_product()?;
        // A permit binds the exact generated bytes, markdown included;
        // `portal-voice` itself applies the shared spoken-form/sentence
        // pipeline after its digest check. Transforming here would make a
        // legitimate permit impossible to use.
        if !matches!(lang, "en" | "fr")
            || spoken_text(text).is_empty()
            || text.chars().count() > MAX_SPEAK_CHARS
            || !uuid_text(&permit.permit_id)
            || !matches!(permit.route.as_str(), "parts" | "legacy")
            || permit.lang != lang
        {
            return Err(CoreError::InvalidMessage);
        }
        self.voice_online(|t| {
            self.remote
                .synthesize_with_permit_stream(t, text, lang, permit, on_chunk)
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn listening_goes_to_the_device_then_dutiva_then_the_platform_with_consent() {
        assert_eq!(listen_route(true, true, true, true), Some("device"));
        assert_eq!(listen_route(false, true, true, true), Some("server"));
        assert_eq!(listen_route(false, false, true, true), Some("platform"));
        // Without consent, never the platform's cloud recognizer.
        assert_eq!(listen_route(false, false, true, false), None);
        assert_eq!(listen_route(false, false, false, true), None);
    }

    fn facts(pack: &str, server: &str, platform: bool) -> SpeakFacts {
        SpeakFacts {
            lang: "en".into(),
            pack_voice: pack.into(),
            server_voice: server.into(),
            platform_voice: platform,
            ..SpeakFacts::default()
        }
    }

    use super::SpeakSource::{Captions, Local, Platform, Recorded, Server};

    #[test]
    fn sources_have_stable_names() {
        let names: Vec<&str> = SpeakSource::ALL.iter().map(|s| s.as_str()).collect();
        assert_eq!(
            names,
            ["recorded", "local", "server", "platform", "captions"]
        );
        for s in SpeakSource::ALL {
            assert_eq!(SpeakSource::from_name(s.as_str()), Some(s));
        }
        assert_eq!(SpeakSource::from_name("device"), None);
        assert!(Recorded.is_exact() && SpeakSource::Local.is_exact() && Server.is_exact());
        assert!(!Platform.is_exact() && !Captions.is_exact());
    }

    #[test]
    fn a_call_in_junes_voice_never_falls_back_to_another_voice() {
        let plan = speak_plan(&facts("june@1", "june@1", true));
        assert_eq!(plan.voice, "june@1");
        assert_eq!(plan.sources, [Recorded, Server, Captions]);
        assert_eq!(plan.safety, [Recorded, Platform, Captions]);
        // A pack in another voice is not the call's voice.
        let other = speak_plan(&facts("june@1", "june@2", true));
        assert_eq!(other.voice, "june@2");
        assert_eq!(other.sources, [Server, Captions]);
        assert_eq!(
            other.pack_voice, "june@1",
            "safety lines still play from it"
        );
        assert_eq!(other.safety, [Recorded, Platform, Captions]);
    }

    #[test]
    fn without_june_the_platform_voice_speaks_else_captions() {
        let plan = speak_plan(&facts("june@1", "", true));
        assert_eq!(plan.voice, "");
        assert_eq!(
            plan.sources,
            [Platform, Captions],
            "June's pack is another voice"
        );
        let none = speak_plan(&facts("", "", false));
        assert_eq!(none.sources, [Captions]);
        assert_eq!(none.safety, [Captions]);
        // Something that is not a voice id is no voice.
        let odd = speak_plan(&facts("June", "server", false));
        assert_eq!((odd.voice.as_str(), odd.pack_voice.as_str()), ("", ""));
        assert_eq!(odd.sources, [Captions]);
    }

    #[test]
    fn the_device_engine_speaks_only_when_the_core_allows() {
        // The same voice on the device before the server: an installed
        // engine that passes the check is the call's voice.
        let ok_device = LocalFacts {
            free_mem_mb: 2_000,
            abi_64: true,
            power_saver: false,
            thermal: 0,
            warmup_speed: 2.4,
            cpu_dotprod_fp16: true,
        };
        let local = SpeakFacts {
            local_voice: "june-pocket@1".into(),
            local_facts: Some(ok_device),
            ..facts("june-pocket@1", "june@1", true)
        };
        let plan = speak_plan(&local);
        assert_eq!(plan.voice, "june-pocket@1");
        // One voice per call: a line June can't say — including one the
        // engine's own `fits` gate refuses before the model runs —
        // finishes in captions, never the platform voice (founder,
        // 2026-11-14).
        assert_eq!(plan.sources, [Recorded, Local, Captions]);
        // Two engines are two voices: a local call never lists the server.
        assert!(!plan.sources.contains(&Server));
        // A safety reply still never reaches it.
        assert_eq!(
            line_source(&plan, "Call 9-8-8.", &["Call 9-8-8.".into()], true),
            Recorded
        );
        assert_eq!(
            line_source(&plan, "Not in the pack.", &[], true),
            Platform,
            "never the device engine"
        );
        // A failed check, or no engine voice, is as if there were none —
        // a caller-supplied `true` no longer exists to fake it.
        let refused = speak_plan(&SpeakFacts {
            local_facts: Some(LocalFacts {
                free_mem_mb: 300,
                ..ok_device
            }),
            ..local.clone()
        });
        assert_eq!(refused.voice, "june@1");
        let unmeasured = speak_plan(&SpeakFacts {
            local_facts: None,
            ..local.clone()
        });
        assert_eq!(unmeasured.voice, "june@1");
        let unnamed = speak_plan(&SpeakFacts {
            local_voice: "pocket".into(),
            ..local.clone()
        });
        assert_eq!(unnamed.voice, "june@1");
    }

    #[test]
    fn the_local_engine_speaks_english_only() {
        // `june-pocket@1` is an English voice: en-CA hears her, French
        // members keep their language's voices whatever the device has.
        let device = LocalFacts {
            free_mem_mb: 2_000,
            abi_64: true,
            power_saver: false,
            thermal: 0,
            warmup_speed: 2.4,
            cpu_dotprod_fp16: true,
        };
        for (lang, want_local) in [
            ("en", true),
            ("en-CA", true),
            ("en_US", true),
            ("fr-CA", false),
            ("fr", false),
        ] {
            let plan = speak_plan(&SpeakFacts {
                lang: lang.into(),
                local_voice: "june-pocket@1".into(),
                local_facts: Some(device),
                ..facts("", "june@1", true)
            });
            assert_eq!(
                plan.sources.contains(&Local),
                want_local,
                "{lang} should {}list the local engine",
                if want_local { "" } else { "not " }
            );
            assert_eq!(
                plan.voice,
                if want_local {
                    "june-pocket@1"
                } else {
                    "june@1"
                },
                "{lang} keeps its own voice"
            );
        }
    }

    #[test]
    fn the_device_check_reads_the_reported_facts() {
        let ok = LocalFacts {
            free_mem_mb: 2_000,
            abi_64: true,
            power_saver: false,
            thermal: 0,
            warmup_speed: 2.4,
            cpu_dotprod_fp16: true,
        };
        assert!(local_voice_ok(&ok));
        for f in [
            LocalFacts {
                free_mem_mb: 1_499,
                ..ok
            },
            LocalFacts {
                abi_64: false,
                ..ok
            },
            LocalFacts {
                power_saver: true,
                ..ok
            },
            LocalFacts { thermal: 2, ..ok },
            LocalFacts {
                warmup_speed: 1.19,
                ..ok
            },
            LocalFacts {
                cpu_dotprod_fp16: false,
                ..ok
            },
        ] {
            assert!(!local_voice_ok(&f), "{f:?}");
        }
        // The boundaries themselves pass and fail on their own side.
        assert!(local_voice_ok(&LocalFacts {
            free_mem_mb: LOCAL_MIN_FREE_MEM_MB,
            thermal: LOCAL_MAX_THERMAL,
            warmup_speed: LOCAL_MIN_SPEED,
            ..ok
        }));
    }

    #[test]
    fn each_line_takes_the_first_source_that_can_say_it() {
        let keys = vec!["Hello,  I'm Mira.".to_owned(), "Call 9-8-8.".to_owned()];
        let june = speak_plan(&facts("june@1", "june@1", true));
        assert_eq!(
            line_source(&june, " Hello, I'm Mira.\n", &keys, false),
            Recorded
        );
        assert_eq!(line_source(&june, "Something new.", &keys, false), Server);
        let platform = speak_plan(&facts("june@1", "", true));
        assert_eq!(
            line_source(&platform, "Hello, I'm Mira.", &keys, false),
            Platform,
            "a recorded line in another voice than the call's is not played"
        );
        let captions = speak_plan(&facts("", "", false));
        assert_eq!(
            line_source(&captions, "Hello, I'm Mira.", &keys, false),
            Captions
        );
        assert_eq!(line_source(&june, "   ", &[" ".into()], false), Server);
    }

    #[test]
    fn a_safety_reply_is_recorded_or_read_by_the_platform_never_generated() {
        let keys = vec!["Call 9-8-8.".to_owned()];
        for plan in [
            speak_plan(&facts("june@1", "june@1", true)),
            speak_plan(&facts("june@1", "june@2", true)),
            speak_plan(&facts("june@1", "", false)),
        ] {
            assert_eq!(line_source(&plan, "Call 9-8-8.", &keys, true), Recorded);
        }
        let june = speak_plan(&facts("june@1", "june@1", true));
        assert_eq!(
            line_source(&june, "Not in the pack.", &keys, true),
            Platform,
            "never the server"
        );
        let no_platform = speak_plan(&facts("june@1", "june@1", false));
        assert_eq!(
            line_source(&no_platform, "Not in the pack.", &keys, true),
            Captions
        );
        let no_pack = speak_plan(&facts("", "june@1", false));
        assert_eq!(line_source(&no_pack, "Call 9-8-8.", &keys, true), Captions);
        // A plan that lists the server for safety still never uses it.
        let forged = SpeakPlan {
            safety: vec![Server, Captions],
            ..june
        };
        assert_eq!(line_source(&forged, "Call 9-8-8.", &keys, true), Captions);
    }

    #[test]
    fn she_says_the_words_never_the_markers() {
        assert_eq!(
            spoken_text(
                "## A plan\n- **Breathe** slowly\n2. Read [the guide](https://x.ca)  \n`now`"
            ),
            "A plan\nBreathe slowly\nRead the guide\nnow"
        );
        assert_eq!(
            spoken_text("_Gently_, keep snake_case"),
            "Gently, keep snake_case"
        );
        assert_eq!(spoken_text("*one* and **two**"), "one and two");
        assert_eq!(spoken_text("  \n "), "");
        assert_eq!(spoken_text("[not a link"), "[not a link");
    }

    #[test]
    fn sentences_are_spoken_once_they_end() {
        assert_eq!(next_sentence("Hello there"), None);
        let (s, used) = next_sentence("Hello there. How are").unwrap();
        assert_eq!((s.as_str(), used), ("Hello there.", 13));
        assert_eq!(next_sentence("Version 3.5 is"), None);
        let (s, _) = next_sentence("**Yes!** Then").unwrap();
        assert_eq!(s, "Yes!");
        // A part with nothing to say is skipped.
        let (s, used) = next_sentence("- \nDone. ").unwrap();
        assert_eq!((s.as_str(), used), ("Done.", 9));
        let (s, _) = next_sentence("Ça va… Oui").unwrap();
        assert_eq!(s, "Ça va…");
    }

    #[test]
    fn a_phrase_is_wrapped_as_wav() {
        let w = wav(&[1, 0, 2, 0], 16_000);
        assert_eq!(&w[..4], b"RIFF");
        assert_eq!(&w[8..16], b"WAVEfmt ");
        assert_eq!(u32::from_le_bytes([w[4], w[5], w[6], w[7]]), 40);
        assert_eq!(u32::from_le_bytes([w[24], w[25], w[26], w[27]]), 16_000);
        assert_eq!(u32::from_le_bytes([w[40], w[41], w[42], w[43]]), 4);
        assert_eq!(&w[44..], &[1, 0, 2, 0]);
    }
}
