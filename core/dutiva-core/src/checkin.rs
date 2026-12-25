//! The daily check-in: how the member is arriving today, in their own words.
//! Wellness only; the server's table is `portal_checkins` (one row per
//! member per day, Wellness repo `supabase/migrations`).
//!
//! The rules live here, not in the apps:
//! - one check-in per calendar day, the member's own day as the device
//!   reads it (the web app does the same);
//! - mood, energy and sensory load are 1 to 5, each optional; the note is
//!   trimmed and an empty one is no note; something must be said;
//! - saving replaces mood, energy, sensory load, note and who may read
//!   it, as the web's Save does, and keeps the day's mode (picked
//!   elsewhere);
//! - who may read it is the member's per-entry choice (S2d), the same
//!   two states as a journal page or a record item: "Just me" or "Mira
//!   may read". It is stored with the check-in and syncs with it, so the
//!   server can keep a "Just me" check-in out of Mira's contexts; it
//!   governs Mira's access, not storage — the note still syncs to
//!   `portal_checkins`. "Mira may read" is the default, as the note was
//!   disclosed Mira-readable before the choice existed.
//! - the device keeps the last [`KEPT`] days. A save is queued by revision
//!   and sent by [`crate::Core::sync`]; a save made while one is sending
//!   stays queued, so the latest words always reach the server;
//! - the day's mode (`full`, `steady`, `low`) is the member's pick, never
//!   inferred, and goes out on its own queue: it never carries the words,
//!   and the words never carry it.

use rusqlite::{OptionalExtension, Transaction, params};
use serde::Deserialize;
use time::format_description::well_known::Rfc3339;
use time::{Date, OffsetDateTime};
use uuid::Uuid;

use crate::error::{CoreError, Result};
use crate::store::{SQLITE_NEW_UUID, Store};
use crate::wellness_work::WellnessCoreRef;

/// Check-ins the device keeps (twelve weeks, what the mood chart reads).
pub(crate) const KEPT: u32 = 84;

/// The modes a day can be, picked by the member (never inferred).
const DAY_MODES: [&str; 3] = ["full", "steady", "low"];

/// One day's check-in as a screen shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckinView {
    /// `YYYY-MM-DD`, the member's own calendar day.
    pub day: String,
    /// 1 (heavy) to 5 (bright); the app shows words, never the number.
    pub mood: Option<u8>,
    /// 1 (drained) to 5 (full).
    pub energy: Option<u8>,
    /// 1 (quiet) to 5 (too much); the app shows words, never the number.
    pub sensory_load: Option<u8>,
    /// Mira may read this check-in ("Mira may read"); false is "Just me".
    /// The default, and what rows written before the choice read as: the
    /// note was disclosed Mira-readable, so "Mira may read" keeps
    /// today's behaviour.
    pub mira_reads: bool,
    /// In the member's words; Mira may read it when `mira_reads` says so.
    pub note: Option<String>,
    /// `full`, `steady` or `low`, when the member picked one.
    pub day_mode: Option<String>,
    /// Saved here; the server does not have this version yet.
    pub pending_sync: bool,
    /// The server refused this content version, with its code. Saving again retries.
    pub refused: Option<String>,
    /// The server refused the day-mode version, with its code. This is transport
    /// state, never member-facing copy.
    pub mode_refused: Option<String>,
}

/// What the server receives for one day.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckinPush {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// 1 to 5, or none.
    pub mood: Option<u8>,
    /// 1 to 5, or none.
    pub energy: Option<u8>,
    /// 1 to 5, or none.
    pub sensory_load: Option<u8>,
    /// "Mira may read" (true) or "Just me" (false): the member's choice
    /// for this check-in, kept as set. What the server's column holds.
    pub mira_reads: bool,
    /// Whether Mira may read it now: the member's choice, and the mood
    /// chart's journey switch. Only this is what portal-embed is asked
    /// — index or withdraw — so closing the mood chart withdraws the
    /// check-in without rewriting the choice above.
    pub mira_may_read: bool,
    /// Trimmed; none when empty.
    pub note: Option<String>,
    /// Durable idempotence identity for this exact content revision.
    pub operation_id: String,
    /// The content revision the server last issued for this day; none means
    /// the server is not yet known to have admitted content there.
    pub base_revision: Option<i64>,
}

/// One row of the server's `portal_checkins`, as read.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerCheckin {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// 1 to 5, or none.
    pub mood: Option<u8>,
    /// 1 to 5, or none.
    pub energy: Option<u8>,
    /// 1 to 5, or none.
    pub sensory_load: Option<u8>,
    /// "Mira may read" (true) or "Just me" (false); none on a row written
    /// before the server held it — read as true, today's behaviour.
    #[serde(default)]
    pub mira_reads: Option<bool>,
    /// The member's note.
    pub note: Option<String>,
    /// `full`, `steady` or `low`.
    pub day_mode: Option<String>,
    /// When the server last changed the row.
    pub updated_at: String,
}

/// The server's synchronization authority for one check-in day. A state
/// row can survive the physical check-in when a mode-only day is cleared.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerCheckinState {
    /// `YYYY-MM-DD`.
    pub day: String,
    /// Authoritative content revision, when content was ever admitted.
    pub content_revision: Option<i64>,
    /// Authoritative day-mode revision, when a mode operation was ever admitted.
    pub mode_revision: Option<i64>,
}

/// A queued save: the day and the revision being sent.
pub(crate) struct Queued {
    pub(crate) revision: i64,
    pub(crate) push: CheckinPush,
}

#[cfg(feature = "guide")]
struct QueuedMode {
    day: String,
    revision: i64,
    mode: Option<String>,
    operation_id: String,
    base_revision: Option<i64>,
}

/// `YYYY-MM-DD`, and a real date.
pub(crate) fn valid_day(day: &str) -> bool {
    let b = day.as_bytes();
    if b.len() != 10 || b[4] != b'-' || b[7] != b'-' {
        return false;
    }
    let num = |r: std::ops::Range<usize>| {
        day.get(r)
            .filter(|s| s.bytes().all(|c| c.is_ascii_digit()))
            .and_then(|s| s.parse::<u16>().ok())
    };
    let (Some(y), Some(m), Some(d)) = (num(0..4), num(5..7), num(8..10)) else {
        return false;
    };
    let (Ok(m), Ok(d)) = (u8::try_from(m), u8::try_from(d)) else {
        return false;
    };
    let y = i32::from(y);
    time::Month::try_from(m).is_ok_and(|m| Date::from_calendar_date(y, m, d).is_ok())
}

fn valid_scale(v: Option<u8>) -> bool {
    v.is_none_or(|n| (1..=5).contains(&n))
}

fn now() -> String {
    OffsetDateTime::now_utc()
        .format(&Rfc3339)
        .unwrap_or_default()
}

impl Store {
    fn checkin(&self, day: &str) -> Result<Option<CheckinView>> {
        Ok(self
            .conn
            .query_row(
                "SELECT day, mood, energy, sensory_load, mira_reads, note, day_mode,
                        (revision > sent OR error IS NOT NULL)
                        OR (mode_revision > mode_sent OR mode_error IS NOT NULL), error, mode_error
                 FROM checkins WHERE day = ?1",
                [day],
                |r| {
                    Ok(CheckinView {
                        day: r.get(0)?,
                        mood: r.get(1)?,
                        energy: r.get(2)?,
                        sensory_load: r.get(3)?,
                        mira_reads: r.get(4)?,
                        note: r.get(5)?,
                        day_mode: r.get(6)?,
                        pending_sync: r.get(7)?,
                        refused: r.get(8)?,
                        mode_refused: r.get(9)?,
                    })
                },
            )
            .optional()?)
    }

    fn recent_checkins(&self) -> Result<Vec<CheckinView>> {
        let days: Vec<String> = self
            .conn
            .prepare("SELECT day FROM checkins ORDER BY day DESC LIMIT ?1")?
            .query_map([KEPT], |r| r.get(0))?
            .collect::<std::result::Result<_, _>>()?;
        days.iter()
            .filter_map(|d| self.checkin(d).transpose())
            .collect()
    }

    /// Days whose independent content or mode group is conflicted. These are
    /// the rows a sync pull must read even when they are outside the ordinary
    /// recent-window retention/pull limit.
    fn conflicted_checkin_days(&self) -> Result<Vec<String>> {
        self.conn
            .prepare(
                "SELECT day FROM checkins
                 WHERE error IN ('sync_conflict', 'key_conflict')
                    OR mode_error IN ('sync_conflict', 'key_conflict')
                 ORDER BY day",
            )?
            .query_map([], |r| r.get(0))?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn save_checkin(&self, push: &CheckinPush) -> Result<()> {
        let operation_id = Uuid::new_v4().to_string();
        self.conn.execute(
            "INSERT INTO checkins
               (day, mood, energy, sensory_load, mira_reads, note, updated_at, revision, sync_op_id)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, 1, ?8)
             ON CONFLICT (day) DO UPDATE SET
               mood = excluded.mood, energy = excluded.energy,
               sensory_load = excluded.sensory_load, mira_reads = excluded.mira_reads,
               note = excluded.note,
               updated_at = excluded.updated_at, revision = revision + 1, error = NULL,
               sync_op_id = excluded.sync_op_id",
            params![
                push.day,
                push.mood,
                push.energy,
                push.sensory_load,
                push.mira_reads,
                push.note,
                now(),
                operation_id
            ],
        )?;
        Ok(())
    }

    pub(crate) fn queued_checkins(&self) -> Result<Vec<Queued>> {
        let may_read = self.journey_allowed("mood_chart")?;
        // Rows pulled from the server have no operation identity until the
        // member changes them. Assign and persist one before the first send.
        self.conn.execute(
            &format!(
                "UPDATE checkins SET sync_op_id = {SQLITE_NEW_UUID}
                 WHERE revision > sent AND error IS NULL AND sync_op_id IS NULL"
            ),
            [],
        )?;
        self.conn
            .prepare(
                "SELECT c.revision, c.day, c.mood, c.energy, c.sensory_load, c.mira_reads, c.note,
                        c.sync_op_id, ss.server_revision
                 FROM checkins c LEFT JOIN checkin_sync_states ss ON ss.day = c.day
                 WHERE c.revision > c.sent AND c.error IS NULL ORDER BY c.day",
            )?
            .query_map([], |r| {
                let reads: bool = r.get(5)?;
                Ok(Queued {
                    revision: r.get(0)?,
                    push: CheckinPush {
                        day: r.get(1)?,
                        mood: r.get(2)?,
                        energy: r.get(3)?,
                        sensory_load: r.get(4)?,
                        mira_reads: reads,
                        mira_may_read: reads && may_read,
                        note: r.get(6)?,
                        operation_id: r.get(7)?,
                        base_revision: r.get(8)?,
                    },
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    /// The server has `revision` (or refused it, with `error`). A later
    /// save stays queued.
    /// Puts back in the queue the check-ins an earlier core marked refused
    /// when the project lacked a column or table they need
    /// (`supabase::SCHEMA_ABSENT`): the server's gap, never the member's.
    fn requeue_schema_absent(&self) -> Result<()> {
        self.conn.execute(
            "UPDATE checkins SET sent = revision - 1, error = NULL
             WHERE error IN ('PGRST202', 'PGRST204', 'PGRST205', '42703', '42P01')",
            [],
        )?;
        Ok(())
    }

    pub(crate) fn checkin_sent(
        &self,
        day: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        self.conn.execute(
            "UPDATE checkins SET sent = max(sent, ?2),
               error = CASE WHEN revision = ?2 THEN ?3 ELSE error END,
               content_copy_read = CASE WHEN revision = ?2 AND ?3 IS NULL THEN 0 ELSE content_copy_read END,
               content_copy_mood = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE content_copy_mood END,
               content_copy_energy = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE content_copy_energy END,
               content_copy_sensory_load = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE content_copy_sensory_load END,
               content_copy_mira_reads = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE content_copy_mira_reads END,
               content_copy_note = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE content_copy_note END,
               content_copy_revision = CASE WHEN revision = ?2 AND ?3 IS NULL THEN NULL ELSE content_copy_revision END
             WHERE day = ?1",
            params![day, revision, error],
        )?;
        if let Some(server_revision) = server_revision {
            self.conn.execute(
                "INSERT INTO checkin_sync_states (day, server_revision)
                 VALUES (?1, ?2)
                 ON CONFLICT (day) DO UPDATE SET server_revision = excluded.server_revision",
                params![day, server_revision],
            )?;
        }
        Ok(())
    }

    #[cfg(feature = "guide")]
    fn set_day_mode(&self, day: &str, mode: Option<&str>) -> Result<()> {
        let operation_id = Uuid::new_v4().to_string();
        self.conn.execute(
            "INSERT INTO checkins (day, day_mode, updated_at, mode_revision, mode_sync_op_id)
             VALUES (?1, ?2, ?3, 1, ?4)
             ON CONFLICT (day) DO UPDATE SET day_mode = excluded.day_mode,
               mode_revision = mode_revision + 1, mode_error = NULL,
               mode_sync_op_id = excluded.mode_sync_op_id",
            params![day, mode, now(), operation_id],
        )?;
        Ok(())
    }

    #[cfg(feature = "guide")]
    fn queued_modes(&self) -> Result<Vec<QueuedMode>> {
        self.conn.execute(
            &format!(
                "UPDATE checkins SET mode_sync_op_id = {SQLITE_NEW_UUID}
                 WHERE mode_revision > mode_sent AND mode_error IS NULL AND mode_sync_op_id IS NULL"
            ),
            [],
        )?;
        self.conn
            .prepare(
                "SELECT c.day, c.mode_revision, c.day_mode, c.mode_sync_op_id, ss.mode_server_revision
                 FROM checkins c LEFT JOIN checkin_sync_states ss ON ss.day = c.day
                 WHERE c.mode_revision > c.mode_sent AND c.mode_error IS NULL ORDER BY c.day",
            )?
            .query_map([], |r| {
                Ok(QueuedMode {
                    day: r.get(0)?,
                    revision: r.get(1)?,
                    mode: r.get(2)?,
                    operation_id: r.get(3)?,
                    base_revision: r.get(4)?,
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    /// The server has the mode (or refused it: the pull then brings back
    /// what it holds).
    #[cfg(feature = "guide")]
    fn mode_sent(
        &self,
        day: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        self.conn.execute(
            "UPDATE checkins SET mode_sent = max(mode_sent, ?2),
               mode_error = CASE WHEN mode_revision = ?2 THEN ?3 ELSE mode_error END,
               mode_copy_read = CASE WHEN mode_revision = ?2 AND ?3 IS NULL THEN 0 ELSE mode_copy_read END,
               mode_copy_mode = CASE WHEN mode_revision = ?2 AND ?3 IS NULL THEN NULL ELSE mode_copy_mode END,
               mode_copy_revision = CASE WHEN mode_revision = ?2 AND ?3 IS NULL THEN NULL ELSE mode_copy_revision END
             WHERE day = ?1",
            params![day, revision, error],
        )?;
        if let Some(server_revision) = server_revision {
            self.conn.execute(
                "INSERT INTO checkin_sync_states (day, mode_server_revision)
                 VALUES (?1, ?2)
                 ON CONFLICT (day) DO UPDATE SET mode_server_revision = excluded.mode_server_revision",
                params![day, server_revision],
            )?;
        }
        Ok(())
    }

    /// The server's latest check-ins replace the device's, except a day
    /// the device holds: a save the server does not have yet, or one it
    /// refused (kept, with the refusal, until the member saves again), or
    /// a mode not sent yet. Days the server no longer holds go, unless the
    /// device holds them.
    fn apply_checkins(&self, rows: &[ServerCheckin], states: &[ServerCheckinState]) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(
            "DELETE FROM checkins
             WHERE revision <= sent AND error IS NULL
               AND mode_revision <= mode_sent AND mode_error IS NULL",
            [],
        )?;
        for state in states.iter().filter(|s| valid_day(&s.day)) {
            tx.execute(
                "INSERT INTO checkin_sync_states (day, server_revision, mode_server_revision)
                 VALUES (?1, ?2, ?3)
                 ON CONFLICT (day) DO UPDATE SET
                   server_revision = CASE
                     WHEN excluded.server_revision IS NULL THEN checkin_sync_states.server_revision
                     WHEN EXISTS (
                       SELECT 1 FROM checkins c WHERE c.day = excluded.day
                         AND (c.revision > c.sent OR c.error IS NOT NULL)
                     ) THEN checkin_sync_states.server_revision
                     ELSE excluded.server_revision
                   END,
                   mode_server_revision = CASE
                     WHEN excluded.mode_server_revision IS NULL THEN checkin_sync_states.mode_server_revision
                     WHEN EXISTS (
                       SELECT 1 FROM checkins c WHERE c.day = excluded.day
                         AND (c.mode_revision > c.mode_sent OR c.mode_error IS NOT NULL)
                     ) THEN checkin_sync_states.mode_server_revision
                     ELSE excluded.mode_server_revision
                   END",
                params![state.day, state.content_revision, state.mode_revision],
            )?;
        }
        for row in rows.iter().filter(|r| valid_day(&r.day)) {
            let mode = row.day_mode.as_deref().filter(|m| DAY_MODES.contains(m));
            tx.execute(
                "INSERT INTO checkins (day, mood, energy, sensory_load, mira_reads, note, day_mode, updated_at)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
                 ON CONFLICT (day) DO UPDATE SET
                   day_mode = CASE WHEN mode_revision > mode_sent OR mode_error IS NOT NULL THEN day_mode
                                   ELSE excluded.day_mode END,
                   mood = CASE WHEN revision > sent OR error IS NOT NULL THEN mood
                               ELSE excluded.mood END,
                   energy = CASE WHEN revision > sent OR error IS NOT NULL THEN energy
                                 ELSE excluded.energy END,
                   sensory_load = CASE WHEN revision > sent OR error IS NOT NULL THEN sensory_load
                                       ELSE excluded.sensory_load END,
                   mira_reads = CASE WHEN revision > sent OR error IS NOT NULL THEN mira_reads
                                     ELSE excluded.mira_reads END,
                   note = CASE WHEN revision > sent OR error IS NOT NULL THEN note
                               ELSE excluded.note END",
                params![
                    row.day,
                    row.mood.filter(|n| (1..=5).contains(n)),
                    row.energy.filter(|n| (1..=5).contains(n)),
                    row.sensory_load.filter(|n| (1..=5).contains(n)),
                    row.mira_reads.unwrap_or(true),
                    row.note,
                    mode,
                    row.updated_at,
                ],
            )?;
        }
        apply_checkin_authoritative_absences(&tx, rows, states)?;
        write_checkin_content_copies(&tx, rows, states)?;
        write_checkin_mode_copies(&tx, rows, states)?;

        // Keep the newest content rows only. Synchronization state rows are
        // small metadata and survive this pruning: without one, a later new
        // edit could not name the server's authoritative base.
        tx.execute(
            "DELETE FROM checkins WHERE day NOT IN
               (SELECT day FROM checkins ORDER BY day DESC LIMIT ?1)
             AND revision <= sent AND error IS NULL
             AND mode_revision <= mode_sent AND mode_error IS NULL",
            [KEPT],
        )?;
        tx.commit()?;
        Ok(())
    }

    /// Replaces one conflicted local check-in content group with the
    /// authoritative copy last read. Returns false when the day is missing,
    /// not conflicted, or no post-refusal pull has read authoritative content.
    pub(crate) fn checkin_use_server_content(&self, day: &str) -> Result<bool> {
        let tx = self.conn.unchecked_transaction()?;
        let current = tx
            .query_row(
                "SELECT error, content_copy_read, content_copy_mood, content_copy_energy,
                        content_copy_sensory_load, content_copy_mira_reads, content_copy_note,
                        content_copy_revision
                 FROM checkins WHERE day = ?1",
                [day],
                |r| {
                    Ok((
                        r.get::<_, Option<String>>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, Option<u8>>(2)?,
                        r.get::<_, Option<u8>>(3)?,
                        r.get::<_, Option<u8>>(4)?,
                        r.get::<_, Option<bool>>(5)?,
                        r.get::<_, Option<String>>(6)?,
                        r.get::<_, Option<i64>>(7)?,
                    ))
                },
            )
            .optional()?;
        let Some((error, copy_read, mood, energy, sensory_load, mira_reads, note, copy_revision)) =
            current
        else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) || copy_read != 1 {
            return Ok(false);
        }
        let Some(server_revision) = copy_revision else {
            return Ok(false);
        };
        let mira_reads = mira_reads.unwrap_or(false);
        tx.execute(
            "UPDATE checkins SET mood = ?2, energy = ?3, sensory_load = ?4,
               mira_reads = ?5, note = ?6, revision = 0, sent = 0, error = NULL,
               sync_op_id = NULL, content_copy_read = 0, content_copy_mood = NULL,
               content_copy_energy = NULL, content_copy_sensory_load = NULL,
               content_copy_mira_reads = NULL, content_copy_note = NULL,
               content_copy_revision = NULL
             WHERE day = ?1",
            params![day, mood, energy, sensory_load, mira_reads, note],
        )?;
        tx.execute(
            "INSERT INTO checkin_sync_states (day, server_revision)
             VALUES (?1, ?2)
             ON CONFLICT (day) DO UPDATE SET server_revision = excluded.server_revision",
            params![day, server_revision],
        )?;
        delete_empty_clean_checkin(&tx, day)?;
        tx.commit()?;
        Ok(true)
    }

    /// Requeues the conflicted local content group as a new deliberate mutation
    /// over the authoritative content revision last read.
    pub(crate) fn checkin_keep_local_content(&self, day: &str) -> Result<bool> {
        let tx = self.conn.unchecked_transaction()?;
        let current = tx
            .query_row(
                "SELECT error, content_copy_read, content_copy_revision, revision
                 FROM checkins WHERE day = ?1",
                [day],
                |r| {
                    Ok((
                        r.get::<_, Option<String>>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, Option<i64>>(2)?,
                        r.get::<_, i64>(3)?,
                    ))
                },
            )
            .optional()?;
        let Some((error, copy_read, server_revision, revision)) = current else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) || copy_read != 1 {
            return Ok(false);
        }
        let Some(server_revision) = server_revision else {
            return Ok(false);
        };
        tx.execute(
            "UPDATE checkins SET revision = ?2, error = NULL, sync_op_id = ?3,
               content_copy_read = 0, content_copy_mood = NULL,
               content_copy_energy = NULL, content_copy_sensory_load = NULL,
               content_copy_mira_reads = NULL, content_copy_note = NULL,
               content_copy_revision = NULL
             WHERE day = ?1",
            params![day, revision + 1, Uuid::new_v4().to_string()],
        )?;
        tx.execute(
            "INSERT INTO checkin_sync_states (day, server_revision)
             VALUES (?1, ?2)
             ON CONFLICT (day) DO UPDATE SET server_revision = excluded.server_revision",
            params![day, server_revision],
        )?;
        tx.commit()?;
        Ok(true)
    }

    /// Replaces one conflicted local day-mode group with the authoritative mode
    /// last read, including an authoritative cleared mode.
    #[cfg(feature = "guide")]
    pub(crate) fn checkin_use_server_mode(&self, day: &str) -> Result<bool> {
        let tx = self.conn.unchecked_transaction()?;
        let current = tx
            .query_row(
                "SELECT mode_error, mode_copy_read, mode_copy_mode, mode_copy_revision
                 FROM checkins WHERE day = ?1",
                [day],
                |r| {
                    Ok((
                        r.get::<_, Option<String>>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, Option<String>>(2)?,
                        r.get::<_, Option<i64>>(3)?,
                    ))
                },
            )
            .optional()?;
        let Some((error, copy_read, mode, server_revision)) = current else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) || copy_read != 1 {
            return Ok(false);
        }
        let Some(server_revision) = server_revision else {
            return Ok(false);
        };
        if mode
            .as_deref()
            .is_some_and(|mode| !DAY_MODES.contains(&mode))
        {
            return Ok(false);
        }
        tx.execute(
            "UPDATE checkins SET day_mode = ?2, mode_revision = 0, mode_sent = 0,
               mode_error = NULL, mode_sync_op_id = NULL, mode_copy_read = 0,
               mode_copy_mode = NULL, mode_copy_revision = NULL
             WHERE day = ?1",
            params![day, mode],
        )?;
        tx.execute(
            "INSERT INTO checkin_sync_states (day, mode_server_revision)
             VALUES (?1, ?2)
             ON CONFLICT (day) DO UPDATE SET mode_server_revision = excluded.mode_server_revision",
            params![day, server_revision],
        )?;
        // Accepting an authoritative cleared mode can leave no visible content
        // at all. As with the server's narrow mode-only cleanup, that empty
        // clean row is not member content; synchronization state survives in
        // its own table.
        delete_empty_clean_checkin(&tx, day)?;
        tx.commit()?;
        Ok(true)
    }

    /// Requeues the conflicted local day mode as a new deliberate mutation over
    /// the authoritative mode revision last read.
    #[cfg(feature = "guide")]
    pub(crate) fn checkin_keep_local_mode(&self, day: &str) -> Result<bool> {
        let tx = self.conn.unchecked_transaction()?;
        let current = tx
            .query_row(
                "SELECT mode_error, mode_copy_read, mode_copy_revision, mode_revision
                 FROM checkins WHERE day = ?1",
                [day],
                |r| {
                    Ok((
                        r.get::<_, Option<String>>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, Option<i64>>(2)?,
                        r.get::<_, i64>(3)?,
                    ))
                },
            )
            .optional()?;
        let Some((error, copy_read, server_revision, revision)) = current else {
            return Ok(false);
        };
        if !matches!(error.as_deref(), Some("sync_conflict" | "key_conflict")) || copy_read != 1 {
            return Ok(false);
        }
        let Some(server_revision) = server_revision else {
            return Ok(false);
        };
        tx.execute(
            "UPDATE checkins SET mode_revision = ?2, mode_error = NULL,
               mode_sync_op_id = ?3, mode_copy_read = 0, mode_copy_mode = NULL,
               mode_copy_revision = NULL
             WHERE day = ?1",
            params![day, revision + 1, Uuid::new_v4().to_string()],
        )?;
        tx.execute(
            "INSERT INTO checkin_sync_states (day, mode_server_revision)
             VALUES (?1, ?2)
             ON CONFLICT (day) DO UPDATE SET mode_server_revision = excluded.mode_server_revision",
            params![day, server_revision],
        )?;
        tx.commit()?;
        Ok(true)
    }
}

/// Applies an authoritative absent row to independent clean column groups.
/// The shared physical row disappears when neither content nor a day mode
/// remains, so absence plus a server-issued revision is meaningful evidence.
/// A conflicted group is not overwritten; its hidden copy carries the same
/// evidence for explicit resolution.
fn apply_checkin_authoritative_absences(
    tx: &Transaction<'_>,
    rows: &[ServerCheckin],
    states: &[ServerCheckinState],
) -> Result<()> {
    for state in states.iter().filter(|state| valid_day(&state.day)) {
        if rows.iter().any(|row| row.day == state.day) {
            continue;
        }
        let current = tx
            .query_row(
                "SELECT revision, sent, error, mode_revision, mode_sent, mode_error
                 FROM checkins WHERE day = ?1",
                [&state.day],
                |r| {
                    Ok((
                        r.get::<_, i64>(0)?,
                        r.get::<_, i64>(1)?,
                        r.get::<_, Option<String>>(2)?,
                        r.get::<_, i64>(3)?,
                        r.get::<_, i64>(4)?,
                        r.get::<_, Option<String>>(5)?,
                    ))
                },
            )
            .optional()?;
        let Some((revision, sent, error, mode_revision, mode_sent, mode_error)) = current else {
            continue;
        };
        if state.content_revision.is_some() && revision <= sent && error.is_none() {
            // Once the content itself is absent no consent value exists on
            // the server. False is inert, privacy-preserving placeholder
            // state until a future explicit save supplies a new choice.
            tx.execute(
                "UPDATE checkins SET mood = NULL, energy = NULL, sensory_load = NULL,
                   mira_reads = 0, note = NULL
                 WHERE day = ?1",
                [&state.day],
            )?;
        }
        if state.mode_revision.is_some() && mode_revision <= mode_sent && mode_error.is_none() {
            tx.execute(
                "UPDATE checkins SET day_mode = NULL WHERE day = ?1",
                [&state.day],
            )?;
        }
        delete_empty_clean_checkin(tx, &state.day)?;
    }
    Ok(())
}

/// Removes a shared physical row only when neither independent group has
/// visible content or pending/refused synchronization state.
fn delete_empty_clean_checkin(tx: &Transaction<'_>, day: &str) -> Result<()> {
    tx.execute(
        "DELETE FROM checkins WHERE day = ?1 AND day_mode IS NULL
           AND mood IS NULL AND energy IS NULL AND sensory_load IS NULL
           AND (note IS NULL OR trim(note) = '')
           AND revision <= sent AND error IS NULL
           AND mode_revision <= mode_sent AND mode_error IS NULL",
        [day],
    )?;
    Ok(())
}

/// Writes the hidden authoritative content copies used only by explicit
/// conflict resolution. Missing evidence is represented by nulls and fails
/// closed in the resolution methods.
fn write_checkin_content_copies(
    tx: &Transaction<'_>,
    rows: &[ServerCheckin],
    states: &[ServerCheckinState],
) -> Result<()> {
    let content_conflicts: Vec<String> = tx
        .prepare("SELECT day FROM checkins WHERE error IN ('sync_conflict', 'key_conflict')")?
        .query_map([], |r| r.get(0))?
        .collect::<std::result::Result<_, _>>()?;
    for day in content_conflicts {
        let state = states.iter().find(|state| state.day == day);
        let server = rows.iter().find(|row| row.day == day);
        let copy = state.and_then(|state| {
            state.content_revision.map(|revision| {
                (
                    server.and_then(|server| server.mood.filter(|n| (1..=5).contains(n))),
                    server.and_then(|server| server.energy.filter(|n| (1..=5).contains(n))),
                    server.and_then(|server| server.sensory_load.filter(|n| (1..=5).contains(n))),
                    server.map(|server| server.mira_reads.unwrap_or(true)),
                    server.and_then(|server| server.note.clone()),
                    revision,
                )
            })
        });
        if let Some((mood, energy, sensory_load, mira_reads, note, revision)) = copy {
            tx.execute(
                "UPDATE checkins SET content_copy_read = 1,
                   content_copy_mood = ?2, content_copy_energy = ?3,
                   content_copy_sensory_load = ?4, content_copy_mira_reads = ?5,
                   content_copy_note = ?6, content_copy_revision = ?7
                 WHERE day = ?1",
                params![day, mood, energy, sensory_load, mira_reads, note, revision],
            )?;
        } else {
            tx.execute(
                "UPDATE checkins SET content_copy_read = 1,
                   content_copy_mood = NULL, content_copy_energy = NULL,
                   content_copy_sensory_load = NULL, content_copy_mira_reads = NULL,
                   content_copy_note = NULL, content_copy_revision = NULL
                 WHERE day = ?1",
                [day],
            )?;
        }
    }
    Ok(())
}

/// Writes the hidden authoritative day-mode copies independently from the
/// content copies. A null copied mode with a revision is meaningful evidence:
/// the server admitted a cleared mode.
fn write_checkin_mode_copies(
    tx: &Transaction<'_>,
    rows: &[ServerCheckin],
    states: &[ServerCheckinState],
) -> Result<()> {
    let mode_conflicts: Vec<String> = tx
        .prepare("SELECT day FROM checkins WHERE mode_error IN ('sync_conflict', 'key_conflict')")?
        .query_map([], |r| r.get(0))?
        .collect::<std::result::Result<_, _>>()?;
    for day in mode_conflicts {
        let state = states.iter().find(|state| state.day == day);
        let server = rows.iter().find(|row| row.day == day);
        let copy = state.and_then(|state| {
            state.mode_revision.map(|revision| {
                (
                    server.and_then(|server| {
                        server
                            .day_mode
                            .as_deref()
                            .filter(|mode| DAY_MODES.contains(mode))
                    }),
                    revision,
                )
            })
        });
        if let Some((mode, revision)) = copy {
            tx.execute(
                "UPDATE checkins SET mode_copy_read = 1,
                   mode_copy_mode = ?2, mode_copy_revision = ?3
                 WHERE day = ?1",
                params![day, mode, revision],
            )?;
        } else {
            tx.execute(
                "UPDATE checkins SET mode_copy_read = 1,
                   mode_copy_mode = NULL, mode_copy_revision = NULL
                 WHERE day = ?1",
                [day],
            )?;
        }
    }
    Ok(())
}

impl WellnessCoreRef<'_> {
    /// The check-in for `day` (`YYYY-MM-DD`), if the member made one.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day; any store failure.
    pub(crate) fn checkin(&self, day: &str) -> Result<Option<CheckinView>> {
        if !valid_day(day) {
            return Err(CoreError::InvalidCheckin);
        }
        self.db().checkin(day)
    }

    /// The device's recent check-ins, newest day first.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn recent_checkins(&self) -> Result<Vec<CheckinView>> {
        self.db().recent_checkins()
    }

    /// Saves the check-in for `day`, replacing its mood, energy, sensory
    /// load, note and who may read it. It lands on the device at once and
    /// syncs with the next [`Core::sync`].
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day, a mood, energy or
    /// sensory load outside 1 to 5, or nothing said at all (no mood,
    /// energy, sensory load, note or day mode); any store failure.
    pub(crate) fn save_checkin(
        &self,
        day: &str,
        mood: Option<u8>,
        energy: Option<u8>,
        note: Option<&str>,
        sensory_load: Option<u8>,
        mira_reads: bool,
    ) -> Result<CheckinView> {
        if self.remote.domain() != "wellness"
            || !valid_day(day)
            || !valid_scale(mood)
            || !valid_scale(energy)
            || !valid_scale(sensory_load)
        {
            return Err(CoreError::InvalidCheckin);
        }
        let note = note.map(str::trim).filter(|n| !n.is_empty());
        let db = self.db();
        let has_mode = db.checkin(day)?.is_some_and(|c| c.day_mode.is_some());
        if mood.is_none()
            && energy.is_none()
            && sensory_load.is_none()
            && note.is_none()
            && !has_mode
        {
            return Err(CoreError::InvalidCheckin);
        }
        db.save_checkin(&CheckinPush {
            day: day.to_owned(),
            mood,
            energy,
            sensory_load,
            mira_reads,
            // The save keeps only the choice; what Mira may read now is
            // decided where the save is queued, under the journey switch.
            mira_may_read: mira_reads,
            note: note.map(str::to_owned),
            // The store assigns the durable identity with the revision.
            operation_id: String::new(),
            // The queue reads the authoritative base at send time.
            base_revision: None,
        })?;
        db.checkin(day)?
            .ok_or_else(|| CoreError::Store("checkin_missing".into()))
    }

    /// The day's mode, as the member picks it on Today (`None` clears it).
    /// It lands at once and goes out with the next [`Core::sync`], on its
    /// own: the day's words are not sent with it.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day, an unknown mode,
    /// or a product without check-ins.
    #[cfg(feature = "guide")]
    pub(crate) fn set_day_mode(&self, day: &str, mode: Option<&str>) -> Result<CheckinView> {
        if self.remote.domain() != "wellness"
            || !valid_day(day)
            || mode.is_some_and(|m| !DAY_MODES.contains(&m))
        {
            return Err(CoreError::InvalidCheckin);
        }
        let db = self.db();
        db.set_day_mode(day, mode)?;
        db.checkin(day)?
            .ok_or_else(|| CoreError::Store("checkin_missing".into()))
    }

    /// Accepts the authoritative check-in content copy last read after a
    /// compare-write conflict. This reconciliation is device-local; it does
    /// not mutate the server or the independent day-mode group.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day, another product, or
    /// when the day is missing, not conflicted, or no post-refusal pull has
    /// read authoritative content.
    pub(crate) fn checkin_use_server_content(&self, day: &str) -> Result<()> {
        if self.remote.domain() != "wellness" || !valid_day(day) {
            return Err(CoreError::InvalidCheckin);
        }
        if self.db().checkin_use_server_content(day)? {
            Ok(())
        } else {
            Err(CoreError::InvalidCheckin)
        }
    }

    /// Reapplies the conflicted local check-in content over the authoritative
    /// revision last read, as a new operation. The day-mode group is untouched.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] under the same conditions as
    /// [`WellnessCoreRef::checkin_use_server_content`].
    pub(crate) fn checkin_keep_local_content(&self, day: &str) -> Result<()> {
        if self.remote.domain() != "wellness" || !valid_day(day) {
            return Err(CoreError::InvalidCheckin);
        }
        if self.db().checkin_keep_local_content(day)? {
            Ok(())
        } else {
            Err(CoreError::InvalidCheckin)
        }
    }

    /// Accepts the authoritative day mode last read after a compare-write
    /// conflict, including an authoritative cleared mode. This reconciliation
    /// is device-local; it does not mutate the server or the independent
    /// content group.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day, another product, or
    /// when the day is missing, not conflicted, or no post-refusal pull has
    /// read authoritative mode state.
    #[cfg(feature = "guide")]
    pub(crate) fn checkin_use_server_mode(&self, day: &str) -> Result<()> {
        if self.remote.domain() != "wellness" || !valid_day(day) {
            return Err(CoreError::InvalidCheckin);
        }
        if self.db().checkin_use_server_mode(day)? {
            Ok(())
        } else {
            Err(CoreError::InvalidCheckin)
        }
    }

    /// Reapplies the conflicted local day mode over the authoritative revision
    /// last read, as a new operation. The content group is untouched.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] under the same conditions as
    /// [`WellnessCoreRef::checkin_use_server_mode`].
    #[cfg(feature = "guide")]
    pub(crate) fn checkin_keep_local_mode(&self, day: &str) -> Result<()> {
        if self.remote.domain() != "wellness" || !valid_day(day) {
            return Err(CoreError::InvalidCheckin);
        }
        if self.db().checkin_keep_local_mode(day)? {
            Ok(())
        } else {
            Err(CoreError::InvalidCheckin)
        }
    }

    /// Sends queued saves, then refreshes the device's recent days. Stops
    /// at the first save that cannot be delivered, as the other queues do.
    pub(crate) fn sync_checkins(&self, session: &mut crate::remote::Session) -> Result<()> {
        self.db().requeue_schema_absent()?;
        let queued = self.db().queued_checkins()?;
        for q in queued {
            let sent = match self.remote.push_checkin(&session.access_token, &q.push) {
                Err(CoreError::SignedOut) => {
                    *session = self.renew(session)?;
                    self.remote.push_checkin(&session.access_token, &q.push)
                }
                other => other,
            };
            match sent {
                Ok(server_revision) => {
                    self.db()
                        .checkin_sent(&q.push.day, q.revision, None, Some(server_revision))?;
                }
                Err(CoreError::Rejected(code)) => {
                    self.db()
                        .checkin_sent(&q.push.day, q.revision, Some(&code), None)?;
                }
                Err(e) => return Err(e),
            }
        }
        // Bound first: a guard in the `for` header would hold the store's
        // lock through the loop and deadlock on the first `mode_sent`.
        #[cfg(feature = "guide")]
        let modes = self.db().queued_modes()?;
        #[cfg(feature = "guide")]
        for q in modes {
            let sent = match self.remote.push_day_mode(
                &session.access_token,
                &q.day,
                q.mode.as_deref(),
                &q.operation_id,
                q.base_revision,
            ) {
                Err(CoreError::SignedOut) => {
                    *session = self.renew(session)?;
                    self.remote.push_day_mode(
                        &session.access_token,
                        &q.day,
                        q.mode.as_deref(),
                        &q.operation_id,
                        q.base_revision,
                    )
                }
                other => other,
            };
            match sent {
                Ok(server_revision) => {
                    self.db()
                        .mode_sent(&q.day, q.revision, None, Some(server_revision))?;
                }
                Err(CoreError::Rejected(code)) => {
                    self.db().mode_sent(&q.day, q.revision, Some(&code), None)?;
                }
                Err(e) => return Err(e),
            }
        }
        let conflicted_days = self.db().conflicted_checkin_days()?;
        let fetch = |token: &str| self.remote.fetch_checkins(token, KEPT, &conflicted_days);
        let (rows, states) = match fetch(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                fetch(&session.access_token)
            }
            other => other,
        }?;
        self.db().apply_checkins(&rows, &states)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn store() -> Store {
        Store::open_in_memory(&[3; 32]).unwrap()
    }

    fn push(day: &str, mood: Option<u8>, note: Option<&str>) -> CheckinPush {
        CheckinPush {
            day: day.into(),
            mood,
            energy: None,
            sensory_load: None,
            mira_reads: true,
            mira_may_read: true,
            note: note.map(Into::into),
            operation_id: "test-operation".into(),
            base_revision: None,
        }
    }

    fn server(day: &str, mood: Option<u8>, mode: Option<&str>) -> ServerCheckin {
        ServerCheckin {
            day: day.into(),
            mood,
            energy: Some(3),
            sensory_load: None,
            mira_reads: None,
            note: None,
            day_mode: mode.map(Into::into),
            updated_at: "2026-11-10T12:00:00Z".into(),
        }
    }

    #[test]
    fn days_are_calendar_dates() {
        assert!(valid_day("2026-11-11"));
        assert!(valid_day("2028-02-29"));
        for bad in [
            "2026-02-30",
            "2026-1-1",
            "11/11/2026",
            "",
            "2026-11-11T00:00",
        ] {
            assert!(!valid_day(bad), "{bad}");
        }
    }

    #[test]
    fn the_server_pull_brings_sensory_load_and_drops_a_wild_one() {
        let db = store();
        let mut row = server("2026-11-11", Some(3), None);
        row.sensory_load = Some(4);
        let mut wild = server("2026-11-10", Some(3), None);
        wild.sensory_load = Some(9);
        db.apply_checkins(&[row, wild], &[]).unwrap();
        assert_eq!(
            db.checkin("2026-11-11").unwrap().unwrap().sensory_load,
            Some(4)
        );
        assert_eq!(
            db.checkin("2026-11-10").unwrap().unwrap().sensory_load,
            None
        );
    }

    #[test]
    fn a_save_during_a_send_stays_queued() {
        let db = store();
        db.save_checkin(&push("2026-11-11", Some(2), None)).unwrap();
        let sending = db.queued_checkins().unwrap().remove(0);
        // The member changes their mind while the first version is out.
        db.save_checkin(&push("2026-11-11", Some(4), None)).unwrap();
        db.checkin_sent("2026-11-11", sending.revision, None, None)
            .unwrap();
        let queued = db.queued_checkins().unwrap();
        assert_eq!(queued.len(), 1);
        assert_eq!(queued[0].push.mood, Some(4));
        assert!(db.checkin("2026-11-11").unwrap().unwrap().pending_sync);
    }

    #[test]
    fn a_refusal_is_kept_with_its_code_and_a_new_save_retries() {
        let db = store();
        db.save_checkin(&push("2026-11-11", Some(2), None)).unwrap();
        db.checkin_sent("2026-11-11", 1, Some("check_violation"), None)
            .unwrap();
        let c = db.checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(c.refused.as_deref(), Some("check_violation"));
        assert!(c.pending_sync);
        assert!(db.queued_checkins().unwrap().is_empty());
        db.save_checkin(&push("2026-11-11", Some(3), None)).unwrap();
        let c = db.checkin("2026-11-11").unwrap().unwrap();
        assert_eq!((c.refused, c.pending_sync), (None, true));
    }

    #[test]
    fn sensory_load_round_trips_and_old_rows_have_none() {
        let db = store();
        // A save carrying sensory load, and one from before it existed.
        db.save_checkin(&CheckinPush {
            day: "2026-11-11".into(),
            mood: Some(3),
            energy: None,
            sensory_load: Some(4),
            mira_reads: true,
            mira_may_read: true,
            note: None,
            operation_id: String::new(),
            base_revision: None,
        })
        .unwrap();
        db.save_checkin(&push("2026-11-10", Some(2), None)).unwrap();
        let c = db.checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(c.sensory_load, Some(4));
        assert_eq!(
            db.checkin("2026-11-10").unwrap().unwrap().sensory_load,
            None
        );
        // Saving again replaces it, as the web's Save does; clearing it
        // is a save with none.
        db.save_checkin(&CheckinPush {
            day: "2026-11-11".into(),
            mood: Some(3),
            energy: None,
            sensory_load: Some(2),
            mira_reads: true,
            mira_may_read: true,
            note: None,
            operation_id: String::new(),
            base_revision: None,
        })
        .unwrap();
        assert_eq!(
            db.checkin("2026-11-11").unwrap().unwrap().sensory_load,
            Some(2)
        );
        db.save_checkin(&push("2026-11-11", Some(3), None)).unwrap();
        assert_eq!(
            db.checkin("2026-11-11").unwrap().unwrap().sensory_load,
            None
        );
        // The queue carries the latest version: the cleared load.
        let queued = db.queued_checkins().unwrap();
        assert_eq!(queued.len(), 2);
        let today = queued.iter().find(|q| q.push.day == "2026-11-11").unwrap();
        assert_eq!(today.push.sensory_load, None);
    }

    #[test]
    fn a_save_carries_sensory_load_in_its_queue() {
        let db = store();
        db.save_checkin(&CheckinPush {
            day: "2026-11-11".into(),
            mood: None,
            energy: None,
            sensory_load: Some(5),
            mira_reads: true,
            mira_may_read: true,
            note: None,
            operation_id: String::new(),
            base_revision: None,
        })
        .unwrap();
        let queued = db.queued_checkins().unwrap();
        assert_eq!(queued.len(), 1);
        assert_eq!(queued[0].push.sensory_load, Some(5));
    }

    #[test]
    fn visibility_round_trips_and_a_new_save_replaces_it() {
        let db = store();
        // "Just me": the choice is stored with the check-in and rides
        // the queue out, like the words do.
        db.save_checkin(&CheckinPush {
            day: "2026-11-11".into(),
            mood: Some(3),
            energy: None,
            sensory_load: None,
            mira_reads: false,
            mira_may_read: false,
            note: Some("mine only".into()),
            operation_id: String::new(),
            base_revision: None,
        })
        .unwrap();
        let c = db.checkin("2026-11-11").unwrap().unwrap();
        assert!(!c.mira_reads);
        assert!(!db.queued_checkins().unwrap()[0].push.mira_reads);
        // Saving again replaces it, as the web's Save does; the words
        // stay, the choice flips.
        db.save_checkin(&CheckinPush {
            day: "2026-11-11".into(),
            mood: Some(3),
            energy: None,
            sensory_load: None,
            mira_reads: true,
            mira_may_read: true,
            note: Some("mine only".into()),
            operation_id: String::new(),
            base_revision: None,
        })
        .unwrap();
        let c = db.checkin("2026-11-11").unwrap().unwrap();
        assert!(c.mira_reads);
        assert_eq!(c.note.as_deref(), Some("mine only"));
    }

    #[test]
    fn the_server_pull_brings_visibility_and_a_row_without_it_reads_shared() {
        let db = store();
        // A "Just me" row from the server, and one from before the
        // server held the choice: the old row reads as Mira may read,
        // as the note was disclosed.
        let mut just_me = server("2026-11-11", Some(3), None);
        just_me.mira_reads = Some(false);
        just_me.note = Some("mine only".into());
        let old = server("2026-11-10", Some(3), None);
        assert_eq!(old.mira_reads, None);
        db.apply_checkins(&[just_me, old], &[]).unwrap();
        let c = db.checkin("2026-11-11").unwrap().unwrap();
        assert!(!c.mira_reads);
        assert_eq!(c.note.as_deref(), Some("mine only"));
        assert!(db.checkin("2026-11-10").unwrap().unwrap().mira_reads);
        // The server's "Just me" replaces a synced day's choice, but
        // never a queued one.
        db.save_checkin(&CheckinPush {
            day: "2026-11-10".into(),
            mood: Some(3),
            energy: None,
            sensory_load: None,
            mira_reads: false,
            mira_may_read: false,
            note: None,
            operation_id: String::new(),
            base_revision: None,
        })
        .unwrap();
        let mut again = server("2026-11-10", Some(3), None);
        again.mira_reads = Some(true);
        db.apply_checkins(&[again], &[]).unwrap();
        assert!(!db.checkin("2026-11-10").unwrap().unwrap().mira_reads);
    }

    #[test]
    fn the_mood_chart_switch_gates_what_may_read_not_the_choice() {
        let db = store();
        db.save_checkin(&push("2026-11-11", Some(3), Some("a hard day")))
            .unwrap();
        assert!(db.queued_checkins().unwrap()[0].push.mira_may_read);
        // Closing the mood chart withdraws the check-in from Mira, but
        // the member's choice stays "Mira may read".
        db.set_journey_gate("mood_chart", false).unwrap();
        let queued = db.queued_checkins().unwrap();
        assert!(!queued[0].push.mira_may_read);
        assert!(queued[0].push.mira_reads);
        assert!(db.checkin("2026-11-11").unwrap().unwrap().mira_reads);
        // Opening it again shares the check-in again, unasked.
        db.set_journey_gate("mood_chart", true).unwrap();
        assert!(db.queued_checkins().unwrap()[0].push.mira_may_read);
    }

    #[test]
    fn the_server_replaces_synced_days_but_never_a_queued_one() {
        let db = store();
        db.save_checkin(&push("2026-11-10", Some(1), None)).unwrap();
        db.checkin_sent("2026-11-10", 1, None, None).unwrap();
        db.save_checkin(&CheckinPush {
            day: "2026-11-11".into(),
            mood: Some(5),
            energy: None,
            sensory_load: Some(5),
            mira_reads: true,
            mira_may_read: true,
            note: Some("mine".into()),
            operation_id: String::new(),
            base_revision: None,
        })
        .unwrap();
        let mut server_today = server("2026-11-11", Some(2), Some("low"));
        server_today.sensory_load = Some(2);
        db.apply_checkins(&[server_today, server("2026-11-10", Some(4), None)], &[])
            .unwrap();
        // The synced day takes the server's words.
        assert_eq!(db.checkin("2026-11-10").unwrap().unwrap().mood, Some(4));
        // The queued day keeps the member's, and takes the day's mode.
        let today = db.checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(
            (
                today.mood,
                today.note.as_deref(),
                today.day_mode.as_deref(),
                today.sensory_load
            ),
            (Some(5), Some("mine"), Some("low"), Some(5))
        );
        assert!(today.pending_sync);
    }

    #[test]
    fn the_device_keeps_twelve_weeks_and_a_refetch_repopulates_older_days() {
        let db = store();
        db.apply_checkins(&[server("2026-10-01", Some(3), None)], &[])
            .unwrap();
        db.apply_checkins(&[], &[]).unwrap();
        assert!(db.checkin("2026-10-01").unwrap().is_none());

        // A hundred days ending 2026-11-18: the window holds the
        // newest 84, and a day sixty days back is kept, not pruned.
        let first = Date::from_calendar_date(2026, time::Month::August, 11).unwrap();
        let rows: Vec<_> = (0..100)
            .map(|i| {
                server(
                    &(first + time::Duration::days(i)).to_string(),
                    Some(3),
                    None,
                )
            })
            .collect();
        db.apply_checkins(&rows, &[]).unwrap();
        let kept = db.recent_checkins().unwrap();
        assert_eq!(kept.len(), KEPT as usize);
        assert_eq!(kept[0].day, "2026-11-18");
        assert_eq!(kept[KEPT as usize - 1].day, "2026-08-27");
        assert!(db.checkin("2026-09-19").unwrap().is_some());
        assert!(db.checkin("2026-08-11").unwrap().is_none());

        // A pull of only the newest 14 days drops the older rows, and
        // the next pull of the full window brings them back: the pull
        // replaces the store with the fetched window, so days the old
        // 14-day window had pruned return on the next sync.
        db.apply_checkins(&rows[86..], &[]).unwrap();
        assert!(db.checkin("2026-09-19").unwrap().is_none());
        db.apply_checkins(&rows, &[]).unwrap();
        assert!(db.checkin("2026-09-19").unwrap().is_some());
    }

    #[test]
    fn a_refused_mode_stays_visibly_pending_until_the_member_picks_again() {
        let db = store();
        db.set_day_mode("2026-11-11", Some("low")).unwrap();
        db.mode_sent("2026-11-11", 1, Some("sync_conflict"), None)
            .unwrap();
        let c = db.checkin("2026-11-11").unwrap().unwrap();
        assert!(c.pending_sync);
        assert!(db.queued_modes().unwrap().is_empty());
        db.set_day_mode("2026-11-11", Some("steady")).unwrap();
        let queued = db.queued_modes().unwrap();
        assert_eq!(queued.len(), 1);
        assert_eq!(queued[0].mode.as_deref(), Some("steady"));
    }

    #[test]
    fn state_only_pull_keeps_the_authoritative_mode_base() {
        let db = store();
        db.apply_checkins(
            &[],
            &[ServerCheckinState {
                day: "2026-11-11".into(),
                content_revision: None,
                mode_revision: Some(9),
            }],
        )
        .unwrap();
        assert!(db.checkin("2026-11-11").unwrap().is_none());
        db.set_day_mode("2026-11-11", Some("low")).unwrap();
        let queued = db.queued_modes().unwrap();
        assert_eq!(queued[0].base_revision, Some(9));
    }

    #[test]
    fn a_held_checkin_content_edit_is_not_rebased_or_overwritten() {
        let db = store();
        db.save_checkin(&push("2026-11-11", Some(2), None)).unwrap();
        let first = db.queued_checkins().unwrap().remove(0);
        db.checkin_sent("2026-11-11", first.revision, None, Some(7))
            .unwrap();
        db.save_checkin(&push("2026-11-11", Some(4), None)).unwrap();
        db.apply_checkins(
            &[server("2026-11-11", Some(5), None)],
            &[ServerCheckinState {
                day: "2026-11-11".into(),
                content_revision: Some(8),
                mode_revision: None,
            }],
        )
        .unwrap();
        let c = db.checkin("2026-11-11").unwrap().unwrap();
        assert_eq!(c.mood, Some(4));
        assert!(c.pending_sync);
        let queued = db.queued_checkins().unwrap();
        assert_eq!(queued[0].push.base_revision, Some(7));
    }

    #[test]
    fn rows_outside_the_rules_are_not_trusted() {
        let db = store();
        let mut row = server("2026-11-11", Some(9), Some("manic"));
        row.energy = Some(0);
        db.apply_checkins(&[row, server("not-a-day", Some(3), None)], &[])
            .unwrap();
        let c = db.checkin("2026-11-11").unwrap().unwrap();
        assert_eq!((c.mood, c.energy, c.day_mode), (None, None, None));
        assert_eq!(db.recent_checkins().unwrap().len(), 1);
    }
}
