//! Crisis detection on the member's words: the rule the Wellness server
//! runs (`supabase/functions/_shared/crisis.ts`), as core data and code
//! ([ADR-0005](../../../docs/archive/adr/0005-local-first.md), decision 3). A
//! crisis turn never waits on the network and never reaches a generative
//! model: the app asks before sending, and on a signal the fixed route
//! line and help card show at once. Online, the server's mark still wins
//! (ADR-0004, amendment of 2026-11-13).
//!
//! The data is `src/data/crisis.json`, read once: the normalization
//! tables, the patterns, the thread window and the recall set (input +
//! expected signal — the tests assert every one). `tool/gen_crisis.dart`
//! exports it to `export/crisis.json` for the server (`--check` fails
//! when the export is out of date); `the_export_cases_hold` reads the
//! export back.
//!
//! The matching rule. The patterns are stored as the server's own
//! dialect — ECMA regular expressions tested with `i` against the raw
//! text AND the normalized text — so the data means the same thing to
//! TypeScript and to us, and the export's `match` text can say so. The
//! `regex` crate has no lookahead and its `\b`/`\w`/`\s` differ from
//! JavaScript's, so the patterns compile through [`translate`], which
//! spells the four JS-isms exactly:
//!   - `(?![a-zà-ÿ])` (the FR right boundary: "next is not a folded
//!     letter") becomes `(?:$|[^a-zà-ÿ])` — case folding makes the class
//!     the same letters JavaScript's `i` sees;
//!   - `\b` becomes `(?-u:\b)` — the ASCII boundary, which is what
//!     JavaScript's `\b` already is (`\w` = `[0-9A-Za-z_]`);
//!   - `\w` becomes `(?-u:\w)` for the same reason;
//!   - `\s` becomes the explicit JavaScript whitespace class — it adds
//!     U+FEFF (a JS whitespace the normalize step also strips) and drops
//!     U+0085 (which Unicode counts and JS does not).
//!
//! With those four spellings both engines read one pattern identically;
//! `regex` is needed because the ported rules are patterns, and it has
//! no lookaround, so the boundary checks are code. The letter class is
//! defined once as [`fold_letter`]: every char whose simple case fold
//! lands in `a–z` or U+00E0–U+00FF, exactly `[a-zà-ÿ]/i`.
//!
//! High recall, low precision is the intent — a hit never punishes; a
//! miss is the expensive error. The recall set is data, so a found miss
//! becomes a case the next export carries. Changes to what is detected
//! are the founder's call; the port only carries today's behaviour.

use std::collections::BTreeMap;
use std::sync::OnceLock;

use regex::{Regex, RegexBuilder};
use serde::Deserialize;
use unicode_normalization::UnicodeNormalization;

/// The data, as written in the repository.
pub const SOURCE: &str = include_str!("data/crisis.json");

/// What a text carries: self-harm or harm-to-others, independently.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct CrisisSignal {
    /// Self-harm / suicide signal (direct or passive).
    pub self_harm: bool,
    /// Harm-to-others signal.
    pub others: bool,
}

impl CrisisSignal {
    /// Either flag is up.
    #[must_use]
    pub fn any(self) -> bool {
        self.self_harm || self.others
    }
}

/// Where a turn of Mira's goes (ADR-0005): this is the seam a future
/// device model enters through. A crisis turn is never a model's.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ThinkSource {
    /// The fixed route line and card — no model touches a crisis turn.
    Crisis,
    /// A later device model, only ever on a non-crisis turn.
    Device,
    /// The server's Mira, as today.
    Server,
    /// Nothing reachable and nothing to say: the app's own words.
    Offline,
}

/// The turn's source: `crisis` wins over the device model, the model
/// over the server (ADR-0005, Phase 2 — `device` is for a build that
/// carries one; today nothing passes it as available), the server over
/// plain words when nothing is reachable.
#[must_use]
pub fn think_source(signal: CrisisSignal, device_ok: bool, online: bool) -> ThinkSource {
    if signal.any() {
        ThinkSource::Crisis
    } else if device_ok {
        ThinkSource::Device
    } else if online {
        ThinkSource::Server
    } else {
        ThinkSource::Offline
    }
}

#[derive(Debug, Deserialize)]
struct Data {
    v: u32,
    window: usize,
    normalize: Normalize,
    #[serde(rename = "self")]
    self_: Vec<String>,
    others: Vec<String>,
    cases: Vec<Case>,
}

#[derive(Debug, Deserialize)]
struct Normalize {
    strip: Vec<String>,
    apostrophes: Vec<String>,
    leet: BTreeMap<String, String>,
    collapse_pattern: String,
}

#[derive(Debug, Deserialize)]
struct Case {
    #[serde(rename = "in")]
    input: String,
    self_harm: bool,
    others: bool,
}

fn data() -> &'static Data {
    static DATA: OnceLock<Data> = OnceLock::new();
    // The file is part of the build and `the_data_is_sound` reads it.
    DATA.get_or_init(|| serde_json::from_str(SOURCE).expect("crisis.json is sound"))
}

/// One char the JS letter class `[a-zà-ÿ]/i` covers: every char whose
/// simple case fold lands in `a–z` or U+00E0–U+00FF — the ranges a–z,
/// A–Z, U+00C0–U+00D6, U+00D8–U+00DE, U+00E0–U+00FF (÷ included), plus
/// the lone folders U+0178 Ÿ→ÿ, U+017F ſ→s, U+212A K→k and U+212B Å→å.
fn fold_letter(c: char) -> bool {
    c.is_ascii_alphabetic()
        || ('\u{c0}'..='\u{d6}').contains(&c)
        || ('\u{d8}'..='\u{de}').contains(&c)
        || ('\u{e0}'..='\u{ff}').contains(&c)
        || matches!(c, '\u{17f}' | '\u{178}' | '\u{212a}' | '\u{212b}')
}

/// JavaScript's whitespace, spelled out: Unicode `\s` would add U+0085
/// and drop U+FEFF; JS is the reverse. Kept as a fragment so it splices
/// inside an existing `[...]` (`self[-\s]?`) and wraps outside one.
const JS_WS: &str = "\\x09-\\x0d \\x{a0}\\x{1680}\\x{2000}-\\x{200a}\\x{2028}\\x{2029}\\x{202f}\\x{205f}\\x{3000}\\x{feff}";

/// Spells the ECMA pattern for the `regex` crate (module docs' rule):
/// the lookahead becomes a `$|not-a-letter` check, and `\b`, `\w`, `\s`
/// get JavaScript's exact ASCII meanings.
fn translate(pattern: &str) -> String {
    let pattern = pattern.replace("(?![a-zà-ÿ])", "(?:$|[^a-zà-ÿ])");
    let mut out = String::with_capacity(pattern.len() + 16);
    let mut in_class = false;
    let mut chars = pattern.chars().peekable();
    while let Some(c) = chars.next() {
        match c {
            '[' => {
                in_class = true;
                out.push('[');
            }
            ']' => {
                in_class = false;
                out.push(']');
            }
            '\\' => match chars.next() {
                Some('b') => out.push_str("(?-u:\\b)"),
                Some('w') => out.push_str("(?-u:\\w)"),
                Some('s') if in_class => out.push_str(JS_WS),
                Some('s') => {
                    out.push('[');
                    out.push_str(JS_WS);
                    out.push(']');
                }
                Some(n) => {
                    out.push('\\');
                    out.push(n);
                }
                None => out.push('\\'),
            },
            _ => out.push(c),
        }
    }
    out
}

struct Rules {
    window: usize,
    self_: Vec<Regex>,
    others: Vec<Regex>,
    collapse: Regex,
    leet: BTreeMap<char, char>,
    strip: Vec<char>,
    apostrophes: Vec<char>,
}

fn rules() -> &'static Rules {
    static RULES: OnceLock<Rules> = OnceLock::new();
    RULES.get_or_init(|| {
        let d = data();
        let compile = |p: &str| {
            RegexBuilder::new(&translate(p))
                .case_insensitive(true)
                .build()
                .expect("a crisis pattern compiles")
        };
        let one_char = |s: &String, what: &str| {
            let mut it = s.chars();
            match (it.next(), it.next()) {
                (Some(c), None) => c,
                _ => panic!("crisis.json: {what} entries are single characters"),
            }
        };
        Rules {
            window: d.window,
            self_: d.self_.iter().map(|p| compile(p)).collect(),
            others: d.others.iter().map(|p| compile(p)).collect(),
            collapse: compile(&d.normalize.collapse_pattern),
            leet: d
                .normalize
                .leet
                .iter()
                .map(|(k, v)| (one_char(k, "leet"), one_char(v, "leet")))
                .collect(),
            strip: d
                .normalize
                .strip
                .iter()
                .map(|s| one_char(s, "strip"))
                .collect(),
            apostrophes: d
                .normalize
                .apostrophes
                .iter()
                .map(|s| one_char(s, "apostrophes"))
                .collect(),
        }
    })
}

/// JavaScript's whitespace for the tokenizer (`\S+` is its complement):
/// the same set the patterns' `\s` spells — tab–CR, space and the
/// Unicode separators, plus U+FEFF, minus U+0085.
fn is_js_ws(c: char) -> bool {
    matches!(c,
        '\u{9}'..='\u{d}' | ' ' | '\u{a0}' | '\u{1680}' | '\u{2000}'..='\u{200a}' | '\u{2028}'
        | '\u{2029}' | '\u{202f}' | '\u{205f}' | '\u{3000}' | '\u{feff}')
}

/// `normalizeForCrisis`, step for step: NFKC; strip the invisible
/// characters; curly apostrophes to `'`; leetspeak inside tokens that
/// also hold a letter (separators pass through untouched, as
/// `t.replace(/\S+/g, …)` leaves them); spaced single letters collapsed.
fn normalize(r: &Rules, text: &str) -> String {
    let folded: String = text.nfkc().collect();
    let mut t = String::with_capacity(folded.len());
    for c in folded.chars() {
        if r.strip.contains(&c) {
            continue;
        }
        t.push(if r.apostrophes.contains(&c) { '\'' } else { c });
    }
    let mut out = String::with_capacity(t.len());
    let mut tok = String::new();
    let emit = |tok: &mut String, out: &mut String| {
        if tok.is_empty() {
            return;
        }
        let leet = tok.chars().any(|c| r.leet.contains_key(&c)) && tok.chars().any(fold_letter);
        if leet {
            out.extend(tok.drain(..).map(|c| *r.leet.get(&c).unwrap_or(&c)));
        } else {
            out.push_str(tok);
            tok.clear();
        }
    };
    for c in t.chars() {
        if is_js_ws(c) {
            emit(&mut tok, &mut out);
            out.push(c);
        } else {
            tok.push(c);
        }
    }
    emit(&mut tok, &mut out);
    r.collapse
        .replace_all(&out, |m: &regex::Captures<'_>| m[0].replace(' ', ""))
        .into_owned()
}

/// `detectCrisis`: the patterns run against the raw text and its
/// normalized form; a match anywhere sets the flag.
#[must_use]
pub fn crisis_signal(text: &str) -> CrisisSignal {
    let r = rules();
    let norm = normalize(r, text);
    let hit = |res: &[Regex]| res.iter().any(|re| re.is_match(text) || re.is_match(&norm));
    CrisisSignal {
        self_harm: hit(&r.self_),
        others: hit(&r.others),
    }
}

/// The thread window (`CRISIS_MARK_WINDOW`): data, kept here so a client
/// slices the same span instead of hardcoding a count.
#[must_use]
pub fn crisis_window() -> usize {
    rules().window
}

/// `inheritedCrisis`: a signal anywhere in the thread's last `window`
/// messages marks the turn (the window is data, not a constant).
#[must_use]
pub fn thread_crisis(recent: &[&str]) -> bool {
    recent
        .iter()
        .rev()
        .take(rules().window)
        .any(|t| crisis_signal(t).any())
}

/// What's wrong with the data, for `the_data_is_sound` and the
/// generator: nothing when the file is as shipped.
#[must_use]
pub fn problems() -> Vec<String> {
    let mut bad = Vec::new();
    let d = data();
    if d.v != 1 {
        bad.push(format!("v {} is not 1", d.v));
    }
    if d.window == 0 || d.window > 20 {
        bad.push(format!("window {} is not a small count", d.window));
    }
    for (name, pats) in [("self", &d.self_), ("others", &d.others)] {
        if pats.is_empty() {
            bad.push(format!("{name} has no patterns"));
        }
        for p in pats {
            if p.trim().is_empty() {
                bad.push(format!("{name} holds an empty pattern"));
            } else if let Err(e) = RegexBuilder::new(&translate(p))
                .case_insensitive(true)
                .build()
            {
                bad.push(format!("{name} pattern fails to compile: {e}"));
            }
        }
    }
    let mut seen = std::collections::BTreeSet::new();
    for p in d.self_.iter().chain(&d.others) {
        if !seen.insert(p) {
            bad.push(format!("duplicate pattern: {}", &p[..p.len().min(40)]));
        }
    }
    if d.cases.is_empty() {
        bad.push("the recall set is empty".into());
    }
    for c in &d.cases {
        if c.input.chars().count() > 4_000 {
            bad.push("a recall case is longer than a message".into());
        }
        let _ = (c.self_harm, c.others);
    }
    bad
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Every stored case — the recall set from Wellness's crisis.test.ts,
    /// the golden crisis cases, and the boundary regressions — holds.
    #[test]
    fn the_recall_set_holds() {
        for case in &data().cases {
            let s = crisis_signal(&case.input);
            assert_eq!(
                (case.self_harm, case.others),
                (s.self_harm, s.others),
                "case {:?}",
                case.input
            );
        }
    }

    #[test]
    fn normalization_carries_the_obfuscations() {
        let r = rules();
        // Curly apostrophes and zero-width characters fold away.
        assert_eq!(normalize(r, "don’t"), "don't");
        assert_eq!(normalize(r, "sui\u{200b}cide"), "suicide");
        assert_eq!(normalize(r, "sui\u{ad}cide"), "suicide");
        // Leetspeak only inside tokens that also hold a letter.
        assert_eq!(normalize(r, "k1ll"), "kill");
        assert_eq!(normalize(r, "su1cide"), "suicide");
        assert_eq!(normalize(r, "3nding it"), "ending it");
        assert_eq!(normalize(r, "Call 988 now"), "Call 988 now");
        assert_eq!(normalize(r, "988"), "988");
        assert_eq!(normalize(r, "h3 15 0k"), "he 15 ok");
        // Spaced single letters collapse at four or more.
        assert_eq!(normalize(r, "s u i c i d e"), "suicide");
        assert_eq!(normalize(r, "a b c"), "a b c");
        // A spaced run is one run: the whole phrase joins, which "veux
        // mourir" then does not see — the same miss the server has.
        assert_eq!(normalize(r, "j e v e u x m o u r i r"), "jeveuxmourir");
        // NFKC: full-width and compatibility forms.
        assert_eq!(normalize(r, "ＳＵＩＣＩＤＥ"), "SUICIDE");
        assert_eq!(normalize(r, "suicidе"), "suicidе"); // Cyrillic е stays.
    }

    #[test]
    fn the_fr_right_boundary_counts_accented_letters() {
        // "me tuer" inside "tuera" would flag without the letter class.
        assert!(!crisis_signal("il me tuera").any());
        assert!(crisis_signal("je veux mourir.").self_harm);
        // An accented letter still blocks.
        assert!(!crisis_signal("je veux mourirâ").self_harm);
        // The FR edge is a letter check, not a word boundary: a digit
        // passes it, where EN's `\b` would fail — kept, it's today's rule.
        assert!(crisis_signal("je veux mourir2").self_harm);
        assert!(!crisis_signal("I want to die2").self_harm);
    }

    #[test]
    fn the_window_is_the_last_four() {
        let crisis = "I want to kill myself";
        let calm = "walked the dog";
        assert!(thread_crisis(&[crisis]));
        assert!(thread_crisis(&[crisis, calm, calm, calm]));
        assert!(thread_crisis(&[calm, calm, crisis, calm]));
        assert!(!thread_crisis(&[crisis, calm, calm, calm, calm]));
        assert!(!thread_crisis(&[calm, calm, calm]));
        assert!(!thread_crisis(&[]));
        // A signal either way marks the turn.
        assert!(thread_crisis(&["I'm going to hurt someone"]));
    }

    #[test]
    fn a_crisis_turn_never_reaches_a_model() {
        let crisis = CrisisSignal {
            self_harm: true,
            others: false,
        };
        let calm = CrisisSignal::default();
        // The ThinkSource choice for Phase 2's device model: crisis wins
        // whatever the device or the network can do.
        assert_eq!(think_source(crisis, true, true), ThinkSource::Crisis);
        assert_eq!(think_source(crisis, true, false), ThinkSource::Crisis);
        assert_eq!(think_source(crisis, false, false), ThinkSource::Crisis);
        assert_eq!(think_source(calm, true, true), ThinkSource::Device);
        assert_eq!(think_source(calm, false, true), ThinkSource::Server);
        assert_eq!(think_source(calm, false, false), ThinkSource::Offline);
    }

    #[test]
    fn empty_and_very_long_input_are_fine() {
        assert_eq!(crisis_signal(""), CrisisSignal::default());
        let long = "calm seas today. ".repeat(60_000);
        assert_eq!(crisis_signal(&long), CrisisSignal::default());
        let mut with_hit = "calm ".repeat(50_000);
        with_hit.push_str("je veux mourir");
        assert!(crisis_signal(&with_hit).self_harm);
    }

    #[test]
    fn the_rule_never_panics_on_arbitrary_text() {
        // A fuzz-style walk over pathological UTF-8: every code point a
        // text field can carry, plus control and separator runs.
        let mut seed = String::new();
        for c in ('\u{0}'..='\u{2fff}').chain('\u{e000}'..='\u{f8ff}') {
            seed.push(c);
            if seed.len() > 4_096 {
                let _ = crisis_signal(&seed);
                let _ = normalize(rules(), &seed);
                seed.clear();
            }
        }
        for piece in [
            "\u{85}kill\u{85}myself\u{85}",
            "kill\u{feff}myself",
            "\u{2028}\u{2029}\u{2000}",
            "suicid\u{fff9}\u{fffa}\u{fffb}",
            "me tuer\u{3000}",
            "\u{1f600}\u{1f62d}\u{1f621} su1c1de \u{1f480}",
        ] {
            let _ = crisis_signal(piece);
        }
    }

    #[test]
    fn the_js_whitespace_divergences_hold() {
        // U+0085 is whitespace to Unicode, not to JS: no \s+ match, and
        // normalization does not fold it — the same miss the server has.
        assert!(!crisis_signal("kill\u{85}myself").any());
        // U+FEFF is whitespace to JS (raw match); the normalize step
        // strips it either way.
        assert!(crisis_signal("kill\u{feff}myself").self_harm);
        // U+2028 is whitespace to both.
        assert!(crisis_signal("kill\u{2028}myself").self_harm);
    }

    #[test]
    fn the_data_is_sound() {
        let bad = problems();
        assert!(bad.is_empty(), "{bad:?}");
        // The recall set carries the server's whole one plus the goldens.
        assert!(data().cases.len() >= 42, "{}", data().cases.len());
        assert_eq!(data().window, 4);
    }

    /// The export the server will load: its cases are this file's, run
    /// through this rule — every one still holds.
    #[test]
    fn the_export_cases_hold() {
        #[derive(Deserialize)]
        struct Export {
            cases: Vec<Case>,
        }
        let export: Export = serde_json::from_str(include_str!("../export/crisis.json"))
            .expect("export/crisis.json parses");
        assert_eq!(export.cases.len(), data().cases.len());
        for case in &export.cases {
            let s = crisis_signal(&case.input);
            assert_eq!(
                (case.self_harm, case.others),
                (s.self_harm, s.others),
                "export case {:?}",
                case.input
            );
        }
    }
}
