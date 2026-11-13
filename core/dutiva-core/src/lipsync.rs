//! Mira's lips (Wellness): what her mouth does and how far the caption has
//! got at any instant of a spoken line, ported from the prototype's
//! `voice-engine.js` 1.0.0 so the rules are tested once and shared by
//! every app and device. Pure: no audio, no clock, no threads; every time
//! is passed in.
//!
//! The pieces, in the order a line uses them:
//! - a **speech track** ([`Track`], [`parse_track`]): the words, sounds,
//!   loudness and emphases of one line on one time line. A voice with no
//!   timing data (the device's own) gets one guessed from the spelling
//!   ([`estimate_track`]);
//! - **mouth curves** ([`build_curves`]): one curve per channel of the
//!   figure's [`MouthRig`], sampled every [`GRID`] seconds, built once per
//!   line before it plays. Vowels open further when stressed and when the
//!   voice is louder than is usual for the line; pauses return to rest
//!   and release early; a closure (`p b m`) shuts the lips exactly; every
//!   channel has a top speed;
//! - **captions** ([`reveal_index`], [`spoken_form`], [`to_caption`],
//!   [`fit_caption`]): a word is revealed through its end and any marks
//!   stuck to it; the voice is given the caption with [`say_as`] applied,
//!   and positions in what it says map back to the caption. Caption
//!   indices are UTF-16 code units, as in Dart;
//! - **the line** ([`Line`]): the engine's frame rule. "Now" is the time
//!   the sound reaches the listener on the line's own clock, never a
//!   timer, so a stalled frame cannot push lips and voice apart;
//! - **the device clock** ([`DeviceClock`]): a device voice reports only
//!   that it started, where it is (word boundaries, when the platform
//!   sends them) and that it ended. The line runs on the estimate, scaled
//!   by the pace `k` this voice really has; `k` is learned from lines
//!   that run their course and carried to the next by the app, in memory
//!   only;
//! - [`LipsyncLine`]: one sentence spoken by the device voice, or shown
//!   silently (captions only), with a flat [`LipsyncFrame`] per drawn
//!   frame. This is what the bindings expose.
//!
//! Where this differs from the prototype, deliberately:
//! - [`estimate_track`] treats any letter (accented included) as a
//!   letter, so French words are words: Latin letters with a diacritic
//!   sound as their base letter (`ç` as `s`), an accented `é` is never a
//!   silent final `e`, combining marks belong to their letter, and other
//!   scripts keep the word whole without setting a mouth shape;
//! - French typography: a space before `? ! : ; »` or after `«` does not
//!   break a word's reveal, and a sentence may close with `»` (after a
//!   space) or `’`;
//! - [`say_as`] is per language (English and French);
//! - a device line's pace is measured to the voice's own end signal, not
//!   to the next frame after it;
//! - a [`LipsyncLine`] on the device voice starts (its first frame with
//!   `started`) when its clock does: when the voice is heard, or when it
//!   is passed over after 1.4 s; until then it is loading;
//! - a [`LipsyncLine`] never ends on the prototype's "nothing is being
//!   spoken" check (`speechSynthesis.speaking`): the bindings carry no
//!   such signal, and the platform voice's own end callback and the hard
//!   limit end the line instead. [`DeviceClock::time`] keeps the check
//!   for a caller that passes `quiet`;
//! - tracks are validated ([`parse_track`]); the prototype validates
//!   nothing.
//!
//! JS accidents not copied: a phone symbol that names an
//! `Object.prototype` property, unknown rig channel kinds, an empty
//! written form in a say-as pair (an endless loop), overlapping say-as
//! matches, and JS `\s` versus Rust's `is_whitespace` ([`line_key`]).
#![allow(clippy::similar_names, clippy::many_single_char_names)] // a line-by-line port keeps voice-engine.js's names (t0/t1, k0/k1, a/b) so it reads against the original

use std::cmp::Ordering;
use std::collections::BTreeMap;
use std::fmt;

use serde::Deserialize;
use serde::de::{Deserializer, MapAccess, Visitor};
use serde_json::Value;

use crate::error::{CoreError, Result};

/// Seconds between curve samples: sample `k` is time `k * GRID`.
pub const GRID: f64 = 0.01;
/// The 15 visemes (the Oculus / Meta set), in this order.
pub const VISEMES: [&str; 15] = [
    "sil", "PP", "FF", "TH", "DD", "kk", "CH", "SS", "nn", "RR", "aa", "E", "I", "O", "U",
];
/// The longest track accepted, in milliseconds (ten minutes): a curve
/// holds a sample per 10 ms, so an unbounded length from a server would
/// be a memory hazard.
pub const MAX_TRACK_MS: f64 = 600_000.0;

const V_PP: usize = 1;
const V_FF: usize = 2;
const V_TH: usize = 3;
const V_DD: usize = 4;
const V_KK: usize = 5;
const V_CH: usize = 6;
const V_SS: usize = 7;
const V_NN: usize = 8;
const V_RR: usize = 9;
const V_AA: usize = 10;
const V_E: usize = 11;
const V_I: usize = 12;
const V_O: usize = 13;
const V_U: usize = 14;

// ── small numeric helpers (JS semantics) ───────────────────────────────

/// JS `Math.round`: halves toward +infinity. Not `(x + 0.5).floor()`,
/// which is wrong for 0.49999999999999994.
fn js_round(x: f64) -> f64 {
    let f = x.floor();
    if x - f >= 0.5 { f + 1.0 } else { f }
}

/// `v < a ? a : v > b ? b : v`, which never panics (unlike `f64::clamp`).
fn clamp(v: f64, a: f64, b: f64) -> f64 {
    if v < a {
        a
    } else if v > b {
        b
    } else {
        v
    }
}

/// Smoothstep on `[0, 1]`, evaluated as the JS does.
fn ease(x: f64) -> f64 {
    let x = clamp(x, 0.0, 1.0);
    x * x * (3.0 - 2.0 * x)
}

#[allow(clippy::cast_precision_loss)] // counts and indices here stay far below 2^52
fn f64_of(n: usize) -> f64 {
    n as f64
}

/// A non-negative whole number (already floored, ceiled or clamped) as an
/// index.
#[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)] // callers clamp to 0..len first
fn idx(x: f64) -> usize {
    x as usize
}

#[allow(clippy::cast_possible_truncation)] // the curves are stored as f32, as the JS's Float32Array
fn f32_of(x: f64) -> f32 {
    x as f32
}

#[allow(clippy::cast_possible_truncation)] // captions are far shorter than 4 GiB of UTF-16
fn u32_of(n: usize) -> u32 {
    n as u32
}

#[allow(clippy::cast_possible_wrap)] // lengths here stay far below 2^63
fn i64_of(n: usize) -> i64 {
    n as i64
}

/// JS `\s` over UTF-16 units: TAB, LF, VT, FF, CR, U+FEFF, U+2028,
/// U+2029 and every `Zs` character. Not Rust's `is_whitespace`, which
/// lacks U+FEFF and includes U+0085.
fn js_space(c: u16) -> bool {
    matches!(
        c,
        0x09..=0x0D
            | 0x20
            | 0xA0
            | 0x1680
            | 0x2000..=0x200A
            | 0x2028
            | 0x2029
            | 0x202F
            | 0x205F
            | 0x3000
            | 0xFEFF
    )
}

fn utf16(s: &str) -> Vec<u16> {
    s.encode_utf16().collect()
}

// ── 1. the speech track ────────────────────────────────────────────────

/// A speech track, version 1: one line, or one stretch of a line, on one
/// time line. Times are milliseconds from the start of the audio; caption
/// indices are UTF-16 code units.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Track {
    /// The caption exactly as written.
    pub text: String,
    /// Length of the audio, in ms.
    pub dur_ms: f64,
    /// Which caption characters are spoken when.
    pub words: Vec<Word>,
    /// The sounds, in order.
    pub phones: Vec<Phone>,
    /// Loudness every `hop_ms`, when the voice supplied it.
    pub env: Option<Envelope>,
    /// Where the voice stresses a word.
    pub accents: Vec<Accent>,
    /// Where the waveform first reaches a quarter of its peak, in ms.
    pub onset_ms: Option<f64>,
    /// Guessed from the spelling ([`estimate_track`]), not given by a voice.
    pub estimated: bool,
    /// The voice that spoke it (`june@1`), when the track names one: an
    /// optional key, ignored by older readers.
    pub voice: Option<String>,
    /// How its phones were timed, when the track says: an optional key,
    /// ignored by older readers. An unknown kind reads as none.
    pub timing: Option<Timing>,
}

/// How an exact track's phones were timed (the track's optional `timing`
/// key, beside `est`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Timing {
    /// The voice model's own durations (`"model"`).
    Model,
    /// A forced aligner listening to the audio (`"listened"`).
    Listened,
}

impl Timing {
    /// Its name in a track.
    #[must_use]
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Model => "model",
            Self::Listened => "listened",
        }
    }

    /// The kind a track names; `None` for one this reader does not know.
    #[must_use]
    pub fn from_name(name: &str) -> Option<Self> {
        match name {
            "model" => Some(Self::Model),
            "listened" => Some(Self::Listened),
            _ => None,
        }
    }
}

/// Caption characters `c0` (inclusive) to `c1` (exclusive), spoken from
/// `t0_ms` to `t1_ms`. Several spoken words may share one range.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Word {
    /// First caption unit.
    pub c0: u32,
    /// One past the last caption unit.
    pub c1: u32,
    /// When it starts, in ms.
    pub t0_ms: f64,
    /// When it ends, in ms.
    pub t1_ms: f64,
}

/// One sound.
#[derive(Debug, Clone, PartialEq)]
pub struct Phone {
    /// Its IPA symbol (a diphthong or affricate is two code points).
    pub sym: String,
    /// When it starts, in ms.
    pub t0_ms: f64,
    /// When it ends, in ms.
    pub t1_ms: f64,
    /// 2 primary, 1 secondary, 0 none (any other value in a track is 0).
    pub stress: u8,
}

/// The voice's loudness, one level per hop.
#[derive(Debug, Clone, PartialEq)]
pub struct Envelope {
    /// Milliseconds per level (a track's missing or 0 hop is 10).
    pub hop_ms: f64,
    /// Levels 0 to 15: `-60 + 3.6 * level` dB below full scale.
    pub levels: Vec<u8>,
}

/// An emphasis.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Accent {
    /// When, in ms.
    pub t_ms: f64,
    /// How strong, 0 to 9 (a track's missing strength is 5).
    pub strength: f64,
}

fn bad() -> CoreError {
    CoreError::InvalidMessage
}

fn finite(v: &Value) -> Result<f64> {
    v.as_f64().filter(|x| x.is_finite()).ok_or_else(bad)
}

fn caption_index(v: &Value) -> Result<u32> {
    let x = finite(v)?;
    if x.fract() != 0.0 || !(0.0..=f64::from(u32::MAX)).contains(&x) {
        return Err(bad());
    }
    #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)] // checked just above
    Ok(x as u32)
}

/// Reads a speech track (JSON). Missing optional parts take the
/// prototype's defaults: no words, phones or accents; a phone's missing
/// or `null` stress is 0 and any stress other than 0, 1 or 2 is 0; an
/// accent's missing or `null` strength is 5; an envelope's missing or 0
/// hop is 10. Times out of order are not refused here: see
/// [`track_problems`]. Keys this reader does not know are ignored, so a
/// version 1 track may grow optional keys; the two it knows beyond the
/// prototype's are `voice` (the voice that spoke it) and `timing`
/// (`"model"` or `"listened"`; another kind reads as none).
///
/// # Errors
///
/// `InvalidMessage` when it is not a track: not an object, a version other
/// than 1, a text that is not a string, a length missing, not positive or
/// over [`MAX_TRACK_MS`], a phone that is not `[symbol, t0, t1, stress?]`
/// with finite numbers, a word that is not two caption indices and two
/// finite times, an accent that is not `[t, strength?]`, levels that are
/// not hex digits, a negative hop, or a `voice` or `timing` that is not a
/// string.
pub fn parse_track(json: &str) -> Result<Track> {
    let v: Value = serde_json::from_str(json).map_err(|_| bad())?;
    track_from_value(&v)
}

pub(crate) fn track_from_value(v: &Value) -> Result<Track> {
    let o = v.as_object().ok_or_else(bad)?;
    if let Some(ver) = o.get("v")
        && ver.as_f64() != Some(1.0)
    {
        return Err(bad());
    }
    let text = match o.get("text") {
        None | Some(Value::Null) => String::new(),
        Some(Value::String(s)) => s.clone(),
        Some(_) => return Err(bad()),
    };
    let dur_ms = finite(o.get("dur").ok_or_else(bad)?)?;
    if dur_ms <= 0.0 || dur_ms > MAX_TRACK_MS {
        return Err(bad());
    }
    Ok(Track {
        text,
        dur_ms,
        words: list(o.get("words"), word_from)?,
        phones: list(o.get("phones"), phone_from)?,
        env: envelope_from(o.get("env"))?,
        accents: list(o.get("accents"), accent_from)?,
        onset_ms: onset_from(o.get("onset"))?,
        estimated: o.get("est") == Some(&Value::Bool(true)),
        voice: match o.get("voice") {
            None | Some(Value::Null) => None,
            Some(Value::String(s)) => Some(s.clone()),
            Some(_) => return Err(bad()),
        },
        timing: match o.get("timing") {
            None | Some(Value::Null) => None,
            Some(Value::String(s)) => Timing::from_name(s),
            Some(_) => return Err(bad()),
        },
    })
}

/// A track as JSON, version 1: what [`parse_track`] reads back to the same
/// track. Optional parts are left out when empty; `onset` keeps only its
/// time (the studio's peak level is not kept by the reader).
#[must_use]
pub fn track_json(track: &Track) -> String {
    use serde_json::{Map, json};
    let mut o = Map::new();
    o.insert("v".into(), json!(1));
    o.insert("text".into(), json!(track.text));
    o.insert("dur".into(), json!(track.dur_ms));
    if !track.words.is_empty() {
        let w: Vec<Value> = track
            .words
            .iter()
            .map(|w| json!([w.c0, w.c1, w.t0_ms, w.t1_ms]))
            .collect();
        o.insert("words".into(), Value::Array(w));
    }
    if !track.phones.is_empty() {
        let p: Vec<Value> = track
            .phones
            .iter()
            .map(|p| json!([p.sym, p.t0_ms, p.t1_ms, p.stress]))
            .collect();
        o.insert("phones".into(), Value::Array(p));
    }
    if let Some(e) = &track.env {
        let levels: String = e
            .levels
            .iter()
            .map(|&l| char::from_digit(u32::from(l.min(15)), 16).unwrap_or('0'))
            .collect();
        o.insert("env".into(), json!({ "hop": e.hop_ms, "levels": levels }));
    }
    if !track.accents.is_empty() {
        let a: Vec<Value> = track
            .accents
            .iter()
            .map(|a| json!([a.t_ms, a.strength]))
            .collect();
        o.insert("accents".into(), Value::Array(a));
    }
    if let Some(ms) = track.onset_ms {
        o.insert("onset".into(), json!([ms]));
    }
    if track.estimated {
        o.insert("est".into(), json!(true));
    }
    if let Some(v) = &track.voice {
        o.insert("voice".into(), json!(v));
    }
    if let Some(t) = track.timing {
        o.insert("timing".into(), json!(t.as_str()));
    }
    Value::Object(o).to_string()
}

fn list<T>(v: Option<&Value>, item: fn(&[Value]) -> Result<T>) -> Result<Vec<T>> {
    match v {
        None | Some(Value::Null) => Ok(Vec::new()),
        Some(Value::Array(a)) => a
            .iter()
            .map(|x| x.as_array().ok_or_else(bad).and_then(|x| item(x)))
            .collect(),
        Some(_) => Err(bad()),
    }
}

fn word_from(a: &[Value]) -> Result<Word> {
    let [c0, c1, t0, t1, ..] = a else {
        return Err(bad());
    };
    Ok(Word {
        c0: caption_index(c0)?,
        c1: caption_index(c1)?,
        t0_ms: finite(t0)?,
        t1_ms: finite(t1)?,
    })
}

#[allow(clippy::float_cmp)] // JS indexes the stress table only with exactly 0, 1 or 2
fn phone_from(a: &[Value]) -> Result<Phone> {
    let [sym, t0, t1, rest @ ..] = a else {
        return Err(bad());
    };
    let sym = sym.as_str().ok_or_else(bad)?.to_owned();
    let stress = match rest.first() {
        None | Some(Value::Null) => 0,
        Some(s) => {
            // JS: `T.stress[st] || T.stress[0]`: only exactly 0, 1 or 2 index the table.
            let s = finite(s)?;
            if s == 1.0 {
                1
            } else if s == 2.0 {
                2
            } else {
                0
            }
        }
    };
    Ok(Phone {
        sym,
        t0_ms: finite(t0)?,
        t1_ms: finite(t1)?,
        stress,
    })
}

fn accent_from(a: &[Value]) -> Result<Accent> {
    let [t, rest @ ..] = a else {
        return Err(bad());
    };
    let strength = match rest.first() {
        None | Some(Value::Null) => 5.0,
        Some(s) => finite(s)?,
    };
    Ok(Accent {
        t_ms: finite(t)?,
        strength,
    })
}

fn envelope_from(v: Option<&Value>) -> Result<Option<Envelope>> {
    let o = match v {
        None | Some(Value::Null) => return Ok(None),
        Some(Value::Object(o)) => o,
        Some(_) => return Err(bad()),
    };
    let hop_ms = match o.get("hop") {
        None | Some(Value::Null) => 10.0,
        Some(h) => {
            let h = finite(h)?;
            if h < 0.0 {
                return Err(bad());
            }
            if h == 0.0 { 10.0 } else { h }
        }
    };
    let levels = match o.get("levels") {
        None | Some(Value::Null) => Vec::new(),
        Some(Value::String(s)) => s
            .chars()
            .map(|c| {
                c.to_digit(16)
                    .and_then(|d| u8::try_from(d).ok())
                    .ok_or_else(bad)
            })
            .collect::<Result<_>>()?,
        Some(_) => return Err(bad()),
    };
    Ok(Some(Envelope { hop_ms, levels }))
}

fn onset_from(v: Option<&Value>) -> Result<Option<f64>> {
    match v {
        None | Some(Value::Null) => Ok(None),
        Some(Value::Array(a)) => a.first().map(finite).transpose(),
        Some(_) => Err(bad()),
    }
}

/// The studio's structural checks (`track.check`), in its words; empty
/// when the track is sound. A speaker may log them and still play the
/// track. The envelope's length is checked only when the track has one.
#[must_use]
pub fn track_problems(track: &Track) -> Vec<String> {
    let mut bad = Vec::new();
    let dur = track.dur_ms;
    let mut lt = 0.0;
    for (i, p) in track.phones.iter().enumerate() {
        if !(0.0 <= p.t0_ms && p.t0_ms <= p.t1_ms && p.t1_ms <= dur + 1.0) {
            bad.push(format!("phone {i} out of range"));
        }
        if p.t0_ms < lt - 1.0 {
            bad.push(format!("phone {i} overlaps the one before"));
        }
        if p.t1_ms - p.t0_ms < 15.0 {
            bad.push(format!("phone {i} shorter than 15 ms"));
        }
        lt = p.t1_ms;
    }
    let len = u32_of(utf16(&track.text).len());
    let (mut lc, mut lw) = (0, 0.0);
    for (i, w) in track.words.iter().enumerate() {
        if !(w.c0 < w.c1 && w.c1 <= len) {
            bad.push(format!("word {i} caption range"));
        }
        if w.c0 < lc {
            bad.push(format!("word {i} caption order"));
        }
        if w.t0_ms < lw - 1.0 || w.t1_ms < w.t0_ms {
            bad.push(format!("word {i} time order"));
        }
        lc = w.c0;
        lw = w.t0_ms;
    }
    if track.words.is_empty() {
        bad.push("no words".to_owned());
    }
    if let Some(e) = &track.env
        && (f64_of(e.levels.len()) * e.hop_ms - dur).abs() > 15.0
    {
        bad.push("envelope length".to_owned());
    }
    bad
}

// ── 2. phones, visemes and rigs ────────────────────────────────────────

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Kind {
    Vowel,
    Closure,
    Plain,
}

/// A viseme, or a weighted blend of visemes (in the order written).
#[derive(Debug, Clone, Copy)]
enum Shape {
    Pure(usize),
    Blend(&'static [(usize, f64)]),
}

/// One shape, or a diphthong gliding from one to another.
#[derive(Debug, Clone, Copy)]
enum Vis {
    One(Shape),
    Glide(Shape, Shape),
}

/// A row of the prototype's `PHONES`: `s` fullness, `o` opening weight,
/// `w` lip-shape weight (absent means 1), `k` kind, `h` closure hold share.
#[derive(Debug, Clone, Copy)]
struct PhoneDef {
    v: Vis,
    s: Option<f64>,
    o: Option<f64>,
    w: Option<f64>,
    k: Kind,
    h: Option<f64>,
}

const fn plain(v: usize, o: f64, w: f64) -> PhoneDef {
    PhoneDef {
        v: Vis::One(Shape::Pure(v)),
        s: None,
        o: Some(o),
        w: Some(w),
        k: Kind::Plain,
        h: None,
    }
}

const fn vowel(v: Shape, s: Option<f64>) -> PhoneDef {
    PhoneDef {
        v: Vis::One(v),
        s,
        o: None,
        w: None,
        k: Kind::Vowel,
        h: None,
    }
}

const fn glide(a: Shape, b: Shape) -> PhoneDef {
    PhoneDef {
        v: Vis::Glide(a, b),
        s: None,
        o: None,
        w: None,
        k: Kind::Vowel,
        h: None,
    }
}

const fn closure(h: f64) -> PhoneDef {
    PhoneDef {
        v: Vis::One(Shape::Pure(V_PP)),
        s: None,
        o: Some(1.0),
        w: Some(0.15),
        k: Kind::Closure,
        h: Some(h),
    }
}

/// An unknown symbol: a plain consonant that sets nothing but still
/// takes its time. (A symbol naming an `Object.prototype` property, which
/// the JS "finds", takes this too.)
const UNKNOWN: PhoneDef = plain(V_KK, 0.0, 0.0);

/// The prototype's phone table, exactly.
fn phone(sym: &str) -> Option<PhoneDef> {
    use Shape::{Blend, Pure};
    Some(match sym {
        "p" | "b" => closure(0.62),
        "m" => closure(1.0),
        "f" | "v" => plain(V_FF, 1.0, 0.4),
        "θ" => plain(V_TH, 0.9, 0.3),
        "ð" => plain(V_TH, 0.8, 0.3),
        "t" | "d" => plain(V_DD, 0.7, 0.15),
        "ɾ" => plain(V_DD, 0.4, 0.1),
        "n" => plain(V_NN, 0.6, 0.15),
        "l" => plain(V_NN, 0.55, 0.15),
        "k" | "g" => plain(V_KK, 0.35, 0.1),
        "ŋ" => plain(V_KK, 0.4, 0.1),
        "h" | "ʔ" => plain(V_KK, 0.0, 0.0),
        "s" | "z" => plain(V_SS, 0.9, 0.35),
        "ʃ" | "ʒ" | "tʃ" | "dʒ" => plain(V_CH, 0.85, 0.8),
        "ɹ" | "r" => plain(V_RR, 0.6, 0.7),
        "w" => PhoneDef {
            s: Some(0.9),
            ..plain(V_U, 0.9, 1.0)
        },
        "j" => PhoneDef {
            s: Some(0.7),
            ..plain(V_I, 0.5, 0.6)
        },
        "i" => vowel(Pure(V_I), None),
        "ɪ" => vowel(Blend(&[(V_I, 0.8), (V_E, 0.2)]), None),
        "ɨ" | "ᵻ" => vowel(Pure(V_I), Some(0.6)),
        "ɛ" | "e" => vowel(Pure(V_E), None),
        "æ" => vowel(Blend(&[(V_AA, 0.6), (V_E, 0.4)]), None),
        "ɑ" | "a" => vowel(Pure(V_AA), None),
        "ɒ" => vowel(Blend(&[(V_AA, 0.6), (V_O, 0.4)]), None),
        "ʌ" => vowel(Pure(V_AA), Some(0.7)),
        "ɐ" => vowel(Pure(V_AA), Some(0.5)),
        "ə" => vowel(Pure(V_AA), Some(0.42)),
        "ᵊ" => PhoneDef {
            o: Some(0.5),
            w: Some(0.2),
            ..vowel(Pure(V_AA), Some(0.2))
        },
        "ɔ" | "o" => vowel(Pure(V_O), None),
        "ʊ" => vowel(Pure(V_U), Some(0.75)),
        "u" => vowel(Pure(V_U), None),
        "ɜ" => vowel(Blend(&[(V_RR, 0.6), (V_E, 0.4)]), None),
        "ɚ" => vowel(Pure(V_RR), None),
        "eɪ" => glide(Pure(V_E), Pure(V_I)),
        "aɪ" => glide(Pure(V_AA), Pure(V_I)),
        "oʊ" => glide(Pure(V_O), Pure(V_U)),
        "aʊ" => glide(Pure(V_AA), Pure(V_U)),
        "ɔɪ" => glide(Pure(V_O), Pure(V_I)),
        "əʊ" => glide(Blend(&[(V_AA, 0.45)]), Pure(V_U)),
        _ => return None,
    })
}

/// Whether a channel follows a phone's opening weight or its lip-shape
/// weight.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ChannelKind {
    /// `o`: follows the opening (and takes the vowel gain and closures).
    Opening,
    /// `w`: follows the lip shape (spread or rounded).
    Shape,
}

/// A figure's mouth: its channels, their rest values and top speeds, and
/// what each of the 15 visemes means for it.
#[derive(Debug, Clone, PartialEq)]
pub struct MouthRig {
    names: Vec<String>,
    kind: Vec<ChannelKind>,
    rest: Vec<f64>,
    slew: Vec<Option<f64>>,
    /// `pose[viseme][channel]`.
    pose: Vec<Vec<f64>>,
}

type PoseRow = &'static [(&'static str, f64)];

impl MouthRig {
    fn build(
        channels: &[(&str, ChannelKind)],
        slew: &[(&str, f64)],
        poses: &[PoseRow; 15],
    ) -> Self {
        let names: Vec<String> = channels.iter().map(|(n, _)| (*n).to_owned()).collect();
        let rest = vec![0.0; names.len()];
        let pose = poses
            .iter()
            .map(|row| {
                names
                    .iter()
                    .map(|n| {
                        row.iter()
                            .find(|(c, _)| *c == n.as_str())
                            .map_or(0.0, |(_, v)| *v)
                    })
                    .collect()
            })
            .collect();
        Self {
            slew: names
                .iter()
                .map(|n| slew.iter().find(|(c, _)| *c == n.as_str()).map(|(_, v)| *v))
                .collect(),
            kind: channels.iter().map(|(_, k)| *k).collect(),
            names,
            rest,
            pose,
        }
    }

    /// Mira's mouth: `open`, `wide`, `tuck` (teeth on the lip) and
    /// `tongue`, in that order, all resting at 0; `tuck` and `tongue` are
    /// opening channels with a top speed of 0.035 s per unit.
    #[must_use]
    pub fn mira() -> Self {
        use ChannelKind::{Opening, Shape};
        Self::build(
            &[
                ("open", Opening),
                ("wide", Shape),
                ("tuck", Opening),
                ("tongue", Opening),
            ],
            &[("tuck", 0.035), ("tongue", 0.035)],
            &[
                &[("open", 0.0), ("wide", 0.0)],
                &[("open", 0.0), ("wide", -0.05)],
                &[("open", 0.15), ("wide", 0.1), ("tuck", 1.0)],
                &[("open", 0.22), ("wide", 0.1), ("tongue", 1.0)],
                &[("open", 0.2), ("wide", 0.2), ("tongue", 0.25)],
                &[("open", 0.26), ("wide", 0.1)],
                &[("open", 0.2), ("wide", -0.5)],
                &[("open", 0.11), ("wide", 0.5)],
                &[("open", 0.22), ("wide", 0.2), ("tongue", 0.6)],
                &[("open", 0.24), ("wide", -0.45)],
                &[("open", 0.78), ("wide", 0.2)],
                &[("open", 0.48), ("wide", 0.55)],
                &[("open", 0.28), ("wide", 0.8)],
                &[("open", 0.6), ("wide", -0.65)],
                &[("open", 0.28), ("wide", -0.9)],
            ],
        )
    }

    /// The prototype's default: an opening and a lip shape only.
    #[must_use]
    pub fn basic() -> Self {
        use ChannelKind::{Opening, Shape};
        Self::build(
            &[("open", Opening), ("wide", Shape)],
            &[],
            &[
                &[("open", 0.0), ("wide", 0.0)],
                &[("open", 0.0), ("wide", -0.05)],
                &[("open", 0.13), ("wide", 0.1)],
                &[("open", 0.2), ("wide", 0.1)],
                &[("open", 0.2), ("wide", 0.2)],
                &[("open", 0.26), ("wide", 0.1)],
                &[("open", 0.2), ("wide", -0.5)],
                &[("open", 0.11), ("wide", 0.5)],
                &[("open", 0.22), ("wide", 0.2)],
                &[("open", 0.24), ("wide", -0.45)],
                &[("open", 0.78), ("wide", 0.2)],
                &[("open", 0.48), ("wide", 0.55)],
                &[("open", 0.28), ("wide", 0.8)],
                &[("open", 0.6), ("wide", -0.65)],
                &[("open", 0.28), ("wide", -0.9)],
            ],
        )
    }

    /// Reads a rig description (`channels`, `rest`, `slew`, `poses`) as the
    /// prototype's `makeRig` does. Channel order is the order written.
    ///
    /// # Errors
    ///
    /// `InvalidMessage` when it is not a rig: a channel kind other than
    /// `o` or `w`, a repeated channel, or a viseme with no pose.
    pub fn from_json(json: &str) -> Result<Self> {
        let raw: RigJson = serde_json::from_str(json).map_err(|_| bad())?;
        Self::from_raw(raw)
    }

    /// The channel names, in rig order (the order of every pose).
    #[must_use]
    pub fn channel_names(&self) -> &[String] {
        &self.names
    }
}

/// A rig as written, with its channels in document order (`serde_json`'s
/// maps sort their keys, which would reorder the channels).
#[derive(Deserialize)]
struct RigJson {
    channels: OrderedChannels,
    #[serde(default)]
    rest: Option<BTreeMap<String, Option<f64>>>,
    #[serde(default)]
    slew: Option<BTreeMap<String, Option<f64>>>,
    poses: BTreeMap<String, BTreeMap<String, Option<f64>>>,
}

struct OrderedChannels(Vec<(String, String)>);

impl<'de> Deserialize<'de> for OrderedChannels {
    fn deserialize<D: Deserializer<'de>>(d: D) -> std::result::Result<Self, D::Error> {
        struct InOrder;
        impl<'de> Visitor<'de> for InOrder {
            type Value = OrderedChannels;
            fn expecting(&self, f: &mut fmt::Formatter) -> fmt::Result {
                f.write_str("channel names, each 'o' or 'w'")
            }
            fn visit_map<A: MapAccess<'de>>(
                self,
                mut m: A,
            ) -> std::result::Result<OrderedChannels, A::Error> {
                let mut out = Vec::new();
                while let Some(entry) = m.next_entry::<String, String>()? {
                    out.push(entry);
                }
                Ok(OrderedChannels(out))
            }
        }
        d.deserialize_map(InOrder)
    }
}

impl MouthRig {
    fn from_raw(r: RigJson) -> Result<Self> {
        let mut names = Vec::new();
        let mut kind = Vec::new();
        for (n, k) in r.channels.0 {
            if names.contains(&n) {
                return Err(bad());
            }
            kind.push(match k.as_str() {
                "o" => ChannelKind::Opening,
                "w" => ChannelKind::Shape,
                _ => return Err(bad()),
            });
            names.push(n);
        }
        let of = |m: &Option<BTreeMap<String, Option<f64>>>, n: &str| {
            m.as_ref().and_then(|m| m.get(n).copied().flatten())
        };
        let rest: Vec<f64> = names
            .iter()
            .map(|n| of(&r.rest, n).unwrap_or(0.0))
            .collect();
        let slew = names.iter().map(|n| of(&r.slew, n)).collect();
        let mut pose = Vec::with_capacity(VISEMES.len());
        for v in VISEMES {
            let p = r.poses.get(v).ok_or_else(bad)?;
            pose.push(
                names
                    .iter()
                    .zip(&rest)
                    .map(|(n, rest)| p.get(n).copied().flatten().unwrap_or(*rest))
                    .collect(),
            );
        }
        Ok(Self {
            names,
            kind,
            rest,
            slew,
            pose,
        })
    }
}

/// The curve builder's tuning (the prototype's `TUNE`).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Tune {
    /// Vowel opening by stress: none, secondary, primary.
    pub stress: [f64; 3],
    /// Opening change per dB from the line's usual vowel loudness.
    pub loud: f64,
    /// Lower bound of that factor.
    pub loud_min: f64,
    /// Upper bound of that factor.
    pub loud_max: f64,
    /// A gap between sounds at least this long (s) is a pause.
    pub pause_min: f64,
    /// The mouth settles this long (s) after sound stops.
    pub pause_in: f64,
    /// It starts moving this long (s) before sound resumes.
    pub pause_out: f64,
    /// How fully a diphthong's second target is formed.
    pub glide: f64,
    /// Top speed of an opening channel, seconds per unit of change.
    pub slew_open: f64,
    /// Top speed of a lip-shape channel, seconds per unit of change.
    pub slew_shape: f64,
}

impl Default for Tune {
    fn default() -> Self {
        Self {
            stress: [0.76, 0.88, 1.0],
            loud: 0.02,
            loud_min: 0.8,
            loud_max: 1.2,
            pause_min: 0.07,
            pause_in: 0.07,
            pause_out: 0.09,
            glide: 0.8,
            slew_open: 0.075,
            slew_shape: 0.05,
        }
    }
}

// ── 3. mouth curves ────────────────────────────────────────────────────

/// One curve per rig channel and an emphasis curve, sampled every
/// [`GRID`] seconds from time 0.
#[derive(Debug, Clone, PartialEq)]
pub struct Curves {
    /// Samples per curve.
    pub n: usize,
    /// The line's length, in seconds.
    pub dur: f64,
    /// One curve per channel, in rig order.
    pub channels: Vec<Vec<f32>>,
    /// Emphasis, 0 to 1.
    pub accent: Vec<f32>,
}

/// A target: a pose to hold from `a` to `b`, with how firmly it sets the
/// opening (`o`) and the lip shape (`w`).
#[derive(Debug, Clone)]
struct Target {
    a: f64,
    b: f64,
    p: Vec<f64>,
    o: f64,
    w: f64,
    shut: bool,
}

/// A closure's original interval, kept to shut the lips exactly.
#[derive(Debug, Clone)]
struct Shut {
    a: f64,
    b: f64,
    pose: Vec<f64>,
}

/// One channel's key: a value held from `a` to `b`.
#[derive(Debug, Clone, Copy)]
struct Key {
    a: f64,
    b: f64,
    v: f64,
    w: f64,
    shut: bool,
}

#[allow(clippy::float_cmp)] // JS `s !== 1`: an exact test, as voice-engine.js makes it
fn mix_pose(rig: &MouthRig, shape: Shape, s: f64) -> Vec<f64> {
    let mut out = match shape {
        Shape::Pure(v) => rig.pose[v].clone(),
        Shape::Blend(parts) => {
            let mut out = vec![0.0; rig.names.len()];
            let mut tot = 0.0;
            for &(v, w) in parts {
                tot += w;
                for (o, p) in out.iter_mut().zip(&rig.pose[v]) {
                    *o += p * w;
                }
            }
            if tot < 1.0 {
                for (o, r) in out.iter_mut().zip(&rig.rest) {
                    *o += r * (1.0 - tot);
                }
            }
            out
        }
    };
    if s != 1.0 {
        for (o, r) in out.iter_mut().zip(&rig.rest) {
            *o = r + (*o - r) * s;
        }
    }
    out
}

/// Mean loudness (dB) of the voice between two times (s).
fn env_at(track: &Track, t0: f64, t1: f64) -> Option<f64> {
    let e = track.env.as_ref()?;
    if e.levels.is_empty() {
        return None;
    }
    let hop = e.hop_ms / 1000.0;
    let a = (t0 / hop).floor().max(0.0);
    let b = (t1 / hop).ceil().min(f64_of(e.levels.len()));
    if b <= a {
        return None;
    }
    let (a, b) = (idx(a), idx(b));
    let s: f64 = e.levels[a..b].iter().map(|&d| f64::from(d)).sum();
    Some(-60.0 + (s / f64_of(b - a)) * 3.6)
}

/// The line's usual vowel loudness: the upper median.
fn usual_loudness(track: &Track) -> Option<f64> {
    let mut vl: Vec<f64> = track
        .phones
        .iter()
        .filter(|p| phone(&p.sym).is_some_and(|d| d.k == Kind::Vowel))
        .filter_map(|p| env_at(track, p.t0_ms / 1000.0, p.t1_ms / 1000.0))
        .collect();
    vl.sort_by(|a, b| a.partial_cmp(b).unwrap_or(Ordering::Equal));
    vl.get(vl.len() >> 1).copied()
}

fn push_rest(ev: &mut Vec<Target>, rig: &MouthRig, a: f64, b: f64) {
    ev.push(Target {
        a,
        b: a.max(b),
        p: rig.rest.clone(),
        o: 1.0,
        w: 1.0,
        shut: false,
    });
}

/// Pauses and phones, as targets (the curve builder's step b).
fn targets(track: &Track, rig: &MouthRig, tune: &Tune, dur: f64) -> (Vec<Target>, Vec<Shut>) {
    let ph = &track.phones;
    let usual = usual_loudness(track);
    let mut ev = Vec::with_capacity(ph.len() * 2 + 2);
    let mut shut = Vec::new();
    let mut prev_end = 0.0;
    for i in 0..=ph.len() {
        let t0 = ph.get(i).map_or(dur, |p| p.t0_ms / 1000.0);
        let gap = t0 - prev_end;
        if i == 0 || i == ph.len() || gap >= tune.pause_min {
            let a = if i == 0 {
                0.0
            } else {
                prev_end + tune.pause_in.min(gap * 0.3)
            };
            let b = if i == ph.len() {
                dur
            } else {
                t0 - tune.pause_out.min(gap * 0.45)
            };
            if i == 0 {
                push_rest(&mut ev, rig, 0.0, b.max(0.0));
            } else if b > a || i == ph.len() {
                push_rest(&mut ev, rig, a, b);
            } else {
                let m = f64::midpoint(a, b);
                push_rest(&mut ev, rig, m, m);
            }
        }
        let Some(p) = ph.get(i) else { break };
        phone_targets(p, t0, track, rig, tune, usual, &mut ev, &mut shut);
        prev_end = p.t1_ms / 1000.0;
    }
    (ev, shut)
}

fn stress_gain(tune: &Tune, stress: u8) -> f64 {
    // JS `T.stress[st] || T.stress[0]`.
    match tune.stress.get(usize::from(stress)) {
        Some(&g) if g != 0.0 => g,
        _ => tune.stress[0],
    }
}

#[allow(clippy::too_many_arguments)] // the builder's state, passed as the JS closure shares it
fn phone_targets(
    p: &Phone,
    t0: f64,
    track: &Track,
    rig: &MouthRig,
    tune: &Tune,
    usual: Option<f64>,
    ev: &mut Vec<Target>,
    shut: &mut Vec<Shut>,
) {
    let t1 = p.t1_ms / 1000.0;
    let len = (t1 - t0).max(0.001);
    let d = phone(&p.sym).unwrap_or(UNKNOWN);
    let (o, w, sc) = (d.o.unwrap_or(1.0), d.w.unwrap_or(1.0), d.s.unwrap_or(1.0));
    let first = match d.v {
        Vis::One(s) | Vis::Glide(s, _) => s,
    };
    match d.k {
        Kind::Vowel => {
            let mut gain = stress_gain(tune, p.stress);
            if let Some(usual) = usual
                && let Some(lv) = env_at(track, t0, t1)
            {
                gain *= clamp(1.0 + (lv - usual) * tune.loud, tune.loud_min, tune.loud_max);
            }
            let open_gain = |mut pose: Vec<f64>| {
                for ((v, r), k) in pose.iter_mut().zip(&rig.rest).zip(&rig.kind) {
                    if *k == ChannelKind::Opening {
                        *v = r + (*v - r) * gain;
                    }
                }
                pose
            };
            let p0 = open_gain(mix_pose(rig, first, sc));
            if let Vis::Glide(_, second) = d.v {
                let p1 = open_gain(mix_pose(rig, second, sc * tune.glide));
                ev.push(Target {
                    a: t0 + 0.18 * len,
                    b: t0 + 0.42 * len,
                    p: p0,
                    o,
                    w,
                    shut: false,
                });
                ev.push(Target {
                    a: t0 + 0.82 * len,
                    b: t0 + 0.92 * len,
                    p: p1,
                    o,
                    w,
                    shut: false,
                });
            } else {
                let m = (0.35 * len).min(0.04);
                let n2 = (0.3 * len).min(0.04);
                ev.push(Target {
                    a: t0 + m,
                    b: (t0 + m).max(t1 - n2),
                    p: p0,
                    o,
                    w,
                    shut: false,
                });
            }
        }
        Kind::Closure => {
            let h = d.h.filter(|&h| h != 0.0).unwrap_or(1.0);
            let end = if d.h == Some(1.0) {
                0.01_f64.min(len * 0.2)
            } else {
                0.0
            };
            let ca = t0 + 0.005_f64.min(len * 0.1);
            let cb = t0 + len.min(0.02).max(len * h) - end;
            let pose = mix_pose(rig, first, sc);
            ev.push(Target {
                a: ca,
                b: ca.max(cb),
                p: pose.clone(),
                o,
                w,
                shut: true,
            });
            shut.push(Shut {
                a: ca,
                b: ca.max(cb),
                pose,
            });
        }
        Kind::Plain => {
            let pose = mix_pose(rig, first, sc);
            ev.push(Target {
                a: t0 + 0.3 * len,
                b: t0 + 0.7 * len,
                p: pose,
                o,
                w,
                shut: false,
            });
        }
    }
}

/// Order the targets (stable) and part any that overlap (step c).
fn settle(ev: &mut [Target]) {
    ev.sort_by(|x, y| x.a.partial_cmp(&y.a).unwrap_or(Ordering::Equal));
    for i in 1..ev.len() {
        let (head, tail) = ev.split_at_mut(i);
        let (prev, cur) = (&mut head[i - 1], &mut tail[0]);
        if cur.a < prev.b {
            let mid = f64::midpoint(cur.a, prev.b);
            prev.b = prev.a.max(mid);
            cur.a = mid.max(prev.b);
            if cur.b < cur.a {
                cur.b = cur.a;
            }
        }
    }
}

/// The top speed: where two keys are closer than the movement between
/// them needs, the holds give up time first (a closure keeps its own);
/// if that is not enough, the movement falls short, the weaker side
/// giving way.
fn limit(keys: &mut [Key], rate: f64) {
    for _ in 0..2 {
        for i in 1..keys.len() {
            let (head, tail) = keys.split_at_mut(i);
            let (k0, k1) = (&mut head[i - 1], &mut tail[0]);
            let d = (k1.v - k0.v).abs();
            let need = d * rate;
            let mut have = k1.a - k0.b;
            if d < 1e-4 || have >= need {
                continue;
            }
            let lack = need - have;
            let g0 = if k0.shut { 0.0 } else { k0.b - k0.a };
            let g1 = if k1.shut { 0.0 } else { k1.b - k1.a };
            let mut t0 = g0.min(if k1.shut { lack } else { lack / 2.0 });
            let t1 = g1.min(lack - t0);
            t0 = g0.min(lack - t1);
            k0.b -= t0;
            k1.a += t1;
            have += t0 + t1;
            if have < need - 1e-6 {
                let f = have.max(0.0) / need;
                if k1.shut || (!k0.shut && k0.w < k1.w) {
                    k0.v = k1.v + (k0.v - k1.v) * f;
                } else if k0.shut || k1.w < k0.w {
                    k1.v = k0.v + (k1.v - k0.v) * f;
                } else {
                    let m = f64::midpoint(k0.v, k1.v);
                    k0.v = m + (k0.v - m) * f;
                    k1.v = m + (k1.v - m) * f;
                }
            }
        }
    }
}

/// The value at `t` of keys in time order: held through each key, eased
/// between them.
fn value_at(keys: &[Key], t: f64) -> f64 {
    let (Some(first), Some(last)) = (keys.first(), keys.last()) else {
        return 0.0;
    };
    if t <= first.a {
        return first.v;
    }
    if t >= last.b {
        return last.v;
    }
    let (mut lo, mut hi) = (0, keys.len() - 1);
    while lo < hi {
        let m = (lo + hi + 1) >> 1;
        if keys[m].a <= t {
            lo = m;
        } else {
            hi = m - 1;
        }
    }
    let k0 = keys[lo];
    match keys.get(lo + 1) {
        Some(k1) if t > k0.b => k0.v + (k1.v - k0.v) * ease((t - k0.b) / (k1.a - k0.b).max(1e-6)),
        _ => k0.v,
    }
}

/// One channel's curve (step d): anchors, co-articulated keys, the speed
/// limit, sampling, then closures shut exactly.
fn channel_curve(
    c: usize,
    ev: &[Target],
    shut: &[Shut],
    rig: &MouthRig,
    tune: &Tune,
    dur: f64,
    n: usize,
) -> Vec<f32> {
    let kind = rig.kind[c];
    let wt = |e: &Target| {
        if kind == ChannelKind::Opening {
            e.o
        } else {
            e.w
        }
    };
    let mut anchors: Vec<Key> = ev
        .iter()
        .filter(|e| wt(e) >= 0.999)
        .map(|e| Key {
            a: e.a,
            b: e.b,
            v: e.p[c],
            w: 1.0,
            shut: false,
        })
        .collect();
    if anchors.is_empty() {
        anchors.push(Key {
            a: 0.0,
            b: dur,
            v: rig.rest[c],
            w: 1.0,
            shut: false,
        });
    }
    let mut keys = Vec::with_capacity(ev.len());
    for e in ev {
        let w = wt(e);
        if w >= 0.999 {
            keys.push(Key {
                a: e.a,
                b: e.b,
                v: e.p[c],
                w,
                shut: e.shut && kind == ChannelKind::Opening,
            });
        } else if w > 0.0 {
            let base = value_at(&anchors, f64::midpoint(e.a, e.b));
            keys.push(Key {
                a: e.a,
                b: e.b,
                v: base + (e.p[c] - base) * w,
                w,
                shut: false,
            });
        }
    }
    let rate = rig.slew[c].unwrap_or(match kind {
        ChannelKind::Opening => tune.slew_open,
        ChannelKind::Shape => tune.slew_shape,
    });
    limit(&mut keys, rate);
    let mut arr: Vec<f32> = (0..n)
        .map(|k| f32_of(value_at(&keys, f64_of(k) * GRID)))
        .collect();
    if kind == ChannelKind::Opening {
        for s in shut {
            let lo = (s.a / GRID).ceil().max(0.0);
            let hi = (s.b / GRID).floor().min(f64_of(n - 1));
            if hi >= lo {
                for v in &mut arr[idx(lo)..=idx(hi)] {
                    *v = f32_of(s.pose[c]);
                }
            }
        }
    }
    arr
}

/// Emphasis (step e): a soft pulse around each accent, peaking as the
/// stressed vowel begins.
fn accent_curve(accents: &[Accent], n: usize) -> Vec<f32> {
    let mut acc = vec![0.0_f32; n];
    for ac in accents {
        let ta = ac.t_ms / 1000.0;
        let sa = ac.strength / 9.0;
        let ka = ((ta - 0.14) / GRID).floor().max(0.0);
        let kb = ((ta + 0.34) / GRID).ceil().min(f64_of(n - 1));
        if kb < ka {
            continue;
        }
        for (k, a) in acc.iter_mut().enumerate().take(idx(kb) + 1).skip(idx(ka)) {
            let tt = f64_of(k) * GRID - ta;
            let pv = if tt < 0.03 {
                ease((tt + 0.14) / 0.17)
            } else {
                1.0 - ease((tt - 0.03) / 0.31)
            };
            if pv * sa > f64::from(*a) {
                *a = f32_of(pv * sa);
            }
        }
    }
    acc
}

/// The mouth curves of a track for a rig: the prototype's `buildCurves`,
/// exactly (f64 arithmetic in its order, f32 storage, a stable sort).
#[must_use]
pub fn build_curves(track: &Track, rig: &MouthRig, tune: &Tune) -> Curves {
    let dur = track.dur_ms / 1000.0;
    let k = (dur / GRID).ceil() + 1.0;
    let n = if k > 2.0 { idx(k) } else { 2 };
    let (mut ev, shut) = targets(track, rig, tune, dur);
    settle(&mut ev);
    let channels = (0..rig.names.len())
        .map(|c| channel_curve(c, &ev, &shut, rig, tune, dur, n))
        .collect();
    Curves {
        n,
        dur,
        channels,
        accent: accent_curve(&track.accents, n),
    }
}

/// A curve's value at `t` seconds: linear between its 10 ms samples,
/// held before the first and after the last.
#[must_use]
pub fn sample_curve(curve: &[f32], t: f64) -> f64 {
    let (Some(&first), Some(&last)) = (curve.first(), curve.last()) else {
        return 0.0;
    };
    let x = t / GRID;
    let i = x.floor();
    if i.is_nan() || i < 0.0 {
        return f64::from(first);
    }
    if i >= f64_of(curve.len() - 1) {
        return f64::from(last);
    }
    let (a, b) = (f64::from(curve[idx(i)]), f64::from(curve[idx(i) + 1]));
    a + (b - a) * (x - i)
}

// ── 4. estimated tracks ────────────────────────────────────────────────

const EST_LETTER: f64 = 0.068;
const EST_SPACE: f64 = 0.045;
const EST_STOP: f64 = 0.42;
const EST_COMMA: f64 = 0.24;
const EST_OTHER: f64 = 0.02;
const EST_LEAD: f64 = 0.05;

/// One UTF-16 unit, lowercased without changing the length: ASCII as
/// usual; another character only when its lowercase is one BMP unit. (JS
/// lowercases the whole string, which turns `İ` into two units and moves
/// every later index; keeping the unit avoids that. Negligible.)
fn lower_unit(u: u16) -> u16 {
    if u < 0x80 {
        return u8::try_from(u).map_or(u, |b| u16::from(b.to_ascii_lowercase()));
    }
    let Some(c) = char::from_u32(u32::from(u)) else {
        return u;
    };
    let mut low = c.to_lowercase();
    match (low.next(), low.next()) {
        (Some(l), None) => u16::try_from(u32::from(l)).unwrap_or(u),
        _ => u,
    }
}

/// A lowercased Latin letter with a diacritic, as the ASCII letter it
/// sounds like for the estimate (`ç` as `s`, `œ` as `e`, `æ` as `a`).
fn fold(u: u16) -> u16 {
    let Some(c) = char::from_u32(u32::from(u)) else {
        return u;
    };
    let base = match c {
        'à' | 'á' | 'â' | 'ã' | 'ä' | 'å' | 'ā' | 'ă' | 'ą' | 'æ' => 'a',
        'ç' | 'ś' | 'ŝ' | 'ş' | 'š' | 'ß' => 's',
        'ć' | 'ĉ' | 'ċ' | 'č' => 'c',
        'ď' | 'đ' => 'd',
        'è' | 'é' | 'ê' | 'ë' | 'ē' | 'ĕ' | 'ė' | 'ę' | 'ě' | 'œ' => 'e',
        'ĝ' | 'ğ' | 'ġ' | 'ģ' => 'g',
        'ĥ' | 'ħ' => 'h',
        'ì' | 'í' | 'î' | 'ï' | 'ĩ' | 'ī' | 'ĭ' | 'į' | 'ı' | 'İ' => 'i',
        'ĵ' => 'j',
        'ķ' => 'k',
        'ĺ' | 'ļ' | 'ľ' | 'ŀ' | 'ł' => 'l',
        'ñ' | 'ń' | 'ņ' | 'ň' => 'n',
        'ò' | 'ó' | 'ô' | 'õ' | 'ö' | 'ø' | 'ō' | 'ŏ' | 'ő' => 'o',
        'ŕ' | 'ŗ' | 'ř' => 'r',
        'ţ' | 'ť' | 'ŧ' => 't',
        'ù' | 'ú' | 'û' | 'ü' | 'ũ' | 'ū' | 'ŭ' | 'ů' | 'ű' | 'ų' => 'u',
        'ŵ' => 'w',
        'ý' | 'ÿ' | 'ŷ' => 'y',
        'ź' | 'ż' | 'ž' => 'z',
        _ => return u,
    };
    u16::try_from(u32::from(base)).unwrap_or(u)
}

fn is_ascii_lower(u: u16) -> bool {
    (u16::from(b'a')..=u16::from(b'z')).contains(&u)
}

/// A letter, for the estimate: `a` to `z`, or (differing from the
/// prototype, which knows only ASCII) any other alphabetic character.
fn is_letter(u: u16) -> bool {
    is_ascii_lower(u)
        || (u >= 0x80
            && !is_mark(u)
            && char::from_u32(u32::from(u)).is_some_and(char::is_alphabetic))
}

/// A combining diacritical mark (decomposed text): part of its letter.
fn is_mark(u: u16) -> bool {
    (0x0300..=0x036F).contains(&u)
}

fn ascii_char(u: u16) -> Option<char> {
    u8::try_from(u).ok().filter(u8::is_ascii).map(char::from)
}

fn digraph(a: u16, b: u16) -> Option<&'static str> {
    Some(match (ascii_char(a)?, ascii_char(b)?) {
        ('t', 'h') => "θ",
        ('s', 'h') => "ʃ",
        ('c', 'h') => "tʃ",
        ('p', 'h') => "f",
        ('w', 'h') => "w",
        ('c', 'k') | ('q', 'u') => "k",
        ('n', 'g') => "ŋ",
        ('o', 'o') => "u",
        ('e', 'e' | 'a') => "i",
        ('o', 'u') => "aʊ",
        ('o', 'w' | 'a') => "oʊ",
        ('a', 'i' | 'y') => "eɪ",
        ('o', 'i' | 'y') => "ɔɪ",
        ('i', 'e') => "aɪ",
        ('a', 'u' | 'w') => "ɔ",
        ('e' | 'i' | 'u', 'r') => "ɚ",
        _ => return None,
    })
}

fn letter_sound(u: u16) -> Option<&'static str> {
    Some(match ascii_char(u)? {
        'a' => "æ",
        'b' => "b",
        'c' | 'k' | 'q' => "k",
        'd' => "d",
        'e' => "ɛ",
        'f' => "f",
        'g' => "g",
        'h' => "h",
        'i' => "ɪ",
        'j' => "dʒ",
        'l' => "l",
        'm' => "m",
        'n' => "n",
        'o' => "ɑ",
        'p' => "p",
        'r' => "ɹ",
        's' | 'x' => "s",
        't' => "t",
        'u' => "ʌ",
        'v' => "v",
        'w' => "w",
        'y' => "i",
        'z' => "z",
        _ => return None,
    })
}

fn ms(t: f64) -> f64 {
    js_round(t * 1000.0)
}

/// A track guessed from the spelling alone, for a voice that gives no
/// timing: rough sounds and rough times, words in caption order. No
/// envelope and no accents. The prototype's `estimateTrack`, except that
/// any letter is a letter (see the module's differences).
#[must_use]
pub fn estimate_track(caption: &str) -> Track {
    let low: Vec<u16> = caption.encode_utf16().map(lower_unit).collect();
    let n = low.len();
    let mut phones = Vec::new();
    let mut words = Vec::new();
    let mut t = EST_LEAD;
    let mut i = 0;
    let mut w_start: Option<usize> = None;
    let mut w_t = 0.0;
    let mut vowel_seen = false;
    let end_word =
        |at: usize, w_start: &mut Option<usize>, words: &mut Vec<Word>, w_t: f64, t: f64| {
            if let Some(s) = w_start.take() {
                words.push(Word {
                    c0: u32_of(s),
                    c1: u32_of(at),
                    t0_ms: ms(w_t),
                    t1_ms: ms(t),
                });
            }
        };
    while i < n {
        let ch = low[i];
        let next = low.get(i + 1).copied();
        let mut used: usize = 1;
        if is_letter(ch) {
            if w_start.is_none() {
                w_start = Some(i);
                w_t = t;
                vowel_seen = false;
            }
            let (a, b) = (fold(ch), next.map(fold));
            let next_in_word = next.is_some_and(|u| is_letter(u) || is_mark(u));
            let sym = if let Some(d) = b.and_then(|b| digraph(a, b)) {
                used = 2;
                Some(d)
            } else if ch == u16::from(b'e') && vowel_seen && !next_in_word {
                None // a final e is silent (an accented one is not)
            } else if a == u16::from(b'y') && w_start == Some(i) {
                Some("j")
            } else if a == u16::from(b'c')
                && b.is_some_and(|b| matches!(ascii_char(b), Some('e' | 'i' | 'y')))
            {
                Some("s")
            } else {
                letter_sound(a)
            };
            let dt = EST_LETTER * f64_of(used);
            if let Some(sym) = sym {
                let is_v = phone(sym).is_some_and(|d| d.k == Kind::Vowel);
                phones.push(Phone {
                    sym: sym.to_owned(),
                    t0_ms: ms(t),
                    t1_ms: ms(t + dt),
                    stress: if is_v && !vowel_seen { 2 } else { 0 },
                });
                vowel_seen |= is_v;
            }
            t += dt;
        } else if (u16::from(b'0')..=u16::from(b'9')).contains(&ch) {
            if w_start.is_none() {
                w_start = Some(i);
                w_t = t;
            }
            phones.push(Phone {
                sym: "ə".to_owned(),
                t0_ms: ms(t),
                t1_ms: ms(t + 0.12),
                stress: 0,
            });
            t += 0.2;
        } else if ch == u16::from(b'\'') || ch == 0x2019 || ch == u16::from(b'-') {
            t += EST_OTHER; // inside a word: no word break
        } else if is_mark(ch) && w_start.is_some() {
            // part of the letter before it: no time, no sound
        } else {
            end_word(i, &mut w_start, &mut words, w_t, t);
            t += match ascii_char(ch) {
                Some('.' | '!' | '?') => EST_STOP,
                Some(',' | ';' | ':') => EST_COMMA,
                Some(' ') => EST_SPACE,
                _ if ch == 0x2014 => EST_COMMA, // an em dash (an en dash is "other")
                _ => EST_OTHER,
            };
        }
        i += used;
    }
    end_word(n, &mut w_start, &mut words, w_t, t);
    Track {
        text: caption.to_owned(),
        dur_ms: ms(t + 0.08),
        words,
        phones,
        env: None,
        accents: Vec::new(),
        onset_ms: None,
        estimated: true,
        voice: None,
        timing: None,
    }
}

// ── 5. decoder alignment ───────────────────────────────────────────────

/// The decoder's padding in front of a decoded line, in seconds, from
/// the track's onset (the fallback): where the waveform first reaches a
/// quarter of its peak, against where the studio found it. Anything over
/// 0.12 s is not padding: 0.
#[must_use]
pub fn onset_skew(pcm: &[f32], sample_rate: u32, onset_ms: Option<f64>) -> f64 {
    let Some(onset) = onset_ms else { return 0.0 };
    let peak = pcm.iter().fold(0.0_f32, |m, x| m.max(x.abs()));
    if peak <= 0.0 {
        return 0.0;
    }
    let thr = peak * 0.25;
    let i = pcm.iter().position(|x| x.abs() >= thr).unwrap_or(pcm.len());
    let skew = f64_of(i) / f64::from(sample_rate) - onset / 1000.0;
    if skew.abs() > 0.12 { 0.0 } else { skew }
}

/// The decoder's padding in front of a decoded line, in seconds: the
/// shift from -12 to +80 ms (1 ms steps) where the audio's loudness over
/// its first six seconds agrees best with the track's envelope. Falls
/// back to [`onset_skew`] when the track has too little envelope. `pcm`
/// is the first channel.
#[must_use]
pub fn align_skew(pcm: &[f32], sample_rate: u32, track: &Track) -> f64 {
    let Some(e) = track.env.as_ref().filter(|e| e.levels.len() >= 12) else {
        return onset_skew(pcm, sample_rate, track.onset_ms);
    };
    let sr = f64::from(sample_rate);
    let hop = e.hop_ms / 1000.0;
    let kk = idx(js_round(6.0 / hop).max(0.0)).min(e.levels.len());
    let n = pcm
        .len()
        .min(idx(((f64_of(kk) * hop + 0.1) * sr).ceil().max(0.0)));
    let mut cs = vec![0.0_f64; n + 1];
    for i in 0..n {
        let x = f64::from(pcm[i]);
        cs[i + 1] = cs[i] + x * x;
    }
    let want: Vec<f32> = e.levels[..kk]
        .iter()
        .map(|&d| f32_of(f64::from(d) * 3.6 - 60.0))
        .collect();
    let used: Vec<usize> = (0..kk)
        .filter(|&k| want[k] > -58.0 && want[k] < -8.0)
        .collect();
    if used.len() < 8 {
        return onset_skew(pcm, sample_rate, track.onset_ms);
    }
    let mut best = f64::INFINITY;
    let mut best_ms = 0;
    let mut diff: Vec<f32> = Vec::with_capacity(used.len());
    let mut sorted: Vec<f32> = Vec::with_capacity(used.len());
    let end = f64_of(n);
    for shift in -12_i32..=80 {
        diff.clear();
        let off = f64::from(shift) / 1000.0;
        for &k in &used {
            let a = js_round((f64_of(k) * hop + off) * sr);
            let b = js_round((f64_of(k + 1) * hop + off) * sr);
            if a < 0.0 || b > end {
                continue;
            }
            let db = 10.0 * ((cs[idx(b)] - cs[idx(a)]) / (b - a).max(1.0) + 1e-12).log10();
            diff.push(f32_of(db - f64::from(want[k])));
        }
        let m = diff.len();
        if m < 8 {
            continue;
        }
        sorted.clear();
        sorted.extend_from_slice(&diff);
        sorted.sort_by(|x, y| x.partial_cmp(y).unwrap_or(Ordering::Equal));
        let med = f64::from(sorted[m >> 1]);
        let err = diff
            .iter()
            .map(|&d| (f64::from(d) - med).abs())
            .sum::<f64>()
            / f64_of(m);
        if err < best {
            best = err;
            best_ms = shift;
        }
    }
    f64::from(best_ms) / 1000.0
}

// ── 6. captions and spoken text ────────────────────────────────────────

const GUILLEMET_OPEN: u16 = 0x00AB;
const GUILLEMET_CLOSE: u16 = 0x00BB;

/// A plain space that French typography sticks to its neighbour: before
/// `? ! : ; »`, or after `«`.
fn stuck(text: &[u16], at: usize) -> bool {
    let before = matches!(
        text.get(at + 1).copied(),
        Some(0x3F | 0x21 | 0x3A | 0x3B | GUILLEMET_CLOSE)
    );
    before || (at > 0 && text[at - 1] == GUILLEMET_OPEN)
}

fn reveal_at(text: &[u16], c0: usize) -> usize {
    (c0..text.len())
        .find(|&i| text[i] == 0x20 && !stuck(text, i))
        .unwrap_or(text.len())
}

/// How far the caption is revealed once the word starting at `c0` is
/// spoken: through the word and any marks stuck to it, up to the next
/// plain space (a space French typography sticks to the word does not
/// count).
#[must_use]
pub fn reveal_index(caption: &str, c0: u32) -> u32 {
    u32_of(reveal_at(&utf16(caption), c0 as usize))
}

/// Whether a caption stretch ends a sentence: `.`, `!` or `?`, then at
/// most one closing mark (`" ' ) ” ’`, or `»` after any spaces).
fn ends_sentence(s: &[u16]) -> bool {
    let mut end = s.len();
    if let Some(&c) = s.last()
        && matches!(c, 0x22 | 0x27 | 0x29 | 0x201D | 0x2019 | GUILLEMET_CLOSE)
    {
        end -= 1;
        if c == GUILLEMET_CLOSE {
            while end > 0 && matches!(s[end - 1], 0x20 | 0xA0 | 0x202F) {
                end -= 1;
            }
        }
    }
    end > 0 && matches!(s[end - 1], 0x2E | 0x21 | 0x3F)
}

/// Written forms a voice could stumble on, with how they are said,
/// for `lang` (`fr` or `fr-…` is French; anything else English).
/// Captions always keep the written form. The pairs are the core's
/// pronunciation data ([`crate::pronounce`]).
#[must_use]
pub fn say_as(lang: &str) -> &'static [(&'static str, &'static str)] {
    crate::pronounce::say_as(lang)
}

/// One replacement in a spoken form: at caption unit `d`, `dl` written
/// units became `sl` spoken ones.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rep {
    /// Where it starts in the caption.
    pub d: u32,
    /// Its written length.
    pub dl: u32,
    /// Its spoken length.
    pub sl: u32,
}

/// What a voice is given for a caption, and how its positions map back.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SpokenForm {
    /// The text to speak.
    pub text: String,
    /// The replacements, in caption order.
    pub reps: Vec<Rep>,
}

fn find(hay: &[u16], needle: &[u16], from: usize) -> Option<usize> {
    if from > hay.len() || needle.len() > hay.len() - from {
        return None;
    }
    (from..=hay.len() - needle.len()).find(|&i| hay[i..i + needle.len()] == *needle)
}

/// The caption with each written form replaced by how it is said. Pairs
/// with an empty written form are skipped, and a match overlapping an
/// earlier one is left as written.
#[must_use]
pub fn spoken_form(caption: &str, pairs: &[(&str, &str)]) -> SpokenForm {
    let text = utf16(caption);
    let mut found: Vec<(usize, usize, Vec<u16>)> = Vec::new();
    for (written, said) in pairs {
        let w = utf16(written);
        if w.is_empty() {
            continue;
        }
        let said = utf16(said);
        let mut at = find(&text, &w, 0);
        while let Some(i) = at {
            found.push((i, w.len(), said.clone()));
            at = find(&text, &w, i + w.len());
        }
    }
    found.sort_by_key(|(d, _, _)| *d);
    let mut kept: Vec<(usize, usize, Vec<u16>)> = Vec::with_capacity(found.len());
    for r in found {
        if kept.last().is_none_or(|(d, dl, _)| r.0 >= d + dl) {
            kept.push(r);
        }
    }
    let mut out = text;
    for (d, dl, to) in kept.iter().rev() {
        out.splice(*d..d + dl, to.iter().copied()).for_each(drop);
    }
    SpokenForm {
        text: String::from_utf16_lossy(&out),
        reps: kept
            .iter()
            .map(|(d, dl, to)| Rep {
                d: u32_of(*d),
                dl: u32_of(*dl),
                sl: u32_of(to.len()),
            })
            .collect(),
    }
}

/// What a voice is given for `caption` in `lang`: [`spoken_form`] with
/// [`say_as`].
#[must_use]
pub fn spoken(caption: &str, lang: &str) -> String {
    spoken_form(caption, say_as(lang)).text
}

/// A position in the spoken text, as a caption position (inside a
/// replacement: where the replacement starts).
#[must_use]
pub fn to_caption(spoken_index: u32, reps: &[Rep]) -> u32 {
    let si = i64::from(spoken_index);
    let mut shift = 0_i64;
    for r in reps {
        let st = i64::from(r.d) + shift;
        if si < st {
            break;
        }
        if si < st + i64::from(r.sl) {
            return r.d;
        }
        shift += i64::from(r.sl) - i64::from(r.dl);
    }
    u32::try_from((si - shift).max(0)).unwrap_or(u32::MAX)
}

fn time_of_char_in(words: &[Word], ci: u32) -> Option<f64> {
    let w = words.iter().find(|w| ci < w.c1)?;
    if ci <= w.c0 {
        return Some(w.t0_ms / 1000.0);
    }
    let span = f64::from(w.c1 - w.c0).max(1.0);
    Some((w.t0_ms + (w.t1_ms - w.t0_ms) * f64::from(ci - w.c0) / span) / 1000.0)
}

/// When (s) caption unit `ci` is spoken, by the track's words; `None`
/// past the last word.
#[must_use]
pub fn time_of_char(track: &Track, ci: u32) -> Option<f64> {
    time_of_char_in(&track.words, ci)
}

/// A reply as it is said aloud: the web's `plainText`. Headings, list
/// markers, emphasis, code marks and link targets go; the words stay.
#[must_use]
pub fn spoken_text(markdown: &str) -> String {
    let lines: Vec<String> = markdown.lines().map(spoken_line).collect();
    let joined = lines.join("\n");
    let unmarked = strip_marks(&strip_links(&joined));
    let tidy: Vec<&str> = unmarked.split('\n').map(str::trim_end).collect();
    tidy.join("\n").trim().to_owned()
}

/// One line without its heading or list marker.
fn spoken_line(line: &str) -> String {
    let t = line.trim_start();
    let hashes = t.chars().take_while(|c| *c == '#').count();
    if (1..=6).contains(&hashes) && t[hashes..].starts_with(' ') {
        return t[hashes..].trim_start().to_owned();
    }
    for marker in ["- ", "* ", "+ "] {
        if let Some(rest) = t.strip_prefix(marker) {
            return rest.to_owned();
        }
    }
    let digits = t.chars().take_while(char::is_ascii_digit).count();
    if digits > 0 {
        let rest = &t[digits..];
        if let Some(r) = rest.strip_prefix(". ").or_else(|| rest.strip_prefix(") ")) {
            return r.to_owned();
        }
    }
    line.to_owned()
}

/// `[words](target)` becomes `words`.
fn strip_links(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(open) = rest.find('[') {
        let after = &rest[open + 1..];
        if let Some(close) = after.find("](")
            && !after[..close].contains('\n')
            && let Some(end) = after[close + 2..].find(')')
            && !after[close + 2..close + 2 + end].contains('\n')
        {
            out.push_str(&rest[..open]);
            out.push_str(&after[..close]);
            rest = &after[close + 2 + end + 1..];
            continue;
        }
        out.push_str(&rest[..=open]);
        rest = after;
    }
    out.push_str(rest);
    out
}

/// Emphasis and code marks go: every `*` and backtick, and an `_` at
/// the edge of a word (never inside one, as in `snake_case`).
fn strip_marks(s: &str) -> String {
    let chars: Vec<char> = s.chars().collect();
    let mut out = String::with_capacity(s.len());
    for (i, &c) in chars.iter().enumerate() {
        match c {
            '*' | '`' => {}
            '_' => {
                let before = i.checked_sub(1).map(|j| chars[j]);
                let after = chars.get(i + 1).copied();
                let inside = before.is_some_and(char::is_alphanumeric)
                    && after.is_some_and(char::is_alphanumeric);
                if inside {
                    out.push(c);
                }
            }
            _ => out.push(c),
        }
    }
    out
}

/// The first finished sentence in a reply still arriving, said aloud, and
/// how many bytes of `buffer` it used; `None` until one ends. A sentence
/// ends at `.`, `!`, `?` or `…` followed by white space, or at a line
/// break. A part with nothing to say is skipped (its bytes still used).
#[must_use]
pub fn next_sentence(buffer: &str) -> Option<(String, usize)> {
    let mut start = 0;
    loop {
        let rest = &buffer[start..];
        let chars: Vec<(usize, char)> = rest.char_indices().collect();
        let mut end = None;
        for (k, &(i, c)) in chars.iter().enumerate() {
            if c == '\n' {
                end = Some(i + 1);
                break;
            }
            if matches!(c, '.' | '!' | '?' | '…') {
                // Closing marks may follow (`**Yes!**`, a quote, a bracket).
                let mut n = k + 1;
                while n < chars.len()
                    && matches!(
                        chars[n].1,
                        '*' | '_' | '`' | '"' | '\'' | ')' | '»' | '”' | '’'
                    )
                {
                    n += 1;
                }
                if let Some(&(j, next)) = chars.get(n)
                    && next.is_whitespace()
                {
                    end = Some(j + next.len_utf8());
                    break;
                }
            }
        }
        let end = end?;
        let said = spoken_text(&rest[..end]);
        start += end;
        if !said.is_empty() {
            return Some((said, start));
        }
    }
}

/// Where each sentence of `caption` starts, in UTF-16 units: the
/// sentences [`next_sentence`] finds in it, as a call splits a reply (the
/// last one ends with the caption). A speech part's `index` counts these,
/// and its track's caption indices are within its own sentence. Always
/// one start at least (0).
#[must_use]
pub fn sentence_starts(caption: &str) -> Vec<u32> {
    // A line break ends the last sentence too.
    let text = format!("{caption}\n");
    let mut starts = Vec::new();
    let mut at = 0;
    while at < caption.len() {
        let Some((said, used)) = next_sentence(&text[at..]) else {
            break;
        };
        let chunk = &caption[at..(at + used).min(caption.len())];
        // The sentence's first word: where its words are in the chunk (the
        // parts before it had nothing to say), else its first non-space.
        let off = chunk
            .find(said.as_str())
            .unwrap_or_else(|| chunk.len() - chunk.trim_start().len());
        starts.push(u32_of(caption[..at + off].encode_utf16().count()));
        at += used;
    }
    if starts.is_empty() {
        starts.push(0);
    }
    starts
}

/// A speech part's track placed on its line (`caption`), as
/// [`LipsyncLine::add_part`] places it: a track of the whole caption is
/// fitted to the caption's spacing; any other is the track of sentence
/// `index` of the line ([`sentence_starts`]; past the last, the last),
/// fitted to that sentence's spacing and moved to where it starts. Only
/// the words' caption indices (and, when fitted, the text) change.
#[must_use]
pub fn place_part(caption: &str, track: &Track, index: u32) -> Track {
    if line_key(&track.text) == line_key(caption) {
        return fit_caption(track, caption);
    }
    let units = utf16(caption);
    let starts = sentence_starts(caption);
    let i = (index as usize).min(starts.len() - 1);
    let start = starts[i] as usize;
    let end = starts.get(i + 1).map_or(units.len(), |&e| e as usize);
    let sentence = String::from_utf16_lossy(&units[start.min(end)..end]);
    let sentence = sentence.trim_end();
    let mut placed = if line_key(&track.text) == line_key(sentence) {
        fit_caption(track, sentence)
    } else {
        track.clone()
    };
    let by = u32_of(start);
    for w in &mut placed.words {
        w.c0 += by;
        w.c1 += by;
    }
    placed
}

/// A line's key in a recorded pack: its words, whatever its spacing.
#[must_use]
pub fn line_key(text: &str) -> String {
    let mut out: Vec<u16> = Vec::new();
    for u in text.encode_utf16() {
        if js_space(u) {
            if out.last() != Some(&0x20) {
                out.push(0x20);
            }
        } else {
            out.push(u);
        }
    }
    let start = usize::from(out.first() == Some(&0x20));
    let end = if out.len() > start && out.last() == Some(&0x20) {
        out.len() - 1
    } else {
        out.len()
    };
    String::from_utf16_lossy(&out[start..end.max(start)])
}

/// A recorded track moved onto a caption spaced differently from the one
/// it was recorded with (a copy, every other field unchanged).
#[must_use]
pub fn fit_caption(track: &Track, caption: &str) -> Track {
    if track.text == caption {
        return track.clone();
    }
    let a = utf16(&track.text);
    let b = utf16(caption);
    let mut map = vec![0_usize; a.len() + 1];
    let (mut i, mut j) = (0, 0);
    while i < a.len() {
        while j < b.len() && js_space(b[j]) && !js_space(a[i]) {
            j += 1;
        }
        map[i] = j.min(b.len());
        if js_space(a[i]) {
            while j < b.len() && js_space(b[j]) {
                j += 1;
            }
        } else {
            j += 1;
        }
        i += 1;
    }
    map[a.len()] = b.len();
    let at = |c: i64| map[usize::try_from(c.max(0)).unwrap_or(0).min(a.len())];
    let mut out = track.clone();
    caption.clone_into(&mut out.text);
    out.words = track
        .words
        .iter()
        .map(|w| {
            let c0 = at(i64::from(w.c0));
            let c1 = (c0 + 1).max(at(i64::from(w.c1) - 1) + 1);
            Word {
                c0: u32_of(c0),
                c1: u32_of(c1),
                ..*w
            }
        })
        .collect();
    out
}

// ── 7. the line ────────────────────────────────────────────────────────

/// When a frame is seen, relative to the line's clock.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct FrameTiming {
    /// A frame drawn now is seen about this much later (s).
    pub display_lead: f64,
    /// Positive delays the picture (a slow audio path, such as Bluetooth).
    pub sync_offset: f64,
}

impl Default for FrameTiming {
    fn default() -> Self {
        Self {
            display_lead: 0.02,
            sync_offset: 0.0,
        }
    }
}

/// Something that happened in a line since the previous frame.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LineEvent {
    /// The line started.
    Start,
    /// A word's start time was reached (`index` within its part).
    Word {
        /// The word's index within the part.
        index: u32,
        /// The part it belongs to.
        part: u32,
        /// Its first caption unit.
        c0: u32,
        /// One past its last caption unit.
        c1: u32,
        /// Caption units revealed now.
        chars: u32,
        /// It ends a sentence (never the line's last).
        sentence_end: bool,
    },
    /// A sentence inside the line ended (never the line's last sentence).
    Sentence,
    /// The line ran its course (`ok`) or was cut short.
    End {
        /// It ran its course.
        ok: bool,
    },
}

/// The mouth and caption for one frame.
#[derive(Debug, Clone, PartialEq)]
pub struct Frame {
    /// A line is in flight (loading or sounding).
    pub active: bool,
    /// It is still being fetched.
    pub loading: bool,
    /// The mouth data is exact (a recorded or server voice), not estimated.
    pub exact: bool,
    /// One value per rig channel, in rig order.
    pub pose: Vec<f64>,
    /// Emphasis now, 0 to 1.
    pub accent: f64,
    /// Loudness now, 0 to 1.
    pub level: f64,
    /// The word being spoken within the current part; -1 before the first.
    pub word: i32,
    /// Caption units spoken so far; never goes back.
    pub chars: u32,
    /// Position in the current part (s).
    pub t: f64,
    /// The current part's length (s).
    pub dur: f64,
    /// `t / dur`, 0 to 1.
    pub progress: f64,
    /// What happened since the previous frame, in order.
    pub events: Vec<LineEvent>,
}

#[derive(Debug, Clone)]
struct Part {
    at: f64,
    dur: f64,
    curves: Curves,
    words: Vec<Word>,
    reveal: Vec<u32>,
    env: Option<Envelope>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Stage {
    Loading,
    Playing,
    Ended,
}

/// One line in flight: the prototype engine's line and frame rule,
/// without audio or providers. Parts are stretches of speech, each on
/// the line's clock; the clock passed to [`Line::frame`] is the heard
/// audio time, the wall time or [`DeviceClock::time`].
#[derive(Debug, Clone)]
pub struct Line {
    caption: Vec<u16>,
    rig: MouthRig,
    exact: bool,
    complete: bool,
    parts: Vec<Part>,
    pi: usize,
    wi: i64,
    chars: u32,
    sent_at: Option<f64>,
    stage: Stage,
    pending: Vec<LineEvent>,
    frame: Frame,
}

impl Line {
    /// A line for `caption`, drawn on `rig`; `exact` when its tracks come
    /// from the voice itself.
    #[must_use]
    pub fn new(caption: &str, rig: MouthRig, exact: bool) -> Self {
        let frame = Frame {
            active: false,
            loading: false,
            exact: false,
            pose: rig.rest.clone(),
            accent: 0.0,
            level: 0.0,
            word: -1,
            chars: 0,
            t: 0.0,
            dur: 0.0,
            progress: 0.0,
            events: Vec::new(),
        };
        Self {
            caption: utf16(caption),
            rig,
            exact,
            complete: false,
            parts: Vec::new(),
            pi: 0,
            wi: -1,
            chars: 0,
            sent_at: None,
            stage: Stage::Loading,
            pending: Vec::new(),
            frame,
        }
    }

    /// A stretch of speech, whose track time 0 is at `at` on the line's
    /// clock (a scheduled start plus the decoder's skew). Builds its curves
    /// and reveal table now, off the frame path. The first part starts the
    /// line.
    pub fn add_part(&mut self, track: &Track, at: f64) {
        if self.stage == Stage::Ended {
            return;
        }
        let reveal = track
            .words
            .iter()
            .map(|w| u32_of(reveal_at(&self.caption, w.c0 as usize)))
            .collect();
        self.parts.push(Part {
            at,
            dur: track.dur_ms / 1000.0,
            curves: build_curves(track, &self.rig, &Tune::default()),
            words: track.words.clone(),
            reveal,
            env: track.env.clone(),
        });
        if self.stage == Stage::Loading {
            self.stage = Stage::Playing;
            self.pending.push(LineEvent::Start);
        }
    }

    /// No more parts will come.
    pub fn set_complete(&mut self) {
        self.complete = true;
    }

    /// Cut the line short: the next frame reports its end, not ok.
    pub fn stop(&mut self) {
        self.finish(false);
    }

    /// The line is sounding (it has a part and has not ended).
    #[must_use]
    pub fn is_playing(&self) -> bool {
        self.stage == Stage::Playing
    }

    /// The line has ended.
    #[must_use]
    pub fn is_ended(&self) -> bool {
        self.stage == Stage::Ended
    }

    fn finish(&mut self, ok: bool) {
        if self.stage == Stage::Ended {
            return;
        }
        self.stage = Stage::Ended;
        if ok {
            self.frame.chars = u32_of(self.caption.len());
            self.frame.progress = 1.0;
        }
        self.pending.push(LineEvent::End { ok });
    }

    fn rest_pose(&mut self) {
        self.frame.pose.clone_from(&self.rig.rest);
        self.frame.level = 0.0;
        self.frame.accent = 0.0;
        self.frame.word = -1;
    }

    /// The frame for `clock` (the line's clock, s); `wall` (s) drives the
    /// held lips of a device voice; `holds`: the voice is still sounding
    /// after its estimate ran out ([`DeviceClock::holds`]), else false.
    pub fn frame(&mut self, clock: f64, wall: f64, holds: bool, timing: FrameTiming) -> &Frame {
        self.frame.events.clear();
        self.frame.events.append(&mut self.pending);
        match self.stage {
            Stage::Ended => {
                self.rest_pose();
                self.frame.active = false;
                self.frame.loading = false;
                self.frame.t = 0.0;
            }
            Stage::Loading => {
                self.rest_pose();
                self.frame.active = true;
                self.frame.loading = true;
                self.frame.chars = 0;
                self.frame.progress = 0.0;
            }
            Stage::Playing => self.play(
                clock + (timing.display_lead - timing.sync_offset),
                wall,
                holds,
            ),
        }
        self.frame.events.append(&mut self.pending);
        &self.frame
    }

    fn play(&mut self, now: f64, wall: f64, holds: bool) {
        let mut k = self.pi;
        while k + 1 < self.parts.len() && now >= self.parts[k + 1].at {
            k += 1;
        }
        if k != self.pi {
            if self.sent_at.take().is_some() {
                self.frame.events.push(LineEvent::Sentence);
            }
            self.pi = k;
            self.wi = -1;
        }
        let last = k + 1 == self.parts.len();
        let p = &self.parts[k];
        let tau = now - p.at;
        let over = tau >= p.dur;
        self.frame.active = true;
        self.frame.loading = false;
        self.frame.exact = self.exact;
        if over && last && self.complete && !holds {
            self.finish(true);
            self.rest_pose();
            self.frame.active = false;
            self.frame.t = 0.0;
            return;
        }
        let tt = clamp(tau, 0.0, p.dur);
        let out = tau < 0.0 || over;
        for (c, v) in self.frame.pose.iter_mut().enumerate() {
            *v = if out {
                self.rig.rest[c]
            } else {
                sample_curve(&p.curves.channels[c], tt)
            };
        }
        self.frame.accent = if out {
            0.0
        } else {
            sample_curve(&p.curves.accent, tt)
        };
        self.frame.level = match &p.env {
            Some(e) if !out && !e.levels.is_empty() => {
                let i = idx((tt * 1000.0 / e.hop_ms).floor().max(0.0)).min(e.levels.len() - 1);
                f64::from(e.levels[i]) / 15.0
            }
            _ => 0.0,
        };
        let len = u32_of(self.caption.len());
        if over && holds {
            // The voice is still going after the estimate ran out: keep the lips moving a little.
            let f = 0.28 + 0.22 * (wall * 17.0).sin();
            for ((v, r), aa) in self
                .frame
                .pose
                .iter_mut()
                .zip(&self.rig.rest)
                .zip(&self.rig.pose[V_AA])
            {
                *v = r + (aa - r) * f;
            }
            self.chars = len;
        }
        let wi = self.words(k, tt * 1000.0);
        if over && last && self.complete {
            self.chars = len;
        }
        let dur = self.parts[k].dur;
        self.frame.word = i32::try_from(wi).unwrap_or(-1);
        self.frame.chars = self.chars;
        self.frame.t = tt;
        self.frame.dur = dur;
        self.frame.progress = clamp(tau / dur, 0.0, 1.0);
    }

    /// Words and the caption: each word whose start time `ms` (in part
    /// `k`'s time) has reached is revealed, once and in order; returns the
    /// word being spoken.
    fn words(&mut self, k: usize, ms: f64) -> i64 {
        let p = &self.parts[k];
        let len = u32_of(self.caption.len());
        let mut wi = self.wi;
        while wi + 1 < i64_of(p.words.len()) && p.words[idx_i(wi + 1)].t0_ms <= ms {
            wi += 1;
        }
        for i in (self.wi + 1)..=wi {
            let w = p.words[idx_i(i)];
            let ch = p.reveal[idx_i(i)];
            let from = (w.c0 as usize).min(self.caption.len());
            let to = (ch as usize).min(self.caption.len()).max(from);
            let sent = ends_sentence(&self.caption[from..to]) && i64::from(ch) < i64::from(len) - 3;
            self.chars = self.chars.max(ch);
            if self.sent_at.take().is_some() {
                self.frame.events.push(LineEvent::Sentence);
            }
            if sent {
                self.sent_at = Some(w.t1_ms);
            }
            self.frame.events.push(LineEvent::Word {
                index: u32::try_from(i).unwrap_or(0),
                part: u32_of(k),
                c0: w.c0,
                c1: w.c1,
                chars: self.chars,
                sentence_end: sent,
            });
        }
        self.wi = wi;
        if let Some(at) = self.sent_at
            && ms >= at
        {
            self.sent_at = None;
            self.frame.events.push(LineEvent::Sentence);
        }
        wi
    }
}

#[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)] // callers pass 0..len
fn idx_i(i: i64) -> usize {
    i as usize
}

// ── 8. the device voice's clock ────────────────────────────────────────

/// The estimated clock of a device voice, which reports only that it
/// started, word boundaries (when the platform sends them) and that it
/// ended. Before it starts the mouth rests; if it has not started after
/// 1.4 s the line carries on without it. Once started, the estimate runs
/// at the voice's pace `k` (at most 50 ms per frame), a word boundary more
/// than 120 ms off moves it, and the voice's end (or, when the caller
/// passes `quiet`, 0.3 s of it, or the hard limit `dur * k * 1.3 + 1.5`)
/// ends the line. [`LipsyncLine`] never passes `quiet`: on the device its
/// line ends by the voice's own end or the limit. `k` is learned from a
/// line whose estimate is over 2.5 s and which ended by the voice's own
/// signal or by quiet, never by the limit. The first
/// [`DeviceClock::time`] is the moment the line was born.
#[derive(Debug, Clone)]
#[allow(clippy::struct_excessive_bools)] // four independent facts about the voice
pub struct DeviceClock {
    t: f64,
    last: Option<f64>,
    born: Option<f64>,
    at: f64,
    idle: f64,
    tts: bool,
    started: bool,
    ended: Option<f64>,
    over: bool,
    dur: f64,
    k: f64,
    reps: Vec<Rep>,
    words: Vec<Word>,
}

impl DeviceClock {
    /// A clock for a line whose caption was estimated as `estimate`, spoken
    /// as a form with `reps`, by a voice whose pace so far is `pace` (1
    /// when unknown; a pace that is not a positive number is 1).
    #[must_use]
    pub fn new(estimate: &Track, reps: Vec<Rep>, pace: f64) -> Self {
        Self {
            t: 0.0,
            last: None,
            born: None,
            at: 0.0,
            idle: 0.0,
            tts: true,
            started: false,
            ended: None,
            over: false,
            dur: estimate.dur_ms / 1000.0,
            k: if pace.is_finite() && pace > 0.0 {
                pace
            } else {
                1.0
            },
            reps,
            words: estimate.words.clone(),
        }
    }

    /// The voice started (at `wall`, s). A late start, after the clock
    /// gave up on it, restarts the estimate from the top.
    pub fn on_start(&mut self, wall: f64) {
        if !self.started {
            self.started = true;
            self.at = wall;
            self.t = 0.0;
        }
    }

    /// The voice reached `spoken_index` (UTF-16 units of the spoken form).
    pub fn on_range(&mut self, spoken_index: u32) {
        if let Some(kt) = time_of_char_in(&self.words, to_caption(spoken_index, &self.reps))
            && (kt - self.t).abs() > 0.12
        {
            self.t = kt;
        }
    }

    /// The voice ended, finished or not (at `wall`, s).
    pub fn on_end(&mut self, wall: f64) {
        if self.ended.is_none() {
            self.ended = Some(wall);
        }
    }

    /// The voice will not be heard (speaking failed, or it was muted): the
    /// line runs on the estimate alone.
    pub fn on_silenced(&mut self) {
        self.tts = false;
    }

    /// The line's clock at `wall` (s): -1 before the voice starts, past
    /// the estimate's end once the voice is done. `quiet`: the platform
    /// says nothing is being spoken.
    pub fn time(&mut self, wall: f64, quiet: bool) -> f64 {
        let last = *self.last.get_or_insert(wall);
        let born = *self.born.get_or_insert(wall);
        let dt = (wall - last).clamp(0.0, 0.05);
        self.last = Some(wall);
        if self.tts && !self.started {
            if wall - born > 1.4 {
                self.tts = false; // the voice never started: carry on without it
            } else {
                return -1.0;
            }
        }
        if self.tts {
            let mut spoke = self.ended.unwrap_or(wall) - self.at;
            let mut done = self.ended.is_some();
            let mut timed_out = false;
            if !done {
                if quiet && spoke > 0.4 {
                    self.idle += dt;
                    if self.idle > 0.3 {
                        done = true;
                        spoke -= self.idle;
                    }
                } else {
                    self.idle = 0.0;
                }
                if !done && spoke > self.dur * self.k * 1.3 + 1.5 {
                    done = true;
                    timed_out = true;
                }
            }
            if done {
                let r = spoke / self.dur;
                if !timed_out && self.dur > 2.5 && r > 0.6 && r < 1.7 {
                    self.k += (r - self.k) * 0.75;
                }
                self.over = true;
                return self.dur + 1.0;
            }
        }
        self.t += dt / if self.tts { self.k } else { 1.0 };
        if self.t >= self.dur && !self.tts {
            self.over = true;
        }
        self.t
    }

    /// The voice is still sounding although the estimate ran out: keep the
    /// line. Read after [`DeviceClock::time`] in each frame.
    #[must_use]
    pub fn holds(&self) -> bool {
        !self.over
    }

    /// The voice's pace: the one given, or learned from this line.
    #[must_use]
    pub fn pace(&self) -> f64 {
        self.k
    }
}

// ── 9. a spoken line, for the apps ─────────────────────────────────────

/// What the figure reads each frame: flat, for the bindings.
#[derive(Debug, Clone, Copy, PartialEq, Default)]
#[allow(clippy::struct_excessive_bools)] // independent facts about one frame
pub struct LipsyncFrame {
    /// A line is in flight.
    pub active: bool,
    /// It is still being fetched.
    pub loading: bool,
    /// The mouth data is exact (never, for a device or silent line).
    pub exact: bool,
    /// Mira's jaw and lips opening, 0 to 1; 0 when idle.
    pub open: f64,
    /// Lips spread (+) or rounded (-), -1 to 1.
    pub wide: f64,
    /// Teeth on the lower lip (`f`, `v`), 0 to 1.
    pub tuck: f64,
    /// Tongue showing (`th`, `l`, `n`), 0 to 1.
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

impl From<&Frame> for LipsyncFrame {
    fn from(f: &Frame) -> Self {
        let ch = |c: usize| f.pose.get(c).copied().unwrap_or(0.0);
        let mut out = Self {
            active: f.active,
            loading: f.loading,
            exact: f.exact,
            open: ch(0),
            wide: ch(1),
            tuck: ch(2),
            tongue: ch(3),
            accent: f.accent,
            level: f.level,
            chars: f.chars,
            progress: f.progress,
            ..Self::default()
        };
        for e in &f.events {
            match e {
                LineEvent::Start => out.started = true,
                LineEvent::Sentence => out.sentences += 1,
                LineEvent::End { ok } => {
                    out.ended = true;
                    out.ok = *ok;
                }
                LineEvent::Word { .. } => {}
            }
        }
        out
    }
}

#[derive(Debug, Clone)]
enum Voice {
    /// The clock, and the estimate until the clock first runs (the voice
    /// started, or was passed over): the line starts then, not before.
    Device(DeviceClock, Option<Track>),
    /// The estimate, until the first frame places it on the wall clock.
    Silent(Option<Track>),
    /// Speech parts from an exact source, on the heard clock: the last
    /// heard time the app gave.
    Exact(f64),
}

/// One sentence of Mira's on Mira's mouth: spoken by the device voice,
/// shown silently (captions only), or spoken by an exact source (a
/// recorded line, June on the server, later June on the device). For the
/// device voice the app gives the voice [`LipsyncLine::spoken_form`],
/// forwards the voice's start, word and end signals with its own
/// monotonic time in seconds, and asks for a [`LipsyncLine::frame`] each
/// drawn frame. For an exact line it adds each speech part as it is
/// scheduled ([`LipsyncLine::add_part`]), says when no more will come
/// ([`LipsyncLine::set_complete`]), and asks for
/// [`LipsyncLine::frame_heard`] with the player's heard position each
/// drawn frame. A caption with nothing to say ends at once, ok.
#[derive(Debug, Clone)]
pub struct LipsyncLine {
    line: Line,
    spoken: SpokenForm,
    voice: Voice,
}

fn nothing_to_say(caption: &str) -> bool {
    caption.encode_utf16().all(js_space)
}

impl LipsyncLine {
    /// A sentence for the device voice in `lang`, whose pace so far is
    /// `pace` (1 for a voice not heard yet).
    #[must_use]
    pub fn device(caption: &str, lang: &str, pace: f64) -> Self {
        let spoken = spoken_form(caption, say_as(lang));
        let est = estimate_track(caption);
        let clock = DeviceClock::new(&est, spoken.reps.clone(), pace);
        let mut line = Line::new(caption, MouthRig::mira(), false);
        let est = if nothing_to_say(caption) {
            line.finish(true);
            None
        } else {
            Some(est)
        };
        Self {
            line,
            spoken,
            voice: Voice::Device(clock, est),
        }
    }

    /// A sentence shown silently, at reading pace on the wall clock,
    /// starting 50 ms after the first frame.
    #[must_use]
    pub fn silent(caption: &str, lang: &str) -> Self {
        let mut line = Line::new(caption, MouthRig::mira(), false);
        let est = if nothing_to_say(caption) {
            line.finish(true);
            None
        } else {
            Some(estimate_track(caption))
        };
        Self {
            line,
            spoken: spoken_form(caption, say_as(lang)),
            voice: Voice::Silent(est),
        }
    }

    /// A sentence spoken by an exact source in `lang`: its lips come from
    /// the parts' tracks, on the heard clock (the player's position, in
    /// seconds, of the sound reaching the listener). The kind of line,
    /// never the source: a recorded line, the server and a device engine
    /// all feed it the same way.
    #[must_use]
    pub fn exact(caption: &str, lang: &str) -> Self {
        let mut line = Line::new(caption, MouthRig::mira(), true);
        if nothing_to_say(caption) {
            line.finish(true);
        }
        Self {
            line,
            spoken: spoken_form(caption, say_as(lang)),
            voice: Voice::Exact(f64::NEG_INFINITY),
        }
    }

    /// A speech part of an exact line, whose track time 0 is heard at `at`
    /// on the heard clock (its scheduled start plus the decoder's skew,
    /// [`align_skew`]); `index` is the part's (`SpeechPart::index`): which
    /// sentence of the line it says, as [`sentence_starts`] counts them.
    /// A track of the whole caption (a recorded line, or a line of one
    /// sentence) is the line's, fitted to the caption's spacing
    /// ([`fit_caption`]); any other track is its sentence's, its caption
    /// indices within that sentence, and is moved to where the sentence
    /// starts in the line (fitted to the sentence's spacing first). A part
    /// past the line's last sentence is placed on its last. The first part
    /// starts the line. Ignored on a device or silent line, and once the
    /// line has ended.
    pub fn add_part(&mut self, track: &Track, at: f64, index: u32) {
        if !matches!(self.voice, Voice::Exact(_)) {
            return;
        }
        let caption = String::from_utf16_lossy(&self.line.caption);
        self.line.add_part(&place_part(&caption, track, index), at);
    }

    /// No more parts will come to this exact line: it ends, ok, once the
    /// last part has been heard. Ignored on a device or silent line.
    pub fn set_complete(&mut self) {
        if matches!(self.voice, Voice::Exact(_)) {
            self.line.set_complete();
        }
    }

    /// The frame to draw when the player has been heard to `heard` (s, on
    /// the heard clock). Before the first part the line is loading; between
    /// parts, and before a part's start, the mouth rests. On a device or
    /// silent line, the same as [`LipsyncLine::frame`] at `heard`.
    pub fn frame_heard(&mut self, heard: f64) -> LipsyncFrame {
        if let Voice::Exact(last) = &mut self.voice {
            *last = heard;
            let f = self.line.frame(heard, heard, false, FrameTiming::default());
            return LipsyncFrame::from(f);
        }
        self.frame(heard)
    }

    /// What the voice must be given (the caption, with [`say_as`] applied).
    #[must_use]
    pub fn spoken_form(&self) -> &str {
        &self.spoken.text
    }

    /// The voice started speaking (at `wall`, s).
    pub fn on_voice_start(&mut self, wall: f64) {
        if let Voice::Device(c, _) = &mut self.voice {
            c.on_start(wall);
        }
    }

    /// The voice reached `spoken_index` (the platform's range start, in
    /// UTF-16 units of the spoken form). Like the prototype's boundary
    /// event, it moves the clock by the estimate's last frame, so `_wall`
    /// is not needed.
    pub fn on_word(&mut self, spoken_index: u32, _wall: f64) {
        if let Voice::Device(c, _) = &mut self.voice {
            c.on_range(spoken_index);
        }
    }

    /// The voice ended (at `wall`, s), finished or interrupted: either way
    /// the line ends with its next frame.
    pub fn on_voice_end(&mut self, wall: f64, _finished: bool) {
        if let Voice::Device(c, _) = &mut self.voice {
            c.on_end(wall);
        }
    }

    /// The frame to draw at `wall` (s). An exact line runs on the heard
    /// clock, not the wall: this draws it at the last heard time given to
    /// [`LipsyncLine::frame_heard`].
    pub fn frame(&mut self, wall: f64) -> LipsyncFrame {
        let timing = FrameTiming::default();
        let f = match &mut self.voice {
            Voice::Device(clock, est) if !self.line.is_ended() => {
                // The line starts when its clock does (the voice is heard,
                // or passed over after 1.4 s); until then it is loading.
                let now = clock.time(wall, false);
                if now >= 0.0
                    && let Some(track) = est.take()
                {
                    self.line.add_part(&track, 0.0);
                    self.line.set_complete();
                }
                let holds = clock.holds();
                self.line.frame(now, wall, holds, timing)
            }
            Voice::Device(..) => self.line.frame(0.0, wall, false, timing),
            Voice::Silent(est) => {
                if let Some(track) = est.take()
                    && !self.line.is_ended()
                {
                    self.line.add_part(&track, wall + 0.05);
                    self.line.set_complete();
                }
                self.line.frame(wall, wall, false, timing)
            }
            Voice::Exact(heard) => {
                let heard = *heard;
                self.line.frame(heard, wall, false, timing)
            }
        };
        LipsyncFrame::from(f)
    }

    /// The device voice's pace after this line (the one given when it
    /// could not be learned); 1 for a silent or exact line, which learns
    /// nothing: the pace belongs to the platform voice alone.
    #[must_use]
    pub fn learned_pace(&self) -> f64 {
        match &self.voice {
            Voice::Device(c, _) => c.pace(),
            Voice::Silent(_) | Voice::Exact(_) => 1.0,
        }
    }

    /// Cut the line short: the next frame reports its end, not ok.
    pub fn stop(&mut self) {
        self.line.stop();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const CURVES: &str = include_str!("fixtures/lipsync_curves.json");
    const WARM: &str = include_str!("fixtures/lipsync_warm.json");
    const HELLO: &str = "Hello, I'm Mira. What's on your mind today? Take your time.";

    #[derive(Deserialize)]
    struct Fixture {
        rig: RigJson,
        tune: Value,
        lines: Vec<FixtureLine>,
    }

    #[derive(Deserialize)]
    struct FixtureLine {
        tag: String,
        track: Value,
        curves: BTreeMap<String, Vec<f64>>,
        accent: Vec<f64>,
    }

    fn warm() -> Vec<Track> {
        let pack: Value = serde_json::from_str(WARM).unwrap();
        pack["lines"]
            .as_array()
            .unwrap()
            .iter()
            .map(|l| track_from_value(l).unwrap())
            .collect()
    }

    fn near(a: f64, b: f64) -> bool {
        (a - b).abs() < 1e-9
    }

    fn r4(v: f64) -> f64 {
        js_round(v * 1e4) / 1e4
    }

    fn words4(w: &Word) -> (u32, u32, f64, f64) {
        (w.c0, w.c1, w.t0_ms, w.t1_ms)
    }

    // ── tracks ──

    #[test]
    fn a_track_reads_with_the_prototypes_defaults() {
        let t = parse_track(
            r#"{"v":1,"text":"Hi.","dur":500,"phones":[["h",50,100],["aɪ",100,300,null],["x",300,320,1.5]],
               "env":{"levels":"0aF"},"accents":[[120],[200,null],[250,0]],"onset":[61.5,0.9]}"#,
        )
        .unwrap();
        assert_eq!(
            t.phones.iter().map(|p| p.stress).collect::<Vec<_>>(),
            [0, 0, 0]
        );
        assert_eq!(
            t.env,
            Some(Envelope {
                hop_ms: 10.0,
                levels: vec![0, 10, 15]
            })
        );
        assert_eq!(
            t.accents.iter().map(|a| a.strength).collect::<Vec<_>>(),
            [5.0, 5.0, 0.0]
        );
        assert_eq!(t.onset_ms, Some(61.5));
        assert!(t.words.is_empty() && !t.estimated);
        let e = parse_track(
            r#"{"v":1,"est":true,"dur":130,"words":[[0,2,50,186]],"env":{"hop":0,"levels":""}}"#,
        )
        .unwrap();
        assert!(e.estimated && e.words.len() == 1 && near(e.env.unwrap().hop_ms, 10.0));
    }

    #[test]
    fn a_track_that_is_not_one_is_refused() {
        for bad in [
            "[]",
            "not json",
            r#"{"v":2,"dur":100}"#,
            r#"{"text":5,"dur":100}"#,
            r#"{"text":"a"}"#,
            r#"{"dur":0}"#,
            r#"{"dur":-5}"#,
            r#"{"dur":600001}"#,
            r#"{"dur":100,"phones":[["a",0]]}"#,
            r#"{"dur":100,"phones":[[1,0,10]]}"#,
            r#"{"dur":100,"phones":[["a",0,10,"2"]]}"#,
            r#"{"dur":100,"words":[[0.5,2,0,10]]}"#,
            r#"{"dur":100,"words":[[-1,2,0,10]]}"#,
            r#"{"dur":100,"accents":[["x"]]}"#,
            r#"{"dur":100,"env":{"hop":10,"levels":"0g"}}"#,
            r#"{"dur":100,"env":{"hop":-10,"levels":"00"}}"#,
            r#"{"dur":100,"onset":"x"}"#,
        ] {
            assert!(
                matches!(parse_track(bad), Err(CoreError::InvalidMessage)),
                "{bad}"
            );
        }
    }

    #[test]
    fn every_recorded_line_passes_the_studios_checks() {
        let lines = warm();
        assert_eq!(lines.len(), 44);
        for t in &lines {
            assert!(
                track_problems(t).is_empty(),
                "{}: {:?}",
                t.text,
                track_problems(t)
            );
        }
    }

    #[test]
    fn the_studios_checks_name_each_problem() {
        let t = parse_track(
            r#"{"text":"Hi","dur":100,"phones":[["h",-1,10],["i",5,12]],"words":[[1,3,0,10],[0,1,20,10]],
               "env":{"hop":10,"levels":"00"}}"#,
        )
        .unwrap();
        assert_eq!(
            track_problems(&t),
            [
                "phone 0 out of range",
                "phone 0 shorter than 15 ms",
                "phone 1 overlaps the one before",
                "phone 1 shorter than 15 ms",
                "word 0 caption range",
                "word 1 caption order",
                "word 1 time order",
                "envelope length",
            ]
        );
        assert_eq!(track_problems(&estimate_track("")), ["no words"]);
    }

    // ── rigs ──

    #[test]
    fn the_basic_rig_has_an_opening_and_a_lip_shape() {
        assert_eq!(MouthRig::basic().channel_names(), ["open", "wide"]);
        assert_eq!(
            MouthRig::mira().channel_names(),
            ["open", "wide", "tuck", "tongue"]
        );
    }

    #[test]
    fn a_rig_without_every_viseme_or_with_an_unknown_kind_is_refused() {
        assert!(
            MouthRig::from_json(r#"{"channels":{"open":"o"},"poses":{"sil":{"open":0}}}"#).is_err()
        );
        let poses = VISEMES
            .iter()
            .map(|v| format!(r#""{v}":{{}}"#))
            .collect::<Vec<_>>()
            .join(",");
        let ok = MouthRig::from_json(&format!(
            r#"{{"channels":{{"z":"w","a":"o"}},"poses":{{{poses}}}}}"#
        ))
        .unwrap();
        assert_eq!(
            ok.channel_names(),
            ["z", "a"],
            "channels keep their written order"
        );
        assert!(
            MouthRig::from_json(&format!(
                r#"{{"channels":{{"a":"x"}},"poses":{{{poses}}}}}"#
            ))
            .is_err()
        );
    }

    #[test]
    fn every_phone_names_known_visemes_and_every_pack_phone_is_known() {
        let shapes = |s: Shape| match s {
            Shape::Pure(v) => vec![v],
            Shape::Blend(b) => b.iter().map(|(v, _)| *v).collect(),
        };
        let table = [
            "p", "b", "m", "f", "v", "θ", "ð", "t", "d", "ɾ", "n", "l", "k", "g", "ŋ", "h", "ʔ",
            "s", "z", "ʃ", "ʒ", "tʃ", "dʒ", "ɹ", "r", "w", "j", "i", "ɪ", "ɨ", "ᵻ", "ɛ", "e", "æ",
            "ɑ", "a", "ɒ", "ʌ", "ɐ", "ə", "ᵊ", "ɔ", "o", "ʊ", "u", "ɜ", "ɚ", "eɪ", "aɪ", "oʊ",
            "aʊ", "ɔɪ", "əʊ",
        ];
        for sym in table {
            let d = phone(sym).unwrap();
            let vs = match d.v {
                Vis::One(s) => shapes(s),
                Vis::Glide(a, b) => [shapes(a), shapes(b)].concat(),
            };
            assert!(vs.iter().all(|&v| v < VISEMES.len()), "{sym}");
        }
        for t in warm() {
            for p in &t.phones {
                assert!(phone(&p.sym).is_some(), "{}", p.sym);
            }
        }
        assert!(
            phone("constructor").is_none(),
            "a prototype key is an unknown symbol"
        );
    }

    // ── curves ──

    #[test]
    fn the_curves_match_the_prototypes_fixture_sample_by_sample() {
        let fx: Fixture = serde_json::from_str(CURVES).unwrap();
        assert_eq!(MouthRig::from_raw(fx.rig).unwrap(), MouthRig::mira());
        let tune = Tune::default();
        let n = |k: &str| fx.tune[k].as_f64().unwrap();
        assert_eq!(
            fx.tune["stress"]
                .as_array()
                .unwrap()
                .iter()
                .map(|v| v.as_f64().unwrap())
                .collect::<Vec<_>>(),
            tune.stress
        );
        for (k, v) in [
            ("loud", tune.loud),
            ("loudMin", tune.loud_min),
            ("loudMax", tune.loud_max),
            ("pauseMin", tune.pause_min),
            ("pauseIn", tune.pause_in),
            ("pauseOut", tune.pause_out),
            ("glide", tune.glide),
        ] {
            assert!(near(n(k), v), "{k}");
        }
        assert!(near(fx.tune["slew"]["o"].as_f64().unwrap(), tune.slew_open));
        assert!(near(
            fx.tune["slew"]["w"].as_f64().unwrap(),
            tune.slew_shape
        ));
        let rig = MouthRig::mira();
        let mut samples = 0;
        let (mut worst, mut off) = (0.0_f64, 0);
        for line in &fx.lines {
            let track = track_from_value(&line.track).unwrap();
            let c = build_curves(&track, &rig, &tune);
            let mut check = |built: &[f32], want: &[f64]| {
                assert_eq!(built.len(), want.len(), "{}", line.tag);
                for (b, w) in built.iter().zip(want) {
                    let b = f64::from(*b);
                    worst = worst.max((b - w).abs());
                    if (r4(b) - w).abs() > 1e-9 {
                        off += 1;
                    }
                    samples += 1;
                }
            };
            for (i, name) in rig.channel_names().iter().enumerate() {
                check(&c.channels[i], &line.curves[name]);
            }
            check(&c.accent, &line.accent);
            assert_eq!(c.n, line.accent.len());
        }
        assert_eq!(samples, 7_845);
        assert!(
            worst < 1e-4,
            "largest difference {worst} (the prototype's own bar is 1e-3)"
        );
        assert_eq!(
            off, 0,
            "samples that differ after the fixture's 4-place rounding"
        );
    }

    #[test]
    fn on_every_recorded_line_the_mouth_behaves() {
        let rig = MouthRig::mira();
        let (mut worst_shut, mut worst_step, mut max_open, mut ff_tuck) =
            (0.0_f64, 0.0_f64, 0.0_f64, 1.0_f64);
        for t in warm() {
            let c = build_curves(&t, &rig, &Tune::default());
            let (o, w) = (&c.channels[0], &c.channels[1]);
            for i in 0..o.len() {
                assert!((-1e-6..=1.0001).contains(&f64::from(o[i])), "{}", t.text);
                assert!((-1.0001..=1.0001).contains(&f64::from(w[i])), "{}", t.text);
                assert!(!c.channels[2][i].is_nan() && !c.channels[3][i].is_nan());
                max_open = max_open.max(f64::from(o[i]));
                if i > 0 {
                    worst_step = worst_step.max(f64::from((o[i] - o[i - 1]).abs()));
                }
            }
            assert!(
                f64::from(o[0]) <= 1e-6 && f64::from(o[o.len() - 1]) <= 1e-6,
                "starts and ends at rest"
            );
            for p in &t.phones {
                let d = p.t1_ms - p.t0_ms;
                if matches!(p.sym.as_str(), "p" | "b" | "m") {
                    worst_shut =
                        worst_shut.max(sample_curve(o, (p.t0_ms + (d * 0.4).min(18.0)) / 1000.0));
                }
                if matches!(p.sym.as_str(), "f" | "v") && d >= 50.0 {
                    ff_tuck =
                        ff_tuck.min(sample_curve(&c.channels[2], (p.t0_ms + p.t1_ms) / 2000.0));
                }
            }
        }
        assert!(worst_shut < 0.001, "every closure is shut: {worst_shut}");
        assert!(worst_step < 0.3, "the mouth never jumps: {worst_step}");
        assert!(max_open > 0.6, "the mouth opens properly: {max_open}");
        assert!(
            ff_tuck > 0.6,
            "f and v bring the teeth onto the lip: {ff_tuck}"
        );
    }

    #[test]
    fn times_out_of_order_and_tracks_without_sounds_never_panic() {
        let t = parse_track(r#"{"dur":200,"phones":[["a",-50,-10],["m",150,90],["zz",300,400]],"accents":[[-500],[9000]],"env":{"levels":"ff"}}"#).unwrap();
        let c = build_curves(&t, &MouthRig::mira(), &Tune::default());
        assert!((21..=22).contains(&c.n));
        assert!(c.channels.iter().flatten().all(|v| v.is_finite()));
        let empty = build_curves(
            &parse_track(r#"{"dur":1}"#).unwrap(),
            &MouthRig::basic(),
            &Tune::default(),
        );
        assert_eq!(empty.n, 2);
        assert_eq!(sample_curve(&[], 1.0), 0.0);
        assert_eq!(sample_curve(&[0.5], f64::NAN), 0.5);
        assert!(near(sample_curve(&[0.0, 1.0], 0.005), 0.5));
    }

    #[test]
    fn js_rounding_goes_half_up() {
        assert_eq!(js_round(0.499_999_999_999_999_94), 0.0);
        assert_eq!(js_round(2.5), 3.0);
        assert_eq!(js_round(-2.5), -2.0);
        assert!(js_round(-0.5) >= 0.0);
    }

    // ── estimates and captions ──

    #[test]
    fn an_estimate_has_words_in_order_and_known_sounds() {
        let e = estimate_track(HELLO);
        let len = u32_of(utf16(HELLO).len());
        assert_eq!(e.words.len(), 11);
        for (i, w) in e.words.iter().enumerate() {
            assert!(w.c0 < w.c1 && w.c1 <= len && w.t0_ms <= w.t1_ms);
            assert!(i == 0 || w.t0_ms >= e.words[i - 1].t1_ms);
        }
        assert!(e.phones.iter().all(|p| phone(&p.sym).is_some()));
        assert!(e.dur_ms > 43.0 * 68.0, "sentences add pauses");
        assert_eq!(e.dur_ms, 5044.0);
        let want = [
            (0, 5, 50.0, 390.0),
            (7, 10, 675.0, 831.0),
            (11, 15, 876.0, 1148.0),
            (17, 23, 1613.0, 1973.0),
            (24, 26, 2018.0, 2154.0),
            (27, 31, 2199.0, 2471.0),
            (32, 36, 2516.0, 2788.0),
            (37, 42, 2833.0, 3173.0),
            (44, 48, 3638.0, 3910.0),
            (49, 53, 3955.0, 4227.0),
            (54, 58, 4272.0, 4544.0),
        ];
        assert_eq!(e.words.iter().map(words4).collect::<Vec<_>>(), want);
        assert_eq!(e.phones.len(), 36);
        let first: Vec<(&str, f64, f64, u8)> = e.phones[..7]
            .iter()
            .map(|p| (p.sym.as_str(), p.t0_ms, p.t1_ms, p.stress))
            .collect();
        assert_eq!(
            first,
            [
                ("h", 50.0, 118.0, 0),
                ("ɛ", 118.0, 186.0, 2),
                ("l", 186.0, 254.0, 0),
                ("l", 254.0, 322.0, 0),
                ("ɑ", 322.0, 390.0, 0),
                ("ɪ", 675.0, 743.0, 2),
                ("m", 763.0, 831.0, 0),
            ]
        );
        let two = estimate_track("Hello there. How are you?");
        assert_eq!(two.dur_ms, 2442.0);
        assert_eq!(
            two.words.iter().map(words4).collect::<Vec<_>>(),
            [
                (0, 5, 50.0, 390.0),
                (6, 11, 435.0, 775.0),
                (13, 16, 1240.0, 1444.0),
                (17, 20, 1489.0, 1693.0),
                (21, 24, 1738.0, 1942.0),
            ]
        );
    }

    #[test]
    fn the_reveal_runs_to_the_end_of_the_word_and_its_marks() {
        assert_eq!(reveal_index(HELLO, 0), 6);
        let time = u32_of(utf16(&HELLO[..HELLO.rfind("time").unwrap()]).len());
        assert_eq!(reveal_index(HELLO, time), u32_of(utf16(HELLO).len()));
        assert_eq!(reveal_index("ab", 9), 2);
    }

    #[test]
    fn the_spoken_form_replaces_written_forms_and_maps_back() {
        let sp = spoken_form(
            "call or text 9-8-8 at any time",
            &[("9-8-8", "nine eight eight")],
        );
        assert_eq!(sp.text, "call or text nine eight eight at any time");
        assert_eq!(
            [13, 20, 29, 5].map(|i| to_caption(i, &sp.reps)),
            [13, 13, 18, 5]
        );
        assert_eq!(spoken("Open 24/7.", "en"), "Open twenty-four seven.");
        assert_eq!(
            spoken_form("x", &[("", "y")]).text,
            "x",
            "an empty written form is skipped"
        );
        let overlap = spoken_form("abc", &[("ab", "1"), ("bc", "2")]);
        assert_eq!((overlap.text.as_str(), overlap.reps.len()), ("1c", 1));
        let shorter = spoken_form("a twenty b", &[("twenty", "20")]);
        assert_eq!(shorter.text, "a 20 b");
        assert_eq!(to_caption(5, &shorter.reps), 9);
    }

    #[test]
    fn the_time_of_a_character_follows_its_word() {
        let e = estimate_track("Hello there.");
        assert!(near(time_of_char(&e, 0).unwrap(), 0.05));
        assert!(near(time_of_char(&e, 6).unwrap(), 0.435));
        assert!(near(
            time_of_char(&e, 8).unwrap(),
            (435.0 + 340.0 * 2.0 / 5.0) / 1000.0
        ));
        assert_eq!(time_of_char(&e, 12), None);
    }

    #[test]
    fn a_recorded_track_fits_a_caption_spaced_differently() {
        assert_eq!(line_key("  Hello,\u{a0}\n there.\u{feff}"), "Hello, there.");
        assert_eq!(
            line_key("a\u{85}b"),
            "a\u{85}b",
            "NEL is not JS white space"
        );
        let t = Track {
            text: "Hi there.".into(),
            dur_ms: 900.0,
            words: vec![
                Word {
                    c0: 0,
                    c1: 2,
                    t0_ms: 0.0,
                    t1_ms: 200.0,
                },
                Word {
                    c0: 3,
                    c1: 9,
                    t0_ms: 250.0,
                    t1_ms: 800.0,
                },
            ],
            ..Track::default()
        };
        let f = fit_caption(&t, "Hi   there.");
        assert_eq!(f.text, "Hi   there.");
        assert_eq!(
            f.words.iter().map(|w| (w.c0, w.c1)).collect::<Vec<_>>(),
            [(0, 2), (5, 11)]
        );
        assert_eq!(fit_caption(&t, "Hi there."), t);
        let odd = Track {
            words: vec![Word {
                c0: 40,
                c1: 0,
                t0_ms: 0.0,
                t1_ms: 1.0,
            }],
            ..t
        };
        assert_eq!(fit_caption(&odd, "Hi").words.len(), 1);
    }

    // ── the line ──

    fn every_20_ms(mut each: impl FnMut(f64, f64)) {
        let mut t = 0.0;
        while t < 4.0 {
            each(t, 1000.0 + t);
            t += 0.02;
        }
    }

    #[test]
    fn a_silent_line_reveals_each_word_on_time_and_ends_by_itself() {
        let caption = "Hello there. How are you?";
        let mut line = Line::new(caption, MouthRig::mira(), false);
        line.add_part(&estimate_track(caption), 1000.0 + 0.05);
        line.set_complete();
        let (mut words, mut sentences, mut ends, mut chars) = (vec![], vec![], vec![], vec![]);
        every_20_ms(|t, now| {
            let f = line.frame(now, now, false, FrameTiming::default());
            for e in &f.events {
                match *e {
                    LineEvent::Word {
                        index,
                        chars,
                        sentence_end,
                        ..
                    } => words.push((t, index, chars, sentence_end)),
                    LineEvent::Sentence => sentences.push(t),
                    LineEvent::End { ok } => ends.push((t, ok)),
                    LineEvent::Start => {}
                }
            }
            chars.push(f.chars);
        });
        let at: Vec<f64> = words.iter().map(|w| w.0).collect();
        for (a, b) in at.iter().zip([0.08, 0.48, 1.28, 1.52, 1.78]) {
            assert!((a - b).abs() < 1e-6, "{at:?}");
        }
        assert_eq!(
            words.iter().map(|w| (w.1, w.2)).collect::<Vec<_>>(),
            [(0, 5), (1, 12), (2, 16), (3, 20), (4, 25)]
        );
        assert_eq!(
            words.iter().map(|w| w.3).collect::<Vec<_>>(),
            [false, true, false, false, false]
        );
        assert_eq!(sentences.len(), 1);
        assert!((sentences[0] - 0.82).abs() < 1e-6);
        assert_eq!(ends.len(), 1);
        assert!((ends[0].0 - 2.48).abs() < 1e-6 && ends[0].1);
        assert!(
            chars.windows(2).all(|w| w[1] >= w[0]),
            "the caption never goes back"
        );
        assert_eq!(*chars.last().unwrap(), 25);
    }

    #[test]
    fn the_flat_silent_line_starts_reveals_and_ends() {
        let mut line = LipsyncLine::silent("Hello there. How are you?", "en");
        let (mut started, mut sentences, mut ended, mut opened) = (0, 0, vec![], 0.0_f64);
        let mut last = LipsyncFrame::default();
        every_20_ms(|t, now| {
            let f = line.frame(now);
            started += u32::from(f.started);
            sentences += f.sentences;
            if f.ended {
                ended.push((t, f.ok));
            }
            opened = opened.max(f.open);
            assert!(f.chars >= last.chars);
            assert!(!f.exact && !f.loading);
            last = f;
        });
        assert_eq!((started, sentences), (1, 1));
        assert_eq!(ended.len(), 1);
        assert!((ended[0].0 - 2.48).abs() < 1e-6 && ended[0].1);
        assert!(opened > 0.3, "the lips move: {opened}");
        assert_eq!(
            (last.active, last.chars, last.progress, last.open),
            (false, 25, 1.0, 0.0)
        );
        assert_eq!(line.learned_pace(), 1.0);
    }

    #[test]
    fn a_line_cut_short_ends_not_ok_and_rests() {
        let mut line = LipsyncLine::silent(HELLO, "en");
        line.frame(10.0);
        let mid = line.frame(11.0);
        assert!(mid.active && mid.chars > 0);
        line.stop();
        line.stop();
        let f = line.frame(11.02);
        assert!(f.ended && !f.ok && !f.active);
        assert_eq!(
            (f.open, f.chars),
            (0.0, mid.chars),
            "the caption keeps what was said"
        );
        let after = line.frame(11.04);
        assert!(!after.ended && !after.active);
    }

    #[test]
    fn nothing_to_say_ends_at_once() {
        for mut line in [
            LipsyncLine::silent(" \n", "en"),
            LipsyncLine::device("", "fr", 1.0),
            LipsyncLine::exact("  ", "en"),
        ] {
            let f = line.frame(5.0);
            assert!(f.ended && f.ok && !f.active && !f.started);
        }
    }

    // ── an exact line ──

    fn exact_track(caption: &str) -> Track {
        Track {
            estimated: false,
            voice: Some("june@1".into()),
            timing: Some(Timing::Model),
            ..estimate_track(caption)
        }
    }

    #[test]
    fn an_exact_line_runs_on_the_heard_clock_from_its_parts() {
        let caption = "Take your time.";
        let track = exact_track(caption);
        let dur = track.dur_ms / 1000.0;
        let mut line = LipsyncLine::exact(caption, "en");
        assert_eq!(line.spoken_form(), caption);
        let f = line.frame_heard(0.0);
        assert!(f.active && f.loading && !f.started && !f.exact);
        line.add_part(&track, 0.5, 0);
        let f = line.frame_heard(0.1);
        assert!(f.started && f.exact && !f.loading && f.active);
        assert!(
            f.open.abs() < 1e-9,
            "before the part is heard, the mouth rests"
        );
        let mut opened = false;
        let mut last = 0;
        let mut heard = 0.5;
        while heard < 0.5 + dur - 0.05 {
            let f = line.frame_heard(heard);
            opened |= f.open > 0.2;
            assert!(f.chars >= last && !f.ended);
            last = f.chars;
            heard += 1.0 / 60.0;
        }
        assert!(opened && last > 0);
        let held = line.frame_heard(0.5 + dur + 1.0);
        assert!(
            held.active && !held.ended,
            "not complete: the line waits for parts"
        );
        line.set_complete();
        let end = line.frame_heard(0.5 + dur + 1.1);
        assert!(end.ended && end.ok && !end.active);
        assert_eq!(end.chars, u32_of(caption.encode_utf16().count()));
        assert!(
            near(line.learned_pace(), 1.0),
            "an exact line learns no pace"
        );
    }

    #[test]
    fn an_exact_line_takes_parts_in_turn_and_draws_at_the_last_heard_time() {
        let caption = "One. Two three.";
        let mut a = exact_track("One.");
        a.words.truncate(1);
        a.text = caption.into();
        let mut b = exact_track(caption);
        b.words.remove(0);
        let mut line = LipsyncLine::exact(caption, "en");
        line.add_part(&a, 0.0, 0);
        line.add_part(&b, 0.25, 0);
        line.set_complete();
        let f = line.frame_heard(0.2);
        assert!(f.started && f.chars == 4);
        let g = line.frame_heard(0.3);
        assert_eq!(g.sentences, 1, "the next part ends the sentence");
        // `frame` draws an exact line where it was last heard, whatever the wall says.
        let h = line.frame(1_000.0);
        assert!(h.active && !h.ended && near(h.progress, g.progress));
        line.stop();
        let s = line.frame_heard(0.4);
        assert!(s.ended && !s.ok);
        line.add_part(&b, 0.5, 0);
        assert!(!line.frame_heard(0.6).active, "nothing after the end");
    }

    #[test]
    fn a_recorded_track_spaced_differently_is_fitted_to_the_line() {
        let mut line = LipsyncLine::exact("Take  your  time.", "en");
        line.add_part(&exact_track("Take your time."), 0.0, 0);
        line.set_complete();
        let mut chars = Vec::new();
        let mut heard = 0.0;
        while heard < 3.0 {
            chars.push(line.frame_heard(heard).chars);
            heard += 0.05;
        }
        assert!(
            chars.contains(&4) && chars.contains(&10),
            "each word revealed through its end in the line's own spacing: {chars:?}"
        );
        assert_eq!(chars.last(), Some(&17));
    }

    #[test]
    fn sentences_start_where_the_call_splits_a_reply() {
        assert_eq!(sentence_starts("Hello there. How are you?"), [0, 13]);
        assert_eq!(sentence_starts("One."), [0]);
        assert_eq!(sentence_starts(""), [0]);
        assert_eq!(sentence_starts("Ça va… Oui.\nEt toi ?"), [0, 7, 12]);
        assert_eq!(sentence_starts("Version 3.5 is out. Yes"), [0, 20]);
        // A sentence's track moves to its start; the whole line's stays put.
        let caption = "Hello there. Take  your time.";
        let b = exact_track("Take your time.");
        let placed = place_part(caption, &b, 1);
        let fitted = fit_caption(&b, "Take  your time.");
        assert_eq!(placed.words[0].c0, 13);
        assert_eq!(
            placed
                .words
                .iter()
                .map(|w| (w.c0, w.c1))
                .collect::<Vec<_>>(),
            fitted
                .words
                .iter()
                .map(|w| (w.c0 + 13, w.c1 + 13))
                .collect::<Vec<_>>()
        );
        assert_eq!(
            place_part(caption, &b, 9),
            placed,
            "past the last: the last"
        );
        let whole = exact_track("Hello there. Take your time.");
        assert_eq!(place_part(caption, &whole, 0), fit_caption(&whole, caption));
    }

    #[test]
    fn parts_are_only_for_an_exact_line() {
        let caption = "Hello there.";
        let mut silent = LipsyncLine::silent(caption, "en");
        let mut twin = LipsyncLine::silent(caption, "en");
        silent.add_part(&exact_track("Something else entirely."), 0.0, 0);
        silent.set_complete();
        for wall in [10.0, 10.2, 10.5, 12.0] {
            assert_eq!(silent.frame_heard(wall), twin.frame(wall));
        }
        let mut device = LipsyncLine::device(caption, "en", 1.0);
        device.add_part(&exact_track(caption), 0.0, 0);
        let f = device.frame(0.0);
        assert!(f.loading && !f.exact, "a device line waits for its voice");
    }

    #[test]
    fn exact_tracks_keep_their_voice_and_timing_through_json() {
        let t = exact_track("Hi.");
        let back = parse_track(&track_json(&t)).unwrap();
        assert_eq!(back, t);
        let mut odd = parse_track(r#"{"dur":100,"timing":"guess","voice":"june@1"}"#).unwrap();
        assert_eq!(odd.timing, None, "an unknown timing kind reads as none");
        assert_eq!(odd.voice.as_deref(), Some("june@1"));
        odd.voice = None;
        assert_eq!(odd, parse_track(r#"{"dur":100}"#).unwrap());
        for bad in [r#"{"dur":100,"voice":1}"#, r#"{"dur":100,"timing":true}"#] {
            assert!(parse_track(bad).is_err(), "{bad}");
        }
        assert_eq!(Timing::from_name("listened"), Some(Timing::Listened));
        assert_eq!(Timing::Model.as_str(), "model");
    }

    #[test]
    fn parts_follow_one_another_and_a_part_change_ends_a_sentence() {
        let caption = "One. Two three.";
        let mut line = Line::new(caption, MouthRig::mira(), true);
        let mut a = estimate_track("One.");
        a.words.truncate(1);
        let mut b = estimate_track(caption);
        b.words.remove(0);
        line.add_part(&a, 0.0);
        line.add_part(&b, 0.25);
        let f = line.frame(0.2, 0.2, false, FrameTiming::default()).clone();
        assert!(f.exact && f.events[0] == LineEvent::Start);
        assert!(matches!(
            f.events[1],
            LineEvent::Word {
                index: 0,
                part: 0,
                chars: 4,
                sentence_end: true,
                ..
            }
        ));
        let next = line.frame(0.3, 0.3, false, FrameTiming::default()).clone();
        assert_eq!(
            next.events,
            [LineEvent::Sentence],
            "the next part began before the sentence's last word ended"
        );
        let held = line.frame(9.0, 9.0, false, FrameTiming::default()).clone();
        assert!(
            held.active
                && !held
                    .events
                    .iter()
                    .any(|e| matches!(e, LineEvent::End { .. })),
            "not complete: the line waits"
        );
        assert_eq!(
            held.events.len(),
            2,
            "both words of the second part: {held:?}"
        );
        line.set_complete();
        let end = line.frame(9.1, 9.1, false, FrameTiming::default());
        assert_eq!(end.events, [LineEvent::End { ok: true }]);
        assert_eq!(end.chars, u32_of(caption.len()));
        let mut wait = Line::new("x", MouthRig::mira(), true);
        let f = wait.frame(0.0, 0.0, false, FrameTiming::default());
        assert!(f.active && f.loading);
    }

    // ── the device voice ──

    fn run(line: &mut LipsyncLine, from: f64, to: f64, mut each: impl FnMut(f64, &LipsyncFrame)) {
        let mut wall = from;
        while wall < to {
            let f = line.frame(wall);
            each(wall, &f);
            wall += 1.0 / 60.0;
        }
    }

    #[test]
    fn a_device_line_rests_until_the_voice_starts_then_learns_its_pace() {
        let mut line = LipsyncLine::device(HELLO, "en", 1.0);
        assert_eq!(line.spoken_form(), HELLO);
        let mut end = None;
        let mut held = false;
        run(&mut line, 10.0, 10.5, |_, f| {
            assert!(f.open == 0.0 && f.active);
        });
        line.on_voice_start(10.5);
        run(&mut line, 10.5, 16.5, |w, f| {
            if w > 15.7 {
                held |= f.open > 0.0 && f.chars == u32_of(HELLO.len());
            }
            assert!(!f.ended);
        });
        line.on_voice_end(16.5, true);
        run(&mut line, 16.5, 16.6, |w, f| {
            if f.ended {
                end = Some((w, f.ok));
            }
        });
        assert!(
            held,
            "the lips keep moving while the voice outlasts its estimate"
        );
        assert!(end.is_some_and(|(w, ok)| ok && w < 16.52), "{end:?}");
        let r = 6.0 / 5.044;
        assert!(
            near(line.learned_pace(), 1.0 + (r - 1.0) * 0.75),
            "{}",
            line.learned_pace()
        );
    }

    #[test]
    fn a_device_line_starts_with_its_voice_or_after_1_4_s_never_on_its_first_frame() {
        let mut line = LipsyncLine::device("Take your time.", "en", 1.0);
        let mut starts = 0;
        run(&mut line, 0.0, 0.5, |_, f| {
            assert!(
                f.active && f.loading && !f.started && f.open == 0.0,
                "{f:?}"
            );
        });
        line.on_voice_start(0.5);
        run(&mut line, 0.5, 0.6, |_, f| {
            assert!(!f.loading);
            starts += usize::from(f.started);
        });
        assert_eq!(starts, 1, "started once, with the voice");

        let mut passed_over = LipsyncLine::device("Take your time.", "en", 1.0);
        let mut first = None;
        run(&mut passed_over, 0.0, 2.0, |w, f| {
            if f.started {
                assert!(first.is_none(), "started once");
                first = Some(w);
            } else if first.is_none() {
                assert!(f.loading);
            }
        });
        assert!(first.is_some_and(|w| w > 1.4 && w < 1.45), "{first:?}");
    }

    #[test]
    fn a_voice_that_never_ends_is_given_up_on_without_learning() {
        let mut line = LipsyncLine::device(HELLO, "en", 1.1);
        line.frame(0.0);
        line.on_voice_start(0.1);
        let mut end = None;
        run(&mut line, 0.0, 20.0, |w, f| {
            if f.ended && end.is_none() {
                end = Some(w);
            }
        });
        let limit = 5.044 * 1.1 * 1.3 + 1.5;
        assert!(
            end.is_some_and(|w| (w - 0.1 - limit).abs() < 0.04),
            "{end:?} vs {limit}"
        );
        assert_eq!(line.learned_pace(), 1.1);
    }

    #[test]
    fn a_voice_that_never_starts_is_passed_over_after_1_4_s() {
        let mut line = LipsyncLine::device("Hello there. How are you?", "en", 1.3);
        let (mut first_move, mut end) = (None, None);
        run(&mut line, 0.0, 6.0, |w, f| {
            if f.open > 0.0 && first_move.is_none() {
                first_move = Some(w);
            }
            if f.ended {
                end = Some((w, f.ok));
            }
        });
        assert!(first_move.is_some_and(|w| w > 1.4), "{first_move:?}");
        assert!(
            end.is_some_and(|(w, ok)| ok && (w - (1.4 + 2.442)).abs() < 0.04),
            "{end:?}"
        );
        assert_eq!(
            line.learned_pace(),
            1.3,
            "nothing learned without the voice"
        );
    }

    #[test]
    fn the_clock_moves_to_a_word_only_when_far_off_and_maps_the_spoken_form() {
        let caption = "Call or text 9-8-8 at any time.";
        let sp = spoken_form(caption, say_as("en"));
        assert_eq!(sp.text, "Call or text nine eight eight at any time.");
        let est = estimate_track(caption);
        let mut c = DeviceClock::new(&est, sp.reps.clone(), 1.0);
        c.on_start(0.0);
        assert_eq!(c.time(0.0, false), 0.0);
        let at = u32_of(utf16("Call or text nine eight eight ").len());
        c.on_range(at);
        let kt = time_of_char(&est, to_caption(at, &sp.reps)).unwrap();
        assert!(near(c.time(0.0, false), kt), "snapped to the word");
        c.on_range(at);
        assert!(
            near(c.time(0.05, false), kt + 0.05),
            "already close: no snap; 50 ms per frame at most"
        );
        assert!(near(c.time(1.0, false), kt + 0.1));
        let mut d = DeviceClock::new(&est, sp.reps, 0.0);
        assert_eq!(d.pace(), 1.0, "a pace that is not positive is 1");
        d.on_start(0.0);
        d.time(0.0, false);
        d.on_range(1);
        assert_eq!(d.time(0.0, false), 0.0, "within 120 ms: not moved");
    }

    #[test]
    fn quiet_ends_a_device_line_and_a_late_start_restarts_the_estimate() {
        let est = estimate_track(HELLO);
        let mut c = DeviceClock::new(&est, Vec::new(), 1.0);
        c.on_start(0.0);
        let mut wall = 0.0;
        let mut out = 0.0;
        while out < est.dur_ms / 1000.0 + 1.0 && wall < 20.0 {
            wall += 0.02;
            out = c.time(wall, wall > 5.6);
        }
        assert!(
            near(out, 5.044 + 1.0) && (wall - 5.92).abs() < 0.03,
            "{wall}"
        );
        assert!(!c.holds());
        assert!(
            (c.pace() - (1.0 + ((wall - 0.32) / 5.044 - 1.0) * 0.75)).abs() < 0.01,
            "{}",
            c.pace()
        );
        let mut late = DeviceClock::new(&est, Vec::new(), 1.0);
        late.time(0.0, false);
        assert_eq!(late.time(1.0, false), -1.0);
        assert!(
            near(late.time(1.42, false), 0.05),
            "given up on after 1.4 s (50 ms a frame at most)"
        );
        late.time(1.44, false);
        late.on_start(1.45);
        assert!(
            near(late.time(1.46, false), 0.02),
            "a late start restarts from the top, at rate 1"
        );
        late.on_silenced();
        late.on_end(2.0);
        assert!(late.holds());
    }

    #[test]
    fn the_device_lines_frame_follows_the_estimate_with_the_display_lead() {
        let mut line = LipsyncLine::device("Hello there.", "en", 1.0);
        line.frame(0.0);
        line.on_voice_start(0.0);
        let mut f = LipsyncFrame::default();
        let mut wall = 0.0;
        while wall < 0.035 {
            wall += 0.01;
            f = line.frame(wall);
        }
        assert_eq!(f.chars, 5, "word 0 (at 50 ms) is revealed 20 ms early");
        assert!(f.progress > 0.0 && !f.started);
    }

    // ── where this differs from the prototype ──

    #[test]
    fn french_words_with_accents_are_words() {
        let e = estimate_track("Ça va très bien, merci.");
        assert_eq!(
            e.words.iter().map(|w| (w.c0, w.c1)).collect::<Vec<_>>(),
            [(0, 2), (3, 5), (6, 10), (11, 15), (17, 22)]
        );
        assert_eq!(e.phones[0].sym, "s", "ç sounds as s");
        let ete = estimate_track("Été");
        assert_eq!(
            ete.words.iter().map(|w| (w.c0, w.c1)).collect::<Vec<_>>(),
            [(0, 3)]
        );
        assert_eq!(
            ete.phones
                .iter()
                .map(|p| p.sym.as_str())
                .collect::<Vec<_>>(),
            ["ɛ", "t", "ɛ"],
            "é is never silent"
        );
        let decomposed = estimate_track("e\u{301}te\u{301}");
        assert_eq!(
            decomposed
                .words
                .iter()
                .map(|w| (w.c0, w.c1))
                .collect::<Vec<_>>(),
            [(0, 5)]
        );
        assert_eq!(decomposed.phones.len(), 3);
        assert_eq!(
            decomposed.dur_ms, ete.dur_ms,
            "a combining mark takes no time"
        );
        let greek = estimate_track("καλή μέρα");
        assert_eq!(greek.words.len(), 2);
        assert!(
            greek.phones.is_empty(),
            "another script keeps its words but sets no shape"
        );
        assert_eq!(estimate_track("cafe").words, estimate_track("Cafe").words);
    }

    #[test]
    fn french_spacing_does_not_cut_a_word_or_a_sentence() {
        let q = "Ça va ? Oui, très bien.";
        assert_eq!(
            reveal_index(q, 3),
            7,
            "the ? after a space is revealed with its word"
        );
        assert_eq!(reveal_index("« Bonjour » dit-elle.", 0), 11);
        assert_eq!(reveal_index("Hello there.", 0), 5, "English is unchanged");
        let mut line = LipsyncLine::silent(q, "fr");
        let mut sentences = 0;
        every_20_ms(|_, now| sentences += line.frame(now).sentences);
        assert_eq!(sentences, 1, "the question ends a sentence");
        assert!(ends_sentence(&utf16("non. »")));
        assert!(ends_sentence(&utf16("fini.’")));
        assert!(ends_sentence(&utf16("done.\"")));
        assert!(!ends_sentence(&utf16("done.\")")));
        assert!(!ends_sentence(&utf16("pas »")));
    }

    #[test]
    fn say_as_is_per_language() {
        assert_eq!(
            spoken("Appelle le 9-8-8, 24/7.", "fr"),
            "Appelle le neuf, huit, huit, 24 heures sur 24, 7 jours sur 7."
        );
        assert_eq!(
            spoken("Call 9-8-8, 24/7.", "en"),
            "Call nine eight eight, twenty-four seven."
        );
        assert_eq!(say_as("fr-CA"), say_as("fr"));
        assert_eq!(say_as("FR"), say_as("fr"));
        assert_eq!(say_as("fry"), say_as("en"));
        assert_eq!(say_as(""), say_as("en"));
        let line = LipsyncLine::device("Le 9-8-8.", "fr", 1.0);
        assert_eq!(line.spoken_form(), "Le neuf, huit, huit.");
    }

    #[test]
    fn the_pace_is_measured_to_the_voices_own_end() {
        let mut line = LipsyncLine::device(HELLO, "en", 1.0);
        line.frame(0.0);
        line.on_voice_start(0.0);
        line.frame(0.01);
        line.on_voice_end(5.5, true);
        let f = line.frame(9.0);
        assert!(f.ended && f.ok);
        assert!(near(line.learned_pace(), 1.0 + (5.5 / 5.044 - 1.0) * 0.75));
    }

    // ── decoder alignment ──

    fn synth(levels: &[u8], sr: u32, pad: usize) -> Vec<f32> {
        let hop = usize::try_from(sr / 100).unwrap();
        let mut out = vec![0.0_f32; pad];
        for (k, &d) in levels.iter().enumerate() {
            let rms = 10_f64.powf((f64::from(d) * 3.6 - 60.0) / 20.0);
            for i in 0..hop {
                let t = f64_of(k * hop + i) / f64::from(sr);
                out.push(f32_of(
                    rms * 2_f64.sqrt() * (t * 400.0 * std::f64::consts::TAU).sin(),
                ));
            }
        }
        out
    }

    #[test]
    fn alignment_finds_the_decoders_padding() {
        let fx: Fixture = serde_json::from_str(CURVES).unwrap();
        let track = track_from_value(&fx.lines[1].track).unwrap();
        let levels = &track.env.as_ref().unwrap().levels;
        for sr in [24_000, 44_100, 48_000] {
            let pad = idx(js_round(0.046 * f64::from(sr)));
            assert!(
                (align_skew(&synth(levels, sr, pad), sr, &track) - 0.046).abs() <= 0.0015,
                "{sr}"
            );
            assert!(
                align_skew(&synth(levels, sr, 0), sr, &track).abs() <= 0.0015,
                "{sr}"
            );
        }
        let short = Track {
            env: None,
            onset_ms: Some(10.0),
            ..track
        };
        let pcm = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0];
        assert!(near(onset_skew(&pcm, 400, Some(10.0)), 0.01));
        assert!(near(align_skew(&pcm, 400, &short), 0.01));
        assert_eq!(
            onset_skew(&pcm, 40, Some(10.0)),
            0.0,
            "over 120 ms is not padding"
        );
        assert_eq!(onset_skew(&[0.0; 4], 400, Some(10.0)), 0.0);
        assert_eq!(onset_skew(&pcm, 400, None), 0.0);
    }
}
