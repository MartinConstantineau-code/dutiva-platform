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
//!   `shelf_items` and `shelf_text` hold, its sealed manifest, its chunks'
//!   sealed lengths and its collections. Version 2 names the ids once, in
//!   the manifest; version 1's id-and-length list still reads. JSON may be
//!   zstd-compressed before sealing. `<stamp>` is its `updated_at` as
//!   fixed-width digits, so a second device lists keys and reads only what
//!   is newer;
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
//! than its row. Deletes propagate by the tomb, written before the keys
//! it replaces and winning a tie. Every record and tomb repeats its object
//! id and time inside the seal, so a copied ciphertext does not apply
//! elsewhere. One object that fails that proof is left unread rather than
//! stopping every other object or inventing state. No Dutiva account is
//! involved at any point.

use std::sync::Arc;

use chacha20poly1305::KeyInit;
use chacha20poly1305::aead::{Aead, Payload};
use chacha20poly1305::{Key, XChaCha20Poly1305, XNonce};
use rusqlite::params;
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;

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

pub use dutiva_types::shelf_own::{OwnSite, OwnSync};

/// A chunk file the app hands [`LibraryCore::shelf_own_put`] to send.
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
    /// `(chunk id hex, sealed len)` in manifest order (version 1).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    chunks: Vec<(String, u32)>,
    /// Sealed lengths in manifest order (version 2): the manifest already
    /// carries the ids, so carrying them again doubled a large film's record.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    chunk_lens: Vec<u32>,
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
        let prefix = prefix.trim().trim_matches('/').to_owned();
        // A folder is literal S3 key text, but the URL path treats bare
        // dot segments as navigation. Refuse them rather than signing a
        // different place from the one the person typed.
        if !prefix.is_empty()
            && prefix.split('/').any(|part| {
                part.is_empty() || part == "." || part == ".." || part.chars().any(char::is_control)
            })
        {
            return Err(crate::error::CoreError::Rejected("bad_address".into()));
        }
        let url = url.trim();
        let bucket = bucket.trim();
        let region = region.trim();
        let key_id = key_id.trim();
        let previous = self.shelf_own()?;
        let kept_secret = self.db().meta_get(META_SECRET)?.unwrap_or_default();
        let db = self.db();
        let same_site = previous.as_ref().is_some_and(|p| {
            p.url == url && p.bucket == bucket && p.prefix == prefix && p.key_id == key_id
        });
        let same_objects =
            previous.is_some_and(|p| p.url == url && p.bucket == bucket && p.prefix == prefix);
        // The form never echoes a secret back. A blank secret keeps the
        // one already stored for the same site; anywhere else it is the
        // empty key it looks like, rather than silently authorizing the
        // old secret at a new place.
        let secret = if secret.is_empty() && same_site {
            kept_secret.as_str()
        } else {
            secret
        };
        // The one check of the location rules and the pair: `HttpS3`
        // refuses bad and public-`http` addresses and an empty key.
        HttpS3::new(url, bucket, region, key_id, secret)?;
        for (k, v) in [
            (META_URL, url),
            (META_BUCKET, bucket),
            (META_PREFIX, prefix.as_str()),
            (META_REGION, region),
            (META_KEY, key_id),
            (META_SECRET, secret),
            (META_PLACE, if by_default { "1" } else { "" }),
        ] {
            db.meta_set(k, Some(v))?;
        }
        // A different bucket or folder is a different mirror. A changed
        // key or region signs the same objects and must not make every
        // record news again.
        if !same_objects {
            db.conn
                .execute_batch("DELETE FROM shelf_own_items; DELETE FROM shelf_own_tombs;")?;
        }
        *lock(&self.shelf_state().own_s3) = None;
        drop(db);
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
        *lock(&self.shelf_state().own_s3) = None;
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
            .and_then(|b| crate::shelf::ChunkId::try_from(&b[..]).ok())
            .ok_or_else(|| invalid("bad_name"))?;
        // Never certify a mirror copy the bytes themselves don't prove:
        // a corrupt local file must stay queued for repair, not become
        // the server's one copy under a good chunk's name.
        crate::shelf_pack::open_chunk(&self.pack_keys()?, &id, bytes)
            .map_err(|_| invalid("unreadable"))?;
        self.own_s3()?
            .put(&self.own_key(OWN_CHUNK_DIR, name), bytes)?;
        self.db().conn.execute(
            "UPDATE shelf_chunks SET remote = 1 WHERE id = ?1",
            params![&id[..]],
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
            let len = usize::try_from(piece.length)
                .unwrap_or(sealed.len())
                .min(sealed.len());
            sealed[..len].to_vec()
        };
        Ok(sealed)
    }

    pub(crate) fn shelf_own_sync(&self) -> Result<OwnSync> {
        self.shelf_product()?;
        let _one_at_a_time = lock(&self.shelf_state().own_sync);
        let s3 = self.own_s3()?;
        let mut sync = OwnSync::default();
        sync.removed += self.own_push_tombs(&*s3)?;
        sync.pushed += self.own_push_items(&*s3)?;
        let (clean, records) = self.own_pull(&*s3, &mut sync)?;
        if clean {
            sync.removed += self.own_sweep(&*s3, &records)?;
            // The sweep can discover that a mirror object is missing — for
            // example after a tomb's retention ended while this device was
            // away — and turn its row back into an upload. Give that upload
            // the same sync rather than making the person ask twice.
            sync.pushed += self.own_push_items(&*s3)?;
        }
        Ok(sync)
    }

    // ── internals ───────────────────────────────────────────────────

    pub(crate) fn own_s3(&self) -> Result<Arc<dyn S3>> {
        if let Some(s3) = lock(&self.shelf_state().own_s3).clone() {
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
        *lock(&self.shelf_state().own_s3) = Some(s3.clone());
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
            let tomb_key = format!("{root}{dir}/{bare}/tomb-{}", stamp(&at));
            let keys = s3.list(&format!("{root}{dir}/{bare}/"))?;
            let tomb_order = (stamp(&at), "tomb".to_owned());
            let superseded = keys.iter().any(|key| {
                key.rsplit('/')
                    .next()
                    .and_then(|leaf| leaf.split_once('-'))
                    .is_some_and(|(kind, stamp)| {
                        (kind == "rec" || kind == "tomb")
                            && (stamp.to_owned(), kind.to_owned()) > tomb_order.clone()
                    })
            });
            if superseded {
                // Another device wrote after this forget. Last writer wins:
                // the retained expiry row must not keep resurrecting the tomb
                // every time the newer record's owner cleans the older key.
                self.db()
                    .conn
                    .execute("DELETE FROM shelf_own_tombs WHERE id = ?1", [&id])?;
                continue;
            }
            // Write the tomb before removing what it replaces. The reverse
            // order loses the record entirely when the network drops between
            // the two calls; this order leaves both keys, and the tomb wins.
            let payload = serde_json::json!({ "id": id, "at": at }).to_string();
            if !keys.iter().any(|k| k == &tomb_key) {
                // The tomb names its object inside the sealed payload, so the
                // server cannot wipe other items by copying one forget over
                // their keys (the host is transport, not a party).
                s3.put(
                    &tomb_key,
                    &seal(&self.library_key()?, "shelf@own tomb", payload.as_bytes())?,
                )?;
            }
            // The row is both the outgoing queue and the local memory used
            // to sweep the tomb after 30 days. Even when the exact tomb is
            // already mirrored, older keys it replaced still leave; a sync
            // interrupted after writing it must not accumulate them forever.
            for key in keys.into_iter().filter(|key| key != &tomb_key) {
                s3.delete(&key)?;
                removed += 1;
            }
            self.db()
                .conn
                .execute("DELETE FROM shelf_own_items WHERE id = ?1", [&id])?;
            // Only now is the forget mirrored. A queued tomb never expires:
            // otherwise a deletion made while offline would resurrect when
            // the device came back after Recently deleted's retention ended.
            self.db()
                .conn
                .execute("UPDATE shelf_own_tombs SET pushed = 1 WHERE id = ?1", [&id])?;
        }
        Ok(removed)
    }

    fn own_push_items(&self, s3: &dyn S3) -> Result<u32> {
        let rows: Vec<(String, String, Option<String>)> = {
            let db = self.db();
            let mut stmt = db.conn.prepare(
                "SELECT i.id, i.updated_at, m.at FROM shelf_items i \
                 LEFT JOIN shelf_own_items m ON m.id = i.id \
                 WHERE i.place = 'own'",
            )?;
            stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
                .collect::<rusqlite::Result<_>>()?
        };
        // RFC 3339 fractions do not sort lexically when their width
        // differs; the digit stamp is the canonical order everywhere here.
        let due: Vec<(String, String)> = rows
            .into_iter()
            .filter(|(_, at, mirror)| mirror.as_deref().is_none_or(|m| stamp(m) < stamp(at)))
            .map(|(id, at, _)| (id, at))
            .collect();
        // Collections land first: item records carry their memberships,
        // and a record that beats its collection to the mirror must not
        // teach another device an empty membership it never revisits.
        let mut pushed = self.own_push_colls(s3)?;
        for (id, at) in due {
            // A record is the item's arrival on another device. It must
            // never say the item is there before every chunk its manifest
            // names is there; opening it would otherwise fail as corrupt
            // or offline on what is really a half-uploaded file.
            if !self.own_chunks_remote(&id)? {
                continue;
            }
            let record = self.own_item_record(&id)?;
            s3.put(
                &format!("{}items/{}/rec-{}", self.own_root()?, id, stamp(&at)),
                &seal(
                    &self.library_key()?,
                    "shelf@own item",
                    &record_json(&record)?,
                )?,
            )?;
            self.db().conn.execute(
                "INSERT OR REPLACE INTO shelf_own_items (id, at) VALUES (?1, ?2)",
                params![id, at],
            )?;
            pushed += 1;
        }
        Ok(pushed)
    }

    /// Whether every chunk `id`'s manifest references is marked present
    /// in the mirror. The app uploads the files; the core alone decides
    /// when a record may say the item has arrived.
    fn own_chunks_remote(&self, id: &str) -> Result<bool> {
        let manifest = self.manifest(id)?;
        let db = self.db();
        for (chunk, _) in &manifest.chunks {
            let remote: bool = db.conn.query_row(
                "SELECT EXISTS (SELECT 1 FROM shelf_chunks WHERE id = ?1 AND remote = 1)",
                [&chunk[..]],
                |r| r.get(0),
            )?;
            if !remote {
                return Ok(false);
            }
        }
        Ok(true)
    }

    #[allow(clippy::too_many_lines)] // the record is one field list in storage order
    fn own_item_record(&self, id: &str) -> Result<ItemRecord> {
        // Manifest first: `db` is a mutex and `manifest` locks it too.
        let chunk_ids: Vec<crate::shelf::ChunkId> = self
            .manifest(id)
            .ok()
            .map_or_default(|m| m.chunks.iter().map(|c| c.0).collect());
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
        // The record carries each chunk's sealed length, not the plaintext
        // length its manifest carries; a pulled device otherwise counts and
        // recompacts by the wrong size.
        let chunk_lens: Vec<u32> = chunk_ids
            .iter()
            .map(|id| {
                let len = db
                    .conn
                    .query_row(
                        "SELECT sealed_len FROM shelf_chunks WHERE id = ?1",
                        params![&id[..]],
                        |r| r.get::<_, i64>(0),
                    )
                    .unwrap_or_default();
                u32::try_from(len).unwrap_or_default()
            })
            .collect();
        Ok(ItemRecord {
            v: 2,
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
            chunks: Vec::new(),
            chunk_lens,
            colls,
        })
    }

    fn own_push_colls(&self, s3: &dyn S3) -> Result<u32> {
        let rows: Vec<(String, String, Option<String>)> = {
            let db = self.db();
            let mut stmt = db.conn.prepare(
                "SELECT c.id, c.updated_at, m.at FROM shelf_collections c \
                 LEFT JOIN shelf_own_items m ON m.id = 'coll:' || c.id \
                 WHERE c.updated_at != ''",
            )?;
            stmt.query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))?
                .collect::<rusqlite::Result<_>>()?
        };
        let due: Vec<(String, String)> = rows
            .into_iter()
            .filter(|(_, at, mirror)| mirror.as_deref().is_none_or(|m| stamp(m) < stamp(at)))
            .map(|(id, at, _)| (id, at))
            .collect();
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
                    &record_json(&record)?,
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

    fn own_pull(
        &self,
        s3: &dyn S3,
        sync: &mut OwnSync,
    ) -> Result<(bool, std::collections::HashSet<(String, String)>)> {
        let root = self.own_root()?;
        // Newest key per object id (`<id>/rec-<stamp>` / `tomb-<stamp>`),
        // stored as `(stamp, kind)` so time decides before the key's kind.
        let mut newest: std::collections::BTreeMap<(String, String), (String, String)> =
            std::collections::BTreeMap::new();
        let mut object_keys: std::collections::BTreeMap<(String, String), Vec<String>> =
            std::collections::BTreeMap::new();
        // Collections first: item records carry their memberships, and a
        // collection created on another device has to exist before they apply.
        for dir in ["colls", "items"] {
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
                if kind != "rec" && kind != "tomb" {
                    continue;
                }
                let k = (dir.to_owned(), id.to_owned());
                object_keys.entry(k.clone()).or_default().push(key.clone());
                // Newest wins; at the same stamp the later kind does, so a
                // tomb written with its record's stamp still takes it.
                let cand = (stamp.to_owned(), kind.to_owned());
                if newest.get(&k).is_none_or(|cur| cur <= &cand) {
                    newest.insert(k, cand);
                }
            }
        }
        let mut clean = true;
        let mut records = std::collections::HashSet::new();
        for ((dir, id), (at, kind)) in &newest {
            if kind == "rec" {
                records.insert((dir.clone(), id.clone()));
            }
            let pulled = if dir == "items" {
                self.own_pull_item(s3, &root, id, kind, at, sync)
            } else {
                self.own_pull_coll(s3, &root, id, kind, at, sync)
            };
            let valid = match pulled {
                Ok(()) => true,
                // One corrupt object must not stop every other object from
                // syncing. Leave it unread rather than inventing or rolling
                // back a key holder's newer state, and don't garbage-collect
                // chunks while what they may belong to cannot be read.
                Err(err) if unreadable(&err) => {
                    clean = false;
                    false
                }
                Err(err) => return Err(err),
            };
            let winner = format!("{root}{dir}/{id}/{kind}-{at}");
            if valid && let Some(keys) = object_keys.get(&(dir.clone(), id.clone())) {
                for key in keys.iter().filter(|k| **k != winner) {
                    // Only the newest record or tomb carries meaning, and it
                    // is validated before anything older leaves. Older versions
                    // cost the person storage and keep superseded metadata.
                    s3.delete(key)?;
                    sync.removed += 1;
                }
            }
        }
        Ok((clean, records))
    }

    fn own_pull_item_tomb(
        &self,
        s3: &dyn S3,
        root: &str,
        id: &str,
        at: &str,
        local: Option<&(String, i64)>,
        sync: &mut OwnSync,
    ) -> Result<()> {
        let sealed = s3.get(&format!("{root}items/{id}/tomb-{at}"), None)?;
        let plain = open(&self.library_key()?, "shelf@own tomb", &sealed)?;
        let tomb: serde_json::Value =
            serde_json::from_slice(&plain).map_err(|_| invalid("unreadable"))?;
        if tomb["id"].as_str() != Some(id) || tomb["at"].as_str().map(stamp).as_deref() != Some(at)
        {
            return Err(invalid("unreadable"));
        }
        // A tomb this device already carries may be the very forget it
        // just pushed: moving an item back to `device` is not a delete
        // here. Only a strictly newer tomb is news from another device.
        let local_tomb: Option<String> = self
            .db()
            .conn
            .query_row("SELECT at FROM shelf_own_tombs WHERE id = ?1", [id], |r| {
                r.get(0)
            })
            .ok();
        if let Some(tomb) = local_tomb.as_deref() {
            let order = stamp(tomb);
            if order.as_str() >= at {
                if order.as_str() == at {
                    // The same forget is visibly mirrored even when this
                    // row first learned of it another way.
                    self.db()
                        .conn
                        .execute("UPDATE shelf_own_tombs SET pushed = 1 WHERE id = ?1", [id])?;
                }
                return Ok(());
            }
        }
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
            && local.is_none_or(|(u, _)| stamp(u).as_str() <= at);
        if news {
            let kept_chunks: Option<String> = self
                .db()
                .conn
                .query_row(
                    "SELECT chunks FROM shelf_own_tombs WHERE id = ?1",
                    [id],
                    |r| r.get(0),
                )
                .ok();
            let chunks = if local.is_some() {
                self.own_chunks_json(id)
            } else {
                kept_chunks.unwrap_or_else(|| "[]".to_owned())
            };
            if local.is_some() {
                self.remove_own_item(id)?;
                sync.pulled += 1;
            }
            self.db().conn.execute(
                "INSERT OR REPLACE INTO shelf_own_tombs (id, at, chunks, pushed) VALUES (?1, ?2, ?3, 1)",
                params![id, stamp_to_rfc3339(at), chunks],
            )?;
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
            return self.own_pull_item_tomb(s3, root, id, at, local.as_ref(), sync);
        }
        // A record: pull when newer than the row. A local tomb not yet
        // mirrored is still newer state on this device; an upload failure
        // must not resurrect what the person forgot here. A tomb wins a tie.
        let local_tomb: Option<String> = self
            .db()
            .conn
            .query_row("SELECT at FROM shelf_own_tombs WHERE id = ?1", [id], |r| {
                r.get(0)
            })
            .ok();
        if local_tomb
            .as_deref()
            .is_some_and(|tomb| stamp(tomb).as_str() >= at)
        {
            return Ok(());
        }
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
        let plain = record_opened(&plain)?;
        let rec: ItemRecord = serde_json::from_slice(&plain).map_err(|_| invalid("unreadable"))?;
        if rec.id != id || stamp(&rec.updated_at) != at {
            return Err(invalid("unreadable"));
        }
        self.own_apply_item(&rec)?;
        let db = self.db();
        db.conn
            .execute("DELETE FROM shelf_own_tombs WHERE id = ?1", [id])?;
        db.conn.execute(
            "INSERT OR REPLACE INTO shelf_own_items (id, at) VALUES (?1, ?2)",
            params![id, rec.updated_at],
        )?;
        sync.pulled += 1;
        Ok(())
    }

    fn own_apply_item(&self, rec: &ItemRecord) -> Result<()> {
        if !(1..=2).contains(&rec.v) {
            return Err(invalid("unreadable"));
        }
        // Version 2 records name each chunk once, in the sealed manifest;
        // the list alongside it is only the sealed lengths in the same order.
        // Read them before taking the database guard (`Manifest::open` is
        // pure cryptography, while `self.manifest` would need the guard).
        let chunks: Vec<(Vec<u8>, u32)> = if rec.v == 1 {
            rec.chunks
                .iter()
                .filter_map(|(id, len)| crate::shelf::unhex(id).map(|id| (id, *len)))
                .collect()
        } else {
            let sealed = rec
                .manifest
                .as_deref()
                .and_then(crate::shelf::unhex)
                .ok_or_else(|| invalid("unreadable"))?;
            let wrapped = crate::shelf::unhex(&rec.wrapped_key).unwrap_or_default();
            let item = uuid::Uuid::parse_str(&rec.id).map_err(|_| invalid("unreadable"))?;
            let file_key = self.file_key(&rec.id, &wrapped)?;
            let manifest = crate::shelf_pack::Manifest::open(&sealed, &file_key, &item)
                .map_err(|_| invalid("unreadable"))?;
            if manifest.chunks.len() != rec.chunk_lens.len() {
                return Err(invalid("unreadable"));
            }
            manifest
                .chunks
                .iter()
                .zip(&rec.chunk_lens)
                .map(|((id, _), len)| (id.to_vec(), *len))
                .collect()
        };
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
            // A collection deleted newer than this record stays deleted;
            // its id is not a reason to reject the whole item.
            tx.execute(
                "INSERT OR IGNORE INTO shelf_members (collection_id, item_id) \
                 SELECT ?1, ?2 WHERE EXISTS \
                 (SELECT 1 FROM shelf_collections WHERE id = ?1)",
                params![coll, rec.id],
            )?;
        }
        for (id, len) in chunks {
            tx.execute(
                "INSERT INTO shelf_chunks (id, sealed_len, remote) VALUES (?1, ?2, 1) \
                 ON CONFLICT (id) DO UPDATE SET remote = 1, sealed_len = ?2",
                params![id, i64::from(len)],
            )?;
        }
        tx.commit()?;
        lock(&self.shelf_state().manifests).remove(&rec.id);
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
            let sealed = s3.get(&format!("{root}colls/{id}/tomb-{at}"), None)?;
            let plain = open(&self.library_key()?, "shelf@own tomb", &sealed)?;
            let tomb: serde_json::Value =
                serde_json::from_slice(&plain).map_err(|_| invalid("unreadable"))?;
            if tomb["id"].as_str() != Some(mirror_key.as_str())
                || tomb["at"].as_str().map(stamp).as_deref() != Some(at)
            {
                return Err(invalid("unreadable"));
            }
            if mirrored.as_deref().is_none_or(|m| at >= stamp(m).as_str())
                && local.as_ref().is_none_or(|u| stamp(u).as_str() <= at)
            {
                self.db()
                    .conn
                    .execute("DELETE FROM shelf_collections WHERE id = ?1", [id])?;
                self.db().conn.execute(
                    "INSERT OR REPLACE INTO shelf_own_tombs (id, at, pushed) VALUES (?1, ?2, 1)",
                    params![mirror_key, stamp_to_rfc3339(at)],
                )?;
                sync.pulled += 1;
            }
            return Ok(());
        }
        let news = local.as_ref().is_none_or(|u| stamp(u).as_str() < at);
        if !news {
            // Older or already-merged mirror state never rewrites the row,
            // whether or not this device has proof it mirrored it yet.
            self.db().conn.execute(
                "INSERT OR REPLACE INTO shelf_own_items (id, at) VALUES (?1, ?2)",
                params![mirror_key, stamp_to_rfc3339(at)],
            )?;
            return Ok(());
        }
        let local_tomb: Option<String> = self
            .db()
            .conn
            .query_row(
                "SELECT at FROM shelf_own_tombs WHERE id = ?1",
                [&mirror_key],
                |r| r.get(0),
            )
            .ok();
        if local_tomb
            .as_deref()
            .is_some_and(|tomb| stamp(tomb).as_str() >= at)
        {
            return Ok(());
        }
        let sealed = s3.get(&format!("{root}colls/{id}/rec-{at}"), None)?;
        let plain = open(&self.library_key()?, "shelf@own coll", &sealed)?;
        let plain = record_opened(&plain)?;
        let rec: CollRecord = serde_json::from_slice(&plain).map_err(|_| invalid("unreadable"))?;
        if rec.id != id || stamp(&rec.updated_at) != at {
            return Err(invalid("unreadable"));
        }
        self.db().conn.execute(
            "INSERT INTO shelf_collections (id, name, created_at, updated_at) \
             VALUES (?1, ?2, ?3, ?4) \
             ON CONFLICT (id) DO UPDATE SET name = ?2, updated_at = ?4",
            params![rec.id, rec.name, rec.created_at, rec.updated_at],
        )?;
        self.db()
            .conn
            .execute("DELETE FROM shelf_own_tombs WHERE id = ?1", [&mirror_key])?;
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
        drop(db);
        lock(&self.shelf_state().manifests).remove(id);
        // Rows only it referenced leave now; the files they named leave
        // through the app's ordinary orphan reconciliation after sync.
        let _ = self.unlisted_chunks()?;
        Ok(())
    }

    /// The chunk ids `id`'s manifest names, as the JSON array its tomb row
    /// keeps. The row is local sweep authority; the payload sent to the
    /// server stays small.
    pub(crate) fn own_chunks_json(&self, id: &str) -> String {
        self.manifest(id).map_or_else(
            |_| "[]".to_owned(),
            |m| {
                let chunks: Vec<String> = m
                    .chunks
                    .iter()
                    .map(|(chunk, _)| crate::shelf::hex(chunk))
                    .collect();
                serde_json::json!(chunks).to_string()
            },
        )
    }

    #[allow(clippy::too_many_lines)] // mirror repair, chunk sweep and tomb expiry are one atomic pass
    fn own_sweep(
        &self,
        s3: &dyn S3,
        remote_records: &std::collections::HashSet<(String, String)>,
    ) -> Result<u32> {
        let root = self.own_root()?;
        let (own_ids, local_ids): (Vec<String>, Vec<String>) = {
            let db = self.db();
            let own = {
                let mut stmt = db
                    .conn
                    .prepare("SELECT id FROM shelf_items WHERE format = 2 AND place = 'own'")?;
                stmt.query_map([], |r| r.get(0))?
                    .collect::<rusqlite::Result<_>>()?
            };
            let local = {
                let mut stmt = db
                    .conn
                    .prepare("SELECT id FROM shelf_items WHERE format = 2")?;
                stmt.query_map([], |r| r.get(0))?
                    .collect::<rusqlite::Result<_>>()?
            };
            (own, local)
        };
        // A mirror row only means the record was there once. If the object
        // is gone — ordinarily because the tomb that replaced it reached
        // its retention horizon while this device was away — keeping the
        // row would leave the item local in everything but its `own` label.
        // Clearing the mirror makes the ordinary push rule upload it again.
        {
            let db = self.db();
            for id in &own_ids {
                if !remote_records.contains(&("items".to_owned(), id.clone())) {
                    db.conn
                        .execute("DELETE FROM shelf_own_items WHERE id = ?1", [id])?;
                }
            }
            let colls: Vec<String> = {
                let mut stmt = db.conn.prepare("SELECT id FROM shelf_collections")?;
                stmt.query_map([], |r| r.get(0))?
                    .collect::<rusqlite::Result<_>>()?
            };
            for id in colls {
                if !remote_records.contains(&("colls".to_owned(), id.clone())) {
                    db.conn.execute(
                        "DELETE FROM shelf_own_items WHERE id = ?1",
                        [format!("coll:{id}")],
                    )?;
                }
            }
        }
        let mut remote_listed = std::collections::HashSet::new();
        let mut local_listed = std::collections::HashSet::new();
        for id in own_ids {
            if let Ok(m) = self.manifest(&id) {
                remote_listed.extend(m.chunks.iter().map(|c| crate::shelf::chunk_file(&c.0)));
            }
        }
        for id in local_ids {
            if let Ok(m) = self.manifest(&id) {
                local_listed.extend(m.chunks.iter().map(|c| crate::shelf::chunk_file(&c.0)));
            }
        }
        let mut removed = 0;
        let keys = s3.list(&format!("{root}{OWN_CHUNK_DIR}/"))?;
        let present: std::collections::HashSet<&str> = keys
            .iter()
            .filter_map(|key| key.rsplit('/').next())
            .collect();
        // The server is the mirror, not the authority that a row was once
        // uploaded. Another device can sweep a chunk while this one is away;
        // when this one still references it, seeing it absent makes it an
        // upload again instead of leaving a resurrected record unreadable.
        for name in &remote_listed {
            let Some(id) = name.strip_suffix(".chunk").and_then(crate::shelf::unhex) else {
                continue;
            };
            if present.contains(name.as_str()) {
                // A chunk another device uploaded also satisfies this one's
                // queue; the row is about the mirror, not who sent it.
                self.db().conn.execute(
                    "UPDATE shelf_chunks SET remote = 1 WHERE id = ?1",
                    params![id],
                )?;
            } else {
                self.db().conn.execute(
                    "UPDATE shelf_chunks SET remote = 0 WHERE id = ?1",
                    params![id],
                )?;
            }
        }
        // Only a tomb may authorize remote garbage collection. Anything
        // else unreferenced can be an upload whose chunks landed before its
        // record — deleting those would turn an ordinary two-device race
        // into lost availability. Tomb rows remember the exact chunks the
        // forgotten item's manifest named, so their cost is bounded without
        // making the mirror the authority over in-flight writes.
        let forgotten: std::collections::HashSet<String> = {
            let db = self.db();
            let mut stmt = db.conn.prepare("SELECT chunks FROM shelf_own_tombs")?;
            let rows: Vec<String> = stmt
                .query_map([], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?;
            rows.into_iter()
                .filter_map(|json| serde_json::from_str::<Vec<String>>(&json).ok())
                .flatten()
                .filter_map(|id| crate::shelf::unhex(&id))
                .filter_map(|id| {
                    <crate::shelf::ChunkId>::try_from(id.as_slice())
                        .ok()
                        .map(|id| crate::shelf::chunk_file(&id))
                })
                .collect()
        };
        for key in keys {
            let Some(name) = key.rsplit('/').next() else {
                continue;
            };
            if !remote_listed.contains(name) && forgotten.contains(name) {
                s3.delete(&key)?;
                removed += 1;
                let id = name
                    .strip_suffix(".chunk")
                    .and_then(crate::shelf::unhex)
                    .unwrap_or_default();
                if local_listed.contains(name) {
                    // A device-only item can share a chunk with what was
                    // remote. The object leaves the server; the row and the
                    // local file are still how that item reads.
                    self.db().conn.execute(
                        "UPDATE shelf_chunks SET remote = 0 WHERE id = ?1",
                        params![id],
                    )?;
                } else {
                    self.db().conn.execute(
                        "DELETE FROM shelf_chunks WHERE remote = 1 AND id = ?1",
                        params![id],
                    )?;
                }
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
                .prepare("SELECT id, at FROM shelf_own_tombs WHERE at != '' AND pushed = 1")?;
            let rows: Vec<(String, String)> = stmt
                .query_map([], |r| Ok((r.get(0)?, r.get(1)?)))?
                .collect::<rusqlite::Result<_>>()?;
            rows.into_iter()
                .filter(|(_, at)| stamp(at) < stamp(&cutoff))
                .map(|(id, _)| id)
                .collect()
        };
        for id in &stale {
            let (dir, bare) = id
                .strip_prefix("coll:")
                .map_or(("items", id.as_str()), |b| ("colls", b));
            for key in s3.list(&format!("{root}{dir}/{bare}/"))? {
                s3.delete(&key)?;
                removed += 1;
            }
            self.db()
                .conn
                .execute("DELETE FROM shelf_own_tombs WHERE id = ?1", [id])?;
        }
        Ok(removed)
    }

    #[cfg(test)]
    pub(crate) fn set_own_s3(&self, s3: Arc<dyn S3>) {
        *lock(&self.shelf_state().own_s3) = Some(s3);
    }
}
/// Queues a forget in the caller's transaction. Moving an item back or
/// removing a collection and telling the mirror are one domain write: a
/// crash must not leave the two disagreeing.
pub(crate) fn queue_forget(conn: &rusqlite::Connection, id: &str, chunks: &str) -> Result<()> {
    conn.execute(
        "INSERT OR REPLACE INTO shelf_own_tombs (id, at, chunks) VALUES (?1, ?2, ?3)",
        params![id, forget_at(conn, id), chunks],
    )?;
    Ok(())
}

/// The smallest truthful stamp for a forget made now: now, unless the
/// visible row it replaces already carries a later time (another device's
/// clock can be ahead). One nanosecond after that row keeps the user's
/// action causally after the state they acted on; it does not borrow time
/// past any genuinely later edit.
pub(crate) fn forget_at(conn: &rusqlite::Connection, id: &str) -> String {
    let (table, bare) = id
        .strip_prefix("coll:")
        .map_or(("shelf_items", id), |bare| ("shelf_collections", bare));
    let previous: Option<String> = conn
        .query_row(
            &format!("SELECT updated_at FROM {table} WHERE id = ?1"),
            [bare],
            |r| r.get(0),
        )
        .ok();
    let now = OffsetDateTime::now_utc();
    let at = previous
        .and_then(|p| OffsetDateTime::parse(&p, &Rfc3339).ok())
        .map_or(now, |p| {
            std::cmp::max(now, p + time::Duration::nanoseconds(1))
        });
    at.format(&Rfc3339).unwrap_or_default()
}

/// A record's plaintext before sealing. JSON is compressible, and the
/// hex inside it carries only half its entropy in a byte, so a large
/// film's manifest would otherwise cross the member-endpoint response
/// ceiling. `1` marks zstd; an uncompressed record still starts with `{`.
fn record_json<T: Serialize>(record: &T) -> Result<Vec<u8>> {
    let json = serde_json::to_vec(record)?;
    let compressed = zstd::bulk::compress(&json, 3).map_err(|_| CoreError::Store("zstd".into()))?;
    if compressed.len() + 1 < json.len() {
        Ok([&[1], compressed.as_slice()].concat())
    } else {
        Ok(json)
    }
}

/// `record_json`'s inverse. The authenticated encryption has already
/// proven this came from a key holder before anything decompresses.
fn record_opened(plain: &[u8]) -> Result<Vec<u8>> {
    if plain.first() == Some(&1) {
        // 128 MiB is past a 64 GiB item's manifest encoded as hex. This
        // is a memory ceiling, not a security boundary: the plaintext was
        // authenticated before decompression.
        zstd::bulk::decompress(&plain[1..], 128 * 1024 * 1024).map_err(|_| invalid("unreadable"))
    } else {
        Ok(plain.to_vec())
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

/// `updated_at` as the sortable, URL-safe stamp a key carries. Seconds
/// alone collided too easily on two devices, so the fraction is fixed to
/// nine digits; a stamp written by an earlier build simply reads as `.0`.
pub(crate) fn stamp(rfc3339: &str) -> String {
    let digits: String = rfc3339.chars().filter(char::is_ascii_digit).collect();
    let base = digits.get(..14).unwrap_or(&digits).to_owned();
    if base.len() < 14 {
        return base;
    }
    let fraction = digits.get(14..).unwrap_or("");
    format!("{base}{fraction:0<9}")
}

/// A stamp back to RFC 3339 for the mirror tables.
fn stamp_to_rfc3339(stamp: &str) -> String {
    if stamp.len() < 14 {
        return stamp.to_owned();
    }
    let fraction = stamp.get(14..23).unwrap_or("");
    let fraction = if fraction.is_empty() || fraction.chars().all(|c| c == '0') {
        String::new()
    } else {
        format!(".{}", fraction.trim_end_matches('0'))
    };
    format!(
        "{}-{}-{}T{}:{}:{}{}Z",
        &stamp[..4],
        &stamp[4..6],
        &stamp[6..8],
        &stamp[8..10],
        &stamp[10..12],
        &stamp[12..14],
        fraction
    )
}

fn invalid(code: &str) -> CoreError {
    CoreError::InvalidShelf(code.to_owned())
}

fn unreadable(err: &CoreError) -> bool {
    matches!(err, CoreError::InvalidShelf(code) if code == "unreadable")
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

    fn device(s3: &Arc<MemS3>) -> crate::shelf::LibraryCore {
        let core = crate::shelf::LibraryCore::with_store(
            crate::store::Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
        )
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
        core.borrow().set_own_s3(s3.clone());
        core
    }

    /// Imports `bytes` and moves the item to `own`, uploading each chunk
    /// file as the app would, then syncing.
    fn keep_own(
        core: &crate::shelf::LibraryCore,
        name: &str,
        bytes: &[u8],
    ) -> crate::shelf::ShelfItem {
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
    fn a_record_waits_for_every_chunk_to_arrive() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let bytes = vec![8u8; 200_000];
        let im = a
            .shelf_import_begin("film.mp4", bytes.len() as u64, &bytes[..64 * 1024])
            .unwrap();
        let mut files = std::collections::HashMap::new();
        for (i, slice) in bytes.chunks(1 << 20).enumerate() {
            for f in a
                .shelf_import_chunk(&im.id, u32::try_from(i).unwrap(), slice)
                .unwrap()
            {
                files.insert(f.name, f.bytes);
            }
        }
        for f in a.shelf_import_flush(&im.id).unwrap() {
            files.insert(f.name, f.bytes);
        }
        let item = a.shelf_import_finish(&im.id).unwrap();
        a.shelf_set_place(&item.id, "own").unwrap();
        a.shelf_own_sync().unwrap();
        assert!(
            !s3.keys("").iter().any(|k| k.contains("/rec-")),
            "a record arrived before its chunks: {:?}",
            s3.keys("")
        );

        for name in a.shelf_own_uploads().unwrap() {
            a.shelf_own_put(&name, &files[&name]).unwrap();
        }
        a.shelf_own_sync().unwrap();
        assert!(s3.keys("").iter().any(|k| k.contains("/rec-")));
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
        // Every fetched sealed piece opens to the same plaintext.
        let mut out = Vec::new();
        for i in 0..b.shelf_pieces(&item.id).unwrap().len() {
            let i = u32::try_from(i).unwrap();
            let sealed = b.shelf_fetch(&item.id, i).unwrap();
            out.extend(b.shelf_open_piece(&item.id, i, &sealed).unwrap());
        }
        assert_eq!(out, bytes);
        // Its words came with the record: search works without the file.
        assert_eq!(b.shelf_search("tax").unwrap().len(), 1);
    }

    #[test]
    fn a_version_one_record_still_applies() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let item = keep_own(&a, "old.txt", b"written before compact records");
        let key = s3
            .keys("")
            .into_iter()
            .find(|k| k.contains("/items/") && k.contains("/rec-"))
            .unwrap();
        let sealed = s3.get(&key, None).unwrap();
        let plain = open(&SecretKey::from_bytes(LIB), "shelf@own item", &sealed).unwrap();
        let plain = record_opened(&plain).unwrap();
        let mut old: serde_json::Value = serde_json::from_slice(&plain).unwrap();
        let lens = old["chunk_lens"].as_array().unwrap().clone();
        let manifest = a.borrow().manifest(&item.id).unwrap();
        assert_eq!(manifest.chunks.len(), lens.len());
        let chunks: Vec<(String, u32)> = manifest
            .chunks
            .iter()
            .zip(&lens)
            .map(|((id, _), len)| {
                (
                    crate::shelf::hex(id),
                    u32::try_from(len.as_u64().unwrap()).unwrap(),
                )
            })
            .collect();
        old["v"] = serde_json::json!(1);
        old["chunks"] = serde_json::json!(chunks);
        old.as_object_mut().unwrap().remove("chunk_lens");
        s3.put(
            &key,
            &seal(
                &SecretKey::from_bytes(LIB),
                "shelf@own item",
                &serde_json::to_vec(&old).unwrap(),
            )
            .unwrap(),
        )
        .unwrap();

        let b = device(&s3);
        b.shelf_own_sync().unwrap();
        assert_eq!(b.shelf_pieces(&item.id).unwrap().len(), lens.len());
    }

    #[test]
    fn a_corrupt_record_does_not_stop_the_device_that_has_it() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let item = keep_own(&a, "kept.txt", b"still here");
        let key = s3
            .keys("")
            .into_iter()
            .find(|k| k.contains("/items/") && k.contains("/rec-"))
            .unwrap();
        let mut sealed = s3.get(&key, None).unwrap();
        let last = sealed.len() - 1;
        sealed[last] ^= 1;
        s3.put(&key, &sealed).unwrap();

        a.shelf_own_sync().unwrap();
        assert_eq!(a.shelf_item(&item.id).unwrap().unwrap().title, item.title);
        // The authenticated ciphertext is not replaced with invented
        // state; the server remains responsible for the copy it holds.
        assert_eq!(s3.get(&key, None).unwrap(), sealed);
    }

    #[test]
    fn one_unreadable_record_does_not_stop_the_others() {
        let s3 = MemS3::new();
        let a = device(&s3);
        keep_own(&a, "lost-metadata.txt", b"first");
        let bad = s3
            .keys("")
            .into_iter()
            .find(|k| k.contains("/items/") && k.contains("/rec-"))
            .unwrap();
        let mut sealed = s3.get(&bad, None).unwrap();
        let last = sealed.len() - 1;
        sealed[last] ^= 1;
        s3.put(&bad, &sealed).unwrap();
        let second = keep_own(&a, "still-syncs.txt", b"second");

        // A new device cannot rewrite the corrupt record: it has neither
        // the item nor authority to invent it. It still receives the
        // unaffected record instead of sync stopping at the corrupt one.
        let b = device(&s3);
        b.shelf_own_sync().unwrap();
        let items = b
            .shelf_items(&crate::shelf::ShelfFilter::default())
            .unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].id, second.id);
    }

    #[test]
    fn large_records_are_compressed_and_opened_back() {
        // Hex of random bytes holds four bits a character: compression
        // brings it close to the bytes it names, instead of doubling them.
        let mut seed = 1u32;
        let bytes: Vec<u8> = (0..65_536)
            .map(|_| {
                seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                u8::try_from(seed >> 24).unwrap()
            })
            .collect();
        let value = serde_json::json!({ "manifest": crate::shelf::hex(&bytes) });
        let json = serde_json::to_vec(&value).unwrap();
        let packed = record_json(&value).unwrap();
        assert!(packed.len() < json.len() * 3 / 4);
        assert_eq!(record_opened(&packed).unwrap(), json);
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
    fn a_missing_remote_record_is_uploaded_again() {
        let s3 = MemS3::new();
        let a = device(&s3);
        keep_own(&a, "still-here.txt", b"the device still holds this");
        {
            let mut map = s3.map.lock().unwrap();
            let records: Vec<String> = map
                .keys()
                .filter(|k| k.contains("/items/") && k.contains("/rec-"))
                .cloned()
                .collect();
            assert_eq!(records.len(), 1);
            for key in records {
                map.remove(&key);
            }
        }
        a.shelf_own_sync().unwrap();
        assert!(
            s3.keys("")
                .iter()
                .any(|k| k.contains("/items/") && k.contains("/rec-")),
            "the missing record was not uploaded again: {:?}",
            s3.keys("")
        );
    }

    #[test]
    fn a_forget_after_a_future_record_is_still_later() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let item = keep_own(&a, "future.txt", b"written on a fast clock");
        let future = (OffsetDateTime::now_utc() + time::Duration::hours(2))
            .format(&Rfc3339)
            .unwrap();
        {
            let core = a.borrow();
            core.db()
                .conn
                .execute(
                    "UPDATE shelf_items SET updated_at = ?2 WHERE id = ?1",
                    params![item.id, future],
                )
                .unwrap();
        }
        a.shelf_set_place(&item.id, "device").unwrap();
        let core = a.borrow();
        let tomb: String = core
            .db()
            .conn
            .query_row(
                "SELECT at FROM shelf_own_tombs WHERE id = ?1",
                [&item.id],
                |r| r.get(0),
            )
            .unwrap();
        assert!(stamp(&tomb) > stamp(&future), "{tomb} !> {future}");
    }

    #[test]
    fn only_a_pushed_tomb_expires() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let empty = std::collections::HashSet::new();
        {
            let core = a.borrow();
            let db = core.db();
            db.conn
                .execute(
                    "INSERT INTO shelf_own_tombs (id, at, chunks, pushed) \
                     VALUES ('queued', '2000-01-01T00:00:00Z', '[]', 0)",
                    [],
                )
                .unwrap();
            db.conn
                .execute(
                    "INSERT INTO shelf_own_tombs (id, at, chunks, pushed) \
                     VALUES ('mirrored', '2000-01-01T00:00:00Z', '[]', 1)",
                    [],
                )
                .unwrap();
        }
        a.borrow().own_sweep(s3.as_ref(), &empty).unwrap();
        let core = a.borrow();
        let db = core.db();
        let queued: i64 = db
            .conn
            .query_row(
                "SELECT count(*) FROM shelf_own_tombs WHERE id = 'queued'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        let mirrored: i64 = db
            .conn
            .query_row(
                "SELECT count(*) FROM shelf_own_tombs WHERE id = 'mirrored'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!((queued, mirrored), (1, 0));
    }

    #[test]
    fn an_unreferenced_chunk_without_a_tomb_is_not_collected() {
        let s3 = MemS3::new();
        let a = device(&s3);
        // This is what a concurrent upload looks like before its record
        // lands: chunks are visible, but no manifest this device can see
        // references them yet. They are in-flight writes, not garbage.
        s3.put(
            "libraries/ebaf85b465a09de21b398fb112c1500f/chunks/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.chunk",
            b"sealed",
        )
        .unwrap();
        a.shelf_own_sync().unwrap();
        assert!(s3.keys("").iter().any(|k| {
            k.ends_with("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.chunk")
        }));
    }

    #[test]
    fn a_shelf1_item_cannot_move_to_own() {
        let s3 = MemS3::new();
        let a = device(&s3);
        // A `shelf@1` item: its bytes are one `.shelf` file, not chunks —
        // nothing could be sent for it.
        a.borrow()
            .db()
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
    fn a_device_only_items_chunk_is_not_left_behind_on_the_server() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let shared = vec![9u8; 200_000];
        let remote = keep_own(&a, "remote.txt", &shared);
        // The same plaintext kept again on the device deduplicates to the
        // same chunks. Forgetting the remote copy must not either strand
        // those objects on the server or drop the local chunk rows.
        let im = a
            .shelf_import_begin("local.txt", shared.len() as u64, &shared[..64 * 1024])
            .unwrap();
        for (i, slice) in shared.chunks(1 << 20).enumerate() {
            let _ = a
                .shelf_import_chunk(&im.id, u32::try_from(i).unwrap(), slice)
                .unwrap();
        }
        let _ = a.shelf_import_flush(&im.id).unwrap();
        let local = a.shelf_import_finish(&im.id).unwrap();
        assert_eq!(local.place, "device");

        a.shelf_delete(&remote.id).unwrap();
        a.shelf_delete_forever(&remote.id).unwrap();
        a.shelf_own_sync().unwrap();
        assert!(
            !s3.keys("").iter().any(|k| k.contains("/chunks/")),
            "remote objects left behind: {:?}",
            s3.keys("")
        );
        assert_ne!(a.shelf_files().unwrap(), Vec::<String>::new());
        let (rows, remote_rows): (i64, i64) = a
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT count(*), coalesce(sum(remote), 0) FROM shelf_chunks",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert!(rows > 0);
        assert_eq!(remote_rows, 0);
    }

    #[test]
    fn a_recompacted_own_chunk_uploads_again() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let text = b"the river keeps a library of stones and every stone remembers the water "
            .repeat(5000);
        keep_own(&a, "notes.txt", &text);
        let name = a.shelf_recompact_due(true, true, 120).unwrap()[0].clone();
        assert!(!a.shelf_own_uploads().unwrap().contains(&name));
        let sealed = s3
            .map
            .lock()
            .unwrap()
            .get(&format!("{}chunks/{name}", a.borrow().own_root().unwrap()))
            .unwrap()
            .clone();
        let rewritten = a
            .shelf_recompact_chunk(&name, &sealed)
            .unwrap()
            .expect("compressible text rewrites smaller");
        a.shelf_own_put(&rewritten.name, &rewritten.bytes).unwrap();
        a.shelf_recompact_kept(&rewritten.name).unwrap();
        assert!(a.shelf_own_uploads().unwrap().contains(&name));
    }

    #[test]
    fn a_chunk_missing_from_the_mirror_uploads_again() {
        let s3 = MemS3::new();
        let a = device(&s3);
        keep_own(&a, "notes.txt", b"notes worth keeping");
        let chunk = s3
            .keys("")
            .into_iter()
            .find(|k| k.contains("/chunks/"))
            .unwrap();
        s3.map.lock().unwrap().remove(&chunk);
        assert_eq!(a.shelf_own_uploads().unwrap(), Vec::<String>::new());
        a.shelf_own_sync().unwrap();
        let name = chunk.rsplit('/').next().unwrap();
        assert_eq!(a.shelf_own_uploads().unwrap(), vec![name.to_owned()]);
    }

    #[test]
    fn a_blank_secret_keeps_the_same_sites_key_only() {
        let core = crate::shelf::LibraryCore::with_store(
            crate::store::Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
        )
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
        core.shelf_own_set(
            "https://minio.example.com",
            "vault",
            "",
            "",
            "key",
            "",
            true,
        )
        .unwrap();
        let secret = core.borrow().db().meta_get(META_SECRET).unwrap().unwrap();
        assert_eq!(secret, "secret");
        // A different key id is a different credential pair: blank is not
        // license to reuse the old secret there.
        assert!(matches!(
            core.shelf_own_set("https://minio.example.com", "vault", "", "", "other", "", false)
                .unwrap_err(),
            CoreError::Rejected(c) if c == "empty_key"
        ));
    }

    #[test]
    fn a_collection_and_its_membership_sync_together() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let item = keep_own(&a, "notes.txt", b"notes");
        let coll = a.shelf_save_collection(None, "Reading").unwrap();
        a.shelf_set_in_collection(&item.id, &coll.id, true).unwrap();
        a.shelf_own_sync().unwrap();
        let b = device(&s3);
        b.shelf_own_sync().unwrap();
        assert_eq!(
            b.shelf_collections()
                .unwrap()
                .iter()
                .map(|c| c.name.as_str())
                .collect::<Vec<_>>(),
            vec!["Reading"]
        );
        let pulled = b.shelf_item(&item.id).unwrap().unwrap();
        assert_eq!(pulled.collections, vec![coll.id]);
    }

    #[test]
    fn an_older_remote_collection_never_overwrites_a_newer_local_one() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let coll = a.shelf_save_collection(None, "Reading").unwrap();
        a.shelf_own_sync().unwrap();
        let b = device(&s3);
        b.shelf_own_sync().unwrap();
        let renamed = b
            .shelf_save_collection(Some(&coll.id), "Reading now")
            .unwrap();
        // Simulate proof of the mirror row being lost before the merge pass
        // itself sees the older key; the row's time, not that bookkeeping,
        // decides what may rewrite it.
        {
            let core = b.borrow();
            core.db()
                .conn
                .execute(
                    "DELETE FROM shelf_own_items WHERE id = ?1",
                    [format!("coll:{}", coll.id)],
                )
                .unwrap();
        }
        let core = b.borrow();
        let root = core.own_root().unwrap();
        let key = s3
            .keys(&format!("{root}colls/{}/", coll.id))
            .into_iter()
            .find(|k| k.contains("/rec-"))
            .unwrap();
        let at = key.rsplit('-').next().unwrap().to_owned();
        let mut sync = OwnSync::default();
        core.own_pull_coll(&*s3, &root, &coll.id, "rec", &at, &mut sync)
            .unwrap();
        assert_eq!(
            b.shelf_collections().unwrap()[0].name,
            "Reading now",
            "older remote state overwrote {}",
            renamed.name
        );
    }

    #[test]
    fn moving_back_to_device_survives_its_own_mirror_tomb() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let item = keep_own(&a, "notes.txt", b"notes");
        a.shelf_set_place(&item.id, "device").unwrap();
        a.shelf_own_sync().unwrap();
        let kept = a.shelf_item(&item.id).unwrap().unwrap();
        assert_eq!(kept.place, "device");
        assert_eq!(kept.deleted_at, None);
    }

    #[test]
    fn a_newer_record_wins_over_an_older_tomb() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let item = keep_own(&a, "notes.txt", b"notes");
        let b = device(&s3);
        b.shelf_own_sync().unwrap();
        a.shelf_delete(&item.id).unwrap();
        a.shelf_delete_forever(&item.id).unwrap();
        a.shelf_own_sync().unwrap();
        // The other device was away for the forget and edits afterwards.
        // Last writer wins by time: that newer record must not be hidden
        // merely because `tomb` sorts after `rec` in the listing.
        b.shelf_update(
            &item.id,
            crate::shelf::ShelfEdit {
                title: "still mine".into(),
                tags: Vec::new(),
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();
        b.shelf_own_sync().unwrap();
        a.shelf_own_sync().unwrap();
        assert_eq!(
            a.shelf_item(&item.id).unwrap().map(|i| i.title),
            Some("still mine".to_owned())
        );
    }

    #[test]
    fn a_record_copied_over_anothers_key_is_refused() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let item = keep_own(&a, "notes.txt", b"notes");
        let root = a.borrow().own_root().unwrap();
        let source = format!("{root}items/{}/", item.id);
        let rec = s3
            .keys(&source)
            .into_iter()
            .find(|k| k.contains("/rec-"))
            .unwrap();
        let bytes = s3.map.lock().unwrap().get(&rec).unwrap().clone();
        let stamp = rec.rsplit("rec-").next().unwrap();
        s3.map
            .lock()
            .unwrap()
            .insert(format!("{root}items/not-the-item/rec-{stamp}"), bytes);
        let b = device(&s3);
        b.shelf_own_sync().unwrap();
        let items = b
            .shelf_items(&crate::shelf::ShelfFilter::default())
            .unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].id, item.id);
    }

    #[test]
    fn a_tomb_copied_over_anothers_key_does_not_forget_it() {
        let s3 = MemS3::new();
        let a = device(&s3);
        let gone = keep_own(&a, "gone.txt", b"gone");
        let kept = keep_own(&a, "kept.txt", b"kept");
        a.shelf_delete(&gone.id).unwrap();
        a.shelf_delete_forever(&gone.id).unwrap();
        a.shelf_own_sync().unwrap();
        let b = device(&s3);
        b.shelf_own_sync().unwrap();
        assert!(b.shelf_item(&kept.id).unwrap().is_some());
        let root = a.borrow().own_root().unwrap();
        let tomb = s3
            .keys(&format!("{root}items/{}/", gone.id))
            .into_iter()
            .find(|k| k.contains("/tomb-"))
            .unwrap();
        let bytes = s3.map.lock().unwrap().get(&tomb).unwrap().clone();
        let stamp = tomb.rsplit("tomb-").next().unwrap();
        s3.map
            .lock()
            .unwrap()
            .insert(format!("{root}items/{}/tomb-{stamp}", kept.id), bytes);
        b.shelf_own_sync().unwrap();
        assert!(b.shelf_item(&gone.id).unwrap().is_none());
        assert!(b.shelf_item(&kept.id).unwrap().is_some());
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
        let files = a.shelf_import_flush(&im.id).unwrap();
        let item = a.shelf_import_finish(&im.id).unwrap();
        a.shelf_set_place(&item.id, "own").unwrap();
        for name in a.shelf_own_uploads().unwrap() {
            assert!(matches!(
                a.shelf_own_put(&name, b"x").unwrap_err(),
                CoreError::InvalidShelf(c) if c == "unreadable"
            ));
            let sealed = files
                .iter()
                .find(|f| f.name == name)
                .map(|f| f.bytes.as_slice())
                .unwrap();
            assert!(matches!(
                a.shelf_own_put(&name, sealed).unwrap_err(),
                CoreError::Rejected(c) if c == "no_space"
            ));
        }
    }

    #[test]
    fn http_to_a_public_address_is_refused() {
        let core = crate::shelf::LibraryCore::with_store(
            crate::store::Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
        )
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
        assert!(matches!(
            core.shelf_own_set("http://192.168.0.5:9000", "b", "../up", "", "k", "s", false)
                .unwrap_err(),
            CoreError::Rejected(c) if c == "bad_address"
        ));
        // The secret is never read back.
        let site = core.shelf_own().unwrap().unwrap();
        assert!(site.has_key);
    }

    #[test]
    fn stamp_roundtrips_and_sorts() {
        assert_eq!(stamp("2026-11-25T09:08:07Z"), "20261125090807000000000");
        assert_eq!(
            stamp_to_rfc3339("20261125090807000000000"),
            "2026-11-25T09:08:07Z"
        );
        assert_eq!(
            stamp_to_rfc3339("20261125090807123456789"),
            "2026-11-25T09:08:07.123456789Z"
        );
        assert!(stamp("2026-11-25T09:08:07.000000001Z") > stamp("2026-11-25T09:08:07Z"));
        assert!(stamp("2026-11-25T09:08:08Z") > stamp("2026-11-25T09:08:07Z"));
    }
}
