//! The library (Wellness): short reads to sit with, from the server's
//! `portal_knowledge` (member reads only, in the member's language, not
//! retracted), beside the guided exercises in `practice.rs`. Online only.
//!
//! The rules live here, not in the apps:
//! - only member reads reach the shelf (`kind = member`, `status = active`,
//!   the member's language); research rows and topics stay server-side;
//! - every read keeps its attribution (`source_label`, and `source_url`
//!   when there is one); the bodies are plain text, already hedged;
//! - an exercise belongs to the theme of the read that points at it, else
//!   to its category's theme (the web's `EXERCISE_THEME`).

use serde::Deserialize;
use serde_json::{Value, json};

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::practice::Bilingual;

/// One read on the shelf.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct LibraryRead {
    /// Stable name (`sleep-hygiene`, French rows end in `-fr`).
    pub slug: String,
    /// Its title.
    pub title: String,
    /// Plain text; line breaks kept.
    pub body: String,
    /// Where it comes from.
    #[serde(default)]
    pub source_label: Option<String>,
    /// A link to the source, when there is one.
    #[serde(default)]
    pub source_url: Option<String>,
    /// `sleep`, `worry`, `motivation`… (none reads as `other`).
    #[serde(default)]
    pub theme: Option<String>,
    /// The exercise it pairs with, if any.
    #[serde(default)]
    pub exercise_slug: Option<String>,
}

/// A source a Knowledge Centre topic is written from.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct KnowledgeSource {
    /// Its title.
    pub title: String,
    /// Who wrote it, if named.
    pub author: Option<String>,
    /// Who published it, if named.
    pub publisher: Option<String>,
    /// A link to it, if any.
    pub url: Option<String>,
    /// Its language (`en`, `fr`).
    pub lang: Option<String>,
    /// What the topic took from it.
    pub used_for: Bilingual,
    /// When it was published (from its reviewed appraisal).
    pub published: Option<Bilingual>,
    /// Where it applies.
    pub jurisdiction: Option<Bilingual>,
    /// What to keep in mind about it.
    pub limits: Option<Bilingual>,
}

/// A Knowledge Centre topic: plain words from named sources, saying how
/// sure it is. Members see published topics only.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct KnowledgeTopic {
    /// Stable name.
    pub slug: String,
    /// `mind_mood`, `body_sleep`, `life_stages`, `relationships`,
    /// `rights_care` or `reading_research`.
    pub area: String,
    /// Its title.
    pub title: Bilingual,
    /// In a line.
    pub summary: Bilingual,
    /// Paragraphs, separated by blank lines.
    pub body: Bilingual,
    /// How sure it is.
    pub sureness: Bilingual,
    /// Where sources differ or stop short, if anywhere.
    pub differences: Option<Bilingual>,
    /// The library read it pairs with (English slug).
    pub read_slug: Option<String>,
    /// Waiting for review (staff only see these).
    pub draft: bool,
    /// Its sources, in order.
    pub sources: Vec<KnowledgeSource>,
}

fn bi(v: &Value) -> Bilingual {
    Bilingual {
        en: v["en"].as_str().unwrap_or_default().to_owned(),
        fr: v["fr"].as_str().unwrap_or_default().to_owned(),
    }
}

fn opt_bi(v: &Value) -> Option<Bilingual> {
    v.is_object().then(|| bi(v))
}

fn text(v: &Value) -> Option<String> {
    v.as_str().filter(|s| !s.is_empty()).map(str::to_owned)
}

/// The RPC's answer as topics; rows it cannot read are skipped.
#[must_use]
pub fn topics_from(v: &Value) -> Vec<KnowledgeTopic> {
    v.as_array()
        .into_iter()
        .flatten()
        .filter_map(|t| {
            let slug = text(&t["slug"])?;
            Some(KnowledgeTopic {
                slug,
                area: text(&t["area"]).unwrap_or_else(|| "other".into()),
                title: bi(&t["title"]),
                summary: bi(&t["summary"]),
                body: bi(&t["body"]),
                sureness: bi(&t["sureness"]),
                differences: opt_bi(&t["differences"]),
                read_slug: text(&t["read_slug"]),
                draft: t["status"].as_str() == Some("draft"),
                sources: t["sources"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .map(|s| {
                        let a = &s["appraisal"];
                        KnowledgeSource {
                            title: text(&s["title"]).unwrap_or_default(),
                            author: text(&s["author"]),
                            publisher: text(&s["publisher"]),
                            url: text(&s["url"]),
                            lang: text(&s["lang"]),
                            used_for: bi(&s["used_for"]),
                            published: opt_bi(&a["published"]),
                            jurisdiction: opt_bi(&a["jurisdiction"]),
                            limits: opt_bi(&a["limits"]),
                        }
                    })
                    .collect(),
            })
        })
        .collect()
}

/// The theme an exercise sits under: its paired read's, else its
/// category's.
#[must_use]
pub fn exercise_theme(category: &str, paired_read_theme: Option<&str>) -> String {
    if let Some(t) = paired_read_theme {
        return t.to_owned();
    }
    match category {
        "cognitive" | "grounding" => "worry",
        "behavioral" => "motivation",
        "sleep" => "sleep",
        "reflective" => "emotions",
        "relational" => "connection",
        _ => "other",
    }
    .to_owned()
}

/// A read's length in minutes (200 words a minute, at least one).
#[must_use]
pub fn read_minutes(body: &str) -> u32 {
    let words = u32::try_from(body.split_whitespace().count()).unwrap_or(u32::MAX);
    (words.saturating_add(100) / 200).max(1)
}

impl Core {
    /// The Knowledge Centre's topics, in the order the server keeps them.
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for a product without a library; the
    /// online errors.
    pub fn knowledge_topics(&self) -> Result<Vec<KnowledgeTopic>> {
        if self.remote.domain() != "wellness" {
            return Err(CoreError::InvalidPractice);
        }
        let v = self.online_call(|t| self.remote.rpc(t, "list_knowledge_topics", &json!({})))?;
        Ok(topics_from(&v))
    }

    /// The shelf's reads in `lang` (`en` or `fr`).
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for an unknown language or a product
    /// without a library; the online errors.
    pub fn library_reads(&self, lang: &str) -> Result<Vec<LibraryRead>> {
        if self.remote.domain() != "wellness" || !["en", "fr"].contains(&lang) {
            return Err(CoreError::InvalidPractice);
        }
        let v = self.online_call(|t| {
            self.remote.get_rows(
                t,
                &format!(
                    "/rest/v1/portal_knowledge?select=slug,title,body,source_label,source_url,theme,\
                     exercise_slug&kind=eq.member&status=eq.active&lang=eq.{lang}&order=title"
                ),
            )
        })?;
        serde_json::from_value(v).map_err(|_| CoreError::Server("bad_response".into()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn topics_keep_their_sureness_sources_and_draft_state() {
        let v = json!([{
            "slug": "sleep-and-mood", "area": "body_sleep", "status": "draft",
            "title": { "en": "Sleep and mood", "fr": "Sommeil et humeur" },
            "summary": { "en": "S", "fr": "S" }, "body": { "en": "A\n\nB", "fr": "A" },
            "sureness": { "en": "Fairly sure.", "fr": "Assez sûr." }, "differences": null,
            "read_slug": "sleep-hygiene",
            "sources": [{ "title": "CAMH", "url": "https://camh.ca", "used_for": { "en": "Basics", "fr": "Bases" },
                          "appraisal": null }],
        }, { "title": "no slug" }]);
        let t = topics_from(&v);
        assert_eq!(t.len(), 1);
        assert!(t[0].draft);
        assert_eq!(t[0].sureness.fr, "Assez sûr.");
        assert_eq!(t[0].differences, None);
        assert_eq!(t[0].sources[0].url.as_deref(), Some("https://camh.ca"));
        assert_eq!(t[0].sources[0].limits, None);
    }

    #[test]
    fn an_exercise_sits_with_its_read_or_its_kind() {
        assert_eq!(exercise_theme("cognitive", None), "worry");
        assert_eq!(exercise_theme("sleep", Some("habits")), "habits");
        assert_eq!(exercise_theme("unknown", None), "other");
    }

    #[test]
    fn a_read_takes_a_minute_per_two_hundred_words() {
        assert_eq!(read_minutes("short"), 1);
        assert_eq!(read_minutes(&"word ".repeat(450)), 2);
        assert_eq!(read_minutes(&"word ".repeat(700)), 4);
    }
}
