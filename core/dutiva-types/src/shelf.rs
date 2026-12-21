//! Library shelf facade records (ADR-0028/0031).

/// A book's chapter, as the reader shows it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfChapter {
    /// Its heading, or empty.
    pub title: String,
    /// Its paragraphs, separated by blank lines.
    pub text: String,
}

/// One item, as the app shows it.
#[derive(Debug, Clone, PartialEq)]
pub struct ShelfItem {
    /// Its id (a UUID).
    pub id: String,
    /// The shelf's kind word.
    pub kind: String,
    /// Its media type, judged from its bytes.
    pub mime: String,
    /// Whether this app opens it.
    pub playable: bool,
    /// What the person calls it.
    pub title: String,
    /// The name of the file it came from.
    pub file_name: String,
    /// The file's size in bytes.
    pub size: u64,
    /// Where it is kept: `device` (this build keeps nothing else).
    pub place: String,
    /// Its format: 1 (`shelf@1`, one sealed file) or 2 (`shelf@2`,
    /// chunks the library stores once).
    pub format: u8,
    /// How it is stored: `none`, `jpeg_jxl` or `png_jxl_pixels`. Unless
    /// `none`, its pieces are JPEG XL and reading it whole goes through
    /// the facade's `shelf_original`.
    pub transform: String,
    /// Its tags, in the order given.
    pub tags: Vec<String>,
    /// The person's notes on it.
    pub notes: String,
    /// A book's author, or whoever made it.
    pub author: Option<String>,
    /// A document's pages, when read at import.
    pub pages: Option<u32>,
    /// Where it was left off, if it was opened.
    pub left_off: Option<ShelfPosition>,
    /// Whether it has a thumbnail.
    pub has_thumbnail: bool,
    /// The ids of the collections it is in.
    pub collections: Vec<String>,
    /// When it was kept (RFC 3339).
    pub added_at: String,
    /// When its fields last changed.
    pub updated_at: String,
    /// When it went to Recently deleted.
    pub deleted_at: Option<String>,
    /// When Recently deleted removes it for good.
    pub purge_at: Option<String>,
}

/// Where an item was left off: a place the viewer understands (a page, a
/// time in milliseconds, a chapter and paragraph), and how far through.
#[derive(Debug, Clone, PartialEq)]
pub struct ShelfPosition {
    /// Where, as the viewer that left it understands it.
    pub locator: String,
    /// 0 to 1.
    pub fraction: f64,
    /// When it was left there.
    pub at: String,
}

/// An import under way: what to call with each chunk.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfImport {
    /// The new item's id.
    pub id: String,
    /// The shelf's kind word.
    pub kind: String,
    /// Its media type, judged from its bytes.
    pub mime: String,
    /// How many slices to hand over, in order.
    pub slices: u32,
    /// Every slice's size but the last's.
    pub slice_size: u32,
}

/// A file the app keeps for the library: its name and its sealed bytes.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfFile {
    /// `<chunk id>.chunk`, or `<item>.shelf` for a `shelf@1` item.
    pub name: String,
    /// Its sealed bytes.
    pub bytes: Vec<u8>,
}

/// One piece of an item, in order: which file to read, where, and how
/// much it opens to.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfPiece {
    /// The file it is in.
    pub file: String,
    /// Where it starts in that file.
    pub offset: u64,
    /// How many sealed bytes to read; 0 for the whole file (a `shelf@2`
    /// chunk, whose size recompaction may change).
    pub length: u32,
    /// How many bytes of the item it opens to.
    pub plain: u32,
}

/// Where a sealed chunk sits in its item's file.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ShelfSpan {
    /// Its first byte in the item's file.
    pub offset: u64,
    /// Its length, sealed.
    pub length: u32,
}

/// What to show and how to sort.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct ShelfFilter {
    /// A shelf kind, or every kind.
    pub kind: Option<String>,
    /// A collection's id, or every item.
    pub collection: Option<String>,
    /// `added` (newest first, the default), `title`, or `opened` (left
    /// off most recently first, unopened last).
    pub sort: Option<String>,
}

/// An edit to an item's own fields.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfEdit {
    /// What the person calls it.
    pub title: String,
    /// Its tags, in the order given.
    pub tags: Vec<String>,
    /// The person's notes on it.
    pub notes: String,
    /// A book's author, or whoever made it.
    pub author: Option<String>,
}

/// A search result: the item and the words around what matched.
#[derive(Debug, Clone, PartialEq)]
pub struct ShelfHit {
    /// The item.
    pub item: ShelfItem,
    /// The words around what matched.
    pub snippet: String,
}

/// A collection, with how many items (not deleted) it holds.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfCollection {
    /// Its id (a UUID).
    pub id: String,
    /// Its name.
    pub name: String,
    /// How many items it holds.
    pub items: u32,
}

/// A Library hosted sync device, after its ciphertext label opened on this
/// device. The server never receives the label or key in the clear.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryDevice {
    /// Its stable client-generated id (a UUID).
    pub id: String,
    /// The member-facing device label.
    pub label: String,
    /// When the server first registered it, RFC 3339.
    pub registered_at: String,
    /// Whether the server has revoked it.
    pub revoked: bool,
}

/// This vault's durable hosted device registration state. `registered` is
/// false while the first ciphertext may still need its exact network retry;
/// the id and label are local recovery state, not proof the server saw them.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryDeviceRegistration {
    /// Its stable client-generated id (a UUID).
    pub id: String,
    /// The member-facing device label, opened locally.
    pub label: String,
    /// Whether the server has answered this exact registration successfully.
    pub registered: bool,
}

/// What a safe Library sign-out confirmation must distinguish. Counts cover
/// items in the vault, including Recently deleted until its purge; waiting
/// work is the number of distinct hosted sync, upload, rewrite or object
/// cleanup units still owed. Nothing here causes deletion.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct LibrarySignOutSummary {
    /// Items kept only on this device.
    pub device_items: u32,
    /// Items kept through the person's own storage.
    pub own_items: u32,
    /// Items chosen for Dutiva-hosted encrypted sync.
    pub synced_items: u32,
    /// Distinct hosted sync/upload/rewrite/cleanup units still owed.
    pub waiting_work: u32,
}

/// What one hosted collection/item metadata-sync pass did. Server revisions,
/// not device clocks, decide the order these counts describe.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct LibraryMetadataSync {
    /// Remote collection/item changes applied or reconciled locally.
    pub pulled: u32,
    /// Local collection/item writes admitted by the server.
    pub pushed: u32,
    /// Writes first refused because the server had newer state; each was
    /// reconciled by reading that state before any retry.
    pub conflicts: u32,
}

/// The server-maintained hosted storage gauge a member may read. The server
/// remains the enforcement boundary; this is a snapshot for presentation, not
/// permission to upload.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedUsage {
    /// The account's synced ciphertext allowance in decimal bytes.
    pub allowance_bytes: u64,
    /// Deduplicated sealed chunk bytes currently counted by the server ledger.
    pub stored_bytes: u64,
    /// Sealed item/collection record bytes currently stored, measured
    /// separately and not yet charged against the allowance.
    pub metadata_bytes: u64,
    /// When the server ledger last changed this gauge, RFC 3339.
    pub updated_at: String,
}

/// One hosted item upload waiting on object work. `chunks` are the app's
/// sealed chunk file names still needing upload/completion evidence for the
/// item's current manifest; an empty list means the manifest is ready to
/// commit.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LibraryHostedUpload {
    /// The item whose chunks are uploading.
    pub item_id: String,
    /// Sealed chunk file names, each `<chunk id>.chunk`.
    pub chunks: Vec<String>,
}

/// A top-level box of an MP4 file, as its header says.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfBox {
    /// Its four-letter type.
    pub kind: String,
    /// Its header's length: 8, or 16 with a 64-bit size.
    pub header: u32,
    /// Its whole size, header included; 0 runs to the end of the file.
    pub size: u64,
}

/// The media module's name for the same MP4 box record.
pub use ShelfBox as Mp4Box;

/// A stream opened for playing: what Media Source Extensions take.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfStream {
    /// `video/mp4; codecs="…"` or `audio/mp4; codecs="…"`.
    pub mime: String,
    /// The init segment, appended first.
    pub init: Vec<u8>,
    /// How long it plays, in milliseconds.
    pub duration_ms: u64,
    /// Each fragment's start, in milliseconds.
    pub starts_ms: Vec<u64>,
}

/// One fragment: `head`, then the original file's `ranges`, in order.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ShelfFragment {
    /// The fragment's `moof` and its `mdat` header.
    pub head: Vec<u8>,
    /// Where its samples are in the item's (decrypted) file.
    pub ranges: Vec<ShelfSpan>,
}

/// Library's settings that the core keeps.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ShelfSettings {
    /// Whether this build repacks JPEGs and PNGs as JPEG XL (it has
    /// libjxl's encoder): a browser's doesn't.
    pub can_transform: bool,
    /// Whether the person agreed that a PNG may be kept as its pixels
    /// (an exported PNG then shows the same image but may differ byte for
    /// byte from the one kept). Off until they agree.
    pub png_pixels: bool,
    /// Whether hosted chunks for an item over 100 MB may upload on a metered
    /// network. Off until the person says otherwise on this device.
    pub large_uploads_on_metered: bool,
}

/// What the library holds on this device.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ShelfUsage {
    /// How many items it holds.
    pub items: u32,
    /// The files' sizes, Recently deleted left out.
    pub bytes: u64,
    /// How many items are in Recently deleted.
    pub deleted_items: u32,
    /// Their files' sizes.
    pub deleted_bytes: u64,
    /// What the device stores for the whole library after `shelf@2`
    /// (compression and chunks kept once), sealed, Recently deleted
    /// included.
    pub stored: u64,
}
