//! The rest of Press's desk (ADR-0022, the specs' `DESK.md`), on the same
//! outbox as [`crate::press`]: media lists and who is on them, tracked
//! keywords, AI-answer prompts, feeds, briefs and press-kit assets; the
//! review queue and the sweep's runs as the server last gave them; deleting
//! a record; and the month's report.
//!
//! - A keyword's position moves only by a human's check, and the old one
//!   becomes the previous; the change derives, it is never stored.
//! - An AI-answer prompt's manual check says `checked_via = manual` and
//!   keeps the human's note; the sweep's automatic checks never overwrite
//!   it (the server's rule; here a manual check is the only write).
//! - A feed is a public web address: no local, private or bare-IP host.
//! - A press-kit asset reaches the public newsroom only by its own act:
//!   with a title, and its text in both languages when it has text; and
//!   while it is there it is not edited or deleted.
//! - A release in the newsroom, or a pitch already sent, is not deleted:
//!   the desk keeps the record of what went out.
//! - The report is arithmetic over stored rows, for one month in the
//!   reader's own days; numbers never come from a model.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use uuid::Uuid;

use crate::api::now_rfc3339;
use crate::error::Result;
use crate::press::{
    Kind, PressCoreRef, PressMention, PressOutlet, PressSyncState, day, invalid, is_deleted,
    one_of, required, text,
};

pub use dutiva_types::press::{PressDeskRun, PressReport, PressReportOutlet, PressSuggestion};

// ------------------------------------------------------------------ types

/// A media list: a named segment of contacts (`press_lists`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressList {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// What it is for.
    pub note: String,
    /// When it was made (RFC 3339).
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// A contact on a list (`press_list_members`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressListMember {
    /// Its id.
    pub id: String,
    /// The list.
    pub list_id: String,
    /// The contact.
    pub contact_id: String,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// A tracked search keyword (`press_keywords`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressKeyword {
    /// Its id (empty for a new one).
    pub id: String,
    /// The words searched.
    pub keyword: String,
    /// The page meant to rank, if any.
    pub target_url: String,
    /// Its rank at the last check (1 to 100), if checked.
    pub position: Option<u8>,
    /// Its rank at the check before.
    pub previous_position: Option<u8>,
    /// When a human last checked it.
    pub checked_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// A prompt tracked in AI answers (`press_geo_prompts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressGeoPrompt {
    /// Its id (empty for a new one).
    pub id: String,
    /// What a person would ask.
    pub prompt: String,
    /// `chatgpt`, `perplexity`, `gemini`, `copilot`, `other`.
    pub engine: String,
    /// `unchecked`, `cited`, `mentioned`, `absent`.
    pub result: String,
    /// The note on the last check.
    pub note: String,
    /// Who wrote the note: `manual` or `auto`.
    pub note_source: String,
    /// When it was last checked.
    pub checked_at: Option<String>,
    /// How: `manual` (a person) or `auto` (the sweep).
    pub checked_via: String,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// A news feed the sweep reads (`press_feeds`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressFeed {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its public address.
    pub url: String,
    /// What to call it.
    pub label: String,
    /// When the sweep last read it.
    pub last_synced_at: Option<String>,
    /// How many items it had then.
    pub last_item_count: Option<i64>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// A brief: interview prep, crisis language or a coverage summary
/// (`press_briefs`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressBrief {
    /// Its id (empty for a new one).
    pub id: String,
    /// `interview_prep`, `crisis`, `coverage_summary`.
    pub kind: String,
    /// Title in English.
    pub title_en: String,
    /// Title in French.
    pub title_fr: String,
    /// Text in English.
    pub body_en: String,
    /// Text in French.
    pub body_fr: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// A press-kit asset (`press_assets`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressAsset {
    /// Its id (empty for a new one).
    pub id: String,
    /// `logo`, `boilerplate`, `photo`, `fact_sheet`, `other`.
    pub kind: String,
    /// Its title.
    pub title: String,
    /// Its text in English (boilerplate, a fact sheet).
    pub body_en: String,
    /// Its text in French.
    pub body_fr: String,
    /// Where its file is kept, if it has one.
    pub storage_key: Option<String>,
    /// Shown in the public newsroom.
    pub newsroom_visible: bool,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

// ----------------------------------------------------------------- the rules

/// A feed's address: public http(s) only, never a local, private or bare-IP
/// host (the sweep fetches it).
///
/// # Errors
/// `InvalidPress("bad_url")`.
pub fn press_public_url(input: &str) -> Result<String> {
    let u = input.trim();
    if u.len() > 2000 || u.chars().any(char::is_whitespace) {
        return Err(invalid("bad_url"));
    }
    let mut parsed = url::Url::parse(u).map_err(|_| invalid("bad_url"))?;
    if !matches!(parsed.scheme(), "http" | "https")
        || !parsed.username().is_empty()
        || parsed.password().is_some()
        // Url::parse keeps only non-default ports here; the sweep's server
        // accepts the web defaults and nothing else.
        || parsed.port().is_some()
    {
        return Err(invalid("bad_url"));
    }
    let Some(url::Host::Domain(domain)) = parsed.host() else {
        return Err(invalid("bad_url"));
    };
    let host = domain.to_ascii_lowercase();
    let host = host.trim_end_matches('.').to_owned();
    if host.is_empty()
        || !host.contains('.')
        || matches!(
            host.as_str(),
            "localhost" | "localhost.localdomain" | "metadata.google.internal"
        )
        || [
            ".localhost",
            ".local",
            ".internal",
            ".lan",
            ".home.arpa",
            ".intranet",
        ]
        .iter()
        .any(|s| host.ends_with(s))
    {
        return Err(invalid("bad_url"));
    }
    if parsed.set_host(Some(&host)).is_err() {
        return Err(invalid("bad_url"));
    }
    Ok(parsed.to_string())
}

/// A month as `YYYY-MM`.
fn month_of(v: Option<&str>) -> Option<String> {
    let d = day(v).ok()??;
    Some(format!("{:04}-{:02}", d.year(), u8::from(d.month())))
}

fn count(n: usize) -> u32 {
    u32::try_from(n).unwrap_or(u32::MAX)
}

#[derive(Deserialize, Default)]
#[serde(default)]
struct SuggestionRow {
    id: String,
    kind: String,
    title_en: String,
    title_fr: String,
    payload: Value,
    source: String,
    created_at: Option<String>,
}

#[derive(Deserialize, Default)]
#[serde(default)]
struct RunRow {
    kind: String,
    status: String,
    feeds_polled: i64,
    items_added: i64,
    prompts_checked: i64,
    created_at: String,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Move {
    Up,
    Down,
    Flat,
}

/// A keyword's change at its last check: a smaller rank is better; off the
/// first hundred after being on it is worse; a first check is flat.
fn movement(k: &PressKeyword) -> Move {
    match (k.position, k.previous_position) {
        (Some(p), Some(q)) if p < q => Move::Up,
        (Some(p), Some(q)) if p > q => Move::Down,
        (None, Some(_)) => Move::Down,
        _ => Move::Flat,
    }
}

fn moved(keywords: &[&PressKeyword], m: Move) -> u32 {
    count(keywords.iter().filter(|k| movement(k) == m).count())
}

/// Up to three outlets with the most coverage (the outlet's name, else where
/// it appeared), most first, then by name.
fn top_outlets(covered: &[&PressMention], outlets: &[PressOutlet]) -> Vec<PressReportOutlet> {
    let mut by_outlet: BTreeMap<String, u32> = BTreeMap::new();
    for m in covered {
        let name = m
            .outlet_id
            .as_deref()
            .and_then(|id| outlets.iter().find(|o| o.id == id))
            .map_or_else(|| m.source.trim().to_owned(), |o| o.name.clone());
        if !name.is_empty() {
            *by_outlet.entry(name).or_default() += 1;
        }
    }
    let mut top: Vec<PressReportOutlet> = by_outlet
        .into_iter()
        .map(|(name, count)| PressReportOutlet { name, count })
        .collect();
    top.sort_by(|a, b| b.count.cmp(&a.count).then(a.name.cmp(&b.name)));
    top.truncate(3);
    top
}

// -------------------------------------------------------------------- core

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl PressCoreRef<'_> {
    // ------------------------------------------------------------ lists

    /// The desk's media lists, by name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_lists(&self) -> Result<Vec<PressList>> {
        let mut out = self.press_list(Kind::List, |l: &mut PressList, s| l.sync = s)?;
        out.sort_by_key(|l| l.name.to_lowercase());
        Ok(out)
    }

    /// Saves a list (offline, queued).
    ///
    /// # Errors
    /// `InvalidPress` (`blank_name`, `too_long`, `not_found`, `no_organization`).
    pub(crate) fn press_save_list(&self, l: &PressList) -> Result<String> {
        self.press_save(
            Kind::List,
            &l.id,
            json!({ "name": required(&l.name, 200, "blank_name")?, "note": text(&l.note, 2000)? }),
        )
    }

    /// Who is on a list (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_list_members(&self, list_id: &str) -> Result<Vec<PressListMember>> {
        let m = self.press_active()?;
        let list_visible = self
            .db()
            .press_record(Kind::List, &m.organization_id, list_id)?
            .is_some_and(|v| !is_deleted(&v));
        if !list_visible {
            return Ok(vec![]);
        }
        let mut out = Vec::new();
        for member in self
            .press_list(Kind::ListMember, |m: &mut PressListMember, s| m.sync = s)?
            .into_iter()
            .filter(|m| m.list_id == list_id)
        {
            let contact_visible = self
                .db()
                .press_record(Kind::Contact, &m.organization_id, &member.contact_id)?
                .is_some_and(|v| !is_deleted(&v));
            if contact_visible {
                out.push(member);
            }
        }
        Ok(out)
    }

    /// Puts a contact on a list, once (offline, queued).
    ///
    /// # Errors
    /// `InvalidPress` (`not_found` for a list or contact not on this desk,
    /// `duplicate`, `no_organization`).
    pub(crate) fn press_add_to_list(&self, list_id: &str, contact_id: &str) -> Result<String> {
        let list: PressList = self.press_get(Kind::List, list_id.trim())?;
        let contact: crate::press::PressContact =
            self.press_get(Kind::Contact, contact_id.trim())?;
        if self
            .press_list_members(&list.id)?
            .iter()
            .any(|m| m.contact_id == contact.id)
        {
            return Err(invalid("duplicate"));
        }
        self.press_save(
            Kind::ListMember,
            "",
            json!({ "list_id": list.id, "contact_id": contact.id }),
        )
    }

    // --------------------------------------------------------- keywords

    /// The desk's tracked keywords, alphabetically (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_keywords(&self) -> Result<Vec<PressKeyword>> {
        let mut out = self.press_list(Kind::Keyword, |k: &mut PressKeyword, s| k.sync = s)?;
        out.sort_by_key(|k| k.keyword.to_lowercase());
        Ok(out)
    }

    /// Saves a keyword (offline, queued): once per desk, whatever its case.
    /// Its position moves only by a check.
    ///
    /// # Errors
    /// `InvalidPress` (`blank_keyword`, `too_long`, `duplicate`, `bad_url`,
    /// `not_found`, `no_organization`).
    pub(crate) fn press_save_keyword(&self, k: &PressKeyword) -> Result<String> {
        let keyword = required(&k.keyword, 200, "blank_keyword")?;
        let me = k.id.trim();
        if self
            .press_keywords()?
            .iter()
            .any(|o| o.keyword.trim().to_lowercase() == keyword.to_lowercase() && o.id != me)
        {
            return Err(invalid("duplicate"));
        }
        let target = if k.target_url.trim().is_empty() {
            String::new()
        } else {
            press_public_url(&k.target_url)?
        };
        self.press_save(
            Kind::Keyword,
            &k.id,
            json!({ "keyword": keyword, "target_url": target }),
        )
    }

    /// Records a human's check of a keyword's rank (1 to 100, or none when it
    /// is not in the first hundred): the old rank becomes the previous.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_position`, `not_found`, `no_organization`).
    pub(crate) fn press_check_keyword(&self, id: &str, position: Option<u8>) -> Result<()> {
        if position.is_some_and(|p| !(1..=100).contains(&p)) {
            return Err(invalid("bad_position"));
        }
        let k: PressKeyword = self.press_get(Kind::Keyword, id.trim())?;
        self.press_save(
            Kind::Keyword,
            &k.id,
            json!({ "position": position, "previous_position": k.position,
                    "checked_at": now_rfc3339() }),
        )?;
        Ok(())
    }

    // ---------------------------------------------------- AI-answer prompts

    /// The desk's tracked AI-answer prompts, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_geo_prompts(&self) -> Result<Vec<PressGeoPrompt>> {
        let mut out = self.press_list(Kind::GeoPrompt, |p: &mut PressGeoPrompt, s| p.sync = s)?;
        out.sort_by_key(|p| p.prompt.to_lowercase());
        Ok(out)
    }

    /// Saves a prompt to track (offline, queued): once per desk.
    ///
    /// # Errors
    /// `InvalidPress` (`blank_prompt`, `too_long`, `duplicate`, `bad_engine`,
    /// `not_found`, `no_organization`).
    pub(crate) fn press_save_geo_prompt(&self, p: &PressGeoPrompt) -> Result<String> {
        let prompt = required(&p.prompt, 1000, "blank_prompt")?;
        let me = p.id.trim();
        if self
            .press_geo_prompts()?
            .iter()
            .any(|o| o.prompt.trim().to_lowercase() == prompt.to_lowercase() && o.id != me)
        {
            return Err(invalid("duplicate"));
        }
        let engine = one_of(
            if p.engine.is_empty() {
                "chatgpt"
            } else {
                &p.engine
            },
            &["chatgpt", "perplexity", "gemini", "copilot", "other"],
            "bad_engine",
        )?;
        self.press_save(
            Kind::GeoPrompt,
            &p.id,
            json!({ "prompt": prompt, "engine": engine }),
        )
    }

    /// Records a person's spot-check: what the answer did, and their note.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_result`, `too_long`, `not_found`, `no_organization`).
    pub(crate) fn press_check_geo_prompt(&self, id: &str, result: &str, note: &str) -> Result<()> {
        let result = one_of(result, &["cited", "mentioned", "absent"], "bad_result")?;
        let p: PressGeoPrompt = self.press_get(Kind::GeoPrompt, id.trim())?;
        self.press_save(
            Kind::GeoPrompt,
            &p.id,
            json!({ "result": result, "note": text(note, 2000)?, "note_source": "manual",
                    "checked_via": "manual", "checked_at": now_rfc3339() }),
        )?;
        Ok(())
    }

    // ------------------------------------------------------------ feeds

    /// The desk's feeds (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_feeds(&self) -> Result<Vec<PressFeed>> {
        let mut out = self.press_list(Kind::Feed, |f: &mut PressFeed, s| f.sync = s)?;
        out.sort_by(|a, b| {
            a.label
                .to_lowercase()
                .cmp(&b.label.to_lowercase())
                .then(a.url.cmp(&b.url))
        });
        Ok(out)
    }

    /// Saves a feed (offline, queued): a public address, once per desk.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_url`, `duplicate`, `too_long`, `not_found`,
    /// `no_organization`).
    pub(crate) fn press_save_feed(&self, f: &PressFeed) -> Result<String> {
        let url = press_public_url(&f.url)?;
        let me = f.id.trim();
        if self
            .press_feeds()?
            .iter()
            .any(|o| o.url == url && o.id != me)
        {
            return Err(invalid("duplicate"));
        }
        self.press_save(
            Kind::Feed,
            &f.id,
            json!({ "url": url, "label": text(&f.label, 200)? }),
        )
    }

    // ----------------------------------------------------------- briefs

    /// The desk's briefs, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_briefs(&self) -> Result<Vec<PressBrief>> {
        let mut out = self.press_list(Kind::Brief, |b: &mut PressBrief, s| b.sync = s)?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Saves a brief (offline, queued).
    ///
    /// # Errors
    /// `InvalidPress` (`blank_title`, `bad_kind`, `too_long`, `not_found`,
    /// `no_organization`).
    pub(crate) fn press_save_brief(&self, b: &PressBrief) -> Result<String> {
        if b.title_en.trim().is_empty() && b.title_fr.trim().is_empty() {
            return Err(invalid("blank_title"));
        }
        let kind = one_of(
            if b.kind.is_empty() {
                "interview_prep"
            } else {
                &b.kind
            },
            &["interview_prep", "crisis", "coverage_summary"],
            "bad_kind",
        )?;
        self.press_save(
            Kind::Brief,
            &b.id,
            json!({ "kind": kind,
                    "title_en": text(&b.title_en, 300)?, "title_fr": text(&b.title_fr, 300)?,
                    "body_en": text(&b.body_en, 20000)?, "body_fr": text(&b.body_fr, 20000)? }),
        )
    }

    // ----------------------------------------------------------- assets

    /// The desk's press kit (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_assets(&self) -> Result<Vec<PressAsset>> {
        let mut out = self.press_list(Kind::Asset, |a: &mut PressAsset, s| a.sync = s)?;
        out.sort_by_key(|a| a.title.to_lowercase());
        Ok(out)
    }

    /// Saves a press-kit asset (offline, queued); never one in the newsroom,
    /// which comes out first. Showing it there is its own act
    /// ([`Core::press_set_asset_visible`]).
    ///
    /// # Errors
    /// `InvalidPress` (`blank_title`, `bad_kind`, `too_long`, `published`,
    /// `not_found`, `no_organization`).
    pub(crate) fn press_save_asset(&self, a: &PressAsset) -> Result<String> {
        if !a.id.trim().is_empty() {
            let before: PressAsset = self.press_get(Kind::Asset, a.id.trim())?;
            if before.newsroom_visible {
                return Err(invalid("published"));
            }
        }
        let kind = one_of(
            if a.kind.is_empty() {
                "boilerplate"
            } else {
                &a.kind
            },
            &["logo", "boilerplate", "photo", "fact_sheet", "other"],
            "bad_kind",
        )?;
        self.press_save(
            Kind::Asset,
            &a.id,
            json!({ "kind": kind, "title": required(&a.title, 300, "blank_title")?,
                    "body_en": text(&a.body_en, 20000)?, "body_fr": text(&a.body_fr, 20000)?,
                    "newsroom_visible": false }),
        )
    }

    /// Uploads a press-kit asset's file (online), checks its bytes, and
    /// links the server's private object to the row. A logo or photo is PNG,
    /// JPEG or WebP; a fact sheet is a PDF. The row must already be on the
    /// server: save and sync a new asset first.
    ///
    /// # Errors
    /// `InvalidPress` (`empty_file`, `file_too_large`, `unsupported_file`,
    /// `pending_sync`, `published`, `organization_closing`, `not_found`,
    /// `no_organization`); `Rejected` (the server's codes); `Offline`.
    pub(crate) fn press_upload_asset_file(&self, id: &str, bytes: &[u8]) -> Result<String> {
        const MAX_FILE: usize = 5 * 1024 * 1024;
        let m = self.press_active()?;
        if m.closing {
            return Err(invalid("organization_closing"));
        }
        let a: PressAsset = self.press_get(Kind::Asset, id.trim())?;
        if a.newsroom_visible {
            return Err(invalid("published"));
        }
        if bytes.is_empty() {
            return Err(invalid("empty_file"));
        }
        if bytes.len() > MAX_FILE {
            return Err(invalid("file_too_large"));
        }
        let pending = self
            .press_assets()?
            .into_iter()
            .find(|x| x.id == a.id)
            .is_some_and(|x| x.sync.pending);
        if pending {
            return Err(invalid("pending_sync"));
        }
        let png = bytes.len() > 8 && bytes[..4] == [0x89, 0x50, 0x4e, 0x47];
        let jpeg = bytes.len() > 3 && bytes[..3] == [0xff, 0xd8, 0xff];
        let webp = bytes.len() > 12
            && bytes[..4] == [0x52, 0x49, 0x46, 0x46]
            && bytes[8..12] == [0x57, 0x45, 0x42, 0x50];
        let pdf = bytes.len() > 5 && bytes[..5] == [0x25, 0x50, 0x44, 0x46, 0x2d];
        let image = png || jpeg || webp;
        let ok = match a.kind.as_str() {
            "logo" | "photo" => image,
            "fact_sheet" => pdf,
            _ => false,
        };
        if !ok {
            return Err(invalid("unsupported_file"));
        }
        let answer = self.press_ai(json!({
            "kind": "upload-asset",
            "asset_id": a.id,
            "data": crate::press_ops::base64(bytes),
        }))?;
        let key = answer["storage_key"]
            .as_str()
            .ok_or_else(|| crate::CoreError::Server("bad_answer".into()))?;
        let object = key
            .strip_prefix(&format!("{}/{}/", m.organization_id, a.id))
            .ok_or_else(|| crate::CoreError::Server("bad_answer".into()))?;
        Uuid::parse_str(object).map_err(|_| crate::CoreError::Server("bad_answer".into()))?;
        self.press_save(Kind::Asset, &a.id, json!({ "storage_key": key }))?;
        Ok(key.to_owned())
    }

    /// Shows a press-kit asset in the public newsroom, or takes it out: the
    /// human act. Its text, when it has any, is needed in both languages; a
    /// logo or photo needs its file.
    ///
    /// # Errors
    /// `InvalidPress` (`not_bilingual`, `no_file`, `not_found`, `no_organization`).
    pub(crate) fn press_set_asset_visible(&self, id: &str, visible: bool) -> Result<()> {
        let a: PressAsset = self.press_get(Kind::Asset, id.trim())?;
        if visible {
            let has_text = !a.body_en.trim().is_empty() || !a.body_fr.trim().is_empty();
            if has_text && (a.body_en.trim().is_empty() || a.body_fr.trim().is_empty()) {
                return Err(invalid("not_bilingual"));
            }
            let needs_file = matches!(a.kind.as_str(), "logo" | "photo");
            if needs_file && a.storage_key.as_deref().is_none_or(|k| k.trim().is_empty()) {
                return Err(invalid("no_file"));
            }
            if !has_text && !needs_file {
                return Err(invalid("not_bilingual"));
            }
        }
        self.press_save(Kind::Asset, &a.id, json!({ "newsroom_visible": visible }))?;
        Ok(())
    }

    // --------------------------------------------------------- deleting

    /// Deletes a record (offline, queued). What went out stays: a release in
    /// the newsroom or a visible asset comes out first (`published`); a
    /// pitch once sent is kept (`sent_kept`). A list takes its members with
    /// it.
    ///
    /// `kind` is the record's kind: `campaign`, `content`, `release`,
    /// `outlet`, `contact`, `pitch`, `mention`, `list`, `list_member`,
    /// `keyword`, `geo_prompt`, `feed`, `brief`, `asset`.
    ///
    /// # Errors
    /// `InvalidPress` (`published`, `sent_kept`, `not_found`, `no_organization`).
    pub(crate) fn press_delete_record(&self, kind: &str, id: &str) -> Result<()> {
        let id = id.trim();
        let k = match kind {
            "campaign" => Kind::Campaign,
            "content" => Kind::Content,
            "release" => {
                let r: crate::press::PressRelease = self.press_get(Kind::Release, id)?;
                if r.newsroom_state == "published" {
                    return Err(invalid("published"));
                }
                Kind::Release
            }
            "outlet" => Kind::Outlet,
            "contact" => Kind::Contact,
            "pitch" => {
                let p: crate::press::PressPitch = self.press_get(Kind::Pitch, id)?;
                if p.status != "drafted" {
                    return Err(invalid("sent_kept"));
                }
                Kind::Pitch
            }
            "mention" => Kind::Mention,
            // The server cascades a list delete to its members in the same
            // transaction. Queueing independent member deletes would let them
            // commit even when the list delete itself conflicts.
            "list" => Kind::List,
            "list_member" => Kind::ListMember,
            "keyword" => Kind::Keyword,
            "geo_prompt" => Kind::GeoPrompt,
            "feed" => Kind::Feed,
            "brief" => Kind::Brief,
            "asset" => {
                let a: PressAsset = self.press_get(Kind::Asset, id)?;
                if a.newsroom_visible {
                    return Err(invalid("published"));
                }
                Kind::Asset
            }
            _ => return Err(invalid("not_found")),
        };
        self.press_delete(k, id)
    }

    // --------------------------------------------------------- newsroom

    /// The active organization's public newsroom address in `lang`
    /// (`/newsroom/<org>` or `/fr/salle-de-presse/<org>`), or of one of its
    /// releases when `release_id` is given and that release is in the
    /// newsroom (offline). `None` for a release that is not.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_language`, `not_found`, `no_organization`).
    pub(crate) fn press_newsroom_url(
        &self,
        lang: &str,
        release_id: Option<&str>,
    ) -> Result<Option<String>> {
        let m = self.press_active()?;
        let base = match lang {
            "en" => format!("{}/newsroom/{}", crate::press::PRESS_NEWSROOM_BASE, m.slug),
            "fr" => format!(
                "{}/fr/salle-de-presse/{}",
                crate::press::PRESS_NEWSROOM_BASE,
                m.slug
            ),
            _ => return Err(invalid("bad_language")),
        };
        let Some(id) = release_id else {
            return Ok(Some(base));
        };
        let r: crate::press::PressRelease = self.press_get(Kind::Release, id.trim())?;
        Ok((r.newsroom_state == "published" && !r.slug.is_empty())
            .then(|| format!("{base}/{}", r.slug)))
    }

    /// The active organization's newsroom contact email, as last read
    /// (offline); empty when none is set.
    ///
    /// # Errors
    /// `InvalidPress("no_organization")`; a store failure.
    pub(crate) fn press_newsroom_email(&self) -> Result<String> {
        let m = self.press_active()?;
        Ok(self
            .db()
            .meta_get(&format!(
                "{}{}",
                crate::press::NEWSROOM_EMAIL,
                m.organization_id
            ))?
            .unwrap_or_default())
    }

    /// Sets the newsroom's contact email (online; owners and admins). Empty
    /// clears it.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_email`, `not_allowed`, `no_organization`);
    /// `Offline`, `SignedOut`.
    pub(crate) fn press_set_newsroom_email(&self, email: &str) -> Result<()> {
        let m = self.press_active()?;
        let email = email.trim();
        let ok = email.is_empty() || crate::press::press_plausible_email(email);
        if !ok {
            return Err(invalid("bad_email"));
        }
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        self.press_rpc(
            "press_set_newsroom_email",
            &json!({ "p_org": m.organization_id, "p_email": email }),
        )?;
        self.db().meta_set(
            &format!("{}{}", crate::press::NEWSROOM_EMAIL, m.organization_id),
            (!email.is_empty()).then_some(email),
        )
    }

    // ------------------------------------------- what the server keeps

    /// The review queue's pending proposals, newest first, as last synced
    /// (offline). Resolving one is online, through `press-ai`.
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_suggestions(&self) -> Result<Vec<PressSuggestion>> {
        let rows: Vec<SuggestionRow> =
            self.press_list(Kind::Suggestion, |_: &mut SuggestionRow, _| {})?;
        let mut out: Vec<PressSuggestion> = rows
            .into_iter()
            .map(|r| PressSuggestion {
                id: r.id,
                kind: r.kind,
                title_en: r.title_en,
                title_fr: r.title_fr,
                payload: r.payload.to_string(),
                source: r.source,
                created_at: r.created_at,
            })
            .collect();
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// The sweep's latest runs, newest first, as last synced (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_desk_runs(&self) -> Result<Vec<PressDeskRun>> {
        let rows: Vec<RunRow> = self.press_list(Kind::DeskRun, |_: &mut RunRow, _| {})?;
        let mut out: Vec<PressDeskRun> = rows
            .into_iter()
            .map(|r| PressDeskRun {
                kind: r.kind,
                status: r.status,
                feeds_polled: r.feeds_polled,
                items_added: r.items_added,
                prompts_checked: r.prompts_checked,
                created_at: r.created_at,
            })
            .collect();
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    // ----------------------------------------------------------- report

    /// The month's report (`month` as `YYYY-MM`; `today` as `YYYY-MM-DD`,
    /// the reader's day), from stored rows only. A day is the reader's:
    /// `today` and every date are read as the dates they name.
    ///
    /// # Errors
    /// `InvalidPress("bad_date")`; a store failure.
    pub(crate) fn press_report(&self, month: &str, today: &str) -> Result<PressReport> {
        let this_month = month_of(Some(today)).ok_or_else(|| invalid("bad_date"))?;
        let month =
            month_of(Some(&format!("{}-01", month.trim()))).ok_or_else(|| invalid("bad_date"))?;
        let in_month = |v: Option<&str>| month_of(v).as_deref() == Some(month.as_str());

        let mentions = self.press_mentions()?;
        let content = self.press_content()?;
        let campaigns = self.press_campaigns()?;
        let keywords = self.press_keywords()?;
        let prompts = self.press_geo_prompts()?;
        let outlets = self.press_outlets()?;

        let mut months: Vec<String> = mentions
            .iter()
            .filter_map(|m| month_of(m.published_at.as_deref()))
            .chain(
                content
                    .iter()
                    .filter_map(|c| month_of(c.published_at.as_deref())),
            )
            .chain(
                keywords
                    .iter()
                    .filter_map(|k| month_of(k.checked_at.as_deref())),
            )
            .chain(
                prompts
                    .iter()
                    .filter_map(|p| month_of(p.checked_at.as_deref())),
            )
            .chain(
                campaigns
                    .iter()
                    .filter_map(|c| month_of(c.created_at.as_deref())),
            )
            .chain([this_month])
            .collect();
        months.sort();
        months.dedup();
        months.reverse();

        let covered: Vec<&PressMention> = mentions
            .iter()
            .filter(|m| in_month(m.published_at.as_deref()))
            .collect();
        let top = top_outlets(&covered, &outlets);

        let checked_keywords: Vec<_> = keywords
            .iter()
            .filter(|k| in_month(k.checked_at.as_deref()))
            .collect();
        let checked_prompts: Vec<_> = prompts
            .iter()
            .filter(|p| in_month(p.checked_at.as_deref()) && p.result != "unchecked")
            .collect();
        let status = |s: &str| count(campaigns.iter().filter(|c| c.status == s).count());
        let tone = |t: &str| count(covered.iter().filter(|m| m.sentiment == t).count());
        let result = |r: &str| count(checked_prompts.iter().filter(|p| p.result == r).count());
        Ok(PressReport {
            month: month.clone(),
            months,
            coverage: count(covered.len()),
            positive: tone("positive"),
            neutral: tone("neutral"),
            negative: tone("negative"),
            top_outlets: top,
            content_published: count(
                content
                    .iter()
                    .filter(|c| c.status == "published" && in_month(c.published_at.as_deref()))
                    .count(),
            ),
            campaigns_draft: status("draft"),
            campaigns_active: status("active"),
            campaigns_paused: status("paused"),
            campaigns_done: status("done"),
            keywords_checked: count(checked_keywords.len()),
            keywords_up: moved(&checked_keywords, Move::Up),
            keywords_down: moved(&checked_keywords, Move::Down),
            keywords_flat: moved(&checked_keywords, Move::Flat),
            prompts_checked: count(checked_prompts.len()),
            prompts_cited: result("cited"),
            prompts_mentioned: result("mentioned"),
            prompts_absent: result("absent"),
            prompts_auto: count(
                checked_prompts
                    .iter()
                    .filter(|p| p.checked_via == "auto")
                    .count(),
            ),
            prompts_manual: count(
                checked_prompts
                    .iter()
                    .filter(|p| p.checked_via != "auto")
                    .count(),
            ),
        })
    }
}

// ── Paige's suggestions (ADR-0034) ───────────────────────────────────

/// Press: a pitch whose follow-up day has come (approving opens it; the
/// person writes and sends).
pub const PRESS_FOLLOW_UP: &str = "press.follow_up";
/// Press: two or more of one campaign's follow-ups due, as one reminder.
pub const PRESS_FOLLOW_UPS: &str = "press.follow_ups";
/// Press: a campaign past its end, marked done.
pub const PRESS_CLOSE_CAMPAIGN: &str = "press.close_campaign";
/// Press: one of the review queue's items, accepted or dismissed here.
pub const PRESS_SERVER_SUGGESTION: &str = "press.server_suggestion";

#[cfg(feature = "agent")]
#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl PressCoreRef<'_> {
    /// Paige's proposals, from the desk on the device at `now`: each pitch
    /// sent with no outcome yet whose follow-up day has come (`remind`;
    /// nothing is written or sent for the person); each campaign active or
    /// paused past its end, marked done (`record`); and each item of the
    /// review queue, by what accepting it changes (a memory `record`, the
    /// rest `record`), accepted online or dismissed.
    pub(crate) fn press_agent_candidates(
        &self,
        now: time::OffsetDateTime,
    ) -> Result<Vec<crate::agent::Candidate>> {
        use crate::agent::Candidate;
        if self.press_active_membership()?.is_none() {
            return Ok(Vec::new());
        }
        let today = now.date().to_string();
        let mut out = Vec::new();
        let campaigns = self.press_campaigns()?;
        // Follow-ups due, by campaign: two or more of one campaign are one
        // grouped reminder; the rest one each.
        let mut due: std::collections::BTreeMap<
            Option<String>,
            Vec<(crate::press::PressPitch, String)>,
        > = std::collections::BTreeMap::new();
        for p in self.press_pitches()? {
            let Some(on) = p.follow_up_on.clone() else {
                continue;
            };
            if p.status != "sent" || on.get(..10).unwrap_or_default() > today.as_str() {
                continue;
            }
            due.entry(p.campaign_id.clone()).or_default().push((p, on));
        }
        for (campaign, pitches) in due {
            let name = campaign
                .as_ref()
                .and_then(|id| campaigns.iter().find(|c| &c.id == id))
                .map(|c| c.name.clone());
            if let (Some(id), Some(name)) = (campaign.as_ref(), name)
                && pitches.len() > 1
            {
                let key: Vec<String> = pitches
                    .iter()
                    .map(|(p, on)| format!("{}:{on}", p.id))
                    .collect();
                out.push(Candidate {
                    kind: "remind",
                    action: PRESS_FOLLOW_UPS,
                    dedupe: format!("press.follow_ups:{id}:{}", key.join(",")),
                    subject: vec![id.clone()],
                    args: vec![name, pitches.len().to_string()],
                    payload: json!({
                        "campaign": id,
                        "steps": pitches.iter().map(|(p, on)| json!({
                            "action": PRESS_FOLLOW_UP,
                            "args": [p.subject_en, p.subject_fr, on],
                        })).collect::<Vec<_>>(),
                    }),
                    sources: pitches.iter().map(|(p, _)| p.id.clone()).collect(),
                });
                continue;
            }
            for (p, on) in pitches {
                out.push(Candidate {
                    kind: "remind",
                    action: PRESS_FOLLOW_UP,
                    dedupe: format!("press.follow_up:{}:{on}", p.id),
                    subject: vec![p.id.clone()],
                    args: vec![p.subject_en.clone(), p.subject_fr.clone(), on],
                    payload: json!({ "pitch": p.id }),
                    sources: vec![p.id.clone()],
                });
            }
        }
        for c in campaigns {
            let Some(ends) = c.ends_on.clone() else {
                continue;
            };
            if !matches!(c.status.as_str(), "active" | "paused")
                || ends.get(..10).unwrap_or_default() >= today.as_str()
            {
                continue;
            }
            out.push(Candidate {
                kind: "record",
                action: PRESS_CLOSE_CAMPAIGN,
                dedupe: format!("press.close:{}:{ends}", c.id),
                subject: vec![c.id.clone()],
                args: vec![c.name.clone(), ends],
                payload: json!({ "campaign": c.id }),
                sources: vec![c.id.clone()],
            });
        }
        for sg in self.press_suggestions()? {
            out.push(Candidate {
                // Match the server's authority kind: persistent retention is
                // `record`; a newsroom handoff is `send` even though the
                // publish itself still needs the release's own human act.
                kind: if sg.kind == "newsroom_publish" {
                    "send"
                } else {
                    "record"
                },
                action: PRESS_SERVER_SUGGESTION,
                dedupe: format!("press.suggestion:{}", sg.id),
                subject: vec![sg.id.clone()],
                args: vec![sg.title_en.clone(), sg.title_fr.clone(), sg.kind.clone()],
                payload: json!({ "suggestion": sg.id }),
                sources: vec![sg.id.clone()],
            });
        }
        Ok(out)
    }

    pub(crate) fn press_agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        let s = |k: &str| payload[k].as_str().unwrap_or_default().to_owned();
        match action {
            PRESS_FOLLOW_UP | PRESS_FOLLOW_UPS => Ok(Value::Null),
            PRESS_CLOSE_CAMPAIGN => {
                let c = self
                    .press_campaigns()?
                    .into_iter()
                    .find(|c| c.id == s("campaign"))
                    .ok_or_else(|| crate::error::CoreError::Rejected("gone".into()))?;
                // Approval can come days after the look. Re-check why the
                // proposal existed: a campaign already ended by hand, or one
                // whose end moved forward, is the person's record now.
                let today = time::OffsetDateTime::now_utc().date().to_string();
                let due = c
                    .ends_on
                    .as_deref()
                    .and_then(|d| d.get(..10))
                    .is_some_and(|d| d < today.as_str());
                if !matches!(c.status.as_str(), "active" | "paused") || !due {
                    return Err(crate::error::CoreError::Rejected("changed".into()));
                }
                self.press_save_campaign(&crate::press::PressCampaign {
                    status: "done".into(),
                    ..c
                })?;
                Ok(Value::Null)
            }
            PRESS_SERVER_SUGGESTION => {
                let id = s("suggestion");
                if !self.press_suggestions()?.iter().any(|x| x.id == id) {
                    return Err(crate::error::CoreError::Rejected("gone".into()));
                }
                let made = self.press_resolve_suggestion_result(&id, true)?;
                Ok(made["memory_id"].as_str().map_or(Value::Null, |id| {
                    json!({
                        "memory": id,
                    })
                }))
            }
            _ => Err(crate::error::CoreError::Rejected("unknown_action".into())),
        }
    }

    #[allow(clippy::unused_self, clippy::unnecessary_wraps)]
    pub(crate) fn press_agent_can_undo(&self, action: &str, undo: &Value) -> Result<bool> {
        Ok(action == PRESS_SERVER_SUGGESTION && undo["memory"].as_str().is_some())
    }

    pub(crate) fn press_agent_undo(&self, action: &str, undo: &Value) -> Result<()> {
        if action == PRESS_SERVER_SUGGESTION {
            let id = undo["memory"]
                .as_str()
                .ok_or_else(|| crate::error::CoreError::Rejected("cannot_undo".into()))?;
            self.press_forget_memory(id)?;
            return Ok(());
        }
        Err(crate::error::CoreError::Rejected("cannot_undo".into()))
    }

    pub(crate) fn press_agent_declined(&self, action: &str, payload: &Value) -> Result<()> {
        if action == PRESS_SERVER_SUGGESTION {
            let id = payload["suggestion"].as_str().unwrap_or_default();
            if self.press_suggestions()?.iter().any(|x| x.id == id) {
                self.press_resolve_suggestion(id, false)?;
            }
        }
        Ok(())
    }
}
