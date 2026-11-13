//! How Mira says words, in English and French: data the core owns
//! ([ADR-0004](../../../docs/adr/0004-voice-sources.md), decision 7), so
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
    fn french_is_fr_or_a_french_region() {
        for fr in ["fr", "FR", "fr-CA", "fr_CA", "Fr-fr"] {
            assert!(is_french(fr), "{fr}");
        }
        for en in ["en", "", "f", "fry", "frCA", "de-fr"] {
            assert!(!is_french(en), "{en}");
        }
    }
}
