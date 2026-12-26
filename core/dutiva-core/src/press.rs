//! Dutiva Press's desk (ADR-0022): an organization's press work, cached on
//! the device and synced, as HR's workspace is (ADR-0020).
//!
//! - **The door:** claim any invitation waiting for this email, read the
//!   member's organizations, or create one (self-serve; its creator is its
//!   owner). Leaving keeps the last owner.
//! - **The desk's book:** campaigns, content, releases, outlets, contacts,
//!   pitches and mentions, one row shape on the device (the server row as
//!   JSON) with the per-row revision outbox. Every member reads and writes
//!   the organization's book; the server decides (RLS).
//! - **The rules** (the specs' `DESK.md`): a campaign moves
//!   `draft → active ⇄ paused → done`; content is scheduled only with a
//!   time and published only with the address a human gives; a release
//!   reaches the newsroom only by its own act, with both languages; a
//!   pitch is `sent` only when a human says so, and has an outcome only
//!   after; a mention's address is unwrapped and kept once per
//!   organization; budgets are exact decimals.
//! - **What the desk shows:** the editorial calendar (campaign spans,
//!   scheduled content, release dates, pitch follow-ups) and the Desk's
//!   counts, from the stored rows only.
//!
//! The desk records; humans publish: nothing here sends, posts or
//! publishes outside the desk.

use std::fmt::Write as _;

use rusqlite::{OptionalExtension, params};
use rust_decimal::Decimal;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use time::macros::format_description;
use time::{Date, Duration};
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::error::{CoreError, Result};
use crate::remote::Session;
use crate::store::Store;

pub use dutiva_types::press::{PressCalendarItem, PressDeskCounts};

const ACTIVE_ORG: &str = "press_active_organization";
/// Meta key prefix for an organization's newsroom contact email.
pub(crate) const NEWSROOM_EMAIL: &str = "press_newsroom_email:";
/// Meta key prefix for an organization's own website.
pub(crate) const ORG_WEBSITE: &str = "press_org_website:";
/// Where the public newsroom is served (ADR-0022, decision 6).
pub const PRESS_NEWSROOM_BASE: &str = "https://press.dutiva.ca";

pub(crate) fn invalid(code: &str) -> CoreError {
    CoreError::InvalidPress(code.to_owned())
}

/// A row deleted on this device, waiting for the server to delete it too.
const DELETED: &str = "_deleted";
/// Durable identity of this exact local mutation, never sent as row data.
const OP_ID: &str = "_op_id";
/// The authoritative row last read beside a conflicted local copy. It stays
/// device-local and is removed once the conflict is resolved.
const SERVER_BODY: &str = "_server_body";
/// Whether the conflicted local mutation was a delete. The visible row is
/// restored while the conflict waits, so this bit preserves the member's
/// intent without sending it as row data.
const CONFLICT_DELETE: &str = "_conflict_delete";

pub(crate) fn is_deleted(v: &Value) -> bool {
    v.get(DELETED).and_then(Value::as_bool) == Some(true)
}

// ------------------------------------------------------------------ types

/// One of the member's organizations, as last read.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PressMembership {
    /// The organization's id.
    pub organization_id: String,
    /// Its name.
    pub name: String,
    /// Its address-safe name (`erable-cie`).
    pub slug: String,
    /// `owner`, `admin` or `member`.
    pub role: String,
    /// Whether the organization is closed, waiting for its purge day.
    pub closing: bool,
    /// After when the server purges it unless an owner takes the closing back
    /// (RFC 3339; only while `closing`).
    pub purge_after: Option<String>,
}

impl PressMembership {
    /// Whether this member manages the team.
    #[must_use]
    pub fn manages(&self) -> bool {
        matches!(self.role.as_str(), "owner" | "admin")
    }
}

/// Someone on the active organization's team (online).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressTeamMember {
    /// Their auth user id.
    pub user_id: String,
    /// Their sign-in email.
    pub email: String,
    /// `owner`, `admin` or `member`.
    pub role: String,
    /// When they joined (RFC 3339).
    pub joined_at: Option<String>,
}

/// An invitation waiting to be claimed (online).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressInvitation {
    /// Its id.
    pub id: String,
    /// The address invited.
    pub email: String,
    /// `admin` or `member`.
    pub role: String,
    /// When it was sent (RFC 3339).
    pub created_at: Option<String>,
}

/// Where the member stands after signing in.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PressDoor {
    /// In at least one organization; the active one is set.
    Member(Vec<PressMembership>),
    /// Signed in, in no organization: they create one (self-serve).
    NeedsOrganization,
}

/// A record's sync state on this device.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct PressSyncState {
    /// Changed here and not yet accepted by the server.
    pub pending: bool,
    /// The server's refusal code, if it refused the last change.
    pub error: Option<String>,
}

/// `PostgREST` sends a `numeric` as a JSON number, while a locally entered
/// budget is already its exact decimal string. Accept both, normalized the
/// same way; anything else is not a budget the desk can show.
fn wire_budget<'de, D>(deserializer: D) -> std::result::Result<Option<String>, D::Error>
where
    D: serde::Deserializer<'de>,
{
    use serde::de::Error as _;

    let value = Option::<Value>::deserialize(deserializer)?;
    match value {
        None | Some(Value::Null) => Ok(None),
        Some(Value::String(s)) if s.trim().is_empty() => Ok(None),
        Some(Value::String(s)) => crate::money::parse_decimal_exact(s.trim())
            .map(crate::money::to_wire)
            .map(Some)
            .ok_or_else(|| D::Error::custom("bad_decimal")),
        Some(Value::Number(n)) => crate::money::parse_decimal_exact(&n.to_string())
            .map(crate::money::to_wire)
            .map(Some)
            .ok_or_else(|| D::Error::custom("bad_decimal")),
        Some(_) => Err(D::Error::custom("bad_decimal")),
    }
}

/// A campaign (`press_campaigns`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressCampaign {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// `mixed`, `social`, `search`, `display`, `email`, `press`, `events`, `other`.
    pub channel: String,
    /// `draft`, `active`, `paused`, `done`.
    pub status: String,
    /// What it is for.
    pub objective: String,
    /// Its budget in Canadian dollars, exact (`1500.50`), if any.
    #[serde(deserialize_with = "wire_budget")]
    pub budget_cad: Option<String>,
    /// First day (`YYYY-MM-DD`).
    pub starts_on: Option<String>,
    /// Last day.
    pub ends_on: Option<String>,
    /// When it was made (RFC 3339).
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// A piece of content (`press_content_items`): EN and FR side by side.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressContent {
    /// Its id (empty for a new one).
    pub id: String,
    /// The campaign it belongs to.
    pub campaign_id: Option<String>,
    /// `post`, `ad`, `article`, `brief`.
    pub kind: String,
    /// Its title in English.
    pub title_en: String,
    /// Its title in French.
    pub title_fr: String,
    /// Its body in English.
    pub body_en: String,
    /// Its body in French.
    pub body_fr: String,
    /// Where it goes (free text).
    pub channel: String,
    /// `draft`, `scheduled`, `published`.
    pub status: String,
    /// When it is meant to go out (RFC 3339): intent, not automation.
    pub scheduled_for: Option<String>,
    /// Where a human says it went out.
    pub published_url: String,
    /// When a human marked it published.
    pub published_at: Option<String>,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// A press release (`press_releases`): first-class, bilingual.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressRelease {
    /// Its id (empty for a new one).
    pub id: String,
    /// The campaign it belongs to.
    pub campaign_id: Option<String>,
    /// Its address in the newsroom (`spring-launch`), unique per organization.
    pub slug: String,
    /// Headline in English.
    pub title_en: String,
    /// Headline in French.
    pub title_fr: String,
    /// Body in English.
    pub body_en: String,
    /// Body in French.
    pub body_fr: String,
    /// `draft`, `scheduled`, `newsroom`.
    pub state: String,
    /// When it is meant to go out (intent).
    pub scheduled_for: Option<String>,
    /// When a human published it to the newsroom.
    pub published_at: Option<String>,
    /// `internal` or `published`.
    pub newsroom_state: String,
    /// When it was made.
    pub created_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// An outlet (`press_outlets`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressOutlet {
    /// Its id (empty for a new one).
    pub id: String,
    /// Its name.
    pub name: String,
    /// `print`, `broadcast`, `online`, `podcast`, `newsletter`, `other`.
    pub kind: String,
    /// `national`, `regional`, `local`.
    pub market: String,
    /// `en`, `fr`, `bilingual`.
    pub language: String,
    /// Its website.
    pub website: String,
    /// A note.
    pub note: String,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// A media contact (`press_media_contacts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressContact {
    /// Its id (empty for a new one).
    pub id: String,
    /// Their outlet, if recorded.
    pub outlet_id: Option<String>,
    /// Their name.
    pub name: String,
    /// What they cover.
    pub beat: String,
    /// Their email (the pitch's mailto goes there).
    pub email: String,
    /// A note.
    pub note: String,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// A pitch (`press_pitches`): drafted here, sent by a human's own mail.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressPitch {
    /// Its id (empty for a new one).
    pub id: String,
    /// Who it is for.
    pub contact_id: Option<String>,
    /// Their outlet.
    pub outlet_id: Option<String>,
    /// The campaign it serves.
    pub campaign_id: Option<String>,
    /// Subject in English.
    pub subject_en: String,
    /// Subject in French.
    pub subject_fr: String,
    /// Body in English.
    pub body_en: String,
    /// Body in French.
    pub body_fr: String,
    /// `drafted`, `sent`, `replied`, `coverage`, `declined`, `none`.
    pub status: String,
    /// When a human said they sent it.
    pub sent_at: Option<String>,
    /// What came of it.
    pub outcome_note: String,
    /// When to follow up (`YYYY-MM-DD`).
    pub follow_up_on: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

/// A mention: coverage the desk logged (`press_mentions`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(default)]
pub struct PressMention {
    /// Its id (empty for a new one).
    pub id: String,
    /// The outlet, if recorded.
    pub outlet_id: Option<String>,
    /// The campaign it answers, if any.
    pub campaign_id: Option<String>,
    /// Where it appeared (as shown).
    pub source: String,
    /// Its headline.
    pub title: String,
    /// Its address, unwrapped.
    pub url: String,
    /// The human's mark: `positive`, `neutral`, `negative`.
    pub sentiment: String,
    /// The machine's suggestion, shown apart, never blended.
    pub sentiment_auto: Option<String>,
    /// When it was published (RFC 3339).
    pub published_at: Option<String>,
    /// Its sync state.
    #[serde(skip)]
    pub sync: PressSyncState,
}

// ------------------------------------------------------------------- kinds

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Kind {
    Campaign,
    Content,
    Release,
    Outlet,
    Contact,
    Pitch,
    Mention,
    List,
    ListMember,
    Keyword,
    GeoPrompt,
    Feed,
    Brief,
    Asset,
    /// The review queue: read here, resolved through `press-ai`.
    Suggestion,
    /// The sweep's run records: read only.
    DeskRun,
    /// A conversation with Paige on `dutiva`, kept here to read offline;
    /// never sent (the server keeps its own).
    PaigeThread,
    /// A conversation with Paige on `device` or `own`: on this device only.
    PaigeLocal,
}

impl Kind {
    const ALL: [Self; 16] = [
        Self::Campaign,
        Self::Content,
        Self::Release,
        Self::Outlet,
        Self::Contact,
        Self::Pitch,
        Self::Mention,
        Self::List,
        Self::ListMember,
        Self::Keyword,
        Self::GeoPrompt,
        Self::Feed,
        Self::Brief,
        Self::Asset,
        Self::Suggestion,
        Self::DeskRun,
    ];

    fn code(self) -> &'static str {
        match self {
            Self::Campaign => "campaign",
            Self::Content => "content",
            Self::Release => "release",
            Self::Outlet => "outlet",
            Self::Contact => "contact",
            Self::Pitch => "pitch",
            Self::Mention => "mention",
            Self::List => "list",
            Self::ListMember => "list_member",
            Self::Keyword => "keyword",
            Self::GeoPrompt => "geo_prompt",
            Self::Feed => "feed",
            Self::Brief => "brief",
            Self::Asset => "asset",
            Self::Suggestion => "suggestion",
            Self::DeskRun => "desk_run",
            Self::PaigeThread => "paige_thread",
            Self::PaigeLocal => "paige_local",
        }
    }

    fn table(self) -> &'static str {
        match self {
            Self::Campaign => "press_campaigns",
            Self::Content => "press_content_items",
            Self::Release => "press_releases",
            Self::Outlet => "press_outlets",
            Self::Contact => "press_media_contacts",
            Self::Pitch => "press_pitches",
            Self::Mention => "press_mentions",
            Self::List => "press_lists",
            Self::ListMember => "press_list_members",
            Self::Keyword => "press_keywords",
            Self::GeoPrompt => "press_geo_prompts",
            Self::Feed => "press_feeds",
            Self::Brief => "press_briefs",
            Self::Asset => "press_assets",
            Self::Suggestion => "press_suggestions",
            Self::DeskRun => "press_desk_runs",
            // Kept here only: not in `ALL`, so never read from or sent to
            // a table.
            Self::PaigeThread | Self::PaigeLocal => "",
        }
    }

    /// Whether the row carries who made it (`created_by`).
    fn has_created_by(self) -> bool {
        !matches!(
            self,
            Self::ListMember
                | Self::Suggestion
                | Self::DeskRun
                | Self::PaigeThread
                | Self::PaigeLocal
        )
    }

    /// What the sync reads of the server's rows, past the organization: the
    /// latest few runs; every other kind is whole or has its own complete scan.
    fn read_filter(self) -> &'static str {
        match self {
            Self::DeskRun => "&order=created_at.desc&limit=10",
            _ => "",
        }
    }
}

// ----------------------------------------------------------------- the rules

pub(crate) fn one_of(value: &str, allowed: &[&str], code: &str) -> Result<String> {
    if allowed.contains(&value) {
        Ok(value.to_owned())
    } else {
        Err(invalid(code))
    }
}

pub(crate) fn required(value: &str, max: usize, code: &str) -> Result<String> {
    let v = value.trim();
    if v.is_empty() {
        return Err(invalid(code));
    }
    if v.chars().count() > max {
        return Err(invalid("too_long"));
    }
    Ok(v.to_owned())
}

pub(crate) fn text(value: &str, max: usize) -> Result<String> {
    let v = value.trim();
    if v.chars().count() > max {
        return Err(invalid("too_long"));
    }
    Ok(v.to_owned())
}

pub(crate) fn day(value: Option<&str>) -> Result<Option<Date>> {
    match value.map(str::trim).filter(|v| !v.is_empty()) {
        None => Ok(None),
        Some(v) => Date::parse(
            v.get(..10).unwrap_or(v),
            format_description!("[year]-[month]-[day]"),
        )
        .map(Some)
        .map_err(|_| invalid("bad_date")),
    }
}

pub(crate) fn day_text(d: Date) -> String {
    format!("{:04}-{:02}-{:02}", d.year(), u8::from(d.month()), d.day())
}

/// A campaign's move, as the desk allows it: `draft → active`,
/// `active ⇄ paused`, `active | paused → done`; `done` is final.
fn campaign_moves(from: &str, to: &str) -> bool {
    from == to
        || matches!(
            (from, to),
            ("draft" | "paused", "active") | ("active" | "paused", "done") | ("active", "paused")
        )
}

/// A budget as exact Canadian dollars: zero or more, two decimals at most.
fn budget(value: Option<&str>) -> Result<Option<String>> {
    let Some(v) = value.map(str::trim).filter(|v| !v.is_empty()) else {
        return Ok(None);
    };
    let v = v
        .strip_prefix('$')
        .or_else(|| v.strip_suffix('$'))
        .unwrap_or(v)
        .trim();
    let d = crate::money::parse_member_decimal(v).ok_or_else(|| invalid("bad_amount"))?;
    if d.is_sign_negative() || d.scale() > 2 || d > Decimal::from(1_000_000_000) {
        return Err(invalid("bad_amount"));
    }
    Ok(Some(crate::money::to_wire(d)))
}

/// A newsroom address from a headline: lowercase ASCII words joined by
/// hyphens, accents folded.
#[must_use]
pub fn press_slug(title: &str) -> String {
    let mut out = String::new();
    let mut dash = false;
    for c in title.chars() {
        let folded = match c {
            'à' | 'â' | 'ä' | 'á' | 'ã' | 'å' | 'À' | 'Â' | 'Ä' | 'Á' => 'a',
            'ç' | 'Ç' => 'c',
            'é' | 'è' | 'ê' | 'ë' | 'É' | 'È' | 'Ê' | 'Ë' => 'e',
            'î' | 'ï' | 'í' | 'ì' | 'Î' | 'Ï' => 'i',
            'ô' | 'ö' | 'ó' | 'ò' | 'õ' | 'Ô' | 'Ö' => 'o',
            'û' | 'ü' | 'ú' | 'ù' | 'Û' | 'Ü' | 'Ù' => 'u',
            'ÿ' | 'ý' => 'y',
            'ñ' => 'n',
            c => c.to_ascii_lowercase(),
        };
        if folded.is_ascii_alphanumeric() {
            if dash && !out.is_empty() {
                out.push('-');
            }
            out.push(folded);
            dash = false;
        } else {
            dash = true;
        }
        if out.len() >= 80 {
            break;
        }
    }
    out
}

fn press_google_host(host: &str) -> bool {
    let bare = host.trim_end_matches('.');
    let bare = bare.strip_prefix("www.").unwrap_or(bare);
    let Some(rest) = bare.strip_prefix("google.") else {
        return false;
    };
    let labels = rest.split('.').collect::<Vec<_>>();
    (labels.len() == 1 && (2..=3).contains(&labels[0].len())
        || labels.len() == 2 && (2..=3).contains(&labels[0].len()) && labels[1].len() == 2)
        && labels
            .iter()
            .all(|s| s.bytes().all(|b| b.is_ascii_lowercase()))
}

/// A coverage address as the desk keeps it: a news aggregator's redirect
/// followed (`url=` or `q=`), tracking parameters and the fragment dropped,
/// the host lowercased, a trailing slash trimmed. Not a web address:
/// `bad_url`.
///
/// # Errors
/// `InvalidPress("bad_url")`.
pub fn press_unwrap_url(input: &str) -> Result<String> {
    let input = input.trim();
    if input.len() > 2000 {
        return Err(invalid("bad_url"));
    }
    let mut u = url::Url::parse(input).map_err(|_| invalid("bad_url"))?;
    for _ in 0..3 {
        let Some(host) = u.host_str().map(str::to_ascii_lowercase) else {
            break;
        };
        let redirect = press_google_host(&host) && u.path() == "/url";
        if !redirect {
            break;
        }
        let target = u
            .query_pairs()
            .find_map(|(k, v)| matches!(k.as_ref(), "url" | "q").then(|| v.into_owned()));
        let Some(target) = target else {
            break;
        };
        let Ok(next) = url::Url::parse(&target) else {
            break;
        };
        if !matches!(next.scheme(), "http" | "https") {
            break;
        }
        u = next;
    }

    if !matches!(u.scheme(), "http" | "https") || !u.username().is_empty() || u.password().is_some()
    {
        return Err(invalid("bad_url"));
    }
    let Some(host) = u.host() else {
        return Err(invalid("bad_url"));
    };
    match host {
        url::Host::Domain(domain) => {
            if domain.trim_end_matches('.').is_empty() || !domain.contains('.') {
                return Err(invalid("bad_url"));
            }
            if domain.ends_with('.') {
                let bare = domain.trim_end_matches('.').to_owned();
                if !bare.contains('.') || u.set_host(Some(&bare)).is_err() {
                    return Err(invalid("bad_url"));
                }
            }
        }
        url::Host::Ipv4(_) | url::Host::Ipv6(_) => return Err(invalid("bad_url")),
    }
    u.set_fragment(None);

    let kept: Vec<(String, String)> = u
        .query_pairs()
        .filter(|(key, _)| {
            let key = key.to_ascii_lowercase();
            !key.starts_with("utm_")
                && !matches!(
                    key.as_str(),
                    "fbclid" | "gclid" | "mc_cid" | "mc_eid" | "ocid" | "cmpid" | "ref"
                )
        })
        .map(|(k, v)| (k.into_owned(), v.into_owned()))
        .collect();
    u.set_query(None);
    if !kept.is_empty() {
        u.query_pairs_mut()
            .extend_pairs(kept.iter().map(|(k, v)| (k.as_str(), v.as_str())));
    }

    let out = u.to_string();
    let end = out.find('?').unwrap_or(out.len());
    let trimmed = out[..end].trim_end_matches('/');
    Ok(format!("{}{}", trimmed, &out[end..]))
}

/// An address safe both as an address and inside the raw recipient part of
/// a `mailto:`: ASCII, one at sign, a dotted domain, and no query or header
/// characters. The server's newsroom regex is the same shape.
pub(crate) fn press_plausible_email(email: &str) -> bool {
    if email.len() > 254 || !email.is_ascii() {
        return false;
    }
    let Some((local, domain)) = email.split_once('@') else {
        return false;
    };
    if local.is_empty()
        || !local
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"._%+-".contains(&b))
    {
        return false;
    }
    let labels = domain.split('.').collect::<Vec<_>>();
    labels.len() >= 2
        && labels.iter().all(|label| {
            !label.is_empty()
                && !label.starts_with('-')
                && !label.ends_with('-')
                && label
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'-')
        })
}

fn encode_mailto(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        if b.is_ascii_alphanumeric() || b"-._~".contains(&b) {
            out.push(char::from(b));
        } else {
            let _ = write!(out, "%{b:02X}");
        }
    }
    out
}

// ------------------------------------------------------------------- store

impl Store {
    fn press_replace_memberships(&self, memberships: &[PressMembership]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute("DELETE FROM press_memberships", [])?;
        for m in memberships {
            tx.execute(
                "INSERT INTO press_memberships (organization_id, name, slug, role, closing, purge_after)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    m.organization_id,
                    m.name,
                    m.slug,
                    m.role,
                    i32::from(m.closing),
                    m.purge_after
                ],
            )?;
        }
        // An organization no longer theirs leaves the device with its desk.
        let kept = serde_json::to_string(
            &memberships
                .iter()
                .map(|m| m.organization_id.as_str())
                .collect::<Vec<_>>(),
        )?;
        tx.execute(
            "DELETE FROM press_records
             WHERE organization_id NOT IN (SELECT value FROM json_each(?1))",
            params![kept],
        )?;
        tx.execute(
            "DELETE FROM agent_proposals
             WHERE organization_id IS NOT NULL
               AND organization_id NOT IN (SELECT value FROM json_each(?1))",
            params![kept],
        )?;
        tx.execute(
            "DELETE FROM meta
             WHERE (key LIKE 'press_newsroom_email:%' OR key LIKE 'press_org_website:%')
               AND substr(key, instr(key, ':') + 1) NOT IN (SELECT value FROM json_each(?1))",
            params![kept],
        )?;
        tx.execute(
            "DELETE FROM meta
             WHERE key = 'press_active_organization'
               AND value NOT IN (SELECT value FROM json_each(?1))",
            params![kept],
        )?;
        tx.commit()?;
        Ok(())
    }

    fn press_memberships(&self) -> Result<Vec<PressMembership>> {
        self.conn
            .prepare(
                "SELECT organization_id, name, slug, role, closing, purge_after FROM press_memberships
                 ORDER BY name, organization_id",
            )?
            .query_map([], |r| {
                Ok(PressMembership {
                    organization_id: r.get(0)?,
                    name: r.get(1)?,
                    slug: r.get(2)?,
                    role: r.get(3)?,
                    closing: r.get::<_, i32>(4)? != 0,
                    purge_after: r.get(5)?,
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn press_put(&self, kind: Kind, org: &str, id: &str, body: &Value) -> Result<()> {
        let mut body = body.clone();
        body[OP_ID] = Value::String(Uuid::new_v4().to_string());
        self.conn.execute(
            "INSERT INTO press_records (kind, id, organization_id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, ?4, 1, 0, NULL)
             ON CONFLICT (kind, organization_id, id) DO UPDATE SET
               body = excluded.body, revision = press_records.revision + 1, error = NULL",
            params![kind.code(), id, org, body.to_string()],
        )?;
        Ok(())
    }

    /// Keeps a row that is never sent (revision 0): Paige's conversations.
    pub(crate) fn press_put_quiet(
        &self,
        kind: Kind,
        org: &str,
        id: &str,
        body: &Value,
    ) -> Result<()> {
        self.conn.execute(
            "INSERT INTO press_records (kind, id, organization_id, body, revision, sent, error)
             VALUES (?1, ?2, ?3, ?4, 0, 0, NULL)
             ON CONFLICT (kind, organization_id, id) DO UPDATE SET body = excluded.body",
            params![kind.code(), id, org, body.to_string()],
        )?;
        Ok(())
    }

    pub(crate) fn press_record(&self, kind: Kind, org: &str, id: &str) -> Result<Option<Value>> {
        self.conn
            .query_row(
                "SELECT body FROM press_records WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
                |r| r.get::<_, String>(0),
            )
            .optional()?
            .map(|b| serde_json::from_str(&b).map_err(Into::into))
            .transpose()
    }

    pub(crate) fn press_records(
        &self,
        kind: Kind,
        org: &str,
    ) -> Result<Vec<(Value, PressSyncState)>> {
        self.conn
            .prepare(
                "SELECT body, revision > sent AND error IS NULL, error FROM press_records
                 WHERE kind = ?1 AND organization_id = ?2",
            )?
            .query_map(params![kind.code(), org], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    PressSyncState {
                        pending: r.get(1)?,
                        error: r.get(2)?,
                    },
                ))
            })?
            .map(|row| {
                let (body, state) = row?;
                Ok((serde_json::from_str(&body)?, state))
            })
            .collect()
    }

    fn press_queued(&self, org: &str) -> Result<Vec<(Kind, String, i64, Value)>> {
        let rows: Vec<(String, String, i64, String)> = self
            .conn
            .prepare(
                "SELECT kind, id, revision, body FROM press_records
                 WHERE organization_id = ?1 AND revision > sent AND error IS NULL
                 ORDER BY rowid",
            )?
            .query_map(params![org], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))
            })?
            .collect::<std::result::Result<_, _>>()?;
        rows.into_iter()
            .filter_map(|(kind, id, rev, body)| {
                let kind = Kind::ALL.into_iter().find(|k| k.code() == kind)?;
                Some(
                    serde_json::from_str(&body)
                        .map(|b| (kind, id, rev, b))
                        .map_err(Into::into),
                )
            })
            .collect()
    }

    /// Drops a row the server has deleted too.
    pub(crate) fn press_forget(&self, kind: Kind, org: &str, id: &str) -> Result<()> {
        self.conn.execute(
            "DELETE FROM press_records WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![kind.code(), org, id],
        )?;
        Ok(())
    }

    fn press_sent(
        &self,
        kind: Kind,
        org: &str,
        id: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        if error.is_none() && server_revision.is_some() {
            let current = tx
                .query_row(
                    "SELECT body, revision FROM press_records
                     WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                    params![kind.code(), org, id],
                    |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)),
                )
                .optional()?;
            if let Some((body, current_revision)) = current {
                let mut body: Value = serde_json::from_str(&body)?;
                // The admitted revision remains the base for a newer local
                // revision too: that newer edit was made on top of the facts
                // this write carried. Keep its own operation id; only the
                // revision whose response just arrived is finished.
                body["sync_revision"] = json!(server_revision);
                if let Some(obj) = body.as_object_mut() {
                    obj.remove(SERVER_BODY);
                    obj.remove(CONFLICT_DELETE);
                }
                if current_revision == revision
                    && let Some(obj) = body.as_object_mut()
                {
                    obj.remove(OP_ID);
                }
                tx.execute(
                    "UPDATE press_records SET body = ?4
                     WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                    params![kind.code(), org, id, body.to_string()],
                )?;
            }
        }
        if error.is_some_and(|code| !matches!(code, "sync_conflict" | "key_conflict")) {
            let current = tx
                .query_row(
                    "SELECT body FROM press_records
                     WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                    params![kind.code(), org, id],
                    |r| r.get::<_, String>(0),
                )
                .optional()?;
            if let Some(body) = current {
                let mut body: Value = serde_json::from_str(&body)?;
                if let Some(obj) = body.as_object_mut() {
                    obj.remove(SERVER_BODY);
                    obj.remove(CONFLICT_DELETE);
                }
                tx.execute(
                    "UPDATE press_records SET body = ?4
                     WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                    params![kind.code(), org, id, body.to_string()],
                )?;
            }
        }
        tx.execute(
            "UPDATE press_records SET sent = max(sent, ?4), error = ?5
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![kind.code(), org, id, revision, error],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// A delete the server refused is not a delete: the row comes back with
    /// the refusal on it instead of staying hidden forever.
    fn press_restore_deleted(
        &self,
        kind: Kind,
        org: &str,
        id: &str,
        revision: i64,
        body: &Value,
        error: &str,
    ) -> Result<()> {
        let mut restored = body.clone();
        if let Some(obj) = restored.as_object_mut() {
            obj.remove(DELETED);
            if matches!(error, "sync_conflict" | "key_conflict") {
                obj.insert(CONFLICT_DELETE.into(), Value::Bool(true));
            } else {
                obj.remove(CONFLICT_DELETE);
                obj.remove(SERVER_BODY);
            }
        }
        self.conn.execute(
            "UPDATE press_records SET body = ?5, sent = max(sent, ?4), error = ?6
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![kind.code(), org, id, revision, restored.to_string(), error],
        )?;
        Ok(())
    }

    /// Replaces `org`'s rows of `kind` with the server's, keeping every row
    /// still held here (queued or refused).
    pub(crate) fn press_apply(&self, kind: Kind, org: &str, rows: &[Value]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "DELETE FROM press_records WHERE kind = ?1 AND organization_id = ?2
             AND revision <= sent AND error IS NULL",
            params![kind.code(), org],
        )?;
        for row in rows {
            let Some(id) = row.get("id").and_then(Value::as_str) else {
                continue;
            };
            tx.execute(
                "INSERT INTO press_records (kind, id, organization_id, body, revision, sent, error)
                 VALUES (?1, ?2, ?3, ?4, 0, 0, NULL)
                 ON CONFLICT (kind, organization_id, id) DO NOTHING",
                params![kind.code(), id, org, row.to_string()],
            )?;
        }

        // A refused compare-write keeps the member's local row as the visible
        // copy. Keep the authoritative row beside it, device-local only, so an
        // explicit resolution can either rebase the local facts or accept the
        // server's row without another network read.
        let conflicted: Vec<(String, String)> = tx
            .prepare(
                "SELECT id, body FROM press_records
                 WHERE kind = ?1 AND organization_id = ?2
                   AND error IN ('sync_conflict', 'key_conflict')",
            )?
            .query_map(params![kind.code(), org], |r| Ok((r.get(0)?, r.get(1)?)))?
            .collect::<std::result::Result<_, _>>()?;
        for (id, body) in conflicted {
            let mut local: Value = serde_json::from_str(&body)?;
            let server = rows
                .iter()
                .find(|row| row.get("id").and_then(Value::as_str) == Some(id.as_str()))
                .cloned()
                .unwrap_or(Value::Null);
            if let Some(obj) = local.as_object_mut() {
                obj.insert(SERVER_BODY.into(), server);
            }
            tx.execute(
                "UPDATE press_records SET body = ?4
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id, local.to_string()],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Replaces a conflicted local row with the authoritative copy last read.
    /// Returns false when the row is missing, not conflicted, or the server
    /// state has not been read since the refusal.
    pub(crate) fn press_use_server_row(&self, kind: Kind, org: &str, id: &str) -> Result<bool> {
        let current = self
            .conn
            .query_row(
                "SELECT body, error FROM press_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
                |r| Ok((r.get::<_, String>(0)?, r.get::<_, Option<String>>(1)?)),
            )
            .optional()?;
        let Some((body, error)) = current else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) {
            return Ok(false);
        }
        let body: Value = serde_json::from_str(&body)?;
        let Some(server) = body.get(SERVER_BODY) else {
            return Ok(false);
        };
        if server.is_object() {
            self.conn.execute(
                "UPDATE press_records SET body = ?4, revision = 0, sent = 0, error = NULL
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id, server.to_string()],
            )?;
        } else {
            self.conn.execute(
                "DELETE FROM press_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
            )?;
        }
        Ok(true)
    }

    /// Requeues the conflicted local mutation as a new deliberate mutation on
    /// top of the authoritative revision last read. A conflicted delete stays
    /// a delete; a conflicted write stays a write.
    pub(crate) fn press_keep_local_row(&self, kind: Kind, org: &str, id: &str) -> Result<bool> {
        let current = self
            .conn
            .query_row(
                "SELECT body, revision, error FROM press_records
                 WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
                params![kind.code(), org, id],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, Option<String>>(2)?,
                    ))
                },
            )
            .optional()?;
        let Some((body, revision, error)) = current else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) {
            return Ok(false);
        }
        let mut body: Value = serde_json::from_str(&body)?;
        let Some(server) = body.get(SERVER_BODY).cloned() else {
            return Ok(false);
        };
        if let Some(obj) = body.as_object_mut() {
            let base = server.get("sync_revision").and_then(Value::as_i64);
            if let Some(base) = base {
                obj.insert("sync_revision".into(), json!(base));
            } else {
                obj.remove("sync_revision");
            }
            let was_delete = obj
                .remove(CONFLICT_DELETE)
                .is_some_and(|v| v.as_bool() == Some(true));
            if was_delete {
                obj.insert(DELETED.into(), Value::Bool(true));
            }
            obj.insert(OP_ID.into(), json!(Uuid::new_v4().to_string()));
        }
        self.conn.execute(
            "UPDATE press_records SET body = ?4, revision = ?5, error = NULL
             WHERE kind = ?1 AND organization_id = ?2 AND id = ?3",
            params![kind.code(), org, id, body.to_string(), revision + 1],
        )?;
        Ok(true)
    }
}

// -------------------------------------------------------------------- core

/// Press's product implementation context (ADR-0031). It borrows the shared
/// core but exposes only shared store/session/model services and Press's
/// remote; it never dereferences to the whole crate-private core.
pub(crate) struct PressCoreRef<'a> {
    core: &'a Core,
    pub(crate) remote: &'a dyn crate::remote::Remote,
}

impl<'a> PressCoreRef<'a> {
    pub(crate) fn new(core: &'a Core) -> Self {
        Self {
            core,
            remote: &*core.remote,
        }
    }

    pub(crate) fn db(&self) -> std::sync::MutexGuard<'_, Store> {
        self.core.db()
    }

    pub(crate) fn fresh_session(&self) -> Result<Session> {
        self.core.fresh_session()
    }

    pub(crate) fn erasure_operation_id(&self) -> Result<String> {
        self.core.erasure_operation_id()
    }

    pub(crate) fn erasure_call<T>(&self, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        self.core.erasure_call(call)
    }

    pub(crate) fn renew(&self, session: &Session) -> Result<Session> {
        self.core.renew(session)
    }

    pub(crate) fn brain_of(&self, slot: &crate::brain::BrainSlot) -> Result<String> {
        self.core.brain_of(slot)
    }

    pub(crate) fn set_brain_of(&self, slot: &crate::brain::BrainSlot, brain: &str) -> Result<()> {
        self.core.set_brain_of(slot, brain)
    }

    pub(crate) fn own_model_of(
        &self,
        slot: &crate::brain::BrainSlot,
    ) -> Result<Option<crate::brain::KeptModel>> {
        self.core.own_model_of(slot)
    }

    pub(crate) fn set_own_model_of(
        &self,
        slot: &crate::brain::BrainSlot,
        url: &str,
        model: &str,
        key: Option<String>,
        blank: impl FnOnce() -> CoreError,
    ) -> Result<()> {
        self.core.set_own_model_of(slot, url, model, key, blank)
    }

    pub(crate) fn clear_own_model_of(&self, slot: &crate::brain::BrainSlot) -> Result<()> {
        self.core.clear_own_model_of(slot)
    }

    pub(crate) fn agent_store_org_ceiling(&self, org: &str, value: &Value) -> Result<()> {
        self.core.agent_store_org_ceiling(org, value)
    }

    pub(crate) fn agent_stored_org_ceiling(
        &self,
        org: &str,
    ) -> Result<Vec<crate::agent::AgentCap>> {
        self.core.agent_stored_org_ceiling(org)
    }

    pub(crate) fn agent_withdraw_capped(&self, caps: &[crate::agent::AgentCap]) -> Result<()> {
        self.core.agent_withdraw_capped(caps)
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // product-context seam
impl Core {
    pub(crate) fn press(&self) -> PressCoreRef<'_> {
        PressCoreRef::new(self)
    }
}

impl PressCoreRef<'_> {
    pub(crate) fn press_product(&self) -> Result<()> {
        if self.remote.domain() == "press" {
            Ok(())
        } else {
            Err(invalid("not_press"))
        }
    }

    /// One online call, renewing the session once if it had lapsed; a
    /// refusal is `Rejected` with the server's code.
    pub(crate) fn press_call<T>(
        &self,
        session: &mut Session,
        call: impl Fn(&str) -> Result<T>,
    ) -> Result<T> {
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                call(&session.access_token)
            }
            other => other,
        }
    }

    /// An RPC whose answer is `{…}` or `{error}`: the error as
    /// `InvalidPress(code)`.
    pub(crate) fn press_rpc(&self, name: &str, args: &Value) -> Result<Value> {
        let mut session = self.fresh_session()?;
        let out = self.press_call(&mut session, |t| self.remote.rpc(t, name, args))?;
        match out.get("error").and_then(Value::as_str) {
            Some(code) => Err(invalid(code)),
            None => Ok(out),
        }
    }

    /// The organizations this member belongs to, as last read (offline).
    ///
    /// # Errors
    /// `InvalidPress("not_press")` outside Press; a store failure.
    pub(crate) fn press_memberships(&self) -> Result<Vec<PressMembership>> {
        self.press_product()?;
        self.db().press_memberships()
    }

    /// The organization the member works in: the one chosen, else the first.
    ///
    /// # Errors
    /// As [`Core::press_memberships`].
    pub(crate) fn press_active_membership(&self) -> Result<Option<PressMembership>> {
        let all = self.press_memberships()?;
        let chosen = self.db().meta_get(ACTIVE_ORG)?;
        Ok(chosen
            .and_then(|id| all.iter().find(|m| m.organization_id == id).cloned())
            .or_else(|| all.into_iter().next()))
    }

    /// Works in another of the member's organizations.
    ///
    /// # Errors
    /// `InvalidPress("not_a_member")` for an organization not theirs.
    pub(crate) fn set_press_active_organization(&self, organization_id: &str) -> Result<()> {
        if !self
            .press_memberships()?
            .iter()
            .any(|m| m.organization_id == organization_id)
        {
            return Err(invalid("not_a_member"));
        }
        self.db().meta_set(ACTIVE_ORG, Some(organization_id))
    }

    pub(crate) fn press_active(&self) -> Result<PressMembership> {
        self.press_active_membership()?
            .ok_or_else(|| invalid("no_organization"))
    }

    /// How far the organization lets Paige go, kind by kind (ADR-0034).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_agent_ceiling(&self) -> Result<Vec<crate::agent::AgentCap>> {
        let Some(m) = self.press_active_membership()? else {
            return Ok(Vec::new());
        };
        self.agent_stored_org_ceiling(&m.organization_id)
    }

    /// Sets the organization's ceiling (an admin's), replacing the one
    /// before. What waits in a kind turned off is withdrawn here at once.
    ///
    /// # Errors
    /// `InvalidPress`: `no_organization`, `not_allowed`; `Rejected`:
    /// `unknown_kind`, `unknown_level`; the remote's errors.
    pub(crate) fn press_set_agent_ceiling(
        &self,
        caps: &[crate::agent::AgentCap],
    ) -> Result<Vec<crate::agent::AgentCap>> {
        let m = self.press_active()?;
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        let value = crate::agent::caps_value(caps)?;
        let mut session = self.fresh_session()?;
        let path = format!("/rest/v1/press_orgs?id=eq.{}", m.organization_id);
        self.press_call(&mut session, |t| {
            self.remote
                .patch_rows(t, &path, &json!({ "agent_ceiling": value }))
        })?;
        self.agent_store_org_ceiling(&m.organization_id, &value)?;
        let now = self.press_agent_ceiling()?;
        self.agent_withdraw_capped(&now)?;
        Ok(now)
    }

    /// The door (online): claims any invitation waiting for this email,
    /// then reads the member's organizations.
    ///
    /// # Errors
    /// `SignedOut`, `Offline`, `Server`; `InvalidPress("not_press")`.
    pub(crate) fn press_door(&self) -> Result<PressDoor> {
        self.press_product()?;
        let mut session = self.fresh_session()?;
        self.press_read_memberships(&mut session)
    }

    fn press_read_memberships(&self, session: &mut Session) -> Result<PressDoor> {
        // A refused claim (no invitation, say) still lets the door read.
        let _ = self.press_call(session, |t| {
            self.remote
                .rpc(t, "claim_press_invitations", &json!({}))
                .map(|_| ())
        });
        let rows = self.press_call(session, |t| {
            self.remote.rpc(t, "press_memberships", &json!({}))
        })?;
        let Some(rows) = rows.as_array() else {
            return Err(CoreError::Server("bad_response".into()));
        };
        let mut memberships = Vec::new();
        for r in rows {
            let required = |key: &str| {
                r.get(key)
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))
            };
            let closing = match r.get("closing") {
                Some(Value::Bool(value)) => *value,
                _ => return Err(CoreError::Server("bad_response".into())),
            };
            if !matches!(r.get("purge_after"), Some(Value::Null | Value::String(_))) {
                return Err(CoreError::Server("bad_response".into()));
            }
            if !matches!(r.get("agent_ceiling"), Some(Value::Object(_))) {
                return Err(CoreError::Server("bad_response".into()));
            }
            memberships.push(PressMembership {
                organization_id: required("organization_id")?.to_owned(),
                name: required("name")?.to_owned(),
                slug: required("slug")?.to_owned(),
                role: required("role")?.to_owned(),
                closing,
                purge_after: r["purge_after"].as_str().map(str::to_owned),
            });
            required("newsroom_email")?;
            required("website")?;
        }
        self.db().press_replace_memberships(&memberships)?;
        // Each organization's newsroom contact, as last read.
        for r in rows {
            if let Some(org) = r.get("organization_id").and_then(Value::as_str) {
                let email = r["newsroom_email"].as_str().unwrap_or("");
                self.db().meta_set(
                    &format!("{NEWSROOM_EMAIL}{org}"),
                    (!email.is_empty()).then_some(email),
                )?;
                let website = r["website"].as_str().unwrap_or("");
                self.db().meta_set(
                    &format!("{ORG_WEBSITE}{org}"),
                    (!website.is_empty()).then_some(website),
                )?;
                self.agent_store_org_ceiling(org, &r["agent_ceiling"])?;
            }
        }
        Ok(if memberships.is_empty() {
            PressDoor::NeedsOrganization
        } else {
            PressDoor::Member(memberships)
        })
    }

    /// Creates the member's organization's desk (self-serve); they are its
    /// owner and work in it.
    ///
    /// # Errors
    /// `InvalidPress` (`blank_name`, `too_long`); the remote's errors.
    pub(crate) fn press_create_organization(&self, name: &str) -> Result<PressDoor> {
        self.press_product()?;
        let name = required(name, 200, "blank_name")?;
        let answer = self.press_rpc("press_create_org", &json!({ "p_name": name }))?;
        if let Some(id) = answer.get("id").and_then(Value::as_str) {
            self.db().meta_set(ACTIVE_ORG, Some(id))?;
        }
        self.press_door()
    }

    /// Leaves the active organization (online); its desk leaves this device.
    ///
    /// # Errors
    /// `InvalidPress` (`no_organization`, `not_a_member`, `last_owner`); the
    /// remote's errors.
    pub(crate) fn press_leave_organization(&self) -> Result<PressDoor> {
        let m = self.press_active()?;
        self.press_rpc("press_leave_org", &json!({ "p_org": m.organization_id }))?;
        self.press_door()
    }

    /// Closes the active organization (online; its owner, with its exact
    /// name typed). It closes to every member at once and is purged after
    /// the returned day unless an owner takes the closing back.
    ///
    /// # Errors
    /// `InvalidPress` (`wrong_name`, `already_closing`, `not_allowed`,
    /// `no_organization`); the remote's errors.
    pub(crate) fn press_close_organization(&self, confirm_name: &str) -> Result<String> {
        let m = self.press_active()?;
        if m.role != "owner" {
            return Err(invalid("not_allowed"));
        }
        let answer = self.press_rpc(
            "press_close_org",
            &json!({ "p_org": m.organization_id, "p_confirm_name": confirm_name }),
        )?;
        let purge_after = answer["purge_after"]
            .as_str()
            .ok_or_else(|| invalid("bad_organization"))?
            .to_owned();
        self.press_door()?;
        Ok(purge_after)
    }

    /// Takes back an organization's closing before its purge day (online;
    /// an owner). The organization need not be active: a closing one is
    /// listed at the door precisely so it can be kept.
    ///
    /// # Errors
    /// `InvalidPress` (`not_closing`, `too_late`, `not_allowed`,
    /// `not_a_member`); the remote's errors.
    pub(crate) fn press_cancel_organization_close(
        &self,
        organization_id: &str,
    ) -> Result<PressDoor> {
        let m = self
            .press_memberships()?
            .into_iter()
            .find(|m| m.organization_id == organization_id)
            .ok_or_else(|| invalid("not_a_member"))?;
        if m.role != "owner" {
            return Err(invalid("not_allowed"));
        }
        self.press_rpc("press_cancel_close", &json!({ "p_org": m.organization_id }))?;
        self.press_door()
    }

    fn press_admin(&self) -> Result<PressMembership> {
        let m = self.press_active()?;
        if !m.manages() {
            return Err(invalid("not_allowed"));
        }
        Ok(m)
    }

    /// The active organization's team, with each member's sign-in email
    /// (online). Every member may read their own team.
    ///
    /// # Errors
    /// `InvalidPress` (`no_organization`); the remote's errors.
    pub(crate) fn press_team(&self) -> Result<Vec<PressTeamMember>> {
        let m = self.press_active()?;
        let out = self.press_rpc("press_team", &json!({ "p_org": m.organization_id }))?;
        Ok(out.as_array().map_or_else(Vec::new, |rows| {
            rows.iter()
                .map(|r| PressTeamMember {
                    user_id: r["user_id"].as_str().unwrap_or_default().to_owned(),
                    email: r["email"].as_str().unwrap_or_default().to_owned(),
                    role: r["role"].as_str().unwrap_or_default().to_owned(),
                    joined_at: r["joined_at"].as_str().map(str::to_owned),
                })
                .collect()
        }))
    }

    /// The invitations waiting to be claimed (online; owners and admins).
    ///
    /// # Errors
    /// `InvalidPress` (`not_allowed`, `no_organization`); the remote's errors.
    fn press_invitation_rows(&self, org: Uuid) -> Result<Vec<Value>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut after = String::new();
        let mut session = self.fresh_session()?;
        loop {
            let mut path = format!(
                "/rest/v1/press_invitations?select=id,email,role,created_at&org_id=eq.{org}&claimed_at=is.null&order=id.asc&limit=500"
            );
            if !after.is_empty() {
                let _ = write!(path, "&id=gt.{after}");
            }
            let page = self.press_call(&mut session, |t| self.remote.get_rows(t, &path))?;
            let Some(page) = page.as_array() else {
                return Err(CoreError::Server("bad_response".into()));
            };
            if page.is_empty() {
                break;
            }
            for row in page {
                let id = row
                    .get("id")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                let created_at = row
                    .get("created_at")
                    .and_then(Value::as_str)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                if Uuid::parse_str(id).is_err()
                    || id.bytes().any(|byte| byte.is_ascii_uppercase())
                    || !crate::supabase::rfc3339_cursor(created_at)
                {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(id.to_owned()) || (!after.is_empty() && id <= after.as_str()) {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                id.clone_into(&mut after);
                rows.push(row.clone());
            }
        }
        rows.sort_by(|a, b| {
            (
                a["created_at"].as_str().unwrap_or_default(),
                a["id"].as_str().unwrap_or_default(),
            )
                .cmp(&(
                    b["created_at"].as_str().unwrap_or_default(),
                    b["id"].as_str().unwrap_or_default(),
                ))
        });
        Ok(rows)
    }

    pub(crate) fn press_invitations(&self) -> Result<Vec<PressInvitation>> {
        let m = self.press_admin()?;
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        let rows = self.press_invitation_rows(org)?;
        Ok(rows
            .iter()
            .map(|r| PressInvitation {
                id: r["id"].as_str().unwrap_or_default().to_owned(),
                email: r["email"].as_str().unwrap_or_default().to_owned(),
                role: r["role"].as_str().unwrap_or_default().to_owned(),
                created_at: r["created_at"].as_str().map(str::to_owned),
            })
            .collect())
    }

    /// Invites someone by email (online; owners and admins): `admin` or
    /// `member`. Whoever signs in with that address claims it at the door.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_email`, `bad_role`, `already_member`,
    /// `not_allowed`, `no_organization`); the remote's errors.
    pub(crate) fn press_invite(&self, email: &str, role: &str) -> Result<()> {
        let m = self.press_admin()?;
        let email = email.trim().to_lowercase();
        if !press_plausible_email(&email) {
            return Err(invalid("bad_email"));
        }
        let role = one_of(role, &["admin", "member"], "bad_role")?;
        let mut session = self.fresh_session()?;
        let user = session.user_id.clone();
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        self.press_call(&mut session, |t| {
            self.remote.insert_member_row(
                t,
                "press_invitations",
                &json!({ "org_id": org, "email": email, "role": role, "invited_by": user }),
            )
        })
        .map_err(|e| match e {
            CoreError::Rejected(code) if code == "already_member" => invalid("already_member"),
            other => other,
        })
    }

    /// Withdraws an invitation still waiting (online; owners and admins).
    ///
    /// # Errors
    /// `InvalidPress` (`not_found`, `not_allowed`, `no_organization`); the
    /// remote's errors.
    pub(crate) fn press_withdraw_invitation(&self, id: &str) -> Result<()> {
        let m = self.press_admin()?;
        let id = Uuid::parse_str(id.trim())
            .map(|u| u.to_string())
            .map_err(|_| invalid("not_found"))?;
        let org = Uuid::parse_str(&m.organization_id).map_err(|_| invalid("bad_organization"))?;
        let path = format!("/rest/v1/press_invitations?id=eq.{id}&org_id=eq.{org}");
        let mut session = self.fresh_session()?;
        self.press_call(&mut session, |t| self.remote.delete_rows(t, &path))
    }

    /// Changes a team member's role (online). Only an owner names or
    /// demotes an owner; the last owner stays.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_role`, `not_found`, `not_allowed`,
    /// `last_owner`, `no_organization`); the remote's errors.
    pub(crate) fn press_set_role(&self, user_id: &str, role: &str) -> Result<()> {
        let m = self.press_admin()?;
        let user = Uuid::parse_str(user_id.trim())
            .map(|u| u.to_string())
            .map_err(|_| invalid("not_found"))?;
        one_of(role, &["owner", "admin", "member"], "bad_role")?;
        self.press_rpc(
            "press_set_role",
            &json!({ "p_org": m.organization_id, "p_user": user, "p_role": role }),
        )?;
        Ok(())
    }

    /// Removes a team member (online); the last owner stays.
    ///
    /// # Errors
    /// `InvalidPress` (`not_found`, `not_allowed`, `last_owner`,
    /// `no_organization`); the remote's errors.
    pub(crate) fn press_remove_member(&self, user_id: &str) -> Result<()> {
        let m = self.press_admin()?;
        let user = Uuid::parse_str(user_id.trim())
            .map(|u| u.to_string())
            .map_err(|_| invalid("not_found"))?;
        self.press_rpc(
            "press_remove_member",
            &json!({ "p_org": m.organization_id, "p_user": user }),
        )?;
        Ok(())
    }

    /// The active organization's own website, as last read (offline);
    /// empty when none is set.
    ///
    /// # Errors
    /// `InvalidPress("no_organization")`; a store failure.
    pub(crate) fn press_organization_website(&self) -> Result<String> {
        let m = self.press_active()?;
        Ok(self
            .db()
            .meta_get(&format!("{ORG_WEBSITE}{}", m.organization_id))?
            .unwrap_or_default())
    }

    /// Sets the organization's own website (online; owners and admins).
    /// The sweep uses its domain to tell a citation from a bare mention.
    /// Empty clears it.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_url`, `not_allowed`, `no_organization`);
    /// `Offline`, `SignedOut`.
    pub(crate) fn press_set_organization_website(&self, website: &str) -> Result<()> {
        let m = self.press_admin()?;
        let website = website.trim();
        let website = if website.is_empty() {
            String::new()
        } else {
            press_unwrap_url(website)?
        };
        let path = format!("/rest/v1/press_orgs?id=eq.{}", m.organization_id);
        let mut session = self.fresh_session()?;
        self.press_call(&mut session, |t| {
            self.remote
                .patch_rows(t, &path, &json!({ "website": website }))
        })?;
        self.db().meta_set(
            &format!("{ORG_WEBSITE}{}", m.organization_id),
            (!website.is_empty()).then_some(website.as_str()),
        )
    }

    /// Everything the member may read in the active organization, as the
    /// device holds it, in one JSON document (offline). Paige conversations
    /// kept on this device are included; no key or token is.
    ///
    /// # Errors
    /// `InvalidPress("no_organization")`; a store failure.
    pub(crate) fn press_export(&self) -> Result<String> {
        let m = self.press_active()?;
        let visible_lists: Vec<String> = self
            .db()
            .press_records(Kind::List, &m.organization_id)?
            .into_iter()
            .filter(|(v, _)| !is_deleted(v))
            .filter_map(|(v, _)| v.get("id").and_then(Value::as_str).map(str::to_owned))
            .collect();
        let visible_contacts: Vec<String> = self
            .db()
            .press_records(Kind::Contact, &m.organization_id)?
            .into_iter()
            .filter(|(v, _)| !is_deleted(v))
            .filter_map(|(v, _)| v.get("id").and_then(Value::as_str).map(str::to_owned))
            .collect();
        let mut records = serde_json::Map::new();
        for kind in [
            Kind::Campaign,
            Kind::Content,
            Kind::Release,
            Kind::Outlet,
            Kind::Contact,
            Kind::Pitch,
            Kind::Mention,
            Kind::List,
            Kind::ListMember,
            Kind::Keyword,
            Kind::GeoPrompt,
            Kind::Feed,
            Kind::Brief,
            Kind::Asset,
            Kind::Suggestion,
            Kind::DeskRun,
            Kind::PaigeThread,
            Kind::PaigeLocal,
        ] {
            let rows: Vec<Value> =
                self.db()
                    .press_records(kind, &m.organization_id)?
                    .into_iter()
                    .filter(|(v, _)| {
                        if is_deleted(v) {
                            return false;
                        }
                        kind != Kind::ListMember
                            || (v
                                .get("list_id")
                                .and_then(Value::as_str)
                                .is_some_and(|list| visible_lists.iter().any(|v| v == list))
                                && v.get("contact_id").and_then(Value::as_str).is_some_and(
                                    |contact| visible_contacts.iter().any(|v| v == contact),
                                ))
                    })
                    .map(|(mut v, _)| {
                        if let Some(obj) = v.as_object_mut() {
                            obj.retain(|key, _| !key.starts_with('_'));
                        }
                        v
                    })
                    .collect();
            if !rows.is_empty() {
                records.insert(kind.code().to_owned(), Value::Array(rows));
            }
        }
        let doc = json!({
            "format": "dutiva-press-export@1",
            "exported_at": now_rfc3339(),
            "exported_by": self.core.signed_in_email()?,
            "organization": {
                "id": m.organization_id,
                "name": m.name,
                "slug": m.slug,
                "website": self.press_organization_website()?,
                "newsroom_email": self.press_newsroom_email()?,
            },
            "records": records,
        });
        Ok(serde_json::to_string_pretty(&doc)?)
    }

    /// Deletes the member's own Press account (online, `press-ai`'s
    /// `delete-account`): their personal rows, files, invitations carrying
    /// their address, memberships and auth user go; organization records
    /// stay with their organizations. Then this device forgets everything,
    /// as signing out does. Refused while they are the last owner of an
    /// organization that still has other members.
    ///
    /// # Errors
    /// `InvalidPress` (`last_owner`); `Offline`, `SignedOut`, `Rejected`;
    /// except for `Rejected("delete_incomplete")`, nothing here is
    /// forgotten. That code is post-commit: the account is already gone,
    /// server recovery owns the remaining storage, and this device is
    /// wiped before the error is returned.
    pub(crate) fn press_delete_account(&self) -> Result<()> {
        self.press_product()?;
        let operation = self.erasure_operation_id()?;
        let body = json!({ "kind": "delete-account", "operationId": operation });
        let erased = self.erasure_call(|t| self.remote.call_function(t, "press-ai", &body));
        match erased {
            Err(CoreError::Rejected(code)) if code == "last_owner" => {
                return Err(invalid("last_owner"));
            }
            Err(CoreError::Rejected(why)) if why == "delete_incomplete" => {
                self.core.sign_out()?;
                return Err(CoreError::Rejected(why));
            }
            Err(other) => return Err(other),
            Ok(_) => {}
        }
        self.core.sign_out()
    }

    // ---------------------------------------------------------- the book

    pub(crate) fn press_list<T: serde::de::DeserializeOwned>(
        &self,
        kind: Kind,
        with_state: impl Fn(&mut T, PressSyncState),
    ) -> Result<Vec<T>> {
        let Some(m) = self.press_active_membership()? else {
            return Ok(Vec::new());
        };
        Ok(self
            .db()
            .press_records(kind, &m.organization_id)?
            .into_iter()
            .filter(|(v, _)| !is_deleted(v))
            .filter_map(|(v, s)| {
                let mut t: T = serde_json::from_value(v).ok()?;
                with_state(&mut t, s);
                Some(t)
            })
            .collect())
    }

    /// Saves over the row as last read, so columns the app does not edit
    /// survive; a new record gets an id and its creation time.
    pub(crate) fn press_save(&self, kind: Kind, id: &str, fields: Value) -> Result<String> {
        let m = self.press_active()?;
        if m.closing {
            return Err(invalid("organization_closing"));
        }
        let org = m.organization_id;
        let id = if id.trim().is_empty() {
            Uuid::new_v4().to_string()
        } else {
            let id = Uuid::parse_str(id.trim()).map_err(|_| invalid("not_found"))?;
            let id = id.to_string();
            if self
                .db()
                .press_record(kind, &org, &id)?
                .is_none_or(|v| is_deleted(&v))
            {
                return Err(invalid("not_found"));
            }
            id
        };
        let mut body = self
            .db()
            .press_record(kind, &org, &id)?
            .unwrap_or_else(|| json!({}));
        if let (Some(base), Value::Object(over)) = (body.as_object_mut(), fields) {
            for (k, v) in over {
                base.insert(k, v);
            }
        }
        if body.get("created_at").is_none_or(Value::is_null) {
            body["created_at"] = Value::String(now_rfc3339());
        }
        if let Some(obj) = body.as_object_mut() {
            // Editing the visible row is a new deliberate update, not a
            // continuation of an older conflicted delete or its resolution
            // evidence. A fresh conflict, if one happens, captures fresh
            // evidence after the server read.
            obj.remove(CONFLICT_DELETE);
            obj.remove(SERVER_BODY);
        }
        body["id"] = Value::String(id.clone());
        self.db().press_put(kind, &org, &id, &body)?;
        Ok(id)
    }

    pub(crate) fn press_get<T: serde::de::DeserializeOwned>(
        &self,
        kind: Kind,
        id: &str,
    ) -> Result<T> {
        let m = self.press_active()?;
        let v = self
            .db()
            .press_record(kind, &m.organization_id, id)?
            .filter(|v| !is_deleted(v))
            .ok_or_else(|| invalid("not_found"))?;
        serde_json::from_value(v).map_err(|_| invalid("not_found"))
    }

    /// Deletes a record (offline, queued): it leaves the lists at once and
    /// the server on the next sync.
    pub(crate) fn press_delete(&self, kind: Kind, id: &str) -> Result<()> {
        let m = self.press_active()?;
        if m.closing {
            return Err(invalid("organization_closing"));
        }
        let id = Uuid::parse_str(id.trim())
            .map_err(|_| invalid("not_found"))?
            .to_string();
        let mut body = self
            .db()
            .press_record(kind, &m.organization_id, &id)?
            .filter(|v| !is_deleted(v))
            .ok_or_else(|| invalid("not_found"))?;
        body[DELETED] = Value::Bool(true);
        self.db().press_put(kind, &m.organization_id, &id, &body)
    }

    fn press_conflict_kind(kind: &str) -> Result<Kind> {
        let Some(kind) = Kind::ALL.into_iter().find(|k| k.code() == kind) else {
            return Err(invalid("bad_kind"));
        };
        if matches!(kind, Kind::Suggestion | Kind::DeskRun) {
            return Err(invalid("bad_kind"));
        }
        Ok(kind)
    }

    /// Accepts the authoritative row last read for one conflicted desk row,
    /// discarding this device's conflicting change. The server copy is read
    /// during the sync that reports the conflict; this method itself does
    /// not guess or overwrite server state.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_kind`, `not_conflicted`); a store failure.
    pub(crate) fn press_use_server_row(&self, kind: &str, id: &str) -> Result<()> {
        self.press_product()?;
        let kind = Self::press_conflict_kind(kind)?;
        let org = self.press_active()?.organization_id;
        if self.db().press_use_server_row(kind, &org, id)? {
            Ok(())
        } else {
            Err(invalid("not_conflicted"))
        }
    }

    /// Reapplies this device's conflicted change as a new deliberate mutation
    /// on top of the authoritative revision last read. It mints a new
    /// operation id because the base revision is part of the exact mutation.
    /// A conflicted delete is reapplied as a delete.
    ///
    /// # Errors
    /// `InvalidPress` (`bad_kind`, `not_conflicted`); a store failure.
    pub(crate) fn press_keep_local_row(&self, kind: &str, id: &str) -> Result<()> {
        self.press_product()?;
        let kind = Self::press_conflict_kind(kind)?;
        let org = self.press_active()?.organization_id;
        if self.db().press_keep_local_row(kind, &org, id)? {
            Ok(())
        } else {
            Err(invalid("not_conflicted"))
        }
    }

    pub(crate) fn optional_id(v: Option<&str>) -> Result<Value> {
        match v.map(str::trim).filter(|v| !v.is_empty()) {
            None => Ok(Value::Null),
            Some(id) => Ok(Value::String(
                Uuid::parse_str(id)
                    .map_err(|_| invalid("not_found"))?
                    .to_string(),
            )),
        }
    }

    /// The desk's campaigns, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_campaigns(&self) -> Result<Vec<PressCampaign>> {
        let mut out = self.press_list(Kind::Campaign, |c: &mut PressCampaign, s| c.sync = s)?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Saves a campaign (offline, queued). A status moves only as the desk
    /// allows (`draft → active ⇄ paused → done`).
    ///
    /// # Errors
    /// `InvalidPress` (`blank_name`, `too_long`, `bad_channel`,
    /// `bad_status`, `bad_amount`, `bad_date`, `ends_before_start`,
    /// `not_found`, `no_organization`).
    pub(crate) fn press_save_campaign(&self, c: &PressCampaign) -> Result<String> {
        let name = required(&c.name, 200, "blank_name")?;
        let channel = one_of(
            if c.channel.is_empty() {
                "mixed"
            } else {
                &c.channel
            },
            &[
                "mixed", "social", "search", "display", "email", "press", "events", "other",
            ],
            "bad_channel",
        )?;
        let status = one_of(
            if c.status.is_empty() {
                "draft"
            } else {
                &c.status
            },
            &["draft", "active", "paused", "done"],
            "bad_status",
        )?;
        if !c.id.trim().is_empty() {
            let before: PressCampaign = self.press_get(Kind::Campaign, c.id.trim())?;
            if !campaign_moves(&before.status, &status) {
                return Err(invalid("bad_status"));
            }
        } else if status != "draft" && status != "active" {
            return Err(invalid("bad_status"));
        }
        let starts = day(c.starts_on.as_deref())?;
        let ends = day(c.ends_on.as_deref())?;
        if let (Some(s), Some(e)) = (starts, ends)
            && e < s
        {
            return Err(invalid("ends_before_start"));
        }
        self.press_save(
            Kind::Campaign,
            &c.id,
            json!({
                "name": name, "channel": channel, "status": status,
                "objective": text(&c.objective, 4000)?,
                "budget_cad": budget(c.budget_cad.as_deref())?,
                "starts_on": starts.map(day_text), "ends_on": ends.map(day_text),
            }),
        )
    }

    /// The desk's content, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_content(&self) -> Result<Vec<PressContent>> {
        let mut out = self.press_list(Kind::Content, |c: &mut PressContent, s| c.sync = s)?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Saves a piece of content (offline, queued). Scheduled needs a time;
    /// published needs the address a human says it went out at (and is
    /// stamped then).
    ///
    /// # Errors
    /// `InvalidPress` (`blank_title`, `too_long`, `bad_kind`, `bad_status`,
    /// `no_time`, `no_address`, `bad_url`, `not_found`, `no_organization`).
    pub(crate) fn press_save_content(&self, c: &PressContent) -> Result<String> {
        if c.title_en.trim().is_empty() && c.title_fr.trim().is_empty() {
            return Err(invalid("blank_title"));
        }
        let kind = one_of(
            if c.kind.is_empty() { "post" } else { &c.kind },
            &["post", "ad", "article", "brief"],
            "bad_kind",
        )?;
        let status = one_of(
            if c.status.is_empty() {
                "draft"
            } else {
                &c.status
            },
            &["draft", "scheduled", "published"],
            "bad_status",
        )?;
        let scheduled = c
            .scheduled_for
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty());
        if status == "scheduled" && scheduled.is_none() {
            return Err(invalid("no_time"));
        }
        let address = c.published_url.trim();
        let (url, published_at) = if status == "published" {
            if address.is_empty() {
                return Err(invalid("no_address"));
            }
            let url = press_unwrap_url(address)?;
            let at = c
                .published_at
                .clone()
                .filter(|s| !s.trim().is_empty())
                .unwrap_or_else(now_rfc3339);
            (url, Some(at))
        } else {
            (String::new(), None)
        };
        self.press_save(
            Kind::Content,
            &c.id,
            json!({
                "campaign_id": Self::optional_id(c.campaign_id.as_deref())?, "kind": kind,
                "title_en": text(&c.title_en, 300)?, "title_fr": text(&c.title_fr, 300)?,
                "body_en": text(&c.body_en, 20000)?, "body_fr": text(&c.body_fr, 20000)?,
                "channel": text(&c.channel, 100)?, "status": status,
                "scheduled_for": scheduled, "published_url": url, "published_at": published_at,
            }),
        )
    }

    /// The desk's releases, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_releases(&self) -> Result<Vec<PressRelease>> {
        let mut out = self.press_list(Kind::Release, |r: &mut PressRelease, s| r.sync = s)?;
        out.sort_by(|a, b| b.created_at.cmp(&a.created_at));
        Ok(out)
    }

    /// Saves a release (offline, queued): `draft` or `scheduled` only; the
    /// newsroom is its own act ([`Core::press_publish_release`]). Its
    /// address comes from the English headline when none is given, and is
    /// the organization's only one.
    ///
    /// # Errors
    /// `InvalidPress` (`blank_title`, `too_long`, `bad_status`, `no_time`,
    /// `bad_slug`, `slug_taken`, `published`, `not_found`,
    /// `no_organization`).
    pub(crate) fn press_save_release(&self, r: &PressRelease) -> Result<String> {
        if !r.id.trim().is_empty() {
            let before: PressRelease = self.press_get(Kind::Release, r.id.trim())?;
            if before.newsroom_state == "published" {
                return Err(invalid("published"));
            }
        }
        if r.title_en.trim().is_empty() && r.title_fr.trim().is_empty() {
            return Err(invalid("blank_title"));
        }
        let state = one_of(
            if r.state.is_empty() {
                "draft"
            } else {
                &r.state
            },
            &["draft", "scheduled"],
            "bad_status",
        )?;
        let scheduled = r
            .scheduled_for
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty());
        if state == "scheduled" && scheduled.is_none() {
            return Err(invalid("no_time"));
        }
        let wanted = if r.slug.trim().is_empty() {
            press_slug(if r.title_en.trim().is_empty() {
                &r.title_fr
            } else {
                &r.title_en
            })
        } else {
            press_slug(&r.slug)
        };
        if wanted.is_empty() {
            return Err(invalid("bad_slug"));
        }
        let me = r.id.trim().to_owned();
        if self
            .press_releases()?
            .iter()
            .any(|o| o.slug == wanted && o.id != me)
        {
            return Err(invalid("slug_taken"));
        }
        self.press_save(
            Kind::Release,
            &r.id,
            json!({
                "campaign_id": Self::optional_id(r.campaign_id.as_deref())?, "slug": wanted,
                "title_en": text(&r.title_en, 300)?, "title_fr": text(&r.title_fr, 300)?,
                "body_en": text(&r.body_en, 40000)?, "body_fr": text(&r.body_fr, 40000)?,
                "state": state, "scheduled_for": scheduled,
                "newsroom_state": "internal", "published_at": Value::Null,
            }),
        )
    }

    /// Publishes a release to the public newsroom: the human act, and the
    /// only way there. Both languages' headline and body are needed.
    ///
    /// # Errors
    /// `InvalidPress` (`not_bilingual`, `published`, `not_found`,
    /// `no_organization`).
    pub(crate) fn press_publish_release(&self, id: &str) -> Result<()> {
        let r: PressRelease = self.press_get(Kind::Release, id.trim())?;
        if r.newsroom_state == "published" {
            return Err(invalid("published"));
        }
        if [&r.title_en, &r.title_fr, &r.body_en, &r.body_fr]
            .iter()
            .any(|s| s.trim().is_empty())
        {
            return Err(invalid("not_bilingual"));
        }
        self.press_save(
            Kind::Release,
            &r.id,
            json!({ "state": "newsroom", "newsroom_state": "published", "published_at": now_rfc3339() }),
        )?;
        Ok(())
    }

    /// Takes a release back out of the newsroom (a human act too): it is a
    /// draft again.
    ///
    /// # Errors
    /// `InvalidPress` (`not_published`, `not_found`, `no_organization`).
    pub(crate) fn press_unpublish_release(&self, id: &str) -> Result<()> {
        let r: PressRelease = self.press_get(Kind::Release, id.trim())?;
        if r.newsroom_state != "published" {
            return Err(invalid("not_published"));
        }
        self.press_save(
            Kind::Release,
            &r.id,
            json!({ "state": "draft", "newsroom_state": "internal", "published_at": Value::Null }),
        )?;
        Ok(())
    }

    /// The desk's outlets, by name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_outlets(&self) -> Result<Vec<PressOutlet>> {
        let mut out = self.press_list(Kind::Outlet, |o: &mut PressOutlet, s| o.sync = s)?;
        out.sort_by_key(|o| o.name.to_lowercase());
        Ok(out)
    }

    /// Saves an outlet (offline, queued).
    ///
    /// # Errors
    /// `InvalidPress` (`blank_name`, `too_long`, `bad_kind`, `bad_market`,
    /// `bad_language`, `bad_url`, `not_found`, `no_organization`).
    pub(crate) fn press_save_outlet(&self, o: &PressOutlet) -> Result<String> {
        let website = o.website.trim();
        self.press_save(
            Kind::Outlet,
            &o.id,
            json!({
                "name": required(&o.name, 200, "blank_name")?,
                "kind": one_of(if o.kind.is_empty() { "online" } else { &o.kind },
                    &["print", "broadcast", "online", "podcast", "newsletter", "other"], "bad_kind")?,
                "market": one_of(if o.market.is_empty() { "national" } else { &o.market },
                    &["national", "regional", "local"], "bad_market")?,
                "language": one_of(if o.language.is_empty() { "en" } else { &o.language },
                    &["en", "fr", "bilingual"], "bad_language")?,
                "website": if website.is_empty() { String::new() } else { press_unwrap_url(website)? },
                "note": text(&o.note, 4000)?,
            }),
        )
    }

    /// The desk's contacts, by name (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_contacts(&self) -> Result<Vec<PressContact>> {
        let mut out = self.press_list(Kind::Contact, |c: &mut PressContact, s| c.sync = s)?;
        out.sort_by_key(|c| c.name.to_lowercase());
        Ok(out)
    }

    /// Saves a contact (offline, queued).
    ///
    /// # Errors
    /// `InvalidPress` (`blank_name`, `too_long`, `bad_email`, `not_found`,
    /// `no_organization`).
    pub(crate) fn press_save_contact(&self, c: &PressContact) -> Result<String> {
        let email = c.email.trim().to_lowercase();
        if !email.is_empty() && !press_plausible_email(&email) {
            return Err(invalid("bad_email"));
        }
        self.press_save(
            Kind::Contact,
            &c.id,
            json!({
                "outlet_id": Self::optional_id(c.outlet_id.as_deref())?,
                "name": required(&c.name, 200, "blank_name")?,
                "beat": text(&c.beat, 200)?, "email": email, "note": text(&c.note, 4000)?,
            }),
        )
    }

    /// The desk's pitches, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_pitches(&self) -> Result<Vec<PressPitch>> {
        let mut out = self.press_list(Kind::Pitch, |p: &mut PressPitch, s| p.sync = s)?;
        out.sort_by(|a, b| b.id.cmp(&a.id));
        Ok(out)
    }

    /// Saves a pitch's words and links (offline, queued). Its status moves
    /// only through [`Core::press_mark_pitch_sent`] and
    /// [`Core::press_pitch_outcome`].
    ///
    /// # Errors
    /// `InvalidPress` (`blank_subject`, `too_long`, `bad_date`, `not_found`,
    /// `no_organization`).
    pub(crate) fn press_save_pitch(&self, p: &PressPitch) -> Result<String> {
        if p.subject_en.trim().is_empty() && p.subject_fr.trim().is_empty() {
            return Err(invalid("blank_subject"));
        }
        let status = if p.id.trim().is_empty() {
            "drafted".to_owned()
        } else {
            self.press_get::<PressPitch>(Kind::Pitch, p.id.trim())?
                .status
        };
        self.press_save(
            Kind::Pitch,
            &p.id,
            json!({
                "contact_id": Self::optional_id(p.contact_id.as_deref())?,
                "outlet_id": Self::optional_id(p.outlet_id.as_deref())?,
                "campaign_id": Self::optional_id(p.campaign_id.as_deref())?,
                "subject_en": text(&p.subject_en, 300)?, "subject_fr": text(&p.subject_fr, 300)?,
                "body_en": text(&p.body_en, 20000)?, "body_fr": text(&p.body_fr, 20000)?,
                "status": status,
                "follow_up_on": day(p.follow_up_on.as_deref())?.map(day_text),
            }),
        )
    }

    /// The `mailto:` that hands a pitch to the member's own mail, in
    /// `lang`'s words (the other language's when those are blank). The desk
    /// never sends.
    ///
    /// # Errors
    /// `InvalidPress` (`no_contact`, `no_email`, `not_found`,
    /// `no_organization`).
    pub(crate) fn press_pitch_mailto(&self, id: &str, lang: &str) -> Result<String> {
        let p: PressPitch = self.press_get(Kind::Pitch, id.trim())?;
        let contact_id = p.contact_id.clone().ok_or_else(|| invalid("no_contact"))?;
        let c: PressContact = self.press_get(Kind::Contact, &contact_id)?;
        if c.email.is_empty() {
            return Err(invalid("no_email"));
        }
        let pick = |en: &str, fr: &str| -> String {
            let (a, b) = if lang == "fr" { (fr, en) } else { (en, fr) };
            if a.trim().is_empty() { b } else { a }.to_owned()
        };
        let Some((local, domain)) = c.email.split_once('@') else {
            return Err(invalid("bad_email"));
        };
        Ok(format!(
            "mailto:{}@{}?subject={}&body={}",
            encode_mailto(local),
            encode_mailto(domain),
            encode_mailto(&pick(&p.subject_en, &p.subject_fr)),
            encode_mailto(&pick(&p.body_en, &p.body_fr)),
        ))
    }

    /// Marks a pitch sent, as the human says it was (now, or the time
    /// given).
    ///
    /// # Errors
    /// `InvalidPress` (`already_sent`, `not_found`, `no_organization`).
    pub(crate) fn press_mark_pitch_sent(&self, id: &str, at: Option<String>) -> Result<()> {
        let p: PressPitch = self.press_get(Kind::Pitch, id.trim())?;
        if p.status != "drafted" {
            return Err(invalid("already_sent"));
        }
        let at = at
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(now_rfc3339);
        self.press_save(
            Kind::Pitch,
            &p.id,
            json!({ "status": "sent", "sent_at": at }),
        )?;
        Ok(())
    }

    /// Records what came of a sent pitch: `replied`, `coverage`,
    /// `declined` or `none`, with a note.
    ///
    /// # Errors
    /// `InvalidPress` (`not_sent`, `bad_status`, `too_long`, `not_found`,
    /// `no_organization`).
    pub(crate) fn press_pitch_outcome(&self, id: &str, outcome: &str, note: &str) -> Result<()> {
        let p: PressPitch = self.press_get(Kind::Pitch, id.trim())?;
        if p.status == "drafted" {
            return Err(invalid("not_sent"));
        }
        let outcome = one_of(
            outcome,
            &["replied", "coverage", "declined", "none"],
            "bad_status",
        )?;
        self.press_save(
            Kind::Pitch,
            &p.id,
            json!({ "status": outcome, "outcome_note": text(note, 4000)? }),
        )?;
        Ok(())
    }

    /// The desk's coverage, newest first (offline).
    ///
    /// # Errors
    /// A store failure.
    pub(crate) fn press_mentions(&self) -> Result<Vec<PressMention>> {
        let mut out = self.press_list(Kind::Mention, |m: &mut PressMention, s| m.sync = s)?;
        out.sort_by(|a, b| b.published_at.cmp(&a.published_at));
        Ok(out)
    }

    /// Logs a mention (offline, queued): its address unwrapped and kept
    /// once per organization; the human's tone is the mark, the machine's
    /// stays a suggestion.
    ///
    /// # Errors
    /// `InvalidPress` (`blank_title`, `too_long`, `bad_url`, `duplicate`,
    /// `bad_sentiment`, `not_found`, `no_organization`).
    pub(crate) fn press_save_mention(&self, m: &PressMention) -> Result<String> {
        let title = required(&m.title, 500, "blank_title")?;
        let url = if m.url.trim().is_empty() {
            String::new()
        } else {
            press_unwrap_url(&m.url)?
        };
        let me = m.id.trim().to_owned();
        if !url.is_empty()
            && self
                .press_mentions()?
                .iter()
                .any(|o| o.url == url && o.id != me)
        {
            return Err(invalid("duplicate"));
        }
        let sentiment = one_of(
            if m.sentiment.is_empty() {
                "neutral"
            } else {
                &m.sentiment
            },
            &["positive", "neutral", "negative"],
            "bad_sentiment",
        )?;
        let published = m
            .published_at
            .clone()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or_else(now_rfc3339);
        self.press_save(
            Kind::Mention,
            &m.id,
            json!({
                "outlet_id": Self::optional_id(m.outlet_id.as_deref())?,
                "campaign_id": Self::optional_id(m.campaign_id.as_deref())?,
                "source": text(&m.source, 200)?, "title": title, "url": url,
                "sentiment": sentiment, "published_at": published,
            }),
        )
    }

    // ------------------------------------------------------ what the desk shows

    /// The editorial calendar between two days (`YYYY-MM-DD`, inclusive):
    /// campaign spans that touch it, scheduled content, release dates and
    /// pitch follow-ups, by day. Read-only: each item opens its record.
    ///
    /// # Errors
    /// `InvalidPress("bad_date")`; a store failure.
    pub(crate) fn press_calendar(
        &self,
        from: &str,
        to: &str,
        lang: &str,
    ) -> Result<Vec<PressCalendarItem>> {
        let from = day(Some(from))?.ok_or_else(|| invalid("bad_date"))?;
        let to = day(Some(to))?.ok_or_else(|| invalid("bad_date"))?;
        let title = |en: &str, fr: &str| -> String {
            let (a, b) = if lang == "fr" { (fr, en) } else { (en, fr) };
            if a.trim().is_empty() { b } else { a }.to_owned()
        };
        let within = |d: Date| d >= from && d <= to;
        let mut out = Vec::new();
        for c in self.press_campaigns()? {
            let (Ok(Some(s)), e) = (day(c.starts_on.as_deref()), day(c.ends_on.as_deref())) else {
                continue;
            };
            let e = e.ok().flatten().unwrap_or(s);
            if s <= to && e >= from {
                out.push(PressCalendarItem {
                    kind: "campaign".into(),
                    id: c.id,
                    title: c.name,
                    start: day_text(s),
                    end: Some(day_text(e)),
                });
            }
        }
        for c in self.press_content()? {
            if c.status == "published" {
                continue;
            }
            if let Ok(Some(d)) = day(c.scheduled_for.as_deref())
                && within(d)
            {
                out.push(PressCalendarItem {
                    kind: "content".into(),
                    id: c.id,
                    title: title(&c.title_en, &c.title_fr),
                    start: day_text(d),
                    end: None,
                });
            }
        }
        for r in self.press_releases()? {
            let when = r.published_at.as_deref().or(r.scheduled_for.as_deref());
            if let Ok(Some(d)) = day(when)
                && within(d)
            {
                out.push(PressCalendarItem {
                    kind: "release".into(),
                    id: r.id,
                    title: title(&r.title_en, &r.title_fr),
                    start: day_text(d),
                    end: None,
                });
            }
        }
        for p in self.press_pitches()? {
            if matches!(p.status.as_str(), "coverage" | "declined" | "none") {
                continue;
            }
            if let Ok(Some(d)) = day(p.follow_up_on.as_deref())
                && within(d)
            {
                out.push(PressCalendarItem {
                    kind: "pitch".into(),
                    id: p.id,
                    title: title(&p.subject_en, &p.subject_fr),
                    start: day_text(d),
                    end: None,
                });
            }
        }
        out.sort_by(|a, b| a.start.cmp(&b.start).then_with(|| a.title.cmp(&b.title)));
        Ok(out)
    }

    /// The Desk's counts as of `today` (`YYYY-MM-DD`), from stored rows.
    ///
    /// # Errors
    /// `InvalidPress("bad_date")`; a store failure.
    pub(crate) fn press_desk_counts(&self, today: &str) -> Result<PressDeskCounts> {
        let today = day(Some(today))?.ok_or_else(|| invalid("bad_date"))?;
        let week_end = today + Duration::days(6);
        let month_ago = today - Duration::days(30);
        let in_week =
            |v: Option<&str>| matches!(day(v), Ok(Some(d)) if d >= today && d <= week_end);
        let count = |n: usize| u32::try_from(n).unwrap_or(u32::MAX);
        Ok(PressDeskCounts {
            active_campaigns: count(
                self.press_campaigns()?
                    .iter()
                    .filter(|c| c.status == "active")
                    .count(),
            ),
            scheduled_this_week: count(
                self.press_content()?
                    .iter()
                    .filter(|c| c.status == "scheduled" && in_week(c.scheduled_for.as_deref()))
                    .count()
                    + self
                        .press_releases()?
                        .iter()
                        .filter(|r| r.state == "scheduled" && in_week(r.scheduled_for.as_deref()))
                        .count(),
            ),
            coverage_last_30_days: count(
                self.press_mentions()?
                    .iter()
                    .filter(|m| {
                        matches!(day(m.published_at.as_deref()), Ok(Some(d)) if d > month_ago && d <= today)
                    })
                    .count(),
            ),
            pitches_waiting: count(
                self.press_pitches()?
                    .iter()
                    .filter(|p| p.status == "sent")
                    .count(),
            ),
            prompts_cited: count(
                self.press_geo_prompts()?
                    .iter()
                    .filter(|p| p.result == "cited")
                    .count(),
            ),
        })
    }

    // ------------------------------------------------------------- the sync

    /// The fallback operation identity of a legacy row with no stored id.
    /// Conflict shadows are evidence about the server, not mutation facts;
    /// `_deleted` is a fact and stays.
    fn press_fallback_operation_id(
        org: &str,
        kind: Kind,
        id: &str,
        revision: i64,
        body: &Value,
    ) -> String {
        let mut facts = body.clone();
        if let Some(obj) = facts.as_object_mut() {
            obj.retain(|key, _| key == DELETED || !key.starts_with('_'));
        }
        Uuid::new_v5(
            &Uuid::NAMESPACE_URL,
            format!("press|{org}|{}|{id}|{revision}|{facts}", kind.table()).as_bytes(),
        )
        .to_string()
    }

    /// Pushes each queued row mutation through the server's atomic
    /// compare-and-write admission boundary.
    fn push_press_rows(&self, session: &mut Session, org: &str, user: &str) -> Result<u32> {
        let mut pushed = 0;
        let queued = self.db().press_queued(org)?;
        for (kind, id, revision, body) in queued {
            let base_revision = body.get("sync_revision").and_then(Value::as_i64);
            let operation_id = body.get(OP_ID).and_then(Value::as_str).map_or_else(
                || Self::press_fallback_operation_id(org, kind, &id, revision, &body),
                str::to_owned,
            );
            let deleted = is_deleted(&body);
            let mut row = body.clone();
            if let Some(obj) = row.as_object_mut() {
                obj.retain(|key, _| {
                    !key.starts_with('_') && key != "sync_revision" && key != "updated_at"
                });
            }
            if !deleted {
                row["org_id"] = Value::String(org.to_owned());
                if let Some(obj) = row.as_object_mut() {
                    if kind.has_created_by() {
                        obj.entry("created_by")
                            .or_insert(Value::String(user.to_owned()));
                    } else {
                        obj.remove("created_by");
                    }
                }
            }
            let args = json!({
                "p_operation_id": operation_id,
                "p_table": kind.table(),
                "p_row_id": id,
                "p_org_id": org,
                "p_base_revision": base_revision,
                "p_body": if deleted { json!({}) } else { row },
                "p_deleted": deleted,
            });
            let admitted = match self.press_call(session, |t| {
                self.remote.rpc(t, "press_row_sync_write", &args)
            }) {
                Ok(result) => Ok(result),
                Err(CoreError::Rejected(code)) => Err(code),
                Err(e) => return Err(e),
            };
            match admitted {
                Ok(result) => {
                    if deleted {
                        self.db().press_forget(kind, org, &id)?;
                    } else {
                        self.db().press_sent(
                            kind,
                            org,
                            &id,
                            revision,
                            None,
                            result.get("revision").and_then(Value::as_i64),
                        )?;
                    }
                    pushed += 1;
                }
                Err(code) => {
                    if deleted {
                        self.db()
                            .press_restore_deleted(kind, org, &id, revision, &body, &code)?;
                    } else {
                        self.db()
                            .press_sent(kind, org, &id, revision, Some(&code), None)?;
                    }
                }
            }
        }
        Ok(pushed)
    }

    /// Reads the whole pending review queue in backward composite
    /// `created_at`/`id` keyset pages. Only an empty page proves completion;
    /// malformed or repeated server evidence fails closed rather than
    /// silently dropping pending suggestions during the replacing sync.
    fn press_suggestion_rows(&self, session: &mut Session, org_id: &Uuid) -> Result<Vec<Value>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut cursor: Option<(String, String)> = None;
        loop {
            let mut path = format!(
                "/rest/v1/press_suggestions?select=*&org_id=eq.{org_id}&status=eq.pending&order=created_at.desc,id.desc&limit=200"
            );
            if let Some((created_at, id)) = cursor.as_ref() {
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                crate::supabase::push_backward_key_filter_on(
                    &mut path,
                    "created_at",
                    created_at,
                    id,
                );
            }
            let answer = self.press_call(session, |t| self.remote.get_rows(t, &path))?;
            let Some(page) = answer.as_array() else {
                return Err(CoreError::Server("bad_response".into()));
            };
            if page.is_empty() {
                break;
            }
            for row in page {
                let Some(id) = row.get("id").and_then(Value::as_str) else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                let Some(created_at) = row.get("created_at").and_then(Value::as_str) else {
                    return Err(CoreError::Server("bad_response".into()));
                };
                if !crate::supabase::valid_backward_key(created_at, id) {
                    return Err(CoreError::Server("bad_response".into()));
                }
                if !seen.insert(id.to_owned())
                    || !crate::supabase::backward_key_is_before(cursor.as_ref(), created_at, id)
                {
                    return Err(CoreError::Server("bad_pagination".into()));
                }
                cursor = Some((created_at.to_owned(), id.to_owned()));
                rows.push(row.clone());
            }
        }
        Ok(rows)
    }

    /// Sends what is queued for the active organization, then reads its
    /// desk again. A refusal stays on its row with the server's code.
    pub(crate) fn sync_press(&self, session: &mut Session) -> Result<u32> {
        if let PressDoor::NeedsOrganization = self.press_read_memberships(session)? {
            return Ok(0);
        }
        let Some(m) = self.press_active_membership()? else {
            return Ok(0);
        };
        if m.closing {
            return Ok(0);
        }
        let org = m.organization_id.clone();
        let user = session.user_id.clone();
        let pushed = self.push_press_rows(session, &org, &user)?;
        let org_id = Uuid::parse_str(&org).map_err(|_| invalid("bad_organization"))?;
        for kind in Kind::ALL {
            let rows = if matches!(kind, Kind::Suggestion) {
                self.press_suggestion_rows(session, &org_id)?
            } else if kind.read_filter().is_empty() {
                // PostgREST caps one answer; a desk's mentions or list members
                // can be far past it. Read every page in id order, keyset
                // rather than offset so a row written during the read cannot
                // shift the pages underneath it.
                let mut rows = Vec::new();
                let mut seen = std::collections::HashSet::new();
                let mut after = String::new();
                loop {
                    let keyset = if after.is_empty() {
                        String::new()
                    } else {
                        format!("&id=gt.{after}")
                    };
                    let path = format!(
                        "/rest/v1/{}?select=*&org_id=eq.{org_id}&order=id.asc&limit=1000{}",
                        kind.table(),
                        keyset
                    );
                    let page = self.press_call(session, |t| self.remote.get_rows(t, &path))?;
                    let Some(page) = page.as_array() else {
                        return Err(CoreError::Server("bad_response".into()));
                    };
                    if page.is_empty() {
                        break;
                    }
                    let mut next = None;
                    for row in page {
                        let id = row
                            .get("id")
                            .and_then(Value::as_str)
                            .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                        if Uuid::parse_str(id).is_err() {
                            return Err(CoreError::Server("bad_response".into()));
                        }
                        if !seen.insert(id.to_owned()) {
                            return Err(CoreError::Server("bad_pagination".into()));
                        }
                        next = Some(id.to_owned());
                        rows.push(row.clone());
                    }
                    after = next.ok_or_else(|| CoreError::Server("bad_response".into()))?;
                }
                rows
            } else {
                let path = format!(
                    "/rest/v1/{}?select=*&org_id=eq.{org_id}{}",
                    kind.table(),
                    kind.read_filter()
                );
                let rows = self.press_call(session, |t| self.remote.get_rows(t, &path))?;
                rows.as_array()
                    .cloned()
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?
            };
            self.db().press_apply(kind, &org, &rows)?;
        }
        self.press_sync_paige(session)?;
        Ok(pushed)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::remote::{AuthUser, Remote};
    use std::collections::BTreeMap;
    use std::sync::{Arc, Mutex};

    const USER: &str = "6f1c1f9e-3b55-4d8a-9a52-0c7d1f0d4a11";

    fn percent_decoded(input: &str) -> String {
        let bytes = input.as_bytes();
        let mut out = Vec::with_capacity(bytes.len());
        let mut index = 0;
        while index < bytes.len() {
            if bytes[index] == b'%' && index + 2 < bytes.len() {
                let hex = std::str::from_utf8(&bytes[index + 1..index + 3]).unwrap_or_default();
                if let Ok(value) = u8::from_str_radix(hex, 16) {
                    out.push(value);
                    index += 3;
                    continue;
                }
            }
            out.push(bytes[index]);
            index += 1;
        }
        String::from_utf8_lossy(&out).into_owned()
    }

    /// Press's project, as far as the door and the sync reach it.
    #[derive(Default)]
    struct Server {
        /// The member's organizations: id, name, slug, role.
        orgs: Vec<(String, String, String, String)>,
        tables: BTreeMap<String, BTreeMap<String, Value>>,
        /// Refuse writes to this table with this code.
        refuse: Option<(String, String)>,
        claimed: u32,
        /// Every function called: its name and body.
        calls: Vec<(String, Value)>,
        /// The newsroom contact email, by organization.
        newsroom_email: BTreeMap<String, String>,
        /// The organization's own website, by organization.
        website: BTreeMap<String, String>,
        /// Every patch: its table and fields.
        patches: Vec<(String, Value)>,
        /// Every table read path.
        reads: Vec<String>,
        /// Collection reads malformed into an object instead of an array, by table.
        object_reads: std::collections::BTreeSet<String>,
        /// Collection reads carrying rows missing required fields, by table or RPC.
        malformed_rows: std::collections::BTreeSet<String>,
        /// Refuse account deletion once with this code.
        delete_account_refusal: Option<String>,
        /// Closing state and purge day, by organization.
        closing: BTreeMap<String, Option<String>>,
        /// Operation receipts keyed by organization and operation id: exact facts and result.
        sync_ops: BTreeMap<String, (String, Value)>,
        /// The fake server's monotonic row revision.
        next_sync_revision: i64,
    }

    #[derive(Clone, Default)]
    struct Fake(Arc<Mutex<Server>>);

    fn fake_suggestion_page(s: &Server, path: &str) -> Value {
        let decoded = percent_decoded(path);
        let org = decoded
            .split("org_id=eq.")
            .nth(1)
            .unwrap()
            .split('&')
            .next()
            .unwrap();
        let limit = decoded
            .split('&')
            .find_map(|part| part.strip_prefix("limit="))
            .and_then(|n| n.parse::<usize>().ok())
            .unwrap_or(usize::MAX);
        let mut rows: Vec<Value> =
            s.tables
                .get("press_suggestions")
                .map_or_else(Vec::new, |rows| {
                    rows.values()
                        .filter(|row| {
                            row["org_id"] == json!(org) && row["status"] == json!("pending")
                        })
                        .cloned()
                        .collect()
                });
        rows.sort_by(|a, b| {
            let key = |row: &Value| {
                (
                    row["created_at"].as_str().unwrap_or_default().to_owned(),
                    row["id"].as_str().unwrap_or_default().to_owned(),
                )
            };
            key(b).cmp(&key(a))
        });
        let time_mark = "created_at.lt.\"";
        if let Some(mark) = decoded.find(time_mark) {
            let rest = &decoded[mark + time_mark.len()..];
            let created = rest.split('"').next().unwrap_or_default().to_owned();
            let id_mark = decoded
                .find("id.lt.\"")
                .unwrap_or_else(|| panic!("missing backward suggestion id cursor: {decoded}"));
            let rest = &decoded[id_mark + "id.lt.\"".len()..];
            let id = rest.split('"').next().unwrap_or_default().to_owned();
            rows.retain(|row| {
                (
                    row["created_at"].as_str().unwrap_or_default().to_owned(),
                    row["id"].as_str().unwrap_or_default().to_owned(),
                ) < (created.clone(), id.clone())
            });
        }
        rows.truncate(limit.min(500));
        Value::Array(rows)
    }

    impl Remote for Fake {
        fn domain(&self) -> &'static str {
            "press"
        }
        fn request_code(&self, _: &str) -> Result<()> {
            Ok(())
        }
        fn verify_code(&self, email: &str, _: &str) -> Result<Session> {
            Ok(Session {
                access_token: "t".into(),
                refresh_token: "r".into(),
                expires_at: i64::MAX / 2,
                user_id: USER.into(),
                email: email.into(),
            })
        }
        fn get_user(&self, _: &str) -> Result<AuthUser> {
            Err(CoreError::Offline)
        }
        fn refresh(&self, _: &str) -> Result<Session> {
            Err(CoreError::SignedOut)
        }
        fn record_cash(&self, _: &str, _: &crate::ledger::PendingCash) -> Result<()> {
            Err(CoreError::Offline)
        }
        fn fetch_accounts(&self, _: &str) -> Result<Vec<crate::ledger::ServerAccount>> {
            Err(CoreError::Offline)
        }
        fn fetch_cash_events(
            &self,
            _: &str,
            _: u32,
        ) -> Result<Vec<crate::ledger::ServerCashEvent>> {
            Err(CoreError::Offline)
        }
        #[cfg(feature = "memory")]
        fn push_memory(
            &self,
            _: &str,
            _: &crate::memory::MemoryOp,
        ) -> Result<Option<crate::memory::MemoryReceipt>> {
            panic!("Press has no personal memory vault")
        }
        #[cfg(feature = "memory")]
        fn fetch_memory_changes(
            &self,
            _: &str,
            _since_seq: i64,
            _: u32,
        ) -> Result<crate::memory::MemoryPull> {
            panic!("Press has no personal memory vault")
        }
        #[cfg(feature = "checkin")]
        fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64> {
            panic!("Press has no check-ins")
        }
        #[cfg(feature = "checkin")]
        fn fetch_checkins(
            &self,
            _: &str,
            _: u32,
            _: &[String],
        ) -> Result<(
            Vec<crate::checkin::ServerCheckin>,
            Vec<crate::checkin::ServerCheckinState>,
        )> {
            panic!("Press has no check-ins")
        }
        #[allow(clippy::too_many_lines)] // the fake server mirrors each RPC explicitly
        fn rpc(&self, _: &str, name: &str, args: &Value) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            if name == "press_memberships" && s.object_reads.contains(name) {
                return Ok(json!({}));
            }
            if name == "press_memberships" && s.malformed_rows.contains(name) {
                return Ok(json!([{"organization_id": "dddddddd-0000-4000-8000-0000000000aa"}]));
            }
            match name {
                "claim_press_invitations" => {
                    s.claimed += 1;
                    Ok(json!(0))
                }
                "press_row_sync_write" => {
                    let table = args["p_table"].as_str().unwrap_or_default().to_owned();
                    let row_id = args["p_row_id"].as_str().unwrap_or_default().to_owned();
                    let org = args["p_org_id"].as_str().unwrap_or_default().to_owned();
                    let op = args["p_operation_id"].as_str().unwrap_or_default().to_owned();
                    let receipt_key = format!("{org}:{op}");
                    let fingerprint = json!({
                        "table": table,
                        "row_id": row_id,
                        "base_revision": args["p_base_revision"],
                        "body": args["p_body"],
                        "deleted": args["p_deleted"],
                    })
                    .to_string();
                    if let Some((facts, result)) = s.sync_ops.get(&receipt_key) {
                        if facts != &fingerprint {
                            return Err(CoreError::Rejected("key_conflict".into()));
                        }
                        return Ok(result.clone());
                    }
                    if let Some((t, code)) = &s.refuse
                        && t == &table
                    {
                        return Err(CoreError::Rejected(code.clone()));
                    }
                    let base = args["p_base_revision"].as_i64();
                    let deleted = args["p_deleted"].as_bool().unwrap_or(false);
                    s.next_sync_revision += 1;
                    let next_revision = s.next_sync_revision;
                    let rows = s.tables.entry(table.clone()).or_default();
                    let existing = rows.get(&row_id).cloned();
                    let mut revision = 0;
                    if deleted {
                        if let Some(old) = existing {
                            let current = old.get("sync_revision").and_then(Value::as_i64).unwrap_or(0);
                            if base != Some(current) {
                                return Err(CoreError::Rejected("sync_conflict".into()));
                            }
                            rows.remove(&row_id);
                            if matches!(table.as_str(), "press_lists" | "press_media_contacts") {
                                let key = if table == "press_lists" { "list_id" } else { "contact_id" };
                                let members = s.tables.entry("press_list_members".into()).or_default();
                                members.retain(|_, member| {
                                    member.get(key).and_then(Value::as_str) != Some(row_id.as_str())
                                });
                            }
                            revision = next_revision;
                        }
                    } else {
                        let mut row = args["p_body"].clone();
                        if let Some(obj) = row.as_object_mut() {
                            obj.remove(OP_ID);
                            obj.remove("sync_revision");
                            obj.remove("updated_at");
                            obj.insert("id".into(), json!(row_id));
                            obj.insert("org_id".into(), json!(org));
                        }
                        if let Some(old) = existing {
                            let current = old.get("sync_revision").and_then(Value::as_i64).unwrap_or(0);
                            if base != Some(current) {
                                return Err(CoreError::Rejected("sync_conflict".into()));
                            }
                            if let (Some(obj), Some(old_obj)) = (row.as_object_mut(), old.as_object()) {
                                if let Some(created_at) = old_obj.get("created_at") {
                                    obj.insert("created_at".into(), created_at.clone());
                                }
                                if let Some(created_by) = old_obj.get("created_by") {
                                    obj.insert("created_by".into(), created_by.clone());
                                }
                            }
                        } else {
                            if base.is_some() {
                                return Err(CoreError::Rejected("sync_conflict".into()));
                            }
                            if let Some(obj) = row.as_object_mut() {
                                obj.entry("created_at").or_insert(json!("2026-01-01T00:00:00Z"));
                                if table == "press_list_members" {
                                    obj.remove("created_by");
                                } else {
                                    obj.entry("created_by").or_insert(json!(USER));
                                }
                            }
                        }
                        revision = next_revision;
                        row["sync_revision"] = json!(revision);
                        rows.insert(row_id.clone(), row);
                    }
                    let result = json!({"result": "ok", "revision": revision, "table": table,
                                        "row_id": row_id, "deleted": deleted});
                    s.sync_ops.insert(receipt_key, (fingerprint, result.clone()));
                    Ok(result)
                }
                "press_create_org" => {
                    let id = Uuid::new_v4().to_string();
                    let name = args["p_name"].as_str().unwrap().to_owned();
                    let slug = press_slug(&name);
                    s.orgs
                        .push((id.clone(), name, slug.clone(), "owner".into()));
                    Ok(json!({"id": id, "slug": slug}))
                }
                "press_memberships" => Ok(Value::Array(
                    s.orgs
                        .iter()
                        .map(|(id, name, slug, role)| {
                            let purge_after = s.closing.get(id).cloned().flatten();
                            json!({"organization_id": id, "name": name, "slug": slug,
                                   "role": role, "closing": purge_after.is_some(),
                                   "purge_after": purge_after,
                                   "newsroom_email": s.newsroom_email.get(id).cloned().unwrap_or_default(),
                                   "website": s.website.get(id).cloned().unwrap_or_default(),
                                   "agent_ceiling": {}})
                        })
                        .collect(),
                )),
                "press_close_org" => {
                    let org = args["p_org"].as_str().unwrap_or_default();
                    let typed = args["p_confirm_name"].as_str().unwrap_or_default();
                    let Some((_, name, _, role)) = s.orgs.iter().find(|o| o.0 == org) else {
                        return Ok(json!({"error": "not_allowed"}));
                    };
                    if role != "owner" {
                        return Ok(json!({"error": "not_allowed"}));
                    }
                    if s.closing.get(org).is_some_and(Option::is_some) {
                        return Ok(json!({"error": "already_closing"}));
                    }
                    if typed.trim().to_lowercase() != name.trim().to_lowercase() {
                        return Ok(json!({"error": "wrong_name"}));
                    }
                    let purge_after = "2027-01-22T00:00:00Z".to_owned();
                    s.closing.insert(org.to_owned(), Some(purge_after.clone()));
                    Ok(json!({"purge_after": purge_after}))
                }
                "press_cancel_close" => {
                    let org = args["p_org"].as_str().unwrap_or_default();
                    if !s.closing.get(org).is_some_and(Option::is_some) {
                        return Ok(json!({"error": "not_closing"}));
                    }
                    s.closing.insert(org.to_owned(), None);
                    Ok(json!({}))
                }
                "press_set_newsroom_email" => {
                    let org = args["p_org"].as_str().unwrap().to_owned();
                    let role = s.orgs.iter().find(|o| o.0 == org).map(|o| o.3.clone());
                    if role.as_deref() == Some("member") {
                        return Ok(json!({"error": "not_allowed"}));
                    }
                    let email = args["p_email"].as_str().unwrap().to_owned();
                    s.newsroom_email.insert(org, email);
                    Ok(json!({"ok": true}))
                }
                "press_leave_org" => {
                    let id = args["p_org"].as_str().unwrap();
                    let at = s.orgs.iter().position(|o| o.0 == id).unwrap();
                    if s.orgs[at].3 == "owner" {
                        return Ok(json!({"error": "last_owner"}));
                    }
                    s.orgs.remove(at);
                    Ok(json!({}))
                }
                "press_team" => {
                    let org = args["p_org"].as_str().unwrap_or_default();
                    Ok(Value::Array(
                        s.orgs
                            .iter()
                            .filter(|o| o.0 == org)
                            .map(|o| {
                                json!({"user_id": USER, "email": "ada@maple.ca", "role": o.3,
                                       "joined_at": "2026-01-01T00:00:00Z"})
                            })
                            .collect(),
                    ))
                }
                "press_set_role" => {
                    let org = args["p_org"].as_str().unwrap_or_default();
                    let user = args["p_user"].as_str().unwrap_or_default();
                    let role = args["p_role"].as_str().unwrap_or_default();
                    if user != USER {
                        return Ok(json!({"error": "not_found"}));
                    }
                    if let Some(o) = s.orgs.iter_mut().find(|o| o.0 == org) {
                        o.3 = role.to_owned();
                    }
                    Ok(json!({}))
                }
                "press_remove_member" => {
                    let org = args["p_org"].as_str().unwrap_or_default();
                    let user = args["p_user"].as_str().unwrap_or_default();
                    if user != USER {
                        return Ok(json!({"error": "not_found"}));
                    }
                    s.orgs.retain(|o| o.0 != org);
                    Ok(json!({}))
                }
                _ => Err(CoreError::Rejected("unknown".into())),
            }
        }
        fn get_rows(&self, _: &str, path: &str) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            if path.starts_with("/rest/v1/press_access") {
                assert!(path.contains(&format!("user_id=eq.{USER}")));
                return Ok(Value::Array(
                    s.orgs
                        .iter()
                        .map(|(id, name, slug, role)| {
                            json!({"org_id": id, "role": role,
                                   "press_orgs": {"name": name, "slug": slug,
                                    "newsroom_email": s.newsroom_email.get(id).cloned().unwrap_or_default(),
                                    "website": s.website.get(id).cloned().unwrap_or_default(),
                                    "agent_ceiling": {}}})
                        })
                        .collect(),
                ));
            }
            let table = path
                .trim_start_matches("/rest/v1/")
                .split('?')
                .next()
                .unwrap();
            s.reads.push(path.to_owned());
            if s.object_reads.contains(table) {
                return Ok(json!({}));
            }
            if table == "press_suggestions" && path.contains("status=eq.pending") {
                return Ok(fake_suggestion_page(&s, path));
            }
            let org = path
                .split("org_id=eq.")
                .nth(1)
                .unwrap()
                .split('&')
                .next()
                .unwrap();
            let keyset = path
                .split('&')
                .find_map(|p| p.strip_prefix("id=gt."))
                .unwrap_or_default();
            let limit = path
                .split('&')
                .find_map(|p| p.strip_prefix("limit="))
                .and_then(|n| n.parse::<usize>().ok())
                .unwrap_or(usize::MAX);
            Ok(Value::Array(s.tables.get(table).map_or_else(
                Vec::new,
                |rows| {
                    let mut rows: Vec<Value> = rows
                        .values()
                        .filter(|r| r["org_id"] == json!(org))
                        .filter(|r| {
                            keyset.is_empty() || r["id"].as_str().unwrap_or_default() > keyset
                        })
                        .cloned()
                        .collect();
                    rows.sort_by_key(|r| r["id"].as_str().unwrap_or_default().to_owned());
                    rows.truncate(limit.min(500));
                    rows
                },
            )))
        }
        #[allow(clippy::too_many_lines, clippy::cast_possible_truncation)] // one fixture server models the small backend surface
        fn call_function(&self, _: &str, name: &str, body: &Value) -> Result<Value> {
            let mut s = self.0.lock().unwrap();
            s.calls.push((name.to_owned(), body.clone()));
            match (name, body["kind"].as_str()) {
                ("press-ai", Some("chat")) => {
                    let org = body["org_id"].as_str().unwrap_or_default().to_owned();
                    let text = body["message"].as_str().unwrap_or_default().to_owned();
                    let user_id = Uuid::new_v4().to_string();
                    let assistant_id = Uuid::new_v4().to_string();
                    let rows = s.tables.entry("press_chat_messages".into()).or_default();
                    let thread = body.get("thread_id").cloned().unwrap_or(Value::Null);
                    rows.insert(
                        user_id.clone(),
                        json!({
                            "id": user_id, "user_id": USER, "org_id": org, "thread_id": thread,
                            "role": "user", "content": text, "created_at": "2026-01-01T00:00:00Z"
                        }),
                    );
                    rows.insert(assistant_id.clone(), json!({
                        "id": assistant_id, "user_id": USER, "org_id": org, "thread_id": thread,
                        "role": "assistant", "content": "Pitch the Star's business desk first.",
                        "action": {"type": "add_contact", "detail": "Sam, Toronto Star", "ok": true,
                                   "refId": "r-1"},
                        "created_at": "2026-01-01T00:00:01Z"
                    }));
                    Ok(json!({
                        "reply": "Pitch the Star's business desk first.",
                        "thread_id": thread,
                        "message_id": assistant_id,
                        "action": {"type": "add_contact", "detail": "Sam, Toronto Star", "ok": true,
                                   "refId": "r-1"},
                        "sources": [{"kind": "outlet", "title": "Toronto Star"}],
                        "suggests": ["Draft the pitch"],
                    }))
                }
                ("press-ai", Some("chat_thread_new")) => {
                    let org = body["org_id"].as_str().unwrap_or_default().to_owned();
                    let id = Uuid::new_v4().to_string();
                    let row = json!({"id": id, "user_id": USER, "org_id": org, "title": null,
                                     "created_at": "2026-01-01T00:00:00Z"});
                    s.tables
                        .entry("press_chat_threads".into())
                        .or_default()
                        .insert(id.clone(), row.clone());
                    Ok(json!({"thread": row}))
                }
                ("press-ai", Some("chat_thread_delete")) => {
                    let id = body["thread_id"].as_str().unwrap_or_default();
                    if let Some(rows) = s.tables.get_mut("press_chat_threads") {
                        rows.remove(id);
                    }
                    if let Some(rows) = s.tables.get_mut("press_chat_messages") {
                        let gone: Vec<String> = rows
                            .iter()
                            .filter(|(_, r)| r.get("thread_id").and_then(Value::as_str) == Some(id))
                            .map(|(mid, _)| mid.clone())
                            .collect();
                        for mid in gone {
                            rows.remove(&mid);
                        }
                    }
                    Ok(json!({"deleted": true}))
                }
                ("press-ai", Some("chat_clear")) => {
                    let thread = body.get("thread_id").cloned().unwrap_or(Value::Null);
                    if let Some(rows) = s.tables.get_mut("press_chat_messages") {
                        let gone: Vec<String> = rows
                            .iter()
                            .filter(|(_, r)| {
                                r.get("thread_id").cloned().unwrap_or(Value::Null) == thread
                            })
                            .map(|(mid, _)| mid.clone())
                            .collect();
                        for mid in gone {
                            rows.remove(&mid);
                        }
                    }
                    Ok(json!({"cleared": true}))
                }
                ("press-ai", Some("chat_threads")) => {
                    let org = body["org_id"].as_str().unwrap_or_default();
                    let rows = s.tables.get("press_chat_threads").map_or_else(Vec::new, |rows| {
                        rows.values()
                            .filter(|r| r["org_id"] == json!(org) && r["user_id"] == json!(USER))
                            .map(|r| json!({"id": r["id"], "title": r["title"], "created_at": r["created_at"]}))
                            .collect()
                    });
                    Ok(json!({"threads": rows}))
                }
                ("press-ai", Some("chat_history")) => {
                    let org = body["org_id"].as_str().unwrap_or_default();
                    let thread = body.get("thread_id").cloned().unwrap_or(Value::Null);
                    let before = body.get("before").and_then(Value::as_str);
                    let before_id = body.get("before_id").and_then(Value::as_str);
                    let limit = body.get("limit").and_then(Value::as_u64).unwrap_or(60) as usize;
                    let mut rows =
                        s.tables
                            .get("press_chat_messages")
                            .map_or_else(Vec::new, |rows| {
                                rows.values()
                                    .filter(|r| {
                                        r["org_id"] == json!(org)
                                            && r["user_id"] == json!(USER)
                                            && r.get("thread_id").cloned().unwrap_or(Value::Null)
                                                == thread
                                            && before.is_none_or(|b| {
                                                let at =
                                                    r["created_at"].as_str().unwrap_or_default();
                                                match before_id {
                                                    Some(id) => {
                                                        at < b
                                                            || (at == b
                                                                && r["id"]
                                                                    .as_str()
                                                                    .unwrap_or_default()
                                                                    < id)
                                                    }
                                                    None => at <= b,
                                                }
                                            })
                                    })
                                    .cloned()
                                    .collect()
                            });
                    rows.sort_by_key(|r| {
                        (
                            r["created_at"].as_str().unwrap_or_default().to_owned(),
                            r["id"].as_str().unwrap_or_default().to_owned(),
                        )
                    });
                    rows.reverse();
                    rows.truncate(limit);
                    rows.reverse();
                    Ok(json!({"turns": rows}))
                }
                ("press-ai", Some("fetch-meta")) => Ok(json!({
                    "title": "Maple opens on Queen", "source": "Toronto Star",
                    "published_at": "2026-11-20T15:00:00Z", "url": body["url"],
                })),
                ("press-ai", Some("draft")) => Ok(json!({"draft": {
                    "title_en": "New bread", "title_fr": "Nouveau pain",
                    "body_en": "Rye, baked daily.", "body_fr": "Seigle, cuit chaque jour."}})),
                ("press-ai", Some("write-release")) => Ok(json!({"release": {
                    "headline_en": "Maple opens", "headline_fr": "Maple ouvre",
                    "dateline_en": "TORONTO, Nov. 23", "dateline_fr": "TORONTO, 23 nov.",
                    "body_en": "Maple opens.", "body_fr": "Maple ouvre.",
                    "boilerplate_en": "About Maple.", "boilerplate_fr": ""}})),
                ("press-ai", Some("tone")) => Ok(json!({"sentiment": "positive", "stored": false})),
                ("press-ai", Some("summary")) => Ok(json!({"intro": "A quiet month."})),
                (
                    "press-ai",
                    Some("pitch" | "media-list" | "prep-brief" | "crisis-draft" | "prompts"),
                ) => Ok(json!({"suggestion_id": "s"})),
                ("press-ai", Some("accept-suggestion")) => {
                    let sid = body["suggestion_id"].as_str().unwrap_or_default();
                    let org = s
                        .tables
                        .get("press_suggestions")
                        .and_then(|rows| rows.get(sid))
                        .filter(|row| row["kind"] == json!("memory"))
                        .map(|row| row["org_id"].clone());
                    let memory = org.map(|org| {
                        let id = Uuid::new_v4().to_string();
                        s.tables
                            .entry("press_memories".into())
                            .or_default()
                            .insert(id.clone(), json!({"id": id, "org_id": org, "kind": "note"}));
                        id
                    });
                    Ok(
                        json!({"result": memory.map_or_else(|| json!({}), |id| json!({"memory_id": id}))}),
                    )
                }
                ("press-ai", Some("upload-asset")) => {
                    let id = body["asset_id"].as_str().unwrap_or_default();
                    let org = body["org_id"].as_str().unwrap_or_default();
                    let object = Uuid::new_v4().to_string();
                    let key = format!("{org}/{id}/{object}");
                    let rows = s.tables.entry("press_assets".into()).or_default();
                    let Some(row) = rows.get_mut(id) else {
                        return Err(CoreError::Rejected("not_found".into()));
                    };
                    row["storage_key"] = json!(key);
                    Ok(json!({"storage_key": key}))
                }
                ("press-ai", Some("forget-memory")) => {
                    let id = body["memory_id"].as_str().unwrap_or_default();
                    if let Some(rows) = s.tables.get_mut("press_memories") {
                        rows.remove(id);
                    }
                    Ok(json!({"forgotten": true}))
                }
                ("press-ai", Some("delete-account")) => {
                    if let Some(code) = s.delete_account_refusal.take() {
                        return Err(CoreError::Rejected(code));
                    }
                    s.orgs.clear();
                    Ok(json!({"deleted": true}))
                }
                ("press-ai", Some("chat_undo")) => {
                    let id = body["message_id"].as_str().unwrap_or_default();
                    if let Some(row) = s
                        .tables
                        .get_mut("press_chat_messages")
                        .and_then(|rows| rows.get_mut(id))
                        && let Some(action) = row.get_mut("action").and_then(Value::as_object_mut)
                    {
                        action.insert("undone".into(), json!(true));
                    }
                    Ok(json!({"ok": true}))
                }
                ("press-ai", Some("dismiss-suggestion")) | ("press-desk", _) => {
                    Ok(json!({"ok": true}))
                }
                _ => Err(CoreError::Rejected("unknown".into())),
            }
        }
        fn insert_member_row(&self, _: &str, table: &str, row: &Value) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            let mut row = row.clone();
            if row.get("id").is_none() {
                row["id"] = json!(Uuid::new_v4().to_string());
            }
            if row.get("created_at").is_none() {
                row["created_at"] = json!(now_rfc3339());
            }
            let id = row["id"].as_str().unwrap().to_owned();
            s.tables.entry(table.into()).or_default().insert(id, row);
            Ok(())
        }

        fn delete_rows(&self, _: &str, path: &str) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            let table = path
                .trim_start_matches("/rest/v1/")
                .split('?')
                .next()
                .unwrap()
                .to_owned();
            let id = path
                .split("id=eq.")
                .nth(1)
                .unwrap()
                .split('&')
                .next()
                .unwrap()
                .to_owned();
            assert!(
                path.contains("&org_id=eq."),
                "a delete is scoped to the desk"
            );
            if let Some((t, code)) = &s.refuse
                && t == &table
            {
                return Err(CoreError::Rejected(code.clone()));
            }
            if let Some(rows) = s.tables.get_mut(&table) {
                rows.remove(&id);
            }
            Ok(())
        }
        fn patch_rows(&self, _: &str, path: &str, fields: &Value) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            let table = path
                .trim_start_matches("/rest/v1/")
                .split('?')
                .next()
                .unwrap()
                .to_owned();
            if table == "press_orgs"
                && let Some(website) = fields.get("website").and_then(Value::as_str)
                && let Some(org) = path
                    .split("id=eq.")
                    .nth(1)
                    .and_then(|x| x.split('&').next())
                    .map(str::to_owned)
            {
                if website.is_empty() {
                    s.website.remove(&org);
                } else {
                    s.website.insert(org, website.to_owned());
                }
            }
            s.patches.push((table, fields.clone()));
            Ok(())
        }

        fn upsert_member_row(&self, _: &str, table: &str, _: &str, row: &Value) -> Result<()> {
            let mut s = self.0.lock().unwrap();
            if let Some((t, code)) = &s.refuse
                && t == table
            {
                return Err(CoreError::Rejected(code.clone()));
            }
            let id = row["id"].as_str().unwrap().to_owned();
            s.tables
                .entry(table.into())
                .or_default()
                .insert(id, row.clone());
            Ok(())
        }
    }

    fn core(fake: &Fake) -> Core {
        let core = Core::with_store(
            Store::open_in_memory(&[7; 32]).unwrap(),
            Box::new(fake.clone()),
        );
        core.verify_code("ada@maple.ca", "123456").unwrap();
        core
    }

    fn refused<T: std::fmt::Debug>(r: Result<T>) -> String {
        match r {
            Err(CoreError::InvalidPress(c)) => c,
            other => panic!("{other:?}"),
        }
    }

    #[test]
    fn the_door_makes_a_desk_and_its_creator_owns_it() {
        let fake = Fake::default();
        let core = core(&fake);
        assert_eq!(
            core.press().press_door().unwrap(),
            PressDoor::NeedsOrganization
        );
        assert_eq!(
            refused(core.press().press_create_organization("  ")),
            "blank_name"
        );
        let door = core
            .press()
            .press_create_organization(" Érable & Cie ")
            .unwrap();
        let PressDoor::Member(all) = door else {
            panic!()
        };
        assert_eq!(all[0].name, "Érable & Cie");
        assert_eq!(all[0].slug, "erable-cie");
        assert!(all[0].manages());
        assert_eq!(fake.0.lock().unwrap().claimed, 2);
        // The last owner stays.
        assert_eq!(
            refused(core.press().press_leave_organization()),
            "last_owner"
        );
    }

    #[test]
    fn leaving_erases_that_organizations_local_copy() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Spring launch".into(),
                ..PressCampaign::default()
            })
            .unwrap();
        let org = core
            .press()
            .press_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        {
            let db = core.db();
            db.meta_set(&format!("{NEWSROOM_EMAIL}{org}"), Some("press@maple.ca"))
                .unwrap();
            db.meta_set(&format!("{ORG_WEBSITE}{org}"), Some("https://maple.ca"))
                .unwrap();
            db.conn
                .execute(
                    "INSERT INTO agent_proposals
                       (id, kind, action, dedupe, subject, args, payload, sources, state,
                        created_at, expires_at, organization_id)
                     VALUES
                       ('p-leave', 'record', 'press.close_campaign', 'd-leave', '[]', '[]',
                        '{}', '[]', 'pending', '2026-01-01T00:00:00Z',
                        '2027-01-01T00:00:00Z', ?1)",
                    params![org],
                )
                .unwrap();
        }
        fake.0.lock().unwrap().orgs[0].3 = "member".into();
        core.press().press_leave_organization().unwrap();
        let db = core.db();
        let rows: i64 = db
            .conn
            .query_row(
                "SELECT count(*) FROM press_records WHERE organization_id = ?1",
                params![org],
                |r| r.get(0),
            )
            .unwrap();
        let proposals: i64 = db
            .conn
            .query_row(
                "SELECT count(*) FROM agent_proposals WHERE organization_id = ?1",
                params![org],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!((rows, proposals), (0, 0));
        assert!(
            db.meta_get(&format!("{NEWSROOM_EMAIL}{org}"))
                .unwrap()
                .is_none()
        );
        assert!(
            db.meta_get(&format!("{ORG_WEBSITE}{org}"))
                .unwrap()
                .is_none()
        );
        assert!(db.meta_get(ACTIVE_ORG).unwrap().is_none());
    }

    #[test]
    fn a_campaign_moves_only_as_the_desk_allows_and_its_budget_is_exact() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        let c = |status: &str| PressCampaign {
            name: "Spring launch".into(),
            status: status.into(),
            budget_cad: Some("1 500,50 $".into()),
            starts_on: Some("2026-12-01".into()),
            ends_on: Some("2026-12-20".into()),
            ..PressCampaign::default()
        };
        assert_eq!(
            refused(core.press().press_save_campaign(&c("paused"))),
            "bad_status"
        );
        let id = core.press().press_save_campaign(&c("draft")).unwrap();
        let saved = &core.press().press_campaigns().unwrap()[0];
        assert_eq!(saved.budget_cad.as_deref(), Some("1500.50"));
        assert!(saved.sync.pending);
        let mv = |status: &str| {
            core.press().press_save_campaign(&PressCampaign {
                id: id.clone(),
                ..c(status)
            })
        };
        assert_eq!(refused(mv("paused")), "bad_status");
        mv("active").unwrap();
        mv("paused").unwrap();
        mv("active").unwrap();
        mv("done").unwrap();
        assert_eq!(refused(mv("active")), "bad_status");
        assert_eq!(
            refused(core.press().press_save_campaign(&PressCampaign {
                ends_on: Some("2026-11-01".into()),
                ..c("draft")
            })),
            "ends_before_start"
        );
        assert_eq!(
            refused(core.press().press_save_campaign(&PressCampaign {
                budget_cad: Some("-5".into()),
                ..c("draft")
            })),
            "bad_amount"
        );
    }

    #[test]
    fn a_server_numeric_budget_reads_as_the_same_exact_decimal() {
        let fake = Fake::default();
        let first = core(&fake);
        first.press().press_create_organization("Maple").unwrap();
        first
            .press()
            .press_save_campaign(&PressCampaign {
                name: "Spring launch".into(),
                budget_cad: Some("1500.50".into()),
                ..PressCampaign::default()
            })
            .unwrap();
        first.sync().unwrap();
        {
            let mut server = fake.0.lock().unwrap();
            let row = server
                .tables
                .get_mut("press_campaigns")
                .and_then(|rows| rows.values_mut().next())
                .unwrap();
            // PostgREST's JSON for numeric(12,2), not the string the member typed.
            row["budget_cad"] = json!(1500.50);
        }
        let fresh = core(&fake);
        fresh.sync().unwrap();
        let campaigns = fresh.press().press_campaigns().unwrap();
        assert_eq!(campaigns.len(), 1);
        assert_eq!(campaigns[0].budget_cad.as_deref(), Some("1500.50"));
    }

    #[test]
    fn a_release_reaches_the_newsroom_only_by_its_act_in_both_languages() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        let id = core
            .press()
            .press_save_release(&PressRelease {
                title_en: "Maple opens in Québec".into(),
                ..PressRelease::default()
            })
            .unwrap();
        let r = &core.press().press_releases().unwrap()[0];
        assert_eq!(r.slug, "maple-opens-in-quebec");
        assert_eq!(r.newsroom_state, "internal");
        assert_eq!(
            refused(core.press().press_save_release(&PressRelease {
                title_en: "Maple opens in Québec".into(),
                ..PressRelease::default()
            })),
            "slug_taken"
        );
        // Not through a save, and not with one language.
        assert_eq!(
            refused(core.press().press_save_release(&PressRelease {
                id: id.clone(),
                title_en: "x".into(),
                state: "newsroom".into(),
                ..PressRelease::default()
            })),
            "bad_status"
        );
        assert_eq!(
            refused(core.press().press_publish_release(&id)),
            "not_bilingual"
        );
        core.press()
            .press_save_release(&PressRelease {
                id: id.clone(),
                slug: r.slug.clone(),
                title_en: "Maple opens in Québec".into(),
                title_fr: "Maple ouvre au Québec".into(),
                body_en: "Body.".into(),
                body_fr: "Texte.".into(),
                ..PressRelease::default()
            })
            .unwrap();
        core.press().press_publish_release(&id).unwrap();
        let r = &core.press().press_releases().unwrap()[0];
        assert_eq!(
            (r.state.as_str(), r.newsroom_state.as_str()),
            ("newsroom", "published")
        );
        assert!(r.published_at.is_some());
        assert_eq!(
            refused(core.press().press_save_release(&r.clone())),
            "published",
            "a published release is taken back before it changes"
        );
        core.press().press_unpublish_release(&id).unwrap();
        assert_eq!(core.press().press_releases().unwrap()[0].state, "draft");
    }

    #[test]
    fn a_pitch_is_handed_to_mail_and_marked_by_a_human() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        for bad in [
            "not an email",
            "jo@gazette.ca?cc=attacker.example",
            "jo@gazette.ca&cc=attacker.example",
            "jo@gazette",
        ] {
            assert_eq!(
                refused(core.press().press_save_contact(&PressContact {
                    name: "Jo".into(),
                    email: bad.into(),
                    ..PressContact::default()
                })),
                "bad_email",
                "accepted {bad}"
            );
        }
        let jo = core
            .press()
            .press_save_contact(&PressContact {
                name: "Jo Reporter".into(),
                email: " Jo@Gazette.CA ".into(),
                ..PressContact::default()
            })
            .unwrap();
        let id = core
            .press()
            .press_save_pitch(&PressPitch {
                contact_id: Some(jo),
                subject_en: "A story & more".into(),
                subject_fr: "Une histoire".into(),
                body_en: "Hello,\nthere".into(),
                ..PressPitch::default()
            })
            .unwrap();
        assert_eq!(
            core.press().press_pitch_mailto(&id, "en").unwrap(),
            "mailto:jo@gazette.ca?subject=A%20story%20%26%20more&body=Hello%2C%0Athere"
        );
        // French subject; the body falls back to English.
        assert!(
            core.press()
                .press_pitch_mailto(&id, "fr")
                .unwrap()
                .contains("subject=Une%20histoire&body=Hello")
        );
        let encoded = core
            .press()
            .press_save_contact(&PressContact {
                name: "Encoded Jo".into(),
                email: "jo%3Fcc%3Dattacker@gazette.ca".into(),
                ..PressContact::default()
            })
            .unwrap();
        let encoded_pitch = core
            .press()
            .press_save_pitch(&PressPitch {
                contact_id: Some(encoded),
                subject_en: "News".into(),
                ..PressPitch::default()
            })
            .unwrap();
        assert!(
            core.press()
                .press_pitch_mailto(&encoded_pitch, "en")
                .unwrap()
                .starts_with("mailto:jo%253fcc%253dattacker@gazette.ca?subject="),
            "a percent in the address cannot become a mail header"
        );
        assert_eq!(
            refused(core.press().press_pitch_outcome(&id, "coverage", "")),
            "not_sent"
        );
        core.press().press_mark_pitch_sent(&id, None).unwrap();
        assert_eq!(
            refused(core.press().press_mark_pitch_sent(&id, None)),
            "already_sent"
        );
        core.press()
            .press_pitch_outcome(&id, "coverage", "Ran Tuesday")
            .unwrap();
        let pitches = core.press().press_pitches().unwrap();
        let p = pitches.iter().find(|x| x.id == id).unwrap();
        assert_eq!(p.status, "coverage");
        assert!(p.sent_at.is_some());
    }

    #[test]
    fn coverage_is_kept_once_by_its_unwrapped_address() {
        assert_eq!(
            press_unwrap_url(
                "https://www.google.com/url?rct=j&url=https%3A%2F%2FNews.Example.ca%2Fstory%2F%3Futm_source%3Dx%26id%3D7&ct=ga"
            )
            .unwrap(),
            "https://news.example.ca/story?id=7"
        );
        assert_eq!(
            press_unwrap_url("https://google.ca./url?q=https%3A%2F%2Fnews.example%2Fregional")
                .unwrap(),
            "https://news.example/regional"
        );
        assert_eq!(
            press_unwrap_url("HTTPS://Gazette.ca/a/b/#top").unwrap(),
            "https://gazette.ca/a/b"
        );
        assert_eq!(
            press_unwrap_url("https://Gazette.ca.:443/a//?utm_source=x&id=7").unwrap(),
            "https://gazette.ca/a?id=7"
        );
        assert_eq!(
            press_unwrap_url("https://google.evil.example/url?url=https://x.example/").unwrap(),
            "https://google.evil.example/url?url=https%3A%2F%2Fx.example%2F"
        );
        assert_eq!(refused(press_unwrap_url("gazette")), "bad_url");
        let credentialed = format!("https://user:{}@gazette.ca/a", "secret");
        for bad in [
            credentialed.as_str(),
            "https://127.0.0.1/a",
            "https://[::1]/a",
            "https://intranet./a",
        ] {
            assert_eq!(refused(press_unwrap_url(bad)), "bad_url", "accepted {bad}");
        }
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        core.press()
            .press_save_mention(&PressMention {
                title: "Maple in the news".into(),
                url: "https://gazette.ca/maple?utm_campaign=x".into(),
                ..PressMention::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.press().press_save_mention(&PressMention {
                title: "Again".into(),
                url: "https://GAZETTE.ca/maple/".into(),
                ..PressMention::default()
            })),
            "duplicate"
        );
        assert_eq!(
            core.press().press_mentions().unwrap()[0].url,
            "https://gazette.ca/maple"
        );
    }

    #[test]
    fn the_calendar_and_the_desk_count_stored_dates_only() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Winter".into(),
                status: "active".into(),
                starts_on: Some("2026-11-20".into()),
                ends_on: Some("2026-12-10".into()),
                ..PressCampaign::default()
            })
            .unwrap();
        core.press()
            .press_save_content(&PressContent {
                title_en: "Post".into(),
                title_fr: "Publication".into(),
                status: "scheduled".into(),
                scheduled_for: Some("2026-11-25T14:00:00Z".into()),
                ..PressContent::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.press().press_save_content(&PressContent {
                title_en: "x".into(),
                status: "scheduled".into(),
                ..PressContent::default()
            })),
            "no_time"
        );
        assert_eq!(
            refused(core.press().press_save_content(&PressContent {
                title_en: "x".into(),
                status: "published".into(),
                ..PressContent::default()
            })),
            "no_address"
        );
        core.press()
            .press_save_mention(&PressMention {
                title: "Recent".into(),
                published_at: Some("2026-11-10T10:00:00Z".into()),
                ..PressMention::default()
            })
            .unwrap();
        core.press()
            .press_save_mention(&PressMention {
                title: "Old".into(),
                published_at: Some("2026-09-01T10:00:00Z".into()),
                ..PressMention::default()
            })
            .unwrap();
        let cal = core
            .press()
            .press_calendar("2026-11-01", "2026-11-30", "fr")
            .unwrap();
        let got: Vec<(&str, &str, &str)> = cal
            .iter()
            .map(|i| (i.kind.as_str(), i.title.as_str(), i.start.as_str()))
            .collect();
        assert_eq!(
            got,
            [
                ("campaign", "Winter", "2026-11-20"),
                ("content", "Publication", "2026-11-25"),
            ]
        );
        let counts = core.press().press_desk_counts("2026-11-23").unwrap();
        assert_eq!(
            counts,
            PressDeskCounts {
                active_campaigns: 1,
                scheduled_this_week: 1,
                coverage_last_30_days: 1,
                pitches_waiting: 0,
                prompts_cited: 0,
            }
        );
    }

    #[test]
    fn an_admitted_revision_survives_a_newer_local_revision() {
        let store = Store::open_in_memory(&[7; 32]).unwrap();
        let org = Uuid::new_v4().to_string();
        let id = Uuid::new_v4().to_string();
        store
            .press_put(
                Kind::Campaign,
                &org,
                &id,
                &json!({"id": id, "name": "first"}),
            )
            .unwrap();
        store
            .press_put(
                Kind::Campaign,
                &org,
                &id,
                &json!({"id": id, "name": "second"}),
            )
            .unwrap();
        let newer_operation = store
            .press_record(Kind::Campaign, &org, &id)
            .unwrap()
            .unwrap()[OP_ID]
            .clone();
        store
            .press_sent(Kind::Campaign, &org, &id, 1, None, Some(7))
            .unwrap();
        let body = store
            .press_record(Kind::Campaign, &org, &id)
            .unwrap()
            .unwrap();
        assert_eq!(body["sync_revision"], json!(7));
        assert_eq!(body[OP_ID], newer_operation);
    }

    #[test]
    fn a_stale_mutable_row_write_conflicts_without_overwriting_the_server() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Original".into(),
                ..PressCampaign::default()
            })
            .unwrap();
        core.sync().unwrap();
        let mut campaign = core.press().press_campaigns().unwrap().remove(0);
        assert!(!campaign.sync.pending);
        let id = campaign.id.clone();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("press_campaigns")
                .unwrap()
                .get_mut(&id)
                .unwrap();
            row["name"] = json!("Server-newer");
            row["sync_revision"] = json!(99);
        }
        campaign.name = "Device-stale".into();
        core.press().press_save_campaign(&campaign).unwrap();
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            let row = &s.tables["press_campaigns"][&id];
            assert_eq!(row["name"], json!("Server-newer"));
            assert_eq!(row["sync_revision"], json!(99));
        }
        let local = core.press().press_campaigns().unwrap().remove(0);
        assert_eq!(local.name, "Device-stale");
        assert_eq!(local.sync.error.as_deref(), Some("sync_conflict"));
    }

    fn conflicted_campaign(core: &Core, fake: &Fake) -> String {
        core.press().press_create_organization("Maple").unwrap();
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Original".into(),
                ..PressCampaign::default()
            })
            .unwrap();
        core.sync().unwrap();
        let mut campaign = core.press().press_campaigns().unwrap().remove(0);
        let id = campaign.id.clone();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("press_campaigns")
                .unwrap()
                .get_mut(&id)
                .unwrap();
            row["name"] = json!("Server-newer");
            row["sync_revision"] = json!(99);
            s.next_sync_revision = 99;
        }
        campaign.name = "Device-stale".into();
        core.press().press_save_campaign(&campaign).unwrap();
        core.sync().unwrap();
        assert_eq!(
            core.press().press_campaigns().unwrap()[0]
                .sync
                .error
                .as_deref(),
            Some("sync_conflict")
        );
        id
    }

    #[test]
    fn a_conflicted_press_row_can_be_reapplied_over_the_read_server_revision() {
        let fake = Fake::default();
        let core = core(&fake);
        let id = conflicted_campaign(&core, &fake);
        let org = core
            .press()
            .press_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        let old_operation = core
            .db()
            .press_record(Kind::Campaign, &org, &id)
            .unwrap()
            .unwrap()[OP_ID]
            .as_str()
            .unwrap()
            .to_owned();

        core.press().press_keep_local_row("campaign", &id).unwrap();
        let row = core
            .db()
            .press_record(Kind::Campaign, &org, &id)
            .unwrap()
            .unwrap();
        assert_ne!(row[OP_ID].as_str().unwrap(), old_operation);
        assert_eq!(row["sync_revision"], json!(99));
        assert!(row.get(SERVER_BODY).is_some());
        assert!(core.press().press_campaigns().unwrap()[0].sync.pending);

        assert_eq!(core.sync().unwrap().pushed, 1);
        assert_eq!(
            fake.0.lock().unwrap().tables["press_campaigns"][&id]["name"],
            json!("Device-stale")
        );
        let row = core
            .db()
            .press_record(Kind::Campaign, &org, &id)
            .unwrap()
            .unwrap();
        assert!(row.get(OP_ID).is_none());
        assert!(row.get(SERVER_BODY).is_none());
        assert!(!core.press().press_campaigns().unwrap()[0].sync.pending);
    }

    #[test]
    fn a_conflicted_press_row_can_be_replaced_with_the_read_server_row() {
        let fake = Fake::default();
        let core = core(&fake);
        let id = conflicted_campaign(&core, &fake);

        core.press().press_use_server_row("campaign", &id).unwrap();
        let local = core.press().press_campaigns().unwrap().remove(0);
        assert_eq!(local.name, "Server-newer");
        assert!(!local.sync.pending);
        assert_eq!(local.sync.error, None);
        assert_eq!(core.sync().unwrap().pushed, 0);
        assert_eq!(
            fake.0.lock().unwrap().tables["press_campaigns"][&id]["name"],
            json!("Server-newer")
        );
    }

    #[test]
    fn accepting_a_press_server_delete_removes_the_conflicted_local_row() {
        let fake = Fake::default();
        let core = core(&fake);
        let id = conflicted_campaign(&core, &fake);
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("press_campaigns")
            .unwrap()
            .remove(&id);
        core.sync().unwrap();

        core.press().press_use_server_row("campaign", &id).unwrap();
        assert_eq!(core.press().press_campaigns().unwrap().len(), 0);
        assert_eq!(core.sync().unwrap().pushed, 0);
    }

    #[test]
    fn a_conflicted_press_delete_is_reapplied_as_a_delete() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Original".into(),
                ..PressCampaign::default()
            })
            .unwrap();
        core.sync().unwrap();
        let id = core.press().press_campaigns().unwrap()[0].id.clone();
        let org = core
            .press()
            .press_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("press_campaigns")
                .unwrap()
                .get_mut(&id)
                .unwrap();
            row["sync_revision"] = json!(99);
            s.next_sync_revision = 99;
        }
        core.press().press_delete_record("campaign", &id).unwrap();
        core.sync().unwrap();
        assert_eq!(
            core.press().press_campaigns().unwrap()[0]
                .sync
                .error
                .as_deref(),
            Some("sync_conflict")
        );
        assert_eq!(
            core.db()
                .press_record(Kind::Campaign, &org, &id)
                .unwrap()
                .unwrap()[CONFLICT_DELETE],
            json!(true)
        );

        core.press().press_keep_local_row("campaign", &id).unwrap();
        assert_eq!(core.press().press_campaigns().unwrap().len(), 0);
        assert_eq!(core.sync().unwrap().pushed, 1);
        assert!(
            !fake.0.lock().unwrap().tables["press_campaigns"].contains_key(&id),
            "the reapplied delete reaches the server"
        );
    }

    #[test]
    fn a_conflicted_list_delete_preserves_its_members_until_the_cascade() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        let contact = core
            .press()
            .press_save_contact(&PressContact {
                name: "Jo".into(),
                ..PressContact::default()
            })
            .unwrap();
        let list = core
            .press()
            .press_save_list(&crate::press_desk::PressList {
                name: "Business desks".into(),
                ..crate::press_desk::PressList::default()
            })
            .unwrap();
        let member = core.press().press_add_to_list(&list, &contact).unwrap();
        core.sync().unwrap();
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("press_lists")
                .unwrap()
                .get_mut(&list)
                .unwrap();
            row["note"] = json!("Server-newer");
            row["sync_revision"] = json!(99);
            s.next_sync_revision = 99;
        }

        core.press().press_delete_record("list", &list).unwrap();
        assert!(!core.press().press_export().unwrap().contains(&member));
        core.sync().unwrap();
        assert_eq!(
            core.press().press_lists().unwrap()[0].sync.error.as_deref(),
            Some("sync_conflict")
        );
        assert_eq!(core.press().press_list_members(&list).unwrap().len(), 1);
        assert!(core.press().press_export().unwrap().contains(&member));
        assert!(
            fake.0.lock().unwrap().tables["press_list_members"].contains_key(&member),
            "a conflicted list delete must not delete its members early"
        );

        core.press().press_keep_local_row("list", &list).unwrap();
        assert_eq!(core.sync().unwrap().pushed, 1);
        let s = fake.0.lock().unwrap();
        assert!(!s.tables["press_lists"].contains_key(&list));
        assert!(!s.tables["press_list_members"].contains_key(&member));
        drop(s);
        assert_eq!(core.press().press_list_members(&list).unwrap().len(), 0);
    }

    #[test]
    fn editing_a_conflicted_delete_makes_a_new_update_not_a_delete() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Original".into(),
                ..PressCampaign::default()
            })
            .unwrap();
        core.sync().unwrap();
        let mut campaign = core.press().press_campaigns().unwrap().remove(0);
        let id = campaign.id.clone();
        let org = core
            .press()
            .press_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        {
            let mut s = fake.0.lock().unwrap();
            let row = s
                .tables
                .get_mut("press_campaigns")
                .unwrap()
                .get_mut(&id)
                .unwrap();
            row["sync_revision"] = json!(99);
            s.next_sync_revision = 99;
        }
        core.press().press_delete_record("campaign", &id).unwrap();
        core.sync().unwrap();
        assert_eq!(
            core.db()
                .press_record(Kind::Campaign, &org, &id)
                .unwrap()
                .unwrap()[CONFLICT_DELETE],
            json!(true)
        );

        campaign.name = "Edited instead".into();
        core.press().press_save_campaign(&campaign).unwrap();
        let row = core
            .db()
            .press_record(Kind::Campaign, &org, &id)
            .unwrap()
            .unwrap();
        assert!(row.get(CONFLICT_DELETE).is_none());
        assert!(row.get(SERVER_BODY).is_none());
        assert!(row.get(DELETED).is_none());
    }

    #[test]
    fn a_legacy_operation_id_ignores_conflict_evidence_but_keeps_delete_intent() {
        let body = json!({"id": "r", "name": "Row", "sync_revision": 4});
        let base = PressCoreRef::press_fallback_operation_id("org", Kind::Campaign, "r", 1, &body);
        let mut shadowed = body.clone();
        shadowed[SERVER_BODY] = json!({"id": "r", "name": "Server"});
        shadowed[CONFLICT_DELETE] = json!(true);
        assert_eq!(
            PressCoreRef::press_fallback_operation_id("org", Kind::Campaign, "r", 1, &shadowed),
            base
        );
        shadowed[DELETED] = json!(true);
        assert_ne!(
            PressCoreRef::press_fallback_operation_id("org", Kind::Campaign, "r", 1, &shadowed),
            base
        );
    }

    #[test]
    fn press_conflict_metadata_never_leaves_in_a_sync_or_export() {
        let fake = Fake::default();
        let core = core(&fake);
        let id = conflicted_campaign(&core, &fake);
        let out = core.press().press_export().unwrap();
        assert!(!out.contains(SERVER_BODY));
        assert!(!out.contains(CONFLICT_DELETE));
        assert!(!out.contains(OP_ID));

        core.press().press_keep_local_row("campaign", &id).unwrap();
        core.sync().unwrap();
        assert_eq!(
            fake.0.lock().unwrap().tables["press_campaigns"][&id]["name"],
            json!("Device-stale")
        );
        let server = fake.0.lock().unwrap().tables["press_campaigns"][&id].to_string();
        assert!(!server.contains(SERVER_BODY));
        assert!(!server.contains(CONFLICT_DELETE));
        assert!(!server.contains(OP_ID));
    }

    #[test]
    fn the_desk_syncs_and_a_refusal_stays_on_its_row() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        let org = core
            .press()
            .press_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Launch".into(),
                ..PressCampaign::default()
            })
            .unwrap();
        fake.0.lock().unwrap().refuse = Some(("press_media_contacts".into(), "42501".into()));
        core.press()
            .press_save_contact(&PressContact {
                name: "Jo".into(),
                ..PressContact::default()
            })
            .unwrap();
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            let row = s.tables["press_campaigns"].values().next().unwrap();
            assert_eq!(row["org_id"], json!(org));
            assert_eq!(row["created_by"], json!(USER));
            assert!(!s.tables.contains_key("press_media_contacts"));
        }
        assert!(!core.press().press_campaigns().unwrap()[0].sync.pending);
        let jo = &core.press().press_contacts().unwrap()[0];
        assert_eq!(jo.sync.error.as_deref(), Some("42501"));
        // Another member's work arrives on the next sync.
        let other = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .get_mut("press_campaigns")
            .unwrap()
            .insert(
                other.clone(),
                json!({"id": other, "org_id": org, "name": "Grace's", "status": "draft", "channel": "mixed"}),
            );
        core.sync().unwrap();
        assert_eq!(core.press().press_campaigns().unwrap().len(), 2);
    }

    #[test]
    fn a_stale_agent_write_is_a_failed_proposal_not_a_run_failure() {
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let id = core
            .press()
            .press_save_campaign(&PressCampaign {
                name: "Winter".into(),
                status: "active".into(),
                ends_on: Some("2000-01-01".into()),
                ..PressCampaign::default()
            })
            .unwrap();
        core.agent_ask().unwrap();
        let proposal = core
            .agent_proposals()
            .unwrap()
            .into_iter()
            .find(|p| p.action == crate::press_desk::PRESS_CLOSE_CAMPAIGN)
            .unwrap();
        let mut campaign = core
            .press()
            .press_campaigns()
            .unwrap()
            .into_iter()
            .find(|c| c.id == id)
            .unwrap();
        campaign.ends_on = Some("2099-01-01".into());
        core.press().press_save_campaign(&campaign).unwrap();
        let failed = core.agent_approve(&proposal.id).unwrap();
        assert_eq!(
            (failed.state.as_str(), failed.error.as_deref()),
            ("failed", Some("changed"))
        );
        assert_eq!(
            core.press()
                .press_campaigns()
                .unwrap()
                .into_iter()
                .find(|c| c.id == id)
                .unwrap()
                .status,
            "active"
        );
    }

    #[test]
    fn a_desk_past_one_postgrest_page_syncs_whole() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        {
            let mut s = fake.0.lock().unwrap();
            let rows = s.tables.entry("press_mentions".into()).or_default();
            for n in 0..1001 {
                let id = format!("00000000-0000-4000-8000-{n:012}");
                rows.insert(
                    id.clone(),
                    json!({"id": id, "org_id": org, "title": format!("Mention {n}"), "sentiment": "neutral"}),
                );
            }
        }
        core.sync().unwrap();
        assert_eq!(core.press().press_mentions().unwrap().len(), 1001);
        let terminal = "id=gt.00000000-0000-4000-8000-000000001000";
        let s = fake.0.lock().unwrap();
        assert!(
            s.reads
                .iter()
                .any(|path| path.starts_with("/rest/v1/press_mentions?") && path.contains(terminal)),
            "the terminal empty-page read is required: {:?}",
            s.reads
                .iter()
                .filter(|path| path.starts_with("/rest/v1/press_mentions?"))
                .collect::<Vec<_>>()
        );
    }

    #[test]
    fn a_capped_press_invitation_page_still_lists_every_invitation() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        let target = format!("00000000-0000-4000-8000-{:012x}", 500);
        {
            let mut server = fake.0.lock().unwrap();
            let rows = server.tables.entry("press_invitations".into()).or_default();
            for index in 0..=500 {
                let id = format!("00000000-0000-4000-8000-{index:012x}");
                rows.insert(
                    id.clone(),
                    json!({
                        "id": id,
                        "org_id": org,
                        "email": format!("invitee-{index}@example.ca"),
                        "role": "member",
                        "created_at": format!("2026-12-19T00:{:02}:{:02}Z", index / 60, index % 60),
                        "claimed_at": null,
                    }),
                );
            }
        }

        let invitations = core.press().press_invitations().unwrap();

        assert_eq!(invitations.len(), 501);
        assert!(invitations.iter().any(|row| row.id == target));
        assert_eq!(
            invitations.last().map(|row| row.id.as_str()),
            Some(target.as_str())
        );
        let terminal = format!("id=gt.{target}");
        assert!(
            fake.0
                .lock()
                .unwrap()
                .reads
                .iter()
                .any(|path| path.starts_with("/rest/v1/press_invitations?")
                    && path.contains(&terminal)),
            "the terminal empty-page read is required"
        );
    }

    #[test]
    fn malformed_press_invitation_evidence_fails_closed() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("press_invitations".into())
            .or_default()
            .insert(
                "bad".into(),
                json!({"id": "not-a-uuid", "org_id": org, "email": "bad@example.ca", "role": "member",
                       "created_at": "2026-12-19T00:00:00Z", "claimed_at": null}),
            );

        let Err(CoreError::Server(failure)) = core.press().press_invitations() else {
            panic!("malformed press invitation evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[test]
    fn duplicated_press_invitation_evidence_fails_closed() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        let duplicated = "00000000-0000-4000-8000-0000000000d1";
        {
            let mut server = fake.0.lock().unwrap();
            let rows = server.tables.entry("press_invitations".into()).or_default();
            for key in ["a", "b"] {
                rows.insert(
                    key.into(),
                    json!({"id": duplicated, "org_id": org, "email": format!("{key}@example.ca"),
                           "role": "member", "created_at": "2026-12-19T00:00:00Z", "claimed_at": null}),
                );
            }
        }

        let Err(CoreError::Server(failure)) = core.press().press_invitations() else {
            panic!("duplicated press invitation evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[test]
    fn a_malformed_paging_key_fails_closed() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("press_mentions".into())
            .or_default()
            .insert(
                "malformed".into(),
                json!({"id": "not-a-uuid", "org_id": org, "title": "Malformed", "sentiment": "neutral"}),
            );

        let Err(CoreError::Server(error_code)) = core.sync() else {
            panic!("malformed paging key did not fail closed")
        };
        assert_eq!(error_code, "bad_response");
    }

    #[test]
    fn a_duplicated_paging_key_fails_closed() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        let duplicated = "00000000-0000-4000-8000-0000000000d1";
        let mut rows = fake.0.lock().unwrap();
        let mentions = rows.tables.entry("press_mentions".into()).or_default();
        for key in ["a", "b"] {
            mentions.insert(
                key.into(),
                json!({"id": duplicated, "org_id": org, "title": format!("Duplicate {key}"), "sentiment": "neutral"}),
            );
        }
        drop(rows);

        let Err(CoreError::Server(error_code)) = core.sync() else {
            panic!("duplicated paging key did not fail closed")
        };
        assert_eq!(error_code, "bad_pagination");
    }

    #[test]
    fn a_limited_pending_suggestion_review_still_lists_every_pending_suggestion() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        let oldest = "00000000-0000-4000-8000-000000000001";
        {
            let mut server = fake.0.lock().unwrap();
            let rows = server.tables.entry("press_suggestions".into()).or_default();
            for index in 0usize..=200 {
                let id = format!("00000000-0000-4000-8000-{:012x}", index + 1);
                let created = format!("2026-12-19T00:{:02}:{:02}Z", index / 60, index % 60);
                rows.insert(
                    format!("fixture-{index}"),
                    json!({"id": id, "org_id": org, "kind": "memory", "title_en": format!("Suggestion {index}"),
                           "title_fr": format!("Suggestion {index}"), "payload": {}, "source": "model",
                           "status": "pending", "created_at": created}),
                );
            }
        }

        core.sync().unwrap();
        let suggestions = core.press().press_suggestions().unwrap();

        assert_eq!(suggestions.len(), 201);
        assert!(suggestions.iter().any(|suggestion| suggestion.id == oldest));
        assert!(
            fake.0
                .lock()
                .unwrap()
                .reads
                .iter()
                .any(|path| path.starts_with("/rest/v1/press_suggestions?")
                    && path.contains(&format!("id.lt.%22{oldest}%22"))),
            "the terminal empty-page read after the oldest cursor is required"
        );
    }

    #[test]
    fn malformed_press_suggestion_paging_evidence_fails_closed() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("press_suggestions".into())
            .or_default()
            .insert(
                "bad".into(),
                json!({"id": "00000000-0000-4000-8000-0000000000aa", "org_id": org,
                       "kind": "memory", "title_en": "Bad", "title_fr": "Bad", "payload": {},
                       "source": "model", "status": "pending", "created_at": "not-a-time"}),
            );

        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("malformed suggestion paging evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
    }

    #[test]
    fn duplicated_press_suggestion_paging_evidence_fails_closed() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        let duplicated = "00000000-0000-4000-8000-0000000000d1";
        {
            let mut server = fake.0.lock().unwrap();
            let rows = server.tables.entry("press_suggestions".into()).or_default();
            for key in ["a", "b"] {
                rows.insert(
                    key.into(),
                    json!({"id": duplicated, "org_id": org, "kind": "memory",
                           "title_en": "Duplicate", "title_fr": "Duplicate", "payload": {},
                           "source": "model", "status": "pending",
                           "created_at": "2026-12-19T00:00:00Z"}),
                );
            }
        }

        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("duplicated suggestion paging evidence did not fail closed")
        };

        assert_eq!(failure, "bad_pagination");
    }

    #[test]
    fn a_malformed_press_membership_row_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        assert_eq!(core.press().press_memberships().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .malformed_rows
            .insert("press_memberships".into());

        let Err(CoreError::Server(failure)) = core.press().press_door() else {
            panic!("malformed Press membership row evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.press().press_memberships().unwrap().len(), 1);
    }

    #[test]
    fn a_malformed_press_membership_shape_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        assert_eq!(core.press().press_memberships().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .object_reads
            .insert("press_memberships".into());

        let Err(CoreError::Server(failure)) = core.press().press_door() else {
            panic!("malformed Press membership evidence did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.press().press_memberships().unwrap().len(), 1);
    }

    #[test]
    fn a_malformed_press_collection_shape_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("press_mentions".into())
            .or_default()
            .insert(
                "m".into(),
                json!({"id": "00000000-0000-4000-8000-000000000101", "org_id": org,
                       "url": "https://example.ca/story", "title": "Story", "outlet": "Example",
                       "published_at": "2026-12-19T00:00:00Z", "created_at": "2026-12-19T00:00:00Z"}),
            );
        core.sync().unwrap();
        assert_eq!(core.press().press_mentions().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .object_reads
            .insert("press_mentions".into());

        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("malformed collection shape did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.press().press_mentions().unwrap().len(), 1);
    }

    #[test]
    fn a_malformed_filtered_press_collection_shape_fails_closed_without_replacing_local_rows() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("press_desk_runs".into())
            .or_default()
            .insert(
                "run".into(),
                json!({"id": "00000000-0000-4000-8000-000000000102", "org_id": org,
                       "kind": "feeds", "status": "ok", "feeds_polled": 1, "items_added": 0,
                       "prompts_checked": 0, "created_at": "2026-12-19T00:00:00Z"}),
            );
        core.sync().unwrap();
        assert_eq!(core.press().press_desk_runs().unwrap().len(), 1);
        fake.0
            .lock()
            .unwrap()
            .object_reads
            .insert("press_desk_runs".into());

        let Err(CoreError::Server(failure)) = core.sync() else {
            panic!("malformed filtered collection shape did not fail closed")
        };

        assert_eq!(failure, "bad_response");
        assert_eq!(core.press().press_desk_runs().unwrap().len(), 1);
    }

    fn desk(fake: &Fake) -> (Core, String) {
        let core = core(fake);
        core.press().press_create_organization("Maple").unwrap();
        let org = core
            .press()
            .press_active_membership()
            .unwrap()
            .unwrap()
            .organization_id;
        (core, org)
    }

    #[test]
    fn a_list_holds_each_contact_once_and_leaves_with_its_members() {
        use crate::press_desk::PressList;
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let jo = core
            .press()
            .press_save_contact(&PressContact {
                name: "Jo".into(),
                ..PressContact::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.press().press_save_list(&PressList::default())),
            "blank_name"
        );
        let list = core
            .press()
            .press_save_list(&PressList {
                name: "Business desks".into(),
                ..PressList::default()
            })
            .unwrap();
        core.press().press_add_to_list(&list, &jo).unwrap();
        assert_eq!(
            refused(core.press().press_add_to_list(&list, &jo)),
            "duplicate"
        );
        assert_eq!(
            refused(
                core.press()
                    .press_add_to_list(&list, &Uuid::new_v4().to_string())
            ),
            "not_found"
        );
        core.sync().unwrap();
        {
            let s = fake.0.lock().unwrap();
            let member = s.tables["press_list_members"].values().next().unwrap();
            assert_eq!(member["contact_id"], json!(jo));
            // The join row has no author column.
            assert!(member.get("created_by").is_none());
        }
        assert_eq!(core.press().press_list_members(&list).unwrap().len(), 1);
        core.press().press_delete_record("list", &list).unwrap();
        assert_eq!(core.press().press_lists().unwrap(), vec![]);
        assert_eq!(core.press().press_list_members(&list).unwrap(), vec![]);
        core.sync().unwrap();
        let s = fake.0.lock().unwrap();
        assert!(s.tables["press_lists"].is_empty());
        assert!(s.tables["press_list_members"].is_empty());
    }

    #[test]
    fn a_keyword_moves_only_by_a_check_and_a_prompt_check_is_marked_manual() {
        use crate::press_desk::{PressGeoPrompt, PressKeyword};
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let kw = |k: &str| PressKeyword {
            keyword: k.into(),
            ..PressKeyword::default()
        };
        let id = core
            .press()
            .press_save_keyword(&kw("Maple bakery"))
            .unwrap();
        assert_eq!(
            refused(core.press().press_save_keyword(&kw(" maple BAKERY "))),
            "duplicate"
        );
        assert_eq!(
            refused(core.press().press_check_keyword(&id, Some(0))),
            "bad_position"
        );
        core.press().press_check_keyword(&id, Some(12)).unwrap();
        core.press().press_check_keyword(&id, Some(7)).unwrap();
        let k = &core.press().press_keywords().unwrap()[0];
        assert_eq!((k.position, k.previous_position), (Some(7), Some(12)));
        assert!(k.checked_at.is_some());

        let pid = core
            .press()
            .press_save_geo_prompt(&PressGeoPrompt {
                prompt: "Best bakery in Toronto?".into(),
                ..PressGeoPrompt::default()
            })
            .unwrap();
        assert_eq!(
            core.press().press_geo_prompts().unwrap()[0].engine,
            "chatgpt"
        );
        assert_eq!(
            refused(core.press().press_check_geo_prompt(&pid, "great", "")),
            "bad_result"
        );
        core.press()
            .press_check_geo_prompt(&pid, "cited", "Named with a link")
            .unwrap();
        let p = &core.press().press_geo_prompts().unwrap()[0];
        assert_eq!(
            (
                p.result.as_str(),
                p.checked_via.as_str(),
                p.note_source.as_str()
            ),
            ("cited", "manual", "manual")
        );
        assert_eq!(
            core.press()
                .press_desk_counts("2026-11-23")
                .unwrap()
                .prompts_cited,
            1
        );
    }

    #[test]
    fn a_feed_is_a_public_address_kept_once() {
        use crate::press_desk::{PressFeed, press_public_url};
        for bad in [
            "ftp://example.com/feed",
            "http://localhost/feed",
            "http://10.0.0.1/feed",
            "https://[::1]/feed",
            "http://intranet/feed",
            "http://printer.local/feed",
            "https://user@example.com/feed",
            "https://example.com:8443/feed",
            "http://2130706433/feed",
            "http://service.intranet/feed",
        ] {
            assert!(press_public_url(bad).is_err(), "{bad}");
        }
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let f = PressFeed {
            url: "https://news.example.com/rss".into(),
            label: "Example".into(),
            ..PressFeed::default()
        };
        core.press().press_save_feed(&f).unwrap();
        assert_eq!(refused(core.press().press_save_feed(&f)), "duplicate");
        assert_eq!(
            press_public_url("https://NEWS.example.com.:443/rss").unwrap(),
            "https://news.example.com/rss"
        );
        assert_eq!(
            refused(core.press().press_save_feed(&PressFeed {
                url: "https://NEWS.example.com.:443/rss".into(),
                ..PressFeed::default()
            })),
            "duplicate"
        );
    }

    #[test]
    fn an_asset_reaches_the_newsroom_by_its_own_act_and_stays_until_taken_out() {
        use crate::press_desk::PressAsset;
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let id = core
            .press()
            .press_save_asset(&PressAsset {
                kind: "boilerplate".into(),
                title: "About Maple".into(),
                body_en: "Maple bakes bread.".into(),
                ..PressAsset::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.press().press_set_asset_visible(&id, true)),
            "not_bilingual"
        );
        let both = PressAsset {
            id: id.clone(),
            kind: "boilerplate".into(),
            title: "About Maple".into(),
            body_en: "Maple bakes bread.".into(),
            body_fr: "Maple fait du pain.".into(),
            ..PressAsset::default()
        };
        core.press().press_save_asset(&both).unwrap();
        core.press().press_set_asset_visible(&id, true).unwrap();
        assert!(core.press().press_assets().unwrap()[0].newsroom_visible);
        assert_eq!(refused(core.press().press_save_asset(&both)), "published");
        assert_eq!(
            refused(core.press().press_delete_record("asset", &id)),
            "published"
        );
        core.press().press_set_asset_visible(&id, false).unwrap();
        core.press().press_delete_record("asset", &id).unwrap();

        let logo = core
            .press()
            .press_save_asset(&PressAsset {
                kind: "logo".into(),
                title: "Logo".into(),
                ..PressAsset::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.press().press_set_asset_visible(&logo, true)),
            "no_file"
        );
    }

    #[test]
    fn a_press_kit_file_is_checked_uploaded_and_linked() {
        use crate::press_desk::PressAsset;

        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let logo = core
            .press()
            .press_save_asset(&PressAsset {
                kind: "logo".into(),
                title: "Logo".into(),
                ..PressAsset::default()
            })
            .unwrap();
        let png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1];
        assert_eq!(
            refused(core.press().press_upload_asset_file(&logo, &png)),
            "pending_sync"
        );
        core.sync().unwrap();
        assert_eq!(
            refused(core.press().press_upload_asset_file(&logo, b"not an image")),
            "unsupported_file"
        );
        let key = core.press().press_upload_asset_file(&logo, &png).unwrap();
        let org = core.press().press_active().unwrap().organization_id;
        assert!(key.starts_with(&format!("{org}/{logo}/")));
        let stored = core
            .press()
            .press_assets()
            .unwrap()
            .into_iter()
            .find(|a| a.id == logo)
            .unwrap();
        assert_eq!(stored.storage_key.as_deref(), Some(key.as_str()));
        core.press().press_set_asset_visible(&logo, true).unwrap();
    }

    #[test]
    fn what_went_out_is_not_deleted() {
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let jo = core
            .press()
            .press_save_contact(&PressContact {
                name: "Jo".into(),
                email: "jo@star.ca".into(),
                ..PressContact::default()
            })
            .unwrap();
        let pitch = core
            .press()
            .press_save_pitch(&PressPitch {
                contact_id: Some(jo),
                subject_en: "News".into(),
                ..PressPitch::default()
            })
            .unwrap();
        core.press().press_mark_pitch_sent(&pitch, None).unwrap();
        assert_eq!(
            refused(core.press().press_delete_record("pitch", &pitch)),
            "sent_kept"
        );
        let release = core
            .press()
            .press_save_release(&PressRelease {
                title_en: "News".into(),
                title_fr: "Nouvelles".into(),
                body_en: "Text".into(),
                body_fr: "Texte".into(),
                ..PressRelease::default()
            })
            .unwrap();
        core.press().press_publish_release(&release).unwrap();
        assert_eq!(
            refused(core.press().press_delete_record("release", &release)),
            "published"
        );
        assert_eq!(
            refused(core.press().press_delete_record("suggestion", &release)),
            "not_found"
        );
    }

    #[test]
    fn a_refused_delete_brings_the_row_back_with_its_error() {
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let jo = core
            .press()
            .press_save_contact(&PressContact {
                name: "Jo".into(),
                ..PressContact::default()
            })
            .unwrap();
        core.sync().unwrap();
        fake.0.lock().unwrap().refuse = Some(("press_media_contacts".into(), "sent_kept".into()));
        core.press().press_delete_record("contact", &jo).unwrap();
        assert_eq!(core.press().press_contacts().unwrap().len(), 0);
        core.sync().unwrap();
        let contacts = core.press().press_contacts().unwrap();
        assert_eq!(contacts.len(), 1);
        assert_eq!(contacts[0].sync.error.as_deref(), Some("sent_kept"));
        assert!(!contacts[0].sync.pending);
    }

    #[test]
    fn the_review_queue_and_the_runs_arrive_with_the_sync() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        let sid = Uuid::new_v4().to_string();
        {
            let mut s = fake.0.lock().unwrap();
            s.tables.entry("press_suggestions".into()).or_default().insert(
                sid.clone(),
                json!({"id": sid, "org_id": org, "kind": "brief", "title_en": "Prep for Jo",
                       "title_fr": "Préparer Jo", "payload": {"kind": "interview_prep"},
                       "source": "model", "status": "pending", "created_at": "2026-11-23T10:00:00Z"}),
            );
            let rid = Uuid::new_v4().to_string();
            s.tables.entry("press_desk_runs".into()).or_default().insert(
                rid.clone(),
                json!({"id": rid, "org_id": org, "kind": "feeds", "status": "ok", "feeds_polled": 2,
                       "items_added": 3, "prompts_checked": 0, "created_at": "2026-11-23T09:00:00Z"}),
            );
        }
        core.sync().unwrap();
        let q = core.press().press_suggestions().unwrap();
        assert_eq!(q[0].title_fr, "Préparer Jo");
        assert_eq!(q[0].payload, r#"{"kind":"interview_prep"}"#);
        let runs = core.press().press_desk_runs().unwrap();
        assert_eq!((runs[0].feeds_polled, runs[0].items_added), (2, 3));
        // Nothing of either goes back up.
        core.sync().unwrap();
        assert_eq!(fake.0.lock().unwrap().tables["press_suggestions"].len(), 1);
    }

    #[test]
    fn the_report_counts_one_month_of_stored_rows() {
        use crate::press_desk::PressKeyword;
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let star = core
            .press()
            .press_save_outlet(&PressOutlet {
                name: "Toronto Star".into(),
                ..PressOutlet::default()
            })
            .unwrap();
        for (title, tone, at, outlet) in [
            ("A", "positive", "2026-11-03T12:00:00Z", Some(star.clone())),
            ("B", "negative", "2026-11-20T12:00:00Z", Some(star.clone())),
            ("C", "neutral", "2026-11-21T12:00:00Z", None),
            ("D", "positive", "2026-10-30T12:00:00Z", None),
        ] {
            core.press()
                .press_save_mention(&PressMention {
                    title: title.into(),
                    source: "Blog".into(),
                    sentiment: tone.into(),
                    published_at: Some(at.into()),
                    outlet_id: outlet,
                    ..PressMention::default()
                })
                .unwrap();
        }
        let kid = core
            .press()
            .press_save_keyword(&PressKeyword {
                keyword: "bakery".into(),
                ..PressKeyword::default()
            })
            .unwrap();
        core.press().press_check_keyword(&kid, Some(20)).unwrap();
        core.press().press_check_keyword(&kid, Some(9)).unwrap();
        let r = core.press().press_report("2026-11", "2026-11-23").unwrap();
        assert_eq!(
            (r.coverage, r.positive, r.neutral, r.negative),
            (3, 1, 1, 1)
        );
        assert_eq!(r.top_outlets[0].name, "Toronto Star");
        assert_eq!(r.top_outlets[0].count, 2);
        // Months with data and the current one, newest first: the keyword
        // checks are today's, so the list starts with whatever month the
        // test runs in (it failed on 2026-12-01 when it named November).
        assert!(r.months.windows(2).all(|w| w[0] > w[1]));
        let nov = r.months.iter().position(|m| m == "2026-11").unwrap();
        assert_eq!(r.months[nov + 1], "2026-10");
        let oct = core.press().press_report("2026-10", "2026-11-23").unwrap();
        assert_eq!(oct.coverage, 1);
        // The keyword was checked today, in whatever month the test runs.
        let now = core.press().press_keywords().unwrap()[0]
            .checked_at
            .clone()
            .unwrap();
        let r = core.press().press_report(&now[..7], &now[..10]).unwrap();
        assert_eq!((r.keywords_checked, r.keywords_up), (1, 1));
        assert_eq!(
            refused(core.press().press_report("November", "2026-11-23")),
            "bad_date"
        );
    }

    #[test]
    fn paige_answers_on_dutiva_and_her_action_can_be_undone() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        assert_eq!(core.press().press_paige_brain().unwrap(), "dutiva");
        let r = core
            .press()
            .press_paige_send(None, "Who should I pitch about the opening?", "en", &[])
            .unwrap();
        assert_eq!(r.kind, "reply");
        assert_eq!(r.sources, vec!["Toronto Star"]);
        assert_eq!(r.suggests, vec!["Draft the pitch"]);
        let thread = r.thread_id.unwrap();
        {
            let s = fake.0.lock().unwrap();
            let (name, body) = &s.calls[0];
            assert_eq!(name, "press-ai");
            assert_eq!(body["org_id"], json!(org));
            assert_eq!(body["stream"], json!(false));
        }
        // The conversation reads offline, its action with it.
        let threads = core.press().press_paige_threads().unwrap();
        assert_eq!(threads[0].title, "Who should I pitch about the opening?");
        assert!(!threads[0].local);
        let msgs = core.press().press_paige_messages(&thread).unwrap();
        assert_eq!(msgs[1].action.as_ref().unwrap().kind, "add_contact");
        let message_id = msgs[1].message_id.clone().unwrap();
        core.press().press_paige_undo(&thread, &message_id).unwrap();
        let msgs = core.press().press_paige_messages(&thread).unwrap();
        assert!(msgs[1].action.as_ref().unwrap().undone);
        // Kept here only: nothing of it is queued for a table.
        core.sync().unwrap();
        assert!(!fake.0.lock().unwrap().tables.contains_key(""));
    }

    #[test]
    fn a_crisis_turn_reaches_no_model_anywhere() {
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        for brain in ["dutiva", "device"] {
            core.press().set_press_paige_brain(brain).unwrap();
            let r = core
                .press()
                .press_paige_send(None, "I want to kill myself", "fr", &[])
                .unwrap();
            assert_eq!(r.kind, "crisis");
            assert!(r.reply.contains("9‑8‑8"));
            let t = core
                .press()
                .press_paige_local_turn(None, "I want to kill myself", "en", &[])
                .unwrap();
            assert_eq!(t.kind, "crisis");
            assert_eq!(t.lines, vec![]);
        }
        assert_eq!(fake.0.lock().unwrap().calls, vec![]);
        assert_eq!(core.press().press_paige_threads().unwrap(), vec![]);
    }

    #[test]
    fn a_device_turn_sees_only_the_conversation_and_stays_here() {
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        core.press()
            .press_save_contact(&PressContact {
                name: "Secret Source".into(),
                ..PressContact::default()
            })
            .unwrap();
        core.press().set_press_paige_brain("device").unwrap();
        assert!(matches!(
            core.press().press_paige_send(None, "Angle for the opening?", "en", &[]),
            Err(CoreError::Rejected(c)) if c == "use_device"
        ));
        let turn = core
            .press()
            .press_paige_local_turn(None, "Angle for the opening?", "en", &[])
            .unwrap();
        assert_eq!(turn.lines[0].role, "system");
        assert!(
            turn.lines
                .iter()
                .all(|l| !l.content.contains("Secret Source"))
        );
        let r = core
            .press()
            .press_paige_local_answer(
                None,
                "Angle for the opening?",
                "<think>hm</think>Lead with jobs.",
                &[],
            )
            .unwrap();
        assert_eq!(r.reply, "Lead with jobs.");
        let id = r.thread_id.unwrap();
        assert!(id.starts_with(crate::press_paige::PRESS_LOCAL_PREFIX));
        assert!(core.press().press_paige_threads().unwrap()[0].local);
        // A local conversation never goes to the server's turn.
        core.press().set_press_paige_brain("dutiva").unwrap();
        assert!(
            core.press()
                .press_paige_send(Some(&id), "And then?", "en", &[])
                .is_err()
        );
        core.press().forget_press_paige_thread(&id).unwrap();
        assert_eq!(core.press().press_paige_threads().unwrap(), vec![]);
        assert_eq!(fake.0.lock().unwrap().calls, vec![]);
        assert!(matches!(
            core.press().set_press_paige_brain("own"),
            Err(CoreError::Rejected(c)) if c == "no_own_model"
        ));
    }

    #[test]
    fn the_review_queue_resolves_online_and_the_sweep_runs_on_request() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        let sid = Uuid::new_v4().to_string();
        fake.0
            .lock()
            .unwrap()
            .tables
            .entry("press_suggestions".into())
            .or_default()
            .insert(
                sid.clone(),
                json!({"id": sid, "org_id": org, "kind": "brief", "title_en": "Prep",
                       "title_fr": "Préparer", "payload": {}, "source": "model", "status": "pending",
                       "created_at": "2026-11-23T10:00:00Z"}),
            );
        core.sync().unwrap();
        assert_eq!(core.press().press_suggestions().unwrap().len(), 1);
        core.press().press_resolve_suggestion(&sid, true).unwrap();
        assert_eq!(core.press().press_suggestions().unwrap(), vec![]);
        assert_eq!(
            refused(core.press().press_run_sweep("everything")),
            "bad_kind"
        );
        core.press().press_run_sweep("sync-feeds").unwrap();
        let s = fake.0.lock().unwrap();
        let accept = s
            .calls
            .iter()
            .find(|c| c.1["kind"] == json!("accept-suggestion"))
            .unwrap();
        assert_eq!(accept.1["suggestion_id"], json!(sid));
        let sweep = s.calls.iter().find(|c| c.0 == "press-desk").unwrap();
        assert_eq!(sweep.1["action"], json!("sync-feeds"));
        assert_eq!(sweep.1["org_id"], json!(org));
    }

    #[test]
    fn the_team_website_export_and_account_erasure_are_self_serve() {
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        assert_eq!(core.press().press_team().unwrap()[0].email, "ada@maple.ca");
        assert_eq!(
            refused(core.press().press_invite("not an email", "member")),
            "bad_email"
        );
        assert_eq!(
            refused(core.press().press_invite("grace@maple.ca", "owner")),
            "bad_role"
        );
        core.press()
            .press_invite(" Grace@Maple.CA ", "member")
            .unwrap();
        let waiting = core.press().press_invitations().unwrap();
        assert_eq!(waiting.len(), 1);
        assert_eq!(waiting[0].email, "grace@maple.ca");
        core.press()
            .press_withdraw_invitation(&waiting[0].id)
            .unwrap();
        assert_eq!(core.press().press_invitations().unwrap(), vec![]);

        assert_eq!(
            refused(core.press().press_set_organization_website("not a url")),
            "bad_url"
        );
        core.press()
            .press_set_organization_website("https://www.maple.ca/?utm_source=x#top")
            .unwrap();
        assert_eq!(
            core.press().press_organization_website().unwrap(),
            "https://www.maple.ca"
        );
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Opening".into(),
                ..PressCampaign::default()
            })
            .unwrap();
        let export: Value = serde_json::from_str(&core.press().press_export().unwrap()).unwrap();
        assert_eq!(export["format"], json!("dutiva-press-export@1"));
        assert_eq!(
            export["organization"]["website"],
            json!("https://www.maple.ca")
        );
        assert_eq!(export["records"]["campaign"].as_array().unwrap().len(), 1);
        assert!(export.get("key").is_none());

        fake.0.lock().unwrap().delete_account_refusal = Some("last_owner".into());
        assert!(matches!(
            core.press().press_delete_account(),
            Err(CoreError::InvalidPress(c)) if c == "last_owner"
        ));
        assert!(core.signed_in_email().unwrap().is_some());
        core.press().press_delete_account().unwrap();
        assert_eq!(core.signed_in_email().unwrap(), None);
    }

    #[test]
    fn an_incomplete_press_erasure_wipes_the_device_without_claiming_success() {
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        fake.0.lock().unwrap().delete_account_refusal = Some("delete_incomplete".into());
        assert!(matches!(
            core.press().press_delete_account(),
            Err(CoreError::Rejected(why)) if why == "delete_incomplete"
        ));
        assert_eq!(core.signed_in_email().unwrap(), None);
    }

    #[test]
    fn an_organization_closes_by_typed_name_and_can_be_kept_before_purge() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        let queued = core
            .press()
            .press_save_campaign(&PressCampaign {
                name: "Queued before closing".into(),
                ..PressCampaign::default()
            })
            .unwrap();
        assert_eq!(
            refused(core.press().press_close_organization("wrong")),
            "wrong_name"
        );
        let purge_after = core.press().press_close_organization(" maple ").unwrap();
        assert_eq!(purge_after, "2027-01-22T00:00:00Z");
        let m = core.press().press_active_membership().unwrap().unwrap();
        assert!(m.closing);
        assert_eq!(m.purge_after.as_deref(), Some(purge_after.as_str()));
        assert_eq!(
            core.press().press_campaigns().unwrap()[0].name,
            "Queued before closing",
            "a closing desk remains readable for export"
        );
        assert_eq!(
            refused(core.press().press_save_campaign(&PressCampaign {
                name: "Too late".into(),
                ..PressCampaign::default()
            })),
            "organization_closing"
        );
        core.sync().unwrap();
        assert!(
            !fake
                .0
                .lock()
                .unwrap()
                .tables
                .get("press_campaigns")
                .is_some_and(|rows| rows.contains_key(&queued)),
            "a write queued before closing is held locally, not admitted while closing"
        );
        assert!(
            core.press().press_campaigns().unwrap()[0].sync.pending,
            "the held write survives the closing sync for recovery"
        );
        core.press().press_cancel_organization_close(&org).unwrap();
        let m = core.press().press_active_membership().unwrap().unwrap();
        assert!(!m.closing);
        core.sync().unwrap();
        assert_eq!(
            fake.0.lock().unwrap().tables["press_campaigns"][&queued]["name"],
            json!("Queued before closing"),
            "cancellation lets the pre-closing queued write finish"
        );
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Kept".into(),
                ..PressCampaign::default()
            })
            .unwrap();
    }

    #[test]
    fn the_newsroom_has_an_address_per_organization_and_its_contact() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        assert_eq!(
            core.press()
                .press_newsroom_url("en", None)
                .unwrap()
                .as_deref(),
            Some("https://press.dutiva.ca/newsroom/maple")
        );
        let release = core
            .press()
            .press_save_release(&PressRelease {
                title_en: "Maple opens".into(),
                title_fr: "Maple ouvre".into(),
                body_en: "Text".into(),
                body_fr: "Texte".into(),
                ..PressRelease::default()
            })
            .unwrap();
        // Not in the newsroom: no public address.
        assert_eq!(
            core.press()
                .press_newsroom_url("fr", Some(&release))
                .unwrap(),
            None
        );
        core.press().press_publish_release(&release).unwrap();
        assert_eq!(
            core.press()
                .press_newsroom_url("fr", Some(&release))
                .unwrap()
                .as_deref(),
            Some("https://press.dutiva.ca/fr/salle-de-presse/maple/maple-opens")
        );
        assert_eq!(
            refused(core.press().press_newsroom_url("de", None)),
            "bad_language"
        );

        assert_eq!(core.press().press_newsroom_email().unwrap(), "");
        assert_eq!(
            refused(core.press().press_set_newsroom_email("not an email")),
            "bad_email"
        );
        assert_eq!(
            refused(
                core.press()
                    .press_set_newsroom_email("press@maple.ca?subject=x")
            ),
            "bad_email"
        );
        core.press()
            .press_set_newsroom_email(" press@maple.ca ")
            .unwrap();
        assert_eq!(
            core.press().press_newsroom_email().unwrap(),
            "press@maple.ca"
        );
        // Another member's change arrives with the door.
        fake.0
            .lock()
            .unwrap()
            .newsroom_email
            .insert(org, "media@maple.ca".into());
        core.press().press_door().unwrap();
        assert_eq!(
            core.press().press_newsroom_email().unwrap(),
            "media@maple.ca"
        );
    }

    #[test]
    fn paige_s_prefills_write_nothing_and_her_proposals_go_to_the_queue() {
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let meta = core
            .press()
            .press_fetch_meta("https://www.google.com/url?q=https://thestar.com/a&sa=D")
            .unwrap();
        assert_eq!(
            (meta.title.as_str(), meta.source.as_str()),
            ("Maple opens on Queen", "Toronto Star")
        );
        assert_eq!(
            fake.0.lock().unwrap().calls[0].1["url"],
            json!("https://thestar.com/a")
        );
        assert_eq!(
            refused(core.press().press_draft_content("tweet", "", "x", "")),
            "bad_kind"
        );
        let d = core
            .press()
            .press_draft_content("post", "social", "", "Rye launch")
            .unwrap();
        assert_eq!(d.title_fr, "Nouveau pain");
        let r = core
            .press()
            .press_write_release("Second bakery", "Opens Dec 1")
            .unwrap();
        assert_eq!(
            r.body_en,
            "TORONTO, Nov. 23\n\nMaple opens.\n\nAbout Maple."
        );
        assert_eq!(r.body_fr, "TORONTO, 23 nov.\n\nMaple ouvre.");
        assert_eq!(
            core.press()
                .press_suggest_tone("Maple wins", "Star", None)
                .unwrap(),
            "positive"
        );
        assert_eq!(
            core.press()
                .press_month_summary("2026-11", "2026-11-23", "en")
                .unwrap(),
            "A quiet month."
        );
        let jo = core
            .press()
            .press_save_contact(&PressContact {
                name: "Jo".into(),
                ..PressContact::default()
            })
            .unwrap();
        core.press()
            .press_propose_pitch(&jo, "The opening", "en")
            .unwrap();
        core.press()
            .press_propose_media_list("The opening", None, "Food desks", "fr")
            .unwrap();
        core.press()
            .press_propose_brief("interview_prep", "The opening", Some(&jo))
            .unwrap();
        core.press()
            .press_propose_brief("crisis", "Oven fire", None)
            .unwrap();
        assert_eq!(
            refused(core.press().press_propose_brief("memo", "x", None)),
            "bad_kind"
        );
        core.press().press_propose_prompts("en").unwrap();
        // Nothing of it was written to the desk.
        assert_eq!(core.press().press_content().unwrap(), vec![]);
        assert_eq!(core.press().press_releases().unwrap(), vec![]);
        let s = fake.0.lock().unwrap();
        let kinds: Vec<&str> = s
            .calls
            .iter()
            .filter_map(|c| c.1["kind"].as_str())
            .collect();
        assert_eq!(
            kinds,
            [
                "fetch-meta",
                "draft",
                "write-release",
                "tone",
                "summary",
                "pitch",
                "media-list",
                "prep-brief",
                "crisis-draft",
                "prompts"
            ]
        );
        // The summary carries the core's numbers, never asks for them.
        assert!(s.calls[4].1["stats"]["coverage"].is_number());
    }

    #[test]
    fn attachments_go_to_dutiva_and_only_text_to_a_model_here() {
        use crate::press_ops::PressAttachment;
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let png = PressAttachment {
            name: "logo.png".into(),
            bytes: b"\x89PNG".to_vec(),
        };
        let notes = PressAttachment {
            name: "facts.txt".into(),
            bytes: b"Opens Dec 1".to_vec(),
        };
        let r = core
            .press()
            .press_paige_send(None, "", "en", &[png.clone(), notes.clone()])
            .unwrap();
        let msgs = core
            .press()
            .press_paige_messages(&r.thread_id.unwrap())
            .unwrap();
        assert_eq!(msgs[0].content, "[logo.png]\n[facts.txt]");
        {
            let s = fake.0.lock().unwrap();
            let sent = &s
                .calls
                .iter()
                .find(|c| c.1["kind"] == json!("chat"))
                .unwrap()
                .1["attachments"];
            assert_eq!(sent[0]["kind"], json!("image"));
            assert_eq!(sent[1]["text"], json!("Opens Dec 1"));
        }
        core.press().set_press_paige_brain("device").unwrap();
        assert!(matches!(
            core.press().press_paige_local_turn(None, "Look", "en", &[png]),
            Err(CoreError::Rejected(c)) if c == "image_dutiva_only"
        ));
        let turn = core
            .press()
            .press_paige_local_turn(None, "Angle?", "en", &[notes])
            .unwrap();
        assert_eq!(
            turn.lines.last().unwrap().content,
            "Angle?\n\n[facts.txt]\nOpens Dec 1"
        );
        // A crisis message sends no file anywhere.
        core.press().set_press_paige_brain("dutiva").unwrap();
        let before = fake.0.lock().unwrap().calls.len();
        let r = core
            .press()
            .press_paige_send(
                None,
                "I want to kill myself",
                "en",
                &[PressAttachment {
                    name: "a.txt".into(),
                    bytes: b"x".to_vec(),
                }],
            )
            .unwrap();
        assert_eq!(r.kind, "crisis");
        assert_eq!(fake.0.lock().unwrap().calls.len(), before);
    }

    #[test]
    fn dutiva_conversations_come_back_with_the_sync_after_a_wipe() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        let named = "6f1c1f9e-3b55-4d8a-9a52-0c7d1f0d4a99";
        {
            let mut s = fake.0.lock().unwrap();
            s.tables
                .entry("press_chat_threads".into())
                .or_default()
                .insert(
                    named.into(),
                    json!({"id": named, "user_id": USER, "org_id": org, "title": "Launch",
                       "created_at": "2026-01-01T00:00:00Z"}),
                );
            let rows = s.tables.entry("press_chat_messages".into()).or_default();
            rows.insert(
                "u1".into(),
                json!({
                    "id": "u1", "user_id": USER, "org_id": org, "thread_id": null, "role": "user",
                    "content": "Where do we stand?", "created_at": "2026-01-01T00:00:00Z"
                }),
            );
            rows.insert("a1".into(), json!({
                "id": "a1", "user_id": USER, "org_id": org, "thread_id": null, "role": "assistant",
                "content": "Two campaigns are active.", "created_at": "2026-01-01T00:00:01Z"
            }));
            rows.insert(
                "u2".into(),
                json!({
                    "id": "u2", "user_id": USER, "org_id": org, "thread_id": named, "role": "user",
                    "content": "Launch angle?", "created_at": "2026-01-02T00:00:00Z"
                }),
            );
        }
        core.sync().unwrap();
        let threads = core.press().press_paige_threads().unwrap();
        assert_eq!(threads.len(), 2);
        assert_eq!(
            core.press()
                .press_paige_messages(crate::press_paige::PRESS_DEFAULT_THREAD)
                .unwrap()
                .len(),
            2
        );
        assert_eq!(
            core.press().press_paige_messages(named).unwrap()[0].content,
            "Launch angle?"
        );
        core.sign_out().unwrap();
        assert_eq!(core.press().press_paige_threads().unwrap(), vec![]);
        core.verify_code("ada@maple.ca", "1").unwrap();
        core.sync().unwrap();
        assert_eq!(core.press().press_paige_threads().unwrap().len(), 2);
        assert_eq!(
            core.press()
                .press_paige_messages(crate::press_paige::PRESS_DEFAULT_THREAD)
                .unwrap()[1]
                .content,
            "Two campaigns are active."
        );
        assert!(
            core.press()
                .press_export()
                .unwrap()
                .contains("Two campaigns are active.")
        );
    }

    #[test]
    fn a_long_dutiva_conversation_syncs_without_repeating_same_time_turns() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        {
            let mut s = fake.0.lock().unwrap();
            let rows = s.tables.entry("press_chat_messages".into()).or_default();
            for i in 0..=120 {
                let id = Uuid::new_v4().to_string();
                rows.insert(
                    id.clone(),
                    json!({
                        "id": id, "user_id": USER, "org_id": org,
                        "thread_id": null, "role": "user", "content": format!("Turn {i}"),
                        "created_at": "2026-01-01T00:00:00Z"
                    }),
                );
            }
        }
        core.sync().unwrap();
        let messages = core
            .press()
            .press_paige_messages(crate::press_paige::PRESS_DEFAULT_THREAD)
            .unwrap();
        assert_eq!(messages.len(), 121);
        let unique: std::collections::HashSet<_> =
            messages.iter().map(|m| m.content.as_str()).collect();
        assert_eq!(unique.len(), 121);
    }

    #[test]
    fn new_dutiva_conversations_are_separate_and_can_be_forgotten() {
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let first = core
            .press()
            .press_paige_send(None, "First angle?", "en", &[])
            .unwrap()
            .thread_id
            .unwrap();
        let second = core
            .press()
            .press_paige_send(None, "Second angle?", "en", &[])
            .unwrap()
            .thread_id
            .unwrap();
        assert_ne!(first, second);
        assert_ne!(first, crate::press_paige::PRESS_DEFAULT_THREAD);
        core.sync().unwrap();
        assert_eq!(core.press().press_paige_threads().unwrap().len(), 2);
        core.press().forget_press_paige_thread(&first).unwrap();
        assert_eq!(core.press().press_paige_threads().unwrap().len(), 1);
        assert!(
            fake.0
                .lock()
                .unwrap()
                .tables
                .get("press_chat_messages")
                .is_none_or(|rows| rows.values().all(|r| r["thread_id"] != json!(first)))
        );
        core.sync().unwrap();
        assert_eq!(core.press().press_paige_threads().unwrap().len(), 1);
        assert_eq!(core.press().press_paige_threads().unwrap()[0].id, second);
    }

    #[test]
    fn signing_out_wipes_the_desk() {
        let fake = Fake::default();
        let core = core(&fake);
        core.press().press_create_organization("Maple").unwrap();
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Launch".into(),
                ..PressCampaign::default()
            })
            .unwrap();
        core.sign_out().unwrap();
        core.verify_code("ada@maple.ca", "1").unwrap();
        assert_eq!(core.press().press_memberships().unwrap().len(), 0);
        assert_eq!(core.press().press_campaigns().unwrap().len(), 0);
    }

    #[test]
    #[cfg(feature = "agent")]
    fn paige_closes_a_campaign_past_its_end_and_reminds_of_a_follow_up() {
        use crate::press_desk::{PRESS_CLOSE_CAMPAIGN, PRESS_FOLLOW_UP};
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Spring launch".into(),
                status: "active".into(),
                starts_on: Some("2026-01-01".into()),
                ends_on: Some("2026-02-01".into()),
                ..PressCampaign::default()
            })
            .unwrap();
        let pitch = core
            .press()
            .press_save_pitch(&PressPitch {
                subject_en: "Our bakery reopens".into(),
                subject_fr: "Notre boulangerie rouvre".into(),
                follow_up_on: Some("2026-02-01".into()),
                ..PressPitch::default()
            })
            .unwrap();
        core.press().press_mark_pitch_sent(&pitch, None).unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 2);
        let ps = core.agent_proposals().unwrap();
        let close = ps
            .iter()
            .find(|p| p.action == PRESS_CLOSE_CAMPAIGN)
            .unwrap();
        assert_eq!(close.kind, "record");
        let follow = ps.iter().find(|p| p.action == PRESS_FOLLOW_UP).unwrap();
        assert_eq!(
            follow.args[..2],
            ["Our bakery reopens", "Notre boulangerie rouvre"]
        );
        assert_eq!(core.agent_approve(&close.id).unwrap().state, "done");
        assert_eq!(core.press().press_campaigns().unwrap()[0].status, "done");
        // A follow-up approved only opens the pitch: nothing is sent.
        assert_eq!(core.agent_approve(&follow.id).unwrap().state, "done");
        assert_eq!(core.press().press_pitches().unwrap()[0].status, "sent");
    }

    #[test]
    #[cfg(feature = "agent")]
    fn a_memory_paige_kept_can_be_undone() {
        use crate::press_desk::PRESS_SERVER_SUGGESTION;
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        let sid = Uuid::new_v4().to_string();
        fake.0.lock().unwrap().tables.entry("press_suggestions".into()).or_default().insert(
            sid.clone(),
            json!({"id": sid, "org_id": org, "kind": "memory", "title_en": "Remember the embargo",
                   "title_fr": "Retenir l’embargo", "payload": {}, "source": "model", "status": "pending",
                   "created_at": "2026-11-23T10:00:00Z"}),
        );
        core.sync().unwrap();
        core.agent_set_level("prepare").unwrap();
        core.agent_set_act("organize", true).unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        let p = core.agent_proposals().unwrap().remove(0);
        assert_eq!(
            (p.kind.as_str(), p.action.as_str()),
            ("record", PRESS_SERVER_SUGGESTION)
        );
        // Even with ordinary organizing allowed to act, a memory waits for
        // the member's explicit approval.
        assert_eq!(
            fake.0
                .lock()
                .unwrap()
                .tables
                .get("press_memories")
                .map_or(0, std::collections::BTreeMap::len),
            0
        );
        let done = core.agent_approve(&p.id).unwrap();
        assert!(done.undoable);
        assert_eq!(fake.0.lock().unwrap().tables["press_memories"].len(), 1);
        let back = core.agent_undo(&done.id).unwrap();
        assert_eq!(back.state, "undone");
        assert_eq!(
            fake.0
                .lock()
                .unwrap()
                .tables
                .get("press_memories")
                .map_or(0, std::collections::BTreeMap::len),
            0
        );
        let calls = fake.0.lock().unwrap().calls.clone();
        assert_eq!(calls.last().unwrap().1["kind"], json!("forget-memory"));
    }

    #[test]
    fn two_follow_ups_of_one_campaign_are_one_reminder() {
        use crate::press_desk::{PRESS_FOLLOW_UP, PRESS_FOLLOW_UPS};
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        let campaign = core
            .press()
            .press_save_campaign(&PressCampaign {
                name: "Spring launch".into(),
                status: "active".into(),
                ..PressCampaign::default()
            })
            .unwrap();
        for (en, c) in [
            ("Our bakery reopens", Some(campaign.clone())),
            ("A new oven", Some(campaign.clone())),
            ("Hiring bakers", None),
        ] {
            let pitch = core
                .press()
                .press_save_pitch(&PressPitch {
                    subject_en: en.into(),
                    campaign_id: c,
                    follow_up_on: Some("2026-02-01".into()),
                    ..PressPitch::default()
                })
                .unwrap();
            core.press().press_mark_pitch_sent(&pitch, None).unwrap();
        }
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 2);
        let ps = core.agent_proposals().unwrap();
        let group = ps.iter().find(|p| p.action == PRESS_FOLLOW_UPS).unwrap();
        assert_eq!(group.args, ["Spring launch", "2"]);
        assert_eq!(group.steps.len(), 2);
        assert!(group.steps.iter().all(|s| s.action == PRESS_FOLLOW_UP));
        let one = ps.iter().find(|p| p.action == PRESS_FOLLOW_UP).unwrap();
        assert_eq!(one.args[0], "Hiring bakers");
        assert_eq!(one.steps.len(), 0);
        assert_eq!(core.agent_approve(&group.id).unwrap().state, "done");
    }

    #[test]
    #[cfg(feature = "agent")]
    fn organization_proposal_cannot_be_applied_in_another_workspace() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Synthetic campaign".into(),
                status: "active".into(),
                ends_on: Some("2026-02-01".into()),
                ..PressCampaign::default()
            })
            .unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        let p = core.agent_proposals().unwrap().remove(0);
        let recorded: Option<String> = core
            .db()
            .conn
            .query_row(
                "SELECT organization_id FROM agent_proposals WHERE id = ?1",
                [&p.id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(recorded.as_deref(), Some(org.as_str()));
        // Simulate a proposal from a different workspace, then an unbound
        // pre-migration proposal. Neither may change this workspace.
        for scope in [Some("other-workspace"), None] {
            core.db()
                .conn
                .execute(
                    "UPDATE agent_proposals SET organization_id = ?2 WHERE id = ?1",
                    rusqlite::params![p.id, scope],
                )
                .unwrap();
            assert!(
                matches!(core.agent_approve(&p.id), Err(CoreError::Rejected(c)) if c == "org_scope")
            );
            assert!(
                matches!(core.agent_decline(&p.id), Err(CoreError::Rejected(c)) if c == "org_scope")
            );
            assert_eq!(core.press().press_campaigns().unwrap()[0].status, "active");
        }
        core.db()
            .conn
            .execute(
                "UPDATE agent_proposals SET organization_id = ?2 WHERE id = ?1",
                rusqlite::params![p.id, org],
            )
            .unwrap();
        assert_eq!(core.agent_approve(&p.id).unwrap().state, "done");
        assert_eq!(core.press().press_campaigns().unwrap()[0].status, "done");
    }

    #[test]
    #[cfg(feature = "agent")]
    fn revoked_membership_erases_cached_rows_queued_writes_and_proposals() {
        let fake = Fake::default();
        let (core, org) = desk(&fake);
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Spring launch".into(),
                status: "active".into(),
                starts_on: Some("2026-01-01".into()),
                ends_on: Some("2026-02-01".into()),
                ..PressCampaign::default()
            })
            .unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        assert_ne!(core.agent_proposals().unwrap().len(), 0);
        assert_eq!(
            core.db()
                .conn
                .execute(
                    "INSERT INTO agent_proposals
                       (id, kind, action, dedupe, state, created_at, expires_at, decided_at, organization_id)
                     SELECT 'revocation-log', kind, action, dedupe || '-log', 'done',
                            created_at, expires_at, created_at, organization_id
                     FROM agent_proposals WHERE organization_id = ?1 LIMIT 1",
                    [&org],
                )
                .unwrap(),
            1
        );
        assert_ne!(core.agent_log(10).unwrap().len(), 0);

        fake.0.lock().unwrap().orgs.clear();
        core.sync().unwrap();

        assert_eq!(core.press().press_memberships().unwrap().len(), 0);
        assert_eq!(core.press().press_campaigns().unwrap().len(), 0);
        let cached: i64 = core
            .db()
            .conn
            .query_row(
                "SELECT COUNT(*) FROM press_records WHERE organization_id = ?1",
                [&org],
                |row| row.get(0),
            )
            .unwrap();
        assert_eq!(cached, 0);
        assert_eq!(core.agent_proposals().unwrap().len(), 0);
        assert_eq!(core.agent_log(10).unwrap().len(), 0);
        assert!(
            fake.0
                .lock()
                .unwrap()
                .tables
                .get("press_campaigns")
                .is_none_or(std::collections::BTreeMap::is_empty),
            "a queued write must not reach the server after membership revocation"
        );
    }

    #[test]
    #[cfg(feature = "agent")]
    fn the_organizations_ceiling_lowers_paige() {
        use crate::agent::AgentCap;
        let cap = |kind: &str, level: &str| AgentCap {
            kind: kind.into(),
            level: level.into(),
        };
        let fake = Fake::default();
        let (core, _) = desk(&fake);
        core.press()
            .press_save_campaign(&PressCampaign {
                name: "Spring launch".into(),
                status: "active".into(),
                starts_on: Some("2026-01-01".into()),
                ends_on: Some("2026-02-01".into()),
                ..PressCampaign::default()
            })
            .unwrap();
        core.agent_set_level("prepare").unwrap();
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        let waiting = core.agent_proposals().unwrap().remove(0);

        assert!(
            core.press()
                .press_set_agent_ceiling(&[cap("spend", "off")])
                .is_err()
        );
        assert!(
            core.press()
                .press_set_agent_ceiling(&[cap("send", "always")])
                .is_err()
        );
        let set = core
            .press()
            .press_set_agent_ceiling(&[cap("record", "off"), cap("organize", "prepare")])
            .unwrap();
        assert_eq!(set, vec![cap("organize", "prepare"), cap("record", "off")]);
        assert_eq!(core.agent_settings().unwrap().org_caps, set);
        assert_eq!(core.agent_proposals().unwrap().len(), 0);
        assert!(matches!(
            core.agent_approve(&waiting.id),
            Err(CoreError::Rejected(c)) if c == "org_ceiling"
        ));
        assert_eq!(core.agent_run().unwrap().proposed, 0);
        assert_eq!(
            core.agent_effective("record").unwrap(),
            crate::agent::Level::Off
        );
        assert_eq!(
            fake.0.lock().unwrap().patches.last().unwrap().1,
            json!({"agent_ceiling": {"organize": "prepare", "record": "off"}})
        );
        core.press().press_set_agent_ceiling(&[]).unwrap();
        assert_eq!(
            core.agent_effective("record").unwrap(),
            crate::agent::Level::Prepare
        );
    }
}
