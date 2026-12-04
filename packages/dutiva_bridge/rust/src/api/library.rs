//! Library's product surface: the shelf, the person's own storage and
//! how much Library's help may do. It adapts the owned
//! `dutiva_core::LibraryCore` (ADR-0031); no rule lives here.

use crate::api::core::{
    AgentProposal, AgentRun, AgentSettings, Failure, OwnSite, OwnSync, ShelfBox, ShelfChapter,
    ShelfCollection, ShelfEdit, ShelfFile, ShelfFilter, ShelfFragment, ShelfHit, ShelfImport,
    ShelfItem, ShelfPiece, ShelfSettings, ShelfSpan, ShelfStream, ShelfUsage, shelf_files_out,
    shelf_item_out, shelf_ms, shelf_size,
};
use flutter_rust_bridge::frb;
use std::path::Path;

use dutiva_core::LibraryCore as DutivaLibraryCore;

/// The Library product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct LibraryCore(DutivaLibraryCore);

impl LibraryCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        DutivaLibraryCore::restore_vault_snapshot(Path::new(&db_path), &bytes).map_err(Into::into)
    }

    /// Opens Dutiva Library with its store key and item key.
    pub fn open_library(
        db_path: String,
        key: Vec<u8>,
        library_key: Vec<u8>,
    ) -> Result<Self, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(crate::api::core::FailureKind::StoreLocked))?;
        let library_key: [u8; 32] = library_key
            .try_into()
            .map_err(|_| Failure::of(crate::api::core::FailureKind::StoreLocked))?;
        DutivaLibraryCore::open(Path::new(&db_path), &key, &library_key)
            .map(Self)
            .map_err(Into::into)
    }
    /// The vault's bytes at rest, still encrypted, every change in them,
    /// for the browser to keep between visits (ADR-0008).
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        Ok(self.0.vault_snapshot()?)
    }
    /// How many changes the vault has taken since it opened; a new
    /// snapshot is worth keeping when this moves.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }
    /// Begins keeping a file from its name, size and first bytes.
    pub fn shelf_import_begin(
        &self,
        file_name: String,
        size: i64,
        head: Vec<u8>,
    ) -> Result<ShelfImport, Failure> {
        let size = u64::try_from(size).unwrap_or(0);
        let x = self.0.shelf_import_begin(&file_name, size, &head)?;
        Ok(ShelfImport {
            id: x.id,
            kind: x.kind,
            mime: x.mime,
            slices: x.slices,
            slice_size: x.slice_size,
        })
    }
    /// Takes slice `index` of an import; returns the chunks new to the
    /// library, for the app to keep.
    pub fn shelf_import_chunk(
        &self,
        id: String,
        index: u32,
        plain: Vec<u8>,
    ) -> Result<Vec<ShelfFile>, Failure> {
        Ok(shelf_files_out(
            self.0.shelf_import_chunk(&id, index, &plain)?,
        ))
    }
    /// Seals what is left once every slice is in: the last new chunks.
    pub fn shelf_import_flush(&self, id: String) -> Result<Vec<ShelfFile>, Failure> {
        Ok(shelf_files_out(self.0.shelf_import_flush(&id)?))
    }
    /// Finishes an import once it is flushed and its chunks are kept.
    pub fn shelf_import_finish(&self, id: String) -> Result<ShelfItem, Failure> {
        Ok(shelf_item_out(self.0.shelf_import_finish(&id)?))
    }
    /// Drops an import under way.
    pub fn shelf_import_cancel(&self, id: String) {
        self.0.shelf_import_cancel(&id);
    }
    /// The pieces an item is made of, in order.
    pub fn shelf_pieces(&self, id: String) -> Result<Vec<ShelfPiece>, Failure> {
        Ok(self
            .0
            .shelf_pieces(&id)?
            .into_iter()
            .map(|p| ShelfPiece {
                file: p.file,
                offset: shelf_size(p.offset),
                length: p.length,
                plain: p.plain,
            })
            .collect())
    }
    /// Opens piece `index` of an item from its sealed bytes.
    pub fn shelf_open_piece(
        &self,
        id: String,
        index: u32,
        sealed: Vec<u8>,
    ) -> Result<Vec<u8>, Failure> {
        Ok(self.0.shelf_open_piece(&id, index, &sealed)?)
    }
    /// An item's file from its pieces opened end to end: the original
    /// JPEG of a `jpeg_jxl` item, a fresh PNG of a `png_jxl_pixels` one,
    /// checked.
    pub fn shelf_original(&self, id: String, stored: Vec<u8>) -> Result<Vec<u8>, Failure> {
        Ok(self.0.shelf_original(&id, &stored)?)
    }
    /// Library's settings the core keeps.
    pub fn shelf_settings(&self) -> Result<ShelfSettings, Failure> {
        Ok(self.0.shelf_settings()?.into())
    }
    /// Records whether the person agrees that a PNG may be kept as its
    /// pixels.
    pub fn shelf_set_png_pixels(&self, agreed: bool) -> Result<ShelfSettings, Failure> {
        Ok(self.0.shelf_set_png_pixels(agreed)?.into())
    }
    /// Every file the library keeps on this device.
    pub fn shelf_files(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.shelf_files()?)
    }
    /// A book's chapters, from its whole file.
    pub fn shelf_book_chapters(&self, bytes: Vec<u8>) -> Result<Vec<ShelfChapter>, Failure> {
        Ok(self
            .0
            .shelf_book_chapters(&bytes)?
            .into_iter()
            .map(|c| ShelfChapter {
                title: c.title,
                text: c.text,
            })
            .collect())
    }
    /// One item, deleted or not.
    pub fn shelf_item(&self, id: String) -> Result<Option<ShelfItem>, Failure> {
        Ok(self.0.shelf_item(&id)?.map(shelf_item_out))
    }
    /// The items on the shelf.
    pub fn shelf_items(&self, filter: ShelfFilter) -> Result<Vec<ShelfItem>, Failure> {
        let filter = dutiva_core::shelf::ShelfFilter {
            kind: filter.kind,
            collection: filter.collection,
            sort: filter.sort,
        };
        Ok(self
            .0
            .shelf_items(&filter)?
            .into_iter()
            .map(shelf_item_out)
            .collect())
    }
    /// An item's thumbnail (a JPEG), if it has one.
    pub fn shelf_thumbnail(&self, id: String) -> Result<Option<Vec<u8>>, Failure> {
        Ok(self.0.shelf_thumbnail(&id)?)
    }
    /// Changes an item's title, tags, notes and author.
    pub fn shelf_update(&self, id: String, edit: ShelfEdit) -> Result<ShelfItem, Failure> {
        let edit = dutiva_core::shelf::ShelfEdit {
            title: edit.title,
            tags: edit.tags,
            notes: edit.notes,
            author: edit.author,
        };
        Ok(shelf_item_out(self.0.shelf_update(&id, edit)?))
    }
    /// Keeps where an item was left off.
    pub fn shelf_set_left_off(
        &self,
        id: String,
        locator: String,
        fraction: f64,
    ) -> Result<(), Failure> {
        Ok(self.0.shelf_set_left_off(&id, &locator, fraction)?)
    }
    /// Moves an item to Recently deleted.
    pub fn shelf_delete(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.shelf_delete(&id)?)
    }
    /// Brings an item back from Recently deleted.
    pub fn shelf_restore(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.shelf_restore(&id)?)
    }
    /// What is in Recently deleted.
    pub fn shelf_deleted(&self) -> Result<Vec<ShelfItem>, Failure> {
        Ok(self
            .0
            .shelf_deleted()?
            .into_iter()
            .map(shelf_item_out)
            .collect())
    }
    /// Deletes an item for good; the app removes the files returned.
    pub fn shelf_delete_forever(&self, id: String) -> Result<Vec<String>, Failure> {
        Ok(self.0.shelf_delete_forever(&id)?)
    }
    /// Removes what has waited out Recently deleted; the app removes their files.
    pub fn shelf_sweep(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.shelf_sweep()?)
    }
    /// Items matching every word of `query`, best first.
    pub fn shelf_search(&self, query: String) -> Result<Vec<ShelfHit>, Failure> {
        Ok(self
            .0
            .shelf_search(&query)?
            .into_iter()
            .map(|h| ShelfHit {
                item: shelf_item_out(h.item),
                snippet: h.snippet,
            })
            .collect())
    }
    /// Every collection, by name.
    pub fn shelf_collections(&self) -> Result<Vec<ShelfCollection>, Failure> {
        Ok(self
            .0
            .shelf_collections()?
            .into_iter()
            .map(|c| ShelfCollection {
                id: c.id,
                name: c.name,
                items: c.items,
            })
            .collect())
    }
    /// Makes a collection (no `id`) or renames one.
    pub fn shelf_save_collection(
        &self,
        id: Option<String>,
        name: String,
    ) -> Result<ShelfCollection, Failure> {
        let c = self.0.shelf_save_collection(id.as_deref(), &name)?;
        Ok(ShelfCollection {
            id: c.id,
            name: c.name,
            items: c.items,
        })
    }
    /// Deletes a collection; its items stay.
    pub fn shelf_delete_collection(&self, id: String) -> Result<(), Failure> {
        Ok(self.0.shelf_delete_collection(&id)?)
    }
    /// Puts an item in a collection, or takes it out.
    pub fn shelf_set_in_collection(
        &self,
        item: String,
        collection: String,
        member: bool,
    ) -> Result<(), Failure> {
        Ok(self.0.shelf_set_in_collection(&item, &collection, member)?)
    }
    /// A top-level MP4 box's header, from the bytes at its start.
    pub fn shelf_mp4_box(&self, head: Vec<u8>) -> Result<Option<ShelfBox>, Failure> {
        Ok(self.0.shelf_mp4_box(&head)?.map(|b| ShelfBox {
            kind: b.kind,
            header: b.header,
            size: shelf_size(b.size),
        }))
    }
    /// Opens an MP4 for streaming from its index (the whole `moov` box).
    pub fn shelf_stream_open(&self, id: String, moov: Vec<u8>) -> Result<ShelfStream, Failure> {
        let s = self.0.shelf_stream_open(&id, &moov)?;
        Ok(ShelfStream {
            mime: s.mime,
            init: s.init,
            duration_ms: shelf_ms(s.duration_ms),
            starts_ms: s.starts_ms.into_iter().map(shelf_ms).collect(),
        })
    }
    /// Fragment `index` of an open stream.
    pub fn shelf_stream_fragment(&self, id: String, index: u32) -> Result<ShelfFragment, Failure> {
        let f = self.0.shelf_stream_fragment(&id, index)?;
        Ok(ShelfFragment {
            head: f.head,
            ranges: f
                .ranges
                .into_iter()
                .map(|r| ShelfSpan {
                    offset: shelf_size(r.offset),
                    length: r.length,
                })
                .collect(),
        })
    }
    /// Closes a stream.
    pub fn shelf_stream_close(&self, id: String) {
        self.0.shelf_stream_close(&id);
    }
    /// The chunks to recompact now, given the device's state: charging,
    /// an unmetered network, and how long it has been idle.
    pub fn shelf_recompact_due(
        &self,
        charging: bool,
        unmetered: bool,
        idle_secs: u32,
    ) -> Result<Vec<String>, Failure> {
        Ok(self.0.shelf_recompact_due(charging, unmetered, idle_secs)?)
    }
    /// A chunk's checked replacement to write over its file, or none when
    /// recompacting it isn't worth it.
    pub fn shelf_recompact_chunk(
        &self,
        name: String,
        sealed: Vec<u8>,
    ) -> Result<Option<ShelfFile>, Failure> {
        Ok(self
            .0
            .shelf_recompact_chunk(&name, &sealed)?
            .map(|f| ShelfFile {
                name: f.name,
                bytes: f.bytes,
            }))
    }
    /// Records that a recompacted chunk was written over its file.
    pub fn shelf_recompact_kept(&self, name: String) -> Result<(), Failure> {
        Ok(self.0.shelf_recompact_kept(&name)?)
    }
    /// What the library holds on this device.
    pub fn shelf_usage(&self) -> Result<ShelfUsage, Failure> {
        let u = self.0.shelf_usage()?;
        Ok(ShelfUsage {
            items: u.items,
            bytes: shelf_size(u.bytes),
            deleted_items: u.deleted_items,
            deleted_bytes: shelf_size(u.deleted_bytes),
            stored: shelf_size(u.stored),
        })
    }
    /// Where an item is kept: `device` (this device only) or `own` (its
    /// sealed pieces and record sync to the person's own server).
    /// `Rejected` (`bad_place`, `not_set`); `InvalidShelf` (`not_found`).
    pub fn shelf_set_place(&self, id: String, place: String) -> Result<ShelfItem, Failure> {
        Ok(shelf_item_out(self.0.shelf_set_place(&id, &place)?))
    }
    /// The person's own storage, if set up.
    pub fn shelf_own(&self) -> Result<Option<OwnSite>, Failure> {
        Ok(self.0.shelf_own()?.map(OwnSite::from))
    }
    /// Sets up (or replaces) the person's own storage: the endpoint —
    /// `https`, or `http` at a private address only — the bucket, a key
    /// prefix, the signing region (`""` for `us-east-1`), the access key
    /// pair and whether new items go there by default. `Rejected`
    /// (`bad_address`, `not_private`, `empty_key`).
    #[allow(clippy::too_many_arguments)] // a site's fields, set as one
    pub fn shelf_own_set(
        &self,
        url: String,
        bucket: String,
        prefix: String,
        region: String,
        key_id: String,
        secret: String,
        by_default: bool,
    ) -> Result<OwnSite, Failure> {
        Ok(self
            .0
            .shelf_own_set(
                &url, &bucket, &prefix, &region, &key_id, &secret, by_default,
            )?
            .into())
    }
    /// "Test the connection": lists the bucket's first key. `Rejected`
    /// (`not_set`, `wrong_key`, `no_bucket`), `Offline` when it can't be
    /// reached.
    pub fn shelf_own_test(&self) -> Result<(), Failure> {
        Ok(self.0.shelf_own_test()?)
    }
    /// Forgets the person's own storage (the secret included). Items
    /// stay where they are; nothing is removed from the server.
    pub fn shelf_own_clear(&self) -> Result<(), Failure> {
        Ok(self.0.shelf_own_clear()?)
    }
    /// The chunk files whose sealed bytes the app should hand to
    /// `shelf_own_put`: every chunk an `own` item's manifest names that
    /// the server isn't known to hold yet.
    pub fn shelf_own_uploads(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.shelf_own_uploads()?)
    }
    /// Sends one chunk file to the person's server (the bytes the app
    /// read from its own copy). `Rejected` (`not_set`, `bad_name`).
    pub fn shelf_own_put(&self, name: String, bytes: Vec<u8>) -> Result<(), Failure> {
        Ok(self.0.shelf_own_put(&name, &bytes)?)
    }
    /// Reads one piece of an `own` item: the sealed bytes fetched from
    /// the person's server, opened to the plaintext.
    /// `InvalidShelf` (`not_found`, `not_own`).
    pub fn shelf_fetch(&self, id: String, index: u32) -> Result<Vec<u8>, Failure> {
        Ok(self.0.shelf_fetch(&id, index)?)
    }
    /// Pushes what changed here, pulls what changed on the person's
    /// server, and applies forgets. `Rejected` (`not_set`), `Offline`
    /// when it can't be reached.
    pub fn shelf_own_sync(&self) -> Result<OwnSync, Failure> {
        let s = self.0.shelf_own_sync()?;
        Ok(OwnSync {
            pushed: s.pushed,
            pulled: s.pulled,
            removed: s.removed,
        })
    }
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_settings()?.into())
    }
    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `Rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_level(&level)?.into())
    }
    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_paused(paused)?.into())
    }
    /// Lets a kind of action run on its own, or stops it.
    /// `Rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_act(&kind, on)?.into())
    }
    /// How many actions of one kind may run on their own in a day.
    /// `Rejected` (`out_of_range`).
    pub fn agent_set_daily_max(&self, max: u32) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_daily_max(max)?.into())
    }
    /// How far a kind of action may go now: `off`, `suggest`, `prepare`
    /// or `act`. `Rejected` (`unknown_kind`).
    pub fn agent_effective(&self, kind: String) -> Result<String, Failure> {
        Ok(self.0.agent_effective(&kind)?.as_str().to_owned())
    }
    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun, Failure> {
        let r = self.0.agent_run()?;
        Ok(AgentRun {
            proposed: r.proposed,
            done: r.done,
            expired: r.expired,
        })
    }
    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun, Failure> {
        let r = self.0.agent_ask()?;
        Ok(AgentRun {
            proposed: r.proposed,
            done: r.done,
            expired: r.expired,
        })
    }
    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self
            .0
            .agent_proposals()?
            .into_iter()
            .map(Into::into)
            .collect())
    }
    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self
            .0
            .agent_log(limit)?
            .into_iter()
            .map(Into::into)
            .collect())
    }
    /// Applies a pending proposal, as the person. `Rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_approve(&id)?.into())
    }
    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `Rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_decline(&id)?.into())
    }
    /// Takes back what a proposal did. `Rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_undo(&id)?.into())
    }
    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `Rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_later(&id, days)?.into())
    }
    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `Rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_mute(&id)?.into())
    }
    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_unmute(&action)?.into())
    }
    /// The weekly look's day, 1 (Monday) to 7, or none. `Rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_weekly(day)?.into())
    }
}

#[cfg(test)]
mod tests {
    use super::{LibraryCore, ShelfFilter};

    #[test]
    fn the_product_object_imports_and_reads_a_file() {
        let path = std::env::temp_dir().join(format!(
            "dutiva-library-product-{}-{}.db",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .expect("time")
                .as_nanos()
        ));
        let core = LibraryCore::open_library(
            path.to_string_lossy().into_owned(),
            vec![7; 32],
            vec![9; 32],
        )
        .expect("open library product core");

        assert!(
            core.shelf_items(ShelfFilter {
                kind: None,
                collection: None,
                sort: None,
            })
            .expect("read empty shelf")
            .is_empty()
        );
        let _ = core.agent_settings().expect("read assistant settings");

        let import = core
            .shelf_import_begin("hello.txt".to_owned(), 5, b"hello".to_vec())
            .expect("begin import");
        let _ = core
            .shelf_import_chunk(import.id.clone(), 0, b"hello".to_vec())
            .expect("import chunk");
        let _ = core
            .shelf_import_flush(import.id.clone())
            .expect("flush import");
        let item = core.shelf_import_finish(import.id).expect("finish import");
        assert!(core.shelf_item(item.id).expect("read item").is_some());

        drop(core);
        let _ = std::fs::remove_file(path);
    }
}
