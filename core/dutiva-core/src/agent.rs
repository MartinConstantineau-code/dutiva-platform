//! How much the assistant may do, chosen by the person (ADR-0034).
//!
//! The rules live here, so every client keeps them the same way:
//!
//! - **The level** is the person's, per app (each product has its own
//!   vault): `off` (no assistant), `suggest` (answers and drafts when
//!   asked, the default) or `prepare` (it also works unasked and queues
//!   what it prepares as proposals). Until the person chooses, the level
//!   is `suggest` and [`AgentSettings::chosen`] is false.
//! - **Acting on its own** is opened per kind of action, on top of
//!   `prepare`: a proposal of a kind the person allowed is applied by the
//!   rule as soon as it is made, logged and undoable like any other, at
//!   most [`AgentSettings::daily_max`] a day for each kind.
//! - **Every kind has a ceiling** no setting lifts ([`ceiling`]): reading,
//!   organizing, reminding and drafting may act; changing what others
//!   see, reaching another person and anything about money only prepare;
//!   a verdict stays a suggestion. A crisis turn is not an action: the
//!   crisis rule answers it at every level (`safety.rs`).
//! - **A proposal is a record.** It says what applying it does, what it
//!   touches, where it came from and when it expires
//!   ([`PROPOSAL_DAYS`]). Approving applies it through the product's own
//!   rules, which check it again; declining or letting it expire changes
//!   nothing. A declined proposal is not made again.
//! - **The log** is every decided proposal, newest first: what was done,
//!   by the person or by the rule, and undo while the change can still be
//!   taken back.
//! - **Pausing** stops new runs and acting on its own until turned back on;
//!   what is already proposed stays, for the person to decide.
//!
//! What each product proposes is its own module's (Library's, below, in
//! `shelf.rs`'s terms); this file holds the scheme.

use rusqlite::{OptionalExtension, params};
use serde_json::Value;
#[cfg(feature = "shelf")]
use serde_json::json;
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;
use uuid::Uuid;

use crate::api::Core;
use crate::error::{CoreError, Result};

/// The levels a person chooses from, in order.
pub const LEVELS: [&str; 3] = ["off", "suggest", "prepare"];
/// The kinds of action, from the least to the most consequential.
pub const KINDS: [&str; 8] = [
    "read", "organize", "remind", "draft", "record", "send", "money", "verdict",
];
/// How long a proposal waits for the person before it expires.
pub const PROPOSAL_DAYS: i64 = 7;
/// How many actions of one kind may run on their own in a day, unless the
/// person sets fewer.
pub const DAILY_MAX: u32 = 25;
/// The most the person can set [`AgentSettings::daily_max`] to.
pub const DAILY_MAX_LIMIT: u32 = 200;
/// How many log entries [`Core::agent_log`] returns at most.
pub const LOG_MAX: u32 = 500;

const META_LEVEL: &str = "agent.level";
const META_PAUSED: &str = "agent.paused";
const META_ACT: &str = "agent.act";
const META_DAILY: &str = "agent.daily_max";

fn rejected(code: &str) -> CoreError {
    CoreError::Rejected(code.into())
}

/// How far the assistant may go: the person's level, and `act` for a
/// kind they let run on its own.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Level {
    /// No assistant.
    Off,
    /// Answers and drafts when asked.
    Suggest,
    /// Works unasked; what it prepares waits for the person.
    Prepare,
    /// Applies what it prepares, logged and undoable.
    Act,
}

impl Level {
    fn parse(s: &str) -> Option<Self> {
        match s {
            "off" => Some(Self::Off),
            "suggest" => Some(Self::Suggest),
            "prepare" => Some(Self::Prepare),
            _ => None,
        }
    }

    /// Its name, as stored and as the apps word it.
    #[must_use]
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Off => "off",
            Self::Suggest => "suggest",
            Self::Prepare => "prepare",
            Self::Act => "act",
        }
    }
}

/// The highest a kind of action may go, whatever the person chose
/// (ADR-0034, decision 2). `None` for a name that is not a kind.
#[must_use]
pub fn ceiling(kind: &str) -> Option<Level> {
    match kind {
        "read" | "organize" | "remind" | "draft" => Some(Level::Act),
        "record" | "send" | "money" => Some(Level::Prepare),
        "verdict" => Some(Level::Suggest),
        _ => None,
    }
}

fn checked_kind(kind: &str) -> Result<&str> {
    ceiling(kind)
        .map(|_| kind)
        .ok_or_else(|| rejected("unknown_kind"))
}

/// The person's choices, as the settings screen shows them.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentSettings {
    /// `off`, `suggest` or `prepare`.
    pub level: String,
    /// Whether the person has chosen (the first-use question is asked once).
    pub chosen: bool,
    /// Paused: no runs and nothing acts on its own until turned back on.
    pub paused: bool,
    /// The kinds allowed to run on their own, in [`KINDS`] order.
    pub act: Vec<String>,
    /// How many actions of one kind may run on their own in a day.
    pub daily_max: u32,
}

/// One proposal, pending or decided.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentProposal {
    /// Its id.
    pub id: String,
    /// One of [`KINDS`].
    pub kind: String,
    /// What it does, a code the app words (`shelf.trash_duplicate`).
    pub action: String,
    /// The ids it touches.
    pub subject: Vec<String>,
    /// The names the app words it with, in the action's order.
    pub args: Vec<String>,
    /// What it was made from (the ids it read).
    pub sources: Vec<String>,
    /// `pending`, `done`, `declined`, `expired`, `withdrawn`, `undone` or
    /// `failed`.
    pub state: String,
    /// `person` or `rule`, once decided by one.
    pub decided_by: Option<String>,
    /// Why applying or undoing it failed, a code.
    pub error: Option<String>,
    /// When it was made.
    pub created_at: String,
    /// When it expires unless decided.
    pub expires_at: String,
    /// When it was decided.
    pub decided_at: Option<String>,
    /// Done and can still be taken back.
    pub undoable: bool,
}

/// What one run did.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct AgentRun {
    /// Proposals made and left for the person.
    pub proposed: u32,
    /// Proposals made and applied by the rule.
    pub done: u32,
    /// Pending proposals that expired.
    pub expired: u32,
}

/// What a product proposes; [`Core::agent_run`] keeps it, or applies it
/// when its kind may act.
#[derive(Debug, Clone, PartialEq)]
pub(crate) struct Candidate {
    pub kind: &'static str,
    pub action: &'static str,
    /// What it is about: no second proposal is made while one with the
    /// same key is pending, done or was declined.
    pub dedupe: String,
    pub subject: Vec<String>,
    pub args: Vec<String>,
    pub payload: Value,
    pub sources: Vec<String>,
}

fn rfc(t: OffsetDateTime) -> String {
    t.format(&Rfc3339).unwrap_or_default()
}

fn list(v: &str) -> Vec<String> {
    serde_json::from_str(v).unwrap_or_default()
}

impl Core {
    /// The person's choices.
    ///
    /// # Errors
    /// A store failure.
    pub fn agent_settings(&self) -> Result<AgentSettings> {
        let db = self.db();
        let level = db.meta_get(META_LEVEL)?;
        let paused = db.meta_get(META_PAUSED)?.is_some_and(|v| v == "1");
        let act: Vec<String> = db.meta_get(META_ACT)?.map_or_default(|v| list(&v));
        let daily_max = db
            .meta_get(META_DAILY)?
            .and_then(|v| v.parse().ok())
            .unwrap_or(DAILY_MAX);
        Ok(AgentSettings {
            chosen: level.is_some(),
            level: level.unwrap_or_else(|| "suggest".into()),
            paused,
            act: KINDS
                .iter()
                .filter(|k| act.iter().any(|a| a == *k))
                .map(|k| (*k).to_owned())
                .collect(),
            daily_max,
        })
    }

    /// Sets the level. Leaving `prepare` withdraws what is pending: the
    /// person no longer wants the assistant working unasked.
    ///
    /// # Errors
    /// `Rejected("unknown_level")`; a store failure.
    pub fn agent_set_level(&self, level: &str) -> Result<AgentSettings> {
        let parsed = Level::parse(level).ok_or_else(|| rejected("unknown_level"))?;
        {
            let db = self.db();
            db.meta_set(META_LEVEL, Some(parsed.as_str()))?;
            if parsed < Level::Prepare {
                db.conn.execute(
                    "UPDATE agent_proposals SET state = 'withdrawn', decided_at = ?1 \
                     WHERE state = 'pending'",
                    [crate::api::now_rfc3339()],
                )?;
            }
        }
        self.agent_settings()
    }

    /// Pauses the assistant (no runs, nothing acts on its own), or picks
    /// up again.
    ///
    /// # Errors
    /// A store failure.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings> {
        self.db()
            .meta_set(META_PAUSED, if paused { Some("1") } else { None })?;
        self.agent_settings()
    }

    /// Lets a kind of action run on its own, or stops it.
    ///
    /// # Errors
    /// `Rejected`: `unknown_kind`; `above_ceiling` for a kind that may never
    /// act (record, send, money, verdict).
    pub fn agent_set_act(&self, kind: &str, on: bool) -> Result<AgentSettings> {
        let kind = checked_kind(kind)?;
        if on && ceiling(kind) != Some(Level::Act) {
            return Err(rejected("above_ceiling"));
        }
        let mut act = self.agent_settings()?.act;
        act.retain(|k| k != kind);
        if on {
            act.push(kind.to_owned());
        }
        self.db().meta_set(
            META_ACT,
            Some(&serde_json::to_string(&act).unwrap_or_default()),
        )?;
        self.agent_settings()
    }

    /// How many actions of one kind may run on their own in a day.
    ///
    /// # Errors
    /// `Rejected("out_of_range")` above [`DAILY_MAX_LIMIT`].
    pub fn agent_set_daily_max(&self, max: u32) -> Result<AgentSettings> {
        if max > DAILY_MAX_LIMIT {
            return Err(rejected("out_of_range"));
        }
        self.db().meta_set(META_DAILY, Some(&max.to_string()))?;
        self.agent_settings()
    }

    /// How far a kind may go now: the person's level, `act` where they
    /// allowed it, never above the kind's ceiling; `suggest` at most while
    /// paused.
    ///
    /// # Errors
    /// `Rejected("unknown_kind")`; a store failure.
    pub fn agent_effective(&self, kind: &str) -> Result<Level> {
        let kind = checked_kind(kind)?;
        let s = self.agent_settings()?;
        let level = Level::parse(&s.level).unwrap_or(Level::Suggest);
        let wanted = if s.paused {
            level.min(Level::Suggest)
        } else if level == Level::Prepare && s.act.iter().any(|k| k == kind) {
            Level::Act
        } else {
            level
        };
        Ok(wanted.min(ceiling(kind).unwrap_or(Level::Suggest)))
    }

    /// Works through what this product's assistant can prepare: expires
    /// what waited too long, makes the proposals it finds, and applies
    /// those whose kind may act (within the day's limit). Does nothing
    /// below `prepare` or while paused.
    ///
    /// # Errors
    /// A store failure; a product's own refusal while looking.
    pub fn agent_run(&self) -> Result<AgentRun> {
        self.agent_run_at(OffsetDateTime::now_utc())
    }

    /// Looks now, because the person asked ("Look now"): at `suggest` or
    /// above, or while paused, makes the proposals it finds and leaves
    /// every one for the person; nothing acts on its own. Does nothing at
    /// `off`.
    ///
    /// # Errors
    /// As [`Core::agent_run`].
    pub fn agent_ask(&self) -> Result<AgentRun> {
        self.agent_look(OffsetDateTime::now_utc(), true)
    }

    pub(crate) fn agent_run_at(&self, now: OffsetDateTime) -> Result<AgentRun> {
        self.agent_look(now, false)
    }

    fn agent_look(&self, now: OffsetDateTime, asked: bool) -> Result<AgentRun> {
        let mut run = AgentRun {
            expired: self.agent_expire(now)?,
            ..AgentRun::default()
        };
        let s = self.agent_settings()?;
        let level = Level::parse(&s.level).unwrap_or(Level::Suggest);
        let looks = if asked {
            level >= Level::Suggest
        } else {
            !s.paused && level == Level::Prepare
        };
        if !looks {
            return Ok(run);
        }
        for c in self.agent_candidates()? {
            let effective = self.agent_effective(c.kind)?;
            // Asked, a kind may be proposed up to its ceiling; unasked,
            // only where the person's level reaches `prepare`.
            let proposes = if asked {
                ceiling(c.kind).is_some_and(|k| k >= Level::Prepare)
            } else {
                effective >= Level::Prepare
            };
            if !proposes || self.agent_known(&c.dedupe)? {
                continue;
            }
            let id = self.agent_keep(&c, now)?;
            if !asked
                && effective == Level::Act
                && self.agent_done_today(c.kind, now)? < s.daily_max
            {
                let p = self.agent_apply(&id, "rule", now)?;
                if p.state == "done" {
                    run.done += 1;
                    continue;
                }
            }
            run.proposed += 1;
        }
        Ok(run)
    }

    /// What waits for the person, oldest first.
    ///
    /// # Errors
    /// A store failure.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>> {
        self.agent_expire(OffsetDateTime::now_utc())?;
        self.agent_rows("WHERE state = 'pending' ORDER BY created_at, id", u32::MAX)
    }

    /// What became of every decided proposal, newest first: the log.
    ///
    /// # Errors
    /// A store failure.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>> {
        self.agent_rows(
            "WHERE state != 'pending' ORDER BY decided_at DESC, created_at DESC, id",
            limit.min(LOG_MAX),
        )
    }

    /// Applies a pending proposal, as the person.
    ///
    /// # Errors
    /// `Rejected`: `not_found`, `not_pending` (decided or expired).
    pub fn agent_approve(&self, id: &str) -> Result<AgentProposal> {
        self.agent_expire(OffsetDateTime::now_utc())?;
        self.agent_apply(id, "person", OffsetDateTime::now_utc())
    }

    /// Declines a pending proposal: nothing changes, and it isn't made again.
    ///
    /// # Errors
    /// `Rejected`: `not_found`, `not_pending`.
    pub fn agent_decline(&self, id: &str) -> Result<AgentProposal> {
        self.agent_pending_only(id)?;
        self.db().conn.execute(
            "UPDATE agent_proposals SET state = 'declined', decided_by = 'person', \
             decided_at = ?2 WHERE id = ?1",
            params![id, crate::api::now_rfc3339()],
        )?;
        self.agent_one(id)
    }

    /// Takes back what a proposal did, while that can still be done.
    ///
    /// # Errors
    /// `Rejected`: `not_found`, `not_done`, `cannot_undo` (the change can no
    /// longer be taken back).
    pub fn agent_undo(&self, id: &str) -> Result<AgentProposal> {
        let (state, action, undo) = self.agent_row_parts(id)?;
        if state != "done" {
            return Err(rejected("not_done"));
        }
        let undo: Value = serde_json::from_str(&undo.unwrap_or_default()).unwrap_or(Value::Null);
        if !self.agent_can_undo(&action, &undo)? {
            return Err(rejected("cannot_undo"));
        }
        self.agent_take_back(&action, &undo)?;
        self.db().conn.execute(
            "UPDATE agent_proposals SET state = 'undone', decided_at = ?2 WHERE id = ?1",
            params![id, crate::api::now_rfc3339()],
        )?;
        self.agent_one(id)
    }

    // ── the record ────────────────────────────────────────────────────

    fn agent_expire(&self, now: OffsetDateTime) -> Result<u32> {
        let n = self.db().conn.execute(
            "UPDATE agent_proposals SET state = 'expired', decided_at = expires_at \
             WHERE state = 'pending' AND expires_at <= ?1",
            [rfc(now)],
        )?;
        Ok(u32::try_from(n).unwrap_or(u32::MAX))
    }

    fn agent_known(&self, dedupe: &str) -> Result<bool> {
        Ok(self.db().conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM agent_proposals WHERE dedupe = ?1 \
             AND state IN ('pending', 'done', 'declined', 'undone'))",
            [dedupe],
            |r| r.get(0),
        )?)
    }

    fn agent_keep(&self, c: &Candidate, now: OffsetDateTime) -> Result<String> {
        let id = Uuid::new_v4().to_string();
        let enc = |v: &Vec<String>| serde_json::to_string(v).unwrap_or_else(|_| "[]".into());
        self.db().conn.execute(
            "INSERT INTO agent_proposals (id, kind, action, dedupe, subject, args, payload, \
             sources, state, created_at, expires_at) \
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 'pending', ?9, ?10)",
            params![
                id,
                c.kind,
                c.action,
                c.dedupe,
                enc(&c.subject),
                enc(&c.args),
                c.payload.to_string(),
                enc(&c.sources),
                rfc(now),
                rfc(now + time::Duration::days(PROPOSAL_DAYS)),
            ],
        )?;
        Ok(id)
    }

    fn agent_done_today(&self, kind: &str, now: OffsetDateTime) -> Result<u32> {
        let day = rfc(now.replace_time(time::Time::MIDNIGHT));
        let n: i64 = self.db().conn.query_row(
            "SELECT count(*) FROM agent_proposals WHERE kind = ?1 AND decided_by = 'rule' \
             AND state IN ('done', 'undone') AND decided_at >= ?2",
            params![kind, day],
            |r| r.get(0),
        )?;
        Ok(u32::try_from(n).unwrap_or(u32::MAX))
    }

    fn agent_pending_only(&self, id: &str) -> Result<()> {
        let (state, _, _) = self.agent_row_parts(id)?;
        if state == "pending" {
            Ok(())
        } else {
            Err(rejected("not_pending"))
        }
    }

    fn agent_row_parts(&self, id: &str) -> Result<(String, String, Option<String>)> {
        self.db()
            .conn
            .query_row(
                "SELECT state, action, undo FROM agent_proposals WHERE id = ?1",
                [id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?
            .ok_or_else(|| rejected("not_found"))
    }

    /// Applies a pending proposal; a refusal from the product's rules is
    /// kept on the proposal (`failed`), not returned.
    fn agent_apply(&self, id: &str, by: &str, now: OffsetDateTime) -> Result<AgentProposal> {
        self.agent_pending_only(id)?;
        let (action, payload): (String, String) = self.db().conn.query_row(
            "SELECT action, payload FROM agent_proposals WHERE id = ?1",
            [id],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        let payload: Value = serde_json::from_str(&payload).unwrap_or(Value::Null);
        let (state, undo, error) = match self.agent_do(&action, &payload) {
            Ok(undo) => ("done", Some(undo.to_string()), None),
            Err(CoreError::Rejected(code) | CoreError::InvalidShelf(code)) => {
                ("failed", None, Some(code))
            }
            Err(e) => return Err(e),
        };
        self.db().conn.execute(
            "UPDATE agent_proposals SET state = ?2, decided_by = ?3, decided_at = ?4, \
             undo = ?5, error = ?6 WHERE id = ?1",
            params![id, state, by, rfc(now), undo, error],
        )?;
        self.agent_one(id)
    }

    fn agent_one(&self, id: &str) -> Result<AgentProposal> {
        let ids: Vec<String> = vec![id.to_owned()];
        let rows = self.agent_rows_by("WHERE id = ?1", &ids[0])?;
        rows.into_iter().next().ok_or_else(|| rejected("not_found"))
    }

    fn agent_rows(&self, tail: &str, limit: u32) -> Result<Vec<AgentProposal>> {
        let raw = self.agent_raw(&format!("{tail} LIMIT {limit}"), None)?;
        self.agent_finish(raw)
    }

    fn agent_rows_by(&self, tail: &str, id: &str) -> Result<Vec<AgentProposal>> {
        let raw = self.agent_raw(tail, Some(id))?;
        self.agent_finish(raw)
    }

    #[allow(clippy::type_complexity)]
    fn agent_raw(
        &self,
        tail: &str,
        arg: Option<&str>,
    ) -> Result<Vec<(AgentProposal, Option<String>)>> {
        let db = self.db();
        let mut stmt = db.conn.prepare(&format!(
            "SELECT id, kind, action, subject, args, sources, state, decided_by, error, \
             created_at, expires_at, decided_at, undo FROM agent_proposals {tail}"
        ))?;
        let map = |r: &rusqlite::Row<'_>| {
            Ok((
                AgentProposal {
                    id: r.get(0)?,
                    kind: r.get(1)?,
                    action: r.get(2)?,
                    subject: list(&r.get::<_, String>(3)?),
                    args: list(&r.get::<_, String>(4)?),
                    sources: list(&r.get::<_, String>(5)?),
                    state: r.get(6)?,
                    decided_by: r.get(7)?,
                    error: r.get(8)?,
                    created_at: r.get(9)?,
                    expires_at: r.get(10)?,
                    decided_at: r.get(11)?,
                    undoable: false,
                },
                r.get::<_, Option<String>>(12)?,
            ))
        };
        let rows = match arg {
            Some(a) => stmt.query_map([a], map)?.collect::<rusqlite::Result<_>>()?,
            None => stmt.query_map([], map)?.collect::<rusqlite::Result<_>>()?,
        };
        Ok(rows)
    }

    fn agent_finish(
        &self,
        raw: Vec<(AgentProposal, Option<String>)>,
    ) -> Result<Vec<AgentProposal>> {
        raw.into_iter()
            .map(|(mut p, undo)| {
                if p.state == "done" {
                    let undo: Value =
                        serde_json::from_str(&undo.unwrap_or_default()).unwrap_or(Value::Null);
                    p.undoable = self.agent_can_undo(&p.action, &undo)?;
                }
                Ok(p)
            })
            .collect()
    }

    // ── what each product proposes ────────────────────────────────────

    /// This product's candidates. Library's are its shelf's (below); the
    /// other products propose nothing yet (ADR-0034, build order).
    #[cfg_attr(
        not(feature = "shelf"),
        allow(clippy::unused_self, clippy::unnecessary_wraps)
    )]
    fn agent_candidates(&self) -> Result<Vec<Candidate>> {
        #[cfg(feature = "shelf")]
        if self.shelf_product().is_ok() {
            return self.shelf_candidates();
        }
        Ok(Vec::new())
    }

    /// Applies an action; returns how to take it back.
    #[cfg_attr(
        not(feature = "shelf"),
        allow(clippy::unused_self, clippy::unnecessary_wraps)
    )]
    fn agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        match action {
            #[cfg(feature = "shelf")]
            a if a.starts_with("shelf.") => self.shelf_agent_do(a, payload),
            _ => {
                let _ = payload;
                Err(rejected("unknown_action"))
            }
        }
    }

    #[cfg_attr(
        not(feature = "shelf"),
        allow(clippy::unused_self, clippy::unnecessary_wraps)
    )]
    fn agent_can_undo(&self, action: &str, undo: &Value) -> Result<bool> {
        match action {
            #[cfg(feature = "shelf")]
            a if a.starts_with("shelf.") => self.shelf_agent_can_undo(a, undo),
            _ => {
                let _ = undo;
                Ok(false)
            }
        }
    }

    #[cfg_attr(
        not(feature = "shelf"),
        allow(clippy::unused_self, clippy::unnecessary_wraps)
    )]
    fn agent_take_back(&self, action: &str, undo: &Value) -> Result<()> {
        match action {
            #[cfg(feature = "shelf")]
            a if a.starts_with("shelf.") => self.shelf_agent_undo(a, undo),
            _ => {
                let _ = undo;
                Err(rejected("cannot_undo"))
            }
        }
    }
}

// ── Library ──────────────────────────────────────────────────────────

/// Library: a copy of a file already kept, moved to Recently deleted.
pub const SHELF_TRASH_DUPLICATE: &str = "shelf.trash_duplicate";
/// Library: the items by one author, gathered in a collection named for them.
pub const SHELF_COLLECT_AUTHOR: &str = "shelf.collect_author";
/// How many items by one author (none in a collection of that name yet)
/// make Library propose their collection.
pub const AUTHOR_MIN: usize = 3;

#[cfg(feature = "shelf")]
impl Core {
    /// Library's proposals, both `organize`:
    ///
    /// - **Exact copies.** Two live items whose original files have the
    ///   same BLAKE3 hash (`shelf@2` keeps it): the copy is moved to
    ///   Recently deleted, where it can be brought back for 30 days. Only
    ///   a copy that holds nothing of its own (no tags, notes, collection
    ///   or place left off) is proposed; the one kept is the one with the
    ///   most of these, then the oldest.
    /// - **An author's items.** [`AUTHOR_MIN`] or more live items by the
    ///   same author (the same words, case aside), with no collection of
    ///   that name: a collection named for the author, holding them.
    fn shelf_candidates(&self) -> Result<Vec<Candidate>> {
        use std::collections::BTreeMap;
        let items = self.shelf_items(&crate::shelf::ShelfFilter::default())?;
        let mut out = Vec::new();

        let mut by_hash: BTreeMap<[u8; 32], Vec<&crate::shelf::ShelfItem>> = BTreeMap::new();
        for item in items.iter().filter(|i| i.format >= 2) {
            if let Ok(m) = self.manifest(&item.id) {
                by_hash.entry(m.original_hash).or_default().push(item);
            }
        }
        let care = |i: &crate::shelf::ShelfItem| {
            usize::from(!i.tags.is_empty())
                + usize::from(!i.notes.trim().is_empty())
                + i.collections.len()
                + usize::from(i.left_off.is_some())
        };
        for (hash, mut group) in by_hash {
            if group.len() < 2 {
                continue;
            }
            group.sort_by(|a, b| {
                care(b)
                    .cmp(&care(a))
                    .then_with(|| a.added_at.cmp(&b.added_at))
                    .then_with(|| a.id.cmp(&b.id))
            });
            let keep = group[0];
            for copy in &group[1..] {
                if care(copy) > 0 {
                    continue;
                }
                out.push(Candidate {
                    kind: "organize",
                    action: SHELF_TRASH_DUPLICATE,
                    dedupe: format!("shelf.dup:{}:{}", crate::shelf::hex(&hash), copy.id),
                    subject: vec![copy.id.clone(), keep.id.clone()],
                    args: vec![copy.title.clone(), keep.title.clone()],
                    payload: json!({ "trash": copy.id, "keep": keep.id }),
                    sources: vec![copy.id.clone(), keep.id.clone()],
                });
            }
        }

        let names: Vec<String> = self
            .shelf_collections()?
            .into_iter()
            .map(|c| c.name.to_lowercase())
            .collect();
        let mut by_author: BTreeMap<String, (String, Vec<String>)> = BTreeMap::new();
        for item in &items {
            let Some(author) = item.author.as_deref() else {
                continue;
            };
            let author = author.split_whitespace().collect::<Vec<_>>().join(" ");
            if author.is_empty() || author.chars().count() > crate::shelf::MAX_COLLECTION {
                continue;
            }
            let e = by_author
                .entry(author.to_lowercase())
                .or_insert_with(|| (author.clone(), Vec::new()));
            e.1.push(item.id.clone());
        }
        for (key, (name, ids)) in by_author {
            if ids.len() < AUTHOR_MIN || names.contains(&key) {
                continue;
            }
            out.push(Candidate {
                kind: "organize",
                action: SHELF_COLLECT_AUTHOR,
                dedupe: format!("shelf.author:{key}"),
                subject: ids.clone(),
                args: vec![name.clone(), ids.len().to_string()],
                payload: json!({ "name": name, "items": ids }),
                sources: ids,
            });
        }
        Ok(out)
    }

    fn shelf_agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        let s = |k: &str| payload[k].as_str().unwrap_or_default().to_owned();
        match action {
            SHELF_TRASH_DUPLICATE => {
                let (trash, keep) = (s("trash"), s("keep"));
                // Checked again: both still here, still the same file, and
                // the copy still holds nothing of its own.
                let copy = self
                    .shelf_item(&trash)?
                    .filter(|i| i.deleted_at.is_none())
                    .ok_or_else(|| rejected("gone"))?;
                let kept = self
                    .shelf_item(&keep)?
                    .filter(|i| i.deleted_at.is_none())
                    .ok_or_else(|| rejected("gone"))?;
                let same = self.manifest(&copy.id)?.original_hash
                    == self.manifest(&kept.id)?.original_hash;
                let bare = copy.tags.is_empty()
                    && copy.notes.trim().is_empty()
                    && copy.collections.is_empty()
                    && copy.left_off.is_none();
                if !same || !bare {
                    return Err(rejected("changed"));
                }
                self.shelf_delete(&trash)?;
                Ok(json!({ "restore": trash }))
            }
            SHELF_COLLECT_AUTHOR => {
                let name = s("name");
                let ids: Vec<String> = payload["items"].as_array().map_or_default(|a| {
                    a.iter()
                        .filter_map(|v| v.as_str().map(str::to_owned))
                        .collect()
                });
                let live: Vec<String> = ids
                    .into_iter()
                    .filter(|id| {
                        self.shelf_item(id)
                            .ok()
                            .flatten()
                            .is_some_and(|i| i.deleted_at.is_none())
                    })
                    .collect();
                if live.len() < AUTHOR_MIN {
                    return Err(rejected("changed"));
                }
                let c = self.shelf_save_collection(None, &name)?;
                for id in &live {
                    self.shelf_set_in_collection(id, &c.id, true)?;
                }
                Ok(json!({ "collection": c.id }))
            }
            _ => Err(rejected("unknown_action")),
        }
    }

    fn shelf_agent_can_undo(&self, action: &str, undo: &Value) -> Result<bool> {
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        Ok(match action {
            SHELF_TRASH_DUPLICATE => self
                .shelf_item(&s("restore"))?
                .is_some_and(|i| i.deleted_at.is_some()),
            SHELF_COLLECT_AUTHOR => {
                let id = s("collection");
                self.shelf_collections()?.iter().any(|c| c.id == id)
            }
            _ => false,
        })
    }

    fn shelf_agent_undo(&self, action: &str, undo: &Value) -> Result<()> {
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        match action {
            SHELF_TRASH_DUPLICATE => self.shelf_restore(&s("restore")),
            SHELF_COLLECT_AUTHOR => self.shelf_delete_collection(&s("collection")),
            _ => Err(rejected("cannot_undo")),
        }
    }
}

#[cfg(all(test, feature = "shelf"))]
mod tests {
    use super::*;
    use crate::shelf::{SNIFF_LEN, ShelfEdit};
    use crate::store::Store;

    fn library() -> Core {
        Core::library_with(Store::open_in_memory(&[1; 32]).unwrap(), &[9; 32]).unwrap()
    }

    /// Keeps `bytes` as the app would (the chunks it would write are
    /// dropped: these tests never read an item back).
    fn keep(core: &Core, name: &str, bytes: &[u8]) -> String {
        let im = core
            .shelf_import_begin(
                name,
                bytes.len() as u64,
                &bytes[..bytes.len().min(SNIFF_LEN)],
            )
            .unwrap();
        for (i, slice) in bytes.chunks(1 << 20).enumerate() {
            core.shelf_import_chunk(&im.id, u32::try_from(i).unwrap(), slice)
                .unwrap();
        }
        core.shelf_import_flush(&im.id).unwrap();
        core.shelf_import_finish(&im.id).unwrap().id
    }

    fn text(n: u8) -> Vec<u8> {
        format!("Notes, page {n}.\n").repeat(40).into_bytes()
    }

    /// Edits an item's own fields, keeping the rest.
    fn edit(core: &Core, id: &str, f: impl FnOnce(&mut ShelfEdit)) {
        let i = core.shelf_item(id).unwrap().unwrap();
        let mut e = ShelfEdit {
            title: i.title,
            tags: i.tags,
            notes: i.notes,
            author: i.author,
        };
        f(&mut e);
        core.shelf_update(id, e).unwrap();
    }

    fn by(core: &Core, id: &str, author: &str) {
        edit(core, id, |e| e.author = Some(author.into()));
    }

    #[test]
    fn until_chosen_it_suggests_and_nothing_runs() {
        let core = library();
        let s = core.agent_settings().unwrap();
        assert_eq!(
            (s.level.as_str(), s.chosen, s.paused),
            ("suggest", false, false)
        );
        assert_eq!(s.act, Vec::<String>::new());
        keep(&core, "a.txt", &text(1));
        keep(&core, "a copy.txt", &text(1));
        assert_eq!(core.agent_run().unwrap(), AgentRun::default());
        assert_eq!(core.agent_proposals().unwrap(), Vec::new());
    }

    #[test]
    fn asked_it_proposes_at_suggest_and_never_acts_and_off_means_off() {
        let core = library();
        keep(&core, "m.txt", &text(30));
        keep(&core, "n.txt", &text(30));
        core.agent_set_act("organize", true).unwrap();
        // Not chosen yet: `suggest`. Unasked, nothing; asked, a proposal.
        assert_eq!(core.agent_run().unwrap().proposed, 0);
        let run = core.agent_ask().unwrap();
        assert_eq!((run.proposed, run.done), (1, 0));
        // Off: asking does nothing either.
        core.agent_set_level("off").unwrap();
        assert_eq!(core.agent_proposals().unwrap(), Vec::new());
        assert_eq!(core.agent_ask().unwrap(), AgentRun::default());
    }

    #[test]
    fn ceilings_hold_whatever_the_person_sets() {
        let core = library();
        core.agent_set_level("prepare").unwrap();
        for kind in ["record", "send", "money", "verdict"] {
            assert!(matches!(
                core.agent_set_act(kind, true),
                Err(CoreError::Rejected(c)) if c == "above_ceiling"
            ));
        }
        assert_eq!(core.agent_effective("verdict").unwrap(), Level::Suggest);
        assert_eq!(core.agent_effective("money").unwrap(), Level::Prepare);
        assert_eq!(core.agent_effective("organize").unwrap(), Level::Prepare);
        core.agent_set_act("organize", true).unwrap();
        assert_eq!(core.agent_effective("organize").unwrap(), Level::Act);
        // Paused: at most a suggestion, for every kind.
        core.agent_set_paused(true).unwrap();
        assert_eq!(core.agent_effective("organize").unwrap(), Level::Suggest);
        assert!(matches!(
            core.agent_set_level("act"),
            Err(CoreError::Rejected(c)) if c == "unknown_level"
        ));
        assert!(matches!(
            core.agent_effective("launch"),
            Err(CoreError::Rejected(c)) if c == "unknown_kind"
        ));
    }

    #[test]
    fn a_bare_copy_is_proposed_and_approving_moves_it_to_recently_deleted() {
        let core = library();
        core.agent_set_level("prepare").unwrap();
        let first = keep(&core, "report.txt", &text(1));
        let copy = keep(&core, "report (1).txt", &text(1));
        keep(&core, "other.txt", &text(2));
        let run = core.agent_run().unwrap();
        assert_eq!((run.proposed, run.done), (1, 0));
        let p = &core.agent_proposals().unwrap()[0];
        assert_eq!(
            (p.kind.as_str(), p.action.as_str()),
            ("organize", SHELF_TRASH_DUPLICATE)
        );
        assert_eq!(p.subject, vec![copy.clone(), first.clone()]);
        // Nothing changed before the person approves.
        assert!(
            core.shelf_item(&copy)
                .unwrap()
                .unwrap()
                .deleted_at
                .is_none()
        );
        let done = core.agent_approve(&p.id).unwrap();
        assert_eq!(
            (done.state.as_str(), done.decided_by.as_deref()),
            ("done", Some("person"))
        );
        assert!(done.undoable);
        assert!(
            core.shelf_item(&copy)
                .unwrap()
                .unwrap()
                .deleted_at
                .is_some()
        );
        // Undo brings it back; then it is not proposed again.
        let back = core.agent_undo(&done.id).unwrap();
        assert_eq!(back.state, "undone");
        assert!(
            core.shelf_item(&copy)
                .unwrap()
                .unwrap()
                .deleted_at
                .is_none()
        );
        assert_eq!(core.agent_run().unwrap().proposed, 0);
    }

    #[test]
    fn a_copy_with_something_of_its_own_is_left_alone() {
        let core = library();
        core.agent_set_level("prepare").unwrap();
        keep(&core, "a.txt", &text(3));
        let copy = keep(&core, "b.txt", &text(3));
        edit(&core, &copy, |e| e.notes = "my margin notes".into());
        // The noted copy is the one kept; the bare original is the copy.
        let run = core.agent_run().unwrap();
        assert_eq!(run.proposed, 1);
        let p = &core.agent_proposals().unwrap()[0];
        assert_eq!(p.subject[1], copy);
        // Both noted: nothing to propose.
        let core = library();
        core.agent_set_level("prepare").unwrap();
        for name in ["c.txt", "d.txt"] {
            let id = keep(&core, name, &text(4));
            edit(&core, &id, |e| e.tags = vec!["keep".into()]);
        }
        assert_eq!(core.agent_run().unwrap().proposed, 0);
    }

    #[test]
    fn allowed_to_act_it_applies_within_the_days_limit_and_logs_it() {
        let core = library();
        core.agent_set_level("prepare").unwrap();
        core.agent_set_act("organize", true).unwrap();
        core.agent_set_daily_max(1).unwrap();
        for n in [5, 6] {
            keep(&core, &format!("{n}.txt"), &text(n));
            keep(&core, &format!("{n} copy.txt"), &text(n));
        }
        let run = core.agent_run().unwrap();
        assert_eq!((run.done, run.proposed), (1, 1));
        let log = core.agent_log(10).unwrap();
        assert_eq!(log.len(), 1);
        assert_eq!(log[0].decided_by.as_deref(), Some("rule"));
        assert_eq!(core.agent_proposals().unwrap().len(), 1);
        assert!(matches!(
            core.agent_set_daily_max(DAILY_MAX_LIMIT + 1),
            Err(CoreError::Rejected(c)) if c == "out_of_range"
        ));
    }

    #[test]
    fn three_by_one_author_make_a_collection_and_undo_removes_it() {
        let core = library();
        core.agent_set_level("prepare").unwrap();
        let ids: Vec<String> = (10..13)
            .map(|n| {
                let id = keep(&core, &format!("{n}.txt"), &text(n));
                by(
                    &core,
                    &id,
                    if n == 11 {
                        "  gabrielle  ROY "
                    } else {
                        "Gabrielle Roy"
                    },
                );
                id
            })
            .collect();
        let two = keep(&core, "x.txt", &text(20));
        by(&core, &two, "Anne Hébert");
        assert_eq!(core.agent_run().unwrap().proposed, 1);
        let p = core.agent_proposals().unwrap().remove(0);
        assert_eq!(p.action, SHELF_COLLECT_AUTHOR);
        assert_eq!(p.args, vec!["Gabrielle Roy".to_owned(), "3".into()]);
        let done = core.agent_approve(&p.id).unwrap();
        let c = core.shelf_collections().unwrap();
        assert_eq!(c.len(), 1);
        assert_eq!(c[0].name, "Gabrielle Roy");
        for id in &ids {
            assert_eq!(core.shelf_item(id).unwrap().unwrap().collections.len(), 1);
        }
        core.agent_undo(&done.id).unwrap();
        assert_eq!(core.shelf_collections().unwrap(), Vec::new());
        assert!(matches!(
            core.agent_undo(&done.id),
            Err(CoreError::Rejected(c)) if c == "not_done"
        ));
    }

    #[test]
    fn declined_is_never_made_again_and_waiting_expires() {
        let core = library();
        core.agent_set_level("prepare").unwrap();
        keep(&core, "e.txt", &text(7));
        keep(&core, "f.txt", &text(7));
        core.agent_run().unwrap();
        let p = core.agent_proposals().unwrap().remove(0);
        core.agent_decline(&p.id).unwrap();
        assert!(matches!(
            core.agent_approve(&p.id),
            Err(CoreError::Rejected(c)) if c == "not_pending"
        ));
        assert_eq!(core.agent_run().unwrap().proposed, 0);

        let core = library();
        core.agent_set_level("prepare").unwrap();
        keep(&core, "g.txt", &text(8));
        keep(&core, "h.txt", &text(8));
        let now = OffsetDateTime::now_utc();
        core.agent_run_at(now).unwrap();
        let later = now + time::Duration::days(PROPOSAL_DAYS) + time::Duration::minutes(1);
        let run = core.agent_run_at(later).unwrap();
        // The waiting one expired; the copy is still there, so it is made again.
        assert_eq!((run.expired, run.proposed), (1, 1));
        assert_eq!(core.agent_log(10).unwrap()[0].state, "expired");
    }

    #[test]
    fn leaving_prepare_withdraws_and_a_changed_item_fails_without_harm() {
        let core = library();
        core.agent_set_level("prepare").unwrap();
        keep(&core, "i.txt", &text(9));
        let copy = keep(&core, "j.txt", &text(9));
        core.agent_run().unwrap();
        let p = core.agent_proposals().unwrap().remove(0);
        // The person tags the copy before approving: the rule no longer holds.
        edit(&core, &copy, |e| e.tags = vec!["mine".into()]);
        let failed = core.agent_approve(&p.id).unwrap();
        assert_eq!(
            (failed.state.as_str(), failed.error.as_deref()),
            ("failed", Some("changed"))
        );
        assert!(
            core.shelf_item(&copy)
                .unwrap()
                .unwrap()
                .deleted_at
                .is_none()
        );

        let core = library();
        core.agent_set_level("prepare").unwrap();
        keep(&core, "k.txt", &text(12));
        keep(&core, "l.txt", &text(12));
        core.agent_run().unwrap();
        let s = core.agent_set_level("suggest").unwrap();
        assert!(s.chosen);
        assert_eq!(core.agent_proposals().unwrap(), Vec::new());
        assert_eq!(core.agent_log(10).unwrap()[0].state, "withdrawn");
    }
}
