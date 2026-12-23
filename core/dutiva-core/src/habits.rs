//! Habits (Wellness): small kindnesses the member offers themself, ticked
//! on the day they happen, as the web's Today card has them
//! (`portal_habits`, `portal_habit_logs`). Each can carry a low-battery
//! version, the field guide's "small version": on a low-battery day it
//! leads, and keeping it keeps the habit.
//!
//! The rules live here, not in the apps:
//! - a habit is a name in the member's words, trimmed, at most
//!   [`MAX_NAME`] characters; its small version at most [`MAX_SMALL`]
//!   (an empty one clears it);
//! - a day is ticked or not; nothing is ever missed, due or counted
//!   against the member, and there are no streaks;
//! - removing archives a habit, as the web does; its past days stay;
//! - everything lands on the device at once and syncs with the next
//!   `sync`: habits first (a day's tick needs its habit on the server),
//!   then the ticks, then the server's habits and recent days come back.
//!   What the device still holds is never overwritten.

use rusqlite::{OptionalExtension, params};
use serde::Deserialize;
use time::OffsetDateTime;
use uuid::Uuid;

use crate::error::{CoreError, Result};
use crate::store::{SQLITE_NEW_UUID, Store};
use crate::wellness_work::WellnessCoreRef;

pub use dutiva_types::wellness::Habit;

/// The longest habit name.
pub const MAX_NAME: usize = 200;
/// The longest low-battery version (the server's check).
pub const MAX_SMALL: usize = 200;
/// Days of ticks brought back by a sync.
pub const DAYS_PULLED: u32 = 14;

/// What the server receives for one habit.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HabitPush {
    /// The device's id.
    pub id: String,
    /// Its name.
    pub name: String,
    /// Its low-battery version.
    pub small_version: Option<String>,
    /// Its place.
    pub sort_order: i64,
    /// RFC 3339.
    pub created_at: String,
    /// Set when the member removed it.
    pub archived_at: Option<String>,
    /// Durable idempotence identity for this exact revision.
    pub operation_id: String,
    /// The authoritative server revision this write is based on. `None`
    /// means no server base is known: either a genuinely new row or a row
    /// written before this metadata existed.
    pub base_revision: Option<i64>,
}

/// What the server receives for one tick revision.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HabitTickPush {
    /// The habit.
    pub habit_id: String,
    /// `YYYY-MM-DD`.
    pub day: String,
    /// Ticked (`true`) or taken back (`false`).
    pub done: bool,
    /// Durable idempotence identity for this exact revision.
    pub operation_id: String,
    /// The authoritative server revision of the tick state this write is
    /// based on, including a durably absent tick. `None` means no server
    /// state is known.
    pub base_revision: Option<i64>,
}

/// One row of the server's `portal_habits`, as read.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerHabit {
    /// Its id.
    pub id: String,
    /// Its name.
    pub name: String,
    /// Its low-battery version.
    #[serde(default)]
    pub small_version: Option<String>,
    /// Its place.
    #[serde(default)]
    pub sort_order: i64,
    /// RFC 3339.
    pub created_at: String,
    /// Set when the member removed it. Archived rows must sync too:
    /// without them another device drops the habit row and its past days
    /// lose the habit's name.
    #[serde(default)]
    pub archived_at: Option<String>,
    /// The server-issued admission revision.
    pub sync_revision: i64,
}

/// One day's tick, as the server has it.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize)]
pub struct ServerHabitLog {
    /// The habit.
    pub habit_id: String,
    /// `YYYY-MM-DD`.
    pub day: String,
    /// Whether the tick is present. `false` is authoritative absent-state
    /// metadata, not a missing row.
    pub present: bool,
    /// The server-issued admission revision for this present/absent state.
    pub sync_revision: i64,
}

struct Queued<T> {
    revision: i64,
    item: T,
}

/// Held on the device: a change the server does not have, or refused.
const HELD: &str = "(revision > sent OR error IS NOT NULL)";

fn stamp(at: OffsetDateTime) -> String {
    at.format(&time::format_description::well_known::Rfc3339)
        .unwrap_or_default()
}

fn valid_day(day: &str) -> bool {
    let b = day.as_bytes();
    b.len() == 10
        && b[4] == b'-'
        && b[7] == b'-'
        && time::Date::parse(
            day,
            time::macros::format_description!("[year]-[month]-[day]"),
        )
        .is_ok()
}

fn clean_name(name: &str) -> Result<String> {
    let n = name.trim();
    if n.is_empty() || n.chars().count() > MAX_NAME {
        return Err(CoreError::InvalidCheckin);
    }
    Ok(n.to_owned())
}

impl Store {
    fn habits_on(&self, day: &str) -> Result<Vec<Habit>> {
        let mut stmt = self.conn.prepare(
            "SELECT h.id, h.name, h.small_version,
                    EXISTS (SELECT 1 FROM habit_logs l
                            WHERE l.habit_id = h.id AND l.day = ?1 AND l.done = 1),
                    h.revision > h.sent OR h.error IS NOT NULL
                      OR EXISTS (SELECT 1 FROM habit_logs l
                                 WHERE l.habit_id = h.id AND l.day = ?1
                                   AND (l.revision > l.sent OR l.error IS NOT NULL)),
                    h.revision > h.sent OR h.error IS NOT NULL,
                    h.error,
                    EXISTS (SELECT 1 FROM habit_logs l
                            WHERE l.habit_id = h.id AND l.day = ?1
                              AND (l.revision > l.sent OR l.error IS NOT NULL)),
                    (SELECT l.error FROM habit_logs l
                      WHERE l.habit_id = h.id AND l.day = ?1)
             FROM habits h WHERE h.archived_at IS NULL
             ORDER BY h.sort_order, h.created_at, h.id",
        )?;
        let rows = stmt
            .query_map([day], |r| {
                Ok(Habit {
                    id: r.get(0)?,
                    name: r.get(1)?,
                    small_version: r.get(2)?,
                    done: r.get(3)?,
                    pending_sync: r.get(4)?,
                    habit_pending_sync: r.get(5)?,
                    habit_sync_error: r.get(6)?,
                    tick_pending_sync: r.get(7)?,
                    tick_sync_error: r.get(8)?,
                })
            })?
            .collect::<std::result::Result<_, _>>()?;
        Ok(rows)
    }

    fn live_habit(&self, id: &str) -> Result<()> {
        self.conn
            .query_row(
                "SELECT 1 FROM habits WHERE id = ?1 AND archived_at IS NULL",
                [id],
                |_| Ok(()),
            )
            .optional()?
            .ok_or(CoreError::InvalidCheckin)
    }

    fn add_habit(&self, name: &str) -> Result<String> {
        let sort: i64 = self.conn.query_row(
            "SELECT count(*) FROM habits WHERE archived_at IS NULL",
            [],
            |r| r.get(0),
        )?;
        let id = Uuid::new_v4().to_string();
        let operation_id = Uuid::new_v4().to_string();
        self.conn.execute(
            "INSERT INTO habits (id, name, sort_order, created_at, revision, sync_op_id)
             VALUES (?1, ?2, ?3, ?4, 1, ?5)",
            params![
                id,
                name,
                sort,
                stamp(OffsetDateTime::now_utc()),
                operation_id
            ],
        )?;
        Ok(id)
    }

    fn change_habit(&self, id: &str, set: &str, value: &dyn rusqlite::ToSql) -> Result<()> {
        let operation_id = Uuid::new_v4().to_string();
        let n = self.conn.execute(
            &format!(
                "UPDATE habits SET {set}, revision = revision + 1, error = NULL,
                   sync_op_id = ?3
                 WHERE id = ?1 AND archived_at IS NULL"
            ),
            params![id, value, operation_id],
        )?;
        if n == 0 {
            return Err(CoreError::InvalidCheckin);
        }
        Ok(())
    }

    fn tick(&self, id: &str, day: &str, done: bool) -> Result<()> {
        self.live_habit(id)?;
        let operation_id = Uuid::new_v4().to_string();
        self.conn.execute(
            "INSERT INTO habit_logs (habit_id, day, done, revision, sync_op_id)
             VALUES (?1, ?2, ?3, 1, ?4)
             ON CONFLICT (habit_id, day) DO UPDATE SET done = excluded.done,
               revision = revision + 1, error = NULL, sync_op_id = excluded.sync_op_id",
            params![id, day, done, operation_id],
        )?;
        Ok(())
    }

    fn queued_habits(&self) -> Result<Vec<Queued<HabitPush>>> {
        // Rows pulled from the server have no operation identity until the
        // member changes them. Assign and persist one before the first send.
        self.conn.execute(
            &format!(
                "UPDATE habits SET sync_op_id = {SQLITE_NEW_UUID}
                 WHERE revision > sent AND error IS NULL AND sync_op_id IS NULL"
            ),
            [],
        )?;
        self.conn
            .prepare(
                "SELECT revision, id, name, small_version, sort_order, created_at, archived_at,
                        sync_op_id, server_revision
                 FROM habits WHERE revision > sent AND error IS NULL ORDER BY created_at, id",
            )?
            .query_map([], |r| {
                Ok(Queued {
                    revision: r.get(0)?,
                    item: HabitPush {
                        id: r.get(1)?,
                        name: r.get(2)?,
                        small_version: r.get(3)?,
                        sort_order: r.get(4)?,
                        created_at: r.get(5)?,
                        archived_at: r.get(6)?,
                        operation_id: r.get(7)?,
                        base_revision: r.get(8)?,
                    },
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn queued_ticks(&self) -> Result<Vec<Queued<HabitTickPush>>> {
        self.conn.execute(
            &format!(
                "UPDATE habit_logs SET sync_op_id = {SQLITE_NEW_UUID}
                 WHERE revision > sent AND error IS NULL AND sync_op_id IS NULL"
            ),
            [],
        )?;
        self.conn
            .prepare(
                "SELECT revision, habit_id, day, done, sync_op_id, server_revision FROM habit_logs
                 WHERE revision > sent AND error IS NULL ORDER BY day, habit_id",
            )?
            .query_map([], |r| {
                Ok(Queued {
                    revision: r.get(0)?,
                    item: HabitTickPush {
                        habit_id: r.get(1)?,
                        day: r.get(2)?,
                        done: r.get(3)?,
                        operation_id: r.get(4)?,
                        base_revision: r.get(5)?,
                    },
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn habit_sent(
        &self,
        id: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        self.conn.execute(
            "UPDATE habits SET sent = max(sent, ?2),
               error = CASE WHEN revision = ?2 THEN ?3 ELSE error END,
               server_revision = CASE WHEN ?4 IS NOT NULL THEN ?4 ELSE server_revision END
             WHERE id = ?1",
            params![id, revision, error, server_revision],
        )?;
        Ok(())
    }

    fn tick_sent(
        &self,
        id: &str,
        day: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        self.conn.execute(
            "UPDATE habit_logs SET sent = max(sent, ?3),
               error = CASE WHEN revision = ?3 THEN ?4 ELSE error END,
               server_revision = CASE WHEN ?5 IS NOT NULL THEN ?5 ELSE server_revision END
             WHERE habit_id = ?1 AND day = ?2",
            params![id, day, revision, error, server_revision],
        )?;
        Ok(())
    }

    /// The server's habits and recent ticks replace the device's, except
    /// what the device holds.
    fn apply_habits(
        &self,
        habits: &[ServerHabit],
        ticks: &[ServerHabitLog],
        since: &str,
    ) -> Result<()> {
        let tx = self.conn.unchecked_transaction()?;
        tx.execute(&format!("DELETE FROM habits WHERE NOT {HELD}"), [])?;
        for h in habits {
            let name = h.name.trim();
            if name.is_empty() || name.chars().count() > MAX_NAME {
                continue;
            }
            let small = h
                .small_version
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty() && s.chars().count() <= MAX_SMALL);
            tx.execute(
                "INSERT INTO habits (id, name, small_version, sort_order, created_at, archived_at,
                   server_revision)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7) ON CONFLICT (id) DO NOTHING",
                params![
                    h.id,
                    name,
                    small,
                    h.sort_order,
                    h.created_at,
                    h.archived_at,
                    h.sync_revision
                ],
            )?;
        }
        tx.execute(
            &format!("DELETE FROM habit_logs WHERE day >= ?1 AND NOT {HELD}"),
            [since],
        )?;
        for t in ticks {
            if !valid_day(&t.day) {
                continue;
            }
            tx.execute(
                "INSERT INTO habit_logs (habit_id, day, done, server_revision)
                 VALUES (?1, ?2, ?3, ?4)
                 ON CONFLICT (habit_id, day) DO NOTHING",
                params![t.habit_id, t.day, t.present, t.sync_revision],
            )?;
        }
        tx.commit()?;
        Ok(())
    }
}

impl WellnessCoreRef<'_> {
    fn habits_product(&self) -> Result<()> {
        if self.remote.domain() == "wellness" {
            Ok(())
        } else {
            Err(CoreError::InvalidCheckin)
        }
    }

    /// The member's habits, in their order, each ticked or not on `day`.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day; any store failure.
    pub(crate) fn habits(&self, day: &str) -> Result<Vec<Habit>> {
        if !valid_day(day) {
            return Err(CoreError::InvalidCheckin);
        }
        self.db().habits_on(day)
    }

    /// Adds a habit in the member's words; its id.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an empty or long name, or a
    /// product without habits.
    pub(crate) fn add_habit(&self, name: &str) -> Result<String> {
        self.habits_product()?;
        let name = clean_name(name)?;
        self.db().add_habit(&name)
    }

    /// Ticks a habit on `day`, or unticks it.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a malformed day or a habit that is
    /// gone.
    pub(crate) fn set_habit_done(&self, id: &str, day: &str, done: bool) -> Result<()> {
        if !valid_day(day) {
            return Err(CoreError::InvalidCheckin);
        }
        self.db().tick(id, day, done)
    }

    /// Sets a habit's low-battery version; an empty one clears it.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a long version or a habit that is
    /// gone.
    pub(crate) fn set_habit_small_version(&self, id: &str, text: &str) -> Result<()> {
        let t = text.trim();
        if t.chars().count() > MAX_SMALL {
            return Err(CoreError::InvalidCheckin);
        }
        let value = (!t.is_empty()).then_some(t);
        self.db().change_habit(id, "small_version = ?2", &value)
    }

    /// Removes a habit (archived; its past days stay).
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for a habit that is gone.
    pub(crate) fn remove_habit(&self, id: &str) -> Result<()> {
        let at = stamp(OffsetDateTime::now_utc());
        self.db().change_habit(id, "archived_at = ?2", &at)
    }

    /// Sends queued habits, then queued ticks, then refreshes both. Stops at
    /// the first change that cannot be delivered; a refusal is kept.
    pub(crate) fn sync_habits(&self, session: &mut crate::remote::Session) -> Result<()> {
        // Bound first: the store's lock is released before each push.
        let habits = self.db().queued_habits()?;
        for q in habits {
            let sent = match self.remote.push_habit(&session.access_token, &q.item) {
                Err(CoreError::SignedOut) => {
                    *session = self.renew(session)?;
                    self.remote.push_habit(&session.access_token, &q.item)
                }
                other => other,
            };
            match sent {
                Ok(server_revision) => {
                    self.db()
                        .habit_sent(&q.item.id, q.revision, None, Some(server_revision))?;
                }
                Err(CoreError::Rejected(code)) => {
                    self.db()
                        .habit_sent(&q.item.id, q.revision, Some(&code), None)?;
                }
                Err(error) => return Err(error),
            }
        }
        let ticks = self.db().queued_ticks()?;
        for q in ticks {
            let sent = match self.remote.push_habit_tick(&session.access_token, &q.item) {
                Err(CoreError::SignedOut) => {
                    *session = self.renew(session)?;
                    self.remote.push_habit_tick(&session.access_token, &q.item)
                }
                other => other,
            };
            match sent {
                Ok(server_revision) => {
                    self.db().tick_sent(
                        &q.item.habit_id,
                        &q.item.day,
                        q.revision,
                        None,
                        Some(server_revision),
                    )?;
                }
                Err(CoreError::Rejected(code)) => {
                    self.db().tick_sent(
                        &q.item.habit_id,
                        &q.item.day,
                        q.revision,
                        Some(&code),
                        None,
                    )?;
                }
                Err(error) => return Err(error),
            }
        }
        let since = (OffsetDateTime::now_utc() - time::Duration::days(i64::from(DAYS_PULLED)))
            .date()
            .to_string();
        let (habits, ticks) = match self.remote.fetch_habits(&session.access_token, &since) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                self.remote.fetch_habits(&session.access_token, &since)
            }
            other => other,
        }?;
        self.db().apply_habits(&habits, &ticks, &since)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::store::Store;

    fn habit(id: &str, archived_at: Option<String>) -> ServerHabit {
        ServerHabit {
            id: id.into(),
            name: "Stretch".into(),
            small_version: None,
            sort_order: 0,
            created_at: "2026-01-01T00:00:00Z".into(),
            archived_at,
            sync_revision: 1,
        }
    }

    #[test]
    fn an_archived_habit_syncs_as_archived_not_as_a_missing_row() {
        let db = Store::open_in_memory(&[7; 32]).unwrap();
        db.apply_habits(
            &[habit("h1", Some("2026-01-02T00:00:00Z".into()))],
            &[ServerHabitLog {
                habit_id: "h1".into(),
                day: "2026-01-01".into(),
                present: true,
                sync_revision: 1,
            }],
            "2026-01-01",
        )
        .unwrap();
        let archived: Option<String> = db
            .conn
            .query_row("SELECT archived_at FROM habits WHERE id = 'h1'", [], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(archived.as_deref(), Some("2026-01-02T00:00:00Z"));
        assert_eq!(db.habits_on("2026-01-01").unwrap().len(), 0);
        let named: i64 = db
            .conn
            .query_row(
                "SELECT count(*) FROM habit_logs l JOIN habits h ON h.id = l.habit_id",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(named, 1);
    }

    #[test]
    fn a_live_server_habit_keeps_syncing_without_an_archive_day() {
        let db = Store::open_in_memory(&[7; 32]).unwrap();
        db.apply_habits(&[habit("h1", None)], &[], "2026-01-01")
            .unwrap();
        assert_eq!(db.habits_on("2026-01-01").unwrap().len(), 1);
    }
}
