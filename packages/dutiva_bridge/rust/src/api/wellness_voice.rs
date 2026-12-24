// Wellness's voice, lipsync, guide-link and crisis helper surface. It is a
// sibling adapter module so the product Flutter surface can generate these
// objects directly while the monolithic compatibility adapter re-exports the
// same Rust types during the ADR-0031 migration.

#[cfg(all(not(feature = "all-products"), not(feature = "wellness")))]
use crate::api::core::unsupported_product;
use crate::api::core::{Failure, FailureKind};
use crate::api::wellness::{GentleChecks, LinkCandidate};
use flutter_rust_bridge::frb;

/// The kinds of line a field-guide section takes, the default first: the
/// core's rule, so the app offers only what the core accepts.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn guide_section_kinds(section: String) -> Vec<String> {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::guide::section_kinds(&section)
            .iter()
            .map(|k| (*k).to_owned())
            .collect()
    }
    #[cfg(not(feature = "wellness"))]
    {
        Vec::new()
    }
}

/// The gentle checks for a guide line of `kind` being written.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn guide_gentle_checks(body: String, kind: String) -> GentleChecks {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::guide::gentle_checks(&body, &kind)
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&kind);
        GentleChecks {
            too_long: false,
            kinder: None,
            names_label: false,
            needs_full_day: false,
        }
    }
}

// ── Mira's voice ────────────────────────────────────────────────────────

/// What the product's speech service can do.
#[derive(Debug, Clone)]
pub struct VoiceCaps {
    pub stt: bool,
    pub tts: bool,
}

/// A server-issued one-use authorization for generated speech. It carries
/// no text or audio.
#[derive(Debug, Clone)]
pub struct VoicePermit {
    pub permit_id: String,
    pub route: String,
    pub voice: String,
    pub lang: String,
    pub expires_in_seconds: u32,
}

/// What the app must do next in a voice call. `action` is one of
/// `open_mic`, `stop_mic`, `cancel_mic` (with `id`, the ear session),
/// `arm_silence` (`id` the timer, `ms`), `send` (`id` the turn, `text`),
/// `arm_reply_deadline` (`id`, `ms`), `stop_reply` (`id`), `speak` (`id`,
/// `text`, and `safety`: a sentence of a safety reply, to ask
/// `voice_line_source` about as one), `stop_speaking`, `keep_awake` (`on`).
#[derive(Debug, Clone)]
pub struct CallAction {
    pub action: String,
    pub id: u32,
    pub text: String,
    pub ms: u32,
    pub on: bool,
    pub safety: bool,
}

/// What the call strip shows.
#[derive(Debug, Clone)]
pub struct CallView {
    /// `greeting`, `listening`, `thinking`, `speaking`, `quiet` or `ended`.
    pub state: String,
    /// `denied`, `no-speech`, `unavailable`, `no-reply` or `no-voice`.
    pub note: Option<String>,
    pub heard: String,
    pub busy: Vec<String>,
    pub muted: bool,
    pub quiet: bool,
}

#[cfg(feature = "wellness")]
fn ear_failure(failure: &str) -> dutiva_core::call::EarFailure {
    use dutiva_core::call::EarFailure;
    match failure {
        "denied" => EarFailure::Denied,
        "no-speech" => EarFailure::NoSpeech,
        _ => EarFailure::Unavailable,
    }
}

#[cfg(feature = "wellness")]
fn call_action(e: dutiva_core::call::CallEffect) -> CallAction {
    use dutiva_core::call::CallEffect as F;
    let (action, id, text, ms, on) = match e {
        F::OpenMic { session } => ("open_mic", session, String::new(), 0, false),
        F::StopMic { session } => ("stop_mic", session, String::new(), 0, false),
        F::CancelMic { session } => ("cancel_mic", session, String::new(), 0, false),
        F::ArmSilence { token, ms } => ("arm_silence", token, String::new(), ms, false),
        F::Send { turn, text } => ("send", turn, text, 0, false),
        F::ArmReplyDeadline { turn, ms } => ("arm_reply_deadline", turn, String::new(), ms, false),
        F::StopReply { turn } => ("stop_reply", turn, String::new(), 0, false),
        F::Speak { turn, text, safety } => {
            return CallAction {
                action: "speak".to_owned(),
                id: turn,
                text,
                ms: 0,
                on: false,
                safety,
            };
        }
        F::StopSpeaking => ("stop_speaking", 0, String::new(), 0, false),
        F::KeepAwake(on) => ("keep_awake", 0, String::new(), 0, on),
    };
    CallAction {
        action: action.to_owned(),
        id,
        text,
        ms,
        on,
        safety: false,
    }
}

/// A voice call with Mira: the core's state machine, no audio in it. The
/// app reports each thing that happened and does the actions it gets back.
#[frb(opaque)]
pub struct VoiceCall {
    #[cfg(feature = "wellness")]
    inner: std::sync::Mutex<dutiva_core::call::Call>,
}

#[cfg(feature = "wellness")]
impl VoiceCall {
    fn run(&self, event: dutiva_core::call::CallEvent) -> Vec<CallAction> {
        self.inner
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .handle(event)
            .into_iter()
            .map(call_action)
            .collect()
    }
}

#[cfg(feature = "wellness")]
impl VoiceCall {
    /// A call not yet started.
    #[frb(sync)]
    #[must_use]
    pub fn new() -> Self {
        Self {
            inner: std::sync::Mutex::new(dutiva_core::call::Call::new()),
        }
    }

    /// Holds generated reply speech until the reply's final `done` (exact
    /// server speech's permit boundary).
    #[frb(sync)]
    pub fn set_buffer_replies(&self, on: bool) {
        self.inner
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .set_buffer_replies(on);
    }

    /// The member started the call.
    #[frb(sync)]
    pub fn start(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Start)
    }
    /// The member started the call, and she greets them first with `text`;
    /// the mic opens once her greeting is said.
    #[frb(sync)]
    pub fn greet(&self, text: String) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Greet { text })
    }
    /// The ear heard words: a phrase forming, or a finished one.
    #[frb(sync)]
    pub fn heard(&self, session: u32, text: String, is_final: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Heard {
            session,
            text,
            is_final,
        })
    }
    /// The ear session ended.
    #[frb(sync)]
    pub fn ear_ended(&self, session: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::EarEnded { session })
    }
    /// The ear session failed: `denied`, `no-speech` or `unavailable`.
    #[frb(sync)]
    pub fn ear_failed(&self, session: u32, failure: String) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::EarFailed {
            session,
            failure: ear_failure(&failure),
        })
    }
    /// A silence timer ran out.
    #[frb(sync)]
    pub fn silence(&self, token: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Silence { token })
    }
    /// Her turn is using tools.
    #[frb(sync)]
    pub fn reply_busy(&self, turn: u32, tools: Vec<String>) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyBusy { turn, tools })
    }
    /// More of her reply arrived; `safety` as the event's (`MiraEvent`):
    /// the server marked it part of a safety reply.
    #[frb(sync)]
    pub fn reply_delta(&self, turn: u32, text: String, safety: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyDelta { turn, text, safety })
    }
    /// What streamed of her reply so far is discarded.
    #[frb(sync)]
    pub fn reply_restart(&self, turn: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyRestart { turn })
    }
    /// Her reply is this whole text instead.
    #[frb(sync)]
    pub fn reply_replace(&self, turn: u32, text: String, safety: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyReplace { turn, text, safety })
    }
    /// Her reply is complete, or failed.
    #[frb(sync)]
    pub fn reply_done(&self, turn: u32, ok: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyDone { turn, ok })
    }
    /// The reply deadline ran out.
    #[frb(sync)]
    pub fn reply_deadline(&self, turn: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ReplyDeadline { turn })
    }
    /// Her voice reached the speaker.
    #[frb(sync)]
    pub fn speech_started(&self, turn: u32) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::SpeechStarted { turn })
    }
    /// One sentence finished, or was cut short.
    #[frb(sync)]
    pub fn speech_ended(&self, turn: u32, finished: bool) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::SpeechEnded { turn, finished })
    }
    /// The member tapped the call.
    #[frb(sync)]
    pub fn tap(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::Tap)
    }
    /// The member muted or unmuted.
    #[frb(sync)]
    pub fn toggle_mute(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ToggleMute)
    }
    /// The member switched open mic and tap-to-talk.
    #[frb(sync)]
    pub fn toggle_quiet(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::ToggleQuiet)
    }
    /// The member ended the call.
    #[frb(sync)]
    pub fn end(&self) -> Vec<CallAction> {
        self.run(dutiva_core::call::CallEvent::End)
    }

    /// What the call strip shows.
    #[frb(sync)]
    pub fn view(&self) -> CallView {
        let v = self
            .inner
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .view();
        CallView {
            state: v.state.as_str().to_owned(),
            note: v.note.map(|n| n.as_str().to_owned()),
            heard: v.heard,
            busy: v.busy,
            muted: v.muted,
            quiet: v.quiet,
        }
    }
}

#[cfg(not(feature = "wellness"))]
impl VoiceCall {
    #[frb(sync)]
    #[must_use]
    pub fn new() -> Self {
        Self {}
    }

    #[frb(sync)]
    pub fn set_buffer_replies(&self, on: bool) {
        let _ = on;
    }

    #[frb(sync)]
    pub fn start(&self) -> Vec<CallAction> {
        Vec::new()
    }
    #[frb(sync)]
    pub fn greet(&self, text: String) -> Vec<CallAction> {
        let _ = text;
        Vec::new()
    }
    #[frb(sync)]
    pub fn heard(&self, session: u32, text: String, is_final: bool) -> Vec<CallAction> {
        let _ = (session, text, is_final);
        Vec::new()
    }
    #[frb(sync)]
    pub fn ear_ended(&self, session: u32) -> Vec<CallAction> {
        let _ = session;
        Vec::new()
    }
    #[frb(sync)]
    pub fn ear_failed(&self, session: u32, failure: String) -> Vec<CallAction> {
        let _ = (session, failure);
        Vec::new()
    }
    #[frb(sync)]
    pub fn silence(&self, token: u32) -> Vec<CallAction> {
        let _ = token;
        Vec::new()
    }
    #[frb(sync)]
    pub fn reply_busy(&self, turn: u32, tools: Vec<String>) -> Vec<CallAction> {
        let _ = (turn, tools);
        Vec::new()
    }
    #[frb(sync)]
    pub fn reply_delta(&self, turn: u32, text: String, safety: bool) -> Vec<CallAction> {
        let _ = (turn, text, safety);
        Vec::new()
    }
    #[frb(sync)]
    pub fn reply_restart(&self, turn: u32) -> Vec<CallAction> {
        let _ = turn;
        Vec::new()
    }
    #[frb(sync)]
    pub fn reply_replace(&self, turn: u32, text: String, safety: bool) -> Vec<CallAction> {
        let _ = (turn, text, safety);
        Vec::new()
    }
    #[frb(sync)]
    pub fn reply_done(&self, turn: u32, ok: bool) -> Vec<CallAction> {
        let _ = (turn, ok);
        Vec::new()
    }
    #[frb(sync)]
    pub fn reply_deadline(&self, turn: u32) -> Vec<CallAction> {
        let _ = turn;
        Vec::new()
    }
    #[frb(sync)]
    pub fn speech_started(&self, turn: u32) -> Vec<CallAction> {
        let _ = turn;
        Vec::new()
    }
    #[frb(sync)]
    pub fn speech_ended(&self, turn: u32, finished: bool) -> Vec<CallAction> {
        let _ = (turn, finished);
        Vec::new()
    }
    #[frb(sync)]
    pub fn tap(&self) -> Vec<CallAction> {
        Vec::new()
    }
    #[frb(sync)]
    pub fn toggle_mute(&self) -> Vec<CallAction> {
        Vec::new()
    }
    #[frb(sync)]
    pub fn toggle_quiet(&self) -> Vec<CallAction> {
        Vec::new()
    }
    #[frb(sync)]
    pub fn end(&self) -> Vec<CallAction> {
        Vec::new()
    }

    #[frb(sync)]
    pub fn view(&self) -> CallView {
        CallView {
            state: "ended".to_owned(),
            note: None,
            heard: String::new(),
            busy: Vec::new(),
            muted: false,
            quiet: false,
        }
    }
}

/// Where to listen (ADR-0003): `device`, `server`, `platform` (only with
/// consent), or none.
#[frb(sync)]
#[must_use]
#[allow(clippy::fn_params_excessive_bools)] // four independent facts
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_listen_route(
    on_device: bool,
    server: bool,
    platform: bool,
    consent: bool,
) -> Option<String> {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::voice::listen_route(on_device, server, platform, consent).map(str::to_owned)
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&server, &platform, &consent);
        None
    }
}

/// Where a line's sound comes from (ADR-0004), by stable names, in the
/// speaking order. `Local` is reserved: the core never chooses it yet.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SpeakSource {
    /// A line in the app's recorded pack, in the call's voice.
    Recorded,
    /// The call's voice on this device (reserved).
    Local,
    /// The call's voice from `portal-voice`.
    Server,
    /// The platform's own voice that needs no network.
    Platform,
    /// The captions alone.
    Captions,
}

#[cfg(feature = "wellness")]
impl From<dutiva_core::voice::SpeakSource> for SpeakSource {
    fn from(s: dutiva_core::voice::SpeakSource) -> Self {
        use dutiva_core::voice::SpeakSource as S;
        match s {
            S::Recorded => Self::Recorded,
            S::Local => Self::Local,
            S::Server => Self::Server,
            S::Platform => Self::Platform,
            S::Captions => Self::Captions,
        }
    }
}

#[cfg(feature = "wellness")]
impl From<SpeakSource> for dutiva_core::voice::SpeakSource {
    fn from(s: SpeakSource) -> Self {
        match s {
            SpeakSource::Recorded => Self::Recorded,
            SpeakSource::Local => Self::Local,
            SpeakSource::Server => Self::Server,
            SpeakSource::Platform => Self::Platform,
            SpeakSource::Captions => Self::Captions,
        }
    }
}

/// What the app reports when a call starts, for the call's language
/// (a voice is an id such as `june@1`; empty means none).
#[derive(Debug, Clone)]
pub struct SpeakFacts {
    /// The call's language, a BCP-47 tag (`en-CA`).
    pub lang: String,
    /// The voice of the app's recorded pack in the language.
    pub pack_voice: String,
    /// The voice `portal-voice` speaks the language in, when it can now.
    pub server_voice: String,
    /// The device has a platform voice that needs no network.
    pub platform_voice: bool,
    /// The voice a device engine runs (`june-pocket@1`), when its model
    /// and voice are installed; else empty.
    pub local_voice: String,
    /// What the app just measured — the facts, not the verdict: the
    /// core decides ([`voice_local_ok`]). `None` while none ran.
    pub local_facts: Option<LocalFacts>,
}

/// What the app measures for the device check ([`voice_local_ok`]): free
/// memory, the ABI, power saving, the thermal state, and the speed a
/// short warm-up just measured. Facts the app reports; the rule is the
/// core's.
#[derive(Debug, Clone)]
pub struct LocalFacts {
    /// Free RAM the OS reports, in MB.
    pub free_mem_mb: u32,
    /// A 64-bit ABI.
    pub abi64: bool,
    /// The OS is power-saving.
    pub power_saver: bool,
    /// The OS's thermal state: 0 nominal, 1 fair, 2 serious, 3 critical.
    pub thermal: u8,
    /// Audio seconds per generation second the warm-up just measured.
    pub warmup_speed: f64,
    /// The CPU has the instructions the engine build pins: dotprod and
    /// FP16 on arm64, the x86-64-v2 baseline on x86_64.
    pub cpu_dotprod_fp16: bool,
}

#[cfg(feature = "wellness")]
impl From<LocalFacts> for dutiva_core::voice::LocalFacts {
    fn from(f: LocalFacts) -> Self {
        Self {
            free_mem_mb: f.free_mem_mb,
            abi_64: f.abi64,
            power_saver: f.power_saver,
            thermal: f.thermal,
            warmup_speed: f.warmup_speed,
            cpu_dotprod_fp16: f.cpu_dotprod_fp16,
        }
    }
}

/// The device check, a pure core rule: whether an on-device engine may
/// speak on what the app reports.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_local_ok(facts: LocalFacts) -> bool {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::voice::local_voice_ok(&facts.into())
    }
    #[cfg(not(feature = "wellness"))]
    {
        false
    }
}

/// A call's speaking plan: its one voice, and the sources for ordinary
/// lines and for safety replies, in order.
#[derive(Debug, Clone)]
pub struct SpeakPlan {
    /// The call's voice; empty for the platform voice or captions.
    pub voice: String,
    /// The recorded pack's voice; empty without a pack.
    pub pack_voice: String,
    /// An ordinary line's sources, ending with `Captions`.
    pub sources: Vec<SpeakSource>,
    /// A safety reply's sources, ending with `Captions`.
    pub safety: Vec<SpeakSource>,
}

#[cfg(feature = "wellness")]
impl From<dutiva_core::voice::SpeakPlan> for SpeakPlan {
    fn from(p: dutiva_core::voice::SpeakPlan) -> Self {
        Self {
            voice: p.voice,
            pack_voice: p.pack_voice,
            sources: p.sources.into_iter().map(Into::into).collect(),
            safety: p.safety.into_iter().map(Into::into).collect(),
        }
    }
}

#[cfg(feature = "wellness")]
impl From<SpeakPlan> for dutiva_core::voice::SpeakPlan {
    fn from(p: SpeakPlan) -> Self {
        Self {
            voice: p.voice,
            pack_voice: p.pack_voice,
            sources: p.sources.into_iter().map(Into::into).collect(),
            safety: p.safety.into_iter().map(Into::into).collect(),
        }
    }
}

/// The call's speaking plan (ADR-0004): one voice per call, the same voice
/// on the device before the server, captions always.
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand records over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_speak_plan(facts: SpeakFacts) -> SpeakPlan {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::voice::speak_plan(&dutiva_core::voice::SpeakFacts {
            lang: facts.lang,
            pack_voice: facts.pack_voice,
            server_voice: facts.server_voice,
            platform_voice: facts.platform_voice,
            local_voice: facts.local_voice,
            local_facts: facts.local_facts.map(|f| f.into()),
        })
        .into()
    }
    #[cfg(not(feature = "wellness"))]
    {
        SpeakPlan {
            voice: String::new(),
            pack_voice: String::new(),
            sources: Vec::new(),
            safety: Vec::new(),
        }
    }
}

/// Where one line of the call is spoken: `pack_keys` are the recorded
/// pack's line keys; a safety reply is never in a generated voice.
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand values over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_line_source(
    plan: SpeakPlan,
    caption: String,
    pack_keys: Vec<String>,
    is_safety: bool,
) -> SpeakSource {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::voice::line_source(&plan.into(), &caption, &pack_keys, is_safety).into()
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&caption, &pack_keys, &is_safety);
        SpeakSource::Captions
    }
}

/// Whether two sources speak the same voice (`june@1` and `june@1`).
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voices_match(a: String, b: String) -> bool {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::speech::voices_match(&a, &b)
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&b);
        false
    }
}

/// What stops a recorded pack's recipe (JSON, `None` when it has none)
/// from standing for `voice`, in words; empty when it passes.
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_recipe_problems(recipe: Option<String>, voice: String) -> Vec<String> {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::speech::recipe_problems(recipe.as_deref(), &voice)
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&voice);
        Vec::new()
    }
}

/// The voice a recorded pack may report: `voice` when its recipe passes,
/// else empty (a pack with no approved recipe never plays).
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_pack_voice(voice: String, recipe: Option<String>) -> String {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::speech::pack_voice(&voice, recipe.as_deref())
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&recipe);
        String::new()
    }
}

/// The on-device engine's files, each with the hex SHA-256 its recipe
/// recorded: checked before any load (ADR-0003: product assets in
/// app-private storage, checked by hash before use).
#[derive(Debug, Clone)]
pub struct LocalVoiceAssets {
    /// The voice to speak (`june-pocket@1`) — must be one the engine
    /// approves; the recipe's hashes are compiled in, so swapped files
    /// beside a swapped manifest cannot pass.
    pub voice_id: String,
    /// `config.json`.
    pub config: String,
    /// The weights file.
    pub weights: String,
    /// `tokenizer.json`.
    pub tokenizer: String,
    /// The voice state (`.safetensors`).
    pub voice: String,
}

/// June on the device (Pocket TTS, `june-pocket@1`), behind `local-voice`:
/// the checked assets in, [`SpeechPart`]s out, one sentence at a time.
/// Generation runs off the UI thread; `speak` per sentence lets the app
/// pipeline generation ahead of playback, one call at a time.
/// Built without `local-voice` the object still exists — every app
/// compiles against it — but `load` always fails `missing_asset`: the
/// feature is what installs the engine.
#[frb(opaque)]
pub struct LocalVoice {
    #[cfg(feature = "local-voice")]
    engine: std::sync::Mutex<dutiva_speech::PocketEngine>,
    /// Everything `fits` needs, held outside the lock: `speak` holds
    /// the engine for a whole generation, and this method runs on
    /// Flutter's UI thread (`#[frb(sync)]`), so a `fits` through the
    /// engine's mutex would freeze the app for a sentence. The gate
    /// carries its own tokenizer and the session's fixed numbers.
    #[cfg(feature = "local-voice")]
    gate: std::sync::Arc<dutiva_speech::FitGate>,
    /// The cancellation epoch, outside the lock: `cancel` moves it, so
    /// a `speak` waiting on the lock while `stop` ran is refused
    /// `cancelled` before the model ever runs.
    #[cfg(feature = "local-voice")]
    generation: dutiva_speech::Generation,
}

impl LocalVoice {
    /// Load the checked assets and prime the voice.
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`] — `missing_asset`, `asset_hash` or
    /// `model` when the runtime refuses a checked file.
    pub fn load(assets: LocalVoiceAssets) -> Result<Self, Failure> {
        #[cfg(not(feature = "local-voice"))]
        {
            let _ = assets;
            Err(local_disabled())
        }
        #[cfg(feature = "local-voice")]
        {
            let checked = dutiva_speech::VoiceAssets {
                voice_id: assets.voice_id,
                config: assets.config.into(),
                weights: assets.weights.into(),
                tokenizer: assets.tokenizer.into(),
                voice: assets.voice.into(),
            }
            .check()
            .map_err(local_failure)?;
            let engine = dutiva_speech::PocketEngine::load(&checked).map_err(local_failure)?;
            let gate = engine.fit_gate();
            let generation = engine.generation();
            Ok(Self {
                engine: std::sync::Mutex::new(engine),
                gate,
                generation,
            })
        }
    }

    /// End the running line and every sentence queued behind it: the
    /// epoch moves, so a `speak` still waiting on the lock fails
    /// `cancelled` before the model runs — no sentence of a stopped
    /// turn spends CPU. No-op without the engine.
    #[cfg(feature = "local-voice")]
    pub fn cancel(&self) {
        self.generation.cancel();
    }

    /// No-op — this build carries no engine to cancel.
    #[cfg(not(feature = "local-voice"))]
    pub fn cancel(&self) {}

    /// Tune the ending for listening tests — the extra frames, the
    /// sound threshold, the fade and the pad — without rebuilding. The
    /// approved defaults are the engine's; `warmup` and `speak` use
    /// whatever was set last. Only a build with `voice-tuning` applies
    /// it (Wellness debug); every other build is a no-op. Values are
    /// checked: a NaN or a negative span returns `bad_tune`, never
    /// reaches the sample math.
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`] — `bad_tune` for a value outside its
    /// bounds, or `busy`/`cancelled`/`model` as [`Self::speak`].
    #[allow(unused_variables)]
    pub fn tune(
        &self,
        frames_after_eos: u32,
        sound_level: u8,
        fade_ms: f64,
        pad_ms: f64,
    ) -> Result<(), Failure> {
        #[cfg(all(feature = "local-voice", feature = "voice-tuning"))]
        {
            use dutiva_speech::Engine as _;
            self.engine
                .lock()
                .unwrap_or_else(std::sync::PoisonError::into_inner)
                .tune(dutiva_speech::Ending {
                    frames_after_eos,
                    sound_level,
                    fade_ms,
                    pad_ms,
                })
                .map_err(local_failure)
        }
        #[cfg(not(all(feature = "local-voice", feature = "voice-tuning")))]
        {
            let _ = (frames_after_eos, sound_level, fade_ms, pad_ms);
            Ok(())
        }
    }

    /// The speed the device check reports: audio seconds per generation
    /// second on a fixed short line (not a member's).
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`], as [`Self::speak`].
    #[cfg(feature = "local-voice")]
    pub fn warmup(&self) -> Result<f64, Failure> {
        Ok(self.speak_inner("Hello.", "en", 0, false)?.speed())
    }

    /// The speed the device check reports — always `missing_asset`
    /// without the engine.
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`] — `missing_asset`.
    #[cfg(not(feature = "local-voice"))]
    pub fn warmup(&self) -> Result<f64, Failure> {
        Err(local_disabled())
    }

    /// Whether the sentence fits the session's primed KV budget — the
    /// engine's own check, before the model runs, through [`Self::gate`]
    /// so it never waits on a running `speak`. `false` ends the line
    /// in captions, like any line June can't say — never a mid-call
    /// `model` failure.
    #[cfg(feature = "local-voice")]
    #[frb(sync)]
    pub fn fits(&self, sentence: String) -> bool {
        self.gate.fits(&sentence)
    }

    /// No engine, nothing fits — always `false` in this build.
    #[cfg(not(feature = "local-voice"))]
    #[frb(sync)]
    pub fn fits(&self, sentence: String) -> bool {
        let _ = sentence;
        false
    }

    /// One sentence in, one part out, in `june-pocket@1`. `safety` is the
    /// server's mark: a marked line is refused before the model runs.
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`] — `code` says how
    /// ([`dutiva_speech::SpeechError::code`]).
    #[cfg(feature = "local-voice")]
    pub fn speak(
        &self,
        sentence: String,
        lang: String,
        index: u32,
        safety: bool,
    ) -> Result<SpeechPart, Failure> {
        Ok(self
            .speak_inner(&sentence, &lang, index, safety)?
            .part
            .into())
    }

    /// One sentence in — refused `missing_asset` without the engine.
    ///
    /// # Errors
    /// [`FailureKind::LocalVoice`] — `missing_asset`.
    #[cfg(not(feature = "local-voice"))]
    pub fn speak(
        &self,
        sentence: String,
        lang: String,
        index: u32,
        safety: bool,
    ) -> Result<SpeechPart, Failure> {
        let _ = (sentence, lang, index, safety);
        Err(local_disabled())
    }

    #[cfg(feature = "local-voice")]
    fn speak_inner(
        &self,
        sentence: &str,
        lang: &str,
        index: u32,
        safety: bool,
    ) -> Result<dutiva_speech::SpeakOutcome, Failure> {
        use dutiva_speech::Engine as _;
        // Stamp the issue before the lock: a cancel() landing while
        // this call waits makes the stamp stale and the speak refuses.
        let issued = self.generation.issue();
        self.engine
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
            .speak(sentence, lang, index, safety, issued)
            .map_err(local_failure)
    }
}

#[cfg(feature = "local-voice")]
fn local_failure(e: dutiva_speech::SpeechError) -> Failure {
    Failure {
        kind: FailureKind::LocalVoice,
        code: e.code().to_owned(),
    }
}

/// The stub's one failure: this build carries no local engine, so the
/// asset is always "missing" however real the files look.
#[cfg(not(feature = "local-voice"))]
fn local_disabled() -> Failure {
    Failure {
        kind: FailureKind::LocalVoice,
        code: "missing_asset".to_owned(),
    }
}

/// A reply as it is said aloud: the words, never the markdown.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn voice_spoken_text(markdown: String) -> String {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::voice::spoken_text(&markdown)
    }
    #[cfg(not(feature = "wellness"))]
    {
        String::new()
    }
}

/// Text shared into the app, as the member will see it; `None` when
/// nothing is left (ADR-0002).
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn carried_text(raw: String) -> Option<String> {
    #[cfg(any(feature = "invest", feature = "wellness"))]
    {
        dutiva_core::memory::carried_text(&raw)
    }
    #[cfg(not(any(feature = "invest", feature = "wellness")))]
    {
        None
    }
}

/// What a move names that it could link to: an exercise by its title
/// (`exercise_slugs` and `exercise_titles` side by side), else a pause.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn guide_suggest_link(
    body: String,
    habit_ids: Vec<String>,
    habit_names: Vec<String>,
    exercise_slugs: Vec<String>,
    exercise_titles: Vec<String>,
) -> Option<LinkCandidate> {
    #[cfg(feature = "wellness")]
    {
        let habits: Vec<(String, String)> = habit_ids.into_iter().zip(habit_names).collect();
        let ex: Vec<(String, String)> = exercise_slugs.into_iter().zip(exercise_titles).collect();
        dutiva_core::guide::suggest_link(&body, &habits, &ex)
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&habit_ids, &habit_names, &exercise_slugs, &exercise_titles);
        None
    }
}

// ── Mira's lips ─────────────────────────────────────────────────────────

/// What Mira's figure reads each frame: her mouth (already blended and
/// held to its top speed; 0 when idle) and how far the caption has got.
#[derive(Debug, Clone, Copy)]
pub struct LipsyncFrame {
    /// A line is in flight.
    pub active: bool,
    /// It is still being fetched.
    pub loading: bool,
    /// The mouth data is exact (never, for a device or silent line).
    pub exact: bool,
    /// Jaw and lips opening, 0 to 1.
    pub open: f64,
    /// Lips spread (+) or rounded (-), -1 to 1.
    pub wide: f64,
    /// Teeth on the lower lip, 0 to 1.
    pub tuck: f64,
    /// Tongue showing, 0 to 1.
    pub tongue: f64,
    /// Emphasis, 0 to 1.
    pub accent: f64,
    /// Loudness, 0 to 1.
    pub level: f64,
    /// Caption UTF-16 units spoken so far; never goes back.
    pub chars: u32,
    /// How far through the line, 0 to 1.
    pub progress: f64,
    /// The line started since the previous frame.
    pub started: bool,
    /// Sentences inside the line that ended since the previous frame.
    pub sentences: u32,
    /// The line ended since the previous frame.
    pub ended: bool,
    /// It ran its course (with `ended`).
    pub ok: bool,
}

#[cfg(feature = "wellness")]
impl From<dutiva_core::lipsync::LipsyncFrame> for LipsyncFrame {
    fn from(f: dutiva_core::lipsync::LipsyncFrame) -> Self {
        Self {
            active: f.active,
            loading: f.loading,
            exact: f.exact,
            open: f.open,
            wide: f.wide,
            tuck: f.tuck,
            tongue: f.tongue,
            accent: f.accent,
            level: f.level,
            chars: f.chars,
            progress: f.progress,
            started: f.started,
            sentences: f.sentences,
            ended: f.ended,
            ok: f.ok,
        }
    }
}

#[cfg(not(feature = "wellness"))]
fn empty_lipsync_frame() -> LipsyncFrame {
    LipsyncFrame {
        active: false,
        loading: false,
        exact: false,
        open: 0.0,
        wide: 0.0,
        tuck: 0.0,
        tongue: 0.0,
        accent: 0.0,
        level: 0.0,
        chars: 0,
        progress: 0.0,
        started: false,
        sentences: 0,
        ended: false,
        ok: false,
    }
}

/// One sentence of Mira's, spoken by the device voice or shown silently
/// (captions only). The app gives the voice `spoken_form`, forwards the
/// voice's start, word and end with its own monotonic time in seconds,
/// and calls `frame` once per drawn frame. Every call is synchronous.
#[frb(opaque)]
pub struct LipsyncLine {
    #[cfg(feature = "wellness")]
    inner: std::sync::Mutex<dutiva_core::lipsync::LipsyncLine>,
}

#[cfg(feature = "wellness")]
impl LipsyncLine {
    fn with<T>(&self, f: impl FnOnce(&mut dutiva_core::lipsync::LipsyncLine) -> T) -> T {
        f(&mut self
            .inner
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner))
    }
}

#[cfg(feature = "wellness")]
impl LipsyncLine {
    /// A sentence for the device voice in `lang`, whose pace so far is
    /// `pace` (1 for a voice not heard yet).
    #[frb(sync)]
    #[must_use]
    pub fn device(caption: String, lang: String, pace: f64) -> Self {
        Self {
            inner: std::sync::Mutex::new(dutiva_core::lipsync::LipsyncLine::device(
                &caption, &lang, pace,
            )),
        }
    }

    /// A sentence shown silently, at reading pace from the first frame.
    #[frb(sync)]
    #[must_use]
    pub fn silent(caption: String, lang: String) -> Self {
        Self {
            inner: std::sync::Mutex::new(dutiva_core::lipsync::LipsyncLine::silent(
                &caption, &lang,
            )),
        }
    }

    /// A sentence spoken by an exact source in `lang`: its lips come from
    /// the parts' tracks, on the heard clock (the player's position, s).
    #[frb(sync)]
    #[must_use]
    pub fn exact(caption: String, lang: String) -> Self {
        Self {
            inner: std::sync::Mutex::new(dutiva_core::lipsync::LipsyncLine::exact(&caption, &lang)),
        }
    }

    /// A speech part of an exact line (`track` as JSON, from `SpeechPart`),
    /// heard from `at` on the heard clock (its scheduled start plus the
    /// part's `skew`); `index` is the part's: the sentence of the line it
    /// says, whose start its caption indices are moved to. Ignored on a
    /// device or silent line.
    ///
    /// # Errors
    /// `InvalidMessage` when `track` is not a speech track.
    #[frb(sync)]
    pub fn add_part(&self, track: String, at: f64, index: u32) -> Result<(), Failure> {
        let track = dutiva_core::lipsync::parse_track(&track)?;
        self.with(|l| l.add_part(&track, at, index));
        Ok(())
    }
    /// No more parts will come to this exact line.
    #[frb(sync)]
    pub fn set_complete(&self) {
        self.with(dutiva_core::lipsync::LipsyncLine::set_complete);
    }
    /// The frame to draw when the player has been heard to `heard` (s).
    #[frb(sync)]
    pub fn frame_heard(&self, heard: f64) -> LipsyncFrame {
        self.with(|l| l.frame_heard(heard)).into()
    }

    /// What the voice must be given.
    #[frb(sync)]
    pub fn spoken_form(&self) -> String {
        self.with(|l| l.spoken_form().to_owned())
    }
    /// The voice started (`wall`: the app's monotonic seconds).
    #[frb(sync)]
    pub fn on_voice_start(&self, wall: f64) {
        self.with(|l| l.on_voice_start(wall));
    }
    /// The voice reached `spoken_index` (UTF-16 units of the spoken form).
    #[frb(sync)]
    pub fn on_word(&self, spoken_index: u32, wall: f64) {
        self.with(|l| l.on_word(spoken_index, wall));
    }
    /// The voice ended, finished or not.
    #[frb(sync)]
    pub fn on_voice_end(&self, wall: f64, finished: bool) {
        self.with(|l| l.on_voice_end(wall, finished));
    }
    /// The frame to draw at `wall`.
    #[frb(sync)]
    pub fn frame(&self, wall: f64) -> LipsyncFrame {
        self.with(|l| l.frame(wall)).into()
    }
    /// The device voice's pace after the line, for the next one.
    #[frb(sync)]
    pub fn learned_pace(&self) -> f64 {
        self.with(|l| l.learned_pace())
    }
    /// Cut the line short: the next frame reports its end, not ok.
    #[frb(sync)]
    pub fn stop(&self) {
        self.with(dutiva_core::lipsync::LipsyncLine::stop);
    }
}

#[cfg(not(feature = "wellness"))]
impl LipsyncLine {
    #[frb(sync)]
    #[must_use]
    pub fn device(caption: String, lang: String, pace: f64) -> Self {
        let _ = (caption, lang, pace);
        Self {}
    }
    #[frb(sync)]
    #[must_use]
    pub fn silent(caption: String, lang: String) -> Self {
        let _ = (caption, lang);
        Self {}
    }
    #[frb(sync)]
    #[must_use]
    pub fn exact(caption: String, lang: String) -> Self {
        let _ = (caption, lang);
        Self {}
    }
    #[frb(sync)]
    pub fn add_part(&self, track: String, at: f64, index: u32) -> Result<(), Failure> {
        let _ = (track, at, index);
        unsupported_product()
    }
    #[frb(sync)]
    pub fn set_complete(&self) {}
    #[frb(sync)]
    pub fn frame_heard(&self, heard: f64) -> LipsyncFrame {
        let _ = heard;
        empty_lipsync_frame()
    }
    #[frb(sync)]
    pub fn spoken_form(&self) -> String {
        String::new()
    }
    #[frb(sync)]
    pub fn on_voice_start(&self, wall: f64) {
        let _ = wall;
    }
    #[frb(sync)]
    pub fn on_word(&self, spoken_index: u32, wall: f64) {
        let _ = (spoken_index, wall);
    }
    #[frb(sync)]
    pub fn on_voice_end(&self, wall: f64, finished: bool) {
        let _ = (wall, finished);
    }
    #[frb(sync)]
    pub fn frame(&self, wall: f64) -> LipsyncFrame {
        let _ = wall;
        empty_lipsync_frame()
    }
    #[frb(sync)]
    pub fn learned_pace(&self) -> f64 {
        1.0
    }
    #[frb(sync)]
    pub fn stop(&self) {}
}

/// One sentence of speech from an exact source (a recorded line, June on
/// the server, later June on the device): its track (version 1, as JSON,
/// for `LipsyncLine.add_part`), its 16-bit little-endian mono PCM and
/// sample rate, and the voice that made it.
#[derive(Debug, Clone)]
pub struct SpeechPart {
    /// Its sentence's place in what was sent to be spoken, from 0.
    pub index: u32,
    /// The voice that spoke it.
    pub voice: String,
    /// Its speech track, as JSON.
    pub track: String,
    /// Its audio: 16-bit little-endian mono PCM.
    pub pcm: Vec<u8>,
    /// Samples per second.
    pub sample_rate: u32,
    /// The decoder's padding in front of the speech (s): add the part to
    /// its line at its scheduled start plus this.
    pub skew: f64,
}

#[cfg(feature = "wellness")]
impl From<dutiva_core::speech::SpeechPart> for SpeechPart {
    fn from(p: dutiva_core::speech::SpeechPart) -> Self {
        let skew = p.skew();
        Self {
            index: p.index,
            track: dutiva_core::lipsync::track_json(&p.track),
            voice: p.voice,
            pcm: p.pcm,
            sample_rate: p.sample_rate,
            skew,
        }
    }
}

/// The speech parts of one text, read as they come: fed the server's
/// answer (bytes or lines) or parts made on the device (a WAV and its
/// track), and pulled with `next_part`. Every part must be in the stream's
/// voice and in order; the first problem stops it, after the parts before
/// it.
#[frb(opaque)]
pub struct SpeechStream {
    #[cfg(feature = "wellness")]
    inner: std::sync::Mutex<dutiva_core::speech::SpeechStream>,
}

#[cfg(feature = "wellness")]
impl SpeechStream {
    fn with<T>(&self, f: impl FnOnce(&mut dutiva_core::speech::SpeechStream) -> T) -> T {
        f(&mut self
            .inner
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner))
    }
}

#[cfg(feature = "wellness")]
impl SpeechStream {
    /// A stream of parts in `voice` (the call's voice, or the pack's for a
    /// recorded line).
    #[frb(sync)]
    #[must_use]
    pub fn new(voice: String) -> Self {
        Self {
            inner: std::sync::Mutex::new(dutiva_core::speech::SpeechStream::new(&voice)),
        }
    }
    /// The voice every part must be in.
    #[frb(sync)]
    pub fn voice(&self) -> String {
        self.with(|s| s.voice().to_owned())
    }
    /// Bytes of the server's answer, as they arrive.
    pub fn push_bytes(&self, chunk: Vec<u8>) {
        self.with(|s| s.push_bytes(&chunk));
    }
    /// One whole line of the server's answer.
    pub fn push_line(&self, line: String) {
        self.with(|s| s.push_line(&line));
    }
    /// A part made on the device: its track (JSON) and a WAV file.
    pub fn push_wav(&self, index: u32, voice: String, track: String, wav: Vec<u8>) {
        self.with(|s| s.push_wav_json(index, &voice, &track, &wav));
    }
    /// No more input will come.
    #[frb(sync)]
    pub fn finish(&self) {
        self.with(dutiva_core::speech::SpeechStream::finish);
    }
    /// The next part when one is ready; none while waiting, and once over.
    /// Not a sync call: a part's skew is measured on its audio and its PCM
    /// copied off the UI isolate.
    ///
    /// # Errors
    /// `InvalidSpeech` (its code says how), or `Server` when the server
    /// stopped with an error.
    pub fn next_part(&self) -> Result<Option<SpeechPart>, Failure> {
        Ok(self
            .with(dutiva_core::speech::SpeechStream::next_part)?
            .map(Into::into))
    }
    /// Every part has been taken and no more will come.
    #[frb(sync)]
    pub fn is_over(&self) -> bool {
        self.with(|s| s.is_over())
    }
}

#[cfg(not(feature = "wellness"))]
impl SpeechStream {
    #[frb(sync)]
    #[must_use]
    pub fn new(voice: String) -> Self {
        let _ = voice;
        Self {}
    }
    #[frb(sync)]
    pub fn voice(&self) -> String {
        String::new()
    }
    pub fn push_bytes(&self, chunk: Vec<u8>) {
        let _ = chunk;
    }
    pub fn push_line(&self, line: String) {
        let _ = line;
    }
    pub fn push_wav(&self, index: u32, voice: String, track: String, wav: Vec<u8>) {
        let _ = (index, voice, track, wav);
    }
    #[frb(sync)]
    pub fn finish(&self) {}
    pub fn next_part(&self) -> Result<Option<SpeechPart>, Failure> {
        unsupported_product()
    }
    #[frb(sync)]
    pub fn is_over(&self) -> bool {
        true
    }
}

/// A line's key in a recorded pack: its words, whatever its spacing (how
/// the core matches a caption to a pack line).
#[frb(sync)]
#[must_use]
#[allow(clippy::needless_pass_by_value)] // the bindings hand strings over by value
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn lipsync_line_key(text: String) -> String {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::lipsync::line_key(&text)
    }
    #[cfg(not(feature = "wellness"))]
    {
        String::new()
    }
}

/// What a voice is given for `caption` in `lang` (written forms such as
/// `9-8-8` said in words); the caption keeps the written form.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn lipsync_spoken_form(caption: String, lang: String) -> String {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::lipsync::spoken(&caption, &lang)
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&lang);
        String::new()
    }
}

/// What a text carries (feature `safety`, ADR-0005): the core's port of
/// the server's crisis rule — self-harm and harm-to-others.
#[derive(Debug, Clone)]
pub struct CrisisSignal {
    /// Self-harm / suicide signal (direct or passive).
    pub self_harm: bool,
    /// Harm-to-others signal.
    pub others: bool,
}

/// The member's words before they go: a crisis signal never waits on the
/// network and never reaches a model, so the app asks before sending.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn crisis_signal(text: String) -> CrisisSignal {
    #[cfg(feature = "wellness")]
    {
        let s = dutiva_core::crisis_signal(&text);
        CrisisSignal {
            self_harm: s.self_harm,
            others: s.others,
        }
    }
    #[cfg(not(feature = "wellness"))]
    {
        CrisisSignal {
            self_harm: false,
            others: false,
        }
    }
}

/// The thread window for a crisis mark (`CRISIS_MARK_WINDOW`): the
/// core's data, so a client slices the same span.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn crisis_window() -> u32 {
    #[cfg(feature = "wellness")]
    {
        dutiva_core::crisis_window() as u32
    }
    #[cfg(not(feature = "wellness"))]
    {
        0
    }
}

/// A crisis anywhere in the thread's last messages (the window is the
/// core's data) marks the turn: the fixed route line and card show even
/// when the send never leaves the device.
#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn thread_crisis(recent: Vec<String>) -> bool {
    #[cfg(feature = "wellness")]
    {
        let texts: Vec<&str> = recent.iter().map(String::as_str).collect();
        dutiva_core::thread_crisis(&texts)
    }
    #[cfg(not(feature = "wellness"))]
    {
        false
    }
}

/// Where a turn of Mira's goes (ADR-0005, decision 3): the app reports
/// what the device can do — today `device_ok` is always false, no model
/// ships — and the core answers; a crisis turn is never a model's.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ThinkSource {
    /// The fixed route line and card.
    Crisis,
    /// A later device model, only ever on a non-crisis turn.
    Device,
    /// The server's Mira, as today.
    Server,
    /// Nothing reachable and nothing to say: the app's own words.
    Offline,
}

#[frb(sync)]
#[must_use]
#[allow(unused_variables)] // the typed-stub half does not use every input
pub fn think_source(signal: CrisisSignal, device_ok: bool, online: bool) -> ThinkSource {
    #[cfg(feature = "wellness")]
    {
        use dutiva_core::ThinkSource as S;
        match dutiva_core::think_source(
            dutiva_core::CrisisSignal {
                self_harm: signal.self_harm,
                others: signal.others,
            },
            device_ok,
            online,
        ) {
            S::Crisis => ThinkSource::Crisis,
            S::Device => ThinkSource::Device,
            S::Server => ThinkSource::Server,
            S::Offline => ThinkSource::Offline,
        }
    }
    #[cfg(not(feature = "wellness"))]
    {
        let _ = (&device_ok, &online);
        ThinkSource::Offline
    }
}

#[cfg(all(test, feature = "local-voice"))]
mod fits_lock_tests {
    use super::{LocalVoice, LocalVoiceAssets};
    use std::sync::Arc;
    use std::sync::mpsc::channel;
    use std::time::{Duration, Instant};

    /// `fits` answers the queue's next-sentence question while the last
    /// line is still generating: it runs on Flutter's UI thread
    /// (`#[frb(sync)]`), and `speak` holds the engine's lock for the
    /// whole generation — a `fits` through the same lock would freeze
    /// the app for a sentence (an ANR past 5 s). The gate beside the
    /// engine answers without it. Opt in with
    /// `DUTIVA_POCKET_ASSETS=<dir>` and `--ignored`.
    #[test]
    #[ignore = "needs the real weights: DUTIVA_POCKET_ASSETS=<dir>"]
    fn fits_never_waits_on_the_engine_lock() {
        let dir = std::path::PathBuf::from(std::env::var("DUTIVA_POCKET_ASSETS").unwrap());
        let at = |name: &str| dir.join(name).to_string_lossy().into_owned();
        let voice = Arc::new(
            LocalVoice::load(LocalVoiceAssets {
                voice_id: "june-pocket@1".to_owned(),
                config: at("config.json"),
                weights: at("model.safetensors"),
                tokenizer: at("tokenizer.json"),
                voice: at("june-pocket.safetensors"),
            })
            .unwrap(),
        );
        // The lock held on another thread is the wait `speak_inner`
        // imposes — for far longer than the assertion allows.
        let (locked_tx, locked_rx) = channel::<()>();
        let (release_tx, release_rx) = channel::<()>();
        let holder = std::thread::spawn({
            let voice = Arc::clone(&voice);
            move || {
                let _guard = voice.engine.lock().unwrap();
                locked_tx.send(()).unwrap();
                // Held "forever" next to the assert, not literally: a
                // deadlock still fails on time, never hangs the run.
                let _ = release_rx.recv_timeout(Duration::from_secs(30));
            }
        });
        locked_rx.recv().unwrap();
        let at = Instant::now();
        assert!(voice.fits("Take a slow breath.".to_owned()));
        let took = at.elapsed();
        eprintln!("fits answered in {took:?} under the engine's lock");
        assert!(
            took < Duration::from_millis(500),
            "fits waited {took:?} — a running speak would hold it for a sentence"
        );
        drop(release_tx);
        holder.join().unwrap();
    }
}
