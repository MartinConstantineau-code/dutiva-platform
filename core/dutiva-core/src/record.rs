//! Your record (Wellness): facts the member wants on file, as the web's
//! `RecordSection` has them (`portal_health_items`).
//!
//! The rules live here, not in the apps:
//! - an item is one of five kinds ([`KINDS`]), a name (trimmed, never
//!   empty, at most [`MAX_TITLE`] characters written here), an optional
//!   note (at most [`MAX_NOTE`]) and an optional date;
//! - Mira reads an item only if the member lets her (`mira_shared`); the
//!   switch governs Mira only, and the provider notes list every item
//!   (they are the member's own document, copied by hand);
//! - removing is final, as on the web;
//! - everything lands on the device at once and syncs with the next
//!   `sync`; the server's items then replace the device's, except what the
//!   device still holds.

use rusqlite::params;
use serde::Deserialize;
use serde_json::Value;
use time::OffsetDateTime;
use uuid::Uuid;

use crate::error::{CoreError, Result};
use crate::store::{SQLITE_NEW_UUID, Store};
use crate::wellness_work::WellnessCoreRef;

pub use dutiva_types::wellness::RecordItem;

/// The kinds, in the order the record and the provider notes list them.
pub const KINDS: [&str; 5] = ["condition", "medication", "provider", "treatment", "event"];
/// The longest name written on this device.
pub const MAX_TITLE: usize = 300;
/// The longest note written on this device.
pub const MAX_NOTE: usize = 2_000;

/// What the server receives for one item.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RecordPush {
    /// The device's id.
    pub id: String,
    /// One of [`KINDS`].
    pub kind: String,
    /// Its name.
    pub title: String,
    /// The note, sent as `detail.note`.
    pub note: Option<String>,
    /// `YYYY-MM-DD`.
    pub occurred_on: Option<String>,
    /// Mira may read it.
    pub mira_shared: bool,
    /// RFC 3339.
    pub created_at: String,
    /// Durable idempotence identity for this exact revision.
    pub operation_id: String,
    /// The authoritative server revision this write is based on. `None`
    /// means no server base is known: either a genuinely new row or a row
    /// written before this metadata existed.
    pub base_revision: Option<i64>,
    /// Removed: the server drops it.
    pub deleted: bool,
}

/// One row of the server's `portal_health_items`, as read.
#[derive(Debug, Clone, PartialEq, Deserialize)]
pub struct ServerRecordItem {
    /// Its id.
    pub id: String,
    /// Its kind.
    pub kind: String,
    /// Its name.
    pub title: String,
    /// `{ "note": … }` as the web writes it.
    #[serde(default)]
    pub detail: Option<Value>,
    /// `YYYY-MM-DD`.
    #[serde(default)]
    pub occurred_on: Option<String>,
    /// Mira may read it.
    #[serde(default)]
    pub mira_shared: bool,
    /// RFC 3339.
    pub created_at: String,
    /// The server-issued admission revision.
    pub sync_revision: i64,
}

struct Queued<T> {
    revision: i64,
    item: T,
}

const HELD: &str = "(revision > sent OR error IS NOT NULL)";

fn valid_day(day: &str) -> bool {
    day.len() == 10
        && time::Date::parse(
            day,
            time::macros::format_description!("[year]-[month]-[day]"),
        )
        .is_ok()
}

impl Store {
    fn record_items(&self) -> Result<Vec<RecordItem>> {
        self.conn
            .prepare(
                "SELECT id, kind, title, note, occurred_on, mira_shared, created_at,
                        revision > sent OR error IS NOT NULL
                 FROM record_items WHERE deleted = 0 ORDER BY created_at DESC, id",
            )?
            .query_map([], |r| {
                Ok(RecordItem {
                    id: r.get(0)?,
                    kind: r.get(1)?,
                    title: r.get(2)?,
                    note: r.get(3)?,
                    occurred_on: r.get(4)?,
                    mira_shared: r.get(5)?,
                    created_at: r.get(6)?,
                    pending_sync: r.get(7)?,
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn change_item(&self, id: &str, set: &str, value: bool) -> Result<()> {
        let operation_id = Uuid::new_v4().to_string();
        let n = self.conn.execute(
            &format!(
                "UPDATE record_items SET {set} = ?2, revision = revision + 1, error = NULL,
                   sync_op_id = ?3
                 WHERE id = ?1 AND deleted = 0"
            ),
            params![id, value, operation_id],
        )?;
        if n == 0 {
            return Err(CoreError::InvalidCheckin);
        }
        Ok(())
    }

    fn queued_items(&self) -> Result<Vec<Queued<RecordPush>>> {
        // Rows pulled from the server have no operation identity until the
        // member changes them. Assign and persist one before the first send.
        self.conn.execute(
            &format!(
                "UPDATE record_items SET sync_op_id = {SQLITE_NEW_UUID}
                 WHERE revision > sent AND error IS NULL AND sync_op_id IS NULL"
            ),
            [],
        )?;
        // The milestones switch gates record events: what Mira may read
        // is the member's choice for the item, and the switch when the
        // item is an event. Other kinds keep their own switch alone.
        let milestones = self.journey_allowed("milestones")?;
        self.conn
            .prepare(
                "SELECT revision, id, kind, title, note, occurred_on, mira_shared, created_at,
                        sync_op_id, deleted, server_revision
                 FROM record_items WHERE revision > sent AND error IS NULL
                 ORDER BY created_at, id",
            )?
            .query_map([], |r| {
                let kind: String = r.get(2)?;
                let shared: bool = r.get(6)?;
                Ok(Queued {
                    revision: r.get(0)?,
                    item: RecordPush {
                        id: r.get(1)?,
                        kind: kind.clone(),
                        title: r.get(3)?,
                        note: r.get(4)?,
                        occurred_on: r.get(5)?,
                        mira_shared: shared && (kind != "event" || milestones),
                        created_at: r.get(7)?,
                        operation_id: r.get(8)?,
                        base_revision: r.get(10)?,
                        deleted: r.get(9)?,
                    },
                })
            })?
            .collect::<std::result::Result<_, _>>()
            .map_err(Into::into)
    }

    fn item_sent(
        &self,
        id: &str,
        revision: i64,
        error: Option<&str>,
        server_revision: Option<i64>,
    ) -> Result<()> {
        self.conn.execute(
            "UPDATE record_items SET sent = max(sent, ?2),
               error = CASE WHEN revision = ?2 THEN ?3 ELSE error END,
               server_revision = CASE WHEN ?4 IS NOT NULL THEN ?4 ELSE server_revision END
             WHERE id = ?1",
            params![id, revision, error, server_revision],
        )?;
        self.conn.execute(
            "DELETE FROM record_items WHERE id = ?1 AND deleted = 1
               AND revision <= sent AND error IS NULL",
            [id],
        )?;
        Ok(())
    }

    fn apply_items(&self, items: &[ServerRecordItem]) -> Result<()> {
        let milestones = self.journey_allowed("milestones")?;
        let tx = self.conn.unchecked_transaction()?;
        if milestones {
            tx.execute(&format!("DELETE FROM record_items WHERE NOT {HELD}"), [])?;
        } else {
            // The milestones switch is closed: the server's `mira_shared`
            // on an event is the switch's doing, not the member's choice,
            // so a fetched event keeps the choice this device holds.
            // Other kinds, and rows already removed here, go as usual.
            tx.execute(
                &format!(
                    "DELETE FROM record_items WHERE NOT {HELD}
                     AND NOT (kind = 'event' AND deleted = 0)"
                ),
                [],
            )?;
        }
        for i in items {
            let title = i.title.trim();
            if title.is_empty() || !KINDS.contains(&i.kind.as_str()) {
                continue;
            }
            let note = i
                .detail
                .as_ref()
                .and_then(|d| d["note"].as_str())
                .map(str::trim)
                .filter(|n| !n.is_empty());
            let day = i.occurred_on.as_deref().filter(|d| valid_day(d));
            if !milestones && i.kind == "event" {
                tx.execute(
                    "INSERT INTO record_items
                       (id, kind, title, note, occurred_on, mira_shared, created_at, server_revision)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
                     ON CONFLICT (id) DO UPDATE SET
                       title = CASE WHEN revision > sent OR error IS NOT NULL THEN title
                                    ELSE excluded.title END,
                       note = CASE WHEN revision > sent OR error IS NOT NULL THEN note
                                   ELSE excluded.note END,
                       occurred_on = CASE WHEN revision > sent OR error IS NOT NULL THEN occurred_on
                                          ELSE excluded.occurred_on END,
                       created_at = CASE WHEN revision > sent OR error IS NOT NULL THEN created_at
                                         ELSE excluded.created_at END,
                       server_revision = CASE WHEN revision > sent OR error IS NOT NULL THEN server_revision
                                              ELSE excluded.server_revision END",
                    params![
                        i.id,
                        i.kind,
                        title,
                        note,
                        day,
                        i.mira_shared,
                        i.created_at,
                        i.sync_revision
                    ],
                )?;
            } else {
                tx.execute(
                    "INSERT INTO record_items
                       (id, kind, title, note, occurred_on, mira_shared, created_at, server_revision)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8) ON CONFLICT (id) DO NOTHING",
                    params![
                        i.id,
                        i.kind,
                        title,
                        note,
                        day,
                        i.mira_shared,
                        i.created_at,
                        i.sync_revision
                    ],
                )?;
            }
        }
        tx.commit()?;
        Ok(())
    }
}

impl WellnessCoreRef<'_> {
    /// Your record, newest first.
    ///
    /// # Errors
    /// Any store failure.
    pub(crate) fn record_items(&self) -> Result<Vec<RecordItem>> {
        self.db().record_items()
    }

    /// Adds an item; its id. Mira does not read it until the member says so.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an unknown kind, an empty or long
    /// name, a long note, a malformed date, or a product without a record.
    pub(crate) fn add_record_item(
        &self,
        kind: &str,
        title: &str,
        note: Option<&str>,
        occurred_on: Option<&str>,
    ) -> Result<String> {
        if self.remote.domain() != "wellness" || !KINDS.contains(&kind) {
            return Err(CoreError::InvalidCheckin);
        }
        let title = title.trim();
        if title.is_empty() || title.chars().count() > MAX_TITLE {
            return Err(CoreError::InvalidCheckin);
        }
        let note = note.map(str::trim).filter(|n| !n.is_empty());
        if note.is_some_and(|n| n.chars().count() > MAX_NOTE) {
            return Err(CoreError::InvalidCheckin);
        }
        let day = occurred_on.map(str::trim).filter(|d| !d.is_empty());
        if day.is_some_and(|d| !valid_day(d)) {
            return Err(CoreError::InvalidCheckin);
        }
        let id = Uuid::new_v4().to_string();
        let operation_id = Uuid::new_v4().to_string();
        let now = OffsetDateTime::now_utc()
            .format(&time::format_description::well_known::Rfc3339)
            .unwrap_or_default();
        self.db().conn.execute(
            "INSERT INTO record_items
               (id, kind, title, note, occurred_on, created_at, revision, sync_op_id)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, 1, ?7)",
            params![id, kind, title, note, day, now, operation_id],
        )?;
        Ok(id)
    }

    /// Lets Mira read an item, or takes that back.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an item that is gone.
    pub(crate) fn share_record_item(&self, id: &str, shared: bool) -> Result<()> {
        self.db().change_item(id, "mira_shared", shared)
    }

    /// Removes an item, here at once and on the server with the next sync.
    ///
    /// # Errors
    /// [`CoreError::InvalidCheckin`] for an item that is gone.
    pub(crate) fn remove_record_item(&self, id: &str) -> Result<()> {
        self.db().change_item(id, "deleted", true)
    }

    /// The name the member gave their account, for the provider notes.
    /// `None` when they gave none.
    ///
    /// # Errors
    /// The online errors.
    pub(crate) fn member_name(&self) -> Result<Option<String>> {
        if self.remote.domain() != "wellness" {
            return Ok(None);
        }
        let session = self.fresh_session()?;
        let me = session.user_id.clone();
        // The user id is the server's UUID: nothing to escape.
        let path = format!("/rest/v1/portal_members?select=display_name&user_id=eq.{me}");
        let v = match self.remote.get_rows(&session.access_token, &path) {
            Err(CoreError::SignedOut) => self
                .remote
                .get_rows(&self.renew(&session)?.access_token, &path),
            other => other,
        }?;
        Ok(v[0]["display_name"]
            .as_str()
            .map(str::trim)
            .filter(|n| !n.is_empty())
            .map(str::to_owned))
    }

    /// Sends queued items, then refreshes them.
    pub(crate) fn sync_record(&self, session: &mut crate::remote::Session) -> Result<()> {
        // Bound first: the store's lock is released before each push.
        let items = self.db().queued_items()?;
        for q in items {
            let sent = match self.remote.push_record_item(&session.access_token, &q.item) {
                Err(CoreError::SignedOut) => {
                    *session = self.renew(session)?;
                    self.remote.push_record_item(&session.access_token, &q.item)
                }
                other => other,
            };
            match sent {
                Ok(server_revision) => {
                    self.db()
                        .item_sent(&q.item.id, q.revision, None, Some(server_revision))?;
                }
                Err(CoreError::Rejected(code)) => {
                    self.db()
                        .item_sent(&q.item.id, q.revision, Some(&code), None)?;
                }
                Err(error) => return Err(error),
            }
        }
        let items = match self.remote.fetch_record(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.renew(session)?;
                self.remote.fetch_record(&session.access_token)
            }
            other => other,
        }?;
        self.db().apply_items(&items)
    }
}
