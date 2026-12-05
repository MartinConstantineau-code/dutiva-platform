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

/// A passage a draft rests on, for the review desk.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Evidence {
    /// The words quoted from the source.
    pub quote: String,
    /// Where in the source, if known.
    pub line: Option<u32>,
    /// What it supports.
    pub supports: String,
}

/// A source's appraisal waiting for staff (or live).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ReviewAppraisal {
    /// The source's key.
    pub source_key: String,
    /// Its title.
    pub source_title: String,
    /// A link to it.
    pub source_url: Option<String>,
    /// Its licence, if listed.
    pub license: Option<String>,
    /// What kind of source.
    pub source_type: String,
    /// When, where, strengths, limits and what not to use it for.
    pub published: Bilingual,
    /// Where it applies.
    pub jurisdiction: Bilingual,
    /// Its strengths.
    pub strengths: Bilingual,
    /// Its limits.
    pub limits: Bilingual,
    /// What it is not for.
    pub not_for: Bilingual,
    /// Approved and live.
    pub approved: bool,
    /// The passages behind it.
    pub evidence: Vec<Evidence>,
    /// What is worth a look.
    pub flags: Vec<String>,
    /// The last note it was sent back with.
    pub review_note: Option<String>,
}

/// A source a topic cites, as the desk shows it.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ReviewSource {
    /// Its key.
    pub key: String,
    /// Its title.
    pub title: String,
    /// Its licence, if listed.
    pub license: Option<String>,
    /// Its appraisal is approved.
    pub approved: bool,
}

/// A topic waiting to be published (or live).
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ReviewTopic {
    /// Its slug.
    pub slug: String,
    /// Its area.
    pub area: String,
    /// Title, summary, body and sureness, both languages.
    pub title: Bilingual,
    /// In a line.
    pub summary: Bilingual,
    /// Its page.
    pub body: Bilingual,
    /// How sure it is.
    pub sureness: Bilingual,
    /// Where sources differ, if anywhere.
    pub differences: Option<Bilingual>,
    /// Published and live.
    pub published: bool,
    /// The passages behind it.
    pub evidence: Vec<Evidence>,
    /// What is worth a look.
    pub flags: Vec<String>,
    /// The last note it was sent back with.
    pub review_note: Option<String>,
    /// Its sources; it can be published only once each is approved.
    pub sources: Vec<ReviewSource>,
}

/// The review desk: what waits for staff, and what is live.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ReviewDesk {
    /// Source appraisals.
    pub appraisals: Vec<ReviewAppraisal>,
    /// Topics.
    pub topics: Vec<ReviewTopic>,
}

fn evidence(v: &Value) -> Vec<Evidence> {
    v.as_array()
        .into_iter()
        .flatten()
        .map(|e| Evidence {
            quote: text(&e["quote"]).unwrap_or_default(),
            line: e["line"].as_u64().and_then(|n| u32::try_from(n).ok()),
            supports: text(&e["supports"]).unwrap_or_default(),
        })
        .collect()
}

fn strings(v: &Value) -> Vec<String> {
    v.as_array()
        .into_iter()
        .flatten()
        .filter_map(|s| s.as_str().map(str::to_owned))
        .collect()
}

/// The RPC's answer as a desk; rows it cannot read are skipped.
#[must_use]
pub fn desk_from(v: &Value) -> ReviewDesk {
    ReviewDesk {
        appraisals: v["appraisals"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|a| {
                Some(ReviewAppraisal {
                    source_key: text(&a["source_key"])?,
                    source_title: text(&a["source_title"]).unwrap_or_default(),
                    source_url: text(&a["source_url"]),
                    license: text(&a["license"]),
                    source_type: text(&a["source_type"]).unwrap_or_default(),
                    published: bi(&a["published"]),
                    jurisdiction: bi(&a["jurisdiction"]),
                    strengths: bi(&a["strengths"]),
                    limits: bi(&a["limits"]),
                    not_for: bi(&a["not_for"]),
                    approved: a["status"].as_str() == Some("approved"),
                    evidence: evidence(&a["evidence"]),
                    flags: strings(&a["flags"]),
                    review_note: text(&a["review_note"]),
                })
            })
            .collect(),
        topics: v["topics"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|t| {
                Some(ReviewTopic {
                    slug: text(&t["slug"])?,
                    area: text(&t["area"]).unwrap_or_else(|| "other".into()),
                    title: bi(&t["title"]),
                    summary: bi(&t["summary"]),
                    body: bi(&t["body"]),
                    sureness: bi(&t["sureness"]),
                    differences: opt_bi(&t["differences"]),
                    published: t["status"].as_str() == Some("published"),
                    evidence: evidence(&t["evidence"]),
                    flags: strings(&t["flags"]),
                    review_note: text(&t["review_note"]),
                    sources: t["sources"]
                        .as_array()
                        .into_iter()
                        .flatten()
                        .map(|s| ReviewSource {
                            key: text(&s["key"]).unwrap_or_default(),
                            title: text(&s["title"]).unwrap_or_default(),
                            license: text(&s["license"]),
                            approved: s["appraisal_status"].as_str() == Some("approved"),
                        })
                        .collect(),
                })
            })
            .collect(),
    }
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

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // transitional Core implementations
impl Core {
    /// The Knowledge Centre's topics, in the order the server keeps them.
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for a product without a library; the
    /// online errors.
    pub(crate) fn knowledge_topics(&self) -> Result<Vec<KnowledgeTopic>> {
        if self.remote.domain() != "wellness" {
            return Err(CoreError::InvalidPractice);
        }
        let v = self.online_call(|t| self.remote.rpc(t, "list_knowledge_topics", &json!({})))?;
        Ok(topics_from(&v))
    }

    /// Whether the member is staff, for the way to the review desk. The
    /// server decides what the desk shows and allows.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn knowledge_staff(&self) -> Result<bool> {
        if self.remote.domain() != "wellness" {
            return Ok(false);
        }
        let me = self.fresh_session()?.user_id;
        let v = self.online_call(|t| {
            self.remote.get_rows(
                t,
                // The user id is the server's UUID: nothing to escape.
                &format!("/rest/v1/portal_members?select=is_staff&user_id=eq.{me}"),
            )
        })?;
        Ok(v[0]["is_staff"].as_bool().unwrap_or(false))
    }

    /// The review desk (staff only; the server refuses anyone else).
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for another product; the online
    /// errors (a refusal for someone who is not staff).
    pub(crate) fn knowledge_review(&self) -> Result<ReviewDesk> {
        if self.remote.domain() != "wellness" {
            return Err(CoreError::InvalidPractice);
        }
        let v = self.online_call(|t| self.remote.rpc(t, "list_knowledge_review", &json!({})))?;
        Ok(desk_from(&v))
    }

    /// Decides one item on the desk: an `appraisal` (by source key) or a
    /// `topic` (by slug) is approved, published, sent back with a note, or
    /// withdrawn. The server checks staff and the rules (a topic waits for
    /// its sources).
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for an unknown kind or action, a
    /// send-back without a note, or a note over 500 characters; the online
    /// errors.
    pub(crate) fn review_knowledge_item(
        &self,
        kind: &str,
        key: &str,
        action: &str,
        note: Option<&str>,
    ) -> Result<()> {
        let note = note.map(str::trim).filter(|n| !n.is_empty());
        let ok = ["appraisal", "topic"].contains(&kind)
            && ["approve", "publish", "send_back", "retire"].contains(&action)
            && !key.trim().is_empty()
            && note.is_none_or(|n| n.chars().count() <= 500)
            && (action != "send_back" || note.is_some());
        if !ok || self.remote.domain() != "wellness" {
            return Err(CoreError::InvalidPractice);
        }
        self.online_call(|t| {
            self.remote.rpc(
                t,
                "review_knowledge_item",
                &json!({ "p_kind": kind, "p_key": key, "p_action": action, "p_note": note }),
            )
        })
        .map(|_| ())
    }

    /// Makes what review let through findable by Mira, as the web's desk
    /// does after it loads and after each decision: counts the reviewed
    /// items Mira cannot find yet (`knowledge_index_pending`), embeds a
    /// batch (`portal-embed`, `knowledge_index`), and repeats up to five
    /// rounds while each one makes progress. Returns how many are left; more
    /// than none means the embedding model is not running.
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for a product without the desk; the
    /// online errors (`forbidden` for anyone who is not staff).
    pub(crate) fn index_reviewed_knowledge(&self) -> Result<u32> {
        if self.remote.domain() != "wellness" {
            return Err(CoreError::InvalidPractice);
        }
        let pending = || -> Result<u32> {
            let v =
                self.online_call(|t| self.remote.rpc(t, "knowledge_index_pending", &json!({})))?;
            Ok(v.as_u64().and_then(|n| u32::try_from(n).ok()).unwrap_or(0))
        };
        for _ in 0..5 {
            let left = pending()?;
            if left == 0 {
                return Ok(0);
            }
            let done = self.online_call(|t| {
                self.remote.call_function(
                    t,
                    "portal-embed",
                    &json!({ "action": "knowledge_index" }),
                )
            })?;
            if done["embedded"].as_u64().unwrap_or(0) == 0 {
                return Ok(left);
            }
        }
        pending()
    }

    /// The shelf's reads in `lang` (`en` or `fr`).
    ///
    /// # Errors
    /// [`CoreError::InvalidPractice`] for an unknown language or a product
    /// without a library; the online errors.
    pub(crate) fn library_reads(&self, lang: &str) -> Result<Vec<LibraryRead>> {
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
    fn the_desk_reads_drafts_live_items_and_what_a_topic_waits_for() {
        let v = json!({
            "appraisals": [{ "source_key": "camh", "source_title": "CAMH", "status": "draft",
                             "published": { "en": "2023", "fr": "2023" },
                             "evidence": [{ "quote": "Sleep…", "line": 12, "supports": "basics" }],
                             "flags": ["old"] }],
            "topics": [{ "slug": "sleep", "status": "published",
                         "sources": [{ "key": "camh", "title": "CAMH", "appraisal_status": null }] }],
        });
        let d = desk_from(&v);
        assert!(!d.appraisals[0].approved);
        assert_eq!(d.appraisals[0].evidence[0].line, Some(12));
        assert_eq!(d.appraisals[0].flags, ["old"]);
        assert!(d.topics[0].published && !d.topics[0].sources[0].approved);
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
