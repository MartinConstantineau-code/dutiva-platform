//! Paige's desk work beyond the conversation (the specs' `ASSISTANT.md`
//! operations, through `press-ai`), and files attached to a message.
//!
//! - **Prefills**, which write nothing: a content draft, a release draft,
//!   a pasted link's details, a tone suggestion, the month's summary
//!   paragraph (over the core's own numbers: a model never gives a number).
//! - **Proposals**, filed to the review queue for a person: a pitch ready
//!   to send, a media list, an interview-prep brief, crisis language,
//!   prompts to track.
//! - **Attachments**: up to four images or text files with a message. An
//!   image goes to Paige on `dutiva` only; a model on this device or the
//!   member's own reads text, inlined into the turn. A crisis message sends
//!   no file anywhere.
//!
//! Nothing here sends, posts or publishes.

use serde_json::{Value, json};

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::press::invalid;

/// A draft for a form, in both languages; written nowhere.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PressDraft {
    /// Title (or headline) in English.
    pub title_en: String,
    /// Title in French.
    pub title_fr: String,
    /// Text in English.
    pub body_en: String,
    /// Text in French.
    pub body_fr: String,
}

/// What a pasted link says about itself.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PressLinkMeta {
    /// Its headline.
    pub title: String,
    /// Where it appeared.
    pub source: String,
    /// When it was published, if it says.
    pub published_at: Option<String>,
    /// Its address, unwrapped.
    pub url: String,
}

/// A file the member attaches to a message for Paige.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PressAttachment {
    /// Its file name (its extension says what it is).
    pub name: String,
    /// Its bytes.
    pub bytes: Vec<u8>,
}

/// The most files with one message.
pub const PRESS_ATTACH_MAX: usize = 4;
const IMAGE_MAX: usize = 5 * 1024 * 1024;
const TEXT_MAX: usize = 20_000;
const TEXT_TOTAL: usize = 40_000;

/// A checked attachment, ready for a turn.
pub(crate) enum Ready {
    Image { name: String, data_url: String },
    Text { name: String, text: String },
}

impl Ready {
    pub(crate) fn wire(&self) -> Value {
        match self {
            Self::Image { name, data_url } => {
                json!({ "kind": "image", "name": name, "data_url": data_url })
            }
            Self::Text { name, text } => json!({ "kind": "document", "name": name, "text": text }),
        }
    }

    pub(crate) fn name(&self) -> &str {
        match self {
            Self::Image { name, .. } | Self::Text { name, .. } => name,
        }
    }

    pub(crate) fn is_image(&self) -> bool {
        matches!(self, Self::Image { .. })
    }
}

fn base64(bytes: &[u8]) -> String {
    const A: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let b = [
            chunk[0],
            *chunk.get(1).unwrap_or(&0),
            *chunk.get(2).unwrap_or(&0),
        ];
        let n = (u32::from(b[0]) << 16) | (u32::from(b[1]) << 8) | u32::from(b[2]);
        for (i, shift) in [18, 12, 6, 0].into_iter().enumerate() {
            if i <= chunk.len() {
                out.push(char::from(A[((n >> shift) & 63) as usize]));
            } else {
                out.push('=');
            }
        }
    }
    out
}

/// Checks the files for one message: how many, what kind, how large.
///
/// # Errors
/// `Rejected` (`attach_too_many`, `attach_unsupported`, `attach_too_large`,
/// `attach_too_much_text`).
pub(crate) fn ready(files: &[PressAttachment]) -> Result<Vec<Ready>> {
    if files.len() > PRESS_ATTACH_MAX {
        return Err(CoreError::Rejected("attach_too_many".into()));
    }
    let mut total = 0;
    files
        .iter()
        .map(|f| {
            let name: String = f.name.trim().chars().take(200).collect();
            let ext = name
                .rsplit('.')
                .next()
                .unwrap_or_default()
                .to_ascii_lowercase();
            let image = match ext.as_str() {
                "png" => Some("image/png"),
                "jpg" | "jpeg" => Some("image/jpeg"),
                "webp" => Some("image/webp"),
                "gif" => Some("image/gif"),
                _ => None,
            };
            if let Some(mime) = image {
                if f.bytes.len() > IMAGE_MAX {
                    return Err(CoreError::Rejected("attach_too_large".into()));
                }
                return Ok(Ready::Image {
                    data_url: format!("data:{mime};base64,{}", base64(&f.bytes)),
                    name,
                });
            }
            if !matches!(ext.as_str(), "txt" | "md" | "csv") {
                return Err(CoreError::Rejected("attach_unsupported".into()));
            }
            let text = String::from_utf8(f.bytes.clone())
                .map_err(|_| CoreError::Rejected("attach_unsupported".into()))?;
            let count = text.chars().count();
            if count > TEXT_MAX {
                return Err(CoreError::Rejected("attach_too_large".into()));
            }
            total += count;
            if total > TEXT_TOTAL {
                return Err(CoreError::Rejected("attach_too_much_text".into()));
            }
            Ok(Ready::Text { name, text })
        })
        .collect()
}

fn s(v: &Value) -> String {
    v.as_str().unwrap_or_default().trim().to_owned()
}

fn lang_of(lang: &str) -> Result<&str> {
    match lang {
        "en" | "fr" => Ok(lang),
        _ => Err(invalid("bad_language")),
    }
}

impl Core {
    // ----------------------------------------------------------- prefills

    /// What a pasted link says about itself (online, `fetch-meta`; no model):
    /// for the coverage form.
    ///
    /// # Errors
    /// `InvalidPress("bad_url")`; `Rejected` (`invalid_url`, `private_url`,
    /// `fetch_failed`, `not_html`); `Offline`.
    pub fn press_fetch_meta(&self, url: &str) -> Result<PressLinkMeta> {
        let url = crate::press::press_unwrap_url(url)?;
        let d = self.press_ai(json!({ "kind": "fetch-meta", "url": url }))?;
        Ok(PressLinkMeta {
            title: s(&d["title"]),
            source: s(&d["source"]),
            published_at: d["published_at"].as_str().map(str::to_owned),
            url: d["url"].as_str().map_or(url, str::to_owned),
        })
    }

    /// A content draft in both languages from a kind and a few notes
    /// (online); it fills the form and is saved only by the person.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_kind`, `blank_title`); `Rejected` (the server's
    /// codes); `Offline`.
    pub fn press_draft_content(
        &self,
        kind: &str,
        channel: &str,
        title: &str,
        notes: &str,
    ) -> Result<PressDraft> {
        let kind = crate::press::one_of(kind, &["post", "ad", "article", "brief"], "bad_kind")?;
        if title.trim().is_empty() && notes.trim().is_empty() {
            return Err(invalid("blank_title"));
        }
        let d = self.press_ai(json!({
            "kind": "draft", "item_kind": kind, "channel": channel.trim(),
            "title": title.trim(), "notes": notes.trim(),
        }))?;
        let x = &d["draft"];
        Ok(PressDraft {
            title_en: s(&x["title_en"]),
            title_fr: s(&x["title_fr"]),
            body_en: s(&x["body_en"]),
            body_fr: s(&x["body_fr"]),
        })
    }

    /// A release draft in both languages from its angle and facts (online):
    /// the dateline leads, and the organization's own boilerplate follows
    /// verbatim when it has one. It fills the form only.
    ///
    /// # Errors
    /// `InvalidPress("blank_title")` without an angle; `Rejected`; `Offline`.
    pub fn press_write_release(&self, angle: &str, facts: &str) -> Result<PressDraft> {
        if angle.trim().is_empty() {
            return Err(invalid("blank_title"));
        }
        let d = self.press_ai(json!({
            "kind": "write-release", "angle": angle.trim(), "facts": facts.trim(),
        }))?;
        let r = &d["release"];
        let body = |l: &str| {
            [
                s(&r[format!("dateline_{l}")]),
                s(&r[format!("body_{l}")]),
                s(&r[format!("boilerplate_{l}")]),
            ]
            .into_iter()
            .filter(|p| !p.is_empty())
            .collect::<Vec<_>>()
            .join("\n\n")
        };
        Ok(PressDraft {
            title_en: s(&r["headline_en"]),
            title_fr: s(&r["headline_fr"]),
            body_en: body("en"),
            body_fr: body("fr"),
        })
    }

    /// The machine's tone for a headline (online): a suggestion beside the
    /// person's mark, never in its place. With a logged mention's id the
    /// server keeps it as that mention's suggestion.
    ///
    /// # Errors
    /// `InvalidPress("blank_title")`; `Rejected`; `Offline`.
    pub fn press_suggest_tone(
        &self,
        title: &str,
        source: &str,
        mention_id: Option<&str>,
    ) -> Result<String> {
        if title.trim().is_empty() {
            return Err(invalid("blank_title"));
        }
        let d = self.press_ai(json!({
            "kind": "tone", "title": title.trim(), "source": source.trim(),
            "mention_id": mention_id,
        }))?;
        let t = s(&d["sentiment"]);
        crate::press::one_of(&t, &["positive", "neutral", "negative"], "bad_sentiment")
    }

    /// The month's opening paragraph in `lang` (online), written over the
    /// core's own report: the numbers are the core's, never the model's.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_date`, `bad_language`); `Rejected`; `Offline`.
    pub fn press_month_summary(&self, month: &str, today: &str, lang: &str) -> Result<String> {
        let lang = lang_of(lang)?;
        let r = self.press_report(month, today)?;
        let stats = json!({
            "coverage": r.coverage, "positive": r.positive, "neutral": r.neutral,
            "negative": r.negative,
            "top_outlets": r.top_outlets.iter().map(|o| json!({"name": o.name, "count": o.count})).collect::<Vec<_>>(),
            "content_published": r.content_published,
            "campaigns": {"draft": r.campaigns_draft, "active": r.campaigns_active,
                          "paused": r.campaigns_paused, "done": r.campaigns_done},
            "keywords": {"checked": r.keywords_checked, "up": r.keywords_up,
                         "down": r.keywords_down, "flat": r.keywords_flat},
            "prompts": {"checked": r.prompts_checked, "cited": r.prompts_cited,
                        "mentioned": r.prompts_mentioned, "absent": r.prompts_absent},
        });
        let d = self.press_ai(json!({
            "kind": "summary", "month": r.month, "stats": stats, "lang": lang,
        }))?;
        Ok(s(&d["intro"]))
    }

    // ---------------------------------------------------------- proposals

    /// Asks Paige for a pitch to a contact; it waits in the review queue
    /// (online). The send stays the person's, from their own mail.
    ///
    /// # Errors
    /// `InvalidPress` (`not_found`, `bad_language`); `Rejected`; `Offline`.
    pub fn press_propose_pitch(&self, contact_id: &str, angle: &str, lang: &str) -> Result<()> {
        let lang = lang_of(lang)?;
        let c: crate::press::PressContact =
            self.press_get(crate::press::Kind::Contact, contact_id.trim())?;
        self.press_ai(
            json!({ "kind": "pitch", "contact_id": c.id, "angle": angle.trim(), "lang": lang }),
        )?;
        Ok(())
    }

    /// Asks Paige which of the desk's contacts suit a story, for a list
    /// (new or this one); her picks wait in the review queue (online).
    ///
    /// # Errors
    /// `InvalidPress` (`blank_title`, `not_found`, `bad_language`);
    /// `Rejected`; `Offline`.
    pub fn press_propose_media_list(
        &self,
        story: &str,
        list_id: Option<&str>,
        list_name: &str,
        lang: &str,
    ) -> Result<()> {
        let lang = lang_of(lang)?;
        if story.trim().is_empty() {
            return Err(invalid("blank_title"));
        }
        let list = match list_id {
            Some(id) => Some(
                self.press_get::<crate::press_desk::PressList>(
                    crate::press::Kind::List,
                    id.trim(),
                )?
                .id,
            ),
            None => None,
        };
        let mut body = json!({ "kind": "media-list", "story": story.trim(), "lang": lang });
        if let Some(id) = list {
            body["list_id"] = Value::String(id);
        } else if !list_name.trim().is_empty() {
            body["list_name"] = Value::String(list_name.trim().to_owned());
        }
        self.press_ai(body)?;
        Ok(())
    }

    /// Asks Paige for a brief: `interview_prep` about a subject (and a
    /// contact), or `crisis` language for a situation; it waits in the review
    /// queue (online).
    ///
    /// # Errors
    /// `InvalidPress` (`bad_kind`, `blank_title`, `not_found`); `Rejected`;
    /// `Offline`.
    pub fn press_propose_brief(
        &self,
        kind: &str,
        subject: &str,
        contact_id: Option<&str>,
    ) -> Result<()> {
        if subject.trim().is_empty() {
            return Err(invalid("blank_title"));
        }
        let body = match kind {
            "interview_prep" => {
                let mut b = json!({ "kind": "prep-brief", "subject": subject.trim() });
                if let Some(id) = contact_id {
                    let c: crate::press::PressContact =
                        self.press_get(crate::press::Kind::Contact, id.trim())?;
                    b["contact_id"] = Value::String(c.id);
                    if let Some(o) = c.outlet_id {
                        b["outlet_id"] = Value::String(o);
                    }
                }
                b
            }
            "crisis" => json!({ "kind": "crisis-draft", "situation": subject.trim() }),
            _ => return Err(invalid("bad_kind")),
        };
        self.press_ai(body)?;
        Ok(())
    }

    /// Asks Paige for prompts worth tracking in AI answers; they wait in the
    /// review queue (online).
    ///
    /// # Errors
    /// `InvalidPress("bad_language")`; `Rejected`; `Offline`.
    pub fn press_propose_prompts(&self, lang: &str) -> Result<()> {
        let lang = lang_of(lang)?;
        self.press_ai(json!({ "kind": "prompts", "lang": lang }))?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn base64_matches_the_standard() {
        for (raw, enc) in [
            ("", ""),
            ("f", "Zg=="),
            ("fo", "Zm8="),
            ("foo", "Zm9v"),
            ("foob", "Zm9vYg=="),
            ("Man", "TWFu"),
        ] {
            assert_eq!(base64(raw.as_bytes()), enc);
        }
    }

    #[test]
    fn attachments_are_checked_by_kind_size_and_count() {
        let f = |name: &str, bytes: &[u8]| PressAttachment {
            name: name.into(),
            bytes: bytes.to_vec(),
        };
        let ok = ready(&[f("logo.PNG", b"\x89PNG"), f("notes.md", b"# Launch")]).unwrap();
        assert!(ok[0].is_image());
        assert_eq!(
            ok[0].wire()["data_url"],
            json!("data:image/png;base64,iVBORw==")
        );
        assert_eq!(ok[1].wire()["text"], json!("# Launch"));
        let code = |r: Result<Vec<Ready>>| match r {
            Err(CoreError::Rejected(c)) => c,
            _ => panic!(),
        };
        assert_eq!(code(ready(&[f("deck.pptx", b"x")])), "attach_unsupported");
        assert_eq!(
            code(ready(&[f("bad.txt", &[0xff, 0xfe])])),
            "attach_unsupported"
        );
        assert_eq!(code(ready(&vec![f("a.txt", b"a"); 5])), "attach_too_many");
        let big = "a".repeat(TEXT_MAX + 1);
        assert_eq!(
            code(ready(&[f("big.txt", big.as_bytes())])),
            "attach_too_large"
        );
        let half = "a".repeat(TEXT_MAX);
        let three = vec![f("1.txt", half.as_bytes()); 3];
        assert_eq!(code(ready(&three)), "attach_too_much_text");
    }
}
