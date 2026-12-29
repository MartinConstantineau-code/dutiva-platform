//! Speech from an exact source (Wellness): who speaks, and what every exact
//! source hands over ([ADR-0004](../../../docs/archive/adr/0004-voice-sources.md),
//! decisions 1 and 5). Pure: no audio device, network, crypto or model
//! runtime; the apps own the player, `portal-voice` and later a device
//! engine own the synthesis.
//!
//! - **A voice is data.** [`VoiceId`] (`june@1`: a name and a version)
//!   names it; a [`VoiceRecipe`] defines it (the clip's SHA-256, the model
//!   and its version, the settings, the seed, and the listening result
//!   that approved it). [`voices_match`] says two sources speak the same
//!   voice; [`VoiceRecipe::same_voice`] that two recipes make it the same
//!   way.
//! - **One unit, a speech part.** [`SpeechPart`]: one sentence's speech
//!   track (version 1), its PCM (16-bit little-endian mono) and sample
//!   rate, and the voice that made it. A recorded line, June on the server
//!   and later June on the device all hand over parts; nothing downstream
//!   can tell which.
//! - **WAV in.** [`read_wav`] takes 16-bit PCM mono only, and refuses
//!   anything else with [`CoreError::InvalidSpeech`]
//!   (`crate::voice::wav` writes the same shape for uploads).
//! - **A pull stream.** [`SpeechStream`]: fed the server's answer as it
//!   arrives (or parts directly, from the pack or an engine), read with
//!   [`SpeechStream::next_part`], the same in both bindings.
//!
//! ## The wire format (version 1)
//!
//! `portal-voice?action=speak` answers `application/x-ndjson`: one JSON
//! object per line, UTF-8, each line ending with `\n` (the last may not).
//! Every object may carry `"v": 1` (another version is refused); keys this
//! reader does not know are ignored. Three kinds of line:
//!
//! - **a part**, one per sentence, in order:
//!   `{"v":1,"index":0,"voice":"june@1","track":{…},"wav":"<base64>"}`.
//!   `index` counts the sentences of the text sent from 0, as
//!   [`crate::voice::next_sentence`] finds them; `track` is that sentence's
//!   speech track (version 1, its `text` the sentence and its caption
//!   indices within it; `voice` and `timing` optional); `wav` is the
//!   sentence's audio, a RIFF WAV of 16-bit PCM mono at 8 to 48 kHz, in
//!   standard base64 with padding;
//! - **the end**, once, last: `{"v":1,"end":true,"parts":2}`, with the
//!   number of parts sent. A body that stops without it was cut short;
//! - **an error**, instead of the rest: `{"v":1,"error":"<code>"}` (a
//!   stable code: lower-case letters, digits and `_`).
//!
//! [`part_line`], [`end_line`] and [`error_line`] write each line; the
//! fixtures `speech_tracks.json` and `speech_stream.ndjson` hold what the
//! server must produce and the core must accept.

use std::collections::{BTreeMap, VecDeque};
use std::fmt;

use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::error::{CoreError, Result};
use crate::lipsync::{Track, align_skew, track_from_value, track_json, track_problems};

/// The wire format's version.
pub const STREAM_VERSION: u32 = 1;
/// The longest sentence of audio in one part: a minute.
pub const MAX_PART_SECONDS: u32 = 60;
/// The longest line of the stream: a minute of 48 kHz audio in base64,
/// with room for its track.
pub const MAX_LINE_BYTES: usize = 9 * 1024 * 1024;
/// The sample rates a part may have, in Hz.
pub const SAMPLE_RATES: std::ops::RangeInclusive<u32> = 8_000..=48_000;

fn speech(code: &str) -> CoreError {
    CoreError::InvalidSpeech(code.to_owned())
}

// ── voices ──────────────────────────────────────────────────────────────

/// A voice's id: a name and a version, written `june@1`. The name is 1 to
/// 32 lower-case ASCII letters, digits and `-`, starting with a letter;
/// the version a whole number from 1, without leading zeros.
#[derive(Debug, Clone, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub struct VoiceId {
    /// Who speaks (`june`).
    pub name: String,
    /// Which build of that voice (`1`).
    pub version: u32,
}

impl VoiceId {
    /// Reads `name@version`.
    ///
    /// # Errors
    /// `InvalidSpeech("voice")` when it is not a voice id.
    pub fn parse(id: &str) -> Result<Self> {
        let (name, version) = id.split_once('@').ok_or_else(|| speech("voice"))?;
        let name_ok = (1..=32).contains(&name.len())
            && name.starts_with(|c: char| c.is_ascii_lowercase())
            && name
                .chars()
                .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-');
        let version_ok = !version.is_empty()
            && version.len() <= 9
            && !version.starts_with('0')
            && version.chars().all(|c| c.is_ascii_digit());
        if !name_ok || !version_ok {
            return Err(speech("voice"));
        }
        Ok(Self {
            name: name.to_owned(),
            version: version.parse().map_err(|_| speech("voice"))?,
        })
    }
}

impl fmt::Display for VoiceId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}@{}", self.name, self.version)
    }
}

/// Whether two sources speak the same voice: both name a voice id, and it
/// is the same name and version. Anything that is not an id matches
/// nothing, itself included.
#[must_use]
pub fn voices_match(a: &str, b: &str) -> bool {
    matches!((VoiceId::parse(a), VoiceId::parse(b)), (Ok(x), Ok(y)) if x == y)
}

/// How a voice is made: what its id stands for. Two builds that say they
/// are `june@1` must have the same recipe ([`VoiceRecipe::same_voice`]).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct VoiceRecipe {
    /// The voice's id (`june@1`).
    pub id: String,
    /// The reference clip's SHA-256, 64 lower-case hex digits.
    pub clip_sha256: String,
    /// The model that speaks it (`pocket-tts`).
    pub model: String,
    /// The model's version.
    pub model_version: String,
    /// The model's settings (temperature, speed…), by name.
    #[serde(default)]
    pub settings: BTreeMap<String, Value>,
    /// The seed.
    #[serde(default)]
    pub seed: u64,
    /// The listening result that approved it (who listened, when, how);
    /// empty while it is only a candidate.
    #[serde(default)]
    pub approval: String,
}

impl VoiceRecipe {
    /// Reads a recipe (JSON). Keys it does not know are ignored.
    ///
    /// # Errors
    /// `InvalidSpeech("recipe")` when it is not a recipe (a field missing
    /// or of the wrong kind).
    pub fn parse(json: &str) -> Result<Self> {
        serde_json::from_str(json).map_err(|_| speech("recipe"))
    }

    /// The recipe as JSON, which [`VoiceRecipe::parse`] reads back.
    #[must_use]
    pub fn to_json(&self) -> String {
        serde_json::to_string(self).unwrap_or_default()
    }

    /// The listening test approved it: it is a voice, not a candidate.
    #[must_use]
    pub fn approved(&self) -> bool {
        !self.approval.trim().is_empty()
    }

    /// Both make the same voice the same way: the same id, clip, model and
    /// version, settings and seed (the approval's wording aside).
    #[must_use]
    pub fn same_voice(&self, other: &Self) -> bool {
        voices_match(&self.id, &other.id)
            && self.clip_sha256 == other.clip_sha256
            && self.model == other.model
            && self.model_version == other.model_version
            && self.settings == other.settings
            && self.seed == other.seed
    }

    /// What is wrong with it, in words; empty when it is sound and
    /// approved.
    #[must_use]
    pub fn problems(&self) -> Vec<String> {
        let mut bad = Vec::new();
        if VoiceId::parse(&self.id).is_err() {
            bad.push("id is not a voice id".to_owned());
        }
        let hex = |c: char| c.is_ascii_digit() || ('a'..='f').contains(&c);
        if self.clip_sha256.len() != 64 || !self.clip_sha256.chars().all(hex) {
            bad.push("clip_sha256 is not a SHA-256".to_owned());
        }
        if self.model.trim().is_empty() {
            bad.push("no model".to_owned());
        }
        if self.model_version.trim().is_empty() {
            bad.push("no model version".to_owned());
        }
        if !self.approved() {
            bad.push("not approved".to_owned());
        }
        bad
    }
}

/// What stops a recorded pack's recipe (JSON; `None` when the pack has
/// none) from standing for `voice`, the voice the pack says recorded it:
/// no recipe, one that does not parse, [`VoiceRecipe::problems`] (not
/// approved among them), or a recipe for another voice. Empty when the
/// pack's voice may be reported ([`pack_voice`]).
#[must_use]
pub fn recipe_problems(recipe: Option<&str>, voice: &str) -> Vec<String> {
    let Some(json) = recipe else {
        return vec!["no recipe".to_owned()];
    };
    let Ok(r) = VoiceRecipe::parse(json) else {
        return vec!["not a recipe".to_owned()];
    };
    let mut bad = r.problems();
    if !voices_match(&r.id, voice) {
        bad.push("the recipe is for another voice".to_owned());
    }
    bad
}

/// The voice a recorded pack may report: `voice` when its recipe passes
/// ([`recipe_problems`] is empty), else none (empty). A pack whose voice is
/// not an approved recipe's never plays.
#[must_use]
pub fn pack_voice(voice: &str, recipe: Option<&str>) -> String {
    if recipe_problems(recipe, voice).is_empty() {
        voice.to_owned()
    } else {
        String::new()
    }
}

// ── WAV ─────────────────────────────────────────────────────────────────

/// Audio read from a WAV file: 16-bit little-endian mono PCM.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Wav {
    /// The samples, two bytes each, little-endian.
    pub pcm: Vec<u8>,
    /// Samples per second.
    pub sample_rate: u32,
}

fn u16_at(b: &[u8], i: usize) -> u16 {
    u16::from_le_bytes([b[i], b[i + 1]])
}

fn u32_at(b: &[u8], i: usize) -> u32 {
    u32::from_le_bytes([b[i], b[i + 1], b[i + 2], b[i + 3]])
}

/// Reads a WAV file of 16-bit PCM, mono, at 8 to 48 kHz (plain PCM, or
/// `WAVE_FORMAT_EXTENSIBLE` with the PCM sub-format), of at most
/// [`MAX_PART_SECONDS`]. Chunks other than `fmt ` and `data` are skipped;
/// the RIFF length is not trusted.
///
/// # Errors
/// `InvalidSpeech` with `wav` (not a RIFF WAVE file, a chunk cut short,
/// no `fmt ` or `data`, no samples, half a sample, or too long),
/// `encoding` (not 16-bit PCM mono) or `rate` (outside 8 to 48 kHz).
pub fn read_wav(bytes: &[u8]) -> Result<Wav> {
    if bytes.len() < 12 || &bytes[..4] != b"RIFF" || &bytes[8..12] != b"WAVE" {
        return Err(speech("wav"));
    }
    let mut at = 12;
    let mut fmt: Option<(u16, u16, u32, u16)> = None;
    while at + 8 <= bytes.len() {
        let id = &bytes[at..at + 4];
        let size = usize::try_from(u32_at(bytes, at + 4)).map_err(|_| speech("wav"))?;
        let body = at + 8;
        let end = body.checked_add(size).ok_or_else(|| speech("wav"))?;
        if end > bytes.len() {
            return Err(speech("wav"));
        }
        let chunk = &bytes[body..end];
        match id {
            b"fmt " => {
                if chunk.len() < 16 {
                    return Err(speech("wav"));
                }
                let mut tag = u16_at(chunk, 0);
                if tag == 0xFFFE {
                    // WAVE_FORMAT_EXTENSIBLE: the sub-format GUID starts with its tag.
                    if chunk.len() < 26 {
                        return Err(speech("wav"));
                    }
                    tag = u16_at(chunk, 24);
                }
                fmt = Some((tag, u16_at(chunk, 2), u32_at(chunk, 4), u16_at(chunk, 14)));
            }
            b"data" => {
                let (tag, channels, rate, bits) = fmt.ok_or_else(|| speech("wav"))?;
                if tag != 1 || channels != 1 || bits != 16 {
                    return Err(speech("encoding"));
                }
                if !SAMPLE_RATES.contains(&rate) {
                    return Err(speech("rate"));
                }
                let most = usize::try_from(u64::from(rate) * u64::from(MAX_PART_SECONDS) * 2)
                    .unwrap_or(usize::MAX);
                if chunk.is_empty() || !chunk.len().is_multiple_of(2) || chunk.len() > most {
                    return Err(speech("wav"));
                }
                return Ok(Wav {
                    pcm: chunk.to_vec(),
                    sample_rate: rate,
                });
            }
            _ => {}
        }
        // Chunks are padded to an even length.
        at = end + (size & 1);
    }
    Err(speech("wav"))
}

// ── base64 ──────────────────────────────────────────────────────────────

const B64: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

fn b64_value(c: u8) -> Option<u32> {
    match c {
        b'A'..=b'Z' => Some(u32::from(c - b'A')),
        b'a'..=b'z' => Some(u32::from(c - b'a') + 26),
        b'0'..=b'9' => Some(u32::from(c - b'0') + 52),
        b'+' => Some(62),
        b'/' => Some(63),
        _ => None,
    }
}

/// Standard base64, with padding.
#[must_use]
pub fn base64_encode(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let b = [
            chunk[0],
            chunk.get(1).copied().unwrap_or(0),
            chunk.get(2).copied().unwrap_or(0),
        ];
        let n = (usize::from(b[0]) << 16) | (usize::from(b[1]) << 8) | usize::from(b[2]);
        for k in 0..4 {
            if k <= chunk.len() {
                out.push(char::from(B64[(n >> (18 - 6 * k)) & 63]));
            } else {
                out.push('=');
            }
        }
    }
    out
}

/// Reads standard base64; the padding may be left out.
///
/// # Errors
/// `InvalidSpeech("base64")` for a character outside the alphabet,
/// padding anywhere but the end, or a length no encoding has.
pub fn base64_decode(text: &str) -> Result<Vec<u8>> {
    let input = text.as_bytes();
    let body = input
        .strip_suffix(b"==")
        .or_else(|| input.strip_suffix(b"="))
        .unwrap_or(input);
    if input.len() != body.len() && !input.len().is_multiple_of(4) {
        return Err(speech("base64"));
    }
    if body.len() % 4 == 1 {
        return Err(speech("base64"));
    }
    let mut out = Vec::with_capacity(body.len() / 4 * 3 + 2);
    for chunk in body.chunks(4) {
        let mut bits = 0_u32;
        for (place, &ch) in chunk.iter().enumerate() {
            bits |= b64_value(ch).ok_or_else(|| speech("base64"))? << (18 - 6 * place);
        }
        let [_, first, second, third] = bits.to_be_bytes();
        out.push(first);
        if chunk.len() > 2 {
            out.push(second);
        }
        if chunk.len() > 3 {
            out.push(third);
        }
    }
    Ok(out)
}

// ── speech parts ────────────────────────────────────────────────────────

/// One sentence of speech from an exact source: what the lips, the
/// captions and the player need, whatever made it.
#[derive(Debug, Clone, PartialEq)]
pub struct SpeechPart {
    /// Its sentence's place in what was sent to be spoken, from 0.
    pub index: u32,
    /// The voice that spoke it (`june@1`).
    pub voice: String,
    /// Its speech track (version 1): its `text` is the sentence.
    pub track: Track,
    /// Its audio: 16-bit little-endian mono PCM.
    pub pcm: Vec<u8>,
    /// The audio's samples per second.
    pub sample_rate: u32,
}

impl SpeechPart {
    /// A part from its track and a WAV file (a recorded line, or a device
    /// engine's sentence).
    ///
    /// # Errors
    /// `InvalidSpeech`: `voice` when `voice` is not a voice id or the track
    /// names another voice; as [`read_wav`] for the audio.
    pub fn from_wav(index: u32, voice: &str, track: Track, wav: &[u8]) -> Result<Self> {
        Self::check_voice(voice, &track)?;
        let Wav { pcm, sample_rate } = read_wav(wav)?;
        Ok(Self {
            index,
            voice: voice.to_owned(),
            track,
            pcm,
            sample_rate,
        })
    }

    fn check_voice(voice: &str, track: &Track) -> Result<()> {
        VoiceId::parse(voice)?;
        match &track.voice {
            Some(v) if !voices_match(v, voice) => Err(speech("voice")),
            _ => Ok(()),
        }
    }

    /// The samples, from -1 to 1.
    #[must_use]
    pub fn samples(&self) -> Vec<f32> {
        self.pcm
            .as_chunks::<2>()
            .0
            .iter()
            .map(|b| f32::from(i16::from_le_bytes(*b)) / 32_768.0)
            .collect()
    }

    /// How long the audio lasts, in ms.
    #[must_use]
    pub fn audio_ms(&self) -> f64 {
        #[allow(clippy::cast_precision_loss)] // a minute of samples at most
        let samples = (self.pcm.len() / 2) as f64;
        samples * 1000.0 / f64::from(self.sample_rate.max(1))
    }

    /// The decoder's padding in front of the speech, in seconds
    /// ([`align_skew`]): the part's track time 0 is heard this much after
    /// its first sample. A part scheduled to play at `t` is added to its
    /// line at `t + skew()`.
    #[must_use]
    pub fn skew(&self) -> f64 {
        align_skew(&self.samples(), self.sample_rate, &self.track)
    }

    /// The conformance checks, in words; empty when the part is what the
    /// server must send: the track passes [`track_problems`], and its
    /// length is within 20 ms of the audio's. A player may log them and
    /// still play the part.
    #[must_use]
    pub fn problems(&self) -> Vec<String> {
        let mut bad = track_problems(&self.track);
        if (self.audio_ms() - self.track.dur_ms).abs() > 20.0 {
            bad.push("track length differs from the audio".to_owned());
        }
        bad
    }
}

/// A part as a line of the wire format (without its line break).
#[must_use]
pub fn part_line(part: &SpeechPart) -> String {
    let wav = crate::voice::wav(&part.pcm, part.sample_rate);
    let track: Value = serde_json::from_str(&track_json(&part.track)).unwrap_or(Value::Null);
    serde_json::json!({
        "v": STREAM_VERSION,
        "index": part.index,
        "voice": part.voice,
        "track": track,
        "wav": base64_encode(&wav),
    })
    .to_string()
}

/// The end of a stream of `parts` parts, as a line of the wire format.
#[must_use]
pub fn end_line(parts: u32) -> String {
    serde_json::json!({ "v": STREAM_VERSION, "end": true, "parts": parts }).to_string()
}

/// A stream stopped by the server with `code`, as a line of the wire format.
#[must_use]
pub fn error_line(code: &str) -> String {
    serde_json::json!({ "v": STREAM_VERSION, "error": code }).to_string()
}

// ── the stream ──────────────────────────────────────────────────────────

#[derive(Debug, Clone)]
enum Failed {
    Speech(String),
    Server(String),
}

impl Failed {
    fn error(&self) -> CoreError {
        match self {
            Self::Speech(c) => CoreError::InvalidSpeech(c.clone()),
            Self::Server(c) => CoreError::Server(c.clone()),
        }
    }
}

/// A stable code from the server, or `speech_stream` for anything else.
fn server_code(code: &str) -> String {
    let ok = (1..=64).contains(&code.len())
        && code
            .chars()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '_');
    if ok {
        code.to_owned()
    } else {
        "speech_stream".to_owned()
    }
}

/// The speech parts of one text, in order, read as they come: fed bytes of
/// the server's answer ([`SpeechStream::push_bytes`]), its lines, or parts
/// made on the device, and pulled with [`SpeechStream::next_part`]. Every
/// part must be in the stream's voice (one voice per call) and come in
/// order from 0. The first problem stops the stream: the parts before it
/// still come out, then the error, every time it is asked again.
#[derive(Debug, Clone)]
pub struct SpeechStream {
    voice: String,
    buf: Vec<u8>,
    /// How much of `buf` is known to hold no line break, so a long line
    /// arriving in small chunks is scanned once.
    scanned: usize,
    ready: VecDeque<SpeechPart>,
    next: u32,
    wire: bool,
    end: bool,
    closed: bool,
    failed: Option<Failed>,
}

impl SpeechStream {
    /// A stream of parts in `voice` (the voice of the line's source: the
    /// call's voice, or the pack's for a recorded line).
    #[must_use]
    pub fn new(voice: &str) -> Self {
        Self {
            voice: voice.to_owned(),
            buf: Vec::new(),
            scanned: 0,
            ready: VecDeque::new(),
            next: 0,
            wire: false,
            end: false,
            closed: false,
            failed: None,
        }
    }

    /// The voice every part must be in.
    #[must_use]
    pub fn voice(&self) -> &str {
        &self.voice
    }

    fn open(&self) -> bool {
        self.failed.is_none() && !self.closed
    }

    fn fail(&mut self, failed: Failed) {
        if self.failed.is_none() {
            self.failed = Some(failed);
        }
        self.buf.clear();
        self.scanned = 0;
    }

    /// Bytes of the server's answer, as they arrive (any split, even inside
    /// a character): each finished line is read at once.
    pub fn push_bytes(&mut self, chunk: &[u8]) {
        if !self.open() {
            return;
        }
        self.wire = true;
        self.buf.extend_from_slice(chunk);
        // Only what arrived since the last look can hold the next break.
        while let Some(rel) = self.buf[self.scanned..].iter().position(|&b| b == b'\n') {
            let nl = self.scanned + rel;
            let line: Vec<u8> = self.buf.drain(..=nl).collect();
            self.scanned = 0;
            self.read_line(&line[..nl]);
            if self.failed.is_some() {
                return;
            }
        }
        self.scanned = self.buf.len();
        if self.buf.len() > MAX_LINE_BYTES {
            self.fail(Failed::Speech("part".into()));
        }
    }

    /// One whole line of the server's answer.
    pub fn push_line(&mut self, line: &str) {
        if !self.open() {
            return;
        }
        self.wire = true;
        if line.len() > MAX_LINE_BYTES {
            self.fail(Failed::Speech("part".into()));
            return;
        }
        self.read_line(line.as_bytes());
    }

    /// A part made on the device: its track and a WAV file (a recorded
    /// line, or a device engine's sentence).
    pub fn push_wav(&mut self, index: u32, voice: &str, track: Track, wav: &[u8]) {
        if !self.open() {
            return;
        }
        match SpeechPart::from_wav(index, voice, track, wav) {
            Ok(part) => self.accept(part),
            Err(e) => self.fail(Failed::Speech(speech_code(&e))),
        }
    }

    /// As [`SpeechStream::push_wav`], with the track as JSON (a recorded
    /// pack's index, or a binding). A track that is not one stops the
    /// stream (`part`).
    pub fn push_wav_json(&mut self, index: u32, voice: &str, track: &str, wav: &[u8]) {
        if !self.open() {
            return;
        }
        match crate::lipsync::parse_track(track) {
            Ok(t) => self.push_wav(index, voice, t, wav),
            Err(_) => self.fail(Failed::Speech("part".into())),
        }
    }

    /// A part made on the device, already decoded.
    pub fn push_part(&mut self, part: SpeechPart) {
        if !self.open() {
            return;
        }
        match SpeechPart::check_voice(&part.voice, &part.track) {
            Ok(()) => self.accept(part),
            Err(e) => self.fail(Failed::Speech(speech_code(&e))),
        }
    }

    /// No more input will come. What is left of a line without its line
    /// break is read as the last line. A stream fed from the server must
    /// have carried its end line; otherwise it was cut short.
    pub fn finish(&mut self) {
        if !self.open() {
            self.closed = true;
            return;
        }
        let rest = std::mem::take(&mut self.buf);
        self.scanned = 0;
        self.read_line(&rest);
        if self.failed.is_none() && self.wire && !self.end {
            self.fail(Failed::Speech("truncated".into()));
        }
        self.closed = true;
    }

    /// The next part, when one is ready; `None` while waiting for more
    /// input, and once the stream is over ([`SpeechStream::is_over`]).
    ///
    /// # Errors
    /// After the parts read before it: `InvalidSpeech` with `part` (a line
    /// that is not one: bad JSON, another version, a bad track, a part after
    /// the end, a line too long), `order` (a part out of order), `voice` (a
    /// part in another voice), `truncated` (the end line missing, or its
    /// count wrong), `base64`, or [`read_wav`]'s codes; `Server(code)` when
    /// the server stopped with an error line.
    pub fn next_part(&mut self) -> Result<Option<SpeechPart>> {
        if let Some(part) = self.ready.pop_front() {
            return Ok(Some(part));
        }
        match &self.failed {
            Some(f) => Err(f.error()),
            None => Ok(None),
        }
    }

    /// Every part has been taken and no more will come: the server's end
    /// line arrived, or the stream was finished without a problem.
    #[must_use]
    pub fn is_over(&self) -> bool {
        self.ready.is_empty() && self.failed.is_none() && (self.end || self.closed)
    }

    fn accept(&mut self, part: SpeechPart) {
        if self.end {
            self.fail(Failed::Speech("part".into()));
        } else if part.index != self.next {
            self.fail(Failed::Speech("order".into()));
        } else if !voices_match(&part.voice, &self.voice) {
            self.fail(Failed::Speech("voice".into()));
        } else {
            self.next += 1;
            self.ready.push_back(part);
        }
    }

    fn read_line(&mut self, raw: &[u8]) {
        let Ok(text) = std::str::from_utf8(raw) else {
            self.fail(Failed::Speech("part".into()));
            return;
        };
        let text = text.trim();
        if text.is_empty() {
            return;
        }
        match read_message(text) {
            Ok(Message::Part(part)) => self.accept(*part),
            Ok(Message::End(parts)) => {
                if self.end || parts != self.next {
                    self.fail(Failed::Speech("truncated".into()));
                } else {
                    self.end = true;
                }
            }
            Ok(Message::Error(code)) => self.fail(Failed::Server(code)),
            Err(e) => self.fail(Failed::Speech(speech_code(&e))),
        }
    }
}

fn speech_code(e: &CoreError) -> String {
    match e {
        CoreError::InvalidSpeech(c) => c.clone(),
        _ => "part".to_owned(),
    }
}

enum Message {
    Part(Box<SpeechPart>),
    End(u32),
    Error(String),
}

fn read_message(text: &str) -> Result<Message> {
    let v: Value = serde_json::from_str(text).map_err(|_| speech("part"))?;
    let o = v.as_object().ok_or_else(|| speech("part"))?;
    if let Some(ver) = o.get("v")
        && ver.as_u64() != Some(u64::from(STREAM_VERSION))
    {
        return Err(speech("part"));
    }
    if let Some(code) = o.get("error") {
        return Ok(Message::Error(server_code(code.as_str().unwrap_or(""))));
    }
    if o.get("end") == Some(&Value::Bool(true)) {
        let parts = o
            .get("parts")
            .and_then(Value::as_u64)
            .and_then(|n| u32::try_from(n).ok())
            .ok_or_else(|| speech("truncated"))?;
        return Ok(Message::End(parts));
    }
    let index = o
        .get("index")
        .and_then(Value::as_u64)
        .and_then(|n| u32::try_from(n).ok())
        .ok_or_else(|| speech("part"))?;
    let voice = o
        .get("voice")
        .and_then(Value::as_str)
        .ok_or_else(|| speech("part"))?;
    let track = track_from_value(o.get("track").ok_or_else(|| speech("part"))?)
        .map_err(|_| speech("part"))?;
    let wav = base64_decode(
        o.get("wav")
            .and_then(Value::as_str)
            .ok_or_else(|| speech("part"))?,
    )?;
    Ok(Message::Part(Box::new(SpeechPart::from_wav(
        index, voice, track, &wav,
    )?)))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lipsync::{Timing, parse_track};

    const TRACKS: &str = include_str!("fixtures/speech_tracks.json");
    const STREAM: &str = include_str!("fixtures/speech_stream.ndjson");
    const LINE: &str = include_str!("fixtures/speech_line.json");

    fn code(r: Result<impl fmt::Debug>) -> String {
        match r {
            Err(CoreError::InvalidSpeech(c)) => c,
            other => panic!("not InvalidSpeech: {other:?}"),
        }
    }

    fn tone(samples: usize) -> Vec<u8> {
        (0..samples)
            .flat_map(|i| ((i16::try_from(i % 40).unwrap() - 20) * 400).to_le_bytes())
            .collect()
    }

    fn part(index: u32, voice: &str) -> SpeechPart {
        SpeechPart {
            index,
            voice: voice.into(),
            track: parse_track(r#"{"v":1,"text":"Hi.","dur":100,"words":[[0,3,0,90]]}"#).unwrap(),
            pcm: tone(1_600),
            sample_rate: 16_000,
        }
    }

    // ── voices ──

    #[test]
    fn a_voice_id_is_a_name_and_a_version() {
        let id = VoiceId::parse("june@1").unwrap();
        assert_eq!((id.name.as_str(), id.version), ("june", 1));
        assert_eq!(id.to_string(), "june@1");
        assert_eq!(VoiceId::parse("mira-fr2@12").unwrap().version, 12);
        for bad in [
            "",
            "june",
            "june@",
            "@1",
            "June@1",
            "june@0",
            "june@01",
            "june@1.0",
            "june@-1",
            "1june@1",
            "ju ne@1",
            "june@1@2",
            "june@1234567890",
        ] {
            assert_eq!(code(VoiceId::parse(bad)), "voice", "{bad}");
        }
        assert!(VoiceId::parse(&format!("{}@1", "a".repeat(32))).is_ok());
        assert!(VoiceId::parse(&format!("{}@1", "a".repeat(33))).is_err());
    }

    #[test]
    fn voices_match_by_name_and_version_only() {
        assert!(voices_match("june@1", "june@1"));
        assert!(!voices_match("june@1", "june@2"));
        assert!(!voices_match("june@1", "mira@1"));
        assert!(!voices_match("", ""), "no voice is not a voice");
        assert!(!voices_match("June@1", "June@1"));
    }

    fn recipe() -> VoiceRecipe {
        VoiceRecipe::parse(
            r#"{"id":"june@1","clip_sha256":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
                "model":"pocket-tts","model_version":"1.0.0","settings":{"temperature":0.7},"seed":42,
                "approval":"blind listening test, 2026-11, EN and FR","extra":"ignored"}"#,
        )
        .unwrap()
    }

    #[test]
    fn a_recipe_defines_a_voice() {
        let r = recipe();
        assert_eq!(r.problems(), Vec::<String>::new());
        assert!(r.approved());
        assert_eq!(VoiceRecipe::parse(&r.to_json()).unwrap(), r);
        let reworded = VoiceRecipe {
            approval: "approved".into(),
            ..r.clone()
        };
        assert!(r.same_voice(&reworded));
        let reseeded = VoiceRecipe {
            seed: 7,
            ..r.clone()
        };
        assert!(!r.same_voice(&reseeded), "same id, made another way");
        let candidate = VoiceRecipe {
            approval: " ".into(),
            clip_sha256: "ABC".into(),
            model: String::new(),
            id: "june".into(),
            model_version: String::new(),
            ..r
        };
        assert_eq!(
            candidate.problems(),
            [
                "id is not a voice id",
                "clip_sha256 is not a SHA-256",
                "no model",
                "no model version",
                "not approved"
            ]
        );
        assert_eq!(code(VoiceRecipe::parse(r#"{"id":"june@1"}"#)), "recipe");
        assert_eq!(code(VoiceRecipe::parse("[]")), "recipe");
    }

    // ── WAV ──

    #[test]
    fn a_wav_of_16_bit_mono_pcm_is_read() {
        let pcm = tone(800);
        let w = read_wav(&crate::voice::wav(&pcm, 24_000)).unwrap();
        assert_eq!((w.pcm, w.sample_rate), (pcm.clone(), 24_000));
        // Other chunks (odd-sized, padded) are skipped; the RIFF length is not trusted.
        let mut odd = b"RIFF\0\0\0\0WAVEjunk\x03\0\0\0abc\0".to_vec();
        odd.extend_from_slice(&crate::voice::wav(&pcm, 16_000)[12..]);
        assert_eq!(read_wav(&odd).unwrap().pcm, pcm);
        // WAVE_FORMAT_EXTENSIBLE with the PCM sub-format.
        let mut ext = b"RIFF\0\0\0\0WAVEfmt \x28\0\0\0".to_vec();
        ext.extend_from_slice(&0xFFFE_u16.to_le_bytes());
        ext.extend_from_slice(&1_u16.to_le_bytes());
        ext.extend_from_slice(&16_000_u32.to_le_bytes());
        ext.extend_from_slice(&32_000_u32.to_le_bytes());
        ext.extend_from_slice(&2_u16.to_le_bytes());
        ext.extend_from_slice(&16_u16.to_le_bytes());
        ext.extend_from_slice(&22_u16.to_le_bytes());
        ext.extend_from_slice(&16_u16.to_le_bytes());
        ext.extend_from_slice(&4_u32.to_le_bytes());
        ext.extend_from_slice(&1_u16.to_le_bytes());
        ext.extend_from_slice(&[0; 14]);
        ext.extend_from_slice(b"data\x04\0\0\0\x01\0\x02\0");
        assert_eq!(read_wav(&ext).unwrap().pcm, [1, 0, 2, 0]);
    }

    fn wav_with(tag: u16, channels: u16, rate: u32, bits: u16, data: &[u8]) -> Vec<u8> {
        let mut w = crate::voice::wav(data, rate);
        w[20..22].copy_from_slice(&tag.to_le_bytes());
        w[22..24].copy_from_slice(&channels.to_le_bytes());
        w[34..36].copy_from_slice(&bits.to_le_bytes());
        w
    }

    #[test]
    fn any_other_audio_is_refused_by_kind() {
        let pcm = tone(10);
        assert_eq!(code(read_wav(b"")), "wav");
        assert_eq!(code(read_wav(b"RIFF\0\0\0\0WAVX")), "wav");
        assert_eq!(code(read_wav(b"OggS\0\0\0\0WAVE")), "wav");
        let w = crate::voice::wav(&pcm, 16_000);
        assert_eq!(
            code(read_wav(&w[..w.len() - 1])),
            "wav",
            "a chunk cut short"
        );
        assert_eq!(code(read_wav(&w[..36])), "wav", "no data");
        assert_eq!(
            code(read_wav(&crate::voice::wav(&[], 16_000))),
            "wav",
            "no samples"
        );
        assert_eq!(
            code(read_wav(&crate::voice::wav(&[1, 2, 3], 16_000))),
            "wav"
        );
        let mut data_first = b"RIFF\0\0\0\0WAVE".to_vec();
        data_first.extend_from_slice(b"data\x02\0\0\0\x01\0");
        assert_eq!(code(read_wav(&data_first)), "wav", "data before fmt");
        assert_eq!(
            code(read_wav(&wav_with(1, 2, 16_000, 16, &pcm))),
            "encoding"
        );
        assert_eq!(code(read_wav(&wav_with(1, 1, 16_000, 8, &pcm))), "encoding");
        assert_eq!(
            code(read_wav(&wav_with(3, 1, 16_000, 32, &pcm))),
            "encoding"
        );
        assert_eq!(code(read_wav(&crate::voice::wav(&pcm, 7_999))), "rate");
        assert_eq!(code(read_wav(&crate::voice::wav(&pcm, 96_000))), "rate");
        let long = vec![0; 8_000 * 2 * 61];
        assert_eq!(
            code(read_wav(&crate::voice::wav(&long, 8_000))),
            "wav",
            "over a minute"
        );
    }

    // ── base64 ──

    #[test]
    fn base64_round_trips_and_refuses_what_is_not() {
        for n in 0..10 {
            let bytes: Vec<u8> = (0..n)
                .map(|i| u8::try_from(i * 37 % 256).unwrap())
                .collect();
            let text = base64_encode(&bytes);
            assert_eq!(base64_decode(&text).unwrap(), bytes);
            assert_eq!(base64_decode(text.trim_end_matches('=')).unwrap(), bytes);
        }
        assert_eq!(base64_encode(b"Mira"), "TWlyYQ==");
        assert_eq!(base64_decode("TWlyYQ==").unwrap(), b"Mira");
        for bad in ["TWl=yYQ", "TW!y", "T", "TWlyY", "TWlyYQ=", "====", "TQ=\n="] {
            assert_eq!(code(base64_decode(bad)), "base64", "{bad}");
        }
    }

    // ── parts and the stream ──

    #[test]
    fn a_part_knows_its_length_skew_and_problems() {
        let p = part(0, "june@1");
        assert!((p.audio_ms() - 100.0).abs() < 1e-9);
        assert_eq!(p.problems(), Vec::<String>::new());
        assert!(p.skew().abs() <= 0.08);
        assert!((p.samples()[0] + 20.0 * 400.0 / 32_768.0).abs() < 1e-6);
        let long = SpeechPart {
            pcm: tone(3_200),
            ..p.clone()
        };
        assert_eq!(long.problems(), ["track length differs from the audio"]);
        let w = crate::voice::wav(&p.pcm, 16_000);
        let named = parse_track(r#"{"dur":100,"voice":"june@2"}"#).unwrap();
        assert_eq!(code(SpeechPart::from_wav(0, "june@1", named, &w)), "voice");
        assert_eq!(
            code(SpeechPart::from_wav(0, "june", p.track.clone(), &w)),
            "voice"
        );
        assert_eq!(
            SpeechPart::from_wav(0, "june@1", p.track.clone(), &w).unwrap(),
            p
        );
    }

    #[test]
    fn a_stream_yields_its_parts_in_order_however_the_bytes_are_split() {
        let body = format!(
            "{}\n{}\n\n{}",
            part_line(&part(0, "june@1")),
            part_line(&part(1, "june@1")),
            end_line(2)
        );
        for size in [1, 7, 1_000, body.len()] {
            let mut s = SpeechStream::new("june@1");
            let mut got = Vec::new();
            for chunk in body.as_bytes().chunks(size) {
                s.push_bytes(chunk);
                while let Some(p) = s.next_part().unwrap() {
                    got.push(p);
                }
            }
            assert!(!s.is_over(), "the end line has no line break yet");
            s.finish();
            assert!(s.is_over());
            assert_eq!(s.next_part().unwrap(), None);
            assert_eq!(got, [part(0, "june@1"), part(1, "june@1")], "{size}");
        }
    }

    #[test]
    fn a_stream_fed_on_the_device_ends_when_closed() {
        let mut s = SpeechStream::new("june@1");
        let p = part(0, "june@1");
        s.push_wav(
            0,
            "june@1",
            p.track.clone(),
            &crate::voice::wav(&p.pcm, 16_000),
        );
        let one = part(1, "june@1");
        s.push_wav_json(
            1,
            "june@1",
            &track_json(&one.track),
            &crate::voice::wav(&one.pcm, 16_000),
        );
        assert!(!s.is_over());
        s.finish();
        assert_eq!(s.next_part().unwrap(), Some(p));
        assert_eq!(s.next_part().unwrap().map(|p| p.index), Some(1));
        assert!(s.is_over());
        s.push_part(part(2, "june@1"));
        assert_eq!(s.next_part().unwrap(), None, "nothing after close");
        let mut bad = SpeechStream::new("june@1");
        bad.push_wav_json(0, "june@1", "{}", &crate::voice::wav(&one.pcm, 16_000));
        assert_eq!(code(bad.next_part()), "part");
        let mut direct = SpeechStream::new("june@1");
        direct.push_part(part(0, "june@2"));
        assert_eq!(code(direct.next_part()), "voice");
    }

    fn fails_with(lines: &[String]) -> (usize, String) {
        let mut s = SpeechStream::new("june@1");
        for l in lines {
            s.push_line(l);
        }
        s.finish();
        let mut parts = 0;
        loop {
            match s.next_part() {
                Ok(Some(_)) => parts += 1,
                Ok(None) => panic!("no error: {lines:?}"),
                Err(CoreError::InvalidSpeech(c)) => {
                    assert!(!s.is_over());
                    // The error stays.
                    assert!(matches!(s.next_part(), Err(CoreError::InvalidSpeech(d)) if d == c));
                    return (parts, c);
                }
                Err(CoreError::Server(c)) => return (parts, format!("server:{c}")),
                Err(e) => panic!("{e:?}"),
            }
        }
    }

    #[test]
    fn a_stream_stops_at_its_first_problem_after_the_parts_before_it() {
        let p0 = part_line(&part(0, "june@1"));
        let p1 = part_line(&part(1, "june@1"));
        let end = end_line(2);
        let mut fast = part(1, "june@1");
        fast.sample_rate = 96_000;
        let cases: Vec<(Vec<String>, (usize, &str))> = vec![
            (vec![p0.clone(), p1.clone()], (2, "truncated")),
            (vec![p0.clone(), end_line(3)], (1, "truncated")),
            (vec![p0.clone(), end_line(1), end_line(1)], (1, "truncated")),
            (vec![p1.clone(), p0.clone()], (0, "order")),
            (vec![p0.clone(), p0.clone()], (1, "order")),
            (vec![part_line(&part(0, "june@2"))], (0, "voice")),
            (vec![p0.clone(), "{not json".into()], (1, "part")),
            (
                vec![p0.clone(), r#"{"v":2,"end":true,"parts":1}"#.into()],
                (1, "part"),
            ),
            (
                vec![
                    p0.clone(),
                    r#"{"v":1,"index":1,"voice":"june@1","wav":"AA=="}"#.into(),
                ],
                (1, "part"),
            ),
            (
                vec![r#"{"v":1,"index":0,"voice":"june@1","track":{"dur":5},"wav":"!!"}"#.into()],
                (0, "base64"),
            ),
            (
                vec![format!(
                    r#"{{"index":0,"voice":"june@1","track":{{"dur":5}},"wav":"{}"}}"#,
                    base64_encode(&wav_with(1, 2, 16_000, 16, &tone(4)))
                )],
                (0, "encoding"),
            ),
            (vec![p0.clone(), part_line(&fast)], (1, "rate")),
            (vec![p0.clone(), end_line(1), p1.clone()], (1, "part")),
            (
                vec![p0.clone(), error_line("voice_timeout"), p1.clone(), end],
                (1, "server:voice_timeout"),
            ),
            (vec![error_line("Bad Code!")], (0, "server:speech_stream")),
            (vec![r#"{"error":5}"#.into()], (0, "server:speech_stream")),
        ];
        for (lines, (parts, want)) in cases {
            assert_eq!(fails_with(&lines), (parts, want.to_owned()), "{lines:?}");
        }
    }

    #[test]
    fn a_line_without_its_end_is_refused_once_too_long() {
        let mut s = SpeechStream::new("june@1");
        s.push_bytes(&vec![b' '; MAX_LINE_BYTES + 1]);
        assert_eq!(code(s.next_part()), "part");
        let mut s = SpeechStream::new("june@1");
        s.push_line(&" ".repeat(MAX_LINE_BYTES + 1));
        assert_eq!(code(s.next_part()), "part");
        let mut s = SpeechStream::new("june@1");
        s.push_bytes(&[0xFF, b'\n']);
        assert_eq!(code(s.next_part()), "part", "not UTF-8");
    }

    // ── conformance fixtures: what the server must send ──

    #[derive(Deserialize)]
    struct Fixture {
        tracks: Vec<Value>,
        unknown_keys: Value,
        stream: StreamFixture,
        refused: Vec<Refused>,
    }

    #[derive(Deserialize)]
    struct StreamFixture {
        voice: String,
        parts: Vec<PartFixture>,
    }

    #[derive(Deserialize)]
    struct PartFixture {
        index: u32,
        text: String,
        sample_rate: u32,
        samples: usize,
        timing: Option<String>,
    }

    #[derive(Deserialize)]
    struct Refused {
        line: String,
        code: String,
    }

    #[test]
    fn every_fixture_track_passes_the_checks_and_round_trips() {
        let fx: Fixture = serde_json::from_str(TRACKS).unwrap();
        assert!(fx.tracks.len() >= 3);
        for v in &fx.tracks {
            let t = parse_track(&v.to_string()).unwrap();
            assert!(
                track_problems(&t).is_empty(),
                "{}: {:?}",
                t.text,
                track_problems(&t)
            );
            assert_eq!(parse_track(&track_json(&t)).unwrap(), t, "{}", t.text);
            assert!(
                t.voice
                    .as_deref()
                    .is_some_and(|v| VoiceId::parse(v).is_ok())
            );
        }
        let known = parse_track(&fx.tracks[0].to_string()).unwrap();
        assert_eq!(known.timing, Some(Timing::Model));
    }

    #[test]
    fn a_version_1_track_with_unknown_keys_parses_unchanged() {
        let fx: Fixture = serde_json::from_str(TRACKS).unwrap();
        let with = parse_track(&fx.unknown_keys.to_string()).unwrap();
        let mut plain = fx.unknown_keys.as_object().unwrap().clone();
        plain.retain(|k, _| {
            matches!(
                k.as_str(),
                "v" | "text" | "dur" | "words" | "phones" | "env" | "accents" | "onset" | "est"
            )
        });
        let without = parse_track(&Value::Object(plain).to_string()).unwrap();
        // The keys this reader knows beyond v1's first set: `voice`, and a
        // `timing` it does not know, which reads as none.
        assert_eq!(with.voice.as_deref(), Some("june@1"));
        assert_eq!(with.timing, None);
        assert_eq!(
            Track {
                voice: None,
                ..with.clone()
            },
            without
        );
        assert_eq!(track_problems(&with), Vec::<String>::new());
    }

    #[test]
    fn the_fixture_stream_decodes_into_its_parts() {
        let fx: Fixture = serde_json::from_str(TRACKS).unwrap();
        let mut s = SpeechStream::new(&fx.stream.voice);
        s.push_bytes(STREAM.as_bytes());
        s.finish();
        let mut parts = Vec::new();
        while let Some(p) = s.next_part().unwrap() {
            parts.push(p);
        }
        assert!(s.is_over());
        assert_eq!(parts.len(), fx.stream.parts.len());
        // Parts written again with `part_line` read back the same.
        let mut again = SpeechStream::new(&fx.stream.voice);
        for p in &parts {
            again.push_line(&part_line(p));
            assert_eq!(again.next_part().unwrap().as_ref(), Some(p));
        }
        for (p, want) in parts.iter().zip(&fx.stream.parts) {
            assert_eq!(p.index, want.index);
            assert_eq!(p.track.text, want.text);
            assert_eq!(p.sample_rate, want.sample_rate);
            assert_eq!(p.pcm.len(), want.samples * 2);
            assert_eq!(p.track.timing.map(Timing::as_str), want.timing.as_deref());
            assert!(voices_match(&p.voice, &fx.stream.voice));
            assert_eq!(p.problems(), Vec::<String>::new(), "{}", p.track.text);
        }
    }

    #[test]
    fn a_long_line_in_small_chunks_is_read_once_it_ends() {
        let fx: Fixture = serde_json::from_str(TRACKS).unwrap();
        let mut s = SpeechStream::new(&fx.stream.voice);
        let mut parts = 0;
        for chunk in STREAM.as_bytes().chunks(7) {
            s.push_bytes(chunk);
            assert!(s.scanned <= s.buf.len());
            while s.next_part().unwrap().is_some() {
                parts += 1;
            }
        }
        s.finish();
        assert_eq!(parts, 2);
        assert!(s.is_over());
    }

    fn recipe_json(id: &str, approval: &str) -> String {
        VoiceRecipe {
            id: id.into(),
            clip_sha256: "a".repeat(64),
            model: "pocket-tts".into(),
            model_version: "1.0".into(),
            settings: BTreeMap::new(),
            seed: 7,
            approval: approval.into(),
        }
        .to_json()
    }

    #[test]
    fn a_pack_reports_its_voice_only_with_an_approved_recipe_for_it() {
        let ok = recipe_json("june@1", "blind test, 2026-11-20");
        assert_eq!(recipe_problems(Some(&ok), "june@1"), Vec::<String>::new());
        assert_eq!(pack_voice("june@1", Some(&ok)), "june@1");
        assert_eq!(recipe_problems(None, "june@1"), ["no recipe"]);
        assert_eq!(pack_voice("june@1", None), "");
        assert_eq!(recipe_problems(Some("{}"), "june@1"), ["not a recipe"]);
        assert_eq!(
            recipe_problems(Some(&recipe_json("june@1", " ")), "june@1"),
            ["not approved"]
        );
        assert_eq!(
            recipe_problems(Some(&ok), "june@2"),
            ["the recipe is for another voice"]
        );
        assert_eq!(pack_voice("june@2", Some(&ok)), "");
    }

    #[derive(Deserialize)]
    struct LineFixture {
        caption: String,
        sentence_starts: Vec<u32>,
        words: Vec<Vec<[u32; 2]>>,
        reveals: Vec<u32>,
    }

    #[test]
    fn a_line_of_two_sentences_places_each_part_on_its_own_sentence() {
        use crate::lipsync::{LipsyncLine, place_part, sentence_starts};
        let fx: LineFixture = serde_json::from_str(LINE).unwrap();
        let mut s = SpeechStream::new("june@1");
        s.push_bytes(STREAM.as_bytes());
        s.finish();
        let mut parts = Vec::new();
        while let Some(p) = s.next_part().unwrap() {
            parts.push(p);
        }
        assert_eq!(parts.len(), 2);
        assert_eq!(sentence_starts(&fx.caption), fx.sentence_starts);
        for (p, want) in parts.iter().zip(&fx.words) {
            let placed = place_part(&fx.caption, &p.track, p.index);
            let got: Vec<[u32; 2]> = placed.words.iter().map(|w| [w.c0, w.c1]).collect();
            assert_eq!(&got, want, "part {}", p.index);
        }
        // Heard through, each word is revealed in turn, on its own sentence.
        let mut line = LipsyncLine::exact(&fx.caption, "en");
        let mut at = 0.0;
        for p in &parts {
            line.add_part(&p.track, at + p.skew(), p.index);
            at += p.audio_ms() / 1000.0;
        }
        line.set_complete();
        let mut reveals: Vec<u32> = Vec::new();
        let mut heard = 0.0;
        let mut ended = false;
        while heard < at + 1.0 && !ended {
            let f = line.frame_heard(heard);
            if f.chars > 0 && reveals.last() != Some(&f.chars) {
                reveals.push(f.chars);
            }
            ended = f.ended;
            heard += 1.0 / 120.0;
        }
        assert!(ended);
        assert_eq!(reveals, fx.reveals);
    }

    #[test]
    fn the_fixture_refusals_are_refused_with_their_code() {
        let fx: Fixture = serde_json::from_str(TRACKS).unwrap();
        assert!(!fx.refused.is_empty());
        for r in &fx.refused {
            let mut s = SpeechStream::new(&fx.stream.voice);
            s.push_line(&r.line);
            assert_eq!(code(s.next_part()), r.code, "{}", r.line);
        }
    }
}
