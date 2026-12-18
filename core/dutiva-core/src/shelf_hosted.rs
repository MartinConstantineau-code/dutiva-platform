//! Dutiva-hosted (`synced`) Library metadata sync. The server orders writes;
//! the library key keeps every record sealed. This module currently implements
//! the collection vertical slice. Item rows are deliberately not skipped: if
//! one appears in the mixed server feed the sync fails closed until item
//! application lands, rather than advancing the shared cursor past it.

use rusqlite::{OptionalExtension, params};
use uuid::Uuid;

use crate::CoreError;
use crate::error::Result;
use crate::remote::{LibraryHostedFeedRow, LibraryHostedWrite, LibraryHostedWriteOutcome, Session};
use crate::shelf::LibraryCollectionSync;
use crate::shelf::{HOSTED_DEVICE_ID, LibraryCoreRef, base64, invalid, unbase64};
use crate::shelf_record::{CollRecord, record_json, record_opened};

#[derive(Debug, Clone)]
struct CollState {
    id: String,
    name: String,
    created_at: String,
    deleted: bool,
    local_stamp: String,
    server_revision: Option<u64>,
    op_id: Option<String>,
    op_write_kind: Option<String>,
    op_base_revision: Option<u64>,
    op_ciphertext: Option<String>,
    op_updated_at: Option<String>,
}

fn coll_state(row: &rusqlite::Row<'_>) -> rusqlite::Result<CollState> {
    let revision = |index: usize| -> rusqlite::Result<Option<u64>> {
        row.get::<_, Option<i64>>(index)?
            .map(|v| u64::try_from(v).map_err(|_| rusqlite::Error::IntegralValueOutOfRange(0, v)))
            .transpose()
    };
    Ok(CollState {
        id: row.get(0)?,
        name: row.get(1)?,
        created_at: row.get(2)?,
        deleted: row.get::<_, i64>(4)? != 0,
        local_stamp: row.get(5)?,
        server_revision: revision(7)?,
        op_id: row.get(8)?,
        op_write_kind: row.get(9)?,
        op_base_revision: revision(10)?,
        op_ciphertext: row.get(11)?,
        op_updated_at: row.get(12)?,
    })
}

const COLL_STATE_SELECT: &str = "SELECT id, name, created_at, dirty, deleted, local_stamp, \
 mirror_stamp, server_revision, op_id, op_write_kind, op_base_revision, op_ciphertext, \
 op_updated_at FROM shelf_hosted_collections";

impl LibraryCoreRef<'_> {
    fn hosted_call<T>(&self, session: &mut Session, call: impl Fn(&str) -> Result<T>) -> Result<T> {
        match call(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.core.renew(session)?;
                call(&session.access_token)
            }
            other => other,
        }
    }

    fn hosted_device_id(&self) -> Result<String> {
        let id = self
            .db()
            .meta_get(HOSTED_DEVICE_ID)?
            .filter(|id| Uuid::parse_str(id).is_ok() && id.contains('-'))
            .ok_or_else(|| invalid("device_not_registered"))?;
        Ok(id)
    }

    /// Synchronizes collections only. This is intentionally narrower than
    /// full Library sync: item rows in the mixed feed fail closed until their
    /// object/manifest client integration exists.
    pub(crate) fn library_sync_collections(&self) -> Result<LibraryCollectionSync> {
        self.shelf_product()?;
        let _one_at_a_time = crate::shelf::lock(&self.shelf_state().hosted_sync);
        let device_id = self.hosted_device_id()?;
        let mut session = self.core.fresh_session()?;
        let mut sync = LibraryCollectionSync::default();
        for _ in 0..200 {
            self.hosted_pull_collections(&mut session, &device_id, &mut sync)?;
            match self.hosted_push_collection(&mut session, &device_id)? {
                PushStep::Clean => break,
                PushStep::Pushed => sync.pushed += 1,
                PushStep::ResolvedLocally => {}
                PushStep::Conflict => sync.conflicts += 1,
            }
        }
        if self.hosted_dirty_collection()?.is_some() {
            return Err(CoreError::Server("sync_incomplete".into()));
        }
        Ok(sync)
    }

    fn hosted_dirty_collection(&self) -> Result<Option<CollState>> {
        let db = self.db();
        db.conn
            .query_row(
                &format!("{COLL_STATE_SELECT} WHERE dirty = 1 ORDER BY local_stamp, id LIMIT 1"),
                [],
                coll_state,
            )
            .optional()
            .map_err(Into::into)
    }

    fn hosted_collection_state(&self, id: &str) -> Result<Option<CollState>> {
        let db = self.db();
        db.conn
            .query_row(
                &format!("{COLL_STATE_SELECT} WHERE id = ?1"),
                [id],
                coll_state,
            )
            .optional()
            .map_err(Into::into)
    }

    fn hosted_pull_collections(
        &self,
        session: &mut Session,
        device_id: &str,
        sync: &mut LibraryCollectionSync,
    ) -> Result<()> {
        for _ in 0..100 {
            let cursor: u64 = {
                let db = self.db();
                let raw: i64 = db.conn.query_row(
                    "SELECT cursor FROM shelf_hosted_cursor WHERE one = 1",
                    [],
                    |r| r.get(0),
                )?;
                u64::try_from(raw).map_err(|_| CoreError::Store("bad_cursor".into()))?
            };
            let page = self.hosted_call(session, |token| {
                self.core
                    .remote
                    .library_sync_feed(token, device_id, cursor, 50)
            })?;
            if page.rows.len() > 50 || page.cursor < cursor {
                return Err(CoreError::Server("bad_response".into()));
            }
            let row_count = page.rows.len();
            let mut last_revision = cursor;
            for row in page.rows {
                if row.server_revision <= last_revision {
                    return Err(CoreError::Server("bad_response".into()));
                }
                last_revision = row.server_revision;
                if self.hosted_apply_feed_row(&row)? {
                    sync.pulled += 1;
                }
            }
            if page.cursor != last_revision {
                return Err(CoreError::Server("bad_response".into()));
            }
            if page.complete {
                return Ok(());
            }
            if row_count == 0 && page.cursor == cursor {
                return Err(CoreError::Server("bad_response".into()));
            }
        }
        Err(CoreError::Server("sync_incomplete".into()))
    }

    /// Applies one server-ordered collection row and advances the shared
    /// cursor in the same transaction. A dirty local collection is not
    /// overwritten: the server state is recorded as the new base for a later,
    /// non-blind retry of the local change.
    fn hosted_apply_feed_row(&self, row: &LibraryHostedFeedRow) -> Result<bool> {
        if row.target_kind != "collection" {
            // The feed is mixed. Skipping an item while advancing the shared
            // cursor would permanently lose it for the later item-sync slice.
            return Err(CoreError::Server("unsupported_sync_target".into()));
        }
        if row.record_version != 1 {
            return Err(invalid("unreadable"));
        }
        Uuid::parse_str(&row.target_id).map_err(|_| invalid("unreadable"))?;
        let sealed = unbase64(&row.ciphertext_base64).ok_or_else(|| invalid("unreadable"))?;
        let plain = crate::shelf_seal::open(&self.library_key()?, "shelf@own coll", &sealed)
            .ok_or_else(|| invalid("unreadable"))?;
        let plain = record_opened(&plain)?;
        let record: CollRecord =
            serde_json::from_slice(&plain).map_err(|_| invalid("unreadable"))?;
        if record.v != 1 || record.id != row.target_id || record.updated_at.is_empty() {
            return Err(invalid("unreadable"));
        }

        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        let prior: Option<(bool, Option<i64>)> = tx
            .query_row(
                "SELECT dirty, server_revision FROM shelf_hosted_collections WHERE id = ?1",
                [&row.target_id],
                |r| Ok((r.get::<_, i64>(0)? != 0, r.get(1)?)),
            )
            .optional()?;
        let already = prior
            .as_ref()
            .and_then(|(_, revision)| *revision)
            .and_then(|revision| u64::try_from(revision).ok())
            == Some(row.server_revision);
        if !already {
            let dirty = prior.as_ref().is_some_and(|(dirty, _)| *dirty);
            if dirty {
                tx.execute(
                    "UPDATE shelf_hosted_collections SET mirror_stamp = ?2, server_revision = ?3 \
                     WHERE id = ?1",
                    params![
                        row.target_id,
                        record.updated_at,
                        i64::try_from(row.server_revision).unwrap_or(i64::MAX),
                    ],
                )?;
            } else {
                if row.tombstoned {
                    tx.execute("DELETE FROM shelf_collections WHERE id = ?1", [&record.id])?;
                } else {
                    let name_taken: bool = tx.query_row(
                        "SELECT EXISTS (SELECT 1 FROM shelf_collections \
                         WHERE lower(name) = lower(?1) AND id IS NOT ?2)",
                        params![record.name, record.id],
                        |r| r.get(0),
                    )?;
                    if name_taken {
                        return Err(invalid("name_taken"));
                    }
                    tx.execute(
                        "INSERT INTO shelf_collections (id, name, created_at, updated_at) \
                         VALUES (?1, ?2, ?3, ?4) \
                         ON CONFLICT (id) DO UPDATE SET name = ?2, updated_at = ?4",
                        params![record.id, record.name, record.created_at, record.updated_at],
                    )?;
                }
                tx.execute(
                    "INSERT INTO shelf_hosted_collections \
                     (id, name, created_at, dirty, deleted, local_stamp, mirror_stamp, server_revision) \
                     VALUES (?1, ?2, ?3, 0, ?4, ?5, ?5, ?6) \
                     ON CONFLICT (id) DO UPDATE SET \
                       name = excluded.name, created_at = excluded.created_at, dirty = 0, \
                       deleted = excluded.deleted, local_stamp = excluded.local_stamp, \
                       mirror_stamp = excluded.mirror_stamp, \
                       server_revision = excluded.server_revision",
                    params![
                        record.id,
                        record.name,
                        record.created_at,
                        i64::from(row.tombstoned),
                        record.updated_at,
                        i64::try_from(row.server_revision).unwrap_or(i64::MAX),
                    ],
                )?;
            }
        }
        tx.execute(
            "UPDATE shelf_hosted_cursor SET cursor = max(cursor, ?1) WHERE one = 1",
            [i64::try_from(row.server_revision).unwrap_or(i64::MAX)],
        )?;
        tx.commit()?;
        Ok(!already)
    }

    /// Durably prepares one operation envelope before its first network use.
    /// The random id, random nonce ciphertext, base revision and record stamp
    /// are one atomic row update; a later retry never regenerates any of them.
    fn hosted_prepare_collection_op(&self, mut state: CollState) -> Result<CollState> {
        if state.op_id.is_some() {
            return Ok(state);
        }
        let record = CollRecord {
            v: 1,
            id: state.id.clone(),
            name: state.name.clone(),
            created_at: state.created_at.clone(),
            updated_at: state.local_stamp.clone(),
        };
        let plain = record_json(&record)?;
        let sealed = crate::shelf_seal::seal(&self.library_key()?, "shelf@own coll", &plain)
            .ok_or_else(|| CoreError::Store("random".into()))?;
        let operation_id = Uuid::new_v4().hyphenated().to_string();
        let write_kind = if state.deleted { "delete" } else { "upsert" };
        self.db().conn.execute(
            "UPDATE shelf_hosted_collections SET \
               op_id = ?2, op_write_kind = ?3, op_base_revision = ?4, \
               op_ciphertext = ?5, op_updated_at = ?6 \
             WHERE id = ?1 AND op_id IS NULL",
            params![
                state.id,
                operation_id,
                write_kind,
                state
                    .server_revision
                    .map(|v| i64::try_from(v).unwrap_or(i64::MAX)),
                base64(&sealed),
                state.local_stamp,
            ],
        )?;
        state = self
            .hosted_collection_state(&state.id)?
            .ok_or_else(|| CoreError::Store("sync_state".into()))?;
        Ok(state)
    }

    /// Prepares or reuses one dirty collection's durable write envelope, then
    /// sends it once. `Offline` leaves every byte unchanged for exact retry.
    fn hosted_push_collection(&self, session: &mut Session, device_id: &str) -> Result<PushStep> {
        let Some(mut state) = self.hosted_dirty_collection()? else {
            return Ok(PushStep::Clean);
        };
        if state.deleted && state.server_revision.is_none() && state.op_id.is_none() {
            // A collection deleted before its first admission never existed in
            // the member's hosted library; no tombstone needs to leak timing there.
            // That shortcut is only safe before an operation envelope exists.
            // Once one does, the first network use is unknowable after an
            // uncertain failure, so exact retry has to settle it before the
            // delete can become a new server-ordered write.
            self.db().conn.execute(
                "DELETE FROM shelf_hosted_collections WHERE id = ?1",
                [&state.id],
            )?;
            return Ok(PushStep::ResolvedLocally);
        }
        state = self.hosted_prepare_collection_op(state)?;

        let operation_id = state
            .op_id
            .clone()
            .ok_or_else(|| CoreError::Store("sync_state".into()))?;
        let write_kind = state
            .op_write_kind
            .clone()
            .ok_or_else(|| CoreError::Store("sync_state".into()))?;
        let ciphertext = state
            .op_ciphertext
            .clone()
            .ok_or_else(|| CoreError::Store("sync_state".into()))?;
        let op_updated_at = state
            .op_updated_at
            .clone()
            .ok_or_else(|| CoreError::Store("sync_state".into()))?;
        let write = LibraryHostedWrite {
            operation_id,
            target_kind: "collection".into(),
            target_id: state.id.clone(),
            write_kind: write_kind.clone(),
            base_revision: state.op_base_revision,
            ciphertext_base64: ciphertext,
            manifest_id: None,
        };
        let outcome: LibraryHostedWriteOutcome = self.hosted_call(session, |token| {
            self.core
                .remote
                .library_sync_write(token, device_id, &write)
        })?;
        match outcome.outcome.as_str() {
            "applied" => {
                let revision = outcome
                    .server_revision
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                let db = self.db();
                db.conn.execute(
                    "UPDATE shelf_hosted_collections SET \
                       mirror_stamp = ?2, server_revision = ?3, \
                       dirty = CASE WHEN local_stamp = ?4 THEN 0 ELSE 1 END, \
                       op_id = NULL, op_write_kind = NULL, op_base_revision = NULL, \
                       op_ciphertext = NULL, op_updated_at = NULL \
                     WHERE id = ?1",
                    params![
                        state.id,
                        op_updated_at,
                        i64::try_from(revision).unwrap_or(i64::MAX),
                        op_updated_at,
                    ],
                )?;
                Ok(PushStep::Pushed)
            }
            "conflict" => {
                // The server stores even a conflict receipt under this operation
                // id, so rebasing it would be an operation conflict. Clear only
                // the terminal envelope; the dirty desired state survives and a
                // fresh operation is prepared after the server state is read.
                self.db().conn.execute(
                    "UPDATE shelf_hosted_collections SET \
                       op_id = NULL, op_write_kind = NULL, op_base_revision = NULL, \
                       op_ciphertext = NULL, op_updated_at = NULL \
                     WHERE id = ?1",
                    [&state.id],
                )?;
                Ok(PushStep::Conflict)
            }
            _ => Err(CoreError::Server("bad_response".into())),
        }
    }
}

enum PushStep {
    Clean,
    Pushed,
    ResolvedLocally,
    Conflict,
}
