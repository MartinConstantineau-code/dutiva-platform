//! Library's product surface: the shelf, the person's own storage and
//! how much Library's help may do. It adapts the owned
//! `dutiva_core::LibraryCore` (ADR-0031); no rule lives here.

use crate::api::core::{Failure, FailureKind};
use flutter_rust_bridge::frb;
use std::path::Path;

use dutiva_core::LibraryCore as DutivaLibraryCore;

// flutter_rust_bridge's mirrors let this adapter use the facade's own
// records without copying them. The shelf placeholder shapes below are
// compile-checked against these re-exports; the shared assistant mirrors
// stay in the monolithic surface so their Dart type identity stays canonical
// during the product migration.
pub use dutiva_core::agent::{AgentCap, AgentProposal, AgentRun, AgentSettings, AgentStep};

pub use dutiva_core::shelf::{
    LibraryDevice, LibraryDeviceRegistration, LibraryHostedUpload, LibraryHostedUsage,
    LibraryMetadataSync, LibrarySignOutSummary, ShelfBox, ShelfChapter, ShelfCollection, ShelfEdit,
    ShelfFile, ShelfFilter, ShelfFragment, ShelfHit, ShelfImport, ShelfItem, ShelfPiece,
    ShelfPosition, ShelfSettings, ShelfSpan, ShelfStream, ShelfUsage,
};
pub use dutiva_core::shelf_backup::{
    BackupFile, BackupInfo, BackupJob, BackupManifest, BackupPart, BackupPayload,
};
pub use dutiva_core::shelf_own::{OwnSite, OwnSync};

#[frb(mirror(BackupPart))]
pub struct _BackupPart {
    pub object: String,
    pub len: u64,
    pub blake3: String,
}

#[frb(mirror(BackupPayload))]
pub struct _BackupPayload {
    pub len: u64,
    pub parts: Vec<BackupPart>,
}

#[frb(mirror(BackupFile))]
pub struct _BackupFile {
    pub name: String,
    pub len: u64,
    pub parts: Vec<BackupPart>,
}

#[frb(mirror(BackupManifest))]
pub struct _BackupManifest {
    pub v: u8,
    pub created_at: String,
    pub store_key: String,
    pub scrubbed: Vec<String>,
    pub vault: BackupPayload,
    pub files: Vec<BackupFile>,
}

#[frb(mirror(BackupInfo))]
pub struct _BackupInfo {
    pub id: String,
    pub created_at: String,
    pub files: u32,
    pub bytes: u64,
}

#[frb(mirror(BackupJob))]
pub struct _BackupJob {
    pub id: String,
    pub created_at: String,
    pub files: Vec<String>,
    pub vault_len: u64,
    pub vault_parts: u32,
    pub uploaded_parts: u32,
    pub part_size: u32,
}

#[frb(mirror(ShelfChapter))]
pub struct _ShelfChapter {
    pub title: String,
    pub text: String,
}

#[frb(mirror(ShelfPosition))]
pub struct _ShelfPosition {
    pub locator: String,
    pub fraction: f64,
    pub at: String,
}

#[frb(mirror(ShelfItem))]
pub struct _ShelfItem {
    pub id: String,
    pub kind: String,
    pub mime: String,
    pub playable: bool,
    pub title: String,
    pub file_name: String,
    pub size: u64,
    pub place: String,
    pub format: u8,
    pub transform: String,
    pub tags: Vec<String>,
    pub notes: String,
    pub author: Option<String>,
    pub pages: Option<u32>,
    pub left_off: Option<ShelfPosition>,
    pub has_thumbnail: bool,
    pub collections: Vec<String>,
    pub added_at: String,
    pub updated_at: String,
    pub deleted_at: Option<String>,
    pub purge_at: Option<String>,
}

#[frb(mirror(ShelfImport))]
pub struct _ShelfImport {
    pub id: String,
    pub kind: String,
    pub mime: String,
    pub slices: u32,
    pub slice_size: u32,
}

#[frb(mirror(ShelfFile))]
pub struct _ShelfFile {
    pub name: String,
    pub bytes: Vec<u8>,
}

#[frb(mirror(ShelfPiece))]
pub struct _ShelfPiece {
    pub file: String,
    pub offset: u64,
    pub length: u32,
    pub plain: u32,
}

#[frb(mirror(ShelfSpan))]
pub struct _ShelfSpan {
    pub offset: u64,
    pub length: u32,
}

#[frb(mirror(ShelfFilter))]
pub struct _ShelfFilter {
    pub kind: Option<String>,
    pub collection: Option<String>,
    pub sort: Option<String>,
}

#[frb(mirror(ShelfEdit))]
pub struct _ShelfEdit {
    pub title: String,
    pub tags: Vec<String>,
    pub notes: String,
    pub author: Option<String>,
}

#[frb(mirror(ShelfHit))]
pub struct _ShelfHit {
    pub item: ShelfItem,
    pub snippet: String,
}

#[frb(mirror(ShelfCollection))]
pub struct _ShelfCollection {
    pub id: String,
    pub name: String,
    pub items: u32,
}

#[frb(mirror(LibraryDevice))]
pub struct _LibraryDevice {
    pub id: String,
    pub label: String,
    pub registered_at: String,
    pub revoked: bool,
}

#[frb(mirror(LibrarySignOutSummary))]
pub struct _LibrarySignOutSummary {
    pub device_items: u32,
    pub own_items: u32,
    pub synced_items: u32,
    pub waiting_work: u32,
}

#[frb(mirror(LibraryDeviceRegistration))]
pub struct _LibraryDeviceRegistration {
    pub id: String,
    pub label: String,
    pub registered: bool,
}

#[frb(mirror(LibraryMetadataSync))]
pub struct _LibraryMetadataSync {
    pub pulled: u32,
    pub pushed: u32,
    pub conflicts: u32,
}

#[frb(mirror(LibraryHostedUsage))]
pub struct _LibraryHostedUsage {
    pub allowance_bytes: u64,
    pub stored_bytes: u64,
    pub metadata_bytes: u64,
    pub updated_at: String,
}

#[frb(mirror(LibraryHostedUpload))]
pub struct _LibraryHostedUpload {
    pub item_id: String,
    pub chunks: Vec<String>,
}

#[frb(mirror(ShelfBox))]
pub struct _ShelfBox {
    pub kind: String,
    pub header: u32,
    pub size: u64,
}

#[frb(mirror(ShelfStream))]
pub struct _ShelfStream {
    pub mime: String,
    pub init: Vec<u8>,
    pub duration_ms: u64,
    pub starts_ms: Vec<u64>,
}

#[frb(mirror(ShelfFragment))]
pub struct _ShelfFragment {
    pub head: Vec<u8>,
    pub ranges: Vec<ShelfSpan>,
}

#[frb(mirror(ShelfSettings))]
pub struct _ShelfSettings {
    pub can_transform: bool,
    pub png_pixels: bool,
    pub large_uploads_on_metered: bool,
}

#[frb(mirror(ShelfUsage))]
pub struct _ShelfUsage {
    pub items: u32,
    pub bytes: u64,
    pub deleted_items: u32,
    pub deleted_bytes: u64,
    pub stored: u64,
}

#[frb(mirror(OwnSite))]
pub struct _OwnSite {
    pub url: String,
    pub bucket: String,
    pub prefix: String,
    pub region: String,
    pub key_id: String,
    pub has_key: bool,
    pub by_default: bool,
}

#[frb(mirror(OwnSync))]
pub struct _OwnSync {
    pub pushed: u32,
    pub pulled: u32,
    pub removed: u32,
}

/// The Library product core. Thread-safe; hold one for the app's lifetime.
#[frb(opaque)]
pub struct LibraryCore(DutivaLibraryCore);

impl LibraryCore {
    /// Puts a vault's saved bytes back before it is opened (the browser).
    pub fn restore_vault_snapshot(db_path: String, bytes: Vec<u8>) -> Result<(), Failure> {
        DutivaLibraryCore::restore_vault_snapshot(Path::new(&db_path), &bytes).map_err(Into::into)
    }

    /// Opens a temporary in-memory restore reader for validated backup downloads.
    pub fn open_backup_reader(library_key: Vec<u8>) -> Result<Self, Failure> {
        let library_key: [u8; 32] = library_key.try_into().map_err(|_| Failure {
            kind: FailureKind::InvalidShelf,
            code: "bad_key".into(),
        })?;
        Ok(Self(DutivaLibraryCore::open_backup_reader(&library_key)?))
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
    /// Opens Dutiva Library against its Supabase project. Until a
    /// founder-authorized project exists, callers use a disposable local
    /// project's URL and anon key.
    pub fn open_hosted(
        db_path: String,
        key: Vec<u8>,
        library_key: Vec<u8>,
        url: String,
        anon_key: String,
    ) -> Result<Self, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(crate::api::core::FailureKind::StoreLocked))?;
        let library_key: [u8; 32] = library_key
            .try_into()
            .map_err(|_| Failure::of(crate::api::core::FailureKind::StoreLocked))?;
        DutivaLibraryCore::open_hosted(Path::new(&db_path), &key, &library_key, &url, &anon_key)
            .map(Self)
            .map_err(Into::into)
    }

    /// Validates and canonicalizes a member-controlled portable endpoint.
    pub fn portable_endpoint_base(endpoint_url: String) -> Result<String, Failure> {
        Ok(DutivaLibraryCore::portable_endpoint_base(&endpoint_url)?)
    }

    /// Opens Dutiva Library against a member-controlled portable endpoint.
    pub fn open_portable(
        db_path: String,
        key: Vec<u8>,
        library_key: Vec<u8>,
        endpoint_url: String,
    ) -> Result<Self, Failure> {
        let key: [u8; 32] = key
            .try_into()
            .map_err(|_| Failure::of(crate::api::core::FailureKind::StoreLocked))?;
        let library_key: [u8; 32] = library_key
            .try_into()
            .map_err(|_| Failure::of(crate::api::core::FailureKind::StoreLocked))?;
        DutivaLibraryCore::open_portable(Path::new(&db_path), &key, &library_key, &endpoint_url)
            .map(Self)
            .map_err(Into::into)
    }

    /// Claims one portable pairing secret and adopts its device credential.
    /// A signed-out already-owned vault uses it as replacement-device endpoint
    /// access recovery; key transfer remains separate.
    pub fn library_pair_portable(&self, pairing_secret: String) -> Result<(), Failure> {
        Ok(self.0.library_pair_portable(&pairing_secret)?)
    }

    /// Replaces the endpoint before pairing, abandoning any unfinished claim.
    pub fn library_replace_unpaired_portable_endpoint(
        &self,
        endpoint_url: String,
    ) -> Result<String, Failure> {
        Ok(self
            .0
            .library_replace_unpaired_portable_endpoint(&endpoint_url)?)
    }

    /// Writes the exact portable pairing claim before its first network use.
    pub fn library_prepare_portable_pairing(&self, pairing_secret: String) -> Result<(), Failure> {
        Ok(self.0.library_prepare_portable_pairing(&pairing_secret)?)
    }

    /// Sends the durable exact portable pairing claim and adopts its credential.
    pub fn library_finish_portable_pairing(&self, pairing_secret: String) -> Result<(), Failure> {
        Ok(self.0.library_finish_portable_pairing(&pairing_secret)?)
    }

    /// Starts a sign-in code for the member's email.
    pub fn request_code(&self, email: String) -> Result<(), Failure> {
        Ok(self.0.request_code(&email)?)
    }

    /// Verifies the emailed sign-in code.
    pub fn verify_code(&self, email: String, code: String) -> Result<(), Failure> {
        Ok(self.0.verify_code(&email, &code)?)
    }

    /// Accepts the emailed sign-in link's landing URL.
    pub fn accept_link(&self, url: String) -> Result<(), Failure> {
        Ok(self.0.accept_link(&url)?)
    }

    /// The signed-in email, if there is one.
    pub fn signed_in_email(&self) -> Result<Option<String>, Failure> {
        Ok(self.0.signed_in_email()?)
    }

    /// Counts what a safe sign-out confirmation must distinguish.
    pub fn library_sign_out_summary(&self) -> Result<LibrarySignOutSummary, Failure> {
        Ok(self.0.library_sign_out_summary()?)
    }

    /// Ends this hosted sign-in without erasing the library.
    pub fn library_sign_out(&self) -> Result<(), Failure> {
        Ok(self.0.library_sign_out()?)
    }

    /// Erases the hosted account, wipes this device's vault, and rekeys it;
    /// the caller must persist the fresh recovery key and remove sealed files.
    pub fn library_erase_account(&self) -> Result<(), Failure> {
        Ok(self.0.library_erase_account()?)
    }

    /// Registers this device for Library's hosted ciphertext sync.
    pub fn library_register_device(&self, label: String) -> Result<String, Failure> {
        Ok(self.0.library_register_device(&label)?)
    }

    /// This vault's durable hosted device registration state. Works offline.
    pub fn library_device_registration(
        &self,
    ) -> Result<Option<LibraryDeviceRegistration>, Failure> {
        Ok(self.0.library_device_registration()?)
    }

    /// Reads hosted devices with their ciphertext labels opened locally.
    pub fn library_devices(&self) -> Result<Vec<LibraryDevice>, Failure> {
        Ok(self.0.library_devices()?)
    }

    /// Renames one active hosted device through ciphertext-only exact retry.
    pub fn library_rename_device(&self, device_id: String, label: String) -> Result<(), Failure> {
        Ok(self.0.library_rename_device(&device_id, &label)?)
    }

    /// Revokes another active hosted device's current registration through exact retry.
    pub fn library_revoke_device(&self, device_id: String) -> Result<(), Failure> {
        Ok(self.0.library_revoke_device(&device_id)?)
    }

    /// Reads the server-maintained hosted storage gauge for member-facing presentation.
    /// The server remains the upload enforcement boundary.
    pub fn library_hosted_usage(&self) -> Result<LibraryHostedUsage, Failure> {
        Ok(self.0.library_hosted_usage()?)
    }

    /// Synchronizes collection and item metadata with the hosted Library backend.
    /// Object bytes for a dirty item must be committed before its item upsert.
    pub fn library_sync_metadata(&self) -> Result<LibraryMetadataSync, Failure> {
        Ok(self.0.library_sync_metadata()?)
    }

    /// Prepares hosted object manifests and names the sealed chunk files the
    /// app still needs to hand to `library_hosted_put`.
    pub fn library_hosted_uploads(&self) -> Result<Vec<LibraryHostedUpload>, Failure> {
        Ok(self.0.library_hosted_uploads()?)
    }

    /// Marks one declared chunk complete when the hosted server already ledgers its object.
    pub fn library_hosted_complete_present(
        &self,
        item_id: String,
        name: String,
    ) -> Result<bool, Failure> {
        Ok(self.0.library_hosted_complete_present(&item_id, &name)?)
    }

    /// Uploads or completes one sealed chunk for a synced item.
    pub fn library_hosted_put(
        &self,
        item_id: String,
        name: String,
        bytes: Vec<u8>,
        unmetered: bool,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .library_hosted_put(&item_id, &name, &bytes, unmetered)?)
    }

    /// Commits every fully uploaded hosted manifest.
    pub fn library_hosted_commit_uploads(&self) -> Result<u32, Failure> {
        Ok(self.0.library_hosted_commit_uploads()?)
    }

    /// Downloads and authenticates one hosted sealed chunk for the app to write.
    pub fn library_hosted_download(
        &self,
        item_id: String,
        name: String,
    ) -> Result<Vec<u8>, Failure> {
        Ok(self.0.library_hosted_download(&item_id, &name)?)
    }

    /// Confirms written hosted sealed bytes before their generation length is used again.
    pub fn library_hosted_downloaded(
        &self,
        item_id: String,
        name: String,
        bytes: Vec<u8>,
    ) -> Result<(), Failure> {
        Ok(self.0.library_hosted_downloaded(&item_id, &name, &bytes)?)
    }

    /// The library key encoded as the person's recovery code.
    pub fn shelf_recovery_code(&self) -> Result<String, Failure> {
        Ok(self.0.shelf_recovery_code()?)
    }

    /// Decodes a recovery code for the platform's key store before opening
    /// a vault whose key was lost.
    pub fn shelf_recovery_key_bytes(code: String) -> Result<Vec<u8>, Failure> {
        Ok(DutivaLibraryCore::shelf_recovery_key_bytes(&code)?.to_vec())
    }

    /// Adopts a recovery code's key in this empty vault.
    pub fn shelf_adopt_recovery_code(&self, code: String) -> Result<(), Failure> {
        Ok(self.0.shelf_adopt_recovery_code(&code)?)
    }

    /// Starts receiving the library key on this device; the code is the
    /// receiving device's one-time invitation.
    pub fn shelf_transfer_begin(&self) -> Result<String, Failure> {
        Ok(self.0.shelf_transfer_begin()?)
    }

    /// Wraps this device's library key for a receiving device's invitation.
    pub fn shelf_transfer_offer(&self, invitation: String) -> Result<String, Failure> {
        Ok(self.0.shelf_transfer_offer(&invitation)?)
    }

    /// Opens a transfer reply on the receiving device and adopts its key.
    pub fn shelf_transfer_accept(&self, offer: String) -> Result<(), Failure> {
        Ok(self.0.shelf_transfer_accept(&offer)?)
    }

    /// Starts an object-only backup, or resumes its interrupted durable job.
    pub fn shelf_backup_begin(&self) -> Result<BackupJob, Failure> {
        Ok(self.0.shelf_backup_begin()?)
    }

    /// The active interrupted backup job, if one exists.
    pub fn shelf_backup_job(&self) -> Result<Option<BackupJob>, Failure> {
        Ok(self.0.shelf_backup_job()?)
    }

    /// Publishes one captured vault-snapshot part.
    pub fn shelf_backup_put_vault_part(&self, index: u32) -> Result<BackupJob, Failure> {
        Ok(self.0.shelf_backup_put_vault_part(index)?)
    }

    /// Validates and publishes one external sealed-file part.
    pub fn shelf_backup_put_file_part(
        &self,
        name: String,
        index: u32,
        count: u32,
        bytes: Vec<u8>,
    ) -> Result<BackupJob, Failure> {
        Ok(self
            .0
            .shelf_backup_put_file_part(&name, index, count, &bytes)?)
    }

    /// Cancels the active incomplete backup exactly.
    pub fn shelf_backup_cancel(&self) -> Result<(), Failure> {
        Ok(self.0.shelf_backup_cancel()?)
    }

    /// Sweeps expired incomplete backup prefixes without touching complete backups.
    pub fn shelf_backup_sweep(&self) -> Result<u32, Failure> {
        Ok(self.0.shelf_backup_sweep()?)
    }

    /// Validates read-back objects, writes the manifest last, and closes the job.
    pub fn shelf_backup_finish(&self) -> Result<BackupInfo, Failure> {
        Ok(self.0.shelf_backup_finish()?)
    }

    /// Lists complete backups under this library's own-storage root.
    pub fn shelf_backup_list(&self) -> Result<Vec<BackupInfo>, Failure> {
        Ok(self.0.shelf_backup_list()?)
    }

    /// Opens and validates one complete backup manifest.
    pub fn shelf_backup_manifest(&self, id: String) -> Result<BackupManifest, Failure> {
        Ok(self.0.shelf_backup_manifest(&id)?)
    }

    /// Reads one manifest-named object part with hash validation.
    pub fn shelf_backup_part(&self, id: String, object: String) -> Result<Vec<u8>, Failure> {
        Ok(self.0.shelf_backup_part(&id, &object)?)
    }

    /// Downloads the validated scrubbed vault snapshot for an empty-library restore.
    pub fn shelf_backup_restore_vault(&self, id: String) -> Result<Vec<u8>, Failure> {
        Ok(self.0.shelf_backup_restore_vault(&id)?)
    }

    /// Downloads one validated external sealed-file part for a restore.
    pub fn shelf_backup_restore_file_part(
        &self,
        id: String,
        name: String,
        index: u32,
    ) -> Result<Vec<u8>, Failure> {
        Ok(self.0.shelf_backup_restore_file_part(&id, &name, index)?)
    }

    /// Proves bytes read back after writing one restored file part.
    pub fn shelf_backup_validate_file_part(
        &self,
        id: String,
        name: String,
        index: u32,
        bytes: Vec<u8>,
    ) -> Result<(), Failure> {
        Ok(self
            .0
            .shelf_backup_validate_file_part(&id, &name, index, &bytes)?)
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
        size: u64,
        head: Vec<u8>,
    ) -> Result<ShelfImport, Failure> {
        Ok(self.0.shelf_import_begin(&file_name, size, &head)?)
    }
    /// Takes slice `index` of an import; returns the chunks new to the
    /// library, for the app to keep.
    pub fn shelf_import_chunk(
        &self,
        id: String,
        index: u32,
        plain: Vec<u8>,
    ) -> Result<Vec<ShelfFile>, Failure> {
        Ok(self.0.shelf_import_chunk(&id, index, &plain)?)
    }
    /// Seals what is left once every slice is in: the last new chunks.
    pub fn shelf_import_flush(&self, id: String) -> Result<Vec<ShelfFile>, Failure> {
        Ok(self.0.shelf_import_flush(&id)?)
    }
    /// Finishes an import once it is flushed and its chunks are kept.
    pub fn shelf_import_finish(&self, id: String) -> Result<ShelfItem, Failure> {
        Ok(self.0.shelf_import_finish(&id)?)
    }
    /// Drops an import under way.
    pub fn shelf_import_cancel(&self, id: String) {
        self.0.shelf_import_cancel(&id);
    }
    /// The pieces an item is made of, in order.
    pub fn shelf_pieces(&self, id: String) -> Result<Vec<ShelfPiece>, Failure> {
        Ok(self.0.shelf_pieces(&id)?)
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
        Ok(self.0.shelf_settings()?)
    }
    /// Records whether the person agrees that a PNG may be kept as its
    /// pixels.
    pub fn shelf_set_png_pixels(&self, agreed: bool) -> Result<ShelfSettings, Failure> {
        Ok(self.0.shelf_set_png_pixels(agreed)?)
    }
    /// Records whether large hosted uploads may use a metered network.
    pub fn shelf_set_large_uploads_on_metered(
        &self,
        allowed: bool,
    ) -> Result<ShelfSettings, Failure> {
        Ok(self.0.shelf_set_large_uploads_on_metered(allowed)?)
    }
    /// Every file the library keeps on this device.
    pub fn shelf_files(&self) -> Result<Vec<String>, Failure> {
        Ok(self.0.shelf_files()?)
    }
    /// A book's chapters, from its whole file.
    pub fn shelf_book_chapters(&self, bytes: Vec<u8>) -> Result<Vec<ShelfChapter>, Failure> {
        Ok(self.0.shelf_book_chapters(&bytes)?)
    }
    /// One item, deleted or not.
    pub fn shelf_item(&self, id: String) -> Result<Option<ShelfItem>, Failure> {
        Ok(self.0.shelf_item(&id)?)
    }
    /// The items on the shelf.
    pub fn shelf_items(&self, filter: ShelfFilter) -> Result<Vec<ShelfItem>, Failure> {
        Ok(self.0.shelf_items(&filter)?)
    }
    /// An item's thumbnail (a JPEG), if it has one.
    pub fn shelf_thumbnail(&self, id: String) -> Result<Option<Vec<u8>>, Failure> {
        Ok(self.0.shelf_thumbnail(&id)?)
    }
    /// Changes an item's title, tags, notes and author.
    pub fn shelf_update(&self, id: String, edit: ShelfEdit) -> Result<ShelfItem, Failure> {
        Ok(self.0.shelf_update(&id, edit)?)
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
        Ok(self.0.shelf_deleted()?)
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
        Ok(self.0.shelf_search(&query)?)
    }
    /// Every collection, by name.
    pub fn shelf_collections(&self) -> Result<Vec<ShelfCollection>, Failure> {
        Ok(self.0.shelf_collections()?)
    }
    /// Makes a collection (no `id`) or renames one.
    pub fn shelf_save_collection(
        &self,
        id: Option<String>,
        name: String,
    ) -> Result<ShelfCollection, Failure> {
        Ok(self.0.shelf_save_collection(id.as_deref(), &name)?)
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
        Ok(self.0.shelf_mp4_box(&head)?)
    }
    /// Opens an MP4 for streaming from its index (the whole `moov` box).
    pub fn shelf_stream_open(&self, id: String, moov: Vec<u8>) -> Result<ShelfStream, Failure> {
        Ok(self.0.shelf_stream_open(&id, &moov)?)
    }
    /// Fragment `index` of an open stream.
    pub fn shelf_stream_fragment(&self, id: String, index: u32) -> Result<ShelfFragment, Failure> {
        Ok(self.0.shelf_stream_fragment(&id, index)?)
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
        Ok(self.0.shelf_recompact_chunk(&name, &sealed)?)
    }
    /// Records that a recompacted chunk was written over its file.
    pub fn shelf_recompact_kept(&self, name: String) -> Result<(), Failure> {
        Ok(self.0.shelf_recompact_kept(&name)?)
    }
    /// What the library holds on this device.
    pub fn shelf_usage(&self) -> Result<ShelfUsage, Failure> {
        Ok(self.0.shelf_usage()?)
    }
    /// Where an item is kept: `device` (this device only) or `own` (its
    /// sealed pieces and record sync to the person's own server).
    /// `Rejected` (`bad_place`, `not_set`); `InvalidShelf` (`not_found`).
    pub fn shelf_set_place(&self, id: String, place: String) -> Result<ShelfItem, Failure> {
        Ok(self.0.shelf_set_place(&id, &place)?)
    }
    /// The person's own storage, if set up.
    pub fn shelf_own(&self) -> Result<Option<OwnSite>, Failure> {
        Ok(self.0.shelf_own()?)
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
        Ok(self.0.shelf_own_set(
            &url, &bucket, &prefix, &region, &key_id, &secret, by_default,
        )?)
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
    /// the person's server, still sealed for the app to validate and cache.
    /// `InvalidShelf` (`not_found`, `not_own`).
    pub fn shelf_fetch(&self, id: String, index: u32) -> Result<Vec<u8>, Failure> {
        Ok(self.0.shelf_fetch(&id, index)?)
    }
    /// Pushes what changed here, pulls what changed on the person's
    /// server, and applies forgets. `Rejected` (`not_set`), `Offline`
    /// when it can't be reached.
    pub fn shelf_own_sync(&self) -> Result<OwnSync, Failure> {
        Ok(self.0.shelf_own_sync()?)
    }
    /// The person's choices for this app's assistant.
    pub fn agent_settings(&self) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_settings()?)
    }
    /// Sets the level (`off`, `suggest`, `prepare`); leaving `prepare`
    /// withdraws what is pending. `Rejected` (`unknown_level`).
    pub fn agent_set_level(&self, level: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_level(&level)?)
    }
    /// Pauses the assistant, or picks up again.
    pub fn agent_set_paused(&self, paused: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_paused(paused)?)
    }
    /// Lets a kind of action run on its own, or stops it.
    /// `Rejected` (`unknown_kind`, `above_ceiling`).
    pub fn agent_set_act(&self, kind: String, on: bool) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_act(&kind, on)?)
    }
    /// How many actions of one kind may run on their own in a day.
    /// `Rejected` (`out_of_range`).
    pub fn agent_set_daily_max(&self, max: u32) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_daily_max(max)?)
    }
    /// How far a kind of action may go now: `off`, `suggest`, `prepare`
    /// or `act`. `Rejected` (`unknown_kind`).
    pub fn agent_effective(&self, kind: String) -> Result<String, Failure> {
        Ok(self.0.agent_effective(&kind)?.as_str().to_owned())
    }
    /// Works through what the assistant can prepare: expires what waited
    /// too long, makes proposals, applies those whose kind may act.
    pub fn agent_run(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_run()?)
    }
    /// Looks now, because the person asked: proposals only, at `suggest`
    /// or above; nothing acts on its own.
    pub fn agent_ask(&self) -> Result<AgentRun, Failure> {
        Ok(self.0.agent_ask()?)
    }
    /// What waits for the person, oldest first.
    pub fn agent_proposals(&self) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_proposals()?)
    }
    /// What became of every decided proposal, newest first.
    pub fn agent_log(&self, limit: u32) -> Result<Vec<AgentProposal>, Failure> {
        Ok(self.0.agent_log(limit)?)
    }
    /// Applies a pending proposal, as the person. `Rejected` (`not_found`,
    /// `not_pending`); a refusal from the product's rules comes back on
    /// the proposal (`failed`, with its code).
    pub fn agent_approve(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_approve(&id)?)
    }
    /// Declines a pending proposal: nothing changes, and it isn't made
    /// again. `Rejected` (`not_found`, `not_pending`).
    pub fn agent_decline(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_decline(&id)?)
    }
    /// Takes back what a proposal did. `Rejected` (`not_found`, `not_done`,
    /// `cannot_undo`).
    pub fn agent_undo(&self, id: String) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_undo(&id)?)
    }
    /// Puts a pending proposal off ("Later"): out of sight for `days` (3
    /// when 0, at most 30), then back. `Rejected` (`not_found`, `not_pending`,
    /// `out_of_range`).
    pub fn agent_later(&self, id: String, days: u32) -> Result<AgentProposal, Failure> {
        Ok(self.0.agent_later(&id, days)?)
    }
    /// "Fewer like this": declines it and stops that kind of suggestion on
    /// this device. `Rejected` (`not_found`, `not_pending`).
    pub fn agent_mute(&self, id: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_mute(&id)?)
    }
    /// Suggests that kind (an action) again.
    pub fn agent_unmute(&self, action: String) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_unmute(&action)?)
    }
    /// The weekly look's day, 1 (Monday) to 7, or none. `Rejected`
    /// (`out_of_range`).
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<AgentSettings, Failure> {
        Ok(self.0.agent_set_weekly(day)?)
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
