//! How Mira says words, in English and French: data the core owns
//! ([ADR-0004](../../../docs/archive/adr/0004-voice-sources.md), decision 7), so
//! the platform voice, the server's June and a later June on the device
//! say "Mira" and 9-8-8 the same way.
//!
//! The data is `src/data/pronunciation.json`, edited by hand and read
//! once. `tool/gen_pronunciation.dart` exports it, per language, to
//! `export/pronunciation.json` for the server (`--check` fails when the
//! export is out of date). Three kinds, each an entry in both languages:
//! - **say as** ([`say_as`]): written forms said in words (`9-8-8`). Every
//!   voice is given the said form ([`crate::lipsync::spoken_form`]);
//!   captions keep the written one;
//! - **respellings** ([`respellings`]): words a generated voice gets wrong
//!   from their spelling, spelled as said. Only a generated voice is
//!   given them, never the captions;
//! - **the lexicon** ([`lexicon`]): words with their sounds in IPA, for a
//!   track builder that times phones.
//!
//! No espeak-ng (GPLv3) anywhere: nothing here is derived from it.

use std::sync::OnceLock;

use serde::Deserialize;

/// The data, as written in the repository.
pub const SOURCE: &str = include_str!("data/pronunciation.json");

#[derive(Debug, Deserialize)]
struct Data {
    v: u32,
    say_as: Section<SayAs>,
    respell: Section<Respell>,
    lexicon: Section<Lexeme>,
}

#[derive(Debug, Deserialize)]
struct Section<T> {
    entries: Vec<T>,
}

#[derive(Debug, Deserialize)]
struct SayAs {
    written: String,
    en: String,
    fr: String,
}

#[derive(Debug, Deserialize)]
struct Respell {
    word: String,
    en: Option<String>,
    fr: Option<String>,
}

#[derive(Debug, Deserialize)]
struct Lexeme {
    word: String,
    en: String,
    fr: String,
}

type Pairs = Vec<(&'static str, &'static str)>;

struct Tables {
    say_as: [Pairs; 2],
    respell: [Pairs; 2],
    lexicon: [Pairs; 2],
}

fn data() -> &'static Data {
    static DATA: OnceLock<Data> = OnceLock::new();
    // The file is part of the build and `the_data_is_sound` reads it.
    DATA.get_or_init(|| serde_json::from_str(SOURCE).expect("pronunciation.json is sound"))
}

fn tables() -> &'static Tables {
    static TABLES: OnceLock<Tables> = OnceLock::new();
    TABLES.get_or_init(|| {
        let d = data();
        let say = |fr: bool| -> Pairs {
            d.say_as
                .entries
                .iter()
                .map(|e| {
                    (
                        e.written.as_str(),
                        if fr { e.fr.as_str() } else { e.en.as_str() },
                    )
                })
                .collect()
        };
        let respell = |fr: bool| -> Pairs {
            d.respell
                .entries
                .iter()
                .filter_map(|e| {
                    let said = if fr { e.fr.as_deref() } else { e.en.as_deref() }?;
                    Some((e.word.as_str(), said))
                })
                .collect()
        };
        let lex = |fr: bool| -> Pairs {
            d.lexicon
                .entries
                .iter()
                .map(|e| {
                    (
                        e.word.as_str(),
                        if fr { e.fr.as_str() } else { e.en.as_str() },
                    )
                })
                .collect()
        };
        Tables {
            say_as: [say(false), say(true)],
            respell: [respell(false), respell(true)],
            lexicon: [lex(false), lex(true)],
        }
    })
}

/// `fr` or `fr-…` (`fr_…`), in any case, is French; anything else is
/// English.
#[must_use]
pub fn is_french(lang: &str) -> bool {
    let l = lang.as_bytes();
    l.len() >= 2
        && l[..2].eq_ignore_ascii_case(b"fr")
        && (l.len() == 2 || matches!(l[2], b'-' | b'_'))
}

fn pick(table: &'static [Pairs; 2], lang: &str) -> &'static [(&'static str, &'static str)] {
    &table[usize::from(is_french(lang))]
}

/// Written forms with how they are said in `lang`, in the data's order.
#[must_use]
pub fn say_as(lang: &str) -> &'static [(&'static str, &'static str)] {
    pick(&tables().say_as, lang)
}

/// Words a generated voice is given respelled in `lang` (a word the data
/// leaves as written in `lang` is not listed).
#[must_use]
pub fn respellings(lang: &str) -> &'static [(&'static str, &'static str)] {
    pick(&tables().respell, lang)
}

/// Words with their sounds (IPA) in `lang`.
#[must_use]
pub fn lexicon(lang: &str) -> &'static [(&'static str, &'static str)] {
    pick(&tables().lexicon, lang)
}

/// The data's version (1).
#[must_use]
pub fn version() -> u32 {
    data().v
}

/// The longest text a generated voice is given (the speech service's own
/// limit). Lives here so [`respell_text`] can bound its output without
/// `voice` built; re-exported as `voice::MAX_SPEAK_CHARS`.
pub const MAX_SPEAK_CHARS: usize = 2_000;

// ── respelling, applied ─────────────────────────────────────────────────

/// A word character for respell boundaries — the one definition every
/// port follows (this core, the `gen_pronunciation` export check, and the
/// Wellness server's `findAll`):
///
/// a UTF-16 code unit that is ASCII `[0-9A-Za-z_]`, a combining mark in
/// U+0300–U+036F, a surrogate half (any part of a non-BMP character), or
/// any other BMP character that is Unicode *alphabetic* or *number* —
/// `\p{Alphabetic}\p{N}`, which is exactly what `char::is_alphanumeric`
/// counts. Never an apostrophe or hyphen, so `Mira's` respells and
/// `Mirage` does not.
///
/// Note for ports: `\p{Alphabetic}` — not `\p{L}`. `Other_Alphabetic`
/// vowel marks (Hebrew points, Arabic vowel signs, Indic vowel marks)
/// are alphabetic without being letters; `\p{L}\p{N}` would miss them
/// and wrongly let a respelling start beside one.
fn word_unit(u: u16) -> bool {
    match u {
        u if u < 0x80 => {
            let c = u8::try_from(u).unwrap_or(0) as char;
            c.is_ascii_alphanumeric() || c == '_'
        }
        0x0300..=0x036F | 0xD800..=0xDFFF => true,
        _ => char::from_u32(u32::from(u)).is_some_and(char::is_alphanumeric),
    }
}

/// UTF-16 units of `s`, folded for a respell match: ASCII letters only,
/// so `Mira` finds `mira` and `MIRA` while nothing else about the text
/// changes.
fn folded(s: &str) -> Vec<u16> {
    s.encode_utf16()
        .map(|u| {
            if u < 0x80 {
                u16::from(u8::try_from(u).unwrap_or(0).to_ascii_lowercase())
            } else {
                u
            }
        })
        .collect()
}

/// `text` with every respelling for `lang` applied — what a generated
/// voice is given in place of the written word ([`respellings`];
/// captions keep the written form). Whole words only, never inside a
/// longer word; matching ignores ASCII case; punctuation around a match
/// is preserved; at one position the longest respelling wins and an
/// earlier match beats an overlapping later one, with matching resuming
/// after the match. No whitespace is normalized, no phonemizer runs, and
/// an unknown word stays as written. The output is bounded to
/// [`MAX_SPEAK_CHARS`] characters. Nothing is logged or stored
/// (ADR-0003): the text exists for the call alone.
#[must_use]
pub fn respell_text(text: &str, lang: &str) -> String {
    respell_full(text, lang)
        .chars()
        .take(MAX_SPEAK_CHARS)
        .collect()
}

/// `text` with every respelling for `lang` applied, unbounded: what
/// [`respell_text`] bounds. A caller that must never speak a truncated
/// line (the on-device engine refuses instead — see its `refuse`)
/// measures here.
#[must_use]
pub fn respell_full(text: &str, lang: &str) -> String {
    let hay: Vec<u16> = text.encode_utf16().collect();
    let hay_folded = folded(text);
    let mut found: Vec<(usize, usize, Vec<u16>)> = Vec::new();
    for (word, said) in respellings(lang) {
        let w = folded(word);
        if w.is_empty() {
            continue;
        }
        let s: Vec<u16> = said.encode_utf16().collect();
        let mut i = 0;
        while i + w.len() <= hay.len() {
            let hits = hay_folded[i..i + w.len()] == w[..];
            let bounded = (i > 0 && word_unit(hay[i - 1]))
                || (i + w.len() < hay.len() && word_unit(hay[i + w.len()]));
            if hits && !bounded {
                found.push((i, w.len(), s.clone()));
                i += w.len();
            } else {
                i += 1;
            }
        }
    }
    // Same position: the longest respelling wins; overlaps lose to the
    // earlier match.
    found.sort_by_key(|(d, dl, _)| (*d, std::cmp::Reverse(*dl)));
    let mut kept: Vec<(usize, usize, Vec<u16>)> = Vec::new();
    for r in found {
        if kept.last().is_none_or(|(d, dl, _)| r.0 >= d + dl) {
            kept.push(r);
        }
    }
    let mut out = hay;
    for (d, dl, to) in kept.iter().rev() {
        out.splice(*d..d + dl, to.iter().copied()).for_each(drop);
    }
    String::from_utf16_lossy(&out)
}

/// What is wrong with the data, in words; empty when sound. A written form
/// or word is never empty or repeated within its kind, and every entry has
/// both languages (a respelling may leave one as written).
#[must_use]
pub fn problems() -> Vec<String> {
    let Ok(d) = serde_json::from_str::<Data>(SOURCE) else {
        return vec!["not the pronunciation data".to_owned()];
    };
    let mut bad = Vec::new();
    if d.v != 1 {
        bad.push(format!("version {}", d.v));
    }
    let mut check = |kind: &str, keys: Vec<(&str, [&str; 2])>| {
        let mut seen = std::collections::BTreeSet::new();
        for (key, said) in keys {
            if key.trim().is_empty() {
                bad.push(format!("{kind}: an empty word"));
            }
            if !seen.insert(key.to_owned()) {
                bad.push(format!("{kind}: {key} twice"));
            }
            if said.iter().any(|s| s.trim().is_empty()) {
                bad.push(format!("{kind}: {key} is blank in a language"));
            }
        }
    };
    check(
        "say_as",
        d.say_as
            .entries
            .iter()
            .map(|e| (e.written.as_str(), [e.en.as_str(), e.fr.as_str()]))
            .collect(),
    );
    check(
        "respell",
        d.respell
            .entries
            .iter()
            .map(|e| {
                let en = e.en.as_deref().unwrap_or(&e.word);
                let fr = e.fr.as_deref().unwrap_or(&e.word);
                (e.word.as_str(), [en, fr])
            })
            .collect(),
    );
    check(
        "lexicon",
        d.lexicon
            .entries
            .iter()
            .map(|e| (e.word.as_str(), [e.en.as_str(), e.fr.as_str()]))
            .collect(),
    );
    bad
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_data_is_sound() {
        assert_eq!(problems(), Vec::<String>::new());
        assert_eq!(version(), 1);
    }

    #[test]
    fn each_kind_is_per_language() {
        assert_eq!(
            say_as("en"),
            [("9-8-8", "nine eight eight"), ("24/7", "twenty-four seven")]
        );
        // [FR self-authored]
        assert_eq!(
            say_as("fr-CA"),
            [
                ("9-8-8", "neuf, huit, huit"),
                ("24/7", "24 heures sur 24, 7 jours sur 7")
            ]
        );
        assert_eq!(respellings("en"), [("Mira", "Meera")]);
        assert!(respellings("fr").is_empty(), "French says Mira as written");
        assert_eq!(lexicon("en"), [("Mira", "ˈmiːɹə")]);
        assert_eq!(lexicon("fr_CA"), [("Mira", "miʁa")]);
    }

    #[test]
    fn the_export_for_the_server_says_the_same() {
        let export: serde_json::Value =
            serde_json::from_str(include_str!("../export/pronunciation.json")).unwrap();
        assert_eq!(export["v"], 1);
        for lang in ["en", "fr"] {
            for (kind, pairs) in [
                ("say_as", say_as(lang)),
                ("respell", respellings(lang)),
                ("lexicon", lexicon(lang)),
            ] {
                let got: Vec<(&str, &str)> = export[lang][kind]
                    .as_array()
                    .unwrap()
                    .iter()
                    .map(|p| (p[0].as_str().unwrap(), p[1].as_str().unwrap()))
                    .collect();
                assert_eq!(
                    got, pairs,
                    "{lang} {kind}: run `dart run tool/gen_pronunciation.dart`"
                );
            }
        }
    }

    #[test]
    fn the_export_cases_hold() {
        // The cases the server is checked against are the core's own
        // `respell_text`: a port that drifts fails here or there.
        let export: serde_json::Value =
            serde_json::from_str(include_str!("../export/pronunciation.json")).unwrap();
        for lang in ["en", "fr"] {
            for case in export[lang]["respell_cases"].as_array().unwrap() {
                let (input, want) = (case[0].as_str().unwrap(), case[1].as_str().unwrap());
                assert_eq!(
                    respell_text(input, lang),
                    want,
                    "{lang} respell case {input:?}: run `dart run tool/gen_pronunciation.dart`"
                );
            }
        }
    }

    #[test]
    fn respell_is_whole_word_per_language_and_case_blind() {
        assert_eq!(respell_text("Ask Mira.", "en"), "Ask Meera.");
        assert_eq!(respell_text("Ask Mira.", "fr"), "Ask Mira.");
        assert_eq!(
            respell_text("Mirage is not Mira.", "en"),
            "Mirage is not Meera."
        );
        // An apostrophe is no word unit — `Mira's` respells.
        assert_eq!(respell_text("Mira's voice", "en"), "Meera's voice");
        // ASCII case is ignored: the word is found however written.
        assert_eq!(respell_text("ask mira or MIRA", "en"), "ask Meera or Meera");
        // Punctuation around a match is preserved.
        assert_eq!(respell_text("(Mira), then…", "en"), "(Meera), then…");
    }

    #[test]
    fn respell_keeps_unknown_words_and_bounds_the_output() {
        assert_eq!(respell_text("", "en"), "");
        assert_eq!(respell_text("plain text", "en"), "plain text");
        assert_eq!(respell_text("   spaced   ", "en"), "   spaced   ");
        let long = "word ".repeat(MAX_SPEAK_CHARS);
        assert!(respell_text(&long, "en").chars().count() <= MAX_SPEAK_CHARS);
    }

    #[test]
    fn french_is_fr_or_a_french_region() {
        for fr in ["fr", "FR", "fr-CA", "fr_CA", "Fr-fr"] {
            assert!(is_french(fr), "{fr}");
        }
        for en in ["en", "", "f", "fry", "frCA", "de-fr"] {
            assert!(!is_french(en), "{en}");
        }
    }
}
