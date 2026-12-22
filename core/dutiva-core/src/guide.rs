//! The field guide (Wellness): the member's own notes on how they work, in
//! nine sections. The server's tables are `portal_guide_lines` and
//! `portal_guide_sections` (Wellness repo, `20261108000000_field_guide.sql`).
//!
//! The rules live here, not in the apps:
//! - each section takes only its kinds of line; the first is the default;
//! - a line is the member's words, trimmed, at most 4,000 characters;
//! - only "My day modes" (s4) lines carry a mode (steady unless picked);
//! - "On a hard day" (s6) is the member's alone: Mira never reads it and
//!   never writes a line there;
//! - removing a line archives it (the web never hard-deletes); changing its
//!   words re-affirms it, and a line not affirmed for [`STILL_TRUE_DAYS`]
//!   asks "Still true?";
//! - nothing here is ever completed, due or missed: there is no progress.
//!
//! Lines are queued by revision, as check-ins are, and sent as upserts by
//! id that write only the columns the app edits, so a link or a pair the
//! member set on the web stays. A refused compare-write keeps the member's
//! visible line pending; the post-refusal pull keeps the authoritative server
//! line in device-local shadow columns so use-server or keep-local resolution
//! does not invent or implicitly overwrite either version.

use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use serde_json::{Value, json};
use time::format_description::well_known::Rfc3339;
use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use crate::error::{CoreError, Result};
use crate::store::{SQLITE_NEW_UUID, Store};
use crate::wellness_work::WellnessCoreRef;

pub use dutiva_types::wellness::{GentleChecks, LinkCandidate, RecordLine};

/// The sections, in the order the guide shows them.
pub const SECTIONS: [&str; 9] = ["s1", "s2", "s3", "s4", "s5", "s6", "s7", "s8", "s9"];
pub use dutiva_types::wellness::{GuideLine, GuideVersion};

/// The hard-day card: never read by Mira, never written by her.
pub const HARD_DAY: &str = "s6";
/// The section whose lines carry a day mode.
pub const DAY_MODES: &str = "s4";
/// A line not affirmed for this long asks "Still true?".
pub const STILL_TRUE_DAYS: i64 = 120;
/// The longest line, in characters.
const MAX_BODY: usize = 4000;
/// Where Mira's lines go in a section: after the member's (the web's 1000).
const MIRA_SORT: i64 = 1000;

/// The kinds a section takes; the first is the default (`_shared/guide.ts`).
#[must_use]
pub fn section_kinds(section: &str) -> &'static [&'static str] {
    match section {
        "s1" => &["note", "reason"],
        "s2" => &["reason"],
        "s3" | "s5" => &["sign", "move"],
        "s4" => &["move", "note"],
        "s6" => &["move", "note", "letter"],
        "s7" | "s8" | "s9" => &["note"],
        _ => &[],
    }
}

/// FG3's big moves (`_shared/guide.ts`, `BIG_MOVE_RE`), whole words.
const BIG_MOVES: &[&str] = &[
    "an hour",
    "hours",
    "all day",
    "the whole day",
    "the whole house",
    "gym",
    "workout",
    "deep clean",
    "clean the house",
    "clean the apartment",
    "une heure",
    "des heures",
    "toute la journée",
    "salle de sport",
    "grand ménage",
];

/// FG3: a move that names a big effort: one of [`BIG_MOVES`], "run 5…",
/// or two digits or more of minutes, kilometres or miles.
#[must_use]
pub fn needs_full_day(body: &str, kind: &str) -> bool {
    if kind != "move" {
        return false;
    }
    if BIG_MOVES.iter().any(|m| find_word(body, m, 0).is_some()) {
        return true;
    }
    let lower = body.to_lowercase();
    let words: Vec<&str> = lower.split_whitespace().collect();
    words.windows(2).any(|w| {
        let n = w[0].trim_matches(|c: char| !c.is_ascii_digit());
        let digits = n.len() >= 2 && n.chars().all(|c| c.is_ascii_digit()) && w[0].starts_with(n);
        let unit = w[1].trim_matches(|c: char| !c.is_alphanumeric());
        (digits && ["min", "mins", "minute", "minutes", "km", "miles"].contains(&unit))
            || (w[0] == "run" && w[1].starts_with(|c: char| c.is_ascii_digit()))
    }) || words.iter().any(|w| {
        // "30min", "10km"
        let d: String = w.chars().take_while(char::is_ascii_digit).collect();
        d.len() >= 2 && ["min", "mins", "km"].contains(&&w[d.len()..])
    })
}

/// Grading words and their kinder wording, in order (`_shared/guide.ts`).
const GRADING: &[(&str, &str)] = &[
    ("I should", "I’d like to"),
    ("should", "could"),
    ("I failed to", "I didn’t manage to"),
    ("failed", "didn’t manage"),
    ("lazy", "low on energy"),
    ("bad at", "still learning"),
    ("je devrais", "j’aimerais"),
    ("j’ai échoué à", "je n’ai pas réussi à"),
    ("j'ai échoué à", "je n’ai pas réussi à"),
    ("j’ai échoué", "je n’ai pas réussi"),
    ("j'ai échoué", "je n’ai pas réussi"),
    ("paresseux", "à court d’énergie"),
    ("paresseuse", "à court d’énergie"),
    ("nulle en", "en train d’apprendre"),
    ("nul en", "en train d’apprendre"),
];

/// Words that name a diagnosis or a medicine; a trailing `*` takes any
/// ending (`_shared/guide.ts`, `LABEL_RE`).
const LABELS: &[&str] = &[
    "diagnos*",
    "depression",
    "depressive",
    "anxiety disorder",
    "gad",
    "panic disorder",
    "adhd",
    "add",
    "bipolar",
    "ptsd",
    "ocd",
    "schizophreni*",
    "autis*",
    "borderline",
    "bpd",
    "eating disorder",
    "anorexi*",
    "bulimi*",
    "insomnia disorder",
    "medication",
    "meds",
    "prescri*",
    "sertraline",
    "zoloft",
    "prozac",
    "fluoxetine",
    "lexapro",
    "escitalopram",
    "citalopram",
    "wellbutrin",
    "bupropion",
    "effexor",
    "venlafaxine",
    "lithium",
    "adderall",
    "ritalin",
    "vyvanse",
    "xanax",
    "ativan",
    "lorazepam",
    "clonazepam",
    "seroquel",
    "quetiapine",
    "abilify",
    "trazodone",
    "dépression",
    "dépressi*",
    "trouble anxieux",
    "tdah",
    "bipolaire",
    "tspt",
    "toc",
    "schizophrén*",
    "diagnostiqu*",
    "médicament*",
    "ordonnance",
];

fn word_char(c: char) -> bool {
    c.is_alphanumeric() || c == '_'
}

/// Where `needle` occurs in `hay` as whole words, ignoring case.
fn find_word(hay: &str, needle: &str, from: usize) -> Option<(usize, usize)> {
    let lower = hay.to_lowercase();
    let n = needle.to_lowercase();
    // Lower-casing these scripts keeps byte offsets for the letters used.
    if lower.len() != hay.len() {
        return None;
    }
    let mut start = from;
    while let Some(i) = lower[start..].find(&n) {
        let at = start + i;
        let end = at + n.len();
        let before = lower[..at]
            .chars()
            .next_back()
            .is_none_or(|c| !word_char(c));
        let after = lower[end..].chars().next().is_none_or(|c| !word_char(c));
        if before && after {
            return Some((at, end));
        }
        start = at + lower[at..].chars().next().map_or(1, char::len_utf8);
    }
    None
}

/// FG4: the line with each grading word replaced, or none when it has none.
#[must_use]
pub fn kinder_rewrite(body: &str) -> Option<String> {
    let mut out = body.to_owned();
    for (grading, kinder) in GRADING {
        let mut from = 0;
        while let Some((a, b)) = find_word(&out, grading, from) {
            out.replace_range(a..b, kinder);
            from = a + kinder.len();
        }
    }
    (out != body).then_some(out)
}

/// FG7: the line names a diagnosis or a medicine.
#[must_use]
pub fn names_label(body: &str) -> bool {
    let lower = body.to_lowercase();
    let words: Vec<&str> = lower
        .split(|c: char| !word_char(c))
        .filter(|w| !w.is_empty())
        .collect();
    LABELS.iter().any(|label| {
        if let Some(stem) = label.strip_suffix('*') {
            words.iter().any(|w| w.starts_with(stem))
        } else if label.contains(' ') {
            find_word(&lower, label, 0).is_some()
        } else {
            words.contains(label)
        }
    })
}

/// The gentle checks for a line of `kind` being written.
#[must_use]
pub fn gentle_checks(body: &str, kind: &str) -> GentleChecks {
    if body.trim().chars().count() < 3 {
        return GentleChecks::default();
    }
    GentleChecks {
        too_long: kind != "note" && kind != "letter" && body.split_whitespace().count() > 20,
        kinder: kinder_rewrite(body),
        names_label: names_label(body),
        needs_full_day: needs_full_day(body, kind),
    }
}

fn valid_mode(m: &str) -> bool {
    ["full", "steady", "low"].contains(&m)
}

fn now() -> OffsetDateTime {
    OffsetDateTime::now_utc()
}

fn stamp(t: OffsetDateTime) -> String {
    t.format(&Rfc3339).unwrap_or_default()
}

fn check_body(body: &str) -> Result<String> {
    let b = body.trim();
    if b.is_empty() || b.chars().count() > MAX_BODY {
        return Err(CoreError::InvalidGuide);
    }
    Ok(b.to_owned())
}

/// Sections whose lines can go into the provider notes, in their order.
pub const PROVIDER_SECTIONS: [&str; 3] = ["s9", "s5", "s8"];

/// What the provider notes are made of, for the last `days` days: the
/// member's own words and counts, never an interpretation.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ProviderNote {
    /// The window, in days, counting today.
    pub days: u32,
    /// Check-ins in the window.
    pub checkins: u32,
    /// Mood and energy averages in tenths (34 = 3.4), if any.
    pub mood_avg_tenths: Option<u32>,
    /// Energy average in tenths.
    pub energy_avg_tenths: Option<u32>,
    /// The guide lines ticked for the notes, verbatim, s9 then s5 then s8.
    pub guide_lines: Vec<String>,
    /// Check-in notes in the window, oldest first: (day, note).
    pub notes: Vec<(String, String)>,
    /// Each live habit with the days it was kept in the window.
    pub habits: Vec<(String, u32)>,
    /// Everything on Your record, by kind (condition, medication,
    /// provider, treatment, event), newest first within a kind; whatever
    /// Mira may read (the notes are the member's own document).
    pub record: Vec<RecordLine>,
}

/// The record's kinds, in the order the notes list them.
const RECORD_ORDER: [&str; 5] = ["condition", "medication", "provider", "treatment", "event"];

/// A check-in as the provider notes read it: day, mood, energy, note.
type NoteRow = (String, Option<u8>, Option<u8>, Option<String>);

/// What a line can link to.
pub const LINK_TYPES: [&str; 6] = ["habit", "practice", "exercise", "path", "read", "record"];

/// The section where a move can answer a sign.
pub const PAIRS: &str = "s5";

fn fold(s: &str) -> String {
    s.to_lowercase()
        .chars()
        .map(|c| match c {
            'à' | 'â' | 'ä' => 'a',
            'é' | 'è' | 'ê' | 'ë' => 'e',
            'î' | 'ï' => 'i',
            'ô' | 'ö' => 'o',
            'ù' | 'û' | 'ü' => 'u',
            'ç' => 'c',
            c => c,
        })
        .collect()
}

/// FG5 (`_shared/guide.ts`, `suggestLink`): a habit whose name the line
/// names (three letters or more), else an exercise whose title it names
/// (four or more), else a pause it names, else none. `habits` are (id,
/// name); `exercises` are (slug, title) in the member's language.
#[must_use]
pub fn suggest_link(
    body: &str,
    habits: &[(String, String)],
    exercises: &[(String, String)],
) -> Option<LinkCandidate> {
    let b = fold(body);
    for (id, name) in habits {
        let n = name.trim();
        if n.chars().count() >= 3 && b.contains(&fold(n)) {
            return Some(LinkCandidate {
                link_type: "habit".into(),
                link_ref: id.clone(),
                label: name.clone(),
            });
        }
    }
    for (slug, title) in exercises {
        let t = title.trim();
        if t.chars().count() >= 4 && b.contains(&fold(t)) {
            return Some(LinkCandidate {
                link_type: "exercise".into(),
                link_ref: slug.clone(),
                label: t.to_owned(),
            });
        }
    }
    let words: Vec<&str> = b
        .split(|c: char| !(c.is_alphanumeric() || c == '-'))
        .collect();
    let starts = |stems: &[&str]| words.iter().any(|w| stems.iter().any(|s| w.starts_with(s)));
    let practice = if starts(&["breath", "respir"]) {
        Some("breathe")
    } else if starts(&["ground", "ancr", "5-4-3-2-1"]) {
        Some("ground")
    } else if starts(&["soften", "unclench", "relach", "detend"]) {
        Some("soften")
    } else {
        None
    }?;
    Some(LinkCandidate {
        link_type: "practice".into(),
        link_ref: practice.into(),
        label: practice.into(),
    })
}

/// A link is both a kind and a reference, or neither.
fn valid_link(link_type: Option<&str>, link_ref: Option<&str>) -> bool {
    match (link_type, link_ref) {
        (None, None) => true,
        (Some(t), Some(r)) => {
            LINK_TYPES.contains(&t) && !r.trim().is_empty() && r.chars().count() <= 200
        }
        _ => false,
    }
}

/// The guide: every live line, in order, and the sections Mira may read.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct GuideView {
    /// By section (`s1` first), then the member's order.
    pub lines: Vec<GuideLine>,
    /// Sections the member lets Mira read (never `s6`).
    pub shared: Vec<String>,
}

/// What the server receives for one line.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GuideLinePush {
    /// The device's id.
    pub id: String,
    /// `s1`..`s9`.
    pub section: String,
    /// The line's kind.
    pub kind: String,
    /// The words.
    pub body: String,
    /// Its day mode (s4).
    pub mode: Option<String>,
    /// Its place in the section.
    pub sort_order: i64,
    /// `member` or `mira_proposed`.
    pub source: String,
    /// RFC 3339.
    pub affirmed_at: String,
    /// RFC 3339.
    pub created_at: String,
    /// RFC 3339.
    pub updated_at: String,
    /// Set when the member removed it.
    pub archived_at: Option<String>,
    /// Its link's kind, if any.
    pub link_type: Option<String>,
    /// Its link's reference, if any.
    pub link_ref: Option<String>,
    /// The sign it answers, if any.
    pub pair_id: Option<String>,
    /// In the provider notes.
    pub provider_include: bool,
    /// Durable idempotence identity for this exact revision.
    pub operation_id: String,
    /// The authoritative server revision this write is based on. `None`
    /// means no server base is known: either a genuinely new row or a row
    /// written before this metadata existed.
    pub base_revision: Option<i64>,
}

/// One row of the server's `portal_guide_lines`, as read.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerGuideLine {
    /// The row's id.
    pub id: String,
    /// `s1`..`s9`.
    pub section: String,
    /// The line's kind.
    pub kind: String,
    /// The words.
    pub body: String,
    /// Its day mode.
    pub mode: Option<String>,
    /// Its place.
    pub sort_order: i64,
    /// `member` or `mira_proposed`.
    pub source: String,
    /// RFC 3339.
    pub affirmed_at: String,
    /// RFC 3339.
    pub created_at: String,
    /// RFC 3339.
    pub updated_at: String,
    /// RFC 3339 while archived; live rows have none.
    #[serde(default)]
    pub archived_at: Option<String>,
    /// Its link's kind, if any.
    #[serde(default)]
    pub link_type: Option<String>,
    /// Its link's reference, if any.
    #[serde(default)]
    pub link_ref: Option<String>,
    /// The sign it answers, if any.
    #[serde(default)]
    pub pair_id: Option<String>,
    /// In the provider notes.
    #[serde(default)]
    pub provider_include: bool,
    /// The server-issued admission revision.
    pub sync_revision: i64,
}

/// One row of the server's `portal_guide_sections`, as read.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerGuideSection {
    /// `s1`..`s9`.
    pub section: String,
    /// Set while Mira may read it.
    pub mira_shared_at: Option<String>,
    /// The server-issued admission revision.
    pub sync_revision: i64,
}

/// A section's switch, as queued.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GuideSectionPush {
    /// `s1`..`s9` (never shared for `s6`).
    pub section: String,
    /// Set while Mira may read it.
    pub mira_shared_at: Option<String>,
    /// Durable idempotence identity for this exact revision.
    pub operation_id: String,
    /// The authoritative server revision this write is based on. `None`
    /// means no server base is known: either a genuinely new row or a row
    /// written before this metadata existed.
    pub base_revision: Option<i64>,
}

// A refused compare-write keeps the member's local line as the visible copy.
// Keep the authoritative row beside it, device-local only, so explicit
// resolution does not require another network mutation. Archived server rows
// are resolution evidence too: ordinary pulls drop them from the live guide.
fn capture_server_copies(tx: &rusqlite::Transaction<'_>, lines: &[ServerGuideLine]) -> Result<()> {
    let conflicted: Vec<String> = tx
        .prepare(
            "SELECT id FROM guide_lines
             WHERE error IN ('sync_conflict', 'key_conflict')",
        )?
        .query_map([], |r| r.get(0))?
        .collect::<std::result::Result<_, _>>()?;
    for id in conflicted {
        let server = lines.iter().find(|row| row.id == id);
        if let Some(server) = server {
            tx.execute(
                "UPDATE guide_lines SET server_copy_read = 1,
                   server_copy_section = ?2, server_copy_kind = ?3,
                   server_copy_body = ?4, server_copy_mode = ?5,
                   server_copy_sort_order = ?6, server_copy_source = ?7,
                   server_copy_affirmed_at = ?8, server_copy_created_at = ?9,
                   server_copy_updated_at = ?10, server_copy_archived_at = ?11,
                   server_copy_link_type = ?12, server_copy_link_ref = ?13,
                   server_copy_pair_id = ?14, server_copy_provider_include = ?15,
                   server_copy_revision = ?16
                 WHERE id = ?1",
                params![
                    id,
                    server.section,
                    server.kind,
                    server.body,
                    server.mode,
                    server.sort_order,
                    server.source,
                    server.affirmed_at,
                    server.created_at,
                    server.updated_at,
                    server.archived_at,
                    server.link_type,
                    server.link_ref,
                    server.pair_id,
                    server.provider_include,
                    server.sync_revision
                ],
            )?;
        } else {
            tx.execute(
                "UPDATE guide_lines SET server_copy_read = 1,
                   server_copy_section = NULL, server_copy_kind = NULL,
                   server_copy_body = NULL, server_copy_mode = NULL,
                   server_copy_sort_order = NULL, server_copy_source = NULL,
                   server_copy_affirmed_at = NULL, server_copy_created_at = NULL,
                   server_copy_updated_at = NULL, server_copy_archived_at = NULL,
                   server_copy_link_type = NULL, server_copy_link_ref = NULL,
                   server_copy_pair_id = NULL, server_copy_provider_include = NULL,
                   server_copy_revision = NULL
                 WHERE id = ?1",
                [id],
            )?;
        }
    }
    Ok(())
}

const CLEAR_GUIDE_SERVER_COPY: &str = "server_copy_read = 0, server_copy_section = NULL,
  server_copy_kind = NULL, server_copy_body = NULL, server_copy_mode = NULL,
  server_copy_sort_order = NULL, server_copy_source = NULL,
  server_copy_affirmed_at = NULL, server_copy_created_at = NULL,
  server_copy_updated_at = NULL, server_copy_archived_at = NULL,
  server_copy_link_type = NULL, server_copy_link_ref = NULL,
  server_copy_pair_id = NULL, server_copy_provider_include = NULL,
  server_copy_revision = NULL";

struct GuideCopyState {
    error: Option<String>,
    copy_read: i64,
    section: Option<String>,
    kind: Option<String>,
    body: Option<String>,
    mode: Option<String>,
    sort_order: Option<i64>,
    source: Option<String>,
    affirmed_at: Option<String>,
    created_at: Option<String>,
    updated_at: Option<String>,
    archived_at: Option<String>,
    link_type: Option<String>,
    link_ref: Option<String>,
    pair_id: Option<String>,
    provider_include: Option<bool>,
    server_revision: Option<i64>,
    local_revision: i64,
    local_archived_at: Option<String>,
}

fn guide_copy_state(tx: &rusqlite::Transaction<'_>, id: &str) -> Result<Option<GuideCopyState>> {
    tx.query_row(
        "SELECT error, server_copy_read, server_copy_section, server_copy_kind,
                server_copy_body, server_copy_mode, server_copy_sort_order,
                server_copy_source, server_copy_affirmed_at, server_copy_created_at,
                server_copy_updated_at, server_copy_archived_at, server_copy_link_type,
                server_copy_link_ref, server_copy_pair_id, server_copy_provider_include,
                server_copy_revision, revision, archived_at
         FROM guide_lines WHERE id = ?1",
        [id],
        |r| {
            Ok(GuideCopyState {
                error: r.get(0)?,
                copy_read: r.get(1)?,
                section: r.get(2)?,
                kind: r.get(3)?,
                body: r.get(4)?,
                mode: r.get(5)?,
                sort_order: r.get(6)?,
                source: r.get(7)?,
                affirmed_at: r.get(8)?,
                created_at: r.get(9)?,
                updated_at: r.get(10)?,
                archived_at: r.get(11)?,
                link_type: r.get(12)?,
                link_ref: r.get(13)?,
                pair_id: r.get(14)?,
                provider_include: r.get(15)?,
                server_revision: r.get(16)?,
                local_revision: r.get(17)?,
                local_archived_at: r.get(18)?,
            })
        },
    )
    .optional()
    .map_err(Into::into)
}

/// A queued change and the revision being sent.
struct Queued<T> {
    revision: i64,
    item: T,
}

/// Held on the device: a change the server does not have, or refused.
const HELD: &str = "(revision > sent OR error IS NOT NULL)";

impl Store {
    fn guide(&self, at: OffsetDateTime) -> Result<GuideView> {
        let due = stamp(at - Duration::days(STILL_TRUE_DAYS));
        let order: String = SECTIONS
            .iter()
            .enumerate()
            .map(|(i, s)| format!("WHEN '{s}' THEN {i}"))
            .collect::<Vec<_>>()
            .join(" ");
        let mut stmt = self.conn.prepare(&format!(
            "SELECT id, section, kind, body, mode, source, affirmed_at < ?1,
                    revision > sent OR error IS NOT NULL, link_type, link_ref, pair_id,
                    provider_include, error
             FROM guide_lines WHERE archived_at IS NULL
             ORDER BY CASE section {order} END, sort_order, created_at, id"
        ))?;
        let lines = stmt
            .query_map([&due], |r| {
                Ok(GuideLine {
                    id: r.get(0)?,
                    section: r.get(1)?,
                    kind: r.get(2)?,
                    body: r.get(3)?,
                    mode: r.get(4)?,
                    source: r.get(5)?,
                    still_true_due: r.get(6)?,
                    pending_sync: r.get(7)?,
                    link_type: r.get(8)?,
                    link_ref: r.get(9)?,
                    pair_id: r.get(10)?,
                    provider_include: r.get(11)?,
                    sync_error: r.get(12)?,
                })
            })?
            .collect::<std::result::Result<Vec<GuideLine>, _>>()?;
        // A pair holds only while its sign is there.
        let signs: Vec<String> = lines
            .iter()
            .filter(|l| l.section == PAIRS && l.kind == "sign")
            .map(|l| l.id.clone())
            .collect();
        let lines = lines
            .into_iter()
            .map(|mut l| {
                if l.pair_id.as_ref().is_some_and(|p| !signs.contains(p)) {
                    l.pair_id = None;
                }
                l
            })
            .collect();
        let shared = self
            .conn
            .prepare(
                "SELECT section FROM guide_sections
                 WHERE mira_shared_at IS NOT NULL ORDER BY section",
            )?
            .query_map([], |r| r.get(0))?
            .collect::<std::result::Result<_, _>>()?;
        Ok(GuideView { lines, shared })
    }

    fn live_line(&self, id: &str) -> Result<(String, String, String)> {
        self.conn
            .query_row(
                "SELECT section, kind, body FROM guide_lines WHERE id = ?1 AND archived_at IS NULL",
                [id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?
            .ok_or(CoreError::InvalidGuide)
    }

    fn add_line(
        &self,
        section: &str,
        kind: &str,
        body: &str,
        mode: Option<&str>,
        source: &str,
    ) -> Result<String> {
        let sort: i64 = if source == "mira_proposed" {
            MIRA_SORT
        } else {
            self.conn.query_row(
                "SELECT count(*) FROM guide_lines WHERE section = ?1 AND archived_at IS NULL",
                [section],
                |r| r.get(0),
            )?
        };
        let id = Uuid::new_v4().to_string();
        let operation_id = Uuid::new_v4().to_string();
        let at = stamp(now());
        self.conn.execute(
            "INSERT INTO guide_lines (id, section, kind, body, mode, sort_order, source,
               affirmed_at, created_at, updated_at, revision, sync_op_id)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?8, ?8, 1, ?9)",
            params![
                id,
                section,
                kind,
                body,
                mode,
                sort,
                source,
                at,
                operation_id
            ],
        )?;
        Ok(id)
    }

    /// Changes a live line; `affirm` restarts its "Still true?" clock.
    fn change_line(&self, id: &str, set: &str, values: &[&dyn rusqlite::ToSql]) -> Result<()> {
        let at = stamp(now());
        let operation_id = Uuid::new_v4().to_string();
        let mut all: Vec<&dyn rusqlite::ToSql> = vec![&id, &at, &operation_id];
        all.extend_from_slice(values);
        let n = self.conn.execute(
            &format!(
                "UPDATE guide_lines SET {set}, updated_at = ?2, revision = revision + 1,
                   error = CASE WHEN error IN ('sync_conflict', 'key_conflict') THEN error ELSE NULL END,
                   sync_op_id = CASE WHEN error IN ('sync_conflict', 'key_conflict') THEN sync_op_id ELSE ?3 END
                 WHERE id = ?1 AND archived_at IS NULL"
            ),
            all.as_slice(),
        )?;
        if n == 0 {
            return Err(CoreError::InvalidGuide);
        }
        Ok(())
    }

    fn share_section(&self, section: &str, shared: bool) -> Result<()> {
        let at = shared.then(|| stamp(now()));
        let operation_id = Uuid::new_v4().to_string();
        self.conn.execute(
            "INSERT INTO guide_sections (section, mira_shared_at, revision, sync_op_id)
             VALUES (?1, ?2, 1, ?3)
             ON CONFLICT (section) DO UPDATE SET mira_shared_at = excluded.mira_shared_at,
               revision = revision + 1, error = NULL, sync_op_id = excluded.sync_op_id",
            params![section, at, operation_id],
        )?;
        Ok(())
    }

    fn queued_lines(&self) -> Result<Vec<Queued<GuideLinePush>>> {
        // Rows pulled from the server have no operation identity until the
        // member changes them. Assign and persist one before the first send.
        self.conn.execute(
            &format!(
                "UPDATE guide_lines SET sync_op_id = {SQLITE_NEW_UUID}
                 WHERE revision > sent AND error IS NULL AND sync_op_id IS NULL"
            ),
            [],
        )?;
        self.conn
            .prepare(
                "SELECT revision, id, section, kind, body, mode, sort_order, source,
                        affirmed_at, created_at, updated_at, archived_at,
                        link_type, link_ref, pair_id, provider_include, sync_op_id,
                        server_revision
                 FROM guide_lines WHERE revision > sent AND error IS NULL
                 ORDER BY created_at, id",
            )?
            .query_map([], |r| {
                Ok(Queued {
                    revision: r.get(0)?,
                    item: GuideLinePush {
                        id: r.get(1)?,
                        section: r.get(2)?,
                        kind: r.get(3)?,
                        body: r.get(4)?,
                        mode: r.get(5)?,
                        sort_order: r.get(6)?,
                        source: r.get(7)?,
                        affirmed_at: r.get(8)?,
                        created_at: r.get(9)?,
                        updated_at: r.get(10)?,
                        archived_at: r.get(11)?,
                        link_type: r.get(12)?,
                        link_ref: r.get(13)?,
                        pair_id: r.get(14)?,
                        provider_include: r.get(15)?,
                        operation_id: r.get(16)?,
                        base_revision: r.get(17)?,
                    },
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn queued_sections(&self) -> Result<Vec<Queued<GuideSectionPush>>> {
        self.conn.execute(
            &format!(
                "UPDATE guide_sections SET sync_op_id = {SQLITE_NEW_UUID}
                 WHERE revision > sent AND error IS NULL AND sync_op_id IS NULL"
            ),
            [],
        )?;
        self.conn
            .prepare(
                "SELECT revision, section, mira_shared_at, sync_op_id, server_revision
                 FROM guide_sections
                 WHERE revision > sent AND error IS NULL ORDER BY section",
            )?
            .query_map([], |r| {
                Ok(Queued {
                    revision: r.get(0)?,
                    item: GuideSectionPush {
                        section: r.get(1)?,
                        mira_shared_at: r.get(2)?,
                        operation_id: r.get(3)?,
                        base_revision: r.get(4)?,
                    },
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn conflicted_guide_line_ids(&self) -> Result<Vec<String>> {
        self.conn
            .prepare("SELECT id FROM guide_lines WHERE error IN ('sync_conflict', 'key_conflict')")?
            .query_map([], |r| r.get(0))?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn line_sent(
        &self,
        id: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        self.conn.execute(
            "UPDATE guide_lines SET sent = max(sent, ?2),
               error = CASE WHEN revision = ?2 THEN ?3 ELSE error END,
               server_revision = CASE WHEN ?4 IS NOT NULL THEN ?4 ELSE server_revision END,
               server_copy_read = CASE WHEN revision = ?2 AND ?3 IS NULL THEN 0 ELSE server_copy_read END,
               server_copy_section = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_section END,
               server_copy_kind = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_kind END,
               server_copy_body = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_body END,
               server_copy_mode = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_mode END,
               server_copy_sort_order = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_sort_order END,
               server_copy_source = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_source END,
               server_copy_affirmed_at = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_affirmed_at END,
               server_copy_created_at = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_created_at END,
               server_copy_updated_at = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_updated_at END,
               server_copy_archived_at = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_archived_at END,
               server_copy_link_type = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_link_type END,
               server_copy_link_ref = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_link_ref END,
               server_copy_pair_id = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_pair_id END,
               server_copy_provider_include = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_provider_include END,
               server_copy_revision = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE server_copy_revision END
             WHERE id = ?1",
            params![id, revision, error, server_revision],
        )?;
        Ok(())
    }

    fn guide_sent(
        &self,
        table: &str,
        key: &str,
        id: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        self.conn.execute(
            &format!(
                "UPDATE {table} SET sent = max(sent, ?2),
                   error = CASE WHEN revision = ?2 THEN ?3 ELSE error END,
                   server_revision = CASE WHEN ?4 IS NOT NULL THEN ?4 ELSE server_revision END
                 WHERE {key} = ?1"
            ),
            params![id, revision, error, server_revision],
        )?;
        Ok(())
    }

    /// The live lines as the server's rows, for a version.
    fn snapshot(&self) -> Result<Value> {
        let rows: Vec<Value> = self
            .conn
            .prepare(
                "SELECT id, section, kind, body, mode, sort_order, source, affirmed_at,
                        created_at, updated_at, link_type, link_ref, pair_id, provider_include
                 FROM guide_lines WHERE archived_at IS NULL ORDER BY section, sort_order",
            )?
            .query_map([], |r| {
                Ok(json!({
                    "id": r.get::<_, String>(0)?, "section": r.get::<_, String>(1)?,
                    "kind": r.get::<_, String>(2)?, "body": r.get::<_, String>(3)?,
                    "mode": r.get::<_, Option<String>>(4)?, "sort_order": r.get::<_, i64>(5)?,
                    "source": r.get::<_, String>(6)?, "affirmed_at": r.get::<_, String>(7)?,
                    "created_at": r.get::<_, String>(8)?, "updated_at": r.get::<_, String>(9)?,
                    "link_type": r.get::<_, Option<String>>(10)?,
                    "link_ref": r.get::<_, Option<String>>(11)?,
                    "pair_id": r.get::<_, Option<String>>(12)?,
                    "provider_include": r.get::<_, bool>(13)?,
                    "archived_at": null,
                }))
            })?
            .collect::<std::result::Result<_, _>>()?;
        Ok(Value::Array(rows))
    }

    /// A version's lines come back (queued to send); the others archive.
    fn restore(&self, rows: &[ServerGuideLine]) -> Result<()> {
        let at = stamp(now());
        let tx = self.conn.unchecked_transaction()?;
        let keep: Vec<&str> = rows.iter().map(|r| r.id.as_str()).collect();
        let live: Vec<String> = tx
            .prepare("SELECT id FROM guide_lines WHERE archived_at IS NULL")?
            .query_map([], |r| r.get(0))?
            .collect::<std::result::Result<_, _>>()?;
        for id in live.iter().filter(|id| !keep.contains(&id.as_str())) {
            tx.execute(
                &format!(
                    "UPDATE guide_lines SET archived_at = ?2, updated_at = ?2,
                       revision = revision + 1, error = NULL,
                       sync_op_id = {SQLITE_NEW_UUID} WHERE id = ?1"
                ),
                params![id, at],
            )?;
        }
        for l in rows {
            let ok = SECTIONS.contains(&l.section.as_str())
                && section_kinds(&l.section).contains(&l.kind.as_str())
                && !l.body.trim().is_empty()
                && ["member", "mira_proposed"].contains(&l.source.as_str())
                && !(l.section == HARD_DAY && l.source == "mira_proposed");
            if !ok {
                continue;
            }
            let (lt, lr) = if valid_link(l.link_type.as_deref(), l.link_ref.as_deref()) {
                (l.link_type.as_deref(), l.link_ref.as_deref())
            } else {
                (None, None)
            };
            tx.execute(
                &format!(
                    "INSERT INTO guide_lines (id, section, kind, body, mode, sort_order, source,
                   affirmed_at, created_at, updated_at, link_type, link_ref, pair_id,
                   provider_include, revision)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, 1)
                 ON CONFLICT (id) DO UPDATE SET section = excluded.section,
                   kind = excluded.kind, body = excluded.body, mode = excluded.mode,
                   sort_order = excluded.sort_order, link_type = excluded.link_type,
                   link_ref = excluded.link_ref, pair_id = excluded.pair_id,
                   provider_include = excluded.provider_include, archived_at = NULL,
                   updated_at = ?10, revision = revision + 1, error = NULL,
                   sync_op_id = {SQLITE_NEW_UUID}",
                ),
                params![
                    l.id,
                    l.section,
                    l.kind,
                    l.body,
                    l.mode
                        .as_deref()
                        .filter(|m| valid_mode(m) && l.section == DAY_MODES),
                    l.sort_order,
                    l.source,
                    l.affirmed_at,
                    l.created_at,
                    at,
                    lt,
                    lr,
                    l.pair_id
                        .as_deref()
                        .filter(|_| l.section == PAIRS && l.kind == "move"),
                    l.provider_include && PROVIDER_SECTIONS.contains(&l.section.as_str()),
                ],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// The server's guide replaces the device's, except what the device
    /// holds. A sent line the server no longer has is gone (archived
    /// elsewhere), and so is an archived line the server confirmed.
    fn apply_guide(
        &self,
        lines: &[ServerGuideLine],
        sections: &[ServerGuideSection],
    ) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(&format!("DELETE FROM guide_lines WHERE NOT {HELD}"), [])?;
        for l in lines {
            let ok = SECTIONS.contains(&l.section.as_str())
                && section_kinds(&l.section).contains(&l.kind.as_str())
                && !l.body.trim().is_empty()
                && ["member", "mira_proposed"].contains(&l.source.as_str())
                && !(l.section == HARD_DAY && l.source == "mira_proposed");
            if !ok {
                continue;
            }
            let mode = l
                .mode
                .as_deref()
                .filter(|m| valid_mode(m) && l.section == DAY_MODES);
            let (link_type, link_ref) = if valid_link(l.link_type.as_deref(), l.link_ref.as_deref())
            {
                (l.link_type.as_deref(), l.link_ref.as_deref())
            } else {
                (None, None)
            };
            let pair = l
                .pair_id
                .as_deref()
                .filter(|_| l.section == PAIRS && l.kind == "move");
            let provider = l.provider_include && PROVIDER_SECTIONS.contains(&l.section.as_str());
            tx.execute(
                "INSERT INTO guide_lines (id, section, kind, body, mode, sort_order, source,
                   affirmed_at, created_at, updated_at, link_type, link_ref, pair_id,
                   provider_include, server_revision)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15)
                 ON CONFLICT (id) DO NOTHING",
                params![
                    l.id,
                    l.section,
                    l.kind,
                    l.body,
                    mode,
                    l.sort_order,
                    l.source,
                    l.affirmed_at,
                    l.created_at,
                    l.updated_at,
                    link_type,
                    link_ref,
                    pair,
                    provider,
                    l.sync_revision
                ],
            )?;
        }
        tx.execute(&format!("DELETE FROM guide_sections WHERE NOT {HELD}"), [])?;
        for s in sections {
            if !SECTIONS.contains(&s.section.as_str()) || s.section == HARD_DAY {
                continue;
            }
            tx.execute(
                "INSERT INTO guide_sections (section, mira_shared_at, server_revision)
                 VALUES (?1, ?2, ?3) ON CONFLICT (section) DO NOTHING",
                params![s.section, s.mira_shared_at, s.sync_revision],
            )?;
        }
        capture_server_copies(&tx, lines)?;
        tx.commit()?;
        Ok(())
    }

    /// Replaces one conflicted local guide line with the authoritative copy
    /// last read, or drops it when the authoritative row is archived or gone.
    /// Returns false when the row is missing, not conflicted, or no
    /// post-refusal pull has read the server state.
    pub(crate) fn guide_use_server_line(&self, id: &str) -> Result<bool> {
        let tx = self.conn.unchecked_transaction()?;
        let Some(copy) = guide_copy_state(&tx, id)? else {
            return Ok(false);
        };
        if !matches!(
            copy.error.as_deref(),
            Some("sync_conflict" | "key_conflict")
        ) || copy.copy_read != 1
        {
            return Ok(false);
        }
        if copy.kind.is_none() || copy.archived_at.is_some() {
            tx.execute("DELETE FROM guide_lines WHERE id = ?1", [id])?;
        } else {
            let (
                Some(section),
                Some(kind),
                Some(body),
                Some(sort_order),
                Some(source),
                Some(affirmed_at),
                Some(created_at),
                Some(updated_at),
                Some(provider_include),
                Some(server_revision),
            ) = (
                copy.section,
                copy.kind,
                copy.body,
                copy.sort_order,
                copy.source,
                copy.affirmed_at,
                copy.created_at,
                copy.updated_at,
                copy.provider_include,
                copy.server_revision,
            )
            else {
                return Ok(false);
            };
            tx.execute(
                &format!(
                    "UPDATE guide_lines SET section = ?2, kind = ?3, body = ?4,
                       mode = ?5, sort_order = ?6, source = ?7, affirmed_at = ?8,
                       created_at = ?9, updated_at = ?10, archived_at = NULL,
                       link_type = ?11, link_ref = ?12, pair_id = ?13,
                       provider_include = ?14, revision = 0, sent = 0, error = NULL,
                       sync_op_id = NULL, server_revision = ?15,
                       {CLEAR_GUIDE_SERVER_COPY}
                     WHERE id = ?1"
                ),
                params![
                    id,
                    section,
                    kind,
                    body,
                    copy.mode,
                    sort_order,
                    source,
                    affirmed_at,
                    created_at,
                    updated_at,
                    copy.link_type,
                    copy.link_ref,
                    copy.pair_id,
                    provider_include,
                    server_revision
                ],
            )?;
        }
        tx.commit()?;
        Ok(true)
    }

    /// Requeues the conflicted local guide mutation as a new deliberate
    /// mutation on top of the authoritative revision last read. When both
    /// sides already end archived or gone, the local row resolves without a
    /// network mutation. Returns false under the same conditions as
    /// [`Store::guide_use_server_line`], or when no exact server base exists.
    pub(crate) fn guide_keep_local_line(&self, id: &str) -> Result<bool> {
        let tx = self.conn.unchecked_transaction()?;
        let Some(copy) = guide_copy_state(&tx, id)? else {
            return Ok(false);
        };
        if !matches!(
            copy.error.as_deref(),
            Some("sync_conflict" | "key_conflict")
        ) || copy.copy_read != 1
        {
            return Ok(false);
        }
        let server_hidden = copy.kind.is_none() || copy.archived_at.is_some();
        if copy.local_archived_at.is_some() && server_hidden {
            tx.execute("DELETE FROM guide_lines WHERE id = ?1", [id])?;
            tx.commit()?;
            return Ok(true);
        }
        if copy.kind.is_none() {
            return Ok(false);
        }
        let Some(server_revision) = copy.server_revision else {
            return Ok(false);
        };
        tx.execute(
            &format!(
                "UPDATE guide_lines SET revision = ?2, error = NULL,
                   server_revision = ?3, sync_op_id = ?4,
                   {CLEAR_GUIDE_SERVER_COPY}
                 WHERE id = ?1"
            ),
            params![
                id,
                copy.local_revision + 1,
                server_revision,
                Uuid::new_v4().to_string()
            ],
        )?;
        tx.commit()?;
        Ok(true)
    }
}

impl WellnessCoreRef<'_> {
    fn guide_product(&self) -> Result<()> {
        if self.remote.domain() == "wellness" {
            Ok(())
        } else {
            Err(CoreError::InvalidGuide)
        }
    }

    /// The member's field guide: every live line, in order, and the
    /// sections Mira may read.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn guide(&self) -> Result<GuideView> {
        self.db().guide(now())
    }

    /// Adds a line in the member's words. `kind` defaults to the section's
    /// first; `mode` belongs to day-modes lines only (steady unless given).
    /// Returns the line's id.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for an unknown section, a kind the
    /// section does not take, blank or long words, a mode outside s4 or an
    /// unknown one, or a product without a guide.
    pub(crate) fn add_guide_line(
        &self,
        section: &str,
        kind: Option<&str>,
        body: &str,
        mode: Option<&str>,
    ) -> Result<String> {
        self.guide_product()?;
        let kinds = section_kinds(section);
        let kind = kind.unwrap_or_else(|| kinds.first().copied().unwrap_or_default());
        if !kinds.contains(&kind) {
            return Err(CoreError::InvalidGuide);
        }
        let mode = match (section == DAY_MODES, mode) {
            (true, None) => Some("steady"),
            (true, Some(m)) if valid_mode(m) => Some(m),
            (false, None) => None,
            _ => return Err(CoreError::InvalidGuide),
        };
        let body = check_body(body)?;
        self.db().add_line(section, kind, &body, mode, "member")
    }

    /// Changes a line's words and kind. New words re-affirm it.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a line that is gone, a kind its
    /// section does not take, or blank or long words.
    pub(crate) fn edit_guide_line(&self, id: &str, body: &str, kind: &str) -> Result<()> {
        let db = self.db();
        let (section, _, old) = db.live_line(id)?;
        if !section_kinds(&section).contains(&kind) {
            return Err(CoreError::InvalidGuide);
        }
        let body = check_body(body)?;
        if body == old {
            db.change_line(id, "kind = ?4", &[&kind])
        } else {
            db.change_line(
                id,
                "kind = ?4, body = ?5, affirmed_at = ?2",
                &[&kind, &body],
            )
        }
    }

    /// "Still true?" — yes: the line is affirmed today.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a line that is gone.
    pub(crate) fn affirm_guide_line(&self, id: &str) -> Result<()> {
        self.db().change_line(id, "affirmed_at = ?2", &[])
    }

    /// Points a line at one thing (`practice`, `exercise`, `path`, `read`,
    /// `habit` or `record`, with its id or slug), or at nothing when both
    /// are `None`. Saved here, synced with the line.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a kind without a reference (or the
    /// other way round), an unknown kind, or a line that is gone.
    pub(crate) fn set_guide_line_link(
        &self,
        id: &str,
        link_type: Option<&str>,
        link_ref: Option<&str>,
    ) -> Result<()> {
        self.guide_product()?;
        let link_ref = link_ref.map(str::trim);
        if !valid_link(link_type, link_ref) {
            return Err(CoreError::InvalidGuide);
        }
        self.db().change_line(
            id,
            "link_type = ?4, link_ref = ?5",
            &[&link_type, &link_ref],
        )
    }

    /// Pairs a move in s5 with the sign it answers, or unpairs it.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] unless the line is a live move in s5 and
    /// the sign a live sign in s5.
    pub(crate) fn pair_guide_line(&self, id: &str, sign_id: Option<&str>) -> Result<()> {
        self.guide_product()?;
        let db = self.db();
        let (section, kind, _) = db.live_line(id)?;
        if section != PAIRS || kind != "move" {
            return Err(CoreError::InvalidGuide);
        }
        if let Some(sign) = sign_id {
            let (s, k, _) = db.live_line(sign)?;
            if s != PAIRS || k != "sign" {
                return Err(CoreError::InvalidGuide);
            }
        }
        db.change_line(id, "pair_id = ?4", &[&sign_id])
    }

    /// Puts a line in the provider notes, or takes it out (s9, s5, s8).
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a line elsewhere, or gone.
    pub(crate) fn set_guide_line_provider(&self, id: &str, include: bool) -> Result<()> {
        self.guide_product()?;
        let db = self.db();
        let (section, _, _) = db.live_line(id)?;
        if !PROVIDER_SECTIONS.contains(&section.as_str()) {
            return Err(CoreError::InvalidGuide);
        }
        db.change_line(id, "provider_include = ?4", &[&include])
    }

    /// What the provider notes hold for the `days` days ending `today`
    /// (1 to 365): check-ins and their averages, the member's notes
    /// verbatim, each habit's days kept, the guide lines they ticked, and
    /// Your record. Journal entries never go in (another consent).
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a malformed day or window; any store
    /// failure.
    pub(crate) fn provider_note(&self, today: &str, days: u32) -> Result<ProviderNote> {
        let end = time::Date::parse(
            today,
            time::macros::format_description!("[year]-[month]-[day]"),
        )
        .map_err(|_| CoreError::InvalidGuide)?;
        if !(1..=365).contains(&days) {
            return Err(CoreError::InvalidGuide);
        }
        let start = (end - Duration::days(i64::from(days) - 1)).to_string();
        let db = self.db();
        let rows: Vec<NoteRow> = db
            .conn
            .prepare(
                "SELECT day, mood, energy, note FROM checkins
                 WHERE day >= ?1 AND day <= ?2 ORDER BY day",
            )?
            .query_map(params![start, today], |r| {
                Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?))
            })?
            .collect::<std::result::Result<_, _>>()?;
        let habits: Vec<(String, u32)> = db
            .conn
            .prepare(
                "SELECT h.name, (SELECT count(*) FROM habit_logs l WHERE l.habit_id = h.id
                   AND l.done = 1 AND l.day >= ?1 AND l.day <= ?2)
                 FROM habits h WHERE h.archived_at IS NULL ORDER BY h.sort_order, h.created_at",
            )?
            .query_map(params![start, today], |r| Ok((r.get(0)?, r.get(1)?)))?
            .collect::<std::result::Result<_, _>>()?;
        let mut guide_lines = Vec::new();
        for section in PROVIDER_SECTIONS {
            let lines: Vec<String> = db
                .conn
                .prepare(
                    "SELECT body FROM guide_lines WHERE section = ?1 AND provider_include = 1
                       AND archived_at IS NULL ORDER BY sort_order, created_at",
                )?
                .query_map([section], |r| r.get(0))?
                .collect::<std::result::Result<_, _>>()?;
            guide_lines.extend(lines);
        }
        let mut record: Vec<RecordLine> = db
            .conn
            .prepare(
                "SELECT kind, title, occurred_on, note FROM record_items
                 WHERE deleted = 0 ORDER BY created_at DESC, id",
            )?
            .query_map([], |r| {
                Ok(RecordLine {
                    kind: r.get(0)?,
                    title: r.get(1)?,
                    occurred_on: r.get(2)?,
                    note: r.get(3)?,
                })
            })?
            .collect::<std::result::Result<_, _>>()?;
        drop(db);
        // Stable: newest first within each kind.
        record.sort_by_key(|l| {
            RECORD_ORDER
                .iter()
                .position(|k| *k == l.kind)
                .unwrap_or(RECORD_ORDER.len())
        });
        let tenths = |v: Vec<u8>| -> Option<u32> {
            if v.is_empty() {
                return None;
            }
            let sum: u32 = v.iter().map(|&x| u32::from(x)).sum();
            let n = u32::try_from(v.len()).unwrap_or(u32::MAX);
            Some((sum * 20 + n) / (2 * n))
        };
        Ok(ProviderNote {
            days,
            checkins: u32::try_from(rows.len()).unwrap_or(u32::MAX),
            mood_avg_tenths: tenths(rows.iter().filter_map(|r| r.1).collect()),
            energy_avg_tenths: tenths(rows.iter().filter_map(|r| r.2).collect()),
            guide_lines,
            notes: rows
                .iter()
                .filter_map(|r| {
                    r.3.clone()
                        .filter(|n| !n.trim().is_empty())
                        .map(|n| (r.0.clone(), n))
                })
                .collect(),
            habits,
            record,
        })
    }

    /// Keeps a version of the guide as it is now (the device's live lines),
    /// on the server, as the web does once per editing session.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn save_guide_version(&self) -> Result<()> {
        self.guide_product()?;
        let snapshot = self.db().snapshot()?;
        self.online_call(|t| {
            self.remote.insert_member_row(
                t,
                "portal_guide_versions",
                &json!({ "snapshot": snapshot, "reason": null }),
            )
        })
    }

    /// The guide's earlier versions, newest first (at most 50).
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn guide_versions(&self) -> Result<Vec<GuideVersion>> {
        self.guide_product()?;
        let v = self.online_call(|t| {
            self.remote.get_rows(
                t,
                "/rest/v1/portal_guide_versions?select=id,snapshot,reason,created_at\
                 &order=created_at.desc&limit=50",
            )
        })?;
        Ok(v.as_array()
            .into_iter()
            .flatten()
            .filter_map(|r| {
                Some(GuideVersion {
                    id: r["id"].as_str()?.to_owned(),
                    created_at: r["created_at"].as_str().unwrap_or_default().to_owned(),
                    reason: r["reason"].as_str().map(str::to_owned),
                    line_count: r["snapshot"]
                        .as_array()
                        .map_or(0, |a| u32::try_from(a.len()).unwrap_or(u32::MAX)),
                })
            })
            .collect())
    }

    /// Brings an earlier version back: its lines return, the others are
    /// archived, all on the device's queue; then the result is kept as a
    /// new version (`restore`), so nothing is lost.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a version that is not there; the
    /// online errors.
    pub(crate) fn restore_guide_version(&self, version_id: &str) -> Result<()> {
        self.guide_product()?;
        if version_id.is_empty()
            || !version_id
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '-')
        {
            return Err(CoreError::InvalidGuide);
        }
        let v = self.online_call(|t| {
            self.remote.get_rows(
                t,
                &format!("/rest/v1/portal_guide_versions?select=snapshot&id=eq.{version_id}"),
            )
        })?;
        let rows: Vec<ServerGuideLine> = v[0]
            .get("snapshot")
            .cloned()
            .and_then(|s| serde_json::from_value(s).ok())
            .ok_or(CoreError::InvalidGuide)?;
        self.db().restore(&rows)?;
        let snapshot = self.db().snapshot()?;
        self.online_call(|t| {
            self.remote.insert_member_row(
                t,
                "portal_guide_versions",
                &json!({ "snapshot": snapshot, "reason": "restore" }),
            )
        })
    }

    /// Removes a line from the guide (archived, as the web does).
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a line that is gone.
    pub(crate) fn remove_guide_line(&self, id: &str) -> Result<()> {
        self.db().change_line(id, "archived_at = ?2", &[])
    }

    /// Accepts the authoritative guide copy last read after a compare-write
    /// conflict. This is device-local reconciliation, not a network mutation.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] when the line is missing, not conflicted,
    /// or no post-refusal pull has read the server state.
    pub(crate) fn guide_use_server_line(&self, id: &str) -> Result<()> {
        self.guide_product()?;
        if self.db().guide_use_server_line(id)? {
            Ok(())
        } else {
            Err(CoreError::InvalidGuide)
        }
    }

    /// Deliberately reapplies the conflicted local guide mutation over the
    /// authoritative revision last read, as a new operation.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] under the same conditions as
    /// [`WellnessCoreRef::guide_use_server_line`].
    pub(crate) fn guide_keep_local_line(&self, id: &str) -> Result<()> {
        self.guide_product()?;
        if self.db().guide_keep_local_line(id)? {
            Ok(())
        } else {
            Err(CoreError::InvalidGuide)
        }
    }

    /// Lets Mira read a section, or stops her. Never the hard-day card.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for `s6` or an unknown section.
    pub(crate) fn set_guide_section_shared(&self, section: &str, shared: bool) -> Result<()> {
        self.guide_product()?;
        if !SECTIONS.contains(&section) || section == HARD_DAY {
            return Err(CoreError::InvalidGuide);
        }
        self.db().share_section(section, shared)
    }

    /// A line Mira proposed, in the member's final words, added as hers
    /// (`mira_proposed`). Never in the hard-day card.
    pub(crate) fn add_mira_guide_line(
        &self,
        section: &str,
        kind: Option<&str>,
        body: &str,
    ) -> Result<String> {
        self.guide_product()?;
        if section == HARD_DAY || !SECTIONS.contains(&section) {
            return Err(CoreError::InvalidGuide);
        }
        let kinds = section_kinds(section);
        let kind = kind
            .filter(|k| kinds.contains(k))
            .or_else(|| kinds.first().copied());
        let kind = kind.ok_or(CoreError::InvalidGuide)?;
        let mode = (section == DAY_MODES).then_some("steady");
        let body = check_body(body)?;
        self.db()
            .add_line(section, kind, &body, mode, "mira_proposed")
    }

    /// Sends queued lines and sections, then refreshes the guide. Stops at
    /// the first change that cannot be delivered; a refusal is kept.
    pub(crate) fn sync_guide(&self, session: &mut crate::remote::Session) -> Result<()> {
        let lines = self.db().queued_lines()?;
        for q in lines {
            let sent = match self.remote.push_guide_line(&session.access_token, &q.item) {
                Err(CoreError::SignedOut) => {
                    *session = self.renew(session)?;
                    self.remote.push_guide_line(&session.access_token, &q.item)
                }
                other => other,
            };
            let id = q.item.id.clone();
            match sent {
                Ok(server_revision) => {
                    self.db()
                        .line_sent(&id, q.revision, None, Some(server_revision))?;
                }
                Err(CoreError::Rejected(code)) => {
                    self.db().line_sent(&id, q.revision, Some(&code), None)?;
                }
                Err(error) => return Err(error),
            }
        }
        let sections = self.db().queued_sections()?;
        for q in sections {
            let sent = match self
                .remote
                .push_guide_section(&session.access_token, &q.item)
            {
                Err(CoreError::SignedOut) => {
                    *session = self.renew(session)?;
                    self.remote
                        .push_guide_section(&session.access_token, &q.item)
                }
                other => other,
            };
            let section = q.item.section.clone();
            match sent {
                Ok(server_revision) => {
                    self.db().guide_sent(
                        "guide_sections",
                        "section",
                        &section,
                        q.revision,
                        None,
                        Some(server_revision),
                    )?;
                }
                Err(CoreError::Rejected(code)) => {
                    self.db().guide_sent(
                        "guide_sections",
                        "section",
                        &section,
                        q.revision,
                        Some(&code),
                        None,
                    )?;
                }
                Err(error) => return Err(error),
            }
        }
        let archived_ids = self.db().conflicted_guide_line_ids()?;
        let (lines, sections) = match self
            .remote
            .fetch_guide(&session.access_token, &archived_ids)
        {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                self.remote
                    .fetch_guide(&session.access_token, &archived_ids)
            }
            other => other,
        }?;
        self.db().apply_guide(&lines, &sections)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_move_names_what_it_could_link_to() {
        let ex = vec![("box-breath".to_owned(), "Box breathing".to_owned())];
        let c = suggest_link("Some box breathing before bed", &[], &ex).unwrap();
        assert_eq!(
            (c.link_type.as_str(), c.link_ref.as_str()),
            ("exercise", "box-breath")
        );
        let c = suggest_link("Je respire lentement", &[], &[]).unwrap();
        assert_eq!(c.link_ref, "breathe");
        assert_eq!(suggest_link("Call my sister", &[], &ex), None);
        // A habit it names comes first, as on the web, folded and trimmed.
        let habits = [
            ("h1".to_owned(), "Go".to_owned()),
            ("h2".to_owned(), " Évening walk ".to_owned()),
        ];
        let c = suggest_link("An evening walk, then box breathing", &habits, &ex).unwrap();
        assert_eq!((c.link_type.as_str(), c.link_ref.as_str()), ("habit", "h2"));
        // Two letters is too short to count.
        assert_eq!(
            suggest_link("Go to bed early", &habits[..1], &[]).map(|c| c.link_type),
            None
        );
        assert!(valid_link(None, None) && valid_link(Some("read"), Some("sleep")));
        assert!(!valid_link(Some("read"), None) && !valid_link(Some("song"), Some("x")));
    }

    #[test]
    fn links_and_pairs_come_in_from_the_server_within_the_rules() {
        let db = store();
        let row = |id: &str, section: &str, kind: &str| ServerGuideLine {
            id: id.into(),
            section: section.into(),
            kind: kind.into(),
            body: "Words".into(),
            mode: None,
            sort_order: 0,
            source: "member".into(),
            affirmed_at: "2026-11-01T00:00:00Z".into(),
            created_at: "2026-11-01T00:00:00Z".into(),
            updated_at: "2026-11-01T00:00:00Z".into(),
            archived_at: None,
            link_type: Some("practice".into()),
            link_ref: Some("breathe".into()),
            pair_id: None,
            provider_include: false,
            sync_revision: 1,
        };
        let mut paired = row("m", "s5", "move");
        paired.pair_id = Some("sg".into());
        let mut half = row("h", "s1", "note");
        half.link_ref = None;
        db.apply_guide(&[row("sg", "s5", "sign"), paired, half], &[])
            .unwrap();
        let g = db.guide(now()).unwrap();
        let by = |id: &str| g.lines.iter().find(|l| l.id == id).unwrap().clone();
        assert_eq!(by("m").pair_id.as_deref(), Some("sg"));
        assert_eq!(by("m").link_ref.as_deref(), Some("breathe"));
        // Half a link is no link.
        assert_eq!((by("h").link_type, by("h").link_ref), (None, None));
    }

    #[test]
    fn a_version_restore_gets_a_new_operation_identity() {
        let db = store();
        let id = db
            .add_line("s1", "note", "Original", None, "member")
            .unwrap();
        let first: String = db
            .conn
            .query_row(
                "SELECT sync_op_id FROM guide_lines WHERE id = ?1",
                [&id],
                |r| r.get(0),
            )
            .unwrap();
        db.change_line(&id, "archived_at = ?2", &[]).unwrap();
        let archived: String = db
            .conn
            .query_row(
                "SELECT sync_op_id FROM guide_lines WHERE id = ?1",
                [&id],
                |r| r.get(0),
            )
            .unwrap();
        assert_ne!(first, archived);

        db.restore(&[ServerGuideLine {
            id: id.clone(),
            section: "s1".into(),
            kind: "note".into(),
            body: "Original".into(),
            mode: None,
            sort_order: 0,
            source: "member".into(),
            affirmed_at: "2026-11-01T00:00:00Z".into(),
            created_at: "2026-11-01T00:00:00Z".into(),
            updated_at: "2026-11-01T00:00:00Z".into(),
            archived_at: None,
            link_type: None,
            link_ref: None,
            pair_id: None,
            provider_include: false,
            sync_revision: 1,
        }])
        .unwrap();
        let restored: String = db
            .conn
            .query_row(
                "SELECT sync_op_id FROM guide_lines WHERE id = ?1",
                [&id],
                |r| r.get(0),
            )
            .unwrap();
        assert_ne!(archived, restored);
        assert!(db.guide(now()).unwrap().lines.iter().any(|l| l.id == id));
    }

    #[test]
    fn gentle_checks_offer_a_kinder_line_and_name_what_belongs_elsewhere() {
        assert_eq!(
            kinder_rewrite("I should walk. I'm lazy.").as_deref(),
            Some("I’d like to walk. I'm low on energy.")
        );
        assert_eq!(kinder_rewrite("Shoulder stretch"), None);
        assert_eq!(
            kinder_rewrite("Je devrais marcher").as_deref(),
            Some("j’aimerais marcher")
        );
        assert!(names_label("Took my meds"));
        assert!(names_label("Mon médicament du matin"));
        assert!(!names_label("Address the letter"));
        let long = "one ".repeat(21);
        assert!(gentle_checks(&long, "move").too_long);
        assert!(!gentle_checks(&long, "note").too_long);
        assert_eq!(gentle_checks("ok", "move"), GentleChecks::default());
        assert!(needs_full_day("An hour at the gym", "move"));
        assert!(needs_full_day("Walk 30 minutes", "move") && needs_full_day("Run 5k", "move"));
        assert!(!needs_full_day("Walk 5 minutes", "move") && !needs_full_day("An hour", "note"));
    }

    fn store() -> Store {
        Store::open_in_memory(&[5; 32]).unwrap()
    }

    #[test]
    fn each_section_takes_its_own_kinds() {
        assert_eq!(section_kinds("s2"), ["reason"]);
        assert_eq!(section_kinds("s4")[0], "move");
        assert!(section_kinds("s6").contains(&"letter"));
        assert!(!section_kinds("s1").contains(&"letter"));
        assert_eq!(section_kinds("s10"), &[] as &[&str]);
    }

    #[test]
    fn a_line_unaffirmed_for_120_days_asks_still_true() {
        let db = store();
        let id = db
            .add_line("s1", "note", "I think best out loud.", None, "member")
            .unwrap();
        let later = now() + Duration::days(STILL_TRUE_DAYS + 1);
        assert!(!db.guide(now()).unwrap().lines[0].still_true_due);
        assert!(db.guide(later).unwrap().lines[0].still_true_due);
        db.change_line(&id, "affirmed_at = ?2", &[]).unwrap();
        // Affirmed now: due again only 120 days from now.
        assert!(!db.guide(now() + Duration::days(1)).unwrap().lines[0].still_true_due);
    }

    #[test]
    fn lines_come_in_section_order_then_the_members_order() {
        let db = store();
        db.add_line("s9", "note", "Ask about sleep.", None, "member")
            .unwrap();
        db.add_line("s1", "note", "Second", None, "member").unwrap();
        db.add_line("s1", "reason", "First? No, second.", None, "member")
            .unwrap();
        db.add_line("s1", "note", "From Mira", None, "mira_proposed")
            .unwrap();
        let sections: Vec<_> = db
            .guide(now())
            .unwrap()
            .lines
            .iter()
            .map(|l| l.section.clone())
            .collect();
        assert_eq!(sections, ["s1", "s1", "s1", "s9"]);
        let s1: Vec<_> = db
            .guide(now())
            .unwrap()
            .lines
            .into_iter()
            .filter(|l| l.section == "s1")
            .map(|l| l.body)
            .collect();
        assert_eq!(s1, ["Second", "First? No, second.", "From Mira"]);
    }

    #[test]
    fn the_server_never_overrides_a_held_line_and_rows_outside_the_rules_are_dropped() {
        let db = store();
        let mine = db
            .add_line("s1", "note", "Mine, unsent", None, "member")
            .unwrap();
        let server = |id: &str, section: &str, kind: &str, source: &str| ServerGuideLine {
            id: id.into(),
            section: section.into(),
            kind: kind.into(),
            body: "From the server".into(),
            mode: Some("low".into()),
            sort_order: 0,
            source: source.into(),
            affirmed_at: "2026-11-01T00:00:00Z".into(),
            created_at: "2026-11-01T00:00:00Z".into(),
            updated_at: "2026-11-01T00:00:00Z".into(),
            archived_at: None,
            link_type: None,
            link_ref: None,
            pair_id: None,
            provider_include: false,
            sync_revision: 1,
        };
        db.apply_guide(
            &[
                server(&mine, "s1", "note", "member"),
                server("a", "s4", "move", "member"),
                server("b", "s2", "letter", "member"),
                server("c", "s6", "note", "mira_proposed"),
                server("d", "s1", "note", "member"),
            ],
            &[
                ServerGuideSection {
                    section: "s1".into(),
                    mira_shared_at: Some("2026-11-01T00:00:00Z".into()),
                    sync_revision: 1,
                },
                ServerGuideSection {
                    section: "s6".into(),
                    mira_shared_at: Some("2026-11-01T00:00:00Z".into()),
                    sync_revision: 1,
                },
            ],
        )
        .unwrap();
        let g = db.guide(now()).unwrap();
        let bodies: Vec<_> = g
            .lines
            .iter()
            .map(|l| (l.id.clone(), l.body.clone(), l.mode.clone()))
            .collect();
        assert!(bodies.contains(&(mine, "Mine, unsent".into(), None)));
        assert!(bodies.contains(&("a".into(), "From the server".into(), Some("low".into()))));
        assert!(bodies.iter().any(|b| b.0 == "d"));
        assert_eq!(g.lines.len(), 3);
        assert_eq!(g.shared, ["s1"]);
    }
}
