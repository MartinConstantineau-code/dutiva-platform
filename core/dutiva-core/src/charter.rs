//! The Charter as the device sees it (Invest; phase 5 of
//! `docs/archive/plans/invest-native.md`): the holder's own investment policy,
//! the server's read of it against the live portfolio, the decision log
//! that asks "how did it go?" after an out-of-plan trade, and drop mode.
//!
//! Every verdict is the server's (AGENTS.md rule 3). The daily sweep
//! writes the Charter's state (`eval_state`): `in_policy`, `drifting`,
//! `breach`, `stale`, or `stress` once the portfolio has fallen past a
//! drop line the holder set. In stress the device opens plan-first: it
//! shows the words the holder wrote for this drop (the fired
//! pre-commitment) before any number. What the core works out is only
//! which Charter is in force and which waits (the Invest repo's
//! `activeCharter`, `waitingCharter`, `waitOver`), and which decisions are
//! due (`planAnswer`).
//!
//! Writes go to `invest-bot` and land once the server answers: signing a
//! draft (`sign-charter`, the holder's name and, from the second version
//! on, the reason for the change), confirming a risk edit made under
//! stress once its wait is over (`confirm-charter`), dropping one still
//! waiting (`withdraw-charter`), and answering a decision
//! (`answer-decision`). Writing the Charter itself (the builder and
//! Tally's interview) stays on the web for now.

use rusqlite::params;
use serde::Deserialize;
use serde_json::{Value, json};
use time::format_description::well_known::Rfc3339;
use time::macros::format_description;
use time::{Date, OffsetDateTime};
use uuid::Uuid;

use crate::error::{CoreError, Result};
use crate::ledger::InvestCoreRef;
use crate::store::Store;

/// Decisions the device keeps, newest first.
pub(crate) const DECISIONS_KEPT: u32 = 200;
/// What a decision's outcome may be.
pub const OUTCOMES: &[&str] = &["as_expected", "partly", "not_as_expected"];
/// What a falsification test's result may be at a review.
pub const REVIEW_RESULTS: &[&str] = &["held", "failed", "unclear"];
/// The fewest words a change's reason takes (`CHANGE_REASON_MIN_WORDS`).
pub const CHANGE_REASON_MIN_WORDS: u32 = 20;

const READ_AT: &str = "charter.read_at";

/// The stable operation id for one exact lifecycle mutation. Retrying the
/// same uncertain call carries the same id; changing any client-owned fact
/// mints a different one.
fn lifecycle_operation_id(action: &str, client: &Value) -> String {
    Uuid::new_v5(
        &Uuid::NAMESPACE_URL,
        format!("dutiva:invest-charter:{action}:{client}").as_bytes(),
    )
    .to_string()
}

// ── what the server sends ─────────────────────────────────────────────

/// One Charter version (`invest_charters`).
#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ServerCharter {
    /// Server id.
    pub id: String,
    /// 0 for a draft, then 1, 2, …
    pub version: i64,
    /// `draft`, `signed` or `superseded`.
    pub status: String,
    /// The articles, as the builder wrote them.
    pub body: Value,
    /// What changed and why (from version 2).
    pub change_reason: Option<String>,
    /// When it was signed.
    pub signed_at: Option<String>,
    /// The name it was signed with.
    pub signed_name: Option<String>,
    /// A risk edit made while markets were down: it waits.
    #[serde(default)]
    pub stress_edit: bool,
    /// When a waiting edit may be confirmed.
    pub effective_at: Option<String>,
    /// When it was confirmed.
    pub confirmed_at: Option<String>,
    /// The server's read: `draft`, `in_policy`, `drifting`, `breach`,
    /// `stale` or `stress`.
    pub eval_state: Option<String>,
    /// Its detail (monitors, the fired pre-commitment, the drop).
    pub eval_detail: Option<Value>,
    /// When the server last read it.
    pub last_evaluated_at: Option<String>,
    /// Server-owned admission revision. Older cached rows and hand-written
    /// fixtures may predate it; a draft without one cannot be compare-written.
    #[serde(default)]
    pub sync_revision: Option<i64>,
}

/// One entry in the decision log (`invest_decisions`).
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerDecision {
    /// Server id.
    pub id: String,
    /// `override` (an out-of-plan trade or a rule passed) or `review`.
    pub kind: String,
    /// What was done.
    pub what: String,
    /// Why, in the holder's words.
    pub why: String,
    /// What they expected.
    pub expected: Option<String>,
    /// When to ask how it went, `YYYY-MM-DD`.
    pub check_at: Option<String>,
    /// `as_expected`, `partly` or `not_as_expected`, once answered.
    pub outcome: Option<String>,
    /// Their note on it.
    pub outcome_note: Option<String>,
    /// When it was logged.
    pub created_at: String,
}

/// Everything one read brings.
#[derive(Debug, Clone, PartialEq, Default, Deserialize)]
pub struct ServerCharters {
    /// Every version, newest first.
    pub charters: Vec<ServerCharter>,
    /// Newest first.
    pub decisions: Vec<ServerDecision>,
}

// ── what the screens get ──────────────────────────────────────────────

/// A drop line the holder set, and what they wrote they'd do.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DropLineView {
    /// Below the portfolio's high, percent.
    pub drawdown_pct: String,
    /// In their own words.
    pub words: String,
}

/// One of the Charter's rules, as the server last read it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MonitorView {
    /// `drawdown`, `sleeve`, `theme`, `position`, `runway`, `room`,
    /// `overrides`, `review_days` or `unchecked_bet`.
    pub key: String,
    /// What it's about: a sleeve, a theme, a symbol.
    pub subject: Option<String>,
    /// `on_track`, `drifting`, `broken` or `unscanned`.
    pub status: String,
    /// Today's number and the limit, as the server wrote them.
    pub now: Option<String>,
    /// The limit.
    pub limit: String,
    /// `above`, `below` or `outside`.
    pub op: String,
}

/// One logged decision.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DecisionView {
    /// Server id.
    pub id: String,
    /// `override` or `review`.
    pub kind: String,
    /// What was done.
    pub what: String,
    /// Why.
    pub why: String,
    /// What they expected.
    pub expected: Option<String>,
    /// When to ask.
    pub check_at: Option<String>,
    /// Asked and not answered yet.
    pub due: bool,
    /// Once answered.
    pub outcome: Option<String>,
    /// Their note.
    pub note: Option<String>,
    /// When it was logged.
    pub created_at: String,
}

/// A risk edit signed under stress, waiting before it takes effect.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WaitingView {
    /// Server id.
    pub id: String,
    /// Its version.
    pub version: i64,
    /// When it may be confirmed.
    pub effective_at: Option<String>,
    /// The wait is over: it can be confirmed now.
    pub can_confirm: bool,
    /// What changed and why.
    pub reason: Option<String>,
}

/// The Charter, as the screens show it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CharterView {
    /// `none` (nothing written), `draft` (written, not signed), or the
    /// server's read of the Charter in force: `in_policy`, `drifting`,
    /// `breach`, `stale`, `stress`; `unscanned` before its first read.
    pub state: String,
    /// The version in force.
    pub version: Option<i64>,
    /// When it was signed, and by whom.
    pub signed_at: Option<String>,
    /// The name it was signed with.
    pub signed_name: Option<String>,
    /// Why it reads stale: `snapshot`, `review`, `rules_pack`,
    /// `rehearsal`.
    pub stale: Option<String>,
    /// In stress: how far below its high the portfolio is, percent.
    pub drawdown_pct: Option<String>,
    /// In stress: the drop line that was crossed, and the holder's words.
    pub fired: Option<DropLineView>,
    /// Every drop line, the deepest last.
    pub drop_lines: Vec<DropLineView>,
    /// The rules, what needs a look first.
    pub monitors: Vec<MonitorView>,
    /// The cooling-off before an out-of-plan trade, hours.
    pub cooling_off_hours: Option<u32>,
    /// The annual review's day, `YYYY-MM-DD`.
    pub annual_review: Option<String>,
    /// That day has come.
    pub review_due: bool,
    /// A risk edit waiting before it takes effect.
    pub waiting: Option<WaitingView>,
    /// A draft to sign (written on the web or with Tally).
    pub draft_id: Option<String>,
    /// Signing the draft needs a reason: a Charter is already in force.
    pub needs_reason: bool,
    /// Decisions due first, then the rest, newest first.
    pub decisions: Vec<DecisionView>,
    /// Decisions asking how they went.
    pub due: u32,
    /// Each goal as the server last read it at the base case.
    pub goals: Vec<GoalReadView>,
    /// When this device last read it; none before the first sync.
    pub read_at: Option<String>,
}

/// One goal as the server last read it (`eval_detail.goals`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct GoalReadView {
    /// The goal.
    pub id: String,
    /// Its name, as the Charter has it.
    pub name: String,
    /// `on_track`, `drifting`, `broken` or `unscanned`.
    pub status: String,
    /// Funded at the base case, percent.
    pub funded_pct: Option<String>,
    /// The yearly return it needs, percent; none when funded or unknown.
    pub required_pct: Option<String>,
    /// The base case it was read at, percent.
    pub base_pct: Option<String>,
}

const DAY_S: i64 = 86_400;

/// When the next annual review falls (`reviewClock`): a year after the
/// last one logged, else the Charter's own review day, else a year after
/// its own last review or its signing.
fn next_review(
    body: Option<&Value>,
    signed_at: Option<&str>,
    logged: Option<&str>,
) -> Option<OffsetDateTime> {
    let own = body
        .and_then(|b| b.pointer("/governance/lastReviewAt"))
        .and_then(Value::as_str)
        .and_then(instant);
    let logged = logged
        .and_then(instant)
        .filter(|l| own.is_none_or(|o| *l > o));
    if let Some(l) = logged {
        return Some(l + time::Duration::seconds(365 * DAY_S));
    }
    if let Some(day) = body
        .and_then(|b| b.pointer("/governance/annualReview"))
        .and_then(Value::as_str)
        .and_then(instant)
    {
        return Some(day);
    }
    own.or_else(|| signed_at.and_then(instant))
        .map(|t| t + time::Duration::seconds(365 * DAY_S))
}

fn instant(s: &str) -> Option<OffsetDateTime> {
    OffsetDateTime::parse(s.trim(), &Rfc3339).ok().or_else(|| {
        Date::parse(s.trim(), format_description!("[year]-[month]-[day]"))
            .ok()
            .map(|d| d.midnight().assume_utc())
    })
}

fn number(v: Option<&Value>) -> Option<String> {
    let v = v?;
    v.as_str().map(str::to_owned).or_else(|| {
        v.as_f64().map(|f| {
            let r = (f * 10.0).round() / 10.0;
            if r.fract() == 0.0 {
                format!("{r:.0}")
            } else {
                format!("{r:.1}")
            }
        })
    })
}

/// The Charter in force (`activeCharter`): the newest signed one that
/// isn't a risk edit still waiting.
fn active(rows: &[ServerCharter]) -> Option<&ServerCharter> {
    rows.iter()
        .filter(|r| r.status == "signed" && (!r.stress_edit || r.confirmed_at.is_some()))
        .max_by_key(|r| r.version)
}

/// A risk edit signed but not yet in force (`waitingCharter`).
fn waiting(rows: &[ServerCharter]) -> Option<&ServerCharter> {
    rows.iter()
        .find(|r| r.status == "signed" && r.stress_edit && r.confirmed_at.is_none())
}

fn drop_lines(body: &Value) -> Vec<(String, f64, String)> {
    let mut lines: Vec<(String, f64, String)> = body
        .pointer("/behaviour/precommitments")
        .and_then(Value::as_array)
        .map_or_default(|a| {
            a.iter()
                .filter_map(|p| {
                    Some((
                        p.get("id")?.as_str()?.to_owned(),
                        p.get("drawdownPct")?.as_f64()?,
                        p.get("myWords")
                            .and_then(Value::as_str)
                            .unwrap_or_default()
                            .to_owned(),
                    ))
                })
                .collect()
        });
    lines.sort_by(|a, b| a.1.total_cmp(&b.1));
    lines
}

fn monitor_rank(status: &str) -> u8 {
    match status {
        "broken" => 0,
        "drifting" => 1,
        "unscanned" => 2,
        _ => 3,
    }
}

#[allow(clippy::too_many_lines)]
fn view(c: &ServerCharters, now: OffsetDateTime) -> CharterView {
    let in_force = active(&c.charters);
    let draft = c
        .charters
        .iter()
        .filter(|r| r.status == "draft")
        .max_by_key(|r| r.version);
    let state = match in_force {
        Some(a) => a
            .eval_state
            .clone()
            .filter(|s| !s.is_empty())
            .unwrap_or_else(|| "unscanned".into()),
        None if draft.is_some() => "draft".into(),
        None => "none".into(),
    };
    let detail = in_force.and_then(|a| a.eval_detail.as_ref());
    let body = in_force.map(|a| &a.body);
    let lines = body.map_or_default(drop_lines);
    let fired_id = detail
        .and_then(|d| d.get("precommitmentId"))
        .and_then(Value::as_str);
    let fired = (state == "stress")
        .then(|| {
            fired_id
                .and_then(|id| lines.iter().find(|l| l.0 == id))
                .map(|l| DropLineView {
                    drawdown_pct: number(Some(&json!(l.1))).unwrap_or_default(),
                    words: l.2.clone(),
                })
        })
        .flatten();
    let mut monitors: Vec<MonitorView> = detail
        .and_then(|d| d.get("monitors"))
        .and_then(Value::as_array)
        .map_or_default(|a| {
            a.iter()
                .map(|m| MonitorView {
                    key: m
                        .get("key")
                        .and_then(Value::as_str)
                        .unwrap_or_default()
                        .into(),
                    subject: m.get("ref").and_then(Value::as_str).map(str::to_owned),
                    status: m
                        .get("status")
                        .and_then(Value::as_str)
                        .unwrap_or("unscanned")
                        .into(),
                    now: number(m.get("now").filter(|v| !v.is_null())),
                    limit: number(m.get("limit")).unwrap_or_default(),
                    op: m
                        .get("op")
                        .and_then(Value::as_str)
                        .unwrap_or("above")
                        .into(),
                })
                .collect()
        });
    monitors.sort_by_key(|m| monitor_rank(&m.status));
    let annual_review = body
        .and_then(|b| b.pointer("/governance/annualReview"))
        .and_then(Value::as_str)
        .map(str::to_owned);
    // Due from thirty days before its day (`reviewDue`).
    let logged = c
        .decisions
        .iter()
        .filter(|d| d.kind == "review")
        .map(|d| d.created_at.as_str())
        .max();
    let review_due = in_force.is_some_and(|a| {
        next_review(Some(&a.body), a.signed_at.as_deref(), logged)
            .is_some_and(|next| next - time::Duration::seconds(30 * DAY_S) <= now)
    });
    let names: Vec<(String, String)> = body
        .and_then(|b| b.get("goals"))
        .and_then(Value::as_array)
        .map_or_default(|a| {
            a.iter()
                .filter_map(|g| {
                    Some((
                        g.get("id")?.as_str()?.to_owned(),
                        g.get("name")
                            .and_then(Value::as_str)
                            .unwrap_or_default()
                            .to_owned(),
                    ))
                })
                .collect()
        });
    let goals = detail
        .and_then(|d| d.get("goals"))
        .and_then(Value::as_array)
        .map_or_default(|a| {
            a.iter()
                .filter_map(|g| {
                    let id = g.get("id")?.as_str()?.to_owned();
                    let name = names.iter().find(|(i, _)| *i == id)?.1.clone();
                    Some(GoalReadView {
                        status: g
                            .get("status")
                            .and_then(Value::as_str)
                            .unwrap_or("unscanned")
                            .into(),
                        funded_pct: g
                            .get("fundedRatio")
                            .and_then(Value::as_f64)
                            .map(|r| crate::charter_draft::num(r * 100.0, 0)),
                        required_pct: number(g.get("requiredPct").filter(|v| !v.is_null())),
                        base_pct: number(g.get("basePct").filter(|v| !v.is_null())),
                        id,
                        name,
                    })
                })
                .collect()
        });
    let wait = waiting(&c.charters).map(|w| WaitingView {
        id: w.id.clone(),
        version: w.version,
        effective_at: w.effective_at.clone(),
        can_confirm: w
            .effective_at
            .as_deref()
            .and_then(instant)
            .is_none_or(|t| t <= now),
        reason: w.change_reason.clone(),
    });
    let mut decisions: Vec<DecisionView> = c
        .decisions
        .iter()
        .map(|d| DecisionView {
            due: d.outcome.is_none()
                && d.check_at
                    .as_deref()
                    .and_then(instant)
                    .is_some_and(|t| t <= now),
            id: d.id.clone(),
            kind: d.kind.clone(),
            what: d.what.clone(),
            why: d.why.clone(),
            expected: d.expected.clone(),
            check_at: d.check_at.clone(),
            outcome: d.outcome.clone(),
            note: d.outcome_note.clone(),
            created_at: d.created_at.clone(),
        })
        .collect();
    decisions.sort_by(|a, b| {
        b.due
            .cmp(&a.due)
            .then_with(|| b.created_at.cmp(&a.created_at))
    });
    let due = u32::try_from(decisions.iter().filter(|d| d.due).count()).unwrap_or(u32::MAX);
    CharterView {
        state,
        version: in_force.map(|a| a.version),
        signed_at: in_force.and_then(|a| a.signed_at.clone()),
        signed_name: in_force.and_then(|a| a.signed_name.clone()),
        stale: detail
            .and_then(|d| d.get("stale"))
            .and_then(Value::as_str)
            .map(str::to_owned),
        drawdown_pct: (state_is(in_force, "stress"))
            .then(|| number(detail.and_then(|d| d.get("drawdownPct"))))
            .flatten(),
        fired,
        drop_lines: lines
            .iter()
            .map(|l| DropLineView {
                drawdown_pct: number(Some(&json!(l.1))).unwrap_or_default(),
                words: l.2.clone(),
            })
            .collect(),
        monitors,
        cooling_off_hours: body
            .and_then(|b| b.pointer("/behaviour/coolingOffHours"))
            .and_then(Value::as_u64)
            .and_then(|h| u32::try_from(h).ok()),
        annual_review,
        review_due,
        waiting: wait,
        draft_id: draft.map(|d| d.id.clone()),
        needs_reason: in_force.is_some(),
        decisions,
        due,
        goals,
        read_at: None,
    }
}

fn state_is(c: Option<&ServerCharter>, s: &str) -> bool {
    c.and_then(|c| c.eval_state.as_deref()) == Some(s)
}

impl Store {
    /// Replaces the device's copy of the Charter with what the server
    /// sent, in one step.
    pub(crate) fn replace_charters(&mut self, c: &ServerCharters) -> Result<()> {
        let tx = self.conn.transaction()?;
        tx.execute_batch("DELETE FROM charters; DELETE FROM decisions;")?;
        for r in &c.charters {
            tx.execute(
                "INSERT INTO charters (id, version, status, body, change_reason, signed_at,
                   signed_name, stress_edit, effective_at, confirmed_at, eval_state,
                   eval_detail, last_evaluated_at, sync_revision)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14)",
                params![
                    r.id,
                    r.version,
                    r.status,
                    r.body.to_string(),
                    r.change_reason,
                    r.signed_at,
                    r.signed_name,
                    r.stress_edit,
                    r.effective_at,
                    r.confirmed_at,
                    r.eval_state,
                    r.eval_detail.as_ref().map(Value::to_string),
                    r.last_evaluated_at,
                    r.sync_revision
                ],
            )?;
        }
        for d in c.decisions.iter().take(DECISIONS_KEPT as usize) {
            tx.execute(
                "INSERT INTO decisions (id, kind, what, why, expected, check_at, outcome,
                   outcome_note, created_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
                params![
                    d.id,
                    d.kind,
                    d.what,
                    d.why,
                    d.expected,
                    d.check_at,
                    d.outcome,
                    d.outcome_note,
                    d.created_at
                ],
            )?;
        }
        tx.execute(
            "INSERT INTO meta (key, value) VALUES (?1, ?2)
             ON CONFLICT (key) DO UPDATE SET value = excluded.value",
            params![
                READ_AT,
                OffsetDateTime::now_utc()
                    .format(&Rfc3339)
                    .unwrap_or_default()
            ],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// The Charter in force reads `stress`: the server says a drop line
    /// was crossed (drop mode).
    pub(crate) fn charter_in_stress(&self) -> Result<bool> {
        Ok(state_is(
            active(&self.stored_charters()?.charters),
            "stress",
        ))
    }

    pub(crate) fn stored_charters(&self) -> Result<ServerCharters> {
        let charters = self
            .conn
            .prepare(
                "SELECT id, version, status, body, change_reason, signed_at, signed_name,
                   stress_edit, effective_at, confirmed_at, eval_state, eval_detail,
                   last_evaluated_at, sync_revision FROM charters ORDER BY version DESC, id",
            )?
            .query_map([], |r| {
                Ok(ServerCharter {
                    id: r.get(0)?,
                    version: r.get(1)?,
                    status: r.get(2)?,
                    body: serde_json::from_str(&r.get::<_, String>(3)?).unwrap_or(Value::Null),
                    change_reason: r.get(4)?,
                    signed_at: r.get(5)?,
                    signed_name: r.get(6)?,
                    stress_edit: r.get(7)?,
                    effective_at: r.get(8)?,
                    confirmed_at: r.get(9)?,
                    eval_state: r.get(10)?,
                    eval_detail: r
                        .get::<_, Option<String>>(11)?
                        .and_then(|s| serde_json::from_str(&s).ok()),
                    last_evaluated_at: r.get(12)?,
                    sync_revision: r.get(13)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        let decisions = self
            .conn
            .prepare(
                "SELECT id, kind, what, why, expected, check_at, outcome, outcome_note,
                   created_at FROM decisions ORDER BY created_at DESC, id",
            )?
            .query_map([], |r| {
                Ok(ServerDecision {
                    id: r.get(0)?,
                    kind: r.get(1)?,
                    what: r.get(2)?,
                    why: r.get(3)?,
                    expected: r.get(4)?,
                    check_at: r.get(5)?,
                    outcome: r.get(6)?,
                    outcome_note: r.get(7)?,
                    created_at: r.get(8)?,
                })
            })?
            .collect::<std::result::Result<Vec<_>, _>>()?;
        Ok(ServerCharters {
            charters,
            decisions,
        })
    }
}

fn refusal(body: &Value) -> CoreError {
    CoreError::Rejected(
        body.get("error")
            .and_then(Value::as_str)
            .unwrap_or("unknown")
            .to_owned(),
    )
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl InvestCoreRef<'_> {
    fn charter_only(&self) -> Result<()> {
        if self.remote.domain() == "invest" {
            Ok(())
        } else {
            Err(CoreError::InvalidMessage)
        }
    }

    /// Reads the Charter whole and replaces the device's copy (a step of
    /// Invest's sync). A failed read keeps the last copy.
    pub(crate) fn read_charters(&self, session: &crate::remote::Session) -> Result<()> {
        // The draft's unsent edits go first; offline they stay on the
        // device, kept over the server's copy.
        let _ = self.save_charter_draft();
        // Persist the unsent working copy before the server rows replace
        // this table. The rows remain server truth; the sidecar is the
        // member's conflicted work.
        let _ = self.unsent_draft()?;
        let c = self.remote.fetch_charters(&session.access_token)?;
        self.db().replace_charters(&c)
    }

    /// The Charter as of `now` (RFC 3339; the device's clock when empty).
    ///
    /// # Errors
    /// [`CoreError::InvalidMessage`] for a bad time or another product; a
    /// store failure.
    pub(crate) fn charter(&self, now: &str) -> Result<CharterView> {
        self.charter_only()?;
        let now = if now.is_empty() {
            OffsetDateTime::now_utc()
        } else {
            instant(now).ok_or(CoreError::InvalidMessage)?
        };
        let db = self.db();
        let mut v = view(&db.stored_charters()?, now);
        v.read_at = db.meta_get(READ_AT)?;
        Ok(v)
    }

    fn charter_bot(&self, body: &Value) -> Result<()> {
        let session = self.fresh_session()?;
        let call = |token: &str| self.remote.invest_bot(token, body);
        let (status, answer) = match call(&session.access_token) {
            Err(CoreError::SignedOut) => call(&self.renew(&session)?.access_token)?,
            other => other?,
        };
        if !(200..300).contains(&status) {
            return Err(refusal(&answer));
        }
        // The Charter's change lands once the server has it: read again.
        let _ = self.sync();
        Ok(())
    }

    /// Signs the draft with the holder's `name` (`sign-charter`); from the
    /// second version on, `reason` says what changed and why (twenty words
    /// at least). A risk edit made while markets are down waits seven days
    /// before it takes effect; the server decides.
    ///
    /// # Errors
    /// `Rejected`: `draft_not_found`, `name_required`, `reason_required`,
    /// the server's own (`charter_not_ready`, `charter_waiting`); the
    /// online errors.
    pub(crate) fn sign_charter(
        &self,
        draft_id: &str,
        name: &str,
        reason: Option<&str>,
    ) -> Result<()> {
        self.charter_only()?;
        let name = name.trim();
        if name.is_empty() {
            return Err(CoreError::Rejected("name_required".into()));
        }
        let stored = self.db().stored_charters()?;
        if !stored
            .charters
            .iter()
            .any(|c| c.id == draft_id && c.status == "draft")
        {
            return Err(CoreError::Rejected("draft_not_found".into()));
        }
        let reason = reason.map_or_default(str::trim);
        if active(&stored.charters).is_some()
            && crate::trades::reason_words(reason) < CHANGE_REASON_MIN_WORDS
        {
            return Err(CoreError::Rejected("reason_required".into()));
        }
        // What was typed last is what gets signed. Its admitted body and
        // server revision are part of the signing operation's identity, so a
        // retry after a lost response is exact while a later edit is a new
        // mutation.
        self.save_charter_draft()?;
        let signed = self.db().stored_charters()?;
        let draft = signed
            .charters
            .iter()
            .find(|c| c.id == draft_id && c.status == "draft")
            .ok_or_else(|| CoreError::Rejected("draft_not_found".into()))?;
        let base_revision = draft
            .sync_revision
            .ok_or_else(|| CoreError::Rejected("sync_conflict".into()))?;
        let client = json!({
            "draftId": draft_id,
            "name": name,
            "reason": reason,
            "review": Value::Null,
            "baseRevision": base_revision,
            "body": draft.body.clone(),
        });
        self.charter_bot(&json!({
            "action": "sign-charter",
            "operationId": lifecycle_operation_id("sign", &client),
            "draftId": draft_id,
            "name": name,
            "reason": reason,
            "baseRevision": base_revision,
            "body": draft.body.clone(),
        }))
    }

    /// Signs the draft as the annual review (`sign-charter` with
    /// `review`): every falsification test answered `held`, `failed` or
    /// `unclear`. The server sets the next review a year on and logs the
    /// review in the decision log.
    ///
    /// # Errors
    /// `Rejected`: `review_incomplete`, and [`Core::sign_charter`]'s.
    pub(crate) fn sign_charter_review(
        &self,
        draft_id: &str,
        name: &str,
        reason: Option<&str>,
        answers: &[(String, String)],
    ) -> Result<()> {
        self.charter_only()?;
        let stored = self.db().stored_charters()?;
        let draft = stored
            .charters
            .iter()
            .find(|c| c.id == draft_id && c.status == "draft")
            .ok_or_else(|| CoreError::Rejected("draft_not_found".into()))?;
        // The tests of the version being signed: the ones the server checks.
        let tests: Vec<&str> = draft
            .body
            .pointer("/governance/falsification")
            .and_then(Value::as_array)
            .map_or_default(|a| {
                a.iter()
                    .filter(|t| {
                        t.get("text")
                            .and_then(Value::as_str)
                            .is_some_and(|x| !x.trim().is_empty())
                    })
                    .filter_map(|t| t.get("id").and_then(Value::as_str))
                    .collect()
            });
        let mut review = Vec::new();
        for id in tests {
            let Some((_, result)) = answers.iter().find(|(a, _)| a == id) else {
                return Err(CoreError::Rejected("review_incomplete".into()));
            };
            if !REVIEW_RESULTS.contains(&result.as_str()) {
                return Err(CoreError::Rejected("review_incomplete".into()));
            }
            review.push(json!({ "id": id, "result": result }));
        }
        let name = name.trim();
        if name.is_empty() {
            return Err(CoreError::Rejected("name_required".into()));
        }
        let reason = reason.map_or_default(str::trim);
        if active(&stored.charters).is_some()
            && crate::trades::reason_words(reason) < CHANGE_REASON_MIN_WORDS
        {
            return Err(CoreError::Rejected("reason_required".into()));
        }
        self.save_charter_draft()?;
        let signed = self.db().stored_charters()?;
        let draft = signed
            .charters
            .iter()
            .find(|c| c.id == draft_id && c.status == "draft")
            .ok_or_else(|| CoreError::Rejected("draft_not_found".into()))?;
        let base_revision = draft
            .sync_revision
            .ok_or_else(|| CoreError::Rejected("sync_conflict".into()))?;
        let review_json = json!(review.clone());
        let client = json!({
            "draftId": draft_id,
            "name": name,
            "reason": reason,
            "review": review_json,
            "baseRevision": base_revision,
            "body": draft.body.clone(),
        });
        self.charter_bot(&json!({
            "action": "sign-charter",
            "operationId": lifecycle_operation_id("sign", &client),
            "draftId": draft_id,
            "name": name,
            "reason": reason,
            "review": review,
            "baseRevision": base_revision,
            "body": draft.body.clone(),
        }))
    }

    /// Confirms a risk edit once its wait is over (`confirm-charter`).
    ///
    /// # Errors
    /// `Rejected`: `nothing_waiting`, `still_waiting`; the online errors.
    pub(crate) fn confirm_charter(&self, id: &str) -> Result<()> {
        self.charter_only()?;
        let stored = self.db().stored_charters()?;
        let Some(w) = waiting(&stored.charters).filter(|w| w.id == id) else {
            return Err(CoreError::Rejected("nothing_waiting".into()));
        };
        let over = w
            .effective_at
            .as_deref()
            .and_then(instant)
            .is_none_or(|t| t <= OffsetDateTime::now_utc());
        if !over {
            return Err(CoreError::Rejected("still_waiting".into()));
        }
        let client = json!({ "id": id });
        self.charter_bot(&json!({
            "action": "confirm-charter",
            "operationId": lifecycle_operation_id("confirm", &client),
            "id": id,
        }))
    }

    /// Drops a risk edit still waiting: the version in force stays
    /// (`withdraw-charter`).
    ///
    /// # Errors
    /// `Rejected`: `nothing_waiting`; the online errors.
    pub(crate) fn withdraw_charter(&self, id: &str) -> Result<()> {
        self.charter_only()?;
        let stored = self.db().stored_charters()?;
        if waiting(&stored.charters).is_none_or(|w| w.id != id) {
            return Err(CoreError::Rejected("nothing_waiting".into()));
        }
        let client = json!({ "id": id });
        self.charter_bot(&json!({
            "action": "withdraw-charter",
            "operationId": lifecycle_operation_id("withdraw", &client),
            "id": id,
        }))
    }

    /// How a logged decision went: `as_expected`, `partly` or
    /// `not_as_expected`, with an optional note (`answer-decision`).
    ///
    /// # Errors
    /// `Rejected`: `bad_outcome`, `decision_not_found`,
    /// `decision_not_due`, `decision_answered`; the online errors.
    pub(crate) fn answer_decision(
        &self,
        id: &str,
        outcome: &str,
        note: Option<&str>,
    ) -> Result<()> {
        self.charter_only()?;
        if !OUTCOMES.contains(&outcome) {
            return Err(CoreError::Rejected("bad_outcome".into()));
        }
        let v = view(&self.db().stored_charters()?, OffsetDateTime::now_utc());
        let Some(d) = v.decisions.iter().find(|d| d.id == id) else {
            return Err(CoreError::Rejected("decision_not_found".into()));
        };
        if d.outcome.is_some() {
            return Err(CoreError::Rejected("decision_answered".into()));
        }
        if !d.due {
            return Err(CoreError::Rejected("decision_not_due".into()));
        }
        let note = note.map(str::trim).filter(|n| !n.is_empty());
        let client = json!({
            "id": id,
            "outcome": outcome,
            "note": note,
        });
        self.charter_bot(&json!({
            "action": "answer-decision",
            "operationId": lifecycle_operation_id("answer", &client),
            "id": id,
            "outcome": outcome,
            "note": note,
        }))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn charter(id: &str, version: i64, status: &str) -> ServerCharter {
        ServerCharter {
            id: id.into(),
            version,
            status: status.into(),
            body: json!({
                "behaviour": {
                    "coolingOffHours": 48,
                    "precommitments": [
                        { "id": "p2", "drawdownPct": 30, "myWords": "I keep my contributions going." },
                        { "id": "p1", "drawdownPct": 15, "myWords": "I read my check-ups before anything." },
                    ],
                },
                "governance": { "annualReview": "2026-11-01" },
            }),
            change_reason: None,
            signed_at: Some("2026-01-10T10:00:00Z".into()),
            signed_name: Some("Sam".into()),
            stress_edit: false,
            effective_at: None,
            confirmed_at: None,
            eval_state: Some("stress".into()),
            eval_detail: Some(json!({
                "state": "stress",
                "precommitmentId": "p1",
                "drawdownPct": 17.26,
                "monitors": [
                    { "key": "sleeve", "ref": "core", "status": "on_track", "op": "below", "limit": 60, "now": 64.2 },
                    { "key": "position", "ref": "SHOP.TO", "status": "broken", "op": "above", "limit": 10, "now": 14.1 },
                ],
            })),
            last_evaluated_at: Some("2026-11-20T06:00:00Z".into()),
            sync_revision: Some(1),
        }
    }

    fn at(s: &str) -> OffsetDateTime {
        instant(s).unwrap()
    }

    #[test]
    fn in_stress_the_crossed_line_and_the_holders_words_come_first() {
        let c = ServerCharters {
            charters: vec![charter("c1", 1, "signed")],
            decisions: vec![
                ServerDecision {
                    id: "d1".into(),
                    kind: "override".into(),
                    what: "buy 10 SHOP.TO".into(),
                    why: "…".into(),
                    expected: None,
                    check_at: Some("2026-11-15".into()),
                    outcome: None,
                    outcome_note: None,
                    created_at: "2026-08-17T10:00:00Z".into(),
                },
                ServerDecision {
                    id: "d2".into(),
                    kind: "override".into(),
                    what: "sell 5 VTI".into(),
                    why: "…".into(),
                    expected: None,
                    check_at: Some("2027-02-01".into()),
                    outcome: None,
                    outcome_note: None,
                    created_at: "2026-11-01T10:00:00Z".into(),
                },
            ],
        };
        let v = view(&c, at("2026-11-21T12:00:00Z"));
        assert_eq!(v.state, "stress");
        assert_eq!(v.drawdown_pct.as_deref(), Some("17.3"));
        let fired = v.fired.unwrap();
        assert_eq!(fired.drawdown_pct, "15");
        assert_eq!(fired.words, "I read my check-ups before anything.");
        assert_eq!(v.drop_lines[0].drawdown_pct, "15");
        assert_eq!(v.monitors[0].subject.as_deref(), Some("SHOP.TO"));
        assert_eq!(v.monitors[0].now.as_deref(), Some("14.1"));
        assert_eq!(v.cooling_off_hours, Some(48));
        assert!(v.review_due);
        assert_eq!((v.decisions[0].id.as_str(), v.due), ("d1", 1));
        assert!(!v.decisions[1].due);
    }

    #[test]
    fn a_waiting_risk_edit_is_not_in_force_until_confirmed() {
        let mut edit = charter("c2", 2, "signed");
        edit.stress_edit = true;
        edit.effective_at = Some("2026-11-25T00:00:00Z".into());
        edit.eval_state = None;
        let mut first = charter("c1", 1, "signed");
        first.eval_state = Some("in_policy".into());
        let c = ServerCharters {
            charters: vec![edit, first, charter("d", 0, "draft")],
            decisions: vec![],
        };
        let v = view(&c, at("2026-11-21T12:00:00Z"));
        assert_eq!((v.state.as_str(), v.version), ("in_policy", Some(1)));
        let w = v.waiting.unwrap();
        assert_eq!(w.id, "c2");
        assert!(!w.can_confirm);
        assert!(
            view(&c, at("2026-11-26T00:00:00Z"))
                .waiting
                .unwrap()
                .can_confirm
        );
        assert_eq!(v.draft_id.as_deref(), Some("d"));
        assert!(v.needs_reason);
        let none = view(&ServerCharters::default(), at("2026-11-21T12:00:00Z"));
        assert_eq!(none.state, "none");
    }
}
