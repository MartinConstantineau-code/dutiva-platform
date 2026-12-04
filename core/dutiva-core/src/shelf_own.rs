//! The `own` place (ADR-0028, decision 14): a third place an item can be
//! kept, beside `device` and `synced` — an S3-compatible server the
//! person runs. Still end-to-end encrypted: what lands there is the same
//! `shelf@2` sealed chunks, a sealed manifest inside each item's sealed
//! record, and sealed collection records, so a stolen disk or a careless
//! host reveals nothing.
//!
//! Layout under `{person prefix}libraries/<library>/` (`<library>` is
//! `BLAKE3` of the library key — any device holding the key computes the
//! same one, and it names nothing readable):
//!
//! - `chunks/<chunk id>.chunk` — a `shelf@2` sealed chunk, the file name
//!   the app already knows. A `shelf@1` item is refused the `own` place
//!   (`not_supported`); `shelf_fetch` still reads a `.shelf` piece from
//!   `files/<item>.shelf` should one exist there;
//! - `items/<item>/rec-<stamp>` — the item's sealed record: every column
//!   `shelf_items` and `shelf_text` hold, its sealed manifest, its chunk
//!   list and its collections. `<stamp>` is its `updated_at`, so a second
//!   device lists keys and reads only what is newer;
//! - `items/<item>/tomb-<stamp>` — a forget: the record is gone and the
//!   tomb carries when. Kept 30 days, then the sweep removes it — a
//!   device away longer that still holds the item simply re-uploads it,
//!   which is what "kept on that device" means;
//! - `colls/<collection>/rec-<stamp>` and `…/tomb-<stamp>` — the same
//!   two keys for a collection.
//!
//! Merge is the domain's own rule, last writer wins on `updated_at`:
//! a device pushes a record when its row is newer than what it last
//! mirrored (`shelf_own_items`), and pulls a record whose key is newer
//! than its row. Deletes propagate by the tomb, newer than the record.
//! No Dutiva account is involved at any point.

use std::sync::Arc;

use chacha20poly1305::KeyInit;
use chacha20poly1305::aead::{Aead, Payload};
use chacha20poly1305::{Key, XChaCha20Poly1305, XNonce};
use rusqlite::params;
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;

use crate::Core;
use crate::error::{CoreError, Result};
use crate::shelf::lock;
use crate::shelf_crypt::SecretKey;
use crate::shelf_s3::{HttpS3, S3};

/// Meta keys for the person's own storage: the secret stays in the
/// encrypted store (the vault) and is never read back — `has_key` is
/// what the app sees, as `own_voice` does.
const META_URL: &str = "own_url";
const META_BUCKET: &str = "own_bucket";
const META_PREFIX: &str = "own_prefix";
const META_REGION: &str = "own_region";
const META_KEY: &str = "own_key_id";
const META_SECRET: &str = "own_secret";
const META_PLACE: &str = "own_place_default";

/// The person's own storage, as the settings screen shows it: everything
/// but the secret, which `has_key` reports.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct OwnSite {
    /// The endpoint as typed (`https://…`, or `http://` a private address).
    pub url: String,
    /// The bucket.
    pub bucket: String,
    /// The key prefix the person chose, or the default.
    pub prefix: String,
    /// The signing region (`us-east-1` for `MinIO` and Garage).
    pub region: String,
    /// The access key id (the secret half is never read back).
    pub key_id: String,
    /// A secret is kept.
    pub has_key: bool,
    /// New items go to `own` by default.
    pub by_default: bool,
}

/// What [`Core::shelf_own_sync`] did.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct OwnSync {
    /// Item or collection records written to the server.
    pub pushed: u32,
    /// Records pulled and applied.
    pub pulled: u32,
    /// Remote objects removed (forgets and swept chunks).
    pub removed: u32,
}

/// A chunk file the app hands [`Core::shelf_own_put`] to send.
pub(crate) const OWN_CHUNK_DIR: &str = "chunks";

/// The sealed item record: `v` pins the shape.
#[derive(Serialize, Deserialize)]
struct ItemRecord {
    v: u8,
    id: String,
    kind: String,
    mime: String,
    playable: bool,
    title: String,
    file_name: String,
    size: u64,
    format: u8,
    transform: i64,
    header: String,
    wrapped_key: String,
    manifest: Option<String>,
    thumbnail: Option<String>,
    tags: String,
    notes: String,
    author: Option<String>,
    pages: Option<u32>,
    locator: Option<String>,
    fraction: Option<f64>,
    left_at: Option<String>,
    added_at: String,
    updated_at: String,
    deleted_at: Option<String>,
    /// `shelf_text`: title, meta (author) and body.
    text_title: String,
    text_meta: String,
    text_body: String,
    /// `(chunk id hex, sealed len)` in manifest order.
    chunks: Vec<(String, u32)>,
    /// Collection ids this item is in.
    colls: Vec<String>,
}

#[derive(Serialize, Deserialize)]
struct CollRecord {
    v: u8,
    id: String,
    name: String,
    created_at: String,
    updated_at: String,
}

impl Core {
    /// The person's own storage, if set up.
    ///
    /// # Errors
    /// A store failure.
    pub fn shelf_own(&self) -> Result<Option<OwnSite>> {
        self.library().shelf_own()
    }

    /// Sets up (or replaces) the person's own storage: the endpoint —
    /// `https`, or `http` at a private address only — the bucket, a key
    /// prefix for its folder, the signing region (`""` for the usual
    /// `us-east-1`), the access key pair and whether new items go there
    /// by default. The endpoint and keys are checked by the rules in
    /// [`crate::shelf_s3`]; the secret is kept in the vault and never
    /// read back.
    ///
    /// # Errors
    /// `Rejected`: `bad_address`, `not_private`, `empty_key`.
    /// `InvalidShelf`: `not_library`. A store failure.
    #[allow(clippy::too_many_arguments)] // a site's fields, set as one
    pub fn shelf_own_set(
        &self,
        url: &str,
        bucket: &str,
        prefix: &str,
        region: &str,
        key_id: &str,
        secret: &str,
        by_default: bool,
    ) -> Result<OwnSite> {
        self.library()
            .shelf_own_set(url, bucket, prefix, region, key_id, secret, by_default)
    }

    /// "Test the connection": lists the bucket's first key. A refused
    /// call carries the plain code the app words (`wrong_key`,
    /// `no_bucket`, `Offline` for "can't reach it").
    ///
    /// # Errors
    /// `Rejected` `not_set` when there is nothing to test; the `S3`
    /// error contract otherwise.
    pub fn shelf_own_test(&self) -> Result<()> {
        self.library().shelf_own_test()
    }

    /// Forgets the person's own storage (the secret included). Items
    /// stay where they are; nothing is removed from the server.
    ///
    /// # Errors
    /// A store failure.
    pub fn shelf_own_clear(&self) -> Result<()> {
        self.library().shelf_own_clear()
    }

    /// The chunk files whose sealed bytes the app should hand to
    /// [`Core::shelf_own_put`]: every chunk an `own` item's manifest
    /// names that the server isn't known to hold yet.
    ///
    /// # Errors
    /// A store failure.
    pub fn shelf_own_uploads(&self) -> Result<Vec<String>> {
        self.library().shelf_own_uploads()
    }

    /// Sends one chunk file to the person's server (the bytes the app
    /// read from its own copy) and marks it held there.
    ///
    /// # Errors
    /// `Rejected` `not_set`, `bad_name`; the `S3` error contract.
    pub fn shelf_own_put(&self, name: &str, bytes: &[u8]) -> Result<()> {
        self.library().shelf_own_put(name, bytes)
    }

    /// Reads one piece of an `own` item: the sealed bytes fetched from
    /// the person's server, opened to the plaintext. For a `shelf@2`
    /// piece it is the whole chunk object; for a `shelf@1` item, the
    /// byte range of its `.shelf` object.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found`, `not_own`. `Rejected` `not_found`
    /// when the object is gone; the `S3` error contract otherwise.
    pub fn shelf_fetch(&self, id: &str, index: u32) -> Result<Vec<u8>> {
        self.library().shelf_fetch(id, index)
    }

    /// The `own` half of sync: pushes queued forgets, changed records
    /// and collection records; pulls what other devices changed; then
    /// sweeps remote chunks no manifest of the library references —
    /// which is only safe once every record is mirrored here, which the
    /// pull just did.
    ///
    /// # Errors
    /// The `S3` error contract; `InvalidShelf` `not_library`; a store
    /// failure. A record that won't open is skipped, not fatal.
    pub fn shelf_own_sync(&self) -> Result<OwnSync> {
        self.library().shelf_own_sync()
    }

    // ── internals ───────────────────────────────────────────────────

    /// Installs the test's object-store fake.
    #[cfg(test)]
    pub(crate) fn set_own_s3(&self, s3: Arc<dyn S3>) {
        self.library().set_own_s3(s3);
    }
}

impl crate::shelf::LibraryCoreRef<'_> {
    pub(crate) fn shelf_own(&self) -> Result<Option<OwnSite>> {
        self.shelf_product()?;
        let db = self.db();
        let get = |k: &str| db.meta_get(k);
        let Some(url) = get(META_URL)? else {
            return Ok(None);
        };
        Ok(Some(OwnSite {
            url,
            bucket: get(META_BUCKET)?.unwrap_or_default(),
            prefix: get(META_PREFIX)?.unwrap_or_default(),
            region: get(META_REGION)?.unwrap_or_else(|| "us-east-1".into()),
            key_id: get(META_KEY)?.unwrap_or_default(),
            has_key: get(META_SECRET)?.is_some_and(|s| !s.is_empty()),
            by_default: get(META_PLACE)?.as_deref() == Some("1"),
        }))
    }

    #[allow(clippy::too_many_arguments)] // a site's fields, set as one
    pub(crate) fn shelf_own_set(
        &self,
        url: &str,
        bucket: &str,
        prefix: &str,
        region: &str,
        key_id: &str,
        secret: &str,
        by_default: bool,
    ) -> Result<OwnSite> {
        self.shelf_product()?;
        // The one check of the location rules and the pair: `HttpS3`
        // refuses bad and public-`http` addresses and an empty key.
        HttpS3::new(url, bucket, region, key_id, secret)?;
        let prefix = prefix.trim().trim_matches('/').to_owned();
        {
            let db = self.db();
            for (k, v) in [
                (META_URL, url.trim()),
                (META_BUCKET, bucket.trim()),
                (META_PREFIX, prefix.as_str()),
                (META_REGION, region.trim()),
                (META_KEY, key_id.trim()),
                (META_SECRET, secret),
                (META_PLACE, if by_default { "1" } else { "" }),
            ] {
                db.meta_set(k, Some(v))?;
            }
        }
        // A new site: the mirror and any queued tombs are for the old one.
        self.db()
            .conn
            .execute_batch("DELETE FROM shelf_own_items; DELETE FROM shelf_own_tombs;")?;
        *lock(&self.shelf.own_s3) = None;
        self.shelf_own()?.ok_or_else(|| invalid("not_library"))
    }

    pub(crate) fn shelf_own_test(&self) -> Result<()> {
        self.shelf_product()?;
        self.own_s3()?.check()
    }

    pub(crate) fn shelf_own_clear(&self) -> Result<()> {
        self.shelf_product()?;
        let db = self.db();
        for k in [
            META_URL,
            META_BUCKET,
            META_PREFIX,
            META_REGION,
            META_KEY,
            META_SECRET,
            META_PLACE,
        ] {
            db.meta_set(k, None)?;
        }
        db.conn.execute_batch(
            "DELETE FROM shelf_own_items; DELETE FROM shelf_own_tombs; \
             UPDATE shelf_chunks SET remote = 0;",
        )?;
        *lock(&self.shelf.own_s3) = None;
        Ok(())
    }

    pub(crate) fn own_default_place(&self) -> bool {
        self.db().meta_get(META_PLACE).ok().flatten().as_deref() == Some("1")
    }

    pub(crate) fn shelf_own_uploads(&self) -> Result<Vec<String>> {
        self.shelf_product()?;
        // The chunks `own` items reference, minus the ones already held
        // remotely (`remote = 1`). A chunk a `device` item alone uses is
        // not here.
        let ids: Vec<String> = {
            let db = self.db();
            let mut stmt = db
                .conn
                .prepare("SELECT id FROM shelf_items WHERE place = 'own' AND format = 2")?;
            stmt.query_map([], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        let mut wanted = std::collections::HashSet::new();
        for id in ids {
            if let Ok(m) = self.manifest(&id) {
                wanted.extend(m.chunks.iter().map(|c| c.0));
            }
        }
        let db = self.db();
        let mut stmt = db
            .conn
            .prepare("SELECT id FROM shelf_chunks WHERE remote = 0")?;
        let mut out = Vec::new();
        for id in stmt.query_map([], |r| r.get::<_, Vec<u8>>(0))? {
            if let Ok(id) = <crate::shelf::ChunkId>::try_from(id?.as_slice())
                && wanted.contains(&id)
            {
                out.push(crate::shelf::chunk_file(&id));
            }
        }
        Ok(out)
    }

    pub(crate) fn shelf_own_put(&self, name: &str, bytes: &[u8]) -> Result<()> {
        self.shelf_product()?;
        let id = name
            .strip_suffix(".chunk")
            .and_then(crate::shelf::unhex)
            .ok_or_else(|| invalid("bad_name"))?;
        self.own_s3()?
            .put(&self.own_key(OWN_CHUNK_DIR, name), bytes)?;
        self.db().conn.execute(
            "UPDATE shelf_chunks SET remote = 1 WHERE id = ?1",
            params![id],
        )?;
        Ok(())
    }

    pub(crate) fn shelf_fetch(&self, id: &str, index: u32) -> Result<Vec<u8>> {
        self.shelf_product()?;
        let place: String = self
            .db()
            .conn
            .query_row("SELECT place FROM shelf_items WHERE id = ?1", [id], |r| {
                r.get(0)
            })
            .map_err(|_| invalid("not_found"))?;
        if place != "own" {
            return Err(invalid("not_own"));
        }
        let piece = self
            .shelf_pieces(id)?
            .into_iter()
            .nth(usize::try_from(index).unwrap_or(usize::MAX))
            .ok_or_else(|| invalid("not_found"))?;
        let (key, from) = if piece.file.strip_suffix(".chunk").is_some() {
            (self.own_key(OWN_CHUNK_DIR, &piece.file), None)
        } else {
            (self.own_key("files", &piece.file), Some(piece.offset))
        };
        let sealed = self.own_s3()?.get(&key, from)?;
        let sealed = if piece.length == 0 {
            sealed
        } else {
            sealed[..usize::try_from(piece.length).unwrap_or(sealed.len())].to_vec()
        };
        self.shelf_open_piece(id, index, &sealed)
    }

    pub(crate) fn shelf_own_sync(&self) -> Result<OwnSync> {
        self.shelf_product()?;
        let s3 = self.own_s3()?;
        let mut sync = OwnSync::default();
        sync.removed += self.own_push_tombs(&*s3)?;
        sync.pushed += self.own_push_items(&*s3)?;
        self.own_pull(&*s3, &mut sync)?;
        sync.removed += self.own_sweep(&*s3)?;
        Ok(sync)
    }

    // ── internals ───────────────────────────────────────────────────

    pub(crate) fn own_s3(&self) -> Result<Arc<dyn S3>> {
        if let Some(s3) = lock(&self.shelf.own_s3).clone() {
            return Ok(s3);
        }
        let db = self.db();
        let get = |k: &str| db.meta_get(k).ok().flatten().unwrap_or_default();
        let url = get(META_URL);
        if url.is_empty() {
            return Err(crate::error::CoreError::Rejected("not_set".into()));
        }
        let s3: Arc<dyn S3> = Arc::new(HttpS3::new(
            &url,
            &get(META_BUCKET),
            &get(META_REGION),
            &get(META_KEY),
            &get(META_SECRET),
        )?);
        *lock(&self.shelf.own_s3) = Some(s3.clone());
        Ok(s3)
    }

    fn own_root(&self) -> Result<String> {
        let lib = crate::shelf::hex(&blake3::hash(self.library_key()?.expose()).as_bytes()[..16]);
        let prefix = self.db().meta_get(META_PREFIX)?.unwrap_or_default();
        let prefix = if prefix.is_empty() {
            String::new()
        } else {
            format!("{prefix}/")
        };
        Ok(format!("{prefix}libraries/{lib}/"))
    }

    fn own_key(&self, dir: &str, name: &str) -> String {
        format!("{}{}/{}", self.own_root().unwrap_or_default(), dir, name)
    }

    fn own_push_tombs(&self, s3: &dyn S3) -> Result<u32> {
        let tombs: Vec<(String, String)> = {
            let db = self.db();
            let mut stmt = db.conn.prepare("SELECT id, at FROM shelf_own_tombs")?;
            stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?
                .collect::<rusqlite::Result<_>>()?
        };
        let mut removed = 0;
        for (id, at) in tombs {
            let (dir, bare) = id
                .strip_prefix("coll:")
                .map_or(("items", id.as_str()), |b| ("colls", b));
            let root = self.own_root()?;
            for key in s3.list(&format!("{root}{dir}/{bare}/"))? {
                s3.delete(&key)?;
                removed += 1;
            }
            s3.put(
                &format!("{root}{dir}/{bare}/tomb-{}", stamp(&at)),
                &seal(&self.library_key()?, "shelf@own tomb", at.as_bytes())?,
            )?;
            let db = self.db();
            db.conn
                .execute("DELETE FROM shelf_own_tombs WHERE id = ?1", [&id])?;
            db.conn
                .execute("DELETE FROM shelf_own_items WHERE id = ?1", [&id])?;
        }
        Ok(removed)
    }

    fn own_push_items(&self, s3: &dyn S3) -> Result<u32> {
        let due: Vec<(String, String)> = {
            let db = self.db();
            let mut stmt = db.conn.prepare(
                "SELECT i.id, i.updated_at FROM shelf_items i \
                 LEFT JOIN shelf_own_items m ON m.id = i.id \
                 WHERE i.place = 'own' AND (m.at IS NULL OR m.at < i.updated_at)",
            )?;
            stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?
                .collect::<rusqlite::Result<_>>()?
        };
        let mut pushed = 0;
        for (id, at) in due {
            let record = self.own_item_record(&id)?;
            s3.put(
                &format!("{}items/{}/rec-{}", self.own_root()?, id, stamp(&at)),
                &seal(
                    &self.library_key()?,
                    "shelf@own item",
                    serde_json::to_string(&record)?.as_bytes(),
                )?,
            )?;
            self.db().conn.execute(
                "INSERT OR REPLACE INTO shelf_own_items (id, at) VALUES (?1, ?2)",
                params![id, at],
            )?;
            pushed += 1;
        }
        pushed += self.own_push_colls(s3)?;
        Ok(pushed)
    }

    fn own_item_record(&self, id: &str) -> Result<ItemRecord> {
        // Manifest first: `db` is a mutex and `manifest` locks it too.
        let chunks: Vec<(String, u32)> = self.manifest(id).ok().map_or_default(|m| {
            m.chunks
                .iter()
                .map(|(id, len)| (crate::shelf::hex(id), *len))
                .collect()
        });
        let db = self.db();
        let r = db
            .conn
            .query_row(
                "SELECT kind, mime, playable, title, file_name, size, format, transform, header, \
             wrapped_key, manifest, thumbnail, tags, notes, author, pages, locator, fraction, \
             left_at, added_at, updated_at, deleted_at FROM shelf_items WHERE id = ?1",
                [id],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, i64>(2)?,
                        r.get::<_, String>(3)?,
                        r.get::<_, String>(4)?,
                        r.get::<_, i64>(5)?,
                        r.get::<_, i64>(6)?,
                        r.get::<_, i64>(7)?,
                        r.get::<_, Vec<u8>>(8)?,
                        r.get::<_, Vec<u8>>(9)?,
                        r.get::<_, Option<Vec<u8>>>(10)?,
                        r.get::<_, Option<Vec<u8>>>(11)?,
                        r.get::<_, String>(12)?,
                        r.get::<_, String>(13)?,
                        r.get::<_, Option<String>>(14)?,
                        r.get::<_, Option<i64>>(15)?,
                        r.get::<_, Option<String>>(16)?,
                        r.get::<_, Option<f64>>(17)?,
                        r.get::<_, Option<String>>(18)?,
                        r.get::<_, String>(19)?,
                        r.get::<_, String>(20)?,
                        r.get::<_, Option<String>>(21)?,
                    ))
                },
            )
            .map_err(|_| invalid("not_found"))?;
        let (title, meta, body): (String, String, String) = db
            .conn
            .query_row(
                "SELECT title, meta, body FROM shelf_text WHERE item_id = ?1",
                [id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .unwrap_or_default();
        let colls: Vec<String> = {
            let mut stmt = db
                .conn
                .prepare("SELECT collection_id FROM shelf_members WHERE item_id = ?1")?;
            stmt.query_map([id], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        Ok(ItemRecord {
            v: 1,
            id: id.to_owned(),
            kind: r.0,
            mime: r.1,
            playable: r.2 != 0,
            title: r.3,
            file_name: r.4,
            size: u64::try_from(r.5).unwrap_or(0),
            format: u8::try_from(r.6).unwrap_or(1),
            transform: r.7,
            header: crate::shelf::hex(&r.8),
            wrapped_key: crate::shelf::hex(&r.9),
            manifest: r.10.as_deref().map(crate::shelf::hex),
            thumbnail: r.11.as_deref().map(crate::shelf::hex),
            tags: r.12,
            notes: r.13,
            author: r.14,
            pages: r.15.and_then(|p| u32::try_from(p).ok()),
            locator: r.16,
            fraction: r.17,
            left_at: r.18,
            added_at: r.19,
            updated_at: r.20,
            deleted_at: r.21,
            text_title: title,
            text_meta: meta,
            text_body: body,
            chunks,
            colls,
        })
    }

    fn own_push_colls(&self, s3: &dyn S3) -> Result<u32> {
        let due: Vec<(String, String)> = {
            let db = self.db();
            let mut stmt = db.conn.prepare(
                "SELECT c.id, c.updated_at FROM shelf_collections c \
                 LEFT JOIN shelf_own_items m ON m.id = 'coll:' || c.id \
                 WHERE c.updated_at != '' AND (m.at IS NULL OR m.at < c.updated_at)",
            )?;
            stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?
                .collect::<rusqlite::Result<_>>()?
        };
        let mut pushed = 0;
        for (id, at) in due {
            let rec: Option<(String, String)> = self
                .db()
                .conn
                .query_row(
                    "SELECT name, created_at FROM shelf_collections WHERE id = ?1",
                    [&id],
                    |r| Ok((r.get(0)?, r.get(1)?)),
                )
                .ok();
            let Some((name, created)) = rec else { continue };
            let record = CollRecord {
                v: 1,
                id: id.clone(),
                name,
                created_at: created,
                updated_at: at.clone(),
            };
            s3.put(
                &format!("{}colls/{}/rec-{}", self.own_root()?, id, stamp(&at)),
                &seal(
                    &self.library_key()?,
                    "shelf@own coll",
                    serde_json::to_string(&record)?.as_bytes(),
                )?,
            )?;
            self.db().conn.execute(
                "INSERT OR REPLACE INTO shelf_own_items (id, at) VALUES (?1, ?2)",
                params![format!("coll:{id}"), at],
            )?;
            pushed += 1;
        }
        Ok(pushed)
    }

    fn own_pull(&self, s3: &dyn S3, sync: &mut OwnSync) -> Result<()> {
        let root = self.own_root()?;
        // Newest key per object id (`<id>/rec-<stamp>` / `tomb-<stamp>`).
        let mut newest: std::collections::BTreeMap<(String, String), (String, String)> =
            std::collections::BTreeMap::new();
        for dir in ["items", "colls"] {
            for key in s3.list(&format!("{root}{dir}/"))? {
                let Some(rest) = key.strip_prefix(&format!("{root}{dir}/")) else {
                    continue;
                };
                let Some((id, leaf)) = rest.split_once('/') else {
                    continue;
                };
                let Some((kind, stamp)) = leaf.split_once('-') else {
                    continue;
                };
                let k = (dir.to_owned(), id.to_owned());
                // Newest wins; at the same stamp the later key does, so a
                // tomb written with its record's stamp still takes it.
                let cand = (kind.to_owned(), stamp.to_owned());
                if newest.get(&k).is_none_or(|cur| cur.1 <= cand.1) {
                    newest.insert(k, cand);
                }
            }
        }
        for ((dir, id), (kind, at)) in newest {
            if dir == "items" {
                self.own_pull_item(s3, &root, &id, &kind, &at, sync)?;
            } else {
                self.own_pull_coll(s3, &root, &id, &kind, &at, sync)?;
            }
        }
        Ok(())
    }

    fn own_pull_item(
        &self,
        s3: &dyn S3,
        root: &str,
        id: &str,
        kind: &str,
        at: &str,
        sync: &mut OwnSync,
    ) -> Result<()> {
        let local: Option<(String, i64)> = self
            .db()
            .conn
            .query_row(
                "SELECT updated_at, (deleted_at IS NOT NULL) FROM shelf_items WHERE id = ?1",
                [id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .ok();
        if kind == "tomb" {
            // Forget, when it is newer than what is here or mirrored.
            let mirrored: Option<String> = self
                .db()
                .conn
                .query_row("SELECT at FROM shelf_own_items WHERE id = ?1", [id], |r| {
                    r.get(0)
                })
                .ok();
            // Stamps sort against stamps; a tomb wins a tie (it is the
            // later key under `items/<id>/`).
            let news = mirrored.as_deref().is_none_or(|m| at >= stamp(m).as_str())
                && local.as_ref().is_none_or(|(u, _)| stamp(u).as_str() <= at);
            if news {
                if local.is_some() {
                    self.remove_own_item(id)?;
                    sync.pulled += 1;
                }
                self.db().conn.execute(
                    "INSERT OR REPLACE INTO shelf_own_tombs (id, at) VALUES (?1, ?2)",
                    params![id, stamp_to_rfc3339(at)],
                )?;
            }
            return Ok(());
        }
        // A record: pull when newer than the row and the mirror.
        let news = local.as_ref().is_none_or(|(u, _)| stamp(u).as_str() < at);
        if !news {
            self.db().conn.execute(
                "INSERT OR REPLACE INTO shelf_own_items (id, at) VALUES (?1, ?2)",
                params![id, stamp_to_rfc3339(at)],
            )?;
            return Ok(());
        }
        let sealed = s3.get(&format!("{root}items/{id}/rec-{at}"), None)?;
        let plain = open(&self.library_key()?, "shelf@own item", &sealed)?;
        let rec: ItemRecord = serde_json::from_slice(&plain).map_err(|_| invalid("unreadable"))?;
        self.own_apply_item(&rec)?;
        self.db().conn.execute(
            "INSERT OR REPLACE INTO shelf_own_items (id, at) VALUES (?1, ?2)",
            params![id, rec.updated_at],
        )?;
        sync.pulled += 1;
        Ok(())
    }

    fn own_apply_item(&self, rec: &ItemRecord) -> Result<()> {
        if rec.v != 1 {
            return Err(invalid("unreadable"));
        }
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        tx.execute("DELETE FROM shelf_text WHERE item_id = ?1", [&rec.id])?;
        tx.execute("DELETE FROM shelf_members WHERE item_id = ?1", [&rec.id])?;
        tx.execute(
            "INSERT OR REPLACE INTO shelf_items (id, kind, mime, playable, title, file_name, \
             size, place, header, wrapped_key, tags, notes, author, pages, thumbnail, locator, \
             fraction, left_at, added_at, updated_at, deleted_at, format, manifest, transform) \
             VALUES (?1,?2,?3,?4,?5,?6,?7,'own',?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18,?19,?20,?21,?22,?23)",
            params![
                rec.id, rec.kind, rec.mime, i64::from(rec.playable), rec.title, rec.file_name,
                i64::try_from(rec.size).unwrap_or(i64::MAX),
                crate::shelf::unhex(&rec.header).unwrap_or_default(),
                crate::shelf::unhex(&rec.wrapped_key).unwrap_or_default(),
                rec.tags, rec.notes, rec.author, rec.pages.map(i64::from),
                rec.thumbnail.as_deref().and_then(crate::shelf::unhex),
                rec.locator, rec.fraction, rec.left_at, rec.added_at, rec.updated_at,
                rec.deleted_at, i64::from(rec.format),
                rec.manifest.as_deref().and_then(crate::shelf::unhex), rec.transform,
            ],
        )?;
        tx.execute(
            "INSERT INTO shelf_text (item_id, title, meta, body) VALUES (?1, ?2, ?3, ?4)",
            params![rec.id, rec.text_title, rec.text_meta, rec.text_body],
        )?;
        for coll in &rec.colls {
            tx.execute(
                "INSERT OR IGNORE INTO shelf_members (collection_id, item_id) VALUES (?1, ?2)",
                params![coll, rec.id],
            )?;
        }
        for (id, len) in &rec.chunks {
            if let Some(id) = crate::shelf::unhex(id) {
                tx.execute(
                    "INSERT INTO shelf_chunks (id, sealed_len, remote) VALUES (?1, ?2, 1) \
                     ON CONFLICT (id) DO UPDATE SET remote = 1",
                    params![id, i64::from(*len)],
                )?;
            }
        }
        tx.commit()?;
        lock(&self.shelf.manifests).remove(&rec.id);
        Ok(())
    }

    fn own_pull_coll(
        &self,
        s3: &dyn S3,
        root: &str,
        id: &str,
        kind: &str,
        at: &str,
        sync: &mut OwnSync,
    ) -> Result<()> {
        let mirror_key = format!("coll:{id}");
        let local: Option<String> = self
            .db()
            .conn
            .query_row(
                "SELECT updated_at FROM shelf_collections WHERE id = ?1",
                [id],
                |r| r.get(0),
            )
            .ok();
        let mirrored: Option<String> = self
            .db()
            .conn
            .query_row(
                "SELECT at FROM shelf_own_items WHERE id = ?1",
                [&mirror_key],
                |r| r.get(0),
            )
            .ok();
        if kind == "tomb" {
            if at > mirrored.as_deref().unwrap_or("")
                && local.as_ref().is_none_or(|u| stamp(u).as_str() < at)
            {
                self.db()
                    .conn
                    .execute("DELETE FROM shelf_collections WHERE id = ?1", [id])?;
                self.db().conn.execute(
                    "INSERT OR REPLACE INTO shelf_own_tombs (id, at) VALUES (?1, ?2)",
                    params![mirror_key, stamp_to_rfc3339(at)],
                )?;
                sync.pulled += 1;
            }
            return Ok(());
        }
        if local.as_ref().is_some_and(|u| stamp(u).as_str() >= at)
            && mirrored.as_deref().is_some_and(|m| stamp(m).as_str() >= at)
        {
            return Ok(());
        }
        let sealed = s3.get(&format!("{root}colls/{id}/rec-{at}"), None)?;
        let plain = open(&self.library_key()?, "shelf@own coll", &sealed)?;
        let rec: CollRecord = serde_json::from_slice(&plain).map_err(|_| invalid("unreadable"))?;
        self.db().conn.execute(
            "INSERT INTO shelf_collections (id, name, created_at, updated_at) \
             VALUES (?1, ?2, ?3, ?4) \
             ON CONFLICT (id) DO UPDATE SET name = ?2, updated_at = ?4",
            params![rec.id, rec.name, rec.created_at, rec.updated_at],
        )?;
        self.db().conn.execute(
            "INSERT OR REPLACE INTO shelf_own_items (id, at) VALUES (?1, ?2)",
            params![mirror_key, rec.updated_at],
        )?;
        sync.pulled += 1;
        Ok(())
    }

    fn remove_own_item(&self, id: &str) -> Result<()> {
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        tx.execute("DELETE FROM shelf_text WHERE item_id = ?1", [id])?;
        tx.execute("DELETE FROM shelf_items WHERE id = ?1", [id])?;
        tx.commit()?;
        lock(&self.shelf.manifests).remove(id);
        // Chunks only it referenced drop through the sweep.
        Ok(())
    }

    pub(crate) fn own_forget(&self, id: &str) -> Result<()> {
        if self.shelf_own()?.is_none() {
            return Ok(());
        }
        let (table, bare) = id
            .strip_prefix("coll:")
            .map_or(("shelf_items", id), |b| ("shelf_collections", b));
        let at = crate::shelf::next_at(&self.db().conn, table, bare);
        self.db().conn.execute(
            "INSERT OR REPLACE INTO shelf_own_tombs (id, at) VALUES (?1, ?2)",
            params![id, at],
        )?;
        Ok(())
    }

    fn own_sweep(&self, s3: &dyn S3) -> Result<u32> {
        let root = self.own_root()?;
        let ids: Vec<String> = {
            let db = self.db();
            let mut stmt = db
                .conn
                .prepare("SELECT id FROM shelf_items WHERE format = 2")?;
            stmt.query_map([], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        let mut listed = std::collections::HashSet::new();
        for id in ids {
            if let Ok(m) = self.manifest(&id) {
                listed.extend(m.chunks.iter().map(|c| crate::shelf::chunk_file(&c.0)));
            }
        }
        let mut removed = 0;
        for key in s3.list(&format!("{root}{OWN_CHUNK_DIR}/"))? {
            let Some(name) = key.rsplit('/').next() else {
                continue;
            };
            if !listed.contains(name) {
                s3.delete(&key)?;
                removed += 1;
                self.db().conn.execute(
                    "DELETE FROM shelf_chunks WHERE remote = 1 AND id = ?1",
                    params![
                        name.strip_suffix(".chunk")
                            .and_then(crate::shelf::unhex)
                            .unwrap_or_default()
                    ],
                )?;
            }
        }
        // Tombs past the horizon leave with the records they shadow.
        let cutoff = (OffsetDateTime::now_utc() - time::Duration::days(30))
            .format(&Rfc3339)
            .unwrap_or_default();
        let stale: Vec<String> = {
            let db = self.db();
            let mut stmt = db
                .conn
                .prepare("SELECT id FROM shelf_own_tombs WHERE at < ?1 AND at != ''")?;
            stmt.query_map([cutoff.as_str()], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        for id in &stale {
            for dir in ["items", "colls"] {
                let bare = id.strip_prefix("coll:").unwrap_or(id);
                for key in s3.list(&format!("{root}{dir}/{bare}/"))? {
                    s3.delete(&key)?;
                    removed += 1;
                }
            }
            self.db()
                .conn
                .execute("DELETE FROM shelf_own_tombs WHERE id = ?1", [id])?;
        }
        Ok(removed)
    }

    #[cfg(test)]
    pub(crate) fn set_own_s3(&self, s3: Arc<dyn S3>) {
        *lock(&self.shelf.own_s3) = Some(s3);
    }
}
/// Seals `plain` under the library key: `nonce (24) ‖ ciphertext`,
/// XChaCha20-Poly1305 with `ad` bound — the same construction `shelf@2`
/// uses, for the records `own` keeps.
fn seal(key: &SecretKey, ad: &str, plain: &[u8]) -> Result<Vec<u8>> {
    let mut nonce = [0u8; 24];
    getrandom::fill(&mut nonce).map_err(|_| CoreError::Store("random".into()))?;
    let ct = XChaCha20Poly1305::new(&Key::from(*key.expose()))
        .encrypt(
            &XNonce::from(nonce),
            Payload {
                msg: plain,
                aad: ad.as_bytes(),
            },
        )
        .map_err(|_| invalid("unreadable"))?;
    Ok([nonce.as_slice(), &ct].concat())
}

fn open(key: &SecretKey, ad: &str, sealed: &[u8]) -> Result<Vec<u8>> {
    let (nonce, ct) = sealed.split_at(24.min(sealed.len()));
    let nonce: &[u8; 24] = nonce.try_into().map_err(|_| invalid("unreadable"))?;
    XChaCha20Poly1305::new(&Key::from(*key.expose()))
        .decrypt(
            &XNonce::from(*nonce),
            Payload {
                msg: ct,
                aad: ad.as_bytes(),
            },
        )
        .map_err(|_| invalid("unreadable"))
}

/// `updated_at` as the sortable, URL-safe stamp a key carries.
pub(crate) fn stamp(rfc3339: &str) -> String {
    rfc3339
        .chars()
        .filter(char::is_ascii_digit)
        .take(14)
        .collect()
}

/// A stamp back to RFC 3339 for the mirror tables.
fn stamp_to_rfc3339(stamp: &str) -> String {
    if stamp.len() < 14 {
        return stamp.to_owned();
    }
    format!(
        "{}-{}-{}T{}:{}:{}Z",
        &stamp[..4],
        &stamp[4..6],
        &stamp[6..8],
        &stamp[8..10],
        &stamp[10..12],
        &stamp[12..14]
    )
}

fn invalid(code: &str) -> CoreError {
    CoreError::InvalidShelf(code.to_owned())
}

// ---------------------------------------------------------------- tests

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeMap;
    use std::sync::Mutex;

    /// An in-memory S3 store two "devices" share; `fail` makes its calls
    /// return the named refusal, for the plain-error tests.
    struct MemS3 {
        map: Mutex<BTreeMap<String, Vec<u8>>>,
        fail: Mutex<Option<&'static str>>,
    }

    impl MemS3 {
        fn new() -> Arc<Self> {
            Arc::new(Self {
                map: Mutex::new(BTreeMap::new()),
                fail: Mutex::new(None),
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
        fn fails(&self, e: &'static str) {
            *self.fail.lock().unwrap() = Some(e);
        }
        fn gate(&self) -> Result<()> {
            match *self.fail.lock().unwrap() {
                Some(e) => Err(CoreError::Rejected(e.into())),
                None => Ok(()),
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
            Ok(())
        }
        fn get(&self, key: &str, from: Option<u64>) -> Result<Vec<u8>> {
            self.gate()?;
            let map = self.map.lock().unwrap();
            let Some(b) = map.get(key) else {
                return Err(CoreError::Rejected("not_found".into()));
            };
            let from = usize::try_from(from.unwrap_or(0)).unwrap_or(0);
            Ok(b.get(from..).map_or_else(Vec::new, <[u8]>::to_vec))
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

    const LIB: [u8; 32] = [7; 32];

    fn device(s3: &Arc<MemS3>) -> Core {
        let core = Core::library_with(crate::store::Store::open_in_memory(&[1; 32]).unwrap(), &LIB)
            .unwrap();
        core.shelf_own_set(
            "https://minio.example.com",
            "vault",
            "",
            "",
            "key",
            "secret",
            false,
        )
        .unwrap();
        core.set_own_s3(s3.clone());
        core
    }

    /// Imports `bytes` and moves the item to `own`, uploading each chunk
    /// file as the app would, then syncing.
    fn keep_own(core: &Core, name: &str, bytes: &[u8]) -> crate::shelf::ShelfItem {
        let im = core
            .shelf_import_begin(
                name,
                bytes.len() as u64,
                &bytes[..bytes.len().min(64 * 1024)],
            )
            .unwrap();
        let mut files = std::collections::HashMap::new();
        for (i, slice) in bytes.chunks(1 << 20).enumerate() {
            for f in core
                .shelf_import_chunk(&im.id, u32::try_from(i).unwrap(), slice)
                .unwrap()
            {
                files.insert(f.name, f.bytes);
            }
        }
        for f in core.shelf_import_flush(&im.id).unwrap() {
            files.insert(f.name, f.bytes);
        }
        let item = core.shelf_import_finish(&im.id).unwrap();
        let item = core.shelf_set_place(&item.id, "own").unwrap();
        for name in core.shelf_own_uploads().unwrap() {
            core.shelf_own_put(&name, &files[&name]).unwrap();
        }
        core.shelf_own_sync().unwrap();
        item
    }

    #[test]
    fn a_second_device_sees_and_opens_the_same_bytes() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let bytes: Vec<u8> = (0..300_000)
            .map(|i| u8::try_from(i % 251).unwrap())
            .collect();
        let item = keep_own(&a, "tax-notes.txt", &bytes);

        let b = device(&s3);
        let sync = b.shelf_own_sync().unwrap();
        assert_eq!(sync.pulled, 1);
        let items = b
            .shelf_items(&crate::shelf::ShelfFilter::default())
            .unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].place, "own");
        assert_eq!(items[0].title, item.title);
        // Every piece opens to the same plaintext, fetched by the core.
        let mut out = Vec::new();
        for i in 0..b.shelf_pieces(&item.id).unwrap().len() {
            out.extend(b.shelf_fetch(&item.id, u32::try_from(i).unwrap()).unwrap());
        }
        assert_eq!(out, bytes);
        // Its words came with the record: search works without the file.
        assert_eq!(b.shelf_search("tax").unwrap().len(), 1);
    }

    #[test]
    fn edits_merge_newest_wins() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let item = keep_own(&a, "a.txt", b"body");
        let b = device(&s3);
        b.shelf_own_sync().unwrap();
        b.shelf_update(
            &item.id,
            crate::shelf::ShelfEdit {
                title: "renamed".into(),
                tags: Vec::new(),
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();
        b.shelf_own_sync().unwrap();
        a.shelf_own_sync().unwrap();
        assert_eq!(a.shelf_item(&item.id).unwrap().unwrap().title, "renamed");
    }

    #[test]
    fn a_forget_reaches_the_other_device() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let item = keep_own(&a, "a.txt", b"body");
        let b = device(&s3);
        b.shelf_own_sync().unwrap();
        a.shelf_delete(&item.id).unwrap();
        a.shelf_delete_forever(&item.id).unwrap();
        a.shelf_own_sync().unwrap();
        b.shelf_own_sync().unwrap();
        assert!(b.shelf_item(&item.id).unwrap().is_none());
        // What is left on the server: a tomb, no record, and — after the
        // next pass — no chunks it alone used.
        a.shelf_own_sync().unwrap();
        let keys = s3.keys("libraries/");
        assert!(keys.iter().any(|k| k.contains("/tomb-")), "{keys:?}");
        assert!(!keys.iter().any(|k| k.contains("/rec-")), "{keys:?}");
        assert!(!keys.iter().any(|k| k.contains("/chunks/")), "{keys:?}");
    }

    #[test]
    fn a_shelf1_item_cannot_move_to_own() {
        let s3 = MemS3::new();
        let a = device(&s3);
        // A `shelf@1` item: its bytes are one `.shelf` file, not chunks —
        // nothing could be sent for it.
        a.db()
            .conn
            .execute(
                "INSERT INTO shelf_items (id, kind, mime, playable, title, file_name, size, \
                 header, wrapped_key, added_at, updated_at, format) VALUES ('one', 'file', \
                 'application/octet-stream', 0, 'old', 'old.bin', 10, x'', x'', \
                 '2026-01-01T00:00:00Z', '2026-01-01T00:00:00Z', 1)",
                [],
            )
            .unwrap();
        let e = a.shelf_set_place("one", "own").unwrap_err();
        assert!(matches!(e, CoreError::InvalidShelf(c) if c == "not_supported"));
    }

    #[test]
    fn dedup_stores_shared_chunks_once() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let shared = vec![9u8; 200_000];
        keep_own(&a, "one.txt", &shared);
        let chunks = s3
            .keys("")
            .iter()
            .filter(|k| k.contains("/chunks/"))
            .count();
        assert!(chunks > 0);
        // Same bytes in the same library: the second import stores no
        // new objects.
        keep_own(&a, "two.txt", &shared);
        assert_eq!(
            s3.keys("")
                .iter()
                .filter(|k| k.contains("/chunks/"))
                .count(),
            chunks
        );
        let b = device(&s3);
        b.shelf_own_sync().unwrap();
        assert_eq!(
            b.shelf_items(&crate::shelf::ShelfFilter::default())
                .unwrap()
                .len(),
            2
        );
    }

    #[test]
    fn nothing_in_the_bucket_reads_plain() {
        let s3 = MemS3::new();
        let a = device(&s3);
        keep_own(&a, "medical-notes.txt", b"a secret diagnosis");
        let map = s3.map.lock().unwrap();
        assert!(!map.is_empty());
        for (k, v) in map.iter() {
            assert!(!v.windows(18).any(|w| w == b"a secret diagnosis"), "{k}");
            assert!(!v.windows(14).any(|w| w == b"medical-notes"), "{k}");
        }
    }

    #[test]
    fn the_plain_errors() {
        let s3 = MemS3::new();
        let a = device(&s3);
        s3.fails("wrong_key");
        assert!(matches!(
            a.shelf_own_test().unwrap_err(),
            CoreError::Rejected(c) if c == "wrong_key"
        ));
        s3.fails("no_space");
        let im = a.shelf_import_begin("f.txt", 4, b"data").unwrap();
        for f in a.shelf_import_chunk(&im.id, 0, b"data").unwrap() {
            let _ = f;
        }
        let _ = a.shelf_import_flush(&im.id).unwrap();
        let item = a.shelf_import_finish(&im.id).unwrap();
        a.shelf_set_place(&item.id, "own").unwrap();
        for name in a.shelf_own_uploads().unwrap() {
            assert!(matches!(
                a.shelf_own_put(&name, b"x").unwrap_err(),
                CoreError::Rejected(c) if c == "no_space"
            ));
        }
    }

    #[test]
    fn http_to_a_public_address_is_refused() {
        let core = Core::library_with(crate::store::Store::open_in_memory(&[1; 32]).unwrap(), &LIB)
            .unwrap();
        assert!(matches!(
            core.shelf_own_set("http://s3.example.com", "b", "", "", "k", "s", false)
                .unwrap_err(),
            CoreError::Rejected(c) if c == "not_private"
        ));
        assert!(
            core.shelf_own_set("http://192.168.0.5:9000", "b", "", "", "k", "s", false)
                .is_ok()
        );
        // The secret is never read back.
        let site = core.shelf_own().unwrap().unwrap();
        assert!(site.has_key);
    }

    #[test]
    fn stamp_roundtrips_and_sorts() {
        assert_eq!(stamp("2026-11-25T09:08:07Z"), "20261125090807");
        assert_eq!(stamp_to_rfc3339("20261125090807"), "2026-11-25T09:08:07Z");
        assert!(stamp("2026-11-25T09:08:08Z") > stamp("2026-11-25T09:08:07Z"));
    }
}
