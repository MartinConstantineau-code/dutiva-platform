//! Library's product surface: the shelf, the person's own storage and
//! how much Library's help may do. It delegates to the monolithic bridge
//! while the facade migration is under way (ADR-0031); no rule lives here.

use crate::api::core::{
    AgentProposal, AgentRun, AgentSettings, DutivaCore, Failure, OwnSite, OwnSync, ShelfBox,
    ShelfChapter, ShelfCollection, ShelfEdit, ShelfFile, ShelfFilter, ShelfFragment, ShelfHit,
    ShelfImport, ShelfItem, ShelfPiece, ShelfSettings, ShelfStream, ShelfUsage,
};
use flutter_rust_bridge::frb;

/// The Library product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct LibraryCore(DutivaCore);

impl LibraryCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        DutivaCore::restore_vault_snapshot(db_path, bytes)
    }

    /// The vault's bytes at rest, still encrypted.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>, Failure> {
        self.0.vault_snapshot()
    }

    /// How many changes the vault has taken since it opened.
    pub fn vault_changes(&self) -> u64 {
        self.0.vault_changes()
    }

    /// Opens Dutiva Library with its store key and item key.
    pub fn open_library(
        db_path: String,
        key: Vec<u8>,
        library_key: Vec<u8>,
    ) -> Result<Self, Failure> {
        DutivaCore::open_library(db_path, key, library_key).map(Self)
    }

    pub fn shelf_import_begin(
        &self,
        file_name: String,
        size: i64,
        head: Vec<u8>,
    ) -> Result<ShelfImport, Failure> {
        self.0.shelf_import_begin(file_name, size, head)
    }

    pub fn shelf_import_chunk(
        &self,
        id: String,
        index: u32,
        plain: Vec<u8>,
    ) -> Result<Vec<ShelfFile>, Failure> {
        self.0.shelf_import_chunk(id, index, plain)
    }

    pub fn shelf_import_flush(&self, id: String) -> Result<Vec<ShelfFile>, Failure> {
        self.0.shelf_import_flush(id)
    }

    pub fn shelf_import_finish(&self, id: String) -> Result<ShelfItem, Failure> {
        self.0.shelf_import_finish(id)
    }

    pub fn shelf_import_cancel(&self, id: String) {
        self.0.shelf_import_cancel(id)
    }

    pub fn shelf_pieces(&self, id: String) -> Result<Vec<ShelfPiece>, Failure> {
        self.0.shelf_pieces(id)
    }

    pub fn shelf_open_piece(
        &self,
        id: String,
        index: u32,
        sealed: Vec<u8>,
    ) -> Result<Vec<u8>, Failure> {
        self.0.shelf_open_piece(id, index, sealed)
    }

    pub fn shelf_original(&self, id: String, stored: Vec<u8>) -> Result<Vec<u8>, Failure> {
        self.0.shelf_original(id, stored)
    }

    pub fn shelf_settings(&self) -> Result<ShelfSettings, Failure> {
        self.0.shelf_settings()
    }

    pub fn shelf_set_png_pixels(&self, agreed: bool) -> Result<ShelfSettings, Failure> {
        self.0.shelf_set_png_pixels(agreed)
    }

    pub fn shelf_files(&self) -> Result<Vec<String>, Failure> {
        self.0.shelf_files()
    }

    pub fn shelf_book_chapters(&self, bytes: Vec<u8>) -> Result<Vec<ShelfChapter>, Failure> {
        self.0.shelf_book_chapters(bytes)
    }

    pub fn shelf_item(&self, id: String) -> Result<Option<ShelfItem>, Failure> {
        self.0.shelf_item(id)
    }

    pub fn shelf_items(&self, filter: ShelfFilter) -> Result<Vec<ShelfItem>, Failure> {
        self.0.shelf_items(filter)
    }

    pub fn shelf_thumbnail(&self, id: String) -> Result<Option<Vec<u8>>, Failure> {
        self.0.shelf_thumbnail(id)
    }

    pub fn shelf_update(&self, id: String, edit: ShelfEdit) -> Result<ShelfItem, Failure> {
        self.0.shelf_update(id, edit)
    }

    pub fn shelf_set_left_off(
        &self,
        id: String,
        locator: String,
        fraction: f64,
    ) -> Result<(), Failure> {
        self.0.shelf_set_left_off(id, locator, fraction)
    }

    pub fn shelf_delete(&self, id: String) -> Result<(), Failure> {
        self.0.shelf_delete(id)
    }

    pub fn shelf_restore(&self, id: String) -> Result<(), Failure> {
        self.0.shelf_restore(id)
    }

    pub fn shelf_deleted(&self) -> Result<Vec<ShelfItem>, Failure> {
        self.0.shelf_deleted()
    }

    pub fn shelf_delete_forever(&self, id: String) -> Result<Vec<String>, Failure> {
        self.0.shelf_delete_forever(id)
    }

    pub fn shelf_sweep(&self) -> Result<Vec<String>, Failure> {
        self.0.shelf_sweep()
    }

    pub fn shelf_search(&self, query: String) -> Result<Vec<ShelfHit>, Failure> {
        self.0.shelf_search(query)
    }

    pub fn shelf_collections(&self) -> Result<Vec<ShelfCollection>, Failure> {
        self.0.shelf_collections()
    }

    pub fn shelf_save_collection(
        &self,
        id: Option<String>,
        name: String,
    ) -> Result<ShelfCollection, Failure> {
        self.0.shelf_save_collection(id, name)
    }

    pub fn shelf_delete_collection(&self, id: String) -> Result<(), Failure> {
        self.0.shelf_delete_collection(id)
    }

    pub fn shelf_set_in_collection(
        &self,
        item: String,
        collection: String,
        member: bool,
    ) -> Result<(), Failure> {
        self.0.shelf_set_in_collection(item, collection, member)
    }

    pub fn shelf_mp4_box(&self, head: Vec<u8>) -> Result<Option<ShelfBox>, Failure> {
        self.0.shelf_mp4_box(head)
    }

    pub fn shelf_stream_open(&self, id: String, moov: Vec<u8>) -> Result<ShelfStream, Failure> {
        self.0.shelf_stream_open(id, moov)
    }

    pub fn shelf_stream_fragment(&self, id: String, index: u32) -> Result<ShelfFragment, Failure> {
        self.0.shelf_stream_fragment(id, index)
    }

    pub fn shelf_stream_close(&self, id: String) {
        self.0.shelf_stream_close(id)
    }

    pub fn shelf_recompact_due(
        &self,
        charging: bool,
        unmetered: bool,
        idle_secs: u32,
    ) -> Result<Vec<String>, Failure> {
        self.0.shelf_recompact_due(charging, unmetered, idle_secs)
    }

    pub fn shelf_recompact_chunk(
        &self,
        name: String,
        sealed: Vec<u8>,
    ) -> Result<Option<ShelfFile>, Failure> {
        self.0.shelf_recompact_chunk(name, sealed)
    }

    pub fn shelf_recompact_kept(&self, name: String) -> Result<(), Failure> {
        self.0.shelf_recompact_kept(name)
    }

    pub fn shelf_usage(&self) -> Result<ShelfUsage, Failure> {
        self.0.shelf_usage()
    }

    pub fn shelf_set_place(&self, id: String, place: String) -> Result<ShelfItem, Failure> {
        self.0.shelf_set_place(id, place)
    }

    pub fn shelf_own(&self) -> Result<Option<OwnSite>, Failure> {
        self.0.shelf_own()
    }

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
        self.0
            .shelf_own_set(url, bucket, prefix, region, key_id, secret, by_default)
    }

    pub fn shelf_own_test(&self) -> Result<(), Failure> {
        self.0.shelf_own_test()
    }

    pub fn shelf_own_clear(&self) -> Result<(), Failure> {
        self.0.shelf_own_clear()
    }

    pub fn shelf_own_uploads(&self) -> Result<Vec<String>, Failure> {
        self.0.shelf_own_uploads()
    }

    pub fn shelf_own_put(&self, name: String, bytes: Vec<u8>) -> Result<(), Failure> {
        self.0.shelf_own_put(name, bytes)
    }

    pub fn shelf_fetch(&self, id: String, index: u32) -> Result<Vec<u8>, Failure> {
        self.0.shelf_fetch(id, index)
    }

    pub fn shelf_own_sync(&self) -> Result<OwnSync, Failure> {
        self.0.shelf_own_sync()
    }

    pub fn agent_settings(&self) -> Result<AgentSettings, Failure> {
        self.0.agent_settings()
    }

    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings, Failure> {
        self.0.agent_set_level(level)
    }

    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings, Failure> {
        self.0.agent_set_paused(paused)
    }

    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings, Failure> {
        self.0.agent_set_act(kind, on)
    }

    pub fn agent_set_daily_max(&self, max: u32) -> Result<AgentSettings, Failure> {
        self.0.agent_set_daily_max(max)
    }

    pub fn agent_effective(&self, kind: String) -> Result<String, Failure> {
        self.0.agent_effective(kind)
    }

    pub fn agent_run(&self) -> Result<AgentRun, Failure> {
        self.0.agent_run()
    }

    pub fn agent_ask(&self) -> Result<AgentRun, Failure> {
        self.0.agent_ask()
    }

    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>, Failure> {
        self.0.agent_proposals()
    }

    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>, Failure> {
        self.0.agent_log(limit)
    }

    pub fn agent_approve(&self, id: String) -> Result<AgentProposal, Failure> {
        self.0.agent_approve(id)
    }

    pub fn agent_decline(&self, id: String) -> Result<AgentProposal, Failure> {
        self.0.agent_decline(id)
    }

    pub fn agent_undo(&self, id: String) -> Result<AgentProposal, Failure> {
        self.0.agent_undo(id)
    }

    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal, Failure> {
        self.0.agent_later(id, days)
    }

    pub fn agent_mute(&self, id: String) -> Result<AgentSettings, Failure> {
        self.0.agent_mute(id)
    }

    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings, Failure> {
        self.0.agent_unmute(action)
    }

    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings, Failure> {
        self.0.agent_set_weekly(day)
    }
}
