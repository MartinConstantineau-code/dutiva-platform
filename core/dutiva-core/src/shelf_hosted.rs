//! Dutiva-hosted (`synced`) Library sync primitives. The server orders writes;
//! the library key keeps every record and object sealed. This module currently
//! implements collection and item metadata sync plus object upload/download
//! building blocks. The shared cursor may advance only after each mixed-feed
//! row is applied or its conflict is durably preserved; unknown future rows
//! still fail closed rather than being skipped.

use std::collections::{BTreeMap, HashSet};

use rusqlite::{OptionalExtension, params};
use uuid::Uuid;

use crate::CoreError;
use crate::error::Result;
use crate::remote::{
    LibraryHostedChunkDecl, LibraryHostedFeedRow, LibraryHostedWrite, LibraryHostedWriteOutcome,
    Session,
};
use crate::shelf::LibraryMetadataSync;
use crate::shelf::{
    HOSTED_DEVICE_ID, LibraryCoreRef, LibraryHostedUpload, base64, chunk_file, invalid, lock,
    unbase64, unhex,
};
use crate::shelf_crypt::SecretKey;
use crate::shelf_record::{
    CollRecord, ItemRecord, ItemTombRecord, record_json, record_opened, write_item_record,
};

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

#[derive(Debug, Clone)]
struct ItemState {
    id: String,
    deleted: i64,
    local_stamp: String,
    server_revision: Option<u64>,
    op_id: Option<String>,
    op_write_kind: Option<String>,
    op_base_revision: Option<u64>,
    op_ciphertext: Option<String>,
    op_updated_at: Option<String>,
    op_manifest_id: Option<String>,
}

fn item_state(row: &rusqlite::Row<'_>) -> rusqlite::Result<ItemState> {
    let revision = |index: usize| -> rusqlite::Result<Option<u64>> {
        row.get::<_, Option<i64>>(index)?
            .map(|v| u64::try_from(v).map_err(|_| rusqlite::Error::IntegralValueOutOfRange(0, v)))
            .transpose()
    };
    Ok(ItemState {
        id: row.get(0)?,
        deleted: row.get(2)?,
        local_stamp: row.get(3)?,
        server_revision: revision(5)?,
        op_id: row.get(6)?,
        op_write_kind: row.get(7)?,
        op_base_revision: revision(8)?,
        op_ciphertext: row.get(9)?,
        op_updated_at: row.get(10)?,
        op_manifest_id: row.get(11)?,
    })
}

const ITEM_STATE_SELECT: &str = "SELECT id, dirty, deleted, local_stamp, mirror_stamp, \
 server_revision, op_id, op_write_kind, op_base_revision, op_ciphertext, op_updated_at, \
 op_manifest_id FROM shelf_hosted_items";

type ItemUpsert = (ItemRecord, Vec<(Vec<u8>, u32)>);

struct ItemRowPlain {
    stamp: String,
    delete_mode: i64,
    upsert: Option<ItemUpsert>,
    erase: bool,
}

type ItemPrior = (bool, i64, String, Option<i64>);
type CollectionPrior = (bool, String, String, bool, String, Option<i64>);

fn item_row_matches_local(
    prior: &ItemPrior,
    tombstoned: bool,
    delete_mode: i64,
    stamp: &str,
    upsert: Option<&ItemUpsert>,
    current_record: Option<&ItemRecord>,
) -> bool {
    let (dirty, deleted, local_stamp, _) = prior;
    if !*dirty {
        return false;
    }
    if tombstoned {
        *deleted == delete_mode && local_stamp.as_str() == stamp
    } else if *deleted == 0 {
        upsert.is_some_and(|(record, _)| {
            current_record == Some(record) && local_stamp == &record.updated_at
        })
    } else {
        false
    }
}

fn collection_row_matches_local(
    prior: &CollectionPrior,
    tombstoned: bool,
    record: &CollRecord,
) -> bool {
    let (dirty, name, created_at, deleted, local_stamp, _) = prior;
    *dirty
        && *deleted == tombstoned
        && record.name == *name
        && record.created_at == *created_at
        && record.updated_at == *local_stamp
}

fn item_prior(conn: &rusqlite::Connection, target_id: &str) -> Result<Option<ItemPrior>> {
    conn.query_row(
        "SELECT dirty, deleted, local_stamp, server_revision \
         FROM shelf_hosted_items WHERE id = ?1",
        [target_id],
        |r| Ok((r.get::<_, i64>(0)? != 0, r.get(1)?, r.get(2)?, r.get(3)?)),
    )
    .optional()
    .map_err(Into::into)
}

fn collection_prior(
    conn: &rusqlite::Connection,
    target_id: &str,
) -> Result<Option<CollectionPrior>> {
    conn.query_row(
        "SELECT dirty, name, created_at, deleted, local_stamp, server_revision \
         FROM shelf_hosted_collections WHERE id = ?1",
        [target_id],
        |r| {
            Ok((
                r.get::<_, i64>(0)? != 0,
                r.get(1)?,
                r.get(2)?,
                r.get::<_, i64>(3)? != 0,
                r.get(4)?,
                r.get(5)?,
            ))
        },
    )
    .optional()
    .map_err(Into::into)
}

type UploadShape = (Vec<(String, u32)>, u32, u64);

#[derive(Debug, Clone)]
struct UploadState {
    item_id: String,
    item_size: u64,
    operation_id: String,
    manifest_id: Option<String>,
    expected_chunks: u32,
    total_sealed_bytes: u64,
    committed: bool,
    chunks: Vec<(String, u32)>,
}

fn valid_uuid(value: &str) -> bool {
    Uuid::parse_str(value).is_ok() && value.contains('-')
}

/// A lowercase RFC UUID shaped as a version-4 value but derived deterministically
/// under the library key. Browser vault retention is asynchronous; when an exact
/// write envelope is lost while the semantic local write survives, regenerating
/// the same id and ciphertext lets the endpoint's exact-replay boundary settle
/// the first network attempt instead of manufacturing a conflicting operation.
fn keyed_uuid(key: &SecretKey, context: &'static str, fields: &[&[u8]]) -> String {
    let operation_key = blake3::derive_key(context, key.expose());
    let mut hash = blake3::Hasher::new_keyed(&operation_key);
    for field in fields {
        hash.update(&(field.len() as u64).to_le_bytes());
        hash.update(field);
    }
    let mut bytes = [0u8; 16];
    bytes.copy_from_slice(&hash.finalize().as_bytes()[..16]);
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    Uuid::from_bytes(bytes).hyphenated().to_string()
}

/// `upload_epoch` is the item's latest admitted server revision (empty before
/// first admission). It keeps exact replay stable while metadata edits wait for
/// that admission, but changes after the server-ordered tombstones/replacements
/// whose object cleanup makes a later upload a new logical operation.
fn upload_operation_id(
    key: &SecretKey,
    item_id: &str,
    upload_epoch: &str,
    chunks: &[(String, u32)],
    expected_chunks: u32,
    total_sealed_bytes: u64,
    prior_operation_id: Option<&str>,
) -> String {
    let mut owned = vec![
        item_id.as_bytes().to_vec(),
        upload_epoch.as_bytes().to_vec(),
        expected_chunks.to_string().into_bytes(),
        total_sealed_bytes.to_string().into_bytes(),
        prior_operation_id.unwrap_or("").as_bytes().to_vec(),
    ];
    for (chunk_id, sealed_bytes) in chunks {
        owned.push(chunk_id.as_bytes().to_vec());
        owned.push(sealed_bytes.to_string().into_bytes());
    }
    let fields: Vec<&[u8]> = owned.iter().map(Vec::as_slice).collect();
    keyed_uuid(key, "dutiva library upload operation id v1", &fields)
}

fn write_operation_id(
    key: &SecretKey,
    target_kind: &str,
    target_id: &str,
    write_kind: &str,
    base_revision: Option<u64>,
    manifest_id: Option<&str>,
    plain: &[u8],
) -> String {
    let base = base_revision.map_or_default(|v| v.to_string());
    keyed_uuid(
        key,
        "dutiva library sync write operation id v1",
        &[
            target_kind.as_bytes(),
            target_id.as_bytes(),
            write_kind.as_bytes(),
            base.as_bytes(),
            manifest_id.unwrap_or("").as_bytes(),
            plain,
        ],
    )
}

fn terminal_manifest(error: &CoreError) -> bool {
    matches!(
        error,
        CoreError::Rejected(code)
            if code == "manifest_expired" || code == "manifest_not_open"
    )
}

/// A presigned object URL is an external capability. The core accepts only
/// HTTPS, or plaintext HTTP at the loopback/private addresses used by the
/// reviewed disposable object service; it never sends ciphertext to another
/// scheme, a credentialed authority, or a malformed host.
pub(crate) fn valid_presigned_object_url(url: &str) -> bool {
    if url.is_empty() || !url.is_ascii() || url.bytes().any(|b| !b.is_ascii_graphic()) {
        return false;
    }
    let Some((scheme, rest)) = url.split_once("://") else {
        return false;
    };
    if scheme != "https" && scheme != "http" {
        return false;
    }
    let authority_end = rest.find(['/', '?', '#']).unwrap_or(rest.len());
    let authority = &rest[..authority_end];
    if authority.is_empty() || authority.contains('@') || rest.contains('#') {
        return false;
    }
    let (host, port) = if let Some(v6) = authority.strip_prefix('[') {
        let Some((host, after)) = v6.split_once(']') else {
            return false;
        };
        if host.parse::<std::net::Ipv6Addr>().is_err() {
            return false;
        }
        (host.to_owned(), after.strip_prefix(':'))
    } else {
        if authority.matches(':').count() > 1 {
            return false;
        }
        match authority.split_once(':') {
            Some((host, port)) => (host.to_owned(), Some(port)),
            None => (authority.to_owned(), None),
        }
    };
    let valid_name = host.parse::<std::net::Ipv4Addr>().is_ok()
        || (!host.is_empty()
            && host.len() <= 253
            && host.split('.').all(|label| {
                !label.is_empty()
                    && label.len() <= 63
                    && label
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b == b'-')
                    && !label.starts_with('-')
                    && !label.ends_with('-')
            }));
    if !valid_name
        || port.is_some_and(|port| {
            port.is_empty()
                || !port.bytes().all(|b| b.is_ascii_digit())
                || port.parse::<u16>().is_err()
        })
    {
        return false;
    }
    scheme == "https" || crate::host::private_host(&host.to_ascii_lowercase())
}

impl LibraryCoreRef<'_> {
    fn hosted_upload_shape(&self, item_id: &str) -> Result<UploadShape> {
        let manifest = self.manifest(item_id)?;
        let mut deduped = BTreeMap::<String, u32>::new();
        {
            let db = self.db();
            for (chunk, _) in &manifest.chunks {
                let rewrite_pending: bool = db.conn.query_row(
                    "SELECT EXISTS(SELECT 1 FROM shelf_hosted_rewrites WHERE chunk_id = ?1)",
                    params![&chunk[..]],
                    |r| r.get(0),
                )?;
                if rewrite_pending {
                    return Err(invalid("not_supported"));
                }
                let hex = crate::shelf::hex(chunk);
                let len: i64 = db
                    .conn
                    .query_row(
                        "SELECT sealed_len FROM shelf_chunks WHERE id = ?1",
                        params![&chunk[..]],
                        |r| r.get(0),
                    )
                    .map_err(|_| invalid("unreadable"))?;
                let len = u32::try_from(len).map_err(|_| invalid("unreadable"))?;
                if !(43..=262_186).contains(&len) {
                    return Err(invalid("unreadable"));
                }
                if deduped.insert(hex, len).is_some_and(|prior| prior != len) {
                    return Err(invalid("unreadable"));
                }
            }
        }
        let chunks: Vec<(String, u32)> = deduped.into_iter().collect();
        let expected_chunks = u32::try_from(chunks.len()).map_err(|_| invalid("too_large"))?;
        if expected_chunks > 1_048_576 {
            return Err(invalid("too_large"));
        }
        let total_sealed_bytes = chunks
            .iter()
            .fold(0_u64, |sum, (_, len)| sum + u64::from(*len));
        if total_sealed_bytes > 17_223_909_376 {
            return Err(invalid("too_large"));
        }
        Ok((chunks, expected_chunks, total_sealed_bytes))
    }

    fn hosted_upload_state(&self, item_id: &str) -> Result<UploadState> {
        if !valid_uuid(item_id) {
            return Err(invalid("not_found"));
        }
        let row: Option<(i64, String, i64)> = self
            .db()
            .conn
            .query_row(
                "SELECT format, place, size FROM shelf_items WHERE id = ?1",
                [item_id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?;
        let Some((format, place, size)) = row else {
            return Err(invalid("not_found"));
        };
        // Recently deleted is part of the item record, not a server tombstone:
        // its bytes still have to be hosted while the retention window can
        // restore it. Hard deletion removes the row entirely, and moving away
        // changes `place`, so neither reaches upload work through here.
        if place != "synced" {
            return Err(invalid("not_synced"));
        }
        if format != 2 {
            return Err(invalid("not_supported"));
        }
        let item_size = u64::try_from(size).map_err(|_| CoreError::Store("bad_item".into()))?;
        let upload_epoch: String = self
            .db()
            .conn
            .query_row(
                "SELECT server_revision FROM shelf_hosted_items WHERE id = ?1",
                [item_id],
                |r| r.get::<_, Option<i64>>(0),
            )
            .optional()?
            .ok_or_else(|| CoreError::Store("sync_state".into()))?
            .map_or_default(|revision| revision.to_string());
        let (chunks, expected_chunks, total_sealed_bytes) = self.hosted_upload_shape(item_id)?;

        let existing: Option<(String, Option<String>, i64, i64, i64)> = self
            .db()
            .conn
            .query_row(
                "SELECT operation_id, manifest_id, expected_chunks, total_sealed_bytes, committed \
                 FROM shelf_hosted_uploads WHERE item_id = ?1",
                [item_id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?)),
            )
            .optional()?;
        let state = if let Some((operation_id, manifest_id, expected, total, committed)) = existing
        {
            let expected =
                u32::try_from(expected).map_err(|_| CoreError::Store("bad_upload".into()))?;
            let total = u64::try_from(total).map_err(|_| CoreError::Store("bad_upload".into()))?;
            if !valid_uuid(&operation_id)
                || manifest_id.as_deref().is_some_and(|id| !valid_uuid(id))
                || expected != expected_chunks
                || total != total_sealed_bytes
            {
                return Err(CoreError::Store("bad_upload".into()));
            }
            UploadState {
                item_id: item_id.to_owned(),
                item_size,
                operation_id,
                manifest_id,
                expected_chunks,
                total_sealed_bytes,
                committed: committed != 0,
                chunks,
            }
        } else {
            let operation_id = upload_operation_id(
                &self.library_key()?,
                item_id,
                &upload_epoch,
                &chunks,
                expected_chunks,
                total_sealed_bytes,
                None,
            );
            self.db().conn.execute(
                "INSERT INTO shelf_hosted_uploads \
                 (item_id, operation_id, expected_chunks, total_sealed_bytes, committed) \
                 VALUES (?1, ?2, ?3, ?4, 0)",
                params![
                    item_id,
                    operation_id,
                    i64::from(expected_chunks),
                    i64::try_from(total_sealed_bytes).unwrap_or(i64::MAX),
                ],
            )?;
            UploadState {
                item_id: item_id.to_owned(),
                item_size,
                operation_id,
                manifest_id: None,
                expected_chunks,
                total_sealed_bytes,
                committed: false,
                chunks,
            }
        };
        Ok(state)
    }

    fn hosted_reset_upload(&self, item_id: &str) -> Result<()> {
        let upload_epoch: String = self
            .db()
            .conn
            .query_row(
                "SELECT server_revision FROM shelf_hosted_items WHERE id = ?1",
                [item_id],
                |r| r.get::<_, Option<i64>>(0),
            )
            .optional()?
            .ok_or_else(|| CoreError::Store("sync_state".into()))?
            .map_or_default(|revision| revision.to_string());
        let (chunks, expected_chunks, total_sealed_bytes) = self.hosted_upload_shape(item_id)?;
        let prior_operation_id: Option<String> = self
            .db()
            .conn
            .query_row(
                "SELECT operation_id FROM shelf_hosted_uploads WHERE item_id = ?1",
                [item_id],
                |r| r.get(0),
            )
            .optional()?;
        let operation_id = upload_operation_id(
            &self.library_key()?,
            item_id,
            &upload_epoch,
            &chunks,
            expected_chunks,
            total_sealed_bytes,
            prior_operation_id.as_deref(),
        );
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        tx.execute(
            "DELETE FROM shelf_hosted_upload_chunks WHERE item_id = ?1",
            [item_id],
        )?;
        tx.execute(
            "UPDATE shelf_hosted_uploads SET operation_id = ?2, manifest_id = NULL, committed = 0, \
             commit_started = 0 WHERE item_id = ?1",
            params![item_id, operation_id],
        )?;
        tx.commit()?;
        Ok(())
    }

    fn hosted_declare_chunks(
        &self,
        session: &mut Session,
        device_id: &str,
        state: &UploadState,
        manifest_id: &str,
    ) -> Result<()> {
        let declarations: Vec<LibraryHostedChunkDecl> = state
            .chunks
            .iter()
            .map(|(chunk_id, sealed_bytes)| LibraryHostedChunkDecl {
                chunk_id: chunk_id.clone(),
                sealed_bytes: *sealed_bytes,
            })
            .collect();
        for batch in declarations.chunks(512) {
            self.hosted_call(session, |token| {
                self.core
                    .remote
                    .library_add_manifest_chunks(token, device_id, manifest_id, batch)
            })?;
        }
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        for (chunk_id, sealed_bytes) in &state.chunks {
            tx.execute(
                "INSERT OR IGNORE INTO shelf_hosted_upload_chunks \
                 (item_id, chunk_id, sealed_bytes, completed) VALUES (?1, ?2, ?3, 0)",
                params![state.item_id, chunk_id, i64::from(*sealed_bytes)],
            )?;
        }
        tx.commit()?;
        Ok(())
    }

    /// Opens and declares one durable upload session. Exact retry reuses the
    /// operation id; only a server's terminal expired/aborted answer permits
    /// replacement under a new operation id.
    fn hosted_prepare_upload(
        &self,
        session: &mut Session,
        device_id: &str,
        item_id: &str,
    ) -> Result<UploadState> {
        for attempt in 0..2 {
            let mut state = self.hosted_upload_state(item_id)?;
            if state.committed {
                return Ok(state);
            }
            if state.manifest_id.is_none() {
                let opened = self.hosted_call(session, |token| {
                    self.core.remote.library_open_upload(
                        token,
                        device_id,
                        &state.operation_id,
                        &state.item_id,
                        state.expected_chunks,
                        state.total_sealed_bytes,
                    )
                })?;
                if opened.state == "aborted" {
                    // A swept expired upload is terminal evidence. Exact retry
                    // of its operation can never make it writable again, so
                    // only now may the session rotate to a fresh operation id.
                    if attempt == 0 {
                        self.hosted_reset_upload(&state.item_id)?;
                        continue;
                    }
                    return Err(CoreError::Server("upload_incomplete".into()));
                }
                if opened.state == "committed" {
                    self.db().conn.execute(
                        "UPDATE shelf_hosted_uploads SET manifest_id = ?2, committed = 1 \
                         WHERE item_id = ?1",
                        params![state.item_id, opened.manifest_id],
                    )?;
                    state.committed = true;
                    state.manifest_id = Some(opened.manifest_id);
                    return Ok(state);
                }
                self.db().conn.execute(
                    "UPDATE shelf_hosted_uploads SET manifest_id = ?2 WHERE item_id = ?1",
                    params![state.item_id, opened.manifest_id],
                )?;
                state.manifest_id = Some(opened.manifest_id);
            }
            let manifest_id = state
                .manifest_id
                .clone()
                .ok_or_else(|| CoreError::Store("sync_state".into()))?;
            // Declaration rows are written in one transaction only after the
            // server's deterministic batches succeed. Their full presence is
            // therefore durable declaration evidence; a lost commit response
            // must not be "prepared" again because the server correctly
            // refuses declarations on its already-committed manifest.
            let declared_rows: i64 = self.db().conn.query_row(
                "SELECT count(*) FROM shelf_hosted_upload_chunks WHERE item_id = ?1",
                [&state.item_id],
                |r| r.get(0),
            )?;
            if declared_rows == i64::from(state.expected_chunks) {
                return Ok(state);
            }
            match self.hosted_declare_chunks(session, device_id, &state, &manifest_id) {
                Ok(()) => return Ok(state),
                Err(error) if terminal_manifest(&error) && attempt == 0 => {
                    self.hosted_reset_upload(&state.item_id)?;
                }
                Err(error) => return Err(error),
            }
        }
        Err(CoreError::Server("upload_incomplete".into()))
    }

    fn hosted_incomplete_chunks(&self, item_id: &str) -> Result<Vec<String>> {
        let db = self.db();
        let mut stmt = db.conn.prepare(
            "SELECT chunk_id FROM shelf_hosted_upload_chunks \
             WHERE item_id = ?1 AND completed = 0 ORDER BY chunk_id",
        )?;
        let rows = stmt
            .query_map([item_id], |r| r.get::<_, String>(0))?
            .collect::<rusqlite::Result<Vec<_>>>()?;
        rows.into_iter()
            .map(|hex| {
                let bytes = unhex(&hex).ok_or_else(|| CoreError::Store("bad_upload".into()))?;
                let id = crate::shelf::ChunkId::try_from(&bytes[..])
                    .map_err(|_| CoreError::Store("bad_upload".into()))?;
                Ok(chunk_file(&id))
            })
            .collect()
    }

    fn hosted_upload_job(
        &self,
        session: &mut Session,
        device_id: &str,
        item_id: &str,
    ) -> Result<Option<LibraryHostedUpload>> {
        let state = self.hosted_prepare_upload(session, device_id, item_id)?;
        if state.committed {
            return Ok(None);
        }
        Ok(Some(LibraryHostedUpload {
            item_id: item_id.to_owned(),
            chunks: self.hosted_incomplete_chunks(item_id)?,
        }))
    }

    /// Prepares object manifests for `synced` items with local metadata work
    /// or unfinished upload evidence, then names the sealed chunk files still
    /// needing upload/completion evidence. A clean item pulled from the feed
    /// already has server-committed ciphertext and is not re-admitted merely
    /// because this device received it. The app carries the bytes; the core
    /// performs every authenticated server step.
    pub(crate) fn library_hosted_uploads(&self) -> Result<Vec<LibraryHostedUpload>> {
        self.shelf_product()?;
        let _hosted_sequence = lock(&self.shelf_state().hosted_sync);
        let _one_at_a_time = lock(&self.shelf_state().hosted_upload);
        let device_id = self.hosted_device_id()?;
        let mut session = self.core.fresh_session()?;
        let ids: Vec<String> = {
            let db = self.db();
            let mut stmt = db.conn.prepare(
                "SELECT i.id FROM shelf_items i \
                 JOIN shelf_hosted_items h ON h.id = i.id \
                 LEFT JOIN shelf_hosted_uploads u ON u.item_id = i.id \
                 WHERE i.place = 'synced' AND i.format = 2 \
                   AND (h.dirty = 1 OR u.committed = 0) \
                 ORDER BY i.added_at, i.id",
            )?;
            stmt.query_map([], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        let mut out = Vec::new();
        for id in ids {
            match self.hosted_upload_job(&mut session, &device_id, &id) {
                Ok(Some(job)) => out.push(job),
                Ok(None) => {}
                Err(error) => return Err(error),
            }
        }
        Ok(out)
    }

    fn hosted_put_once(
        &self,
        session: &mut Session,
        device_id: &str,
        state: &UploadState,
        chunk_id: &str,
        bytes: &[u8],
    ) -> Result<()> {
        let manifest_id = state
            .manifest_id
            .as_deref()
            .ok_or_else(|| CoreError::Store("sync_state".into()))?;
        let signed = self.hosted_call(session, |token| {
            self.core
                .remote
                .library_sign_upload(token, device_id, manifest_id, chunk_id)
        })?;
        if !signed.already_present {
            let url = signed
                .url
                .as_deref()
                .filter(|url| valid_presigned_object_url(url))
                .ok_or_else(|| CoreError::Server("bad_response".into()))?;
            self.core.remote.library_put_object(url, bytes)?;
        }
        let completed = self.hosted_call(session, |token| {
            self.core
                .remote
                .library_complete_chunk(token, device_id, manifest_id, chunk_id)
        })?;
        if !(43..=262_186).contains(&completed) {
            return Err(CoreError::Server("bad_response".into()));
        }
        Ok(())
    }

    /// Completes one declared chunk already ledgered on the hosted server,
    /// without requiring this device to hold its sealed bytes. The server is
    /// the object ledger's authority; a later download still authenticates
    /// the ciphertext under this library key before use.
    fn hosted_complete_present_once(
        &self,
        session: &mut Session,
        device_id: &str,
        state: &UploadState,
        chunk_id: &str,
    ) -> Result<bool> {
        let manifest_id = state
            .manifest_id
            .as_deref()
            .ok_or_else(|| CoreError::Store("sync_state".into()))?;
        match self.hosted_call(session, |token| {
            self.core
                .remote
                .library_complete_chunk(token, device_id, manifest_id, chunk_id)
        }) {
            Ok(completed) if (43..=262_186).contains(&completed) => Ok(true),
            Ok(_) => Err(CoreError::Server("bad_response".into())),
            Err(CoreError::Rejected(code)) if code == "upload_incomplete" => Ok(false),
            Err(error) => Err(error),
        }
    }

    /// Marks one declared chunk complete when the hosted server already has
    /// its object. Returns `false` when the server does not yet have it; the
    /// app can then supply local bytes through `library_hosted_put` when it
    /// holds them. This is how a receiving device finishes a manifest whose
    /// ciphertext another device already uploaded.
    pub(crate) fn library_hosted_complete_present(
        &self,
        item_id: &str,
        name: &str,
    ) -> Result<bool> {
        self.shelf_product()?;
        let _hosted_sequence = lock(&self.shelf_state().hosted_sync);
        let _one_at_a_time = lock(&self.shelf_state().hosted_upload);
        let device_id = self.hosted_device_id()?;
        let mut session = self.core.fresh_session()?;
        let chunk_bytes = name
            .strip_suffix(".chunk")
            .and_then(unhex)
            .ok_or_else(|| invalid("bad_name"))?;
        let chunk =
            crate::shelf::ChunkId::try_from(&chunk_bytes[..]).map_err(|_| invalid("bad_name"))?;
        let chunk_hex = crate::shelf::hex(&chunk);
        let initial = self.hosted_upload_state(item_id)?;
        let Some((_, declared)) = initial.chunks.iter().find(|(id, _)| id == &chunk_hex) else {
            return Err(invalid("not_found"));
        };
        let mut state = self.hosted_prepare_upload(&mut session, &device_id, item_id)?;
        if state.committed {
            return Ok(true);
        }
        for attempt in 0..2 {
            match self.hosted_complete_present_once(&mut session, &device_id, &state, &chunk_hex) {
                Ok(present) => {
                    if present {
                        self.db().conn.execute(
                            "INSERT INTO shelf_hosted_upload_chunks                              (item_id, chunk_id, sealed_bytes, completed) VALUES (?1, ?2, ?3, 1)                              ON CONFLICT (item_id, chunk_id) DO UPDATE SET completed = 1",
                            params![item_id, chunk_hex, i64::from(*declared)],
                        )?;
                    }
                    return Ok(present);
                }
                Err(error) if terminal_manifest(&error) && attempt == 0 => {
                    self.hosted_reset_upload(item_id)?;
                    state = self.hosted_prepare_upload(&mut session, &device_id, item_id)?;
                }
                Err(error) => return Err(error),
            }
        }
        Err(CoreError::Server("upload_incomplete".into()))
    }

    /// Uploads or completes one sealed chunk for `item_id`. The plaintext
    /// never leaves the device: the core first proves the sealed bytes open
    /// to the keyed chunk id their name claims.
    pub(crate) fn library_hosted_put(
        &self,
        item_id: &str,
        name: &str,
        bytes: &[u8],
        unmetered: bool,
    ) -> Result<()> {
        self.shelf_product()?;
        let _hosted_sequence = lock(&self.shelf_state().hosted_sync);
        let _one_at_a_time = lock(&self.shelf_state().hosted_upload);
        let device_id = self.hosted_device_id()?;
        let mut session = self.core.fresh_session()?;
        let chunk_bytes = name
            .strip_suffix(".chunk")
            .and_then(unhex)
            .ok_or_else(|| invalid("bad_name"))?;
        let chunk =
            crate::shelf::ChunkId::try_from(&chunk_bytes[..]).map_err(|_| invalid("bad_name"))?;
        let chunk_hex = crate::shelf::hex(&chunk);
        let initial = self.hosted_upload_state(item_id)?;
        if !unmetered
            && initial.item_size > crate::shelf::LARGE_UPLOAD_BYTES
            && !self.shelf_settings()?.large_uploads_on_metered
        {
            return Err(invalid("large_upload_waits"));
        }
        let Some((_, declared)) = initial.chunks.iter().find(|(id, _)| id == &chunk_hex) else {
            return Err(invalid("not_found"));
        };
        if bytes.len() != usize::try_from(*declared).unwrap_or(0) {
            return Err(invalid("unreadable"));
        }
        crate::shelf_pack::open_chunk(&self.pack_keys()?, &chunk, bytes)
            .map_err(|_| invalid("unreadable"))?;

        let mut state = self.hosted_prepare_upload(&mut session, &device_id, item_id)?;
        for attempt in 0..2 {
            match self.hosted_put_once(&mut session, &device_id, &state, &chunk_hex, bytes) {
                Ok(()) => {
                    self.db().conn.execute(
                        "INSERT INTO shelf_hosted_upload_chunks \
                         (item_id, chunk_id, sealed_bytes, completed) VALUES (?1, ?2, ?3, 1) \
                         ON CONFLICT (item_id, chunk_id) DO UPDATE SET completed = 1",
                        params![item_id, chunk_hex, i64::from(*declared)],
                    )?;
                    return Ok(());
                }
                Err(error) if terminal_manifest(&error) && attempt == 0 => {
                    self.hosted_reset_upload(item_id)?;
                    state = self.hosted_prepare_upload(&mut session, &device_id, item_id)?;
                }
                Err(error) => return Err(error),
            }
        }
        Err(CoreError::Server("upload_incomplete".into()))
    }

    /// Commits each fully completed hosted upload manifest. Server commit is
    /// idempotent, so a lost response can simply run this again.
    pub(crate) fn library_hosted_commit_uploads(&self) -> Result<u32> {
        self.shelf_product()?;
        let _hosted_sequence = lock(&self.shelf_state().hosted_sync);
        let _one_at_a_time = lock(&self.shelf_state().hosted_upload);
        let device_id = self.hosted_device_id()?;
        let mut session = self.core.fresh_session()?;
        let ids: Vec<String> = {
            let db = self.db();
            let mut stmt = db.conn.prepare(
                "SELECT u.item_id FROM shelf_hosted_uploads u                  JOIN shelf_items i ON i.id = u.item_id                  WHERE u.committed = 0 AND i.place = 'synced' AND i.format = 2                    ORDER BY u.item_id",
            )?;
            stmt.query_map([], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        let mut committed_count = 0;
        for item_id in ids {
            let state = self.hosted_prepare_upload(&mut session, &device_id, &item_id)?;
            if state.committed || !self.hosted_incomplete_chunks(&item_id)?.is_empty() {
                continue;
            }
            let manifest_id = state
                .manifest_id
                .clone()
                .ok_or_else(|| CoreError::Store("sync_state".into()))?;
            // Commit intent is durable before the first network call. If the
            // response is lost, a later removal can no longer truthfully say
            // the server has no committed ciphertext for this item.
            self.db().conn.execute(
                "UPDATE shelf_hosted_uploads SET commit_started = 1                 WHERE item_id = ?1 AND committed = 0",
                [&item_id],
            )?;
            match self.hosted_call(&mut session, |token| {
                self.core
                    .remote
                    .library_commit_upload(token, &device_id, &manifest_id)
            }) {
                Ok(()) => {
                    self.db().conn.execute(
                        "UPDATE shelf_hosted_uploads SET committed = 1 WHERE item_id = ?1",
                        [&item_id],
                    )?;
                    committed_count += 1;
                }
                Err(error) if terminal_manifest(&error) => {
                    self.hosted_reset_upload(&item_id)?;
                }
                Err(error) => return Err(error),
            }
        }
        Ok(committed_count)
    }

    fn hosted_download_part(&self, item_id: &str, name: &str) -> Result<crate::shelf::ChunkId> {
        let chunk_bytes = name
            .strip_suffix(".chunk")
            .and_then(unhex)
            .ok_or_else(|| invalid("bad_name"))?;
        let chunk =
            crate::shelf::ChunkId::try_from(&chunk_bytes[..]).map_err(|_| invalid("bad_name"))?;
        let (format, place): (i64, String) = self
            .db()
            .conn
            .query_row(
                "SELECT format, place FROM shelf_items WHERE id = ?1",
                [item_id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .map_err(|_| invalid("not_found"))?;
        if format != 2 {
            return Err(invalid("not_supported"));
        }
        if place != "synced" {
            return Err(invalid("not_synced"));
        }
        if !self
            .manifest(item_id)?
            .chunks
            .iter()
            .any(|(id, _)| id == &chunk)
        {
            return Err(invalid("not_found"));
        }
        let held: bool = self.db().conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM shelf_chunks WHERE id = ?1)",
            [&chunk[..]],
            |r| r.get(0),
        )?;
        if !held {
            return Err(invalid("unreadable"));
        }
        Ok(chunk)
    }

    /// Downloads one hosted ciphertext chunk for a `synced` item and proves
    /// it opens to the keyed chunk id its file name claims. The bytes are
    /// returned for the app to write under that same name; no plaintext or
    /// object credential reaches the app.
    pub(crate) fn library_hosted_download(&self, item_id: &str, name: &str) -> Result<Vec<u8>> {
        self.shelf_product()?;
        let _hosted_sequence = lock(&self.shelf_state().hosted_sync);
        let _one_at_a_time = lock(&self.shelf_state().hosted_upload);
        let chunk = self.hosted_download_part(item_id, name)?;
        let chunk_hex = crate::shelf::hex(&chunk);
        let device_id = self.hosted_device_id()?;
        let mut session = self.core.fresh_session()?;
        let signed = self.hosted_call(&mut session, |token| {
            self.core
                .remote
                .library_sign_download(token, &device_id, &chunk_hex)
        })?;
        if !(43..=262_186).contains(&signed.sealed_bytes)
            || !valid_presigned_object_url(&signed.url)
        {
            return Err(CoreError::Server("bad_response".into()));
        }
        let bytes = self.core.remote.library_get_object(&signed.url)?;
        if bytes.len() != usize::try_from(signed.sealed_bytes).unwrap_or(0) {
            return Err(CoreError::Server("bad_response".into()));
        }
        crate::shelf_pack::open_chunk(&self.pack_keys()?, &chunk, &bytes)
            .map_err(|_| CoreError::Server("bad_response".into()))?;
        Ok(bytes)
    }

    /// Records ciphertext bytes the app has written after
    /// [`LibraryCoreRef::library_hosted_download`]. The bytes are proved
    /// again before the chunk's local generation length changes, so a failed
    /// or substituted write cannot silently reshape upload declarations.
    pub(crate) fn library_hosted_downloaded(
        &self,
        item_id: &str,
        name: &str,
        bytes: &[u8],
    ) -> Result<()> {
        self.shelf_product()?;
        let _hosted_sequence = lock(&self.shelf_state().hosted_sync);
        let _one_at_a_time = lock(&self.shelf_state().hosted_upload);
        let chunk = self.hosted_download_part(item_id, name)?;
        if !(43..=262_186).contains(&bytes.len()) {
            return Err(invalid("unreadable"));
        }
        crate::shelf_pack::open_chunk(&self.pack_keys()?, &chunk, bytes)
            .map_err(|_| invalid("unreadable"))?;
        self.db().conn.execute(
            "UPDATE shelf_chunks SET sealed_len = ?2 WHERE id = ?1",
            params![&chunk[..], i64::try_from(bytes.len()).unwrap_or(i64::MAX)],
        )?;
        Ok(())
    }
}

impl LibraryCoreRef<'_> {
    pub(crate) fn hosted_call<T>(
        &self,
        session: &mut Session,
        call: impl Fn(&str) -> Result<T>,
    ) -> Result<T> {
        let result = match call(&session.access_token) {
            Err(CoreError::SignedOut) => {
                *session = self.core.renew(session)?;
                call(&session.access_token)
            }
            other => other,
        };
        // This rejection is authoritative evidence that the presented
        // registration cannot act. Inventory distinguishes a revoked row
        // (whose id can never be registered again) from an absent first
        // registration; reconciliation belongs here because object transfer
        // can hit the boundary before metadata sync. It applies just as much
        // when the rejection follows a session renewal. A failed inventory
        // read leaves the original rejection and its durable work retryable.
        if matches!(&result, Err(CoreError::Rejected(code)) if code == "device_not_registered") {
            let _ = self.library_devices();
        }
        result
    }

    pub(crate) fn hosted_device_id(&self) -> Result<String> {
        let id = self
            .db()
            .meta_get(HOSTED_DEVICE_ID)?
            .filter(|id| Uuid::parse_str(id).is_ok() && id.contains('-'))
            .ok_or_else(|| invalid("device_not_registered"))?;
        Ok(id)
    }

    /// Synchronizes collection and item metadata. Object bytes are a separate
    /// dependency: an item upsert cannot prepare until the manifest it names
    /// is committed, so the app runs object transfer before this pass.
    pub(crate) fn library_sync_metadata(&self) -> Result<LibraryMetadataSync> {
        self.shelf_product()?;
        let _one_at_a_time = crate::shelf::lock(&self.shelf_state().hosted_sync);
        let device_id = self.hosted_device_id()?;
        let mut session = self.core.fresh_session()?;
        let mut sync = LibraryMetadataSync::default();
        // An item whose ciphertext bytes are not yet committed is pending
        // work, not a reason to strand unrelated items behind it. Skip it only
        // for this serialized pass; a later object pass or pass retry takes it
        // in the same deterministic order.
        let mut waiting_items = HashSet::new();
        for _ in 0..200 {
            self.hosted_pull_collections(&mut session, &device_id, &mut sync)?;
            let step = match self.hosted_push_collection(&mut session, &device_id)? {
                // Collection records land first because item records carry
                // their memberships. Only a clean collection queue reaches items.
                PushStep::Clean => {
                    self.hosted_push_item(&mut session, &device_id, &waiting_items)?
                }
                step => step,
            };
            match step {
                PushStep::Clean => break,
                PushStep::WaitingObjects(id) => {
                    waiting_items.insert(id);
                }
                PushStep::Pushed => sync.pushed += 1,
                PushStep::ResolvedLocally => {}
                PushStep::Conflict => sync.conflicts += 1,
            }
        }
        if self.hosted_dirty_collection()?.is_some()
            || self.hosted_dirty_item(&waiting_items)?.is_some()
        {
            return Err(CoreError::Server("sync_incomplete".into()));
        }
        self.hosted_cleanup_objects(&mut session, &device_id)?;
        if waiting_items.is_empty() {
            Ok(sync)
        } else {
            Err(CoreError::Server("upload_incomplete".into()))
        }
    }

    /// Drains one bounded batch of hosted object cleanup for each admitted
    /// item with unfinished server-visible cleanup evidence. Tombstones are
    /// first because they remove hosted access; live rows can carry exact
    /// replacement-upload cleanup without making their current chunks deletion
    /// candidates. The server owns exact object evidence; `object_cleanup_done`
    /// is only its confirmed per-item answer. Rows left pending are retried by
    /// a later serialized pass rather than being falsely reported complete.
    fn hosted_cleanup_objects(&self, session: &mut Session, device_id: &str) -> Result<()> {
        let ids: Vec<(String, i64, String, i64)> = {
            let db = self.db();
            let mut statement = db.conn.prepare(
                "SELECT id, deleted, local_stamp, server_revision FROM shelf_hosted_items                  WHERE dirty = 0 AND server_revision IS NOT NULL                   AND object_cleanup_done = 0                  ORDER BY deleted DESC, local_stamp, id LIMIT 200",
            )?;
            let rows = statement.query_map([], |row| {
                Ok((row.get(0)?, row.get(1)?, row.get(2)?, row.get(3)?))
            })?;
            rows.collect::<rusqlite::Result<Vec<_>>>()?
        };
        let live_ids: Vec<String> = ids
            .iter()
            .filter(|(_, deleted, _, _)| *deleted == 0)
            .map(|(id, _, _, _)| id.clone())
            .collect();
        let mut statuses = BTreeMap::<String, u64>::new();
        if !live_ids.is_empty() {
            let rows = self.hosted_call(session, |token| {
                self.core
                    .remote
                    .library_item_cleanup_status(token, device_id, &live_ids)
            })?;
            if rows.len() != live_ids.len() {
                return Err(CoreError::Server("bad_response".into()));
            }
            for row in rows {
                if !live_ids.iter().any(|id| id == &row.item_id)
                    || statuses.insert(row.item_id, row.item_remaining).is_some()
                {
                    return Err(CoreError::Server("bad_response".into()));
                }
            }
            if statuses.len() != live_ids.len() {
                return Err(CoreError::Server("bad_response".into()));
            }
        }
        for (item_id, deleted, local_stamp, server_revision) in ids {
            let mut item_remaining = statuses.get(&item_id).copied().unwrap_or(0);
            if deleted != 0 || item_remaining != 0 {
                let cleanup = self.hosted_call(session, |token| {
                    self.core
                        .remote
                        .library_delete_item_chunks(token, device_id, &item_id)
                })?;
                item_remaining = cleanup.item_remaining;
            }
            if item_remaining == 0 {
                self.hosted_mark_cleanup_complete(
                    &item_id,
                    deleted,
                    &local_stamp,
                    server_revision,
                )?;
            }
        }
        Ok(())
    }

    fn hosted_mark_cleanup_complete(
        &self,
        item_id: &str,
        deleted: i64,
        local_stamp: &str,
        server_revision: i64,
    ) -> Result<()> {
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        // Completion is valid only for the exact clean row the server answered
        // about. If a caller changed that row while the network answer was in
        // flight, the later admission/pull must ask again. The guard also
        // prevents a tombstone answer from consuming upload rows belonging to a
        // replacement upload started during the call.
        let marked = tx.execute(
            "UPDATE shelf_hosted_items SET object_cleanup_done = 1              WHERE id = ?1 AND dirty = 0 AND deleted = ?2              AND local_stamp = ?3 AND server_revision = ?4              AND object_cleanup_done = 0",
            params![item_id, deleted, local_stamp, server_revision],
        )?;
        if marked == 1 && deleted != 0 {
            // For a tombstone, completion means the consumed manifest no longer
            // proves that hosted bytes exist. Evidence rows are not needed for
            // an uncertain network effect at this point: the tombstone was
            // admitted and the server has confirmed cleanup. Removing them
            // forces any later return to synced storage through a fresh upload
            // session instead of reusing a dead manifest. A live item's current
            // upload evidence remains valid object-possession evidence.
            tx.execute(
                "DELETE FROM shelf_hosted_upload_chunks WHERE item_id = ?1",
                [item_id],
            )?;
            tx.execute(
                "DELETE FROM shelf_hosted_uploads WHERE item_id = ?1",
                [item_id],
            )?;
        }
        tx.commit()?;
        Ok(())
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

    fn hosted_dirty_item(&self, skipped: &HashSet<String>) -> Result<Option<ItemState>> {
        let db = self.db();
        let mut sql = format!("{ITEM_STATE_SELECT} WHERE dirty = 1");
        for _ in skipped {
            sql.push_str(" AND id <> ?");
        }
        sql.push_str(" ORDER BY local_stamp, id LIMIT 1");
        db.conn
            .query_row(&sql, rusqlite::params_from_iter(skipped.iter()), item_state)
            .optional()
            .map_err(Into::into)
    }

    fn hosted_item_state(&self, id: &str) -> Result<Option<ItemState>> {
        let db = self.db();
        db.conn
            .query_row(
                &format!("{ITEM_STATE_SELECT} WHERE id = ?1"),
                [id],
                item_state,
            )
            .optional()
            .map_err(Into::into)
    }

    /// Durably prepares one item write before its first network use. An
    /// upsert may be prepared only after the object manifest it names is
    /// committed; `Ok(None)` means object transfer must finish first.
    fn hosted_prepare_item_op(&self, mut state: ItemState) -> Result<Option<ItemState>> {
        if state.op_id.is_some() {
            return Ok(Some(state));
        }
        let mut manifest_id = None;
        let plain = if state.deleted == 0 {
            let committed: Option<String> = self
                .db()
                .conn
                .query_row(
                    "SELECT manifest_id FROM shelf_hosted_uploads                      WHERE item_id = ?1 AND committed = 1",
                    [&state.id],
                    |r| r.get(0),
                )
                .optional()?;
            let Some(committed) = committed else {
                return Ok(None);
            };
            if !valid_uuid(&committed) {
                return Err(CoreError::Store("bad_upload".into()));
            }
            let record = self.item_record(&state.id)?;
            manifest_id = Some(committed);
            record_json(&record)?
        } else {
            let mode = match state.deleted {
                1 => "remove",
                2 => "erase",
                _ => return Err(CoreError::Store("sync_state".into())),
            };
            record_json(&ItemTombRecord {
                v: 1,
                id: state.id.clone(),
                mode: mode.into(),
                updated_at: state.local_stamp.clone(),
            })?
        };
        let write_kind = if state.deleted == 0 {
            "upsert"
        } else {
            "delete"
        };
        let key = self.library_key()?;
        let operation_id = write_operation_id(
            &key,
            "item",
            &state.id,
            write_kind,
            state.server_revision,
            manifest_id.as_deref(),
            &plain,
        );
        let sealed =
            crate::shelf_seal::seal_deterministic(&key, "shelf@own item", &plain, &operation_id)
                .ok_or_else(|| CoreError::Store("seal".into()))?;
        self.db().conn.execute(
            "UPDATE shelf_hosted_items SET                op_id = ?2, op_write_kind = ?3, op_base_revision = ?4,                op_ciphertext = ?5, op_updated_at = ?6, op_manifest_id = ?7              WHERE id = ?1 AND op_id IS NULL",
            params![
                state.id,
                operation_id,
                write_kind,
                state
                    .server_revision
                    .map(|v| i64::try_from(v).unwrap_or(i64::MAX)),
                base64(&sealed),
                state.local_stamp,
                manifest_id,
            ],
        )?;
        state = self
            .hosted_item_state(&state.id)?
            .ok_or_else(|| CoreError::Store("sync_state".into()))?;
        Ok(Some(state))
    }

    /// Prepares or reuses one dirty item's durable write envelope, then sends
    /// it once. `Offline` leaves every byte unchanged for exact retry.
    fn hosted_push_item(
        &self,
        session: &mut Session,
        device_id: &str,
        skipped: &HashSet<String>,
    ) -> Result<PushStep> {
        let Some(mut state) = self.hosted_dirty_item(skipped)? else {
            return Ok(PushStep::Clean);
        };
        let committed_objects: bool = self.db().conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM shelf_hosted_uploads              WHERE item_id = ?1 AND (committed = 1 OR commit_started = 1))",
            [&state.id],
            |r| r.get(0),
        )?;
        if state.deleted != 0
            && state.server_revision.is_none()
            && state.op_id.is_none()
            && !committed_objects
        {
            // An item removed before its first hosted admission never existed
            // in the member's hosted library; no tombstone needs to leak timing.
            // Once its upload manifest is committed, though, the server already
            // has ciphertext bytes. The tombstone is the durable evidence that
            // lifecycle cleanup needs; skipping it would orphan those objects.
            self.db()
                .conn
                .execute("DELETE FROM shelf_hosted_items WHERE id = ?1", [&state.id])?;
            return Ok(PushStep::ResolvedLocally);
        }
        let waiting_id = state.id.clone();
        let Some(prepared) = self.hosted_prepare_item_op(state)? else {
            return Ok(PushStep::WaitingObjects(waiting_id));
        };
        state = prepared;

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
            target_kind: "item".into(),
            target_id: state.id.clone(),
            write_kind: write_kind.clone(),
            base_revision: state.op_base_revision,
            ciphertext_base64: ciphertext,
            manifest_id: state.op_manifest_id.clone(),
        };
        let outcome = match self.hosted_call(session, |token| {
            self.core
                .remote
                .library_sync_write(token, device_id, &write)
        }) {
            Ok(outcome) => outcome,
            Err(error) => {
                let stale_upload = write_kind == "upsert"
                    && matches!(
                        &error,
                        CoreError::Rejected(code)
                            if matches!(
                                code.as_str(),
                                "upload_incomplete" | "manifest_not_found" | "chunk_deleting"
                            )
                    );
                if !stale_upload {
                    return Err(error);
                }
                // These refusals happen before admission: the server is telling
                // us the manifest the prepared record names no longer proves
                // hosted object possession (for example after lifecycle object
                // cleanup). The refusal is terminal for that manifest, not for
                // the item. Rotate object upload evidence and clear only this
                // unadmitted metadata envelope; the next serialized pass puts
                // the bytes back before preparing a fresh write.
                self.hosted_reset_upload(&state.id)?;
                self.db().conn.execute(
                    "UPDATE shelf_hosted_items SET                      op_id = NULL, op_write_kind = NULL, op_base_revision = NULL,                      op_ciphertext = NULL, op_updated_at = NULL, op_manifest_id = NULL                      WHERE id = ?1",
                    [&state.id],
                )?;
                return Err(error);
            }
        };
        match outcome.outcome.as_str() {
            "applied" => {
                let revision = outcome
                    .server_revision
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?;
                self.hosted_mark_item_applied(&state, &write_kind, revision, &op_updated_at)?;
                Ok(PushStep::Pushed)
            }
            "conflict" => {
                self.db().conn.execute(
                    "UPDATE shelf_hosted_items SET                        op_id = NULL, op_write_kind = NULL, op_base_revision = NULL,                        op_ciphertext = NULL, op_updated_at = NULL, op_manifest_id = NULL                      WHERE id = ?1",
                    [&state.id],
                )?;
                Ok(PushStep::Conflict)
            }
            _ => Err(CoreError::Server("bad_response".into())),
        }
    }

    fn hosted_mark_item_applied(
        &self,
        state: &ItemState,
        write_kind: &str,
        revision: u64,
        op_updated_at: &str,
    ) -> Result<()> {
        // A first admission cannot have replaced any server-side chunk
        // references. Updates and tombstones can have object cleanup evidence,
        // so those rows start pending and the serialized cleanup pass asks the
        // server for its exact per-item answer.
        let cleanup_done = i64::from(write_kind == "upsert" && state.op_base_revision.is_none());
        self.db().conn.execute(
            "UPDATE shelf_hosted_items SET                mirror_stamp = ?2, server_revision = ?3,                dirty = CASE WHEN local_stamp = ?4 THEN 0 ELSE 1 END,                op_id = NULL, op_write_kind = NULL, op_base_revision = NULL,                op_ciphertext = NULL, op_updated_at = NULL, op_manifest_id = NULL,                object_cleanup_done = ?5              WHERE id = ?1",
            params![
                state.id,
                op_updated_at,
                i64::try_from(revision).unwrap_or(i64::MAX),
                op_updated_at,
                cleanup_done,
            ],
        )?;
        Ok(())
    }

    fn hosted_item_row_plain(
        &self,
        row: &LibraryHostedFeedRow,
        plain: &[u8],
    ) -> Result<ItemRowPlain> {
        if row.tombstoned {
            let record: ItemTombRecord =
                serde_json::from_slice(plain).map_err(|_| invalid("unreadable"))?;
            if record.v != 1 || record.id != row.target_id || record.updated_at.is_empty() {
                return Err(invalid("unreadable"));
            }
            let mode = match record.mode.as_str() {
                "remove" => 1,
                "erase" => 2,
                _ => return Err(invalid("unreadable")),
            };
            return Ok(ItemRowPlain {
                stamp: record.updated_at,
                delete_mode: mode,
                upsert: None,
                erase: mode == 2,
            });
        }
        let record: ItemRecord =
            serde_json::from_slice(plain).map_err(|_| invalid("unreadable"))?;
        if record.id != row.target_id || record.updated_at.is_empty() {
            return Err(invalid("unreadable"));
        }
        let chunks = self.item_record_chunks(&record)?;
        Ok(ItemRowPlain {
            stamp: record.updated_at.clone(),
            delete_mode: 0,
            upsert: Some((record, chunks)),
            erase: false,
        })
    }

    fn hosted_open_item_row(&self, row: &LibraryHostedFeedRow) -> Result<ItemRowPlain> {
        if row.record_version != 2 {
            return Err(invalid("unreadable"));
        }
        Uuid::parse_str(&row.target_id).map_err(|_| invalid("unreadable"))?;
        let sealed = unbase64(&row.ciphertext_base64).ok_or_else(|| invalid("unreadable"))?;
        let plain = crate::shelf_seal::open(&self.library_key()?, "shelf@own item", &sealed)
            .ok_or_else(|| invalid("unreadable"))?;
        let plain = record_opened(&plain)?;
        self.hosted_item_row_plain(row, &plain)
    }

    /// Applies one server-ordered item row and advances the shared cursor in
    /// the same transaction. Dirty local state is not overwritten; the server
    /// row becomes the base for its later non-blind retry. When that row is
    /// exactly the dirty local record, it is the device’s own applied write
    /// returning through the feed and reconciles the dirty state instead.
    fn hosted_apply_item_row(&self, row: &LibraryHostedFeedRow) -> Result<bool> {
        let parsed = self.hosted_open_item_row(row)?;
        let stamp = parsed.stamp;
        let delete_mode = parsed.delete_mode;
        let upsert = parsed.upsert;
        let erase = parsed.erase;

        let current_record = if row.tombstoned {
            None
        } else {
            self.item_record(&row.target_id).ok()
        };
        let db = self.db();
        let prior = item_prior(&db.conn, &row.target_id)?;
        let dirty = prior.as_ref().is_some_and(|(dirty, _, _, _)| *dirty);
        let local_delete = prior
            .as_ref()
            .is_some_and(|(_, deleted, _, _)| *deleted != 0);
        let matches_local = prior.as_ref().is_some_and(|prior| {
            item_row_matches_local(
                prior,
                row.tombstoned,
                delete_mode,
                &stamp,
                upsert.as_ref(),
                current_record.as_ref(),
            )
        });
        let tx = db.conn.unchecked_transaction()?;
        let already = prior
            .as_ref()
            .and_then(|(_, _, _, revision)| *revision)
            .and_then(|revision| u64::try_from(revision).ok())
            == Some(row.server_revision);
        if !already {
            if dirty && row.tombstoned && !local_delete {
                // A hosted remove/erase must never silently resurrect or overwrite
                // a dirty local item. Until the product has an explicit resolution
                // flow, stop before the shared cursor can skip the tombstone.
                return Err(invalid("sync_conflict"));
            }
            if dirty && !matches_local {
                tx.execute(
                    "UPDATE shelf_hosted_items SET mirror_stamp = ?2, server_revision = ?3                      WHERE id = ?1",
                    params![
                        row.target_id,
                        stamp,
                        i64::try_from(row.server_revision).unwrap_or(i64::MAX),
                    ],
                )?;
            } else {
                if let Some((record, chunks)) = upsert {
                    for coll in &record.colls {
                        let exists: bool = tx.query_row(
                            "SELECT EXISTS (SELECT 1 FROM shelf_collections WHERE id = ?1)",
                            [coll],
                            |r| r.get(0),
                        )?;
                        if !exists {
                            return Err(invalid("missing_collection"));
                        }
                    }
                    write_item_record(&tx, &record, "synced", &chunks)?;
                } else if delete_mode == 1 {
                    tx.execute(
                        "UPDATE shelf_items SET place = 'device'                          WHERE id = ?1 AND place = 'synced'",
                        [&row.target_id],
                    )?;
                } else {
                    tx.execute(
                        "DELETE FROM shelf_text WHERE item_id = ?1",
                        [&row.target_id],
                    )?;
                    tx.execute(
                        "DELETE FROM shelf_members WHERE item_id = ?1",
                        [&row.target_id],
                    )?;
                    tx.execute("DELETE FROM shelf_items WHERE id = ?1", [&row.target_id])?;
                }
                tx.execute(
                    "INSERT INTO shelf_hosted_items                      (id, dirty, deleted, local_stamp, mirror_stamp, server_revision, object_cleanup_done)                      VALUES (?1, 0, ?2, ?3, ?3, ?4, 0)                      ON CONFLICT (id) DO UPDATE SET                        dirty = 0, deleted = excluded.deleted, local_stamp = excluded.local_stamp,                        mirror_stamp = excluded.mirror_stamp, server_revision = excluded.server_revision,                        op_id = NULL, op_write_kind = NULL, op_base_revision = NULL,                        op_ciphertext = NULL, op_updated_at = NULL, op_manifest_id = NULL,                        object_cleanup_done = 0",
                    params![
                        row.target_id,
                        delete_mode,
                        stamp,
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
        if erase {
            lock(&self.shelf_state().manifests).remove(&row.target_id);
        }
        Ok(!already)
    }

    fn hosted_pull_collections(
        &self,
        session: &mut Session,
        device_id: &str,
        sync: &mut LibraryMetadataSync,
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
    /// non-blind retry of the local change. A row exactly equal to that local
    /// change is the device’s own applied write returning through the feed and
    /// reconciles the dirty state instead.
    fn hosted_apply_feed_row(&self, row: &LibraryHostedFeedRow) -> Result<bool> {
        if row.target_kind == "item" {
            return self.hosted_apply_item_row(row);
        }
        if row.target_kind != "collection" {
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
        let prior = collection_prior(&db.conn, &row.target_id)?;
        let tx = db.conn.unchecked_transaction()?;
        let already = prior
            .as_ref()
            .and_then(|(_, _, _, _, _, revision)| *revision)
            .and_then(|revision| u64::try_from(revision).ok())
            == Some(row.server_revision);
        if !already {
            let dirty = prior.as_ref().is_some_and(|(dirty, _, _, _, _, _)| *dirty);
            let matches_local = prior
                .as_ref()
                .is_some_and(|prior| collection_row_matches_local(prior, row.tombstoned, &record));
            if dirty && !matches_local {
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
                       server_revision = excluded.server_revision, \
                       op_id = NULL, op_write_kind = NULL, op_base_revision = NULL, \
                       op_ciphertext = NULL, op_updated_at = NULL",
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
    /// The deterministic id, deterministic ciphertext, base revision and record
    /// stamp are one atomic row update; a later retry never intentionally
    /// regenerates them, and accidental regeneration after a browser retention
    /// gap reproduces the same exact write.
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
        let write_kind = if state.deleted { "delete" } else { "upsert" };
        let key = self.library_key()?;
        let operation_id = write_operation_id(
            &key,
            "collection",
            &state.id,
            write_kind,
            state.server_revision,
            None,
            &plain,
        );
        let sealed =
            crate::shelf_seal::seal_deterministic(&key, "shelf@own coll", &plain, &operation_id)
                .ok_or_else(|| CoreError::Store("seal".into()))?;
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
    WaitingObjects(String),
    Pushed,
    ResolvedLocally,
    Conflict,
}

#[cfg(test)]
mod tests {
    use super::valid_presigned_object_url;

    #[test]
    fn presigned_object_urls_are_confined_to_https_or_private_http() {
        assert!(valid_presigned_object_url(
            "https://s3.ca-east-1.backblazeb2.com/bucket/key?X-Amz-Signature=abc%2Fdef"
        ));
        assert!(valid_presigned_object_url(
            "http://127.0.0.1:9000/bucket/key?signature=test"
        ));
        assert!(!valid_presigned_object_url(
            "http://objects.test/bucket/key"
        ));
        assert!(!valid_presigned_object_url("javascript:alert(1)"));
        assert!(!valid_presigned_object_url(
            "https://user@objects.test/bucket/key"
        ));
        assert!(!valid_presigned_object_url(
            "https://objects.test/bucket/key#fragment"
        ));
        assert!(!valid_presigned_object_url("https://::1/bucket/key"));
        assert!(!valid_presigned_object_url(
            "https://objects.test:99999/bucket/key"
        ));
    }
}
