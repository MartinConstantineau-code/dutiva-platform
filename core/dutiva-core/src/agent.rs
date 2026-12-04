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
//! - **The organization's ceiling**, where the product has one (HR's,
//!   set by an admin), lowers a kind for every member: the person's level
//!   and the kind's own ceiling still hold, and the lowest wins
//!   ([`AgentCap`]). A kind the organization turned off is not proposed,
//!   its pending proposals are withdrawn, and none can be approved.
//! - **Pausing** stops new runs and acting on its own until turned back on;
//!   what is already proposed stays, for the person to decide.
//!
//! What each product proposes is its own module's (Library's, below, in
//! `shelf.rs`'s terms); this file holds the scheme.

use rusqlite::{OptionalExtension, params};
use serde_json::Value;
#[cfg(any(feature = "shelf", feature = "hr_workspace"))]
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
/// How many days "Later" puts a proposal off, unless the person picks.
pub const LATER_DAYS: u32 = 3;
/// The most days a proposal can be put off.
pub const LATER_MAX_DAYS: u32 = 30;
/// How many log entries [`Core::agent_log`] returns at most.
pub const LOG_MAX: u32 = 500;

const META_LEVEL: &str = "agent.level";
const META_PAUSED: &str = "agent.paused";
const META_ACT: &str = "agent.act";
const META_DAILY: &str = "agent.daily_max";
const META_MUTED: &str = "agent.muted";
const META_WEEKLY: &str = "agent.weekly_day";
const META_WEEKLY_LAST: &str = "agent.weekly_last";
const META_WEEKLY_FOUND: &str = "agent.weekly_found";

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

    /// A ceiling's level: the person's levels, and `act`.
    fn parse_cap(s: &str) -> Option<Self> {
        if s == "act" {
            Some(Self::Act)
        } else {
            Self::parse(s)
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

/// How far an organization lets one kind of action go for its members:
/// `off`, `suggest`, `prepare` or `act`. Only a kind it lowers below the
/// kind's own [`ceiling`] is listed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentCap {
    /// One of [`KINDS`].
    pub kind: String,
    /// The most it may do.
    pub level: String,
}

/// The kinds an organization's stored ceiling lowers, in [`KINDS`] order:
/// unknown kinds and levels are dropped, and so is a level at or above
/// the kind's own ceiling (it changes nothing).
#[cfg(any(
    feature = "hr_workspace",
    feature = "ops_workspace",
    feature = "press_workspace",
    feature = "sentinel_workspace"
))]
pub(crate) fn caps_from(v: &Value) -> Vec<AgentCap> {
    KINDS
        .iter()
        .filter_map(|k| {
            let level = Level::parse_cap(v.get(*k)?.as_str()?)?;
            (level < ceiling(k)?).then(|| AgentCap {
                kind: (*k).to_owned(),
                level: level.as_str().to_owned(),
            })
        })
        .collect()
}

/// The stored form of a ceiling: every kind it lowers, by name.
///
/// # Errors
/// `Rejected`: `unknown_kind`, `unknown_level`.
#[cfg(any(
    feature = "hr_workspace",
    feature = "ops_workspace",
    feature = "press_workspace",
    feature = "sentinel_workspace"
))]
pub(crate) fn caps_value(caps: &[AgentCap]) -> Result<Value> {
    let mut out = serde_json::Map::new();
    for c in caps {
        let kind = checked_kind(&c.kind)?;
        let level = Level::parse_cap(&c.level).ok_or_else(|| rejected("unknown_level"))?;
        if level < ceiling(kind).unwrap_or(Level::Suggest) {
            out.insert(kind.to_owned(), Value::String(level.as_str().to_owned()));
        }
    }
    Ok(Value::Object(out))
}

fn cap_of(caps: &[AgentCap], kind: &str) -> Level {
    caps.iter()
        .find(|c| c.kind == kind)
        .and_then(|c| Level::parse_cap(&c.level))
        .unwrap_or(Level::Act)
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
    /// The kinds the organization lowers, for the screen to say so (none
    /// outside an organization).
    pub org_caps: Vec<AgentCap>,
    /// The kinds of suggestion the person asked for fewer of ("Fewer like
    /// this"): each its action and the words of the one they said it on,
    /// for the screen to name it.
    pub muted: Vec<AgentStep>,
    /// The weekly look's day, 1 (Monday) to 7, if the person set one: on
    /// that day the assistant looks as if asked, even at `suggest`.
    pub weekly_day: Option<u32>,
    /// The last weekly look's day (`YYYY-MM-DD`).
    pub weekly_last: Option<String>,
    /// How many suggestions the last weekly look made.
    pub weekly_found: u32,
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
    /// How it was made, for "Why this?": `look` (a look the person didn't
    /// ask for), `asked` ("Look now"), `weekly` (the weekly look) or `chat`
    /// (offered in a conversation).
    pub origin: String,
    /// Put off by the person ("Later") until this time; it waits out of
    /// sight until then.
    pub later_until: Option<String>,
    /// The steps of a grouped proposal, applied together; empty for one
    /// action.
    pub steps: Vec<AgentStep>,
}

/// One step of a grouped proposal, worded by the app as an action of its
/// own (`hr.task`: a task's title and due day).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AgentStep {
    /// What the step does, a code the app words.
    pub action: String,
    /// The names the app words it with.
    pub args: Vec<String>,
}

fn muted_of(v: &str) -> Vec<AgentStep> {
    steps_of(&json_steps(v))
}

fn json_steps(list: &str) -> String {
    format!("{{\"steps\":{list}}}")
}

fn muted_value(m: &[AgentStep]) -> String {
    Value::Array(
        m.iter()
            .map(|s| serde_json::json!({ "action": s.action, "args": s.args }))
            .collect(),
    )
    .to_string()
}

fn steps_of(payload: &str) -> Vec<AgentStep> {
    let v: Value = serde_json::from_str(payload).unwrap_or(Value::Null);
    let words = |x: &Value| -> Vec<String> {
        x.as_array().map_or_else(Vec::new, |a| {
            a.iter()
                .filter_map(Value::as_str)
                .map(str::to_owned)
                .collect()
        })
    };
    v["steps"].as_array().map_or_else(Vec::new, |a| {
        a.iter()
            .map(|s| AgentStep {
                action: s["action"].as_str().unwrap_or_default().to_owned(),
                args: words(&s["args"]),
            })
            .collect()
    })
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

/// Actions whose suggestion mirrors something kept elsewhere, withdrawn
/// when it is settled there.
fn mirrors(action: &str) -> bool {
    action.starts_with("chat.")
        || matches!(
            action,
            "sentinel.server_suggestion" | "press.server_suggestion" | "careers.send_package"
        )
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
        let (level, paused, act, daily_max, muted, weekly) = {
            let db = self.db();
            let muted = db
                .meta_get(META_MUTED)?
                .map_or_else(Vec::new, |v| muted_of(&v));
            let weekly = (
                db.meta_get(META_WEEKLY)?
                    .and_then(|v| v.parse::<u32>().ok())
                    .filter(|d| (1..=7).contains(d)),
                db.meta_get(META_WEEKLY_LAST)?,
                db.meta_get(META_WEEKLY_FOUND)?
                    .and_then(|v| v.parse().ok())
                    .unwrap_or(0),
            );
            let level = db.meta_get(META_LEVEL)?;
            let paused = db.meta_get(META_PAUSED)?.is_some_and(|v| v == "1");
            let act: Vec<String> = db.meta_get(META_ACT)?.map_or_default(|v| list(&v));
            let daily_max = db
                .meta_get(META_DAILY)?
                .and_then(|v| v.parse().ok())
                .unwrap_or(DAILY_MAX);
            (level, paused, act, daily_max, muted, weekly)
        };
        // The store's lock is let go first: the organization's ceiling
        // reads it again.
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
            org_caps: self.agent_org_caps()?,
            muted,
            weekly_day: weekly.0,
            weekly_last: weekly.1,
            weekly_found: weekly.2,
        })
    }

    /// "Fewer like this": declines the pending proposal and stops making
    /// any of its kind of suggestion (its action) on this device; what
    /// else of that kind waits is withdrawn. Taken back with
    /// [`Core::agent_unmute`].
    ///
    /// # Errors
    /// `Rejected`: `not_found`, `not_pending`.
    pub fn agent_mute(&self, id: &str) -> Result<AgentSettings> {
        let p = self.agent_decline(id)?;
        let mut muted = self.agent_settings()?.muted;
        if !muted.iter().any(|m| m.action == p.action) {
            muted.push(AgentStep {
                action: p.action.clone(),
                args: p.args.clone(),
            });
        }
        self.db().meta_set(META_MUTED, Some(&muted_value(&muted)))?;
        self.db().conn.execute(
            "UPDATE agent_proposals SET state = 'withdrawn', decided_at = ?2 \
             WHERE state = 'pending' AND action = ?1",
            params![p.action, crate::api::now_rfc3339()],
        )?;
        self.agent_settings()
    }

    /// Suggests that kind again (what was declined stays declined).
    ///
    /// # Errors
    /// A store failure.
    pub fn agent_unmute(&self, action: &str) -> Result<AgentSettings> {
        let mut muted = self.agent_settings()?.muted;
        muted.retain(|m| m.action != action);
        let value = (!muted.is_empty()).then(|| muted_value(&muted));
        self.db().meta_set(META_MUTED, value.as_deref())?;
        self.agent_settings()
    }

    /// The weekly look's day, 1 (Monday) to 7, or none. On that day the
    /// first run looks as "Look now" does (proposals only, nothing acts),
    /// at `suggest` too.
    ///
    /// # Errors
    /// `Rejected("out_of_range")`.
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings> {
        if day.is_some_and(|d| !(1..=7).contains(&d)) {
            return Err(rejected("out_of_range"));
        }
        let v = day.map(|d| d.to_string());
        self.db().meta_set(META_WEEKLY, v.as_deref())?;
        self.agent_settings()
    }

    #[cfg(any(
        feature = "ops_workspace",
        feature = "press_workspace",
        feature = "sentinel_workspace"
    ))]
    pub(crate) fn agent_store_org_ceiling(&self, org: &str, value: &Value) -> Result<()> {
        self.db()
            .meta_set(&format!("agent_ceiling:{org}"), Some(&value.to_string()))
    }

    #[cfg(any(
        feature = "ops_workspace",
        feature = "press_workspace",
        feature = "sentinel_workspace"
    ))]
    pub(crate) fn agent_stored_org_ceiling(&self, org: &str) -> Result<Vec<AgentCap>> {
        let value: Value = self
            .db()
            .meta_get(&format!("agent_ceiling:{org}"))?
            .and_then(|v| serde_json::from_str(&v).ok())
            .unwrap_or(Value::Null);
        Ok(caps_from(&value))
    }

    /// The organization's ceiling, from the product that has one.
    #[allow(clippy::unnecessary_wraps)]
    #[cfg_attr(
        not(any(
            feature = "hr_workspace",
            feature = "ops_workspace",
            feature = "press_workspace",
            feature = "sentinel_workspace"
        )),
        allow(clippy::unused_self)
    )]
    fn agent_org_caps(&self) -> Result<Vec<AgentCap>> {
        #[cfg(feature = "hr_workspace")]
        if self.hr_product().is_ok() {
            return self.hr_agent_ceiling();
        }
        #[cfg(feature = "ops_workspace")]
        if self.ops_product().is_ok() {
            return self.ops_agent_ceiling();
        }
        #[cfg(feature = "press_workspace")]
        if self.press_product().is_ok() {
            return self.press_agent_ceiling();
        }
        #[cfg(feature = "sentinel_workspace")]
        if self.sentinel_product().is_ok() {
            return self.sentinel_agent_ceiling();
        }
        Ok(Vec::new())
    }

    /// Withdraws what waits in a kind the organization turned off.
    pub(crate) fn agent_withdraw_capped(&self, caps: &[AgentCap]) -> Result<()> {
        for c in caps.iter().filter(|c| c.level == "off") {
            self.db().conn.execute(
                "UPDATE agent_proposals SET state = 'withdrawn', decided_at = ?2 \
                 WHERE state = 'pending' AND kind = ?1",
                params![c.kind, crate::api::now_rfc3339()],
            )?;
        }
        Ok(())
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
    /// act (record, send, money, verdict); `org_ceiling` for one the
    /// organization keeps from acting.
    pub fn agent_set_act(&self, kind: &str, on: bool) -> Result<AgentSettings> {
        let kind = checked_kind(kind)?;
        if on && ceiling(kind) != Some(Level::Act) {
            return Err(rejected("above_ceiling"));
        }
        let s = self.agent_settings()?;
        if on && cap_of(&s.org_caps, kind) < Level::Act {
            return Err(rejected("org_ceiling"));
        }
        let mut act = s.act;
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
    /// allowed it, never above the kind's ceiling or the organization's;
    /// `suggest` at most while paused.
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
        Ok(wanted
            .min(ceiling(kind).unwrap_or(Level::Suggest))
            .min(cap_of(&s.org_caps, kind)))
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
        // The weekly look, once on its day: as if asked, so it prepares at
        // `suggest` too and nothing acts. Not while paused or at `off`.
        let s = self.agent_settings()?;
        let today = now.date().to_string();
        if let Some(day) = s.weekly_day
            && u32::from(now.weekday().number_from_monday()) == day
            && s.weekly_last.as_deref() != Some(today.as_str())
            && !s.paused
            && s.level != "off"
        {
            let mut run = self.agent_look_from(now, true, "weekly")?;
            // Then the usual run, for what may act at `prepare`.
            let more = self.agent_look(now, false)?;
            run.done += more.done;
            run.proposed += more.proposed;
            let db = self.db();
            db.meta_set(META_WEEKLY_LAST, Some(&today))?;
            db.meta_set(META_WEEKLY_FOUND, Some(&run.proposed.to_string()))?;
            return Ok(run);
        }
        self.agent_look(now, false)
    }

    fn agent_look(&self, now: OffsetDateTime, asked: bool) -> Result<AgentRun> {
        self.agent_look_from(now, asked, if asked { "asked" } else { "look" })
    }

    fn agent_look_from(&self, now: OffsetDateTime, asked: bool, origin: &str) -> Result<AgentRun> {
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
        self.agent_withdraw_capped(&s.org_caps)?;
        let candidates = self.agent_candidates(now)?;
        self.agent_withdraw_gone(&candidates)?;
        for c in candidates {
            let effective = self.agent_effective(c.kind)?;
            // Asked, any kind may be proposed, a `verdict` too (its ceiling
            // is a suggestion the person asked for); unasked, only where
            // the person's level reaches `prepare`.
            let proposes = if asked {
                ceiling(c.kind).is_some() && cap_of(&s.org_caps, c.kind) > Level::Off
            } else {
                effective >= Level::Prepare
            };
            if !proposes || self.agent_known(&c.dedupe)? {
                continue;
            }
            if s.muted.iter().any(|m| m.action == c.action) {
                continue;
            }
            let origin = if c.action.starts_with("chat.") {
                "chat"
            } else {
                origin
            };
            let id = self.agent_keep(&c, now, origin)?;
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
        self.agent_proposals_at(OffsetDateTime::now_utc())
    }

    pub(crate) fn agent_proposals_at(&self, now: OffsetDateTime) -> Result<Vec<AgentProposal>> {
        self.agent_expire(now)?;
        self.agent_rows_by(
            "WHERE state = 'pending' AND (later_until IS NULL OR later_until <= ?1) \
             ORDER BY created_at, id",
            &rfc(now),
        )
    }

    /// Puts a pending proposal off ("Later"): out of sight for `days`
    /// ([`LATER_DAYS`] when 0), then back; it waits [`PROPOSAL_DAYS`] more
    /// from then before it expires. Nothing changes, and it is not made
    /// again meanwhile.
    ///
    /// # Errors
    /// `Rejected`: `not_found`, `not_pending`, `out_of_range` above
    /// [`LATER_MAX_DAYS`].
    pub fn agent_later(&self, id: &str, days: u32) -> Result<AgentProposal> {
        self.agent_later_at(id, days, OffsetDateTime::now_utc())
    }

    pub(crate) fn agent_later_at(
        &self,
        id: &str,
        days: u32,
        now: OffsetDateTime,
    ) -> Result<AgentProposal> {
        let days = if days == 0 { LATER_DAYS } else { days };
        if days > LATER_MAX_DAYS {
            return Err(rejected("out_of_range"));
        }
        self.agent_pending_only(id)?;
        let until = now + time::Duration::days(i64::from(days));
        self.db().conn.execute(
            "UPDATE agent_proposals SET later_until = ?2, expires_at = ?3 WHERE id = ?1",
            params![
                id,
                rfc(until),
                rfc(until + time::Duration::days(PROPOSAL_DAYS))
            ],
        )?;
        self.agent_one(id)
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
    /// `Rejected`: `not_found`, `not_pending` (decided or expired);
    /// `org_ceiling` for a kind the organization turned off.
    pub fn agent_approve(&self, id: &str) -> Result<AgentProposal> {
        self.agent_expire(OffsetDateTime::now_utc())?;
        let kind: Option<String> = self
            .db()
            .conn
            .query_row(
                "SELECT kind FROM agent_proposals WHERE id = ?1",
                [id],
                |r| r.get(0),
            )
            .optional()?;
        if let Some(kind) = kind
            && cap_of(&self.agent_org_caps()?, &kind) == Level::Off
        {
            return Err(rejected("org_ceiling"));
        }
        self.agent_apply(id, "person", OffsetDateTime::now_utc())
    }

    /// Declines a pending proposal: nothing changes, and it isn't made again.
    ///
    /// # Errors
    /// `Rejected`: `not_found`, `not_pending`.
    pub fn agent_decline(&self, id: &str) -> Result<AgentProposal> {
        self.agent_pending_only(id)?;
        let (action, payload): (String, String) = self.db().conn.query_row(
            "SELECT action, payload FROM agent_proposals WHERE id = ?1",
            [id],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        self.agent_declined(
            &action,
            &serde_json::from_str(&payload).unwrap_or(Value::Null),
        )?;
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

    /// Notes in the log something the person did outside a proposal (a
    /// consent given or withdrawn): done, by them, nothing to undo. Once
    /// per `dedupe`.
    #[cfg_attr(not(feature = "careers_core"), allow(dead_code))]
    pub(crate) fn agent_note(
        &self,
        kind: &str,
        action: &str,
        dedupe: &str,
        args: &[String],
    ) -> Result<()> {
        if self.agent_known(dedupe)? {
            return Ok(());
        }
        let now = rfc(OffsetDateTime::now_utc());
        self.db().conn.execute(
            "INSERT INTO agent_proposals (id, kind, action, dedupe, subject, args, payload, \
             sources, state, decided_by, created_at, expires_at, decided_at) \
             VALUES (?1, ?2, ?3, ?4, '[]', ?6, 'null', '[]', 'done', 'person', ?5, ?5, ?5)",
            params![
                Uuid::new_v4().to_string(),
                kind,
                action,
                dedupe,
                now,
                serde_json::to_string(args).unwrap_or_else(|_| "[]".into())
            ],
        )?;
        Ok(())
    }

    /// Pending suggestions that mirror something kept elsewhere (a
    /// server's review queue, a package, a chat proposal) and that is no
    /// longer there are withdrawn: it was settled where it lives.
    fn agent_withdraw_gone(&self, candidates: &[Candidate]) -> Result<()> {
        let live: std::collections::BTreeSet<&str> =
            candidates.iter().map(|c| c.dedupe.as_str()).collect();
        let pending: Vec<(String, String, String)> = {
            let db = self.db();
            let mut stmt = db.conn.prepare(
                "SELECT id, action, dedupe FROM agent_proposals WHERE state = 'pending'",
            )?;
            stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
                .collect::<rusqlite::Result<_>>()?
        };
        for (id, action, dedupe) in pending {
            if mirrors(&action) && !live.contains(dedupe.as_str()) {
                self.db().conn.execute(
                    "UPDATE agent_proposals SET state = 'withdrawn', decided_at = ?2 WHERE id = ?1",
                    params![id, crate::api::now_rfc3339()],
                )?;
            }
        }
        Ok(())
    }

    /// Files a proposal that comes from a conversation (not from a look):
    /// pending, once per key, whatever the run would make.
    #[cfg_attr(not(feature = "hr_workspace"), allow(dead_code))]
    pub(crate) fn agent_file(&self, c: &Candidate) -> Result<()> {
        if self.agent_known(&c.dedupe)? {
            return Ok(());
        }
        self.agent_keep(c, OffsetDateTime::now_utc(), "chat")?;
        Ok(())
    }

    /// What a proposal proposed was done another way (its card): the
    /// pending suggestion with that key is done, by the person.
    #[cfg_attr(not(feature = "hr_workspace"), allow(dead_code))]
    pub(crate) fn agent_settle_by_key(&self, dedupe: &str) -> Result<()> {
        self.db().conn.execute(
            "UPDATE agent_proposals SET state = 'done', decided_by = 'person', decided_at = ?2 \
             WHERE dedupe = ?1 AND state = 'pending'",
            params![dedupe, crate::api::now_rfc3339()],
        )?;
        Ok(())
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

    fn agent_keep(&self, c: &Candidate, now: OffsetDateTime, origin: &str) -> Result<String> {
        let id = Uuid::new_v4().to_string();
        let enc = |v: &Vec<String>| serde_json::to_string(v).unwrap_or_else(|_| "[]".into());
        self.db().conn.execute(
            "INSERT INTO agent_proposals (id, kind, action, dedupe, subject, args, payload, \
             sources, state, created_at, expires_at, origin) \
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 'pending', ?9, ?10, ?11)",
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
                origin,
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
            // The product's own rules refused it: kept, with the reason.
            // Anything else (offline, a store failure) leaves it pending.
            Err(
                CoreError::Rejected(code)
                | CoreError::InvalidShelf(code)
                | CoreError::InvalidHr(code)
                | CoreError::InvalidSentinel(code)
                | CoreError::InvalidCareers(code),
            ) => ("failed", None, Some(code)),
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
             created_at, expires_at, decided_at, undo, origin, later_until, payload \
             FROM agent_proposals {tail}"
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
                    origin: r.get(13)?,
                    later_until: r.get(14)?,
                    steps: steps_of(&r.get::<_, String>(15)?),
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

    /// This product's candidates: each product's own module says what it
    /// proposes (Library's shelf, HR's organization, Sentinel's estate,
    /// Invest's book, Careers' packages, Wellness's week, Ops's work,
    /// Press's desk).
    fn agent_candidates(&self, now: OffsetDateTime) -> Result<Vec<Candidate>> {
        // The assistant's own proposals in its conversations, on the one
        // queue too (Tally's, Mira's).
        #[cfg(any(feature = "mira", feature = "tally"))]
        {
            let mut out = self.agent_product_candidates(now)?;
            out.extend(self.chat_agent_candidates()?);
            Ok(out)
        }
        #[cfg(not(any(feature = "mira", feature = "tally")))]
        self.agent_product_candidates(now)
    }

    #[cfg_attr(
        not(any(
            feature = "shelf",
            feature = "hr_workspace",
            feature = "sentinel_workspace",
            all(feature = "trades", feature = "checkups", feature = "charter"),
            feature = "careers_core",
            feature = "reminders",
            feature = "ops_workspace",
            feature = "press_workspace"
        )),
        allow(clippy::unused_self, clippy::unnecessary_wraps)
    )]
    fn agent_product_candidates(&self, now: OffsetDateTime) -> Result<Vec<Candidate>> {
        #[cfg(feature = "shelf")]
        if self.library().shelf_product().is_ok() {
            return self.library().shelf_candidates();
        }
        #[cfg(feature = "hr_workspace")]
        if self.hr_product().is_ok() {
            return self.hr_agent_candidates(now.date());
        }
        #[cfg(feature = "sentinel_workspace")]
        if self.sentinel_product().is_ok() {
            return self.sentinel_agent_candidates(now);
        }
        #[cfg(feature = "careers_core")]
        if self.careers_product().is_ok() {
            return self.careers_agent_candidates();
        }
        #[cfg(feature = "reminders")]
        if self.remote.domain() == "wellness" {
            return self.wellness_agent_candidates(now);
        }
        #[cfg(feature = "ops_workspace")]
        if self.ops_product().is_ok() {
            return self.ops_agent_candidates(now);
        }
        #[cfg(feature = "press_workspace")]
        if self.remote.domain() == "press" {
            return self.press_agent_candidates(now);
        }
        #[cfg(all(feature = "trades", feature = "checkups", feature = "charter"))]
        if self.remote.domain() == "invest" {
            return self.invest_agent_candidates(now);
        }
        let _ = now;
        Ok(Vec::new())
    }

    /// Applies an action; returns how to take it back.
    #[cfg_attr(
        not(any(
            feature = "shelf",
            feature = "hr_workspace",
            feature = "sentinel_workspace",
            all(feature = "trades", feature = "checkups", feature = "charter"),
            feature = "careers_core",
            feature = "reminders",
            feature = "ops_workspace",
            feature = "press_workspace"
        )),
        allow(clippy::unused_self, clippy::unnecessary_wraps)
    )]
    fn agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        match action {
            #[cfg(feature = "shelf")]
            a if a.starts_with("shelf.") => self.library().shelf_agent_do(a, payload),
            #[cfg(feature = "hr_workspace")]
            a if a.starts_with("hr.") => self.hr_agent_do(a, payload),
            #[cfg(feature = "sentinel_workspace")]
            a if a.starts_with("sentinel.") => self.sentinel_agent_do(a, payload),
            #[cfg(feature = "careers_core")]
            a if a.starts_with("careers.") => self.careers_agent_do(a, payload),
            #[cfg(feature = "reminders")]
            a if a.starts_with("wellness.") => self.wellness_agent_do(a, payload),
            #[cfg(feature = "ops_workspace")]
            a if a.starts_with("ops.") => self.ops_agent_do(a, payload),
            #[cfg(any(feature = "mira", feature = "tally"))]
            a if a.starts_with("chat.") => self.chat_agent_do(a, payload),
            #[cfg(feature = "press_workspace")]
            a if a.starts_with("press.") => self.press_agent_do(a, payload),
            #[cfg(all(feature = "trades", feature = "checkups", feature = "charter"))]
            a if a.starts_with("invest.") => self.invest_agent_do(a, payload),
            _ => {
                let _ = payload;
                Err(rejected("unknown_action"))
            }
        }
    }

    #[cfg_attr(
        not(any(
            feature = "shelf",
            feature = "hr_workspace",
            feature = "sentinel_workspace",
            all(feature = "trades", feature = "checkups", feature = "charter"),
            feature = "ops_workspace",
            feature = "press_workspace"
        )),
        allow(clippy::unused_self, clippy::unnecessary_wraps)
    )]
    fn agent_can_undo(&self, action: &str, undo: &Value) -> Result<bool> {
        match action {
            #[cfg(feature = "shelf")]
            a if a.starts_with("shelf.") => self.library().shelf_agent_can_undo(a, undo),
            #[cfg(feature = "hr_workspace")]
            a if a.starts_with("hr.") => self.hr_agent_can_undo(a, undo),
            #[cfg(feature = "sentinel_workspace")]
            a if a.starts_with("sentinel.") => self.sentinel_agent_can_undo(a, undo),
            #[cfg(feature = "ops_workspace")]
            a if a.starts_with("ops.") => self.ops_agent_can_undo(a, undo),
            #[cfg(feature = "press_workspace")]
            a if a.starts_with("press.") => self.press_agent_can_undo(a, undo),
            #[cfg(all(feature = "trades", feature = "checkups", feature = "charter"))]
            a if a.starts_with("invest.") => self.invest_agent_can_undo(a, undo),
            _ => {
                let _ = undo;
                Ok(false)
            }
        }
    }

    /// What a product does when the person says no: most do nothing; one
    /// whose proposal mirrors a server's (Sentinel's review queue)
    /// dismisses it there too.
    #[cfg_attr(
        not(any(
            feature = "sentinel_workspace",
            feature = "careers_core",
            feature = "press_workspace"
        )),
        allow(clippy::unused_self, clippy::unnecessary_wraps)
    )]
    fn agent_declined(&self, action: &str, payload: &Value) -> Result<()> {
        match action {
            #[cfg(feature = "sentinel_workspace")]
            a if a.starts_with("sentinel.") => self.sentinel_agent_declined(a, payload),
            #[cfg(feature = "careers_core")]
            a if a.starts_with("careers.") => self.careers_agent_declined(a, payload),
            #[cfg(feature = "press_workspace")]
            a if a.starts_with("press.") => self.press_agent_declined(a, payload),
            #[cfg(any(feature = "mira", feature = "tally"))]
            a if a.starts_with("chat.") => self.chat_agent_declined(a, payload),
            _ => {
                let _ = payload;
                Ok(())
            }
        }
    }

    #[cfg_attr(
        not(any(
            feature = "shelf",
            feature = "hr_workspace",
            feature = "sentinel_workspace",
            all(feature = "trades", feature = "checkups", feature = "charter"),
            feature = "ops_workspace",
            feature = "press_workspace"
        )),
        allow(clippy::unused_self, clippy::unnecessary_wraps)
    )]
    fn agent_take_back(&self, action: &str, undo: &Value) -> Result<()> {
        match action {
            #[cfg(feature = "shelf")]
            a if a.starts_with("shelf.") => self.library().shelf_agent_undo(a, undo),
            #[cfg(feature = "hr_workspace")]
            a if a.starts_with("hr.") => self.hr_agent_undo(a, undo),
            #[cfg(feature = "sentinel_workspace")]
            a if a.starts_with("sentinel.") => self.sentinel_agent_undo(a, undo),
            #[cfg(feature = "ops_workspace")]
            a if a.starts_with("ops.") => self.ops_agent_undo(a, undo),
            #[cfg(feature = "press_workspace")]
            a if a.starts_with("press.") => self.press_agent_undo(a, undo),
            #[cfg(all(feature = "trades", feature = "checkups", feature = "charter"))]
            a if a.starts_with("invest.") => self.invest_agent_undo(a, undo),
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
        let items = self
            .library()
            .shelf_items(&crate::shelf::ShelfFilter::default())?;
        let mut out = Vec::new();

        let mut by_hash: BTreeMap<[u8; 32], Vec<&crate::shelf::ShelfItem>> = BTreeMap::new();
        for item in items.iter().filter(|i| i.format >= 2) {
            if let Ok(m) = self.library().manifest(&item.id) {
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
            .library()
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
                    .library()
                    .shelf_item(&trash)?
                    .filter(|i| i.deleted_at.is_none())
                    .ok_or_else(|| rejected("gone"))?;
                let kept = self
                    .library()
                    .shelf_item(&keep)?
                    .filter(|i| i.deleted_at.is_none())
                    .ok_or_else(|| rejected("gone"))?;
                let same = self.library().manifest(&copy.id)?.original_hash
                    == self.library().manifest(&kept.id)?.original_hash;
                let bare = copy.tags.is_empty()
                    && copy.notes.trim().is_empty()
                    && copy.collections.is_empty()
                    && copy.left_off.is_none();
                if !same || !bare {
                    return Err(rejected("changed"));
                }
                self.library().shelf_delete(&trash)?;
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
                        self.library()
                            .shelf_item(id)
                            .ok()
                            .flatten()
                            .is_some_and(|i| i.deleted_at.is_none())
                    })
                    .collect();
                if live.len() < AUTHOR_MIN {
                    return Err(rejected("changed"));
                }
                let c = self.library().shelf_save_collection(None, &name)?;
                for id in &live {
                    self.library().shelf_set_in_collection(id, &c.id, true)?;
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
                .library()
                .shelf_item(&s("restore"))?
                .is_some_and(|i| i.deleted_at.is_some()),
            SHELF_COLLECT_AUTHOR => {
                let id = s("collection");
                self.library()
                    .shelf_collections()?
                    .iter()
                    .any(|c| c.id == id)
            }
            _ => false,
        })
    }

    fn shelf_agent_undo(&self, action: &str, undo: &Value) -> Result<()> {
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        match action {
            SHELF_TRASH_DUPLICATE => self.library().shelf_restore(&s("restore")),
            SHELF_COLLECT_AUTHOR => self.library().shelf_delete_collection(&s("collection")),
            _ => Err(rejected("cannot_undo")),
        }
    }
}

// ── HR ───────────────────────────────────────────────────────────────

/// HR: a task to renew a certification or document that expires soon.
pub const HR_RENEWAL_TASK: &str = "hr.renewal_task";
/// HR: a task to review a policy that is due for review.
pub const HR_POLICY_TASK: &str = "hr.policy_task";
/// HR: a task to hold a performance review that comes up soon.
pub const HR_REVIEW_TASK: &str = "hr.review_task";
/// HR: a new due date for a task past its own.
pub const HR_MOVE_DUE: &str = "hr.move_due";
/// HR: a new person's first weeks, as several tasks approved together.
pub const HR_ONBOARDING: &str = "hr.onboarding";
/// HR: one task of a grouped proposal (a step's words).
pub const HR_TASK_STEP: &str = "hr.task";
/// How many days before a start date HR proposes the first weeks.
pub const HR_ONBOARD_AHEAD: i64 = 14;
/// How many days after a start date it still does.
pub const HR_ONBOARD_SINCE: i64 = 7;
/// How many days ahead an expiry makes HR propose its renewal.
pub const HR_EXPIRY_DAYS: i64 = 30;
/// How many days ahead a review's next date makes HR propose its task.
pub const HR_REVIEW_DAYS: i64 = 14;
/// How many days a policy's review task is given.
pub const HR_POLICY_DUE_DAYS: i64 = 14;
/// How many days from today an overdue task's new date is.
pub const HR_MOVE_DAYS: i64 = 7;

#[cfg(feature = "hr_workspace")]
fn ymd(d: time::Date) -> String {
    format!("{:04}-{:02}-{:02}", d.year(), u8::from(d.month()), d.day())
}

/// A task's words in the organization's language (`EN`, `FR` or `BOTH`):
/// the task is a record the whole team reads, so it is written once, in
/// their language, not the member's.
#[cfg(feature = "hr_workspace")]
fn hr_words(language: &str, en: &str, fr: &str) -> String {
    match language {
        "FR" => fr.to_owned(),
        "BOTH" => format!("{en} / {fr}"),
        _ => en.to_owned(),
    }
}

#[cfg(feature = "hr_workspace")]
fn hr_open(t: &crate::hr_compliance::HrTask) -> bool {
    !matches!(t.status.as_str(), "completed" | "cancelled")
}

#[cfg(feature = "hr_workspace")]
fn hr_field(r: &crate::hr_more::HrGenericRecord, k: &str) -> String {
    r.values
        .iter()
        .find(|v| v.key == k)
        .map_or_else(String::new, |v| v.value.clone())
}

/// What HR's look reads once: the organization's language, today, the
/// people's names and the unfinished tasks' titles.
#[cfg(feature = "hr_workspace")]
struct HrSweep {
    lang: String,
    today: time::Date,
    names: std::collections::BTreeMap<String, String>,
    titles: std::collections::BTreeSet<String>,
}

#[cfg(feature = "hr_workspace")]
impl HrSweep {
    fn day(&self, n: i64) -> String {
        ymd(self.today + time::Duration::days(n))
    }

    fn words(&self, en: &str, fr: &str) -> String {
        hr_words(&self.lang, en, fr)
    }

    /// A task proposal, unless an unfinished task already has its title.
    #[allow(clippy::too_many_arguments)]
    fn task(
        &self,
        action: &'static str,
        dedupe: String,
        subject: &str,
        args: Vec<String>,
        title: &str,
        fields: (&str, &str, String),
        source: &str,
    ) -> Option<Candidate> {
        if self.titles.contains(&title.trim().to_lowercase()) {
            return None;
        }
        let (category, priority, due) = fields;
        Some(Candidate {
            kind: "record",
            action,
            dedupe,
            subject: vec![subject.to_owned()],
            args,
            payload: json!({
                "title": title.trim(), "category": category,
                "priority": priority, "due": due,
            }),
            sources: vec![source.to_owned()],
        })
    }

    fn person(&self, id: Option<&String>) -> String {
        id.and_then(|p| self.names.get(p))
            .cloned()
            .unwrap_or_default()
    }

    fn expiries(&self, records: &[crate::hr_more::HrGenericRecord]) -> Vec<Candidate> {
        let now = self.day(0);
        records
            .iter()
            .filter_map(|r| {
                let (name, ends) = (hr_field(r, "name"), hr_field(r, "expiry_date"));
                if ends.is_empty() || ends > self.day(HR_EXPIRY_DAYS) {
                    return None;
                }
                let person = self.person(r.person_id.as_ref());
                let what = if person.is_empty() {
                    name.clone()
                } else {
                    format!("{name} ({person})")
                };
                let title = self.words(&format!("Renew {what}"), &format!("Renouveler : {what}"));
                let priority = if ends <= self.day(7) {
                    "high"
                } else {
                    "medium"
                };
                let due = if ends < now {
                    now.clone()
                } else {
                    ends.clone()
                };
                self.task(
                    HR_RENEWAL_TASK,
                    format!("hr.expiry:{}:{ends}", r.id),
                    &r.id,
                    vec![name, person, ends],
                    &title,
                    ("renewal", priority, due),
                    &r.id,
                )
            })
            .collect()
    }

    fn policies(&self, policies: &[crate::hr_compliance::HrPolicy], every: u32) -> Vec<Candidate> {
        let every = i64::from(every.max(1));
        policies
            .iter()
            .filter_map(|p| {
                let last = p.last_reviewed.clone().unwrap_or_default();
                let why = match p.status.as_str() {
                    "needs_review" => "needs_review",
                    "missing" => "missing",
                    _ if last.is_empty() || last <= self.day(-every) => "overdue",
                    _ => return None,
                };
                let title = self.words(
                    &format!("Review the policy: {}", p.name),
                    &format!("Réviser la politique : {}", p.name),
                );
                let priority = if why == "missing" { "high" } else { "medium" };
                self.task(
                    HR_POLICY_TASK,
                    format!("hr.policy:{}:{why}:{last}", p.id),
                    &p.id,
                    vec![p.name.clone(), why.into(), last],
                    &title,
                    ("policy", priority, self.day(HR_POLICY_DUE_DAYS)),
                    &p.id,
                )
            })
            .collect()
    }

    /// Each person's latest review (records come newest first).
    fn reviews(&self, records: &[crate::hr_more::HrGenericRecord]) -> Vec<Candidate> {
        let now = self.day(0);
        let mut seen = std::collections::BTreeSet::new();
        records
            .iter()
            .filter_map(|r| {
                let pid = r.person_id.clone()?;
                if !seen.insert(pid.clone()) {
                    return None;
                }
                let next = hr_field(r, "next_review_date");
                if next.is_empty() || next > self.day(HR_REVIEW_DAYS) {
                    return None;
                }
                let person = self.person(Some(&pid));
                let title = self.words(
                    &format!("Performance review: {person}"),
                    &format!("Évaluation du rendement : {person}"),
                );
                let due = if next < now {
                    now.clone()
                } else {
                    next.clone()
                };
                self.task(
                    HR_REVIEW_TASK,
                    format!("hr.review:{pid}:{next}"),
                    &pid,
                    vec![person, next],
                    &title,
                    ("review", "medium", due),
                    &r.id,
                )
            })
            .collect()
    }

    /// A person starting soon (or just started), with no unfinished task
    /// in their name yet: their first weeks, as tasks approved together.
    fn onboarding(&self, people: &[crate::hr_work::HrPerson]) -> Vec<Candidate> {
        people
            .iter()
            .filter(|p| p.status == "active" && p.termination_date.is_none())
            .filter_map(|p| {
                let start = p.start_date.clone()?;
                let start = start.get(..10)?.to_owned();
                if start < self.day(-HR_ONBOARD_SINCE) || start > self.day(HR_ONBOARD_AHEAD) {
                    return None;
                }
                let name = p.name.trim();
                let low = name.to_lowercase();
                if name.is_empty() || self.titles.iter().any(|t| t.contains(&low)) {
                    return None;
                }
                let first = time::Date::parse(
                    &start,
                    time::macros::format_description!("[year]-[month]-[day]"),
                )
                .ok()?;
                let on = |n: i64| {
                    let d = ymd(first + time::Duration::days(n));
                    if d < self.day(0) { self.day(0) } else { d }
                };
                let mut steps = vec![
                    (
                        self.words(
                            &format!("Prepare {name}'s first day"),
                            &format!("Préparer la première journée de {name}"),
                        ),
                        "high",
                        on(-1),
                    ),
                    (
                        self.words(
                            &format!("Go over the policies with {name}"),
                            &format!("Passer en revue les politiques avec {name}"),
                        ),
                        "medium",
                        on(7),
                    ),
                    (
                        self.words(
                            &format!("30-day check-in with {name}"),
                            &format!("Rencontre des 30 jours avec {name}"),
                        ),
                        "medium",
                        on(30),
                    ),
                ];
                if let Some(end) = p.probation_end_date.as_deref().and_then(|d| d.get(..10)) {
                    steps.push((
                        self.words(
                            &format!("Probation review: {name}"),
                            &format!("Fin de la période d'essai : {name}"),
                        ),
                        "medium",
                        if end < self.day(0).as_str() {
                            self.day(0)
                        } else {
                            end.to_owned()
                        },
                    ));
                }
                Some(Candidate {
                    kind: "record",
                    action: HR_ONBOARDING,
                    dedupe: format!("hr.onboarding:{}:{start}", p.id),
                    subject: vec![p.id.clone()],
                    args: vec![name.to_owned(), start.clone(), steps.len().to_string()],
                    payload: json!({
                        "steps": steps.iter().map(|(title, priority, due)| json!({
                            "action": HR_TASK_STEP,
                            "args": [title, due],
                            "title": title, "category": "onboarding",
                            "priority": priority, "due": due,
                        })).collect::<Vec<_>>(),
                    }),
                    sources: vec![p.id.clone()],
                })
            })
            .collect()
    }

    fn overdue(&self, tasks: &[crate::hr_compliance::HrTask]) -> Vec<Candidate> {
        let now = self.day(0);
        let to = self.day(HR_MOVE_DAYS);
        tasks
            .iter()
            .filter(|t| hr_open(t))
            .filter_map(|t| {
                let due = t.due_date.clone().filter(|d| *d < now)?;
                Some(Candidate {
                    kind: "record",
                    action: HR_MOVE_DUE,
                    dedupe: format!("hr.overdue:{}:{due}", t.id),
                    subject: vec![t.id.clone()],
                    args: vec![t.title.clone(), due.clone(), to.clone()],
                    payload: json!({ "task": t.id, "from": due, "to": to }),
                    sources: vec![t.id.clone()],
                })
            })
            .collect()
    }
}

#[cfg(feature = "hr_workspace")]
impl Core {
    /// HR's proposals, all `record` (a task or a due date the team sees),
    /// so none ever runs alone. From the organization's records on the
    /// device, as of `today`:
    ///
    /// - **An expiry.** A certification or document that expires within
    ///   [`HR_EXPIRY_DAYS`] (or has): a `renewal` task due that day.
    /// - **A policy due for review.** Marked `needs_review` or `missing`,
    ///   or last reviewed longer ago than the organization's
    ///   `policy_review_days`: a `policy` task due in
    ///   [`HR_POLICY_DUE_DAYS`].
    /// - **A review coming up.** A person's latest review names a next date
    ///   within [`HR_REVIEW_DAYS`]: a `review` task due that day.
    /// - **An overdue task.** An unfinished task past its due date: a new
    ///   date [`HR_MOVE_DAYS`] from today.
    ///
    /// Nothing is proposed that the member could not write, and no task is
    /// proposed while an unfinished one of the same title exists.
    pub(crate) fn hr_agent_candidates(&self, today: time::Date) -> Result<Vec<Candidate>> {
        use crate::hr_work::Kind;
        if self.hr_active_membership()?.is_none() || self.hr_writer(Kind::Task).is_err() {
            return Ok(Vec::new());
        }
        let org = self.hr_organization()?;
        let tasks = self.hr_tasks()?;
        let sweep = HrSweep {
            lang: org.default_language.clone(),
            today,
            names: self
                .hr_people()?
                .into_iter()
                .map(|p| (p.id, p.name))
                .collect(),
            titles: tasks
                .iter()
                .filter(|t| hr_open(t))
                .map(|t| t.title.trim().to_lowercase())
                .collect(),
        };
        let people = self.hr_people()?;
        let mut out = Vec::new();
        out.extend(sweep.onboarding(&people));
        out.extend(sweep.expiries(&self.hr_records("expiry", None)?));
        out.extend(sweep.policies(&self.hr_policies()?, org.policy_review_days));
        out.extend(sweep.reviews(&self.hr_records("review", None)?));
        out.extend(sweep.overdue(&tasks));
        Ok(out)
    }

    pub(crate) fn hr_task_by_id(&self, id: &str) -> Result<Option<crate::hr_compliance::HrTask>> {
        Ok(self.hr_tasks()?.into_iter().find(|t| t.id == id))
    }

    fn hr_agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        use crate::hr_compliance::HrTask;
        let s = |k: &str| payload[k].as_str().unwrap_or_default().to_owned();
        match action {
            HR_RENEWAL_TASK | HR_POLICY_TASK | HR_REVIEW_TASK => {
                let title = s("title");
                // Checked again: no unfinished task of that title since.
                if self
                    .hr_tasks()?
                    .iter()
                    .any(|t| hr_open(t) && t.title.trim().eq_ignore_ascii_case(title.trim()))
                {
                    return Err(rejected("changed"));
                }
                let id = self.hr_save_task(HrTask {
                    title,
                    category: s("category"),
                    priority: s("priority"),
                    status: "open".into(),
                    due_date: Some(s("due")),
                    ..HrTask::default()
                })?;
                Ok(json!({ "task": id }))
            }
            crate::hr_actions::HR_ADVISOR_ACTION => self.hr_advisor_agent_do(payload),
            crate::hr_actions::HR_ADVISOR_PLAN => self.hr_advisor_plan_do(payload),
            HR_ONBOARDING => {
                // Each step a task, those whose title an unfinished task
                // already has left out; all or nothing written here.
                let open: std::collections::BTreeSet<String> = self
                    .hr_tasks()?
                    .iter()
                    .filter(|t| hr_open(t))
                    .map(|t| t.title.trim().to_lowercase())
                    .collect();
                let steps = payload["steps"].as_array().cloned().unwrap_or_default();
                let fresh: Vec<&Value> = steps
                    .iter()
                    .filter(|st| {
                        !open.contains(
                            &st["title"]
                                .as_str()
                                .unwrap_or_default()
                                .trim()
                                .to_lowercase(),
                        )
                    })
                    .collect();
                if fresh.is_empty() {
                    return Err(rejected("changed"));
                }
                let mut made = Vec::new();
                for st in fresh {
                    let g = |k: &str| st[k].as_str().unwrap_or_default().to_owned();
                    made.push(self.hr_save_task(HrTask {
                        title: g("title"),
                        category: g("category"),
                        priority: g("priority"),
                        status: "open".into(),
                        due_date: Some(g("due")),
                        ..HrTask::default()
                    })?);
                }
                Ok(json!({ "tasks": made }))
            }
            HR_MOVE_DUE => {
                let (id, from, to) = (s("task"), s("from"), s("to"));
                let mut t = self
                    .hr_task_by_id(&id)?
                    .filter(|t| !matches!(t.status.as_str(), "completed" | "cancelled"))
                    .ok_or_else(|| rejected("gone"))?;
                if t.due_date.as_deref() != Some(from.as_str()) {
                    return Err(rejected("changed"));
                }
                t.due_date = Some(to.clone());
                self.hr_save_task(t)?;
                Ok(json!({ "task": id, "from": from, "to": to }))
            }
            _ => Err(rejected("unknown_action")),
        }
    }

    fn hr_agent_can_undo(&self, action: &str, undo: &Value) -> Result<bool> {
        if action == crate::hr_actions::HR_ADVISOR_PLAN {
            return self.hr_advisor_plan_can_undo(undo);
        }
        if action == HR_ONBOARDING {
            // While any of its tasks is still untouched.
            let tasks = self.hr_tasks()?;
            return Ok(undo["tasks"].as_array().is_some_and(|ids| {
                ids.iter()
                    .filter_map(Value::as_str)
                    .any(|id| tasks.iter().any(|t| t.id == id && t.status == "open"))
            }));
        }
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        let Some(t) = self.hr_task_by_id(&s("task"))? else {
            return Ok(false);
        };
        Ok(match action {
            // A task made and not yet touched: it is cancelled, never
            // deleted (the team may have seen it).
            HR_RENEWAL_TASK | HR_POLICY_TASK | HR_REVIEW_TASK => t.status == "open",
            HR_MOVE_DUE => {
                !matches!(t.status.as_str(), "completed" | "cancelled")
                    && t.due_date.as_deref() == Some(s("to").as_str())
            }
            _ => false,
        })
    }

    fn hr_agent_undo(&self, action: &str, undo: &Value) -> Result<()> {
        if action == crate::hr_actions::HR_ADVISOR_PLAN {
            return self.hr_advisor_plan_undo(undo);
        }
        if action == HR_ONBOARDING {
            // The untouched ones are cancelled; one already worked on stays.
            for id in undo["tasks"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(Value::as_str)
            {
                if let Some(mut t) = self.hr_task_by_id(id)?.filter(|t| t.status == "open") {
                    t.status = "cancelled".into();
                    self.hr_save_task(t)?;
                }
            }
            return Ok(());
        }
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        let mut t = self
            .hr_task_by_id(&s("task"))?
            .ok_or_else(|| rejected("cannot_undo"))?;
        match action {
            HR_RENEWAL_TASK | HR_POLICY_TASK | HR_REVIEW_TASK => t.status = "cancelled".into(),
            HR_MOVE_DUE => t.due_date = Some(s("from")),
            _ => return Err(rejected("cannot_undo")),
        }
        self.hr_save_task(t)?;
        Ok(())
    }
}

#[cfg(all(test, feature = "shelf"))]
mod tests {
    use super::*;
    use crate::shelf::{LibraryCore, SNIFF_LEN, ShelfEdit};
    use crate::store::Store;

    fn library() -> LibraryCore {
        LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &[9; 32]).unwrap()
    }

    /// Keeps `bytes` as the app would (the chunks it would write are
    /// dropped: these tests never read an item back).
    fn keep(core: &LibraryCore, name: &str, bytes: &[u8]) -> String {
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
    fn edit(core: &LibraryCore, id: &str, f: impl FnOnce(&mut ShelfEdit)) {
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

    fn by(core: &LibraryCore, id: &str, author: &str) {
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
        core.borrow().agent_run_at(now).unwrap();
        let later = now + time::Duration::days(PROPOSAL_DAYS) + time::Duration::minutes(1);
        let run = core.borrow().agent_run_at(later).unwrap();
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
