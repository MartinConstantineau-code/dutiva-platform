//! Library's sealed collection metadata plaintext and compression envelope.
//! The person-hosted (`own`) and Dutiva-hosted (`synced`) routes share this
//! collection format under the library key; transport and ordering remain
//! separate. The item record shape is shared by person-hosted replication and
//! Dutiva-hosted item metadata sync.

use rusqlite::params;
use serde::{Deserialize, Serialize};

use crate::error::{CoreError, Result};
use crate::shelf::invalid;

/// The sealed collection record: `v` pins the shape.
#[derive(Serialize, Deserialize)]
pub(crate) struct CollRecord {
    pub(crate) v: u8,
    pub(crate) id: String,
    pub(crate) name: String,
    pub(crate) created_at: String,
    pub(crate) updated_at: String,
}

/// The sealed item record: `v` pins the shape.
#[derive(Serialize, Deserialize, Clone, PartialEq)]
pub(crate) struct ItemRecord {
    pub(crate) v: u8,
    pub(crate) id: String,
    pub(crate) kind: String,
    pub(crate) mime: String,
    pub(crate) playable: bool,
    pub(crate) title: String,
    pub(crate) file_name: String,
    pub(crate) size: u64,
    pub(crate) format: u8,
    pub(crate) transform: i64,
    pub(crate) header: String,
    pub(crate) wrapped_key: String,
    pub(crate) manifest: Option<String>,
    pub(crate) thumbnail: Option<String>,
    pub(crate) tags: String,
    pub(crate) notes: String,
    pub(crate) author: Option<String>,
    pub(crate) pages: Option<u32>,
    pub(crate) locator: Option<String>,
    pub(crate) fraction: Option<f64>,
    pub(crate) left_at: Option<String>,
    pub(crate) added_at: String,
    pub(crate) updated_at: String,
    pub(crate) deleted_at: Option<String>,
    /// `shelf_text`: title, meta (author) and body.
    pub(crate) text_title: String,
    pub(crate) text_meta: String,
    pub(crate) text_body: String,
    /// `(chunk id hex, sealed len)` in manifest order (version 1).
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) chunks: Vec<(String, u32)>,
    /// Sealed lengths in manifest order (version 2): the manifest already
    /// carries the ids, so carrying them again doubled a large film's record.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub(crate) chunk_lens: Vec<u32>,
    /// Collection ids this item is in.
    pub(crate) colls: Vec<String>,
}

/// The sealed item delete record. `mode` distinguishes removing only the
/// hosted copy (`remove`) from erasing the item on every device that shares
/// the library key (`erase`); the server stores only this ciphertext.
#[derive(Serialize, Deserialize)]
pub(crate) struct ItemTombRecord {
    pub(crate) v: u8,
    pub(crate) id: String,
    pub(crate) mode: String,
    pub(crate) updated_at: String,
}

/// A record's plaintext before sealing. JSON is compressible, and the
/// hex inside it carries only half its entropy in a byte, so a large
/// film's manifest would otherwise cross the member-endpoint response
/// ceiling. `1` marks zstd; an uncompressed record still starts with `{`.
pub(crate) fn record_json<T: Serialize>(record: &T) -> Result<Vec<u8>> {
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
pub(crate) fn record_opened(plain: &[u8]) -> Result<Vec<u8>> {
    if plain.first() == Some(&1) {
        // 128 MiB is past a 64 GiB item's manifest encoded as hex. This
        // is a memory ceiling, not a security boundary: the plaintext was
        // authenticated before decompression.
        zstd::bulk::decompress(&plain[1..], 128 * 1024 * 1024).map_err(|_| invalid("unreadable"))
    } else {
        Ok(plain.to_vec())
    }
}

impl crate::shelf::LibraryCoreRef<'_> {
    #[allow(clippy::too_many_lines)] // the record is one field list in storage order
    pub(crate) fn item_record(&self, id: &str) -> Result<ItemRecord> {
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
        let mut chunk_lens = Vec::with_capacity(chunk_ids.len());
        for id in &chunk_ids {
            let len = db
                .conn
                .query_row(
                    "SELECT sealed_len FROM shelf_chunks WHERE id = ?1",
                    params![&id[..]],
                    |r| r.get::<_, i64>(0),
                )
                .map_err(|_| invalid("unreadable"))?;
            let len = u32::try_from(len).map_err(|_| invalid("unreadable"))?;
            if !(43..=262_186).contains(&len) {
                return Err(invalid("unreadable"));
            }
            chunk_lens.push(len);
        }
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
    /// Reads and validates the chunk identity/length pairs a record names.
    /// Kept separate from the database write so a hosted feed row, the item
    /// rows and the shared cursor can commit in one transaction.
    pub(crate) fn item_record_chunks(&self, rec: &ItemRecord) -> Result<Vec<(Vec<u8>, u32)>> {
        if !(1..=2).contains(&rec.v) {
            return Err(invalid("unreadable"));
        }
        // Version 2 records name each chunk once, in the sealed manifest;
        // the list alongside it is only the sealed lengths in the same order.
        if rec.v == 1 {
            let mut out = Vec::with_capacity(rec.chunks.len());
            for (hex, len) in &rec.chunks {
                let id = crate::shelf::unhex(hex).ok_or_else(|| invalid("unreadable"))?;
                if id.len() != 32 || !(43..=262_186).contains(len) {
                    return Err(invalid("unreadable"));
                }
                out.push((id, *len));
            }
            return Ok(out);
        }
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
        let out: Vec<(Vec<u8>, u32)> = manifest
            .chunks
            .iter()
            .zip(&rec.chunk_lens)
            .map(|((id, _), len)| (id.to_vec(), *len))
            .collect();
        if out.iter().any(|(_, len)| !(43..=262_186).contains(len)) {
            return Err(invalid("unreadable"));
        }
        Ok(out)
    }
}

/// Writes one validated item record inside the caller's transaction. The
/// record is the whole metadata truth for its item: text, memberships and
/// chunk identity replace prior mirrored state together. A record length is
/// only the seed length for a chunk this device does not already hold; an
/// existing local generation's length is authoritative for its local bytes.
pub(crate) fn write_item_record(
    conn: &rusqlite::Connection,
    rec: &ItemRecord,
    place: &str,
    chunks: &[(Vec<u8>, u32)],
) -> Result<()> {
    conn.execute("DELETE FROM shelf_text WHERE item_id = ?1", [&rec.id])?;
    conn.execute("DELETE FROM shelf_members WHERE item_id = ?1", [&rec.id])?;
    conn.execute(
        "INSERT OR REPLACE INTO shelf_items (id, kind, mime, playable, title, file_name,          size, place, header, wrapped_key, tags, notes, author, pages, thumbnail, locator,          fraction, left_at, added_at, updated_at, deleted_at, format, manifest, transform)          VALUES (?1,?2,?3,?4,?5,?6,?7,?24,?8,?9,?10,?11,?12,?13,?14,?15,?16,?17,?18,?19,?20,?21,?22,?23)",
        params![
            rec.id, rec.kind, rec.mime, i64::from(rec.playable), rec.title, rec.file_name,
            i64::try_from(rec.size).unwrap_or(i64::MAX),
            crate::shelf::unhex(&rec.header).unwrap_or_default(),
            crate::shelf::unhex(&rec.wrapped_key).unwrap_or_default(),
            rec.tags, rec.notes, rec.author, rec.pages.map(i64::from),
            rec.thumbnail.as_deref().and_then(crate::shelf::unhex),
            rec.locator, rec.fraction, rec.left_at, rec.added_at, rec.updated_at,
            rec.deleted_at, i64::from(rec.format),
            rec.manifest.as_deref().and_then(crate::shelf::unhex), rec.transform, place,
        ],
    )?;
    conn.execute(
        "INSERT INTO shelf_text (item_id, title, meta, body) VALUES (?1, ?2, ?3, ?4)",
        params![rec.id, rec.text_title, rec.text_meta, rec.text_body],
    )?;
    for coll in &rec.colls {
        // A collection deleted newer than this record stays deleted;
        // its id is not a reason to reject the whole item.
        conn.execute(
            "INSERT OR IGNORE INTO shelf_members (collection_id, item_id)              SELECT ?1, ?2 WHERE EXISTS              (SELECT 1 FROM shelf_collections WHERE id = ?1)",
            params![coll, rec.id],
        )?;
    }
    for (id, len) in chunks {
        conn.execute(
            "INSERT INTO shelf_chunks (id, sealed_len, remote) VALUES (?1, ?2, 1)              ON CONFLICT (id) DO UPDATE SET remote = 1",
            params![id, i64::from(*len)],
        )?;
    }
    Ok(())
}
