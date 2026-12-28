//! Library's object-only point-in-time backup (`DLB1`; see
//! `docs/specs/library-backup-format.md`).
//!
//! The core owns the layout, ciphertext validation and exact publication
//! sequence. The app only reads local sealed files or fetches the sealed bytes
//! the core names. The manifest is written last; until then a backup prefix is
//! private garbage, never a backup.

use std::collections::BTreeSet;

use rusqlite::params;
use serde::{Deserialize, Serialize};
use time::format_description::well_known::Rfc3339;
use uuid::Uuid;

use crate::api::now_rfc3339;
use crate::error::{CoreError, Result};
use crate::shelf::{LibraryCoreRef, invalid, lock};

/// The largest object part `DLB1` writes.
pub(crate) const PART_MAX: usize = 8 * 1024 * 1024;
const MAGIC: &[u8; 4] = b"DLB1";
const MANIFEST_AD: &str = "dutiva library backup manifest v1";
const SCRUBBED: [&str; 5] = [
    "hosted_account_operations",
    "hosted_device_registration",
    "hosted_session",
    "member_endpoint_credentials",
    "object_store_credentials",
];

/// A backup object part as the sealed manifest records it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BackupPart {
    /// The object path below the backup prefix.
    pub object: String,
    /// Its exact ciphertext length in bytes.
    pub len: u64,
    /// The lowercase hexadecimal BLAKE3 digest of those ciphertext bytes.
    pub blake3: String,
}

/// A payload assembled from backup object parts.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BackupPayload {
    /// The assembled payload length in bytes.
    pub len: u64,
    /// Its object parts in assembly order.
    pub parts: Vec<BackupPart>,
}

/// One external ciphertext file in a backup.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BackupFile {
    /// The opaque local ciphertext file name (`<chunk>.chunk` or `<item>.shelf`).
    pub name: String,
    /// The assembled ciphertext file length in bytes.
    pub len: u64,
    /// Its object parts in assembly order.
    pub parts: Vec<BackupPart>,
}

/// The plaintext shape sealed inside the manifest object.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BackupManifest {
    /// The `DLB1` manifest version.
    pub v: u8,
    /// When the manifest was sealed, as RFC 3339 UTC.
    pub created_at: String,
    /// The library store-shape marker carried by version 1.
    pub store_key: String,
    /// The operational secret classes removed before publication.
    pub scrubbed: Vec<String>,
    /// The scrubbed encrypted vault snapshot payload.
    pub vault: BackupPayload,
    /// Every external sealed item file needed with that snapshot.
    pub files: Vec<BackupFile>,
}

/// A complete backup, as a picker can show it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BackupInfo {
    /// The backup id shown in its object prefix.
    pub id: String,
    /// When its manifest was sealed, as RFC 3339 UTC.
    pub created_at: String,
    /// How many external sealed files it carries.
    pub files: u32,
    /// The combined vault and external ciphertext bytes.
    pub bytes: u64,
}

/// An active backup publication job.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BackupJob {
    /// The active backup id.
    pub id: String,
    /// When publication began, as RFC 3339 UTC.
    pub created_at: String,
    /// The external sealed file names the app must publish.
    pub files: Vec<String>,
    /// The captured vault snapshot length in bytes.
    pub vault_len: u64,
    /// How many vault parts the core itself publishes.
    pub vault_parts: u32,
    /// How many parts already have durable completion rows.
    pub uploaded_parts: u32,
    /// The largest part size the app may use.
    pub part_size: u32,
}

/// What the job needs to authenticate one external file, captured in the
/// same store transaction view as the vault snapshot. `shelf@1` keeps its
/// header and wrapped file key here so a later edit or deletion cannot
/// change what the point-in-time backup means.
#[derive(Debug, Clone, Serialize, Deserialize)]
struct BackupJobFile {
    name: String,
    format: u8,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    header: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    wrapped: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
struct BackupSite {
    url: String,
    bucket: String,
    prefix: String,
    region: String,
}

#[derive(Debug, Clone)]
struct JobRow {
    id: String,
    created_at: String,
    site: BackupSite,
    vault: Vec<u8>,
    files: Vec<BackupJobFile>,
    manifest: Option<Vec<u8>>,
}

#[derive(Debug, Clone)]
struct PartRow {
    kind: String,
    name: String,
    index: u32,
    count: u32,
    len: u32,
    blake3: String,
}

impl LibraryCoreRef<'_> {
    /// Starts a backup, or returns the interrupted one exactly as recorded.
    pub(crate) fn shelf_backup_begin(&self) -> Result<BackupJob> {
        self.shelf_product()?;
        let _backup = lock(&self.shelf_state().backup);
        let _own_sequence = lock(&self.shelf_state().own_sync);
        // Beginning holds the key lifecycle until the durable job exists:
        // adopting another library key may not race between the snapshot and
        // insertion, because the snapshot and manifest are key-bound.
        let _key_lifecycle = lock(&self.shelf_state().key_lifecycle);
        let site = self.current_backup_site()?;
        if let Some(job) = self.backup_job()? {
            return Ok(job);
        }
        if self.shelf_state().has_imports() || self.shelf_state().has_recompactions() {
            return Err(invalid("busy"));
        }
        let pending_rewrite: i64 = self.db().conn.query_row(
            "SELECT EXISTS(SELECT 1 FROM shelf_hosted_rewrites LIMIT 1)",
            [],
            |r| r.get(0),
        )?;
        if pending_rewrite != 0 {
            return Err(invalid("busy"));
        }

        let (snapshot, key, files) = {
            let db = self.db();
            // Hold the store mutex across the online backup and the file
            // inventory. No Library write can slip between them, so the
            // job means one committed point in time.
            let snapshot = db.at_rest()?;
            let key = db.key_copy();
            let files = backup_files(&db)?;
            (snapshot, key, files)
        };
        let vault = scrubbed_snapshot(&snapshot, &key)?;
        if vault.is_empty() {
            return Err(invalid("unreadable"));
        }
        let created_at = now_rfc3339();
        let stamp: String = crate::shelf_own::stamp(&created_at)
            .chars()
            .take(20)
            .collect();
        let id = format!("b{stamp}-{}", Uuid::new_v4());
        if !valid_backup_id(&id) {
            return Err(CoreError::Store("backup_id".into()));
        }
        let site_json =
            serde_json::to_string(&site).map_err(|_| CoreError::Store("json".into()))?;
        let files_json =
            serde_json::to_string(&files).map_err(|_| CoreError::Store("json".into()))?;
        let insert = {
            let db = self.db();
            db.conn.execute(
                "INSERT INTO shelf_backup_jobs (id, created_at, site, vault, files) \
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                params![id, created_at, site_json, vault, files_json],
            )
        };
        match insert {
            Ok(_) => {}
            Err(rusqlite::Error::SqliteFailure(code, _))
                if code.code == rusqlite::ErrorCode::ConstraintViolation =>
            {
                // Two independently opened cores can race on separate state
                // mutexes. The singleton constraint is the authority there;
                // the loser resumes the winner rather than writing a second job.
                return self.backup_job()?.ok_or_else(|| invalid("not_found"));
            }
            Err(e) => return Err(e.into()),
        }
        self.backup_job()?.ok_or_else(|| invalid("not_found"))
    }

    /// The interrupted backup job, if one is active.
    pub(crate) fn shelf_backup_job(&self) -> Result<Option<BackupJob>> {
        self.shelf_product()?;
        self.backup_job()
    }

    /// Publishes one vault part from the snapshot captured in the job.
    pub(crate) fn shelf_backup_put_vault_part(&self, index: u32) -> Result<BackupJob> {
        let _backup = lock(&self.shelf_state().backup);
        let _own_sequence = lock(&self.shelf_state().own_sync);
        let row = self.backup_job_row()?.ok_or_else(|| invalid("not_found"))?;
        self.check_backup_site(&row)?;
        let count = part_count(row.vault.len())?;
        if index >= count {
            return Err(invalid("out_of_order"));
        }
        let at = usize::try_from(index).unwrap_or(usize::MAX) * PART_MAX;
        let end = (at + PART_MAX).min(row.vault.len());
        let bytes = row.vault[at..end].to_vec();
        self.backup_store_part(&row.id, "vault", "", index, count, &bytes)?;
        self.backup_job()?.ok_or_else(|| invalid("not_found"))
    }

    /// Validates and publishes one part of an external ciphertext file.
    pub(crate) fn shelf_backup_put_file_part(
        &self,
        name: &str,
        index: u32,
        count: u32,
        bytes: &[u8],
    ) -> Result<BackupJob> {
        let _backup = lock(&self.shelf_state().backup);
        let _own_sequence = lock(&self.shelf_state().own_sync);
        let row = self.backup_job_row()?.ok_or_else(|| invalid("not_found"))?;
        self.check_backup_site(&row)?;
        if !row.files.iter().any(|f| f.name == name) {
            return Err(invalid("not_found"));
        }
        validate_file_part(name, index, count, bytes)?;
        if extension_is(name, "chunk") {
            if count != 1 {
                return Err(invalid("unreadable"));
            }
            validate_chunk_file(&self.pack_keys()?, name, bytes)?;
        }
        self.backup_store_part(&row.id, "file", name, index, count, bytes)?;
        self.backup_job()?.ok_or_else(|| invalid("not_found"))
    }

    /// Cancels the active job. Cancellation is itself exact: the object
    /// prefix is removed before local job state, so a crash or lost answer
    /// simply retries the remaining deletes. No backup object is deleted
    /// once its manifest exists, because by then publication had finished.
    pub(crate) fn shelf_backup_cancel(&self) -> Result<()> {
        let _backup = lock(&self.shelf_state().backup);
        let _own_sequence = lock(&self.shelf_state().own_sync);
        let row = self.backup_job_row()?.ok_or_else(|| invalid("not_found"))?;
        self.check_backup_site(&row)?;
        let root = self.backup_root(&row.id)?;
        let s3 = self.own_s3()?;
        let keys = s3.list(&root)?;
        if keys.iter().any(|key| key == &format!("{root}manifest")) {
            return Err(invalid("backup_complete"));
        }
        for key in keys {
            if key.starts_with(&root) {
                s3.delete(&key)?;
            }
        }
        if !s3.list(&root)?.is_empty() {
            return Err(invalid("incomplete"));
        }
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        tx.execute(
            "DELETE FROM shelf_backup_parts WHERE job_id = ?1",
            [&row.id],
        )?;
        tx.execute("DELETE FROM shelf_backup_jobs WHERE id = ?1", [&row.id])?;
        tx.commit()?;
        Ok(())
    }

    /// Sweeps incomplete backup prefixes old enough that no ordinary
    /// publication should still be using them. Complete manifests and unknown
    /// foreign objects are never deleted; a still-active local job is protected
    /// regardless of age. Object deletion is idempotent, so an interrupted
    /// sweep is simply run again.
    pub(crate) fn shelf_backup_sweep(&self) -> Result<u32> {
        self.shelf_product()?;
        let _backup = lock(&self.shelf_state().backup);
        let _own_sequence = lock(&self.shelf_state().own_sync);
        let root = format!("{}backups/", self.own_root()?);
        let s3 = self.own_s3()?;
        let keys = s3.list(&root)?;
        let active = self.backup_job_row()?.map(|row| row.id);
        let cutoff_at = time::OffsetDateTime::now_utc() - time::Duration::hours(24);
        let cutoff_rfc = cutoff_at.format(&Rfc3339).unwrap_or_default();
        let cutoff: String = crate::shelf_own::stamp(&cutoff_rfc)
            .chars()
            .take(20)
            .collect();
        let mut prefixes = BTreeSet::new();
        for key in keys {
            let Some(rest) = key.strip_prefix(&root) else {
                continue;
            };
            let Some((id, leaf)) = rest.split_once('/') else {
                continue;
            };
            if !leaf.is_empty() && valid_backup_id(id) {
                prefixes.insert(id.to_owned());
            }
        }

        let mut removed = 0u32;
        for id in prefixes {
            if active.as_deref() == Some(id.as_str()) || !backup_id_before(&id, &cutoff) {
                continue;
            }
            let prefix = format!("{root}{id}/");
            let objects = s3.list(&prefix)?;
            if objects.is_empty()
                || objects
                    .iter()
                    .any(|key| key == &format!("{prefix}manifest"))
            {
                continue;
            }
            for key in objects {
                if key.starts_with(&prefix) {
                    s3.delete(&key)?;
                }
            }
            if !s3.list(&prefix)?.is_empty() {
                return Err(invalid("incomplete"));
            }
            removed = removed.saturating_add(1);
        }
        Ok(removed)
    }

    /// Writes the sealed manifest after every part and closes the durable job.
    pub(crate) fn shelf_backup_finish(&self) -> Result<BackupInfo> {
        let _backup = lock(&self.shelf_state().backup);
        let _own_sequence = lock(&self.shelf_state().own_sync);
        let row = self.backup_job_row()?.ok_or_else(|| invalid("not_found"))?;
        self.check_backup_site(&row)?;
        let parts = self.backup_part_rows(&row.id)?;
        let mut manifest = build_manifest(&row, &parts)?;
        self.validate_remote_backup(&row, &manifest)?;
        let (sealed, manifest) = if let Some(sealed) = &row.manifest {
            // A retry must republish the exact manifest bytes the first
            // attempt committed to locally. Only its completion time is
            // allowed to differ from the freshly rebuilt shape.
            let opened = open_manifest(&self.library_key()?, sealed)?;
            let mut expected = manifest.clone();
            expected.created_at.clone_from(&opened.created_at);
            if opened != expected {
                return Err(invalid("unreadable"));
            }
            (sealed.clone(), opened)
        } else {
            manifest.created_at = now_rfc3339();
            let sealed = seal_manifest(&self.library_key()?, &manifest)?;
            self.db().conn.execute(
                "UPDATE shelf_backup_jobs SET manifest = ?2 WHERE id = ?1",
                params![row.id, sealed],
            )?;
            (sealed, manifest)
        };
        self.own_s3()?
            .put(&format!("{}manifest", self.backup_root(&row.id)?), &sealed)?;
        {
            let db = self.db();
            let tx = db.conn.unchecked_transaction()?;
            tx.execute(
                "DELETE FROM shelf_backup_parts WHERE job_id = ?1",
                [&row.id],
            )?;
            tx.execute("DELETE FROM shelf_backup_jobs WHERE id = ?1", [&row.id])?;
            tx.commit()?;
        }
        Ok(info(&row.id, &manifest))
    }

    /// Every complete backup visible under this library's own-storage root.
    pub(crate) fn shelf_backup_list(&self) -> Result<Vec<BackupInfo>> {
        self.shelf_product()?;
        let _own_sequence = lock(&self.shelf_state().own_sync);
        let root = format!("{}backups/", self.own_root()?);
        let mut out = Vec::new();
        for key in self.own_s3()?.list(&root)? {
            let Some(rest) = key.strip_prefix(&root) else {
                continue;
            };
            let Some((id, leaf)) = rest.split_once('/') else {
                continue;
            };
            if leaf != "manifest" || !valid_backup_id(id) {
                continue;
            }
            let sealed = self.own_s3()?.get(&key, None)?;
            let manifest = open_manifest(&self.library_key()?, &sealed)?;
            out.push(info(id, &manifest));
        }
        out.sort_by(|a, b| {
            b.created_at
                .cmp(&a.created_at)
                .then_with(|| a.id.cmp(&b.id))
        });
        Ok(out)
    }

    /// Opens and validates one complete backup's manifest.
    pub(crate) fn shelf_backup_manifest(&self, id: &str) -> Result<BackupManifest> {
        self.shelf_product()?;
        let _own_sequence = lock(&self.shelf_state().own_sync);
        self.open_backup_manifest(id)
    }

    fn open_backup_manifest(&self, id: &str) -> Result<BackupManifest> {
        if !valid_backup_id(id) {
            return Err(invalid("not_found"));
        }
        let key = format!("{}manifest", self.backup_root(id)?);
        let sealed = self.own_s3()?.get(&key, None)?;
        open_manifest(&self.library_key()?, &sealed)
    }

    /// Reads one object part named by a validated manifest, proving its size
    /// and ciphertext hash before handing it to the app.
    pub(crate) fn shelf_backup_part(&self, id: &str, object: &str) -> Result<Vec<u8>> {
        self.shelf_product()?;
        let _own_sequence = lock(&self.shelf_state().own_sync);
        let manifest = self.open_backup_manifest(id)?;
        let part = manifest
            .vault
            .parts
            .iter()
            .chain(manifest.files.iter().flat_map(|f| f.parts.iter()))
            .find(|p| p.object == object)
            .ok_or_else(|| invalid("not_found"))?;
        if object.contains("..") || object.starts_with('/') {
            return Err(invalid("not_found"));
        }
        self.validated_backup_part(id, part)
    }

    /// Downloads and validates one manifest-named object part.
    fn validated_backup_part(&self, id: &str, part: &BackupPart) -> Result<Vec<u8>> {
        let bytes = self
            .own_s3()?
            .get(&format!("{}{}", self.backup_root(id)?, part.object), None)?;
        validate_part_bytes(part, &bytes)?;
        Ok(bytes)
    }

    /// Downloads the whole scrubbed vault snapshot for a restore, validating
    /// every part against the authenticated manifest. The target library must
    /// still be empty; the bytes are only the restore input. The caller closes
    /// this core, publishes them as the vault before opening again, then
    /// restores the external sealed files named by the manifest.
    pub(crate) fn shelf_backup_restore_vault(&self, id: &str) -> Result<Vec<u8>> {
        self.shelf_product()?;
        let _own_sequence = lock(&self.shelf_state().own_sync);
        if !self.shelf_empty()? {
            return Err(invalid("not_empty"));
        }
        let manifest = self.open_backup_manifest(id)?;
        let mut out = Vec::new();
        for part in &manifest.vault.parts {
            out.extend_from_slice(&self.validated_backup_part(id, part)?);
        }
        if u64::try_from(out.len()).unwrap_or(u64::MAX) != manifest.vault.len || out.is_empty() {
            return Err(invalid("unreadable"));
        }
        Ok(out)
    }

    /// Downloads one part of an external sealed file for a restore. The
    /// manifest is opened and validated every time, and the object bytes are
    /// proven against its length and BLAKE3 digest before the app may write
    /// them under the file name it already knows.
    pub(crate) fn shelf_backup_restore_file_part(
        &self,
        id: &str,
        name: &str,
        index: u32,
    ) -> Result<Vec<u8>> {
        self.shelf_product()?;
        let _own_sequence = lock(&self.shelf_state().own_sync);
        let manifest = self.open_backup_manifest(id)?;
        let part = manifest
            .files
            .iter()
            .find(|file| file.name == name)
            .and_then(|file| file.parts.get(usize::try_from(index).ok()?))
            .ok_or_else(|| invalid("not_found"))?;
        self.validated_backup_part(id, part)
    }

    /// Proves bytes read back after the app writes one restored file part.
    /// A matching hash means they are exactly the ciphertext bytes whose
    /// cryptographic shape was validated before the manifest was published;
    /// a `.chunk` is opened again as an additional local-write check.
    pub(crate) fn shelf_backup_validate_file_part(
        &self,
        id: &str,
        name: &str,
        index: u32,
        bytes: &[u8],
    ) -> Result<()> {
        self.shelf_product()?;
        let _own_sequence = lock(&self.shelf_state().own_sync);
        let manifest = self.open_backup_manifest(id)?;
        let part = manifest
            .files
            .iter()
            .find(|file| file.name == name)
            .and_then(|file| file.parts.get(usize::try_from(index).ok()?))
            .ok_or_else(|| invalid("not_found"))?;
        validate_part_bytes(part, bytes)?;
        if extension_is(name, "chunk") {
            validate_chunk_file(&self.pack_keys()?, name, bytes)?;
        }
        Ok(())
    }

    /// Proves the objects the manifest is about to name. The object store
    /// is not trusted because a write once succeeded: every part is read
    /// back, its length and BLAKE3 digest checked, and file ciphertext is
    /// authenticated again. This also makes a corrupt interrupted upload a
    /// failure before the manifest can ever make it visible as a backup.
    fn validate_remote_backup(&self, row: &JobRow, manifest: &BackupManifest) -> Result<()> {
        let s3 = self.own_s3()?;
        let root = self.backup_root(&row.id)?;
        for part in &manifest.vault.parts {
            let bytes = s3.get(&format!("{root}{}", part.object), None)?;
            validate_part_bytes(part, &bytes)?;
        }
        for file in &manifest.files {
            let job_file = row
                .files
                .iter()
                .find(|f| f.name == file.name)
                .ok_or_else(|| invalid("unreadable"))?;
            let mut shelf1 = if job_file.format == 1 {
                Some(Shelf1Validator::new(&self.library_key()?, job_file)?)
            } else {
                None
            };
            for part in &file.parts {
                let bytes = s3.get(&format!("{root}{}", part.object), None)?;
                validate_part_bytes(part, &bytes)?;
                if extension_is(&file.name, "chunk") {
                    validate_chunk_file(&self.pack_keys()?, &file.name, &bytes)?;
                } else if let Some(validator) = &mut shelf1 {
                    validator.push(&bytes)?;
                }
            }
            if let Some(validator) = shelf1 {
                validator.finish()?;
            }
        }
        Ok(())
    }

    fn current_backup_site(&self) -> Result<BackupSite> {
        // Read the location and credential identity under one store lock.
        // Publication must never straddle a reconfiguration, even if the
        // member changes object storage while the job is active.
        let db = self.db();
        let get = |key: &str| db.meta_get(key);
        let Some(url) = get(crate::shelf_own::META_URL)? else {
            return Err(CoreError::Rejected("not_set".into()));
        };
        if get(crate::shelf_own::META_SECRET)?.is_none_or(|secret| secret.is_empty()) {
            return Err(CoreError::Rejected("not_set".into()));
        }
        Ok(BackupSite {
            url,
            bucket: get(crate::shelf_own::META_BUCKET)?.unwrap_or_default(),
            prefix: get(crate::shelf_own::META_PREFIX)?.unwrap_or_default(),
            region: get(crate::shelf_own::META_REGION)?.unwrap_or_else(|| "us-east-1".into()),
        })
    }

    fn check_backup_site(&self, row: &JobRow) -> Result<()> {
        if self.current_backup_site()? != row.site {
            return Err(invalid("backup_changed"));
        }
        Ok(())
    }

    fn backup_job(&self) -> Result<Option<BackupJob>> {
        let Some(row) = self.backup_job_row()? else {
            return Ok(None);
        };
        let uploaded: i64 = self.db().conn.query_row(
            "SELECT count(*) FROM shelf_backup_parts WHERE job_id = ?1",
            [&row.id],
            |r| r.get(0),
        )?;
        Ok(Some(job(&row, uploaded)))
    }

    fn backup_job_row(&self) -> Result<Option<JobRow>> {
        let db = self.db();
        let row = db.conn.query_row(
            "SELECT id, created_at, site, vault, files, manifest FROM shelf_backup_jobs \
                 ORDER BY created_at LIMIT 1",
            [],
            |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, Vec<u8>>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, Option<Vec<u8>>>(5)?,
                ))
            },
        );
        let row = match row {
            Ok(row) => row,
            Err(rusqlite::Error::QueryReturnedNoRows) => return Ok(None),
            Err(e) => return Err(e.into()),
        };
        let site: BackupSite =
            serde_json::from_str(&row.2).map_err(|_| CoreError::Store("bad_backup_job".into()))?;
        let files: Vec<BackupJobFile> =
            serde_json::from_str(&row.4).map_err(|_| CoreError::Store("bad_backup_job".into()))?;
        Ok(Some(JobRow {
            id: row.0,
            created_at: row.1,
            site,
            vault: row.3,
            files,
            manifest: row.5,
        }))
    }

    fn backup_part_rows(&self, job_id: &str) -> Result<Vec<PartRow>> {
        let db = self.db();
        let mut stmt = db.conn.prepare(
            "SELECT kind, name, part_index, part_count, len, blake3 \
             FROM shelf_backup_parts WHERE job_id = ?1 \
             ORDER BY kind, name, part_index",
        )?;
        let rows = stmt.query_map([job_id], |r| {
            Ok(PartRow {
                kind: r.get(0)?,
                name: r.get(1)?,
                index: u32::try_from(r.get::<_, i64>(2)?).unwrap_or(u32::MAX),
                count: u32::try_from(r.get::<_, i64>(3)?).unwrap_or(0),
                len: u32::try_from(r.get::<_, i64>(4)?).unwrap_or(0),
                blake3: r.get(5)?,
            })
        })?;
        rows.collect::<rusqlite::Result<_>>().map_err(Into::into)
    }

    fn backup_store_part(
        &self,
        job_id: &str,
        kind: &str,
        name: &str,
        index: u32,
        count: u32,
        bytes: &[u8],
    ) -> Result<()> {
        validate_part_shape(index, count, bytes)?;
        let hash = blake3::hash(bytes).to_hex().to_string();
        if let Some(old) = self.backup_part_row(job_id, kind, name, index)?
            && (old.count != count
                || u64::from(old.len) != bytes.len() as u64
                || old.blake3 != hash)
        {
            return Err(invalid("backup_changed"));
        }
        // A byte-identical object may still be missing or damaged even when
        // its completion row exists. Rewriting exactly the same ciphertext is
        // safe and is how a retry repairs that state without changing meaning.
        let object = part_object(kind, name, index);
        self.own_s3()?
            .put(&format!("{}{object}", self.backup_root(job_id)?), bytes)?;
        self.db().conn.execute(
            "INSERT OR REPLACE INTO shelf_backup_parts \
             (job_id, kind, name, part_index, part_count, len, blake3) \
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![
                job_id,
                kind,
                name,
                i64::from(index),
                i64::from(count),
                i64::try_from(bytes.len()).unwrap_or(i64::MAX),
                hash
            ],
        )?;
        Ok(())
    }

    fn backup_part_row(
        &self,
        job_id: &str,
        kind: &str,
        name: &str,
        index: u32,
    ) -> Result<Option<PartRow>> {
        let row = self.db().conn.query_row(
            "SELECT kind, name, part_index, part_count, len, blake3 \
             FROM shelf_backup_parts \
             WHERE job_id = ?1 AND kind = ?2 AND name = ?3 AND part_index = ?4",
            params![job_id, kind, name, i64::from(index)],
            |r| {
                Ok(PartRow {
                    kind: r.get(0)?,
                    name: r.get(1)?,
                    index: u32::try_from(r.get::<_, i64>(2)?).unwrap_or(u32::MAX),
                    count: u32::try_from(r.get::<_, i64>(3)?).unwrap_or(0),
                    len: u32::try_from(r.get::<_, i64>(4)?).unwrap_or(0),
                    blake3: r.get(5)?,
                })
            },
        );
        match row {
            Ok(row) => Ok(Some(row)),
            Err(rusqlite::Error::QueryReturnedNoRows) => Ok(None),
            Err(e) => Err(e.into()),
        }
    }

    fn backup_root(&self, id: &str) -> Result<String> {
        if !valid_backup_id(id) {
            return Err(invalid("not_found"));
        }
        Ok(format!("{}backups/{id}/", self.own_root()?))
    }
}

fn backup_files(db: &crate::store::Store) -> Result<Vec<BackupJobFile>> {
    let mut files: Vec<BackupJobFile> = {
        let mut stmt = db
            .conn
            .prepare("SELECT id, header, wrapped_key FROM shelf_items WHERE format = 1")?;
        stmt.query_map([], |r| {
            Ok((
                r.get::<_, String>(0)?,
                r.get::<_, Vec<u8>>(1)?,
                r.get::<_, Vec<u8>>(2)?,
            ))
        })?
        .map(|row| {
            let (id, header, wrapped) = row?;
            let name = format!("{id}.shelf");
            if !valid_file_name(&name) {
                return Err(rusqlite::Error::InvalidQuery);
            }
            Ok(BackupJobFile {
                name,
                format: 1,
                header: Some(crate::shelf::hex(&header)),
                wrapped: Some(crate::shelf::hex(&wrapped)),
            })
        })
        .collect::<std::result::Result<Vec<_>, rusqlite::Error>>()?
    };
    {
        let mut stmt = db.conn.prepare("SELECT id FROM shelf_chunks")?;
        for id in stmt.query_map([], |r| r.get::<_, Vec<u8>>(0))? {
            if let Ok(id) = crate::shelf::ChunkId::try_from(id?.as_slice()) {
                files.push(BackupJobFile {
                    name: crate::shelf::chunk_file(&id),
                    format: 2,
                    header: None,
                    wrapped: None,
                });
            }
        }
    }
    files.sort_by(|a, b| a.name.cmp(&b.name));
    files.dedup_by(|a, b| a.name == b.name);
    if files.iter().any(|f| !valid_file_name(&f.name)) {
        return Err(invalid("unreadable"));
    }
    Ok(files)
}

fn validate_part_bytes(part: &BackupPart, bytes: &[u8]) -> Result<()> {
    if u64::try_from(bytes.len()).unwrap_or(u64::MAX) != part.len
        || blake3::hash(bytes).to_hex().as_str() != part.blake3
    {
        return Err(invalid("unreadable"));
    }
    Ok(())
}

fn validate_chunk_file(keys: &crate::shelf_pack::Keys, name: &str, bytes: &[u8]) -> Result<()> {
    if !(43..=262_186).contains(&bytes.len()) {
        return Err(invalid("unreadable"));
    }
    let id = name
        .strip_suffix(".chunk")
        .and_then(crate::shelf::unhex)
        .and_then(|b| crate::shelf::ChunkId::try_from(&b[..]).ok())
        .ok_or_else(|| invalid("unreadable"))?;
    crate::shelf_pack::open_chunk(keys, &id, bytes).map_err(|_| invalid("unreadable"))?;
    Ok(())
}

struct Shelf1Validator {
    header: crate::shelf_crypt::Header,
    file_key: crate::shelf_crypt::SecretKey,
    item: Uuid,
    next: u64,
    carry: Vec<u8>,
}

impl Shelf1Validator {
    fn new(library_key: &crate::shelf_crypt::SecretKey, file: &BackupJobFile) -> Result<Self> {
        let header = crate::shelf::unhex(file.header.as_deref().unwrap_or_default())
            .ok_or_else(|| invalid("unreadable"))?;
        let header =
            crate::shelf_crypt::Header::from_bytes(&header).map_err(|_| invalid("unreadable"))?;
        let wrapped = crate::shelf::unhex(file.wrapped.as_deref().unwrap_or_default())
            .ok_or_else(|| invalid("unreadable"))?;
        let item = file
            .name
            .strip_suffix(".shelf")
            .and_then(|id| Uuid::parse_str(id).ok())
            .ok_or_else(|| invalid("unreadable"))?;
        let file_key = crate::shelf_crypt::unwrap_file_key(library_key, &item, &wrapped)
            .map_err(|_| invalid("unreadable"))?;
        Ok(Self {
            header,
            file_key,
            item,
            next: 0,
            carry: Vec::new(),
        })
    }

    fn push(&mut self, bytes: &[u8]) -> Result<()> {
        self.carry.extend_from_slice(bytes);
        while let Some(plain) = self.header.chunk_len(self.next) {
            let need = plain + crate::shelf_crypt::TAG;
            if self.carry.len() < need {
                break;
            }
            let sealed: Vec<u8> = self.carry.drain(..need).collect();
            crate::shelf_crypt::open_chunk(
                &self.file_key,
                &self.header,
                &self.item,
                self.next,
                &sealed,
            )
            .map_err(|_| invalid("unreadable"))?;
            self.next += 1;
        }
        if self.carry.len()
            > usize::try_from(crate::shelf_crypt::CHUNK).unwrap_or(0) + crate::shelf_crypt::TAG
        {
            return Err(invalid("unreadable"));
        }
        Ok(())
    }

    fn finish(self) -> Result<()> {
        if self.next != self.header.chunk_count() || !self.carry.is_empty() {
            return Err(invalid("unreadable"));
        }
        Ok(())
    }
}

fn job(row: &JobRow, uploaded: i64) -> BackupJob {
    BackupJob {
        id: row.id.clone(),
        created_at: row.created_at.clone(),
        files: row.files.iter().map(|f| f.name.clone()).collect(),
        vault_len: row.vault.len() as u64,
        vault_parts: part_count(row.vault.len()).unwrap_or(0),
        uploaded_parts: u32::try_from(uploaded).unwrap_or(u32::MAX),
        part_size: u32::try_from(PART_MAX).unwrap_or(u32::MAX),
    }
}

fn info(id: &str, manifest: &BackupManifest) -> BackupInfo {
    BackupInfo {
        id: id.to_owned(),
        created_at: manifest.created_at.clone(),
        files: u32::try_from(manifest.files.len()).unwrap_or(u32::MAX),
        bytes: manifest
            .vault
            .len
            .saturating_add(manifest.files.iter().map(|f| f.len).sum()),
    }
}

fn part_count(len: usize) -> Result<u32> {
    if len == 0 {
        return Err(invalid("unreadable"));
    }
    u32::try_from(len.div_ceil(PART_MAX)).map_err(|_| invalid("too_large"))
}

fn validate_part_shape(index: u32, count: u32, bytes: &[u8]) -> Result<()> {
    if count == 0 || index >= count || bytes.is_empty() || bytes.len() > PART_MAX {
        return Err(invalid("unreadable"));
    }
    if index + 1 < count && bytes.len() != PART_MAX {
        return Err(invalid("unreadable"));
    }
    Ok(())
}

fn validate_file_part(name: &str, index: u32, count: u32, bytes: &[u8]) -> Result<()> {
    if !valid_file_name(name) {
        return Err(invalid("bad_name"));
    }
    validate_part_shape(index, count, bytes)
}

fn extension_is(name: &str, extension: &str) -> bool {
    std::path::Path::new(name)
        .extension()
        .is_some_and(|found| found == extension)
}

fn valid_file_name(name: &str) -> bool {
    !name.is_empty()
        && !name.contains('/')
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_' | '-'))
        && (extension_is(name, "chunk") || extension_is(name, "shelf"))
}

fn backup_id_before(id: &str, cutoff: &str) -> bool {
    valid_backup_id(id) && cutoff.len() == 20 && id.len() >= 21 && &id[1..21] < cutoff
}

fn valid_backup_id(id: &str) -> bool {
    let Some(rest) = id.strip_prefix('b') else {
        return false;
    };
    let Some((stamp, uuid)) = rest.split_once('-') else {
        return false;
    };
    stamp.len() == 20
        && stamp.chars().all(|c| c.is_ascii_digit())
        && uuid.len() == 36
        && uuid
            .chars()
            .all(|c| c.is_ascii_digit() || matches!(c, 'a'..='f' | '-'))
        && Uuid::parse_str(uuid).is_ok()
}

fn part_object(kind: &str, name: &str, index: u32) -> String {
    if kind == "vault" {
        format!("vault/{index:08}")
    } else {
        format!("files/{name}/{index:08}")
    }
}

fn build_manifest(row: &JobRow, rows: &[PartRow]) -> Result<BackupManifest> {
    let vault_count = part_count(row.vault.len())?;
    let mut vault_rows: Vec<&PartRow> = rows
        .iter()
        .filter(|r| r.kind == "vault" && r.name.is_empty())
        .collect();
    vault_rows.sort_by_key(|r| r.index);
    if vault_rows.len() != usize::try_from(vault_count).unwrap_or(usize::MAX)
        || vault_rows
            .iter()
            .enumerate()
            .any(|(i, r)| r.index != u32::try_from(i).unwrap_or(u32::MAX) || r.count != vault_count)
    {
        return Err(invalid("incomplete"));
    }
    let vault = payload("vault", "", &vault_rows)?;
    let mut files = Vec::new();
    for file in &row.files {
        let name = &file.name;
        let mut file_rows: Vec<&PartRow> = rows
            .iter()
            .filter(|r| r.kind == "file" && r.name == *name)
            .collect();
        file_rows.sort_by_key(|r| r.index);
        let Some(first) = file_rows.first() else {
            return Err(invalid("incomplete"));
        };
        let count = first.count;
        if count == 0
            || file_rows.len() != usize::try_from(count).unwrap_or(usize::MAX)
            || file_rows
                .iter()
                .enumerate()
                .any(|(i, r)| r.index != u32::try_from(i).unwrap_or(u32::MAX) || r.count != count)
        {
            return Err(invalid("incomplete"));
        }
        files.push(BackupFile {
            name: name.clone(),
            len: payload("file", name, &file_rows)?.len,
            parts: payload("file", name, &file_rows)?.parts,
        });
    }
    Ok(BackupManifest {
        v: 1,
        created_at: now_rfc3339(),
        store_key: "library-v1".into(),
        scrubbed: SCRUBBED.map(str::to_owned).to_vec(),
        vault,
        files,
    })
}

fn payload(kind: &str, name: &str, rows: &[&PartRow]) -> Result<BackupPayload> {
    let mut parts = Vec::with_capacity(rows.len());
    let mut len = 0u64;
    for row in rows {
        if row.len == 0 || !valid_hash(&row.blake3) {
            return Err(invalid("unreadable"));
        }
        len = len.saturating_add(u64::from(row.len));
        parts.push(BackupPart {
            object: part_object(kind, name, row.index),
            len: u64::from(row.len),
            blake3: row.blake3.clone(),
        });
    }
    Ok(BackupPayload { len, parts })
}

fn valid_hash(hash: &str) -> bool {
    hash.len() == 64
        && hash
            .chars()
            .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_uppercase())
}

fn validate_manifest(manifest: &BackupManifest) -> Result<()> {
    if manifest.v != 1
        || manifest.store_key != "library-v1"
        || manifest.scrubbed != SCRUBBED.map(str::to_owned)
        || manifest.vault.parts.is_empty()
        || time::OffsetDateTime::parse(
            &manifest.created_at,
            &time::format_description::well_known::Rfc3339,
        )
        .map_or(true, |at| at.offset() != time::UtcOffset::UTC)
    {
        return Err(invalid("unreadable"));
    }
    let mut objects = BTreeSet::new();
    let mut check = |part: &BackupPart, expected: &str| -> Result<()> {
        if part.object != expected
            || part.len == 0
            || part.len > PART_MAX as u64
            || !valid_hash(&part.blake3)
            || !objects.insert(part.object.clone())
        {
            return Err(invalid("unreadable"));
        }
        Ok(())
    };
    let mut vault_len = 0u64;
    for (i, part) in manifest.vault.parts.iter().enumerate() {
        let index = u32::try_from(i).map_err(|_| invalid("unreadable"))?;
        check(part, &part_object("vault", "", index))?;
        vault_len = vault_len.saturating_add(part.len);
    }
    if vault_len != manifest.vault.len {
        return Err(invalid("unreadable"));
    }
    let mut names = BTreeSet::new();
    for file in &manifest.files {
        if !valid_file_name(&file.name) || !names.insert(file.name.clone()) {
            return Err(invalid("unreadable"));
        }
        let mut file_len = 0u64;
        for (i, part) in file.parts.iter().enumerate() {
            let index = u32::try_from(i).map_err(|_| invalid("unreadable"))?;
            check(part, &part_object("file", &file.name, index))?;
            file_len = file_len.saturating_add(part.len);
        }
        if file_len != file.len || file.parts.is_empty() {
            return Err(invalid("unreadable"));
        }
    }
    if names.len() != manifest.files.len()
        || !manifest.files.windows(2).all(|w| w[0].name <= w[1].name)
    {
        return Err(invalid("unreadable"));
    }
    Ok(())
}

fn seal_manifest(
    key: &crate::shelf_crypt::SecretKey,
    manifest: &BackupManifest,
) -> Result<Vec<u8>> {
    validate_manifest(manifest)?;
    let plain = serde_json::to_vec(manifest).map_err(|_| CoreError::Store("json".into()))?;
    let sealed = crate::shelf_seal::seal(key, MANIFEST_AD, &plain)
        .ok_or_else(|| CoreError::Store("random".into()))?;
    Ok([MAGIC.as_slice(), &sealed].concat())
}

fn open_manifest(key: &crate::shelf_crypt::SecretKey, bytes: &[u8]) -> Result<BackupManifest> {
    let Some(sealed) = bytes.strip_prefix(MAGIC) else {
        return Err(invalid("unreadable"));
    };
    let plain =
        crate::shelf_seal::open(key, MANIFEST_AD, sealed).ok_or_else(|| invalid("unreadable"))?;
    let manifest: BackupManifest =
        serde_json::from_slice(&plain).map_err(|_| invalid("unreadable"))?;
    validate_manifest(&manifest)?;
    Ok(manifest)
}

/// Removes operational credential/session material from an already encrypted
/// snapshot. The input and output are `SQLCipher` ciphertext; only this scrubbed
/// copy may be published as a backup vault object.
#[cfg(not(target_arch = "wasm32"))]
fn scrubbed_snapshot(snapshot: &[u8], key: &[u8; 32]) -> Result<Vec<u8>> {
    use std::io::Write;

    let temp =
        std::env::temp_dir().join(format!("dutiva-library-backup-scrub-{}.db", Uuid::new_v4()));
    let mut open = std::fs::OpenOptions::new();
    open.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        open.mode(0o600);
    }
    let outcome = open
        .open(&temp)
        .map_err(|e| CoreError::Store(e.kind().to_string()))
        .and_then(|mut file| {
            file.write_all(snapshot)
                .and_then(|()| file.sync_all())
                .map_err(|e| CoreError::Store(e.kind().to_string()))?;
            drop(file);
            scrub_snapshot_file(&temp, key)
        });
    for suffix in ["", "-wal", "-shm"] {
        let path = if suffix.is_empty() {
            temp.clone()
        } else {
            std::path::PathBuf::from(format!("{}{suffix}", temp.display()))
        };
        let _ = std::fs::remove_file(path);
    }
    outcome
}

/// The browser's memory VFS is still filesystem-shaped to SQLite: importing
/// the encrypted snapshot under a unique name lets the same SQL scrub run
/// there without writing plaintext or credentials anywhere.
#[cfg(target_arch = "wasm32")]
fn scrubbed_snapshot(snapshot: &[u8], key: &[u8; 32]) -> Result<Vec<u8>> {
    let name = format!("/dutiva-library-backup-scrub-{}.db", Uuid::new_v4());
    let path = std::path::Path::new(&name);
    crate::snapshot::write_file_once(path, snapshot)?;
    let outcome = (|| {
        let mut conn = open_scrub_connection(path, key)?;
        scrub_open_connection(&mut conn)?;
        drop(conn);
        crate::snapshot::read_file(&name)
    })();
    let _ = crate::snapshot::remove_file(path);
    outcome
}

#[cfg(not(target_arch = "wasm32"))]
fn scrub_snapshot_file(path: &std::path::Path, key: &[u8; 32]) -> Result<Vec<u8>> {
    let mut conn = open_scrub_connection(path, key)?;
    scrub_open_connection(&mut conn)?;
    drop(conn);
    std::fs::read(path).map_err(|e| CoreError::Store(e.kind().to_string()))
}

fn open_scrub_connection(path: &std::path::Path, key: &[u8; 32]) -> Result<rusqlite::Connection> {
    let conn = rusqlite::Connection::open(path)?;
    conn.execute_batch(&format!(
        "PRAGMA key = \"x'{}'\"; PRAGMA secure_delete = ON;",
        crate::store::hex(key)
    ))?;
    conn.query_row("SELECT count(*) FROM sqlite_master", [], |r| {
        r.get::<_, i64>(0)
    })
    .map_err(|_| CoreError::StoreLocked)?;
    Ok(conn)
}

fn scrub_open_connection(conn: &mut rusqlite::Connection) -> Result<()> {
    {
        let tx = conn.transaction()?;
        for key_name in [
            crate::api::SESSION_KEY,
            crate::api::OWNER_KEY,
            crate::shelf_own::META_KEY,
            crate::shelf_own::META_SECRET,
            "own_model_key",
            "own_voice_key",
            crate::shelf::HOSTED_DEVICE_ID,
            crate::shelf::HOSTED_DEVICE_LABEL,
            crate::shelf::HOSTED_DEVICE_CIPHER,
            crate::shelf::HOSTED_DEVICE_REGISTERED,
            crate::shelf::PORTABLE_PAIRING_STATE,
            "erasure_operation",
        ] {
            tx.execute("DELETE FROM meta WHERE key = ?1", [key_name])?;
        }
        for prefix in [
            crate::shelf::HOSTED_DEVICE_RENAME_PREFIX,
            crate::shelf::HOSTED_DEVICE_REVOKE_PREFIX,
        ] {
            tx.execute(
                "DELETE FROM meta WHERE substr(key, 1, ?2) = ?1",
                params![prefix, i64::try_from(prefix.len()).unwrap_or(i64::MAX)],
            )?;
        }
        tx.commit()?;
    }
    // Deletion alone can leave operational values in reusable pages. With
    // secure deletion on, vacuuming rewrites the compacted database before
    // publication rather than relying on every freelist page being benign.
    conn.execute_batch("VACUUM")?;
    let (busy, frames, checkpointed): (i64, i64, i64) =
        conn.query_row("PRAGMA wal_checkpoint(TRUNCATE)", [], |r| {
            Ok((r.get(0)?, r.get(1)?, r.get(2)?))
        })?;
    if busy != 0 || frames != checkpointed {
        return Err(CoreError::Store("snapshot_checkpoint_busy".into()));
    }
    Ok(())
}

// ---------------------------------------------------------------- tests

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::{BTreeMap, HashMap};
    use std::sync::{Arc, Mutex};

    use crate::shelf::LibraryCore;
    use crate::shelf_s3::S3;

    struct MemS3 {
        map: Mutex<BTreeMap<String, Vec<u8>>>,
        fail: Mutex<bool>,
        fail_manifest_after_write: Mutex<bool>,
    }

    impl MemS3 {
        fn new() -> Arc<Self> {
            Arc::new(Self {
                map: Mutex::new(BTreeMap::new()),
                fail: Mutex::new(false),
                fail_manifest_after_write: Mutex::new(false),
            })
        }
        fn keys(&self, prefix: &str) -> Vec<String> {
            self.map
                .lock()
                .unwrap()
                .keys()
                .filter(|k| k.starts_with(prefix))
                .cloned()
                .collect()
        }
        fn objects(&self) -> Vec<(String, Vec<u8>)> {
            self.map
                .lock()
                .unwrap()
                .iter()
                .map(|(k, v)| (k.clone(), v.clone()))
                .collect()
        }
        fn set_fail(&self, fail: bool) {
            *self.fail.lock().unwrap() = fail;
        }
        fn set_fail_manifest_after_write(&self, fail: bool) {
            *self.fail_manifest_after_write.lock().unwrap() = fail;
        }
        fn corrupt(&self, key: &str) {
            if let Some(bytes) = self.map.lock().unwrap().get_mut(key) {
                bytes[0] ^= 1;
            }
        }
        fn gate(&self) -> Result<()> {
            if *self.fail.lock().unwrap() {
                Err(CoreError::Offline)
            } else {
                Ok(())
            }
        }
    }

    impl S3 for MemS3 {
        fn put(&self, key: &str, bytes: &[u8]) -> Result<()> {
            self.gate()?;
            self.map
                .lock()
                .unwrap()
                .insert(key.to_owned(), bytes.to_vec());
            if key.ends_with("/manifest") && *self.fail_manifest_after_write.lock().unwrap() {
                return Err(CoreError::Offline);
            }
            Ok(())
        }
        fn get(&self, key: &str, from: Option<u64>) -> Result<Vec<u8>> {
            self.gate()?;
            let map = self.map.lock().unwrap();
            let Some(bytes) = map.get(key) else {
                return Err(CoreError::Rejected("not_found".into()));
            };
            let from = usize::try_from(from.unwrap_or(0)).unwrap_or(0);
            Ok(bytes.get(from..).map_or_else(Vec::new, <[u8]>::to_vec))
        }
        fn check(&self) -> Result<()> {
            self.gate()
        }
        fn list(&self, prefix: &str) -> Result<Vec<String>> {
            self.gate()?;
            Ok(self.keys(prefix))
        }
        fn delete(&self, key: &str) -> Result<()> {
            self.gate()?;
            self.map.lock().unwrap().remove(key);
            Ok(())
        }
    }

    struct TestDir(std::path::PathBuf);

    impl TestDir {
        fn new(name: &str) -> Self {
            let dir = std::env::temp_dir()
                .join(format!("dutiva-library-backup-{name}-{}", Uuid::new_v4()));
            std::fs::create_dir_all(&dir).unwrap();
            Self(dir)
        }
        fn path(&self) -> std::path::PathBuf {
            self.0.join("vault.db")
        }
    }

    impl Drop for TestDir {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    const LIB: [u8; 32] = [7; 32];

    fn device(path: &std::path::Path, s3: &Arc<MemS3>) -> LibraryCore {
        let core = LibraryCore::open(path, &[1; 32], &LIB).unwrap();
        core.shelf_own_set(
            "https://minio.example.com",
            "vault",
            "",
            "",
            "backup-key-id",
            "backup-secret",
            false,
        )
        .unwrap();
        core.borrow().set_own_s3(s3.clone());
        core
    }

    fn import_file(
        core: &LibraryCore,
        name: &str,
        bytes: &[u8],
    ) -> (crate::shelf::ShelfItem, HashMap<String, Vec<u8>>) {
        let im = core
            .shelf_import_begin(
                name,
                bytes.len() as u64,
                &bytes[..bytes.len().min(crate::shelf::SNIFF_LEN)],
            )
            .unwrap();
        let mut files = HashMap::new();
        for (i, slice) in bytes.chunks(1 << 20).enumerate() {
            for file in core
                .shelf_import_chunk(&im.id, u32::try_from(i).unwrap(), slice)
                .unwrap()
            {
                files.insert(file.name, file.bytes);
            }
        }
        for file in core.shelf_import_flush(&im.id).unwrap() {
            files.insert(file.name, file.bytes);
        }
        let item = core.shelf_import_finish(&im.id).unwrap();
        (item, files)
    }

    fn insert_shelf1(
        core: &LibraryCore,
        bytes: &[u8],
    ) -> (crate::shelf::ShelfItem, HashMap<String, Vec<u8>>) {
        let id = Uuid::new_v4();
        let header = crate::shelf_crypt::Header::new(bytes.len() as u64).unwrap();
        let file_key = crate::shelf_crypt::SecretKey::generate().unwrap();
        let mut sealed_file = Vec::new();
        for (index, slice) in bytes
            .chunks(usize::try_from(crate::shelf_crypt::CHUNK).unwrap())
            .enumerate()
        {
            sealed_file.extend(
                crate::shelf_crypt::seal_chunk(&file_key, &header, &id, index as u64, slice)
                    .unwrap(),
            );
        }
        let wrapped = crate::shelf_crypt::wrap_file_key(
            &crate::shelf_crypt::SecretKey::from_bytes(LIB),
            &id,
            &file_key,
        )
        .unwrap();
        core.borrow()
            .db()
            .conn
            .execute(
                "INSERT INTO shelf_items (id, kind, mime, playable, title, file_name, size, \
                 header, wrapped_key, added_at, updated_at) VALUES (?1, 'document', \
                 'text/plain', 1, 'old', 'old.txt', ?2, ?3, ?4, 'x', 'x')",
                params![
                    id.to_string(),
                    i64::try_from(bytes.len()).unwrap(),
                    header.to_bytes().to_vec(),
                    wrapped.to_vec()
                ],
            )
            .unwrap();
        let item = core.shelf_item(&id.to_string()).unwrap().unwrap();
        assert_eq!(item.format, 1);
        (item, HashMap::from([(format!("{id}.shelf"), sealed_file)]))
    }

    fn publish_backup(core: &LibraryCore, files: &HashMap<String, Vec<u8>>) -> BackupInfo {
        let job = core.shelf_backup_begin().unwrap();
        assert_eq!(job.part_size as usize, PART_MAX);
        for index in 0..job.vault_parts {
            core.shelf_backup_put_vault_part(index).unwrap();
        }
        for name in &job.files {
            let bytes = &files[name];
            let count = u32::try_from(bytes.len().div_ceil(PART_MAX)).unwrap();
            for (index, part) in bytes.chunks(PART_MAX).enumerate() {
                core.shelf_backup_put_file_part(name, u32::try_from(index).unwrap(), count, part)
                    .unwrap();
            }
        }
        core.shelf_backup_finish().unwrap()
    }

    fn read_back(
        core: &LibraryCore,
        item: &crate::shelf::ShelfItem,
        files: &HashMap<String, Vec<u8>>,
    ) -> Vec<u8> {
        let mut out = Vec::new();
        let pieces = core.shelf_pieces(&item.id).unwrap();
        for (index, piece) in pieces.iter().enumerate() {
            let file = &files[&piece.file];
            let at = usize::try_from(piece.offset).unwrap();
            let len = usize::try_from(piece.length).unwrap();
            let sealed = if piece.length == 0 {
                file.clone()
            } else {
                file[at..at + len].to_vec()
            };
            out.extend(
                core.shelf_open_piece(&item.id, u32::try_from(index).unwrap(), &sealed)
                    .unwrap(),
            );
        }
        out
    }

    #[test]
    fn a_backup_reader_is_memory_only_and_empty() {
        let reader = LibraryCore::open_backup_reader(&LIB).unwrap();
        assert!(reader.shelf_backup_job().unwrap().is_none());
        let missing = reader.shelf_backup_list().unwrap_err();
        assert!(matches!(missing, CoreError::Rejected(code) if code == "not_set"));
    }

    #[test]
    #[allow(clippy::too_many_lines)] // one restore journey proves the privacy boundary end to end
    fn a_backup_restores_a_fresh_library_without_operational_credentials() {
        let s3 = MemS3::new();
        let dir = TestDir::new("export");
        let core = device(&dir.path(), &s3);
        {
            let core_ref = core.borrow();
            let db = core_ref.db();
            db.meta_set(
                crate::api::SESSION_KEY,
                Some("{\"access_token\":\"token\"}"),
            )
            .unwrap();
            db.meta_set(crate::api::OWNER_KEY, Some("owner")).unwrap();
            db.meta_set(crate::shelf::HOSTED_DEVICE_ID, Some("device"))
                .unwrap();
            db.meta_set(
                crate::shelf::PORTABLE_PAIRING_STATE,
                Some("portable-pairing-secret-xyz"),
            )
            .unwrap();
            db.meta_set(crate::shelf::HOSTED_DEVICE_CIPHER, Some("cipher"))
                .unwrap();
            db.meta_set("erasure_operation", Some("hosted-erasure-receipt-xyz"))
                .unwrap();
        }
        let text = b"The notary confirmed the estate backup fixture.";
        let (item, mut files) = import_file(&core, "letter.txt", text);
        let (deleted_item, deleted_files) =
            import_file(&core, "deleted.txt", b"recently deleted fixture");
        files.extend(deleted_files);
        core.shelf_delete(&deleted_item.id).unwrap();
        core.borrow()
            .db()
            .meta_set("own_model_key", Some("member-endpoint-secret-xyz"))
            .unwrap();
        core.borrow()
            .db()
            .meta_set("own_voice_key", Some("member-voice-secret-xyz"))
            .unwrap();
        let collection = core
            .shelf_save_collection(None, "confidential-family-archive-xyz")
            .unwrap();
        core.shelf_set_in_collection(&item.id, &collection.id, true)
            .unwrap();
        core.shelf_update(
            &item.id,
            crate::shelf::ShelfEdit {
                title: "highly-sensitive-estate-title-xyz".into(),
                tags: vec!["highly-sensitive-tag-xyz".into()],
                notes: "highly-sensitive-private-note-xyz".into(),
                author: Some("highly-sensitive-author-xyz".into()),
            },
        )
        .unwrap();
        let info = publish_backup(&core, &files);
        assert!(valid_backup_id(&info.id));
        assert_eq!(info.files, 2);
        assert!(core.borrow().shelf_backup_job().unwrap().is_none());
        assert_eq!(core.borrow().shelf_backup_list().unwrap().len(), 1);

        let manifest = core.borrow().shelf_backup_manifest(&info.id).unwrap();
        assert_eq!(manifest.scrubbed, SCRUBBED.map(str::to_owned));
        assert_eq!(manifest.files.len(), 2);
        for (key, bytes) in s3.objects() {
            for plaintext in [
                b"The notary".as_slice(),
                b"letter.txt".as_slice(),
                b"highly-sensitive-estate-title-xyz".as_slice(),
                b"highly-sensitive-tag-xyz".as_slice(),
                b"highly-sensitive-private-note-xyz".as_slice(),
                b"highly-sensitive-author-xyz".as_slice(),
                b"confidential-family-archive-xyz".as_slice(),
                b"backup-secret".as_slice(),
                b"backup-key-id".as_slice(),
                b"member-endpoint-secret-xyz".as_slice(),
                b"member-voice-secret-xyz".as_slice(),
                b"hosted-erasure-receipt-xyz".as_slice(),
                b"token".as_slice(),
                b"SQLite format 3".as_slice(),
            ] {
                assert!(
                    !key.as_bytes()
                        .windows(plaintext.len())
                        .any(|w| w == plaintext)
                        && !bytes.windows(plaintext.len()).any(|w| w == plaintext),
                    "{key} exposes plaintext"
                );
            }
        }

        let not_empty = core.shelf_backup_restore_vault(&info.id).unwrap_err();
        assert_eq!(code(not_empty), "not_empty");
        let input_dir = TestDir::new("restore-input");
        let input = device(&input_dir.path(), &s3);
        let vault = input.shelf_backup_restore_vault(&info.id).unwrap();
        assert_eq!(vault.len() as u64, manifest.vault.len);
        let restored_files: HashMap<String, Vec<u8>> = manifest
            .files
            .iter()
            .map(|file| {
                let mut bytes = Vec::new();
                for index in 0..file.parts.len() {
                    let index = u32::try_from(index).unwrap();
                    let part = input
                        .shelf_backup_restore_file_part(&info.id, &file.name, index)
                        .unwrap();
                    input
                        .shelf_backup_validate_file_part(&info.id, &file.name, index, &part)
                        .unwrap();
                    let mut damaged = part.clone();
                    damaged[0] ^= 1;
                    let damage = input
                        .shelf_backup_validate_file_part(&info.id, &file.name, index, &damaged)
                        .unwrap_err();
                    assert_eq!(code(damage), "unreadable");
                    bytes.extend(part);
                }
                assert_eq!(bytes.len() as u64, file.len);
                (file.name.clone(), bytes)
            })
            .collect();
        let missing = input
            .shelf_backup_restore_file_part(&info.id, "missing.chunk", 0)
            .unwrap_err();
        assert_eq!(code(missing), "not_found");
        drop(input);
        drop(input_dir);

        let wrong_dir = TestDir::new("wrong-key");
        LibraryCore::restore_vault_snapshot(&wrong_dir.path(), &vault).unwrap();
        let Err(wrong_key_error) = LibraryCore::open(&wrong_dir.path(), &[1; 32], &[8; 32]) else {
            panic!("wrong library key opened a backup vault")
        };
        assert_eq!(code(wrong_key_error), "wrong_key");

        let restore_dir = TestDir::new("restore");
        LibraryCore::restore_vault_snapshot(&restore_dir.path(), &vault).unwrap();
        let restored = LibraryCore::open(&restore_dir.path(), &[1; 32], &LIB).unwrap();
        let restored_item = restored
            .shelf_items(&crate::shelf::ShelfFilter::default())
            .unwrap()
            .into_iter()
            .find(|candidate| candidate.id == item.id)
            .unwrap();
        assert_eq!(restored_item.title, "highly-sensitive-estate-title-xyz");
        assert!(restored_item.collections.contains(&collection.id));
        assert!(
            restored
                .shelf_collections()
                .unwrap()
                .iter()
                .any(|c| c.id == collection.id && c.name == "confidential-family-archive-xyz")
        );
        assert_eq!(read_back(&restored, &restored_item, &restored_files), text);
        let restored_deleted = restored.shelf_item(&deleted_item.id).unwrap().unwrap();
        assert!(restored_deleted.deleted_at.is_some());
        assert_eq!(
            read_back(&restored, &restored_deleted, &restored_files),
            b"recently deleted fixture"
        );
        let own = restored.shelf_own().unwrap().unwrap();
        assert_eq!(own.url, "https://minio.example.com");
        assert_eq!(own.key_id, "");
        assert!(!own.has_key);
        {
            let restored_ref = restored.borrow();
            let db = restored_ref.db();
            assert_eq!(db.meta_get(crate::api::SESSION_KEY).unwrap(), None);
            assert_eq!(db.meta_get(crate::api::OWNER_KEY).unwrap(), None);
            assert_eq!(db.meta_get(crate::shelf::HOSTED_DEVICE_ID).unwrap(), None);
            assert_eq!(
                db.meta_get(crate::shelf::PORTABLE_PAIRING_STATE).unwrap(),
                None
            );
            assert_eq!(
                db.meta_get(crate::shelf::HOSTED_DEVICE_CIPHER).unwrap(),
                None
            );
            assert_eq!(db.meta_get(crate::shelf_own::META_KEY).unwrap(), None);
            assert_eq!(db.meta_get(crate::shelf_own::META_SECRET).unwrap(), None);
            assert_eq!(db.meta_get("own_model_key").unwrap(), None);
            assert_eq!(db.meta_get("own_voice_key").unwrap(), None);
            assert_eq!(db.meta_get("erasure_operation").unwrap(), None);
        }
    }

    #[test]
    fn an_interrupted_backup_resumes_the_same_job_and_manifest_exactly() {
        let s3 = MemS3::new();
        let dir = TestDir::new("resume");
        let core = device(&dir.path(), &s3);
        let (_, files) = import_file(&core, "letter.txt", b"resume fixture");
        let first = core.borrow().shelf_backup_begin().unwrap();
        core.borrow().shelf_backup_put_vault_part(0).unwrap();
        drop(core);

        let resumed_core = device(&dir.path(), &s3);
        let resumed = resumed_core.borrow().shelf_backup_begin().unwrap();
        assert_eq!(resumed.id, first.id);
        assert_eq!(resumed.uploaded_parts, 1);
        for index in resumed.uploaded_parts..resumed.vault_parts {
            resumed_core
                .borrow()
                .shelf_backup_put_vault_part(index)
                .unwrap();
        }
        for name in &resumed.files {
            let bytes = &files[name];
            resumed_core
                .borrow()
                .shelf_backup_put_file_part(name, 0, 1, bytes)
                .unwrap();
        }
        s3.set_fail(true);
        assert!(resumed_core.borrow().shelf_backup_finish().is_err());
        s3.set_fail(false);

        // A manifest write whose response is lost must retry as the exact
        // same ciphertext, even though the object store already has it.
        s3.set_fail_manifest_after_write(true);
        assert!(resumed_core.borrow().shelf_backup_finish().is_err());
        let manifest_key = format!(
            "{}backups/{}/manifest",
            resumed_core.borrow().own_root().unwrap(),
            first.id
        );
        let first_manifest = s3.get(&manifest_key, None).unwrap();
        assert_eq!(
            code(resumed_core.borrow().shelf_backup_cancel().unwrap_err()),
            "backup_complete"
        );
        s3.set_fail_manifest_after_write(false);
        let done = resumed_core.borrow().shelf_backup_finish().unwrap();
        assert_eq!(done.id, first.id);
        assert_eq!(s3.get(&manifest_key, None).unwrap(), first_manifest);
        assert_eq!(resumed_core.borrow().shelf_backup_list().unwrap().len(), 1);
    }

    #[test]
    fn a_multipart_shelf1_file_exports_and_restores() {
        let s3 = MemS3::new();
        let dir = TestDir::new("shelf1");
        let core = device(&dir.path(), &s3);
        let mut bytes = vec![0u8; PART_MAX + 123];
        for (i, byte) in bytes.iter_mut().enumerate() {
            *byte = u8::try_from(i % 251).unwrap();
        }
        let (item, files) = insert_shelf1(&core, &bytes);
        let info = publish_backup(&core, &files);
        let manifest = core.borrow().shelf_backup_manifest(&info.id).unwrap();
        assert_eq!(manifest.files.len(), 1);
        assert_eq!(manifest.files[0].parts.len(), 2);

        let mut vault = Vec::new();
        for part in &manifest.vault.parts {
            vault.extend(
                core.borrow()
                    .shelf_backup_part(&info.id, &part.object)
                    .unwrap(),
            );
        }
        let mut restored_file = Vec::new();
        for part in &manifest.files[0].parts {
            restored_file.extend(
                core.borrow()
                    .shelf_backup_part(&info.id, &part.object)
                    .unwrap(),
            );
        }
        let restore_dir = TestDir::new("shelf1-restore");
        LibraryCore::restore_vault_snapshot(&restore_dir.path(), &vault).unwrap();
        let restored = LibraryCore::open(&restore_dir.path(), &[1; 32], &LIB).unwrap();
        let restored_item = restored.shelf_item(&item.id).unwrap().unwrap();
        let restored_files = HashMap::from([(manifest.files[0].name.clone(), restored_file)]);
        assert_eq!(read_back(&restored, &restored_item, &restored_files), bytes);
    }

    #[test]
    fn writes_after_begin_do_not_join_the_backup_snapshot() {
        let s3 = MemS3::new();
        let dir = TestDir::new("snapshot");
        let core = device(&dir.path(), &s3);
        let text = b"before the backup began";
        let (item, files) = import_file(&core, "before.txt", text);
        let original_title = item.title.clone();
        let job = core.borrow().shelf_backup_begin().unwrap();

        core.shelf_update(
            &item.id,
            crate::shelf::ShelfEdit {
                title: "changed after begin".into(),
                tags: item.tags.clone(),
                notes: item.notes.clone(),
                author: item.author.clone(),
            },
        )
        .unwrap();
        core.shelf_delete(&item.id).unwrap();
        assert_eq!(
            code(core.shelf_delete_forever(&item.id).unwrap_err()),
            "busy"
        );
        let (later, _) = import_file(&core, "later.txt", b"after the backup began");

        // Publication still uses the job captured before those writes; final
        // deletion is deferred so the app cannot remove a payload the backup
        // still needs.
        for index in 0..job.vault_parts {
            core.borrow().shelf_backup_put_vault_part(index).unwrap();
        }
        for name in &job.files {
            let bytes = &files[name];
            core.borrow()
                .shelf_backup_put_file_part(name, 0, 1, bytes)
                .unwrap();
        }
        let done = core.borrow().shelf_backup_finish().unwrap();
        let manifest = core.borrow().shelf_backup_manifest(&done.id).unwrap();
        let mut vault = Vec::new();
        for part in &manifest.vault.parts {
            vault.extend(
                core.borrow()
                    .shelf_backup_part(&done.id, &part.object)
                    .unwrap(),
            );
        }
        let mut restored_files = HashMap::new();
        for file in &manifest.files {
            let mut bytes = Vec::new();
            for part in &file.parts {
                bytes.extend(
                    core.borrow()
                        .shelf_backup_part(&done.id, &part.object)
                        .unwrap(),
                );
            }
            restored_files.insert(file.name.clone(), bytes);
        }
        let restore_dir = TestDir::new("snapshot-restore");
        LibraryCore::restore_vault_snapshot(&restore_dir.path(), &vault).unwrap();
        let restored = LibraryCore::open(&restore_dir.path(), &[1; 32], &LIB).unwrap();
        let restored_item = restored.shelf_item(&item.id).unwrap().unwrap();
        assert_eq!(restored_item.title, original_title);
        assert_eq!(restored_item.deleted_at, None);
        assert_eq!(read_back(&restored, &restored_item, &restored_files), text);
        assert!(restored.shelf_item(&later.id).unwrap().is_none());
    }

    #[test]
    fn invalid_shelf1_ciphertext_cannot_reach_a_manifest() {
        let s3 = MemS3::new();
        let dir = TestDir::new("shelf1-invalid");
        let core = device(&dir.path(), &s3);
        let (_item, mut files) = insert_shelf1(&core, b"damaged legacy ciphertext");
        let bytes = files.values_mut().next().unwrap();
        bytes[0] ^= 1;
        let job = core.borrow().shelf_backup_begin().unwrap();
        core.borrow().shelf_backup_put_vault_part(0).unwrap();
        let (name, bytes) = files.iter().next().unwrap();
        core.borrow()
            .shelf_backup_put_file_part(name, 0, 1, bytes)
            .unwrap();
        assert_eq!(
            code(core.borrow().shelf_backup_finish().unwrap_err()),
            "unreadable"
        );
        let root = format!("{}backups/{}/", core.borrow().own_root().unwrap(), job.id);
        assert!(s3.get(&format!("{root}manifest"), None).is_err());
    }

    #[test]
    fn finish_validates_read_back_objects_before_any_manifest_exists() {
        let s3 = MemS3::new();
        let dir = TestDir::new("finish-validation");
        let core = device(&dir.path(), &s3);
        let (_, files) = import_file(&core, "letter.txt", b"finish validation fixture");
        let job = core.borrow().shelf_backup_begin().unwrap();
        core.borrow().shelf_backup_put_vault_part(0).unwrap();
        let (name, bytes) = files.iter().next().unwrap();
        core.borrow()
            .shelf_backup_put_file_part(name, 0, 1, bytes)
            .unwrap();
        let root = format!("{}backups/{}/", core.borrow().own_root().unwrap(), job.id);
        let vault_key = format!("{root}vault/00000000");
        s3.corrupt(&vault_key);
        assert_eq!(
            code(core.borrow().shelf_backup_finish().unwrap_err()),
            "unreadable"
        );
        assert!(s3.get(&format!("{root}manifest"), None).is_err());
        assert!(core.borrow().shelf_backup_job().unwrap().is_some());

        // The retry cannot change the backup generation, but may repair the
        // damaged object with exactly the same ciphertext and then finish.
        core.borrow().shelf_backup_put_vault_part(0).unwrap();
        assert_eq!(core.borrow().shelf_backup_finish().unwrap().id, job.id);
    }

    #[test]
    fn cancelling_a_backup_is_exact_and_removes_only_the_incomplete_prefix() {
        let s3 = MemS3::new();
        let dir = TestDir::new("cancel");
        let core = device(&dir.path(), &s3);
        let (_, files) = import_file(&core, "letter.txt", b"cancel fixture");
        let first = core.borrow().shelf_backup_begin().unwrap();
        core.borrow().shelf_backup_put_vault_part(0).unwrap();
        let root = format!("{}backups/{}/", core.borrow().own_root().unwrap(), first.id);
        assert!(s3.keys(&root).iter().any(|k| k.starts_with(&root)));
        s3.set_fail(true);
        assert!(core.borrow().shelf_backup_cancel().is_err());
        assert!(core.borrow().shelf_backup_job().unwrap().is_some());
        s3.set_fail(false);
        core.borrow().shelf_backup_cancel().unwrap();
        assert!(core.borrow().shelf_backup_job().unwrap().is_none());
        assert_eq!(s3.keys(&root), Vec::<String>::new());
        assert_eq!(
            core.borrow().shelf_backup_list().unwrap(),
            Vec::<BackupInfo>::new()
        );

        // Cancellation never removes a completed backup: after a fresh job is
        // finished its manifest is visible and there is no active job to cancel.
        let done = publish_backup(&core, &files);
        assert!(core.borrow().shelf_backup_cancel().is_err());
        assert_eq!(core.borrow().shelf_backup_list().unwrap()[0].id, done.id);
    }

    #[test]
    fn sweeping_removes_only_expired_incomplete_prefixes() {
        let s3 = MemS3::new();
        let dir = TestDir::new("backup-sweep");
        let core = device(&dir.path(), &s3);
        let (_, files) = import_file(&core, "letter.txt", b"backup sweep fixture");
        let done = publish_backup(&core, &files);
        let root = format!("{}backups/", core.borrow().own_root().unwrap());
        let uuid = "6a5d3e47-5761-40c3-844c-54856af65714";
        let old = format!("b20251226000000000000-{uuid}");
        let recent_at = (time::OffsetDateTime::now_utc() - time::Duration::hours(1))
            .format(&Rfc3339)
            .unwrap();
        let recent_stamp: String = crate::shelf_own::stamp(&recent_at)
            .chars()
            .take(20)
            .collect();
        let recent = format!("b{recent_stamp}-{uuid}");
        let foreign = format!("{root}not-a-backup/vault/00000000");
        {
            let mut objects = s3.map.lock().unwrap();
            objects.insert(
                format!("{root}{old}/vault/00000000"),
                b"old garbage".to_vec(),
            );
            objects.insert(
                format!("{root}{old}/files/a.chunk/00000000"),
                b"old garbage".to_vec(),
            );
            objects.insert(
                format!("{root}{recent}/vault/00000000"),
                b"recent garbage".to_vec(),
            );
            objects.insert(foreign.clone(), b"foreign".to_vec());
        }

        // An uncertain or interrupted attempt leaves the same idempotent
        // cleanup work for the next run instead of a separate repair state.
        s3.set_fail(true);
        assert!(core.borrow().shelf_backup_sweep().is_err());
        assert_eq!(s3.keys(&format!("{root}{old}/")).len(), 2);
        s3.set_fail(false);

        assert_eq!(core.borrow().shelf_backup_sweep().unwrap(), 1);
        assert!(
            s3.get(&format!("{root}{old}/vault/00000000"), None)
                .is_err()
        );
        assert!(
            s3.get(&format!("{root}{old}/files/a.chunk/00000000"), None)
                .is_err()
        );
        assert_eq!(
            s3.get(&format!("{root}{recent}/vault/00000000"), None)
                .unwrap(),
            b"recent garbage"
        );
        assert_eq!(s3.get(&foreign, None).unwrap(), b"foreign");
        assert!(s3.get(&format!("{root}{}/manifest", done.id), None).is_ok());
        assert_eq!(core.borrow().shelf_backup_list().unwrap()[0].id, done.id);
        assert_eq!(core.borrow().shelf_backup_sweep().unwrap(), 0);
    }

    #[test]
    fn sweeping_never_removes_the_active_local_job_prefix() {
        let s3 = MemS3::new();
        let dir = TestDir::new("backup-sweep-active");
        let core = device(&dir.path(), &s3);
        let job = core.borrow().shelf_backup_begin().unwrap();
        let old = "b20251226000000000000-6a5d3e47-5761-40c3-844c-54856af65714";
        core.borrow()
            .db()
            .conn
            .execute(
                "UPDATE shelf_backup_jobs SET id = ?2 WHERE id = ?1",
                params![job.id, old],
            )
            .unwrap();
        let root = format!("{}backups/{old}/", core.borrow().own_root().unwrap());
        let key = format!("{root}vault/00000000");
        s3.put(&key, b"active job bytes").unwrap();

        assert_eq!(core.borrow().shelf_backup_sweep().unwrap(), 0);
        assert_eq!(s3.get(&key, None).unwrap(), b"active job bytes");
    }

    #[test]
    fn an_active_backup_blocks_empty_vault_key_adoption() {
        let s3 = MemS3::new();
        let dir = TestDir::new("adoption-busy");
        let core = device(&dir.path(), &s3);
        let job = core.borrow().shelf_backup_begin().unwrap();
        let other_dir = TestDir::new("adoption-source");
        let other = device(&other_dir.path(), &MemS3::new());
        let code_text = other.shelf_recovery_code().unwrap();
        assert_eq!(
            code(core.shelf_adopt_recovery_code(&code_text).unwrap_err()),
            "busy"
        );
        assert_eq!(
            core.borrow().shelf_backup_job().unwrap().unwrap().id,
            job.id
        );
        core.borrow().shelf_backup_cancel().unwrap();
        core.shelf_adopt_recovery_code(&code_text).unwrap();
        assert!(core.borrow().shelf_backup_job().unwrap().is_none());
    }

    #[test]
    fn an_active_backup_defers_recompaction() {
        let s3 = MemS3::new();
        let dir = TestDir::new("recompaction-busy");
        let core = device(&dir.path(), &s3);
        let (_item, files) = import_file(
            &core,
            "book.txt",
            b"compressible text ".repeat(20_000).as_slice(),
        );
        core.borrow().shelf_backup_begin().unwrap();
        assert_eq!(
            core.shelf_recompact_due(true, true, crate::shelf::RECOMPACT_IDLE_SECS)
                .unwrap(),
            Vec::<String>::new()
        );
        let (name, bytes) = files.iter().next().unwrap();
        assert_eq!(
            code(core.shelf_recompact_chunk(name, bytes).unwrap_err()),
            "busy"
        );
        assert_eq!(code(core.shelf_recompact_kept(name).unwrap_err()), "busy");
        core.borrow().shelf_backup_cancel().unwrap();
        assert!(
            core.shelf_recompact_due(true, true, crate::shelf::RECOMPACT_IDLE_SECS)
                .unwrap()
                .contains(name)
        );
    }

    #[test]
    fn an_active_backup_defers_final_file_deletion() {
        let s3 = MemS3::new();
        let dir = TestDir::new("deletion-busy");
        let core = device(&dir.path(), &s3);
        let (item, _files) = import_file(&core, "gone.txt", b"gone".as_slice());
        core.shelf_delete(&item.id).unwrap();
        core.borrow().shelf_backup_begin().unwrap();
        assert_eq!(
            code(core.shelf_delete_forever(&item.id).unwrap_err()),
            "busy"
        );
        assert_eq!(code(core.shelf_sweep().unwrap_err()), "busy");
        core.borrow().shelf_backup_cancel().unwrap();
        assert_ne!(
            core.shelf_delete_forever(&item.id).unwrap(),
            Vec::<String>::new()
        );
    }

    #[test]
    fn rotating_object_storage_credentials_does_not_change_a_backup() {
        let dir = TestDir::new("credential-rotation");
        let s3 = MemS3::new();
        let core = device(&dir.path(), &s3);
        let text = b"credential rotation keeps one backup";
        let (_item, files) = import_file(&core, "note.txt", text);
        let job = core.borrow().shelf_backup_begin().unwrap();
        core.borrow().shelf_backup_put_vault_part(0).unwrap();
        core.shelf_own_set(
            "https://minio.example.com",
            "vault",
            "",
            "",
            "backup-key-id",
            "backup-secret-rotated",
            false,
        )
        .unwrap();
        // The real adapter is rebuilt after reconfiguration; the test keeps
        // the same in-memory object store while exercising the new config.
        core.borrow().set_own_s3(s3.clone());
        let (name, bytes) = files.iter().next().unwrap();
        core.borrow()
            .shelf_backup_put_file_part(name, 0, 1, bytes)
            .unwrap();
        let info = core.borrow().shelf_backup_finish().unwrap();
        assert_eq!(info.id, job.id);
        assert_eq!(core.borrow().shelf_backup_list().unwrap().len(), 1);
    }

    #[test]
    fn changing_object_storage_location_during_a_backup_fails_closed() {
        let dir = TestDir::new("site-change");
        let s3 = MemS3::new();
        let core = device(&dir.path(), &s3);
        let text = b"object storage must not split a backup";
        let (_item, files) = import_file(&core, "note.txt", text);
        let job = core.borrow().shelf_backup_begin().unwrap();
        core.borrow().shelf_backup_put_vault_part(0).unwrap();
        core.shelf_own_set(
            "https://minio.example.com",
            "other-bucket",
            "",
            "",
            "backup-key-id",
            "backup-secret",
            false,
        )
        .unwrap();
        let (name, bytes) = files.iter().next().unwrap();
        let err = core
            .borrow()
            .shelf_backup_put_file_part(name, 0, 1, bytes)
            .unwrap_err();
        assert_eq!(code(err), "backup_changed");
        assert_eq!(
            core.borrow().shelf_backup_job().unwrap().unwrap().id,
            job.id
        );
        let cancel = core.borrow().shelf_backup_cancel().unwrap_err();
        assert_eq!(code(cancel), "backup_changed");
        core.shelf_own_set(
            "https://minio.example.com",
            "vault",
            "",
            "",
            "backup-key-id",
            "backup-secret",
            false,
        )
        .unwrap();
        core.borrow().set_own_s3(s3.clone());
        core.borrow().shelf_backup_cancel().unwrap();
        assert!(core.borrow().shelf_backup_job().unwrap().is_none());
    }

    #[test]
    fn corrupt_parts_and_wrong_keys_fail_closed() {
        let s3 = MemS3::new();
        let dir = TestDir::new("corrupt");
        let core = device(&dir.path(), &s3);
        let (_, files) = import_file(&core, "letter.txt", b"corruption fixture");
        let info = publish_backup(&core, &files);
        let manifest = core.borrow().shelf_backup_manifest(&info.id).unwrap();
        let mut bad_time = manifest.clone();
        bad_time.created_at = "not-a-time".into();
        assert!(validate_manifest(&bad_time).is_err());
        bad_time.created_at = "2026-12-27T13:00:00-05:00".into();
        assert!(validate_manifest(&bad_time).is_err());
        let object = manifest.files[0].parts[0].object.clone();
        let key = format!(
            "{}backups/{}/{object}",
            core.borrow().own_root().unwrap(),
            info.id
        );
        core.borrow().shelf_backup_part(&info.id, &object).unwrap();
        s3.corrupt(&key);
        assert_eq!(
            code(
                core.borrow()
                    .shelf_backup_part(&info.id, &object)
                    .unwrap_err()
            ),
            "unreadable"
        );

        let manifest_key = format!(
            "{}backups/{}/manifest",
            core.borrow().own_root().unwrap(),
            info.id
        );
        let sealed = s3.get(&manifest_key, None).unwrap();
        assert!(
            open_manifest(&crate::shelf_crypt::SecretKey::from_bytes([8; 32]), &sealed).is_err()
        );
        let mut corrupted = sealed;
        let last = corrupted.len() - 1;
        corrupted[last] ^= 1;
        assert!(
            open_manifest(&crate::shelf_crypt::SecretKey::from_bytes(LIB), &corrupted).is_err()
        );
    }

    /// The live provider check the in-memory fake cannot prove: `SigV4`,
    /// list paging, range-capable object reads, exact object bytes and a
    /// wrong-secret refusal against a real S3-shaped server. Create its
    /// bucket first, then run:
    /// `DUTIVA_OWN_E2E=http://127.0.0.1:9100,bucket,key,secret cargo test
    /// -p dutiva-core --features shelf_own live_backup_round_trip -- --ignored`.
    /// Set `DUTIVA_OWN_REGION` when the provider is not the client's
    /// `us-east-1` default.
    #[test]
    #[ignore = "needs a live S3 server; DUTIVA_OWN_E2E=url,bucket,key,secret"]
    fn live_backup_round_trip() {
        let cfg = std::env::var("DUTIVA_OWN_E2E").expect("url,bucket,key,secret");
        let mut parts = cfg.splitn(4, ',');
        let (url, bucket, key_id, secret) = (
            parts.next().unwrap(),
            parts.next().unwrap(),
            parts.next().unwrap(),
            parts.next().unwrap(),
        );
        let dir = TestDir::new("live");
        let core = LibraryCore::open(&dir.path(), &[1; 32], &LIB).unwrap();
        let region = std::env::var("DUTIVA_OWN_REGION").unwrap_or_default();
        core.shelf_own_set(url, bucket, "live-backup", &region, key_id, secret, false)
            .unwrap();
        core.shelf_own_test().unwrap();

        let (_item, files) = import_file(&core, "provider.txt", b"live provider backup fixture");
        let info = publish_backup(&core, &files);
        let reader = LibraryCore::open_backup_reader(&LIB).unwrap();
        reader
            .shelf_own_set(url, bucket, "live-backup", &region, key_id, secret, false)
            .unwrap();
        assert!(
            reader
                .shelf_backup_list()
                .unwrap()
                .iter()
                .any(|found| found.id == info.id)
        );
        let manifest = reader.borrow().shelf_backup_manifest(&info.id).unwrap();
        let restored_vault = reader
            .borrow()
            .shelf_backup_restore_vault(&info.id)
            .unwrap();
        assert_ne!(restored_vault.len(), 0);
        for file in &manifest.files {
            for index in 0..file.parts.len() {
                let bytes = reader
                    .borrow()
                    .shelf_backup_restore_file_part(
                        &info.id,
                        &file.name,
                        u32::try_from(index).unwrap(),
                    )
                    .unwrap();
                reader
                    .borrow()
                    .shelf_backup_validate_file_part(
                        &info.id,
                        &file.name,
                        u32::try_from(index).unwrap(),
                        &bytes,
                    )
                    .unwrap();
            }
        }

        let root = core.borrow().own_root().unwrap();
        let s3 = core.borrow().own_s3().unwrap();
        let old_incomplete = "b20000101000000000000-00000000-0000-4000-8000-000000000000";
        let old_complete = "b20000101000000000001-00000000-0000-4000-8000-000000000000";
        let incomplete_prefix = format!("{root}backups/{old_incomplete}/");
        let complete_prefix = format!("{root}backups/{old_complete}/");
        s3.put(&format!("{incomplete_prefix}vault/00000000"), b"garbage")
            .unwrap();
        s3.put(&format!("{complete_prefix}vault/00000000"), b"kept")
            .unwrap();
        s3.put(&format!("{complete_prefix}manifest"), b"kept")
            .unwrap();
        assert_eq!(core.shelf_backup_sweep().unwrap(), 1);
        assert_eq!(s3.list(&incomplete_prefix).unwrap(), Vec::<String>::new());
        assert_eq!(
            s3.list(&complete_prefix).unwrap(),
            vec![
                format!("{complete_prefix}manifest"),
                format!("{complete_prefix}vault/00000000"),
            ]
        );

        reader
            .shelf_own_set(url, bucket, "live-backup", &region, key_id, "wrong", false)
            .unwrap();
        let err = reader.shelf_backup_list().unwrap_err();
        assert!(matches!(err, CoreError::Rejected(refusal) if refusal == "wrong_key"));
    }

    fn code(err: CoreError) -> String {
        match err {
            CoreError::InvalidShelf(code) => code,
            other => panic!("unexpected error: {other:?}"),
        }
    }

    #[test]
    fn the_manifest_golden_vector_opens_and_tampering_fails_closed() {
        const GOLDEN: &str = concat!(
            "444c42312eaed09c0ba9210ad05d3da4ad6692ddbee325ec4290696ee7589613773c9807efbda64ab509f1dd7be4acb9",
            "b71c9db0a6e4629926f3808dcbbce33b80973eedebaec693302973932e69ced99d8e5ec469be03c377081fe478528ce4",
            "249f873faaebb0fbb9bc4e0bc9575bd413bd6bbe88c2dde3393f0e4a4ec9402b3ca91abeb84fc4fe00220a64d49b0bbb",
            "2a5b11a815be976356c1cb1a476e7af3410a6b6fa71f68c197d8d3dd0f665aa34115a8b1d55f4554b26213c9e84ad1c4",
            "086850fc61d4140865c5092b27e8c3d87dd70ef7cc57752d846d142a6bfaac6c3dcfdb38b47760323899d952a6b3bb0d",
            "e16a4f3b61328ef89a4f9311f817776d5fcfc225a4de620c0dd0daa3cdc454416b63736818b87c1b8e60347afd5537ab",
            "813751daca083b180fa3b09c94b330f8e5e1b2082432b78fe97c9341981837f6b37c3345cc7b831c4d01de78eda5b6d9",
            "55f41b3c49c56fe4ff57bb8c9312c644c3053b7e785dfdf45c24f11756ea8246cc66d5b2978bc4b3c16eb33e129f7472",
            "843dc37d13f8082db1fd036d7dae079139782e032c2c763f49f4565c30ef5e8f8cd338e4fa6d9cf4eb4dd5f41de00422",
            "be22e515c89bbef4262f7b3398d8dad59f0f2c09a35f1f5e9ccfeb42e7b4d52b598c3c86bbaf822241e23c9ca4f22ca4",
            "5799cb18bd8e292e1c779e062d7d14f473d1f5a2eeeed089014191633ffd5e3606a287904040059460fc6cbd86f428c8",
            "3af3d41c70b97055168a474a78863534873494d3476f5402032a709391118ade432997cd982c4d2ceb4bf036b93dc847",
            "997ab8d74750974547d0c4e4310c902e03a60dc610ba22979909816c81a88044b8176b88aa59598139949a9286a369e7",
            "a8606596489ef6c8a85be6fd1c1a6c2b3215a46b293482bdf22518bb7b39b6fde48394fafbd81f54692da86ef8c9d5db",
            "36ae75e35e4e949aa640adea2216c98ee1896a7e577a8fe1f4",
        );
        let bytes = crate::shelf::unhex(GOLDEN).unwrap();
        let key = crate::shelf_crypt::SecretKey::from_bytes([9u8; 32]);
        let manifest = open_manifest(&key, &bytes).unwrap();
        assert_eq!(manifest.created_at, "2026-12-27T00:00:00Z");
        assert_eq!(manifest.scrubbed, SCRUBBED.map(str::to_owned));
        assert_eq!(manifest.vault.len, 123);
        assert_eq!(manifest.vault.parts.len(), 1);
        assert_eq!(manifest.files.len(), 1);
        assert_eq!(manifest.files[0].name, format!("{}.chunk", "b".repeat(64)));
        assert!(
            open_manifest(
                &crate::shelf_crypt::SecretKey::from_bytes([8u8; 32]),
                &bytes
            )
            .is_err()
        );
        let mut tampered = bytes.clone();
        let last = tampered.len() - 1;
        tampered[last] ^= 1;
        assert!(open_manifest(&key, &tampered).is_err());
        let mut unknown = manifest.clone();
        unknown.v = 2;
        assert!(validate_manifest(&unknown).is_err());
    }
}
