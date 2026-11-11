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
//! member set on the web stays.

use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use time::format_description::well_known::Rfc3339;
use time::{Duration, OffsetDateTime};
use uuid::Uuid;

use crate::api::Core;
use crate::error::{CoreError, Result};
use crate::store::Store;

/// The sections, in the order the guide shows them.
pub const SECTIONS: [&str; 9] = ["s1", "s2", "s3", "s4", "s5", "s6", "s7", "s8", "s9"];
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

/// Gentle checks on a line being written (the web's FG1, FG4 and FG7):
/// offers only, each dismissible, none blocking a save.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct GentleChecks {
    /// FG1: more than 20 words in a line that is not a note or a letter.
    pub too_long: bool,
    /// FG4: the line with its grading words put more kindly, if it has any.
    pub kinder: Option<String>,
    /// FG7: it names a diagnosis or a medicine, which belongs in the
    /// member's record with its own sharing switch.
    pub names_label: bool,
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

/// One line as the guide shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GuideLine {
    /// The device's id, kept by the server.
    pub id: String,
    /// `s1`..`s9`.
    pub section: String,
    /// `sign`, `move`, `reason`, `note` or `letter`.
    pub kind: String,
    /// The member's words.
    pub body: String,
    /// For a day-modes line: `full`, `steady` or `low`.
    pub mode: Option<String>,
    /// `member`, or `mira_proposed` for a line the member took from Mira.
    pub source: String,
    /// Not affirmed for [`STILL_TRUE_DAYS`]: ask "Still true?".
    pub still_true_due: bool,
    /// Saved here; the server does not have this version yet.
    pub pending_sync: bool,
    /// What it points at: `practice`, `exercise`, `path`, `read`, `habit`
    /// or `record`, with [`GuideLine::link_ref`].
    pub link_type: Option<String>,
    /// The linked thing's id or slug.
    pub link_ref: Option<String>,
    /// For a move in s5: the sign it answers (a live sign only).
    pub pair_id: Option<String>,
}

/// What a line can link to.
pub const LINK_TYPES: [&str; 6] = ["habit", "practice", "exercise", "path", "read", "record"];

/// The section where a move can answer a sign.
pub const PAIRS: &str = "s5";

/// FG5's suggestion: a move that names something it could link to.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LinkCandidate {
    /// `exercise` or `practice` (habits are not native yet).
    pub link_type: String,
    /// The exercise's slug or the pause's id.
    pub link_ref: String,
    /// What it is called (an exercise's title; a pause's id).
    pub label: String,
}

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

/// FG5 (`_shared/guide.ts`, `suggestLink`): an exercise whose title the
/// line names (four letters or more), else a pause it names, else none.
/// `exercises` are (slug, title) in the member's language.
#[must_use]
pub fn suggest_link(body: &str, exercises: &[(String, String)]) -> Option<LinkCandidate> {
    let b = fold(body);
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
    /// Its link's kind, if any.
    #[serde(default)]
    pub link_type: Option<String>,
    /// Its link's reference, if any.
    #[serde(default)]
    pub link_ref: Option<String>,
    /// The sign it answers, if any.
    #[serde(default)]
    pub pair_id: Option<String>,
}

/// One row of the server's `portal_guide_sections`, as read.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerGuideSection {
    /// `s1`..`s9`.
    pub section: String,
    /// Set while Mira may read it.
    pub mira_shared_at: Option<String>,
}

/// A section's switch, as queued: the section and when Mira was let in.
type SectionShare = (String, Option<String>);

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
                    revision > sent AND error IS NULL, link_type, link_ref, pair_id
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
        let at = stamp(now());
        self.conn.execute(
            "INSERT INTO guide_lines (id, section, kind, body, mode, sort_order, source,
               affirmed_at, created_at, updated_at, revision)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?8, ?8, 1)",
            params![id, section, kind, body, mode, sort, source, at],
        )?;
        Ok(id)
    }

    /// Changes a live line; `affirm` restarts its "Still true?" clock.
    fn change_line(&self, id: &str, set: &str, values: &[&dyn rusqlite::ToSql]) -> Result<()> {
        let at = stamp(now());
        let mut all: Vec<&dyn rusqlite::ToSql> = vec![&id, &at];
        all.extend_from_slice(values);
        let n = self.conn.execute(
            &format!(
                "UPDATE guide_lines SET {set}, updated_at = ?2, revision = revision + 1,
                   error = NULL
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
        self.conn.execute(
            "INSERT INTO guide_sections (section, mira_shared_at, revision) VALUES (?1, ?2, 1)
             ON CONFLICT (section) DO UPDATE SET mira_shared_at = excluded.mira_shared_at,
               revision = revision + 1, error = NULL",
            params![section, at],
        )?;
        Ok(())
    }

    fn queued_lines(&self) -> Result<Vec<Queued<GuideLinePush>>> {
        self.conn
            .prepare(
                "SELECT revision, id, section, kind, body, mode, sort_order, source,
                        affirmed_at, created_at, updated_at, archived_at,
                        link_type, link_ref, pair_id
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
                    },
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn queued_sections(&self) -> Result<Vec<Queued<SectionShare>>> {
        self.conn
            .prepare(
                "SELECT revision, section, mira_shared_at FROM guide_sections
                 WHERE revision > sent AND error IS NULL ORDER BY section",
            )?
            .query_map([], |r| {
                Ok(Queued {
                    revision: r.get(0)?,
                    item: (r.get(1)?, r.get(2)?),
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn guide_sent(
        &self,
        table: &str,
        key: &str,
        id: &str,
        revision: i64,
        error: Option<&str>,
    ) -> Result<()> {
        self.conn.execute(
            &format!(
                "UPDATE {table} SET sent = max(sent, ?2),
                   error = CASE WHEN revision = ?2 THEN ?3 ELSE error END
                 WHERE {key} = ?1"
            ),
            params![id, revision, error],
        )?;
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
            tx.execute(
                "INSERT INTO guide_lines (id, section, kind, body, mode, sort_order, source,
                   affirmed_at, created_at, updated_at, link_type, link_ref, pair_id)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)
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
                    pair
                ],
            )?;
        }
        tx.execute(&format!("DELETE FROM guide_sections WHERE NOT {HELD}"), [])?;
        for s in sections {
            if !SECTIONS.contains(&s.section.as_str()) || s.section == HARD_DAY {
                continue;
            }
            tx.execute(
                "INSERT INTO guide_sections (section, mira_shared_at) VALUES (?1, ?2)
                 ON CONFLICT (section) DO NOTHING",
                params![s.section, s.mira_shared_at],
            )?;
        }
        tx.commit()?;
        Ok(())
    }
}

impl Core {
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
    pub fn guide(&self) -> Result<GuideView> {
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
    pub fn add_guide_line(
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
    pub fn edit_guide_line(&self, id: &str, body: &str, kind: &str) -> Result<()> {
        let db = self.db();
        let (section, _, old) = db.live_line(id)?;
        if !section_kinds(&section).contains(&kind) {
            return Err(CoreError::InvalidGuide);
        }
        let body = check_body(body)?;
        if body == old {
            db.change_line(id, "kind = ?3", &[&kind])
        } else {
            db.change_line(
                id,
                "kind = ?3, body = ?4, affirmed_at = ?2",
                &[&kind, &body],
            )
        }
    }

    /// "Still true?" — yes: the line is affirmed today.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a line that is gone.
    pub fn affirm_guide_line(&self, id: &str) -> Result<()> {
        self.db().change_line(id, "affirmed_at = ?2", &[])
    }

    /// Points a line at one thing (`practice`, `exercise`, `path`, `read`,
    /// `habit` or `record`, with its id or slug), or at nothing when both
    /// are `None`. Saved here, synced with the line.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a kind without a reference (or the
    /// other way round), an unknown kind, or a line that is gone.
    pub fn set_guide_line_link(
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
            "link_type = ?3, link_ref = ?4",
            &[&link_type, &link_ref],
        )
    }

    /// Pairs a move in s5 with the sign it answers, or unpairs it.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] unless the line is a live move in s5 and
    /// the sign a live sign in s5.
    pub fn pair_guide_line(&self, id: &str, sign_id: Option<&str>) -> Result<()> {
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
        db.change_line(id, "pair_id = ?3", &[&sign_id])
    }

    /// Removes a line from the guide (archived, as the web does).
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for a line that is gone.
    pub fn remove_guide_line(&self, id: &str) -> Result<()> {
        self.db().change_line(id, "archived_at = ?2", &[])
    }

    /// Lets Mira read a section, or stops her. Never the hard-day card.
    ///
    /// # Errors
    /// [`CoreError::InvalidGuide`] for `s6` or an unknown section.
    pub fn set_guide_section_shared(&self, section: &str, shared: bool) -> Result<()> {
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
            let sent = self.with_renewal(session, |t| self.remote.push_guide_line(t, &q.item))?;
            let id = q.item.id.clone();
            self.db()
                .guide_sent("guide_lines", "id", &id, q.revision, sent.as_deref())?;
        }
        let sections = self.db().queued_sections()?;
        for q in sections {
            let (section, shared_at) = &q.item;
            let sent = self.with_renewal(session, |t| {
                self.remote
                    .push_guide_section(t, section, shared_at.as_deref())
            })?;
            self.db().guide_sent(
                "guide_sections",
                "section",
                section,
                q.revision,
                sent.as_deref(),
            )?;
        }
        let (lines, sections) = match self.remote.fetch_guide(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                self.remote.fetch_guide(&session.access_token)
            }
            other => other,
        }?;
        self.db().apply_guide(&lines, &sections)
    }

    /// Runs one push, renewing the session once. `Ok(None)` when it went
    /// through, `Ok(Some(code))` when the server refused it.
    pub(crate) fn with_renewal(
        &self,
        session: &mut crate::remote::Session,
        push: impl Fn(&str) -> Result<()>,
    ) -> Result<Option<String>> {
        let sent = match push(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                push(&session.access_token)
            }
            other => other,
        };
        match sent {
            Ok(()) => Ok(None),
            Err(CoreError::Rejected(code)) => Ok(Some(code)),
            Err(e) => Err(e),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_move_names_what_it_could_link_to() {
        let ex = vec![("box-breath".to_owned(), "Box breathing".to_owned())];
        let c = suggest_link("Some box breathing before bed", &ex).unwrap();
        assert_eq!(
            (c.link_type.as_str(), c.link_ref.as_str()),
            ("exercise", "box-breath")
        );
        let c = suggest_link("Je respire lentement", &[]).unwrap();
        assert_eq!(c.link_ref, "breathe");
        assert_eq!(suggest_link("Call my sister", &ex), None);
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
            link_type: Some("practice".into()),
            link_ref: Some("breathe".into()),
            pair_id: None,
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
            link_type: None,
            link_ref: None,
            pair_id: None,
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
                },
                ServerGuideSection {
                    section: "s6".into(),
                    mira_shared_at: Some("2026-11-01T00:00:00Z".into()),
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
