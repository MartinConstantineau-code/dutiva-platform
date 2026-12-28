//! Dutiva Library's shelf (ADR-0028): a person's own files, kept
//! encrypted. The rules live here; the app only moves sealed bytes.
//!
//! - **The keys stay here.** The library key arrives on
//!   [`LibraryCore::open`] and is never written; each item's file key is
//!   kept wrapped under it, bound to the item. The app gets sealed chunks
//!   to keep and hands them back to be opened.
//! - **Where the bytes are:** new items are `shelf@2` (`shelf_pack.rs`):
//!   content-defined chunks the library stores once, each a file the app
//!   keeps (`<id>.chunk`), listed in the item's sealed manifest. Items
//!   kept as `shelf@1` (`shelf_crypt.rs`, one file `<item>.shelf`) are
//!   still read. [`LibraryCore::shelf_pieces`] says which files make an item, in
//!   order; the app reads each and the core opens it.
//! - **Importing:** begin with the file's first bytes (the kind is judged
//!   from them, never from the name), hand over every 1 MiB slice in order
//!   (each returns the chunks new to the library, for the app to keep),
//!   flush (the last chunks), then finish.
//!   Finishing reads the file's words for search and makes an image's
//!   thumbnail, for files small enough to hold ([`READ_MAX`]).
//! - **Transforms** (ADR-0029, decision 4; `shelf_transform.rs`): in a
//!   build with libjxl's encoder (feature `shelf_jxl`), a JPEG is held
//!   whole until flushed, then repacked as JPEG XL when that gives back
//!   its bytes and saves space; a PNG's pixels likewise, only once the
//!   person has agreed ([`LibraryCore::shelf_set_png_pixels`]). Such an item is
//!   read whole through [`LibraryCore::shelf_original`].
//! - **Deleting** moves an item to Recently deleted for [`KEEP_DELETED_DAYS`]
//!   days; [`LibraryCore::shelf_sweep`] removes what is older, and deleting from
//!   there is final. Both return the files the app removes: locally a chunk
//!   goes only when no manifest or import left on this device lists it;
//!   hosted object deletion is separately ordered by the server's live
//!   references and durable cleanup evidence.
//! - **Recompaction** (ADR-0029, step 4): while the device is charging,
//!   on an unmetered network and idle, [`LibraryCore::shelf_recompact_due`] names
//!   chunks to try; each is rewritten at zstd's high level when that saves
//!   2% (checked before it is handed out), the app replaces the file, and
//!   [`LibraryCore::shelf_recompact_kept`] records the new size. For `own`,
//!   that makes the rewritten object an upload again; for `synced`, the
//!   durable rewrite operation is exactly signed, written and completed
//!   against the hosted backend before the local size changes. The app only
//!   reports the device's state; the core decides.
//! - **Search** runs on the device: an FTS5 index in the encrypted store.

use std::collections::{HashMap, HashSet};
use std::sync::{Mutex, MutexGuard};

use rusqlite::{OptionalExtension, params};
use time::OffsetDateTime;
use time::format_description::well_known::Rfc3339;
use uuid::Uuid;

use crate::api::{Core, now_rfc3339};
use crate::error::{CoreError, Result};
use crate::shelf_crypt::{self, CHUNK, Header, SecretKey, TAG};
use crate::shelf_hosted::valid_presigned_object_url;
use crate::shelf_key::KeyProblem;
#[cfg(feature = "shelf_own")]
use crate::shelf_own::{OwnSite, OwnSync};
use crate::shelf_pack::{self, Keys, Manifest, Packer, Transform};
use crate::shelf_transform;

pub use dutiva_types::shelf::{
    LibraryDevice, LibraryDeviceRegistration, LibraryHostedUpload, LibraryHostedUsage,
    LibraryMetadataSync, LibrarySignOutSummary, ShelfChapter, ShelfCollection, ShelfEdit,
    ShelfFile, ShelfFilter, ShelfFragment, ShelfHit, ShelfImport, ShelfItem, ShelfPiece,
    ShelfPosition, ShelfSettings, ShelfSpan, ShelfStream, ShelfUsage,
};

/// `shelf@2` names its chunks by it; `shelf_own` reuses it in keys.
pub(crate) use crate::shelf_pack::ChunkId;

/// How long the device must have been idle before recompaction runs.
pub const RECOMPACT_IDLE_SECS: u32 = 120;
/// How many chunks [`LibraryCore::shelf_recompact_due`] names at a time.
pub const RECOMPACT_BATCH: u32 = 8;

/// The kinds an item can have.
pub const KINDS: [&str; 6] = ["document", "book", "video", "audio", "image", "other"];
/// The largest file kept on this device (16 GiB).
pub const MAX_SIZE: u64 = 16 << 30;
/// The largest file whose words are read and whose thumbnail is made at
/// import (64 MiB); a larger one is kept and found by its title.
pub const READ_MAX: u64 = 64 << 20;
/// The most bytes of a file's words kept for search (2 MiB).
pub const TEXT_MAX: usize = 2 << 20;
/// How many of a file's first bytes judge its kind.
pub const SNIFF_LEN: usize = 64 * 1024;
/// A title's, an author's and a file name's longest, in characters.
pub const MAX_TITLE: usize = 200;
/// The most tags an item has, and a tag's longest.
pub const MAX_TAGS: usize = 20;
/// A tag's longest, in characters.
pub const MAX_TAG: usize = 40;
/// A note's longest, in characters.
pub const MAX_NOTES: usize = 4000;
/// A collection's name's longest, in characters.
pub const MAX_COLLECTION: usize = 80;
/// A place an item was left off, its longest.
pub const MAX_LOCATOR: usize = 200;
/// How long a deleted item stays in Recently deleted.
pub const KEEP_DELETED_DAYS: i64 = 30;
/// A thumbnail's longest side, in pixels.
pub const THUMB_SIDE: u32 = 320;

pub(crate) fn invalid(code: &str) -> CoreError {
    CoreError::InvalidShelf(code.into())
}

fn key_problem(p: KeyProblem) -> CoreError {
    match p {
        KeyProblem::Random => CoreError::Store("random".into()),
        KeyProblem::BadCode => invalid("bad_code"),
        KeyProblem::BadTransfer => invalid("bad_transfer"),
    }
}

// ---------------------------------------------------------------- kinds

/// What a file's first bytes say it is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Sniffed {
    /// One of [`KINDS`].
    pub kind: &'static str,
    /// Its media type.
    pub mime: &'static str,
    /// Whether this app opens it: MP4 and `WebM` video; MP3, AAC, Opus and
    /// FLAC audio; PDF, EPUB, JPEG, PNG, GIF, WebP and text.
    pub playable: bool,
}

const fn s(kind: &'static str, mime: &'static str, playable: bool) -> Sniffed {
    Sniffed {
        kind,
        mime,
        playable,
    }
}

const OTHER: Sniffed = s("other", "application/octet-stream", false);
const DOCX: &str = "application/vnd.openxmlformats-officedocument.wordprocessingml.document";
const XLSX: &str = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
const PPTX: &str = "application/vnd.openxmlformats-officedocument.presentationml.presentation";

fn find(hay: &[u8], needle: &[u8]) -> bool {
    hay.windows(needle.len()).any(|w| w == needle)
}

/// A file's kind, judged from its first bytes ([`SNIFF_LEN`] is plenty),
/// never from its name.
#[must_use]
pub fn sniff(b: &[u8]) -> Sniffed {
    if b.starts_with(b"%PDF-") {
        return s("document", "application/pdf", true);
    }
    if b.starts_with(b"PK\x03\x04") {
        return sniff_zip(b);
    }
    if b.len() >= 12 && &b[4..8] == b"ftyp" {
        return match &b[8..12] {
            b"M4A " | b"M4B " | b"M4P " => s("audio", "audio/mp4", true),
            b"qt  " => s("video", "video/quicktime", false),
            b"heic" | b"heix" | b"heim" | b"heis" | b"hevc" | b"mif1" | b"msf1" => {
                s("image", "image/heic", false)
            }
            b"avif" | b"avis" => s("image", "image/avif", false),
            b"3gp4" | b"3gp5" | b"3gp6" | b"3g2a" => s("video", "video/3gpp", false),
            b"crx " => s("image", "image/x-canon-cr3", false),
            _ => s("video", "video/mp4", true),
        };
    }
    if b.starts_with(&[0x1A, 0x45, 0xDF, 0xA3]) {
        return if find(&b[..b.len().min(64)], b"webm") {
            s("video", "video/webm", true)
        } else {
            s("video", "video/x-matroska", false)
        };
    }
    if b.starts_with(b"OggS") {
        let head = &b[..b.len().min(128)];
        return if find(head, b"OpusHead") {
            s("audio", "audio/ogg", true)
        } else if find(head, b"theora") {
            s("video", "video/ogg", false)
        } else {
            s("audio", "audio/ogg", false)
        };
    }
    if b.starts_with(b"fLaC") {
        return s("audio", "audio/flac", true);
    }
    if b.starts_with(b"ID3") {
        return s("audio", "audio/mpeg", true);
    }
    if b.len() >= 2 && b[0] == 0xFF {
        // ADTS (AAC) has layer bits 00; an MPEG audio frame (MP3) does not.
        if b[1] & 0xF6 == 0xF0 {
            return s("audio", "audio/aac", true);
        }
        if b[1] & 0xE0 == 0xE0 && b[1] & 0x06 != 0 && b[1] != 0xFF {
            return s("audio", "audio/mpeg", true);
        }
    }
    if b.len() >= 12 && b.starts_with(b"RIFF") {
        return match &b[8..12] {
            b"WAVE" => s("audio", "audio/wav", false),
            b"WEBP" => s("image", "image/webp", true),
            b"AVI " => s("video", "video/x-msvideo", false),
            _ => OTHER,
        };
    }
    if b.starts_with(&[0xFF, 0xD8, 0xFF]) {
        return s("image", "image/jpeg", true);
    }
    if b.starts_with(&[0x89, b'P', b'N', b'G', 0x0D, 0x0A, 0x1A, 0x0A]) {
        return s("image", "image/png", true);
    }
    if b.starts_with(b"GIF87a") || b.starts_with(b"GIF89a") {
        return s("image", "image/gif", true);
    }
    if b.starts_with(b"II*\0") || b.starts_with(b"MM\0*") {
        return s("image", "image/tiff", false);
    }
    if b.len() >= 68 && &b[60..68] == b"BOOKMOBI" {
        return s("book", "application/x-mobipocket-ebook", false);
    }
    if b.starts_with(b"{\\rtf") {
        return s("document", "application/rtf", false);
    }
    if b.starts_with(&[0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) {
        return s("document", "application/x-ole-storage", false);
    }
    if is_text(b) {
        let t = b.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(b);
        if t.starts_with(b"WEBVTT") {
            return s("document", "text/vtt", true);
        }
        if is_srt(t) {
            return s("document", "application/x-subrip", true);
        }
        return s("document", "text/plain", true);
    }
    OTHER
}

/// A zip's kind from its first entries: an EPUB names itself first; an
/// office file's parts show in its first entries' names.
fn sniff_zip(b: &[u8]) -> Sniffed {
    let mut at = 0usize;
    let mut first = true;
    while b.get(at..at + 4) == Some(b"PK\x03\x04") {
        let Some(h) = b.get(at..at + 30) else { break };
        let flags = u16::from_le_bytes([h[6], h[7]]);
        let size = u32::from_le_bytes([h[18], h[19], h[20], h[21]]) as usize;
        let name_len = usize::from(u16::from_le_bytes([h[26], h[27]]));
        let extra = usize::from(u16::from_le_bytes([h[28], h[29]]));
        let Some(name) = b.get(at + 30..at + 30 + name_len) else {
            break;
        };
        let data = at + 30 + name_len + extra;
        if first && name == b"mimetype" {
            let kind = b.get(data..data + size).unwrap_or(&[]);
            return match kind {
                b"application/epub+zip" => s("book", "application/epub+zip", true),
                b"application/vnd.oasis.opendocument.text" => {
                    s("document", "application/vnd.oasis.opendocument.text", false)
                }
                b"application/vnd.oasis.opendocument.spreadsheet" => s(
                    "document",
                    "application/vnd.oasis.opendocument.spreadsheet",
                    false,
                ),
                _ => s("other", "application/zip", false),
            };
        }
        first = false;
        if name.starts_with(b"word/") {
            return s("document", DOCX, false);
        }
        if name.starts_with(b"xl/") {
            return s("document", XLSX, false);
        }
        if name.starts_with(b"ppt/") {
            return s("document", PPTX, false);
        }
        // A size written after the data: the next header can't be found.
        if flags & 0x08 != 0 {
            break;
        }
        at = data + size;
    }
    s("other", "application/zip", false)
}

/// A zip's kind from the whole file, when its first entries didn't say.
fn refine_zip(bytes: &[u8]) -> Option<Sniffed> {
    let has = |part: &str| crate::doc_text::unzip(bytes, part).is_some();
    if has("word/document.xml") {
        Some(s("document", DOCX, false))
    } else if has("xl/workbook.xml") {
        Some(s("document", XLSX, false))
    } else if has("ppt/presentation.xml") {
        Some(s("document", PPTX, false))
    } else {
        None
    }
}

/// Text: no NUL, and UTF-8 throughout (a character cut at the end of the
/// sample is fine).
fn is_text(b: &[u8]) -> bool {
    if b.is_empty() || b.contains(&0) {
        return false;
    }
    match std::str::from_utf8(b) {
        Ok(t) => !t
            .chars()
            .any(|c| c.is_control() && !matches!(c, '\n' | '\r' | '\t' | '\x0C')),
        Err(e) => e.error_len().is_none() && e.valid_up_to() + 4 > b.len(),
    }
}

/// A `SubRip` file: a cue number, then `00:00:01,000 --> 00:00:04,000`.
fn is_srt(t: &[u8]) -> bool {
    let text = String::from_utf8_lossy(&t[..t.len().min(256)]);
    let mut lines = text.lines().map(str::trim).filter(|l| !l.is_empty());
    let number = lines
        .next()
        .is_some_and(|l| l.chars().all(|c| c.is_ascii_digit()));
    let timing = lines
        .next()
        .is_some_and(|l| l.contains("-->") && l.as_bytes().get(2) == Some(&b':'));
    number && timing
}

// ---------------------------------------------------------------- words

/// What an EPUB says about itself, and its chapters in reading order.
struct Epub {
    title: Option<String>,
    author: Option<String>,
    chapters: Vec<ShelfChapter>,
}

fn epub(bytes: &[u8]) -> Option<Epub> {
    use crate::doc_text::{Ev, ZipIndex, attr, events, unescape};
    let zip = ZipIndex::open(bytes)?;
    let container = String::from_utf8(zip.read("META-INF/container.xml")?).ok()?;
    let opf_path = events(&container).into_iter().find_map(|e| match e {
        Ev::Open(name, attrs, _) if name.ends_with("rootfile") => {
            attr(attrs, "full-path").map(str::to_owned)
        }
        _ => None,
    })?;
    let opf = String::from_utf8(zip.read(&opf_path)?).ok()?;
    let base = opf_path.rsplit_once('/').map_or("", |(dir, _)| dir);
    let mut manifest = HashMap::new();
    let mut spine = Vec::new();
    let (mut title, mut author) = (None, None);
    let mut inside: Option<&str> = None;
    for e in events(&opf) {
        match e {
            Ev::Open(name, attrs, _) if name.ends_with("item") => {
                if let (Some(id), Some(href)) = (attr(attrs, "id"), attr(attrs, "href")) {
                    manifest.insert(id.to_owned(), href.to_owned());
                }
            }
            Ev::Open(name, attrs, _) if name.ends_with("itemref") => {
                if let Some(id) = attr(attrs, "idref") {
                    spine.push(id.to_owned());
                }
            }
            Ev::Open(name, _, false) if name == "dc:title" || name == "dc:creator" => {
                inside = Some(name);
            }
            Ev::Text(t) => {
                let t = unescape(t).trim().to_owned();
                match inside.take() {
                    Some("dc:title") if title.is_none() && !t.is_empty() => title = Some(t),
                    Some("dc:creator") if author.is_none() && !t.is_empty() => author = Some(t),
                    _ => {}
                }
            }
            _ => {}
        }
    }
    let mut chapters = Vec::new();
    // One compressed file can name a long series of entries, each small
    // enough alone. The book is still read whole, but the total expansion
    // is bounded so a bomb cannot take the phone's memory chapter by
    // chapter.
    let mut inflated = 0usize;
    for id in spine {
        let Some(href) = manifest.get(&id) else {
            continue;
        };
        let path = if base.is_empty() {
            href.clone()
        } else {
            format!("{base}/{href}")
        };
        let Some(raw) = zip.read(&url_decode(&path)) else {
            continue;
        };
        inflated = inflated.saturating_add(raw.len());
        if inflated > 128 * 1024 * 1024 {
            return None;
        }
        let chapter = xhtml_text(&String::from_utf8_lossy(&raw));
        if !chapter.text.trim().is_empty() {
            chapters.push(chapter);
        }
    }
    Some(Epub {
        title,
        author,
        chapters,
    })
}

fn url_decode(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%'
            && let Some(v) = s
                .get(i + 1..i + 3)
                .and_then(|h| u8::from_str_radix(h, 16).ok())
        {
            out.push(v);
            i += 3;
            continue;
        }
        out.push(b[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// A chapter's words: block elements become paragraphs; the first heading
/// is its title; scripts and styles are left out.
fn xhtml_text(xml: &str) -> ShelfChapter {
    use crate::doc_text::{Ev, events, unescape};
    const BLOCKS: [&str; 14] = [
        "p",
        "div",
        "h1",
        "h2",
        "h3",
        "h4",
        "h5",
        "h6",
        "li",
        "br",
        "tr",
        "blockquote",
        "section",
        "pre",
    ];
    let mut paras: Vec<String> = Vec::new();
    let mut line = String::new();
    let mut title = String::new();
    let mut heading = false;
    let mut skip = 0u32;
    let mut in_body = !xml.contains("<body");
    let local = |n: &str| n.rsplit(':').next().unwrap_or(n).to_ascii_lowercase();
    let flush = |line: &mut String, paras: &mut Vec<String>| {
        let t = line.split_whitespace().collect::<Vec<_>>().join(" ");
        if !t.is_empty() {
            paras.push(t);
        }
        line.clear();
    };
    for e in events(xml) {
        match e {
            Ev::Open(name, _, closed) => {
                let n = local(name);
                if n == "body" {
                    in_body = true;
                } else if (n == "script" || n == "style" || n == "head") && !closed {
                    skip += 1;
                } else if BLOCKS.contains(&n.as_str()) {
                    flush(&mut line, &mut paras);
                    if n.starts_with('h') && n.len() == 2 && title.is_empty() && !closed {
                        heading = true;
                    }
                }
            }
            Ev::Close(name) => {
                let n = local(name);
                if n == "script" || n == "style" || n == "head" {
                    skip = skip.saturating_sub(1);
                } else if BLOCKS.contains(&n.as_str()) {
                    if heading && n.starts_with('h') {
                        title = line.split_whitespace().collect::<Vec<_>>().join(" ");
                        heading = false;
                    }
                    flush(&mut line, &mut paras);
                }
            }
            Ev::Text(t) if in_body && skip == 0 => {
                line.push_str(&unescape(t));
                line.push(' ');
            }
            Ev::Text(_) => {}
        }
    }
    flush(&mut line, &mut paras);
    ShelfChapter {
        title,
        text: paras.join("\n\n"),
    }
}

/// A subtitle file's words, without cue numbers and timings.
fn subtitle_text(t: &str) -> String {
    t.lines()
        .map(str::trim)
        .filter(|l| {
            !l.is_empty()
                && !l.contains("-->")
                && !l.starts_with("WEBVTT")
                && !l.chars().all(|c| c.is_ascii_digit())
        })
        .collect::<Vec<_>>()
        .join("\n")
}

/// What finishing an import reads from a whole file.
#[derive(Default)]
struct Read {
    words: String,
    title: Option<String>,
    author: Option<String>,
    pages: Option<u32>,
    thumbnail: Option<Vec<u8>>,
}

fn read_file(kind: Sniffed, bytes: &[u8]) -> Read {
    let mut r = Read::default();
    match kind.mime {
        "application/pdf" => {
            if let Some((words, pages)) = crate::doc_text::pdf_with_pages(bytes) {
                r.words = words;
                r.pages = u32::try_from(pages).ok();
            }
        }
        DOCX => r.words = crate::doc_text::docx(bytes).unwrap_or_default(),
        XLSX => r.words = crate::doc_text::xlsx(bytes).unwrap_or_default(),
        "application/epub+zip" => {
            if let Some(book) = epub(bytes) {
                r.words = book
                    .chapters
                    .iter()
                    .map(|c| c.text.as_str())
                    .collect::<Vec<_>>()
                    .join("\n\n");
                r.title = book.title;
                r.author = book.author;
            }
        }
        "text/plain" => r.words = crate::doc_text::plain(bytes),
        "text/vtt" | "application/x-subrip" => {
            r.words = subtitle_text(&crate::doc_text::plain(bytes));
        }
        "image/jpeg" | "image/png" | "image/webp" => r.thumbnail = thumbnail(bytes),
        _ => {}
    }
    r.words = cut(r.words.trim(), TEXT_MAX).to_owned();
    r
}

/// At most `max` bytes of `s`, on a character's edge.
fn cut(s: &str, max: usize) -> &str {
    if s.len() <= max {
        return s;
    }
    let mut end = max;
    while !s.is_char_boundary(end) {
        end -= 1;
    }
    &s[..end]
}

/// An image's thumbnail: a JPEG at most [`THUMB_SIDE`] on its longest
/// side, with no metadata.
fn thumbnail(bytes: &[u8]) -> Option<Vec<u8>> {
    // A tiny compressed image can decode to hundreds of megabytes. The
    // library keeps that file, but making it a thumbnail must never be
    // what exhausts a phone: bounded dimensions and memory, or no preview.
    let mut limits = image::Limits::default();
    limits.max_image_width = Some(16_384);
    limits.max_image_height = Some(16_384);
    limits.max_alloc = Some(64 << 20);
    let mut reader = image::ImageReader::new(std::io::Cursor::new(bytes));
    reader.limits(limits);
    let img = reader.with_guessed_format().ok()?.decode().ok()?;
    let img = if img.width().max(img.height()) > THUMB_SIDE {
        img.thumbnail(THUMB_SIDE, THUMB_SIDE)
    } else {
        img
    };
    let mut out = Vec::new();
    let encoder = image::codecs::jpeg::JpegEncoder::new_with_quality(&mut out, 80);
    img.to_rgb8().write_with_encoder(encoder).ok()?;
    Some(out)
}

// ---------------------------------------------------------------- views

/// A top-level box of an MP4 file, as its header says.
pub use crate::shelf_media::Mp4Box as ShelfBox;

// ---------------------------------------------------------------- state

/// The shelf's part of the core: the library key while the core is open,
/// the keys `shelf@2` derives from it, the imports under way, the open
/// streams, and the manifests read so far.
#[derive(Default)]
pub(crate) struct Shelf {
    key: Mutex<Option<SecretKey>>,
    pack: Mutex<Option<Keys>>,
    imports: Mutex<HashMap<String, Import>>,
    /// Streams open for playing, by item (`shelf_media.rs`).
    streams: Mutex<HashMap<String, crate::shelf_media::Plan>>,
    pub(crate) manifests: Mutex<HashMap<String, std::sync::Arc<Manifest>>>,
    /// Chunks recompaction handed out, by id, with their new sealed sizes,
    /// until the app says it kept them.
    recompacted: Mutex<HashMap<ChunkId, u32>>,
    /// A receiving device's one-time transfer secret and when it expires.
    transfer: Mutex<Option<(crate::shelf_key::TransferSecrets, web_time::Instant)>>,
    /// Key adoption against import and backup-publication starts. The
    /// operation is registered before this guard is released, so adoption
    /// either refuses it as busy or it starts under the adopted key.
    pub(crate) key_lifecycle: Mutex<()>,
    /// The `own` place's storage client, built once (`shelf_own.rs`), and
    /// the one sync allowed to run at a time. Push/pull/garbage collection
    /// is a sequence, not independent operations: two overlapping runs can
    /// make remote state visible in an order neither run wrote.
    #[cfg(feature = "shelf_own")]
    pub(crate) own_s3: Mutex<Option<std::sync::Arc<dyn crate::shelf_s3::S3>>>,
    #[cfg(feature = "shelf_own")]
    pub(crate) own_sync: Mutex<()>,
    /// One object-only backup publication/cancellation sequence at a time.
    /// Network writes are exact, but exactness must not depend on the app
    /// serializing concurrent backup calls for the same vault.
    #[cfg(feature = "shelf_own")]
    pub(crate) backup: Mutex<()>,
    /// The Dutiva-hosted network sequence allowed to run at a time. Metadata
    /// pull/push is server-ordered, and object-session mutation/download
    /// confirmation must not race the metadata writes that depend on it.
    pub(crate) hosted_sync: Mutex<()>,
    /// Hosted object-session preparation/upload/commit steps. Each network
    /// step is idempotent, but one guard keeps manifest expiry replacement
    /// from racing another use of the old manifest.
    pub(crate) hosted_upload: Mutex<()>,
    /// Hosted device inventory mutations. A durable exact operation must not
    /// race a second operation for the same device in this vault.
    pub(crate) hosted_devices: Mutex<()>,
    /// Portable pairing and hosted registration both write the same durable
    /// device identity. Serialize them so a pairing-seeded credential-bound id
    /// cannot be overwritten by a concurrently minted registration id.
    pub(crate) hosted_registration: Mutex<()>,
    /// One portable pairing claim at a time. Its pre-network durable state is
    /// exact, but exactness must not depend on the app serializing concurrent
    /// pairing calls for the same vault.
    pub(crate) portable_pairing: Mutex<()>,
}

impl Shelf {
    pub(crate) fn has_imports(&self) -> bool {
        !lock(&self.imports).is_empty()
    }

    pub(crate) fn has_recompactions(&self) -> bool {
        !lock(&self.recompacted).is_empty()
    }
}

/// An item's format, `shelf@1` header, wrapped file key and sealed
/// manifest, as stored.
type Row = (u8, Vec<u8>, Vec<u8>, Option<Vec<u8>>);

struct Import {
    item: Uuid,
    file_key: SecretKey,
    file_name: String,
    sniffed: Sniffed,
    size: u64,
    next: u64,
    slices: u64,
    packer: Option<Packer>,
    /// The chunks this import sealed, and their sealed sizes.
    sealed: Vec<(ChunkId, u32)>,
    manifest: Option<Manifest>,
    /// The whole file, kept to read its words, when it is small enough.
    whole: Option<Vec<u8>>,
    /// Whether the file is held whole until flushed, to be transformed.
    transforms: bool,
    /// How its stored stream was made, once flushed.
    transform: Transform,
}

/// A `shelf@2` chunk's file name.
pub(crate) fn chunk_file(id: &ChunkId) -> String {
    format!("{}.chunk", hex(id))
}

/// A `shelf@1` item's file name.
fn item_file(id: &str) -> String {
    format!("{id}.shelf")
}

pub(crate) fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
}

/// The meta row that proves the library key is the one items were
/// sealed under.
const KEY_CHECK: &str = "shelf_key_check";
/// The probe staged before the store is re-encrypted during adoption. It
/// lets either side of that rekey open the still-empty vault exactly once.
const KEY_CHECK_PENDING: &str = "shelf_key_check_pending";

/// The meta row that says the person agreed to keep PNGs as pixels.
const PNG_PIXELS: &str = "shelf_png_pixels";
/// The meta row that says hosted chunks for large items may use a metered
/// network on this device.
const LARGE_UPLOADS_ON_METERED: &str = "shelf_large_uploads_on_metered";
/// ADR-0028's large-upload threshold, in decimal bytes as Library displays
/// sizes. Strictly over this size waits for an unmetered network by default.
pub(crate) const LARGE_UPLOAD_BYTES: u64 = 100_000_000;

/// Hosted registration's durable exact-retry state. The ciphertext is made
/// once before the first network call: a random nonce regenerated on retry
/// would look like a different device to the server.
pub(crate) const HOSTED_DEVICE_ID: &str = "library_hosted_device_id";
pub(crate) const HOSTED_DEVICE_LABEL: &str = "library_hosted_device_label";
pub(crate) const HOSTED_DEVICE_CIPHER: &str = "library_hosted_device_cipher";
pub(crate) const HOSTED_DEVICE_REGISTERED: &str = "library_hosted_device_registered";
pub(crate) const HOSTED_DEVICE_RENAME_PREFIX: &str = "library_hosted_device_rename:";
pub(crate) const HOSTED_DEVICE_REVOKE_PREFIX: &str = "library_hosted_device_revoke:";
const MAX_DEVICE_LABEL: usize = 80;

/// A portable pairing claim's durable pre-network payload. The plaintext
/// secrets stay inside this encrypted vault; object-only backup publication
/// scrubs the row with the other member-endpoint credentials. It is written
/// before the first claim network use so a lost answer can only be retried
/// byte-for-byte.
pub(crate) const PORTABLE_PAIRING_STATE: &str = "library_portable_pairing_claim";

#[derive(serde::Serialize, serde::Deserialize)]
struct PortablePairingState {
    v: u8,
    endpoint: String,
    pairing_secret: String,
    device_id: String,
    credential: String,
    credential_hash: String,
    claim_id: String,
    #[serde(default)]
    recovery: bool,
}

#[derive(serde::Serialize, serde::Deserialize)]
struct HostedDeviceRenameOp {
    v: u8,
    operation_id: String,
    label: String,
    ciphertext: String,
}

#[derive(serde::Serialize, serde::Deserialize)]
struct HostedDeviceRevokeOp {
    v: u8,
    operation_id: String,
}

fn valid_device_label(label: &str) -> Result<&str> {
    let label = label.trim();
    if label.is_empty() {
        return Err(invalid("bad_label"));
    }
    if chars(label) > MAX_DEVICE_LABEL {
        return Err(invalid("too_long"));
    }
    Ok(label)
}

fn seal_hosted_device_label(key: &SecretKey, id: &str, label: &str) -> Result<String> {
    let ad = format!("dutiva library hosted device v1:{id}");
    let plain = serde_json::to_vec(&serde_json::json!({
        "v": 1,
        "label": label,
    }))?;
    let sealed = crate::shelf_seal::seal(key, &ad, &plain)
        .ok_or_else(|| CoreError::Store("random".into()))?;
    Ok(base64(&sealed))
}

/// Opens one durable hosted-device ciphertext and proves its versioned label.
/// Registration never certifies stored bytes it cannot authenticate.
fn open_hosted_device_label(key: &SecretKey, id: &str, cipher: &str) -> Result<String> {
    let sealed = unbase64(cipher).ok_or_else(|| invalid("unreadable"))?;
    let ad = format!("dutiva library hosted device v1:{id}");
    let plain = crate::shelf_seal::open(key, &ad, &sealed).ok_or_else(|| invalid("unreadable"))?;
    let record: serde_json::Value =
        serde_json::from_slice(&plain).map_err(|_| invalid("unreadable"))?;
    let label = record["label"]
        .as_str()
        .filter(|_| record["v"] == 1)
        .filter(|label| !label.is_empty() && chars(label) <= MAX_DEVICE_LABEL)
        .ok_or_else(|| invalid("unreadable"))?;
    Ok(label.to_owned())
}

fn parse_hosted_device_rename(
    key: &SecretKey,
    target_device_id: &str,
    text: &str,
) -> Result<HostedDeviceRenameOp> {
    let op: HostedDeviceRenameOp = serde_json::from_str(text).map_err(|_| invalid("unreadable"))?;
    if op.v != 1
        || Uuid::parse_str(&op.operation_id).is_err()
        || valid_device_label(&op.label).is_err()
        || open_hosted_device_label(key, target_device_id, &op.ciphertext)? != op.label
    {
        return Err(invalid("unreadable"));
    }
    Ok(op)
}

fn parse_hosted_device_revoke(text: &str) -> Result<HostedDeviceRevokeOp> {
    let op: HostedDeviceRevokeOp = serde_json::from_str(text).map_err(|_| invalid("unreadable"))?;
    if op.v != 1 || Uuid::parse_str(&op.operation_id).is_err() {
        return Err(invalid("unreadable"));
    }
    Ok(op)
}

fn hosted_collection_dirty(
    conn: &rusqlite::Connection,
    id: &str,
    name: &str,
    created_at: &str,
    stamp: &str,
    deleted: bool,
) -> Result<()> {
    conn.execute(
        "INSERT INTO shelf_hosted_collections \
         (id, name, created_at, dirty, deleted, local_stamp) \
         VALUES (?1, ?2, ?3, 1, ?4, ?5) \
         ON CONFLICT (id) DO UPDATE SET \
           name = excluded.name, created_at = excluded.created_at, \
           dirty = 1, deleted = excluded.deleted, local_stamp = excluded.local_stamp",
        params![id, name, created_at, i64::from(deleted), stamp],
    )?;
    Ok(())
}

fn hosted_item_dirty(
    conn: &rusqlite::Connection,
    id: &str,
    stamp: &str,
    server_delete: i64,
    include_departed: bool,
) -> Result<()> {
    let (synced, state_exists): (bool, bool) = conn.query_row(
        "SELECT \
           EXISTS (SELECT 1 FROM shelf_items WHERE id = ?1 AND place = 'synced'), \
           EXISTS (SELECT 1 FROM shelf_hosted_items WHERE id = ?1)",
        [id],
        |r| Ok((r.get(0)?, r.get(1)?)),
    )?;
    if server_delete == 0 {
        // A hosted state row must never become a reason to re-upload a device
        // copy. Only the item's current `synced` place (or an explicit move
        // back, which updates the place before marking it) can dirty an upsert.
        if !synced {
            return Ok(());
        }
    } else if !synced && !state_exists && !include_departed {
        return Ok(());
    }
    conn.execute(
        "INSERT INTO shelf_hosted_items (id, dirty, deleted, local_stamp)          VALUES (?1, 1, ?2, ?3)          ON CONFLICT (id) DO UPDATE SET            dirty = 1, deleted = excluded.deleted, local_stamp = excluded.local_stamp",
        params![id, server_delete, stamp],
    )?;
    Ok(())
}

fn parse_id(id: &str) -> Result<Uuid> {
    Uuid::parse_str(id).map_err(|_| invalid("not_found"))
}

pub(crate) fn hex(b: &[u8]) -> String {
    use std::fmt::Write;
    b.iter()
        .fold(String::with_capacity(b.len() * 2), |mut out, x| {
            let _ = write!(out, "{x:02x}");
            out
        })
}

pub(crate) fn unhex(s: &str) -> Option<Vec<u8>> {
    (0..s.len())
        .step_by(2)
        .map(|i| s.get(i..i + 2).and_then(|h| u8::from_str_radix(h, 16).ok()))
        .collect()
}

/// Standard base64, padded, for Library's hosted ciphertext transport.
pub(crate) fn base64(bytes: &[u8]) -> String {
    const ALPHABET: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::with_capacity(bytes.len().div_ceil(3) * 4);
    for chunk in bytes.chunks(3) {
        let a = u32::from(chunk[0]);
        let b = u32::from(*chunk.get(1).unwrap_or(&0));
        let c = u32::from(*chunk.get(2).unwrap_or(&0));
        let bits = (a << 16) | (b << 8) | c;
        out.push(ALPHABET[(bits >> 18) as usize & 63] as char);
        out.push(ALPHABET[(bits >> 12) as usize & 63] as char);
        out.push(if chunk.len() > 1 {
            ALPHABET[(bits >> 6) as usize & 63] as char
        } else {
            '='
        });
        out.push(if chunk.len() > 2 {
            ALPHABET[bits as usize & 63] as char
        } else {
            '='
        });
    }
    out
}

/// Standard padded base64's inverse, accepting only its canonical form.
pub(crate) fn unbase64(text: &str) -> Option<Vec<u8>> {
    if !text.len().is_multiple_of(4) {
        return None;
    }
    let value = |b: u8| -> Option<u32> {
        match b {
            b'A'..=b'Z' => Some(u32::from(b - b'A')),
            b'a'..=b'z' => Some(u32::from(b - b'a') + 26),
            b'0'..=b'9' => Some(u32::from(b - b'0') + 52),
            b'+' => Some(62),
            b'/' => Some(63),
            _ => None,
        }
    };
    let mut out = Vec::with_capacity(text.len() / 4 * 3);
    for chunk in text.as_bytes().chunks(4) {
        if chunk[2] == b'=' && chunk[3] != b'=' {
            return None;
        }
        let padding = if chunk[3] == b'=' {
            if chunk[2] == b'=' { 2 } else { 1 }
        } else {
            0
        };
        if chunk[..4 - padding].contains(&b'=') {
            return None;
        }
        let a = value(chunk[0])?;
        let b = value(chunk[1])?;
        let c = if padding >= 2 { 0 } else { value(chunk[2])? };
        let d = if padding >= 1 { 0 } else { value(chunk[3])? };
        let bits = (a << 18) | (b << 12) | (c << 6) | d;
        out.push(u8::try_from((bits >> 16) & 0xff).ok()?);
        if padding < 2 {
            out.push(u8::try_from((bits >> 8) & 0xff).ok()?);
        }
        if padding < 1 {
            out.push(u8::try_from(bits & 0xff).ok()?);
        }
    }
    (base64(&out) == text).then_some(out)
}

fn chars(s: &str) -> usize {
    s.chars().count()
}

/// The name of a file without its folder, or `file`.
fn base_name(name: &str) -> String {
    let n = name.rsplit(['/', '\\']).next().unwrap_or("").trim();
    let n: String = n
        .chars()
        .filter(|c| !c.is_control())
        .take(MAX_TITLE)
        .collect();
    if n.is_empty() { "file".into() } else { n }
}

/// A title from a file name: its extension dropped.
fn title_of(file_name: &str) -> String {
    match file_name.rsplit_once('.') {
        Some((stem, ext)) if !stem.trim().is_empty() && ext.len() <= 5 => stem.trim().to_owned(),
        _ => file_name.to_owned(),
    }
}

fn clean_tags(tags: Vec<String>) -> Result<Vec<String>> {
    let mut out: Vec<String> = Vec::new();
    for t in tags {
        let t = t.split_whitespace().collect::<Vec<_>>().join(" ");
        if t.is_empty() || out.iter().any(|o| o.to_lowercase() == t.to_lowercase()) {
            continue;
        }
        if chars(&t) > MAX_TAG {
            return Err(invalid("too_long"));
        }
        out.push(t);
    }
    if out.len() > MAX_TAGS {
        return Err(invalid("too_many_tags"));
    }
    Ok(out)
}

/// The next `updated_at` for a row: now, or one nanosecond past its own
/// time when the clock has gone backwards — `own` syncs on it, so the
/// domain's last-writer-wins needs it strictly increasing without borrowing
/// a future second that would scramble causal order between devices.
pub(crate) fn next_at(conn: &rusqlite::Connection, table: &str, id: &str) -> String {
    let now = OffsetDateTime::now_utc();
    let prev: Option<String> = conn
        .query_row(
            &format!("SELECT updated_at FROM {table} WHERE id = ?1"),
            [id],
            |r| r.get(0),
        )
        .ok();
    let at = prev
        .and_then(|p| OffsetDateTime::parse(&p, &Rfc3339).ok())
        .map_or(now, |p| {
            std::cmp::max(now, p + time::Duration::nanoseconds(1))
        });
    at.format(&Rfc3339).unwrap_or_default()
}

/// The smallest truthful stamp for a collection/item forget made now, using
/// the same causal rule as the person-hosted mirror but without depending on
/// that optional feature.
pub(crate) fn forget_stamp(conn: &rusqlite::Connection, id: &str) -> String {
    let (table, bare) = id
        .strip_prefix("coll:")
        .map_or(("shelf_items", id), |bare| ("shelf_collections", bare));
    next_at(conn, table, bare)
}

fn purge_at(deleted_at: &str) -> Option<String> {
    let at = OffsetDateTime::parse(deleted_at, &Rfc3339).ok()?;
    (at + time::Duration::days(KEEP_DELETED_DAYS))
        .format(&Rfc3339)
        .ok()
}

const COLUMNS: &str = "id, kind, mime, playable, title, file_name, size, place, format, tags, \
     notes, author, pages, thumbnail IS NOT NULL, locator, fraction, left_at, added_at, \
     updated_at, deleted_at, transform";

fn transform_name(code: i64) -> &'static str {
    match code {
        1 => "jpeg_jxl",
        2 => "png_jxl_pixels",
        _ => "none",
    }
}

fn item_of(r: &rusqlite::Row<'_>) -> rusqlite::Result<ShelfItem> {
    let tags: String = r.get(9)?;
    let locator: Option<String> = r.get(14)?;
    let deleted_at: Option<String> = r.get(19)?;
    Ok(ShelfItem {
        id: r.get(0)?,
        kind: r.get(1)?,
        mime: r.get(2)?,
        playable: r.get::<_, i64>(3)? != 0,
        title: r.get(4)?,
        file_name: r.get(5)?,
        size: u64::try_from(r.get::<_, i64>(6)?).unwrap_or(0),
        place: r.get(7)?,
        format: u8::try_from(r.get::<_, i64>(8)?).unwrap_or(1),
        transform: transform_name(r.get(20)?).into(),
        tags: serde_json::from_str(&tags).unwrap_or_default(),
        notes: r.get(10)?,
        author: r.get(11)?,
        pages: r
            .get::<_, Option<i64>>(12)?
            .and_then(|p| u32::try_from(p).ok()),
        has_thumbnail: r.get(13)?,
        left_off: match locator {
            Some(locator) => Some(ShelfPosition {
                locator,
                fraction: r.get::<_, Option<f64>>(15)?.unwrap_or(0.0),
                at: r.get::<_, Option<String>>(16)?.unwrap_or_default(),
            }),
            None => None,
        },
        collections: Vec::new(),
        added_at: r.get(17)?,
        updated_at: r.get(18)?,
        purge_at: deleted_at.as_deref().and_then(purge_at),
        deleted_at,
    })
}

/// A JPEG or a plain PNG repacked as JPEG XL, when this build can and the
/// result is lossless and smaller; `None` keeps the file as it is.
#[cfg_attr(not(feature = "shelf_jxl"), allow(unused_variables))]
fn transform(mime: &str, whole: &[u8]) -> Option<shelf_transform::Transformed> {
    #[cfg(feature = "shelf_jxl")]
    {
        match mime {
            "image/jpeg" => shelf_transform::from_jpeg(whole),
            "image/png" => shelf_transform::from_png(whole),
            _ => None,
        }
    }
    #[cfg(not(feature = "shelf_jxl"))]
    {
        None
    }
}

/// New chunks as files for the app, noted on the import with their sizes.
fn files_of(sealed: &mut Vec<(ChunkId, u32)>, out: Vec<shelf_pack::NewChunk>) -> Vec<ShelfFile> {
    out.into_iter()
        .map(|(id, bytes)| {
            sealed.push((id, u32::try_from(bytes.len()).unwrap_or(u32::MAX)));
            ShelfFile {
                name: chunk_file(&id),
                bytes,
            }
        })
        .collect()
}

#[allow(clippy::needless_pass_by_value)] // used as `map_err(pack_problem)`
fn pack_problem(p: shelf_pack::PackProblem) -> CoreError {
    match p {
        shelf_pack::PackProblem::TooLarge => invalid("too_large"),
        shelf_pack::PackProblem::Random => CoreError::Store("random".into()),
        _ => invalid("unreadable"),
    }
}

// ---------------------------------------------------------------- the core

/// Library's product implementation context (ADR-0031). It borrows the
/// shared core but exposes only the shared store, whether the backend is
/// Library's, and Library's own state; it never dereferences to the whole
/// monolithic core.
pub(crate) struct LibraryCoreRef<'a> {
    pub(crate) core: &'a Core,
}

#[derive(Debug, Clone)]
pub(crate) struct HostedRewrite {
    operation_id: String,
    sealed_len: u32,
    ciphertext: Vec<u8>,
}

impl LibraryCoreRef<'_> {
    pub(crate) fn db(&self) -> std::sync::MutexGuard<'_, crate::store::Store> {
        self.core.db()
    }

    pub(crate) fn shelf_state(&self) -> &Shelf {
        &self.core.shelf
    }

    fn backend_is_library(&self) -> bool {
        self.core.remote.domain() == "library"
    }
}

/// Library's owned product facade (ADR-0031): the object product adapters
/// hold. Its rules run over the shared store and sync services through the
/// narrow crate-private implementation context above.
pub struct LibraryCore {
    core: Core,
    portable_endpoint_control: Option<crate::portable::PortableEndpointControl>,
}

impl LibraryCore {
    /// Opens Dutiva Library. `key` is the legacy platform store key used
    /// only to migrate a vault written before the store key was derived
    /// from `library_key`; new vaults derive it, so the recovery code is
    /// enough for both metadata and items. `library_key` is held in memory
    /// and never written.
    ///
    /// # Errors
    /// As [`Core::open`]; `InvalidShelf("wrong_key")` when the library key
    /// is not the one this library's items were sealed under.
    pub fn open(db_path: &std::path::Path, key: &[u8; 32], library_key: &[u8; 32]) -> Result<Self> {
        let (store, library_key) = Self::open_store(db_path, key, library_key)?;
        Self::with_store(store, library_key.expose())
    }

    /// Opens a temporary in-memory Library restore reader. It can configure
    /// person-owned object storage, list backups, open manifests and download
    /// validated restore input without writing those operational credentials
    /// into a vault file. It is not a persistent library and must not be used
    /// for ordinary items.
    ///
    /// # Errors
    /// Any SQLite or random-source failure.
    #[cfg(feature = "shelf_own")]
    pub fn open_backup_reader(library_key: &[u8; 32]) -> Result<Self> {
        let mut store_key = [0; 32];
        getrandom::fill(&mut store_key).map_err(|_| CoreError::Store("random".into()))?;
        Self::with_store(
            crate::store::Store::open_in_memory(&store_key)?,
            library_key,
        )
    }

    fn open_store(
        db_path: &std::path::Path,
        key: &[u8; 32],
        library_key: &[u8; 32],
    ) -> Result<(crate::store::Store, SecretKey)> {
        let library_key = SecretKey::from_bytes(*library_key);
        let derived = crate::shelf_key::store_key(&library_key);
        let store = match crate::store::Store::open(db_path, &derived) {
            Ok(store) => store,
            Err(CoreError::StoreLocked) => {
                let legacy = match crate::store::Store::open(db_path, key) {
                    Ok(store) => store,
                    Err(CoreError::StoreLocked) => return Err(invalid("wrong_key")),
                    Err(e) => return Err(e),
                };
                // Validate before re-encrypting: a wrong recovery key must
                // never move the vault onto its own derived store key.
                Self::validate_library_key(&legacy, &library_key)?;
                legacy.rekey(&derived)?;
                drop(legacy);
                crate::store::Store::open(db_path, &derived)?
            }
            Err(e) => return Err(e),
        };
        Ok((store, library_key))
    }

    fn probe_matches(key: &SecretKey, check: &str) -> bool {
        let check_id = Uuid::nil();
        let Some(wrapped) = unhex(check) else {
            return false;
        };
        shelf_crypt::unwrap_file_key(key, &check_id, &wrapped).is_ok()
    }

    fn write_probe(store: &crate::store::Store, key: &SecretKey, row: &str) -> Result<String> {
        let probe = SecretKey::from_bytes([0; 32]);
        let wrapped = shelf_crypt::wrap_file_key(key, &Uuid::nil(), &probe)
            .map_err(|_| CoreError::Store("random".into()))?;
        let wrapped = hex(&wrapped);
        store.meta_set(row, Some(&wrapped))?;
        Ok(wrapped)
    }

    fn validate_library_key(store: &crate::store::Store, key: &SecretKey) -> Result<()> {
        if let Some(check) = store.meta_get(KEY_CHECK)? {
            if Self::probe_matches(key, &check) {
                return Ok(());
            }
        } else {
            // A vault written before the probe existed can still prove the
            // library key when it holds an item: every item row carries a
            // file key wrapped under it. Never write a first probe for a
            // wrong key when such proof is available.
            let row = store
                .conn
                .query_row("SELECT id, wrapped_key FROM shelf_items LIMIT 1", [], |r| {
                    Ok((r.get::<_, String>(0)?, r.get::<_, Vec<u8>>(1)?))
                })
                .optional()?;
            if let Some((id, wrapped)) = row {
                let id = parse_id(&id)?;
                shelf_crypt::unwrap_file_key(key, &id, &wrapped)
                    .map_err(|_| invalid("wrong_key"))?;
            }
            Self::write_probe(store, key, KEY_CHECK)?;
            return Ok(());
        }
        if let Some(pending) = store.meta_get(KEY_CHECK_PENDING)?
            && Self::probe_matches(key, &pending)
        {
            store.meta_set(KEY_CHECK, Some(&pending))?;
            store.meta_set(KEY_CHECK_PENDING, None)?;
            return Ok(());
        }
        Err(invalid("wrong_key"))
    }

    pub(crate) fn with_store(store: crate::store::Store, library_key: &[u8; 32]) -> Result<Self> {
        Self::with_store_remote(
            store,
            library_key,
            Box::new(crate::offline::Offline("library")),
        )
    }

    pub(crate) fn with_store_remote(
        store: crate::store::Store,
        library_key: &[u8; 32],
        remote: Box<dyn crate::remote::Remote>,
    ) -> Result<Self> {
        let key = SecretKey::from_bytes(*library_key);
        Self::validate_library_key(&store, &key)?;
        let mut core = Core::with_store(store, remote);
        // A Library vault can hold the only copy of `device` items and of
        // chunks still waiting to sync. Another account must never make
        // sign-in erase them; safe sign-out is an explicit later flow.
        core.protect_local_data_on_owner_change();
        *lock(&core.shelf.pack) = Some(Keys::derive(&key));
        *lock(&core.shelf.key) = Some(key);
        Ok(Self {
            core,
            portable_endpoint_control: None,
        })
    }

    /// Opens Dutiva Library against its Supabase project. The project holds
    /// ciphertext sync state only; the unwrapped library key never leaves
    /// this device. Until a founder-authorized project exists, callers pass
    /// a disposable local project's URL and anon key.
    ///
    /// # Errors
    /// As [`LibraryCore::open`].
    pub fn open_hosted(
        db_path: &std::path::Path,
        key: &[u8; 32],
        library_key: &[u8; 32],
        url: &str,
        anon_key: &str,
    ) -> Result<Self> {
        let (store, library_key) = Self::open_store(db_path, key, library_key)?;
        Self::with_store_remote(
            store,
            library_key.expose(),
            Box::new(crate::supabase::Supabase::library(url, anon_key)),
        )
    }

    /// Validates and canonicalizes a member-controlled portable endpoint
    /// address before a first vault chooses its remote profile.
    ///
    /// # Errors
    /// `Rejected("bad_endpoint")` when the endpoint is malformed or plaintext
    /// outside loopback.
    pub fn portable_endpoint_base(endpoint_url: &str) -> Result<String> {
        crate::portable::endpoint_base(endpoint_url)
    }

    /// Opens Dutiva Library against a member-controlled portable endpoint.
    /// The endpoint holds ciphertext sync state only; the unwrapped library
    /// key never leaves this device. A private plaintext HTTP endpoint accepted
    /// by the pre-TLS-hardening profile may still open so its local vault can
    /// reach endpoint correction/recovery; the transport refuses it before any
    /// network use.
    ///
    /// # Errors
    /// `Rejected("bad_endpoint")` when the endpoint is malformed or is plaintext
    /// outside a private/loopback recovery address; otherwise as [`LibraryCore::open`].
    pub fn open_portable(
        db_path: &std::path::Path,
        key: &[u8; 32],
        library_key: &[u8; 32],
        endpoint_url: &str,
    ) -> Result<Self> {
        let endpoint = crate::portable::endpoint_base_for_open(endpoint_url)?;
        let (store, library_key) = Self::open_store(db_path, key, library_key)?;
        let portable = crate::portable::Portable::library(&endpoint)?;
        let control = portable.endpoint_control();
        let mut opened = Self::with_store_remote(store, library_key.expose(), Box::new(portable))?;
        opened.portable_endpoint_control = Some(control);
        Ok(opened)
    }

    fn portable_endpoint(&self) -> Result<String> {
        self.portable_endpoint_control
            .as_ref()
            .map(crate::portable::PortableEndpointControl::get)
            .ok_or_else(|| invalid("not_portable"))
    }

    /// Replaces the endpoint for a vault that has not paired or registered.
    /// An equivalent canonical endpoint is a no-op; an actual correction
    /// abandons any unfinished pairing claim before it can be sent to another
    /// endpoint. Endpoint migration after pairing or registration is a
    /// separate recovery flow.
    ///
    /// # Errors
    /// `Rejected("bad_endpoint")` for malformed or disallowed endpoint text;
    /// `InvalidShelf` (`not_portable`, `already_signed_in`,
    /// `already_registered`) when correction is no longer safe; or a store
    /// failure.
    pub fn library_replace_unpaired_portable_endpoint(&self, endpoint_url: &str) -> Result<String> {
        let endpoint = Self::portable_endpoint_base(endpoint_url)?;
        let control = self
            .portable_endpoint_control
            .clone()
            .ok_or_else(|| invalid("not_portable"))?;
        let _one_at_a_time = lock(&self.core.shelf.portable_pairing);
        let _registration = lock(&self.core.shelf.hosted_registration);
        self.check_portable_pairing_available()?;
        if control.get() == endpoint {
            return Ok(endpoint);
        }
        self.core.db().meta_set(PORTABLE_PAIRING_STATE, None)?;
        control.set(endpoint.clone());
        Ok(endpoint)
    }

    /// Claims one portable pairing secret and adopts its device credential as
    /// this vault's sign-in. The complete pairing payload is written inside
    /// the encrypted vault before its first network use, so a lost answer is
    /// retried byte-for-byte rather than becoming a second claim. Success also
    /// seeds the hosted-device id that registration must use because `DLP1`
    /// credentials are bound to that device.
    ///
    /// When the vault already belongs to a portable member but its session is
    /// absent, the same exact claim is endpoint-access recovery: adoption
    /// replaces the retired local registration identity with a new paired one.
    /// The server device row it replaces is not deleted or revoked implicitly.
    ///
    /// # Errors
    /// `Rejected` for a disallowed endpoint or a malformed, unknown, expired or
    /// consumed pairing; `InvalidShelf` (`not_portable`, `already_signed_in`,
    /// `pairing_pending`, `unreadable`) for local state
    /// that cannot safely be overwritten; `Offline` for an uncertain network
    /// effect; or a store/server failure.
    pub fn library_pair_portable(&self, pairing_secret: &str) -> Result<()> {
        self.library_prepare_portable_pairing(pairing_secret)?;
        self.library_finish_portable_pairing(pairing_secret)
    }

    /// Writes the exact portable pairing claim inside the encrypted vault
    /// before its first network use. Browser callers must make that vault
    /// write durable before calling [`LibraryCore::library_finish_portable_pairing`].
    ///
    /// # Errors
    /// `Rejected` for malformed pairing text or a disallowed endpoint;
    /// `InvalidShelf` (`not_portable`, `already_signed_in`,
    /// `pairing_pending`, `unreadable`) for local state that cannot safely be overwritten; or a
    /// store failure. Existing registration material does not refuse pairing
    /// when no session remains: it is evidence that this is access recovery.
    pub fn library_prepare_portable_pairing(&self, pairing_secret: &str) -> Result<()> {
        let endpoint = Self::portable_endpoint_base(&self.portable_endpoint()?)?;
        if !crate::portable::valid_pairing_secret(pairing_secret) {
            return Err(CoreError::Rejected("invalid_pairing".into()));
        }
        let _one_at_a_time = lock(&self.core.shelf.portable_pairing);
        let _registration = lock(&self.core.shelf.hosted_registration);
        let recovery = self.portable_pairing_is_recovery()?;
        self.portable_pairing_state(&endpoint, pairing_secret, recovery)?;
        Ok(())
    }

    /// Sends the durable exact portable pairing claim and adopts its device
    /// credential as this vault's sign-in. Preparation and submission are
    /// separate so browser callers can commit the encrypted vault snapshot
    /// in between; after the first send, the same claim is retried
    /// byte-for-byte rather than becoming a second claim.
    ///
    /// # Errors
    /// `Rejected` for a disallowed endpoint or a malformed, unknown, expired or
    /// consumed pairing; `InvalidShelf` (`not_portable`, `already_signed_in`,
    /// `pairing_not_prepared`, `pairing_pending`, `unreadable`) for local
    /// state that cannot safely be overwritten;
    /// `Offline` for an uncertain network effect; or a store/server failure.
    pub fn library_finish_portable_pairing(&self, pairing_secret: &str) -> Result<()> {
        let endpoint = Self::portable_endpoint_base(&self.portable_endpoint()?)?;
        if !crate::portable::valid_pairing_secret(pairing_secret) {
            return Err(CoreError::Rejected("invalid_pairing".into()));
        }
        let _one_at_a_time = lock(&self.core.shelf.portable_pairing);
        let _registration = lock(&self.core.shelf.hosted_registration);
        self.portable_pairing_is_recovery()?;
        let Some(state) = self.read_portable_pairing_state(&endpoint, pairing_secret)? else {
            return Err(invalid("pairing_not_prepared"));
        };
        let portable = crate::portable::Portable::library(&endpoint)?;
        let claimed = portable.claim_pairing(
            &state.pairing_secret,
            &state.device_id,
            &state.credential_hash,
            &state.claim_id,
        );
        let member_id = match claimed {
            Ok(member_id) => member_id,
            Err(error) => {
                if matches!(
                    &error,
                    CoreError::Rejected(code)
                        if matches!(
                            code.as_str(),
                            "invalid_pairing"
                                | "pairing_not_found"
                                | "pairing_expired"
                                | "pairing_consumed"
                                | "operation_conflict"
                        )
                ) {
                    self.core.db().meta_set(PORTABLE_PAIRING_STATE, None)?;
                }
                return Err(error);
            }
        };
        let session = crate::portable::initial_session(
            &member_id,
            &state.device_id,
            &endpoint,
            &state.credential,
        )?;
        let adopted = self.adopt_portable_pairing(&state, &session);
        if matches!(
            &adopted,
            Err(CoreError::Rejected(code)) if code == "different_account"
        ) {
            // A successful claim cannot later return a different member. For
            // an already owned vault that makes the exact claim terminal:
            // keeping it would lock recovery behind a pairing that can never
            // be adopted, while the unusable credential belongs to another
            // member and must not be retained as local sign-in material.
            self.core.db().meta_set(PORTABLE_PAIRING_STATE, None)?;
        }
        adopted
    }

    fn check_portable_pairing_available(&self) -> Result<()> {
        let db = self.core.db();
        if crate::api::load_session(&db)?.is_some() {
            return Err(invalid("already_signed_in"));
        }
        if db.meta_get(crate::api::OWNER_KEY)?.is_some()
            || db.meta_get(HOSTED_DEVICE_ID)?.is_some()
            || db.meta_get(HOSTED_DEVICE_LABEL)?.is_some()
            || db.meta_get(HOSTED_DEVICE_CIPHER)?.is_some()
            || db.meta_get(HOSTED_DEVICE_REGISTERED)?.is_some()
        {
            return Err(invalid("already_registered"));
        }
        Ok(())
    }

    /// A signed-out vault with a portable owner or any registration material
    /// is recovering endpoint access rather than making first contact. The
    /// registration check deliberately differs from first-pair endpoint
    /// correction: recovery must be possible exactly because that material
    /// remains after a credential expires, is revoked or is lost.
    fn portable_pairing_is_recovery(&self) -> Result<bool> {
        self.portable_endpoint()?;
        let db = self.core.db();
        if crate::api::load_session(&db)?.is_some() {
            return Err(invalid("already_signed_in"));
        }
        Ok(db.meta_get(crate::api::OWNER_KEY)?.is_some()
            || db.meta_get(HOSTED_DEVICE_ID)?.is_some()
            || db.meta_get(HOSTED_DEVICE_LABEL)?.is_some()
            || db.meta_get(HOSTED_DEVICE_CIPHER)?.is_some()
            || db.meta_get(HOSTED_DEVICE_REGISTERED)?.is_some())
    }

    fn read_portable_pairing_state(
        &self,
        endpoint: &str,
        pairing_secret: &str,
    ) -> Result<Option<PortablePairingState>> {
        let db = self.core.db();
        let Some(text) = db.meta_get(PORTABLE_PAIRING_STATE)? else {
            return Ok(None);
        };
        let state: PortablePairingState =
            serde_json::from_str(&text).map_err(|_| invalid("unreadable"))?;
        if state.v != 1
            || !crate::portable::valid_lower_uuid(&state.device_id)
            || !crate::portable::valid_lower_uuid(&state.claim_id)
            || !crate::portable::valid_pairing_secret(&state.pairing_secret)
            || crate::portable::credential_hash(&state.credential)
                .map_err(|_| invalid("unreadable"))?
                != state.credential_hash
        {
            return Err(invalid("unreadable"));
        }
        if state.endpoint != endpoint || state.pairing_secret != pairing_secret {
            return Err(invalid("pairing_pending"));
        }
        Ok(Some(state))
    }

    fn portable_pairing_state(
        &self,
        endpoint: &str,
        pairing_secret: &str,
        recovery: bool,
    ) -> Result<PortablePairingState> {
        if let Some(state) = self.read_portable_pairing_state(endpoint, pairing_secret)? {
            return Ok(state);
        }

        let device_id = Uuid::new_v4().hyphenated().to_string();
        let claim_id = Uuid::new_v4().hyphenated().to_string();
        let (credential, credential_hash) = crate::portable::generate_device_credential()?;
        let state = PortablePairingState {
            v: 1,
            endpoint: endpoint.to_owned(),
            pairing_secret: pairing_secret.to_owned(),
            device_id,
            credential,
            credential_hash,
            claim_id,
            recovery,
        };
        let encoded = serde_json::to_string(&state).map_err(|_| CoreError::Store("json".into()))?;
        self.core
            .db()
            .meta_set(PORTABLE_PAIRING_STATE, Some(&encoded))?;
        Ok(state)
    }

    fn adopt_portable_pairing(
        &self,
        state: &PortablePairingState,
        session: &crate::remote::Session,
    ) -> Result<()> {
        let db = self.core.db();
        if db
            .meta_get(crate::api::OWNER_KEY)?
            .is_some_and(|owner| owner != session.user_id)
        {
            return Err(CoreError::Rejected("different_account".into()));
        }
        let session_json =
            serde_json::to_string(session).map_err(|_| CoreError::Store("bad_session".into()))?;
        let tx = db.conn.unchecked_transaction()?;
        if state.recovery {
            // Recovery intentionally pairs a replacement endpoint identity.
            // Clearing only local registration material preserves sync queues,
            // exact receipts and content state; the old server device row is
            // still inventory evidence until the person explicitly revokes it.
            for key in [
                HOSTED_DEVICE_ID,
                HOSTED_DEVICE_LABEL,
                HOSTED_DEVICE_CIPHER,
                HOSTED_DEVICE_REGISTERED,
            ] {
                tx.execute("DELETE FROM meta WHERE key = ?1", [key])?;
            }
        }
        for (meta_key, value) in [
            (crate::api::OWNER_KEY, session.user_id.as_str()),
            (crate::api::SESSION_KEY, session_json.as_str()),
            (HOSTED_DEVICE_ID, state.device_id.as_str()),
        ] {
            tx.execute(
                "INSERT INTO meta (key, value) VALUES (?1, ?2)                  ON CONFLICT (key) DO UPDATE SET value = excluded.value",
                params![meta_key, value],
            )?;
        }
        tx.execute("DELETE FROM meta WHERE key = ?1", [PORTABLE_PAIRING_STATE])?;
        tx.commit()?;
        Ok(())
    }

    /// Starts a sign-in code for the member's email. Library sign-up is
    /// self-serve; storage quota and ciphertext sync remain server-enforced.
    ///
    /// # Errors
    /// `Offline` or `Rejected` as the auth server answers.
    pub fn request_code(&self, email: &str) -> Result<()> {
        self.core.request_code(email)
    }

    /// Verifies the emailed sign-in code and keeps its session in this
    /// product's encrypted vault.
    ///
    /// # Errors
    /// `Rejected` for a wrong or expired code; a store or network failure.
    pub fn verify_code(&self, email: &str, code: &str) -> Result<()> {
        self.core.verify_code(email, code)
    }

    /// Accepts the emailed sign-in link's landing URL.
    ///
    /// # Errors
    /// `Rejected` when the URL carries no usable session or the server
    /// refuses it.
    pub fn accept_link(&self, url: &str) -> Result<()> {
        self.core.accept_link(url)
    }

    /// The signed-in email, if there is one. Works offline.
    ///
    /// # Errors
    /// A store failure.
    pub fn signed_in_email(&self) -> Result<Option<String>> {
        self.core.signed_in_email()
    }

    /// Counts what a safe sign-out confirmation must distinguish. Works
    /// offline and never decides deletion.
    ///
    /// # Errors
    /// A store failure.
    pub fn library_sign_out_summary(&self) -> Result<LibrarySignOutSummary> {
        self.borrow().library_sign_out_summary()
    }

    /// Ends this hosted sign-in without erasing the library. Device-only,
    /// own-storage, synced and not-yet-synced content all remain in the
    /// encrypted vault; the device registration remains exact-retry evidence
    /// for a later same-account sign-in. The current auth session is revoked
    /// server-side first; if that effect is uncertain, the local session is
    /// kept so sign-out can be retried.
    ///
    /// # Errors
    /// `Offline` for an uncertain network effect, or a store/server failure.
    /// An already absent session is already signed out and returns `Ok`.
    pub fn library_sign_out(&self) -> Result<()> {
        self.borrow().library_sign_out()
    }

    /// Erases Library's hosted account and this device's encrypted vault
    /// state. The server removes ciphertext objects, product rows and the Auth
    /// identity under the durable exact operation id. Once that operation is
    /// committed or accepted, the vault is wiped and re-encrypted under a
    /// fresh random library key. The caller must persist that fresh key (the
    /// bytes decoded from `shelf_recovery_code`) and remove the external
    /// sealed chunk files, which are app/platform storage outside the SQLite
    /// vault. If cleanup remains server-owned or device cleanup is incomplete,
    /// the call returns `Rejected("delete_incomplete")`. A pre-commit refusal
    /// or uncertain network effect forgets nothing and can be retried exactly.
    /// Copies on other devices or already in the person's own storage are not
    /// deleted by this call.
    ///
    /// # Errors
    /// `SignedOut` when sign-in is needed, `InvalidShelf` when the vault is not
    /// Library's or erasure is busy, `Offline` for an uncertain network effect,
    /// `Rejected` for the server's stable refusal or post-commit incomplete cleanup, or
    /// a store/server failure.
    pub fn library_erase_account(&self) -> Result<()> {
        self.borrow().library_erase_account()
    }

    /// Registers this device for Library's hosted ciphertext sync and
    /// returns its stable opaque device id. `label` is encrypted under the
    /// library key before it leaves the device; the first ciphertext is
    /// kept in the encrypted vault so an uncertain network retry is exact.
    ///
    /// # Errors
    /// `bad_label` for an empty label, `too_long` past 80 characters,
    /// `device_conflict` when a different label is offered for this vault's
    /// registered device, `incompatible_devices` when the account's device
    /// ciphertext does not authenticate under this vault's key, `SignedOut`
    /// when sign-in is needed, `Offline` for
    /// an uncertain network effect, `Rejected` for the server's stable
    /// refusal, or a store/server failure.
    pub fn library_register_device(&self, label: &str) -> Result<String> {
        self.borrow().library_register_device(label)
    }

    /// This vault's durable hosted device registration state, including a
    /// registration whose first exact network retry is still owed. Works
    /// offline; `registered` distinguishes that owed retry from server
    /// evidence. The label never leaves the device in clear text.
    ///
    /// # Errors
    /// `unreadable` when the encrypted registration state does not
    /// authenticate or decode, or a store failure.
    pub fn library_device_registration(&self) -> Result<Option<LibraryDeviceRegistration>> {
        self.borrow().library_device_registration()
    }

    /// Reads the server-maintained hosted storage gauge for member-facing
    /// presentation. The server remains the upload enforcement boundary; this
    /// snapshot never authorizes an upload by itself.
    ///
    /// # Errors
    /// `SignedOut` when sign-in is needed, `Offline` for an uncertain network
    /// effect, or a store/server failure.
    pub fn library_hosted_usage(&self) -> Result<LibraryHostedUsage> {
        self.borrow().library_hosted_usage()
    }

    /// Reads the member's hosted devices and opens their ciphertext labels
    /// with this vault's library key. The server transports ciphertext only.
    ///
    /// # Errors
    /// `SignedOut` when sign-in is needed, `Offline` for an uncertain network
    /// effect, `unreadable` when a row's ciphertext does not authenticate
    /// under this vault's key, or a store/server failure.
    pub fn library_devices(&self) -> Result<Vec<LibraryDevice>> {
        self.borrow().library_devices()
    }

    /// Replaces one active hosted device's label with ciphertext sealed under
    /// this library key. The operation is durable before its first network
    /// send and replayed byte-for-byte after an uncertain answer.
    ///
    /// # Errors
    /// `SignedOut` when sign-in is needed, `device_not_registered` before this
    /// device's completed registration, `busy` while another device mutation
    /// runs, `bad_label`/`too_long` for a bad label, `invalid_device` for a
    /// malformed target, and `Offline` while the server effect is uncertain.
    pub fn library_rename_device(&self, device_id: &str, label: &str) -> Result<()> {
        self.borrow().library_rename_device(device_id, label)
    }

    /// Revokes another active hosted device's current registration through
    /// exact retry. This is inventory/access housekeeping only: it does not
    /// erase that device's files, revoke its auth session or change the
    /// library key shared by hosted devices.
    ///
    /// # Errors
    /// `SignedOut` when sign-in is needed, `device_not_registered` before this
    /// device's completed registration, `busy` while another device mutation
    /// runs, `invalid_device` for a malformed target or this device itself,
    /// and `Offline` while the server effect is uncertain.
    pub fn library_revoke_device(&self, device_id: &str) -> Result<()> {
        self.borrow().library_revoke_device(device_id)
    }

    /// Synchronizes collection and item metadata with the hosted Library
    /// backend. Collections go before items because item records carry
    /// memberships; an item upsert waits for its committed object manifest.
    /// Recently deleted is carried in the item upsert, moving away is an
    /// encrypted remove tomb state, and deleting for good is an encrypted
    /// erase tomb state.
    ///
    /// # Errors
    /// `SignedOut` when sign-in is needed, `device_not_registered` before
    /// hosted device registration, `name_taken` when applying a remote row
    /// would violate the local collection-name rule, `missing_collection`
    /// or `sync_conflict` when the feed names state this vault cannot safely
    /// resolve, `unreadable` for ciphertext that does not authenticate or
    /// decode, `Offline` for an uncertain network effect, or a store/server
    /// failure.
    pub fn library_sync_metadata(&self) -> Result<LibraryMetadataSync> {
        self.borrow().library_sync_metadata()
    }

    /// Prepares hosted object manifests for `synced` items with local
    /// metadata work or unfinished upload evidence, then names each sealed
    /// chunk file the app still needs to hand to
    /// [`LibraryCore::library_hosted_put`]. A clean item pulled from the feed
    /// is not re-admitted merely because this device received it. An item
    /// with an empty chunk list
    /// is ready for [`LibraryCore::library_hosted_commit_uploads`]. The app
    /// carries ciphertext bytes only; every authenticated hosted-storage
    /// decision stays here.
    ///
    /// # Errors
    /// `SignedOut` when sign-in is needed, `device_not_registered` before
    /// hosted device registration, `Offline` for an uncertain network effect,
    /// `Rejected` for the server's stable refusal, `InvalidShelf` for corrupt
    /// local shelf state, or a store/server failure.
    pub fn library_hosted_uploads(&self) -> Result<Vec<LibraryHostedUpload>> {
        self.borrow().library_hosted_uploads()
    }

    /// Marks one declared chunk complete when the hosted server's ledger
    /// already has its object. This is the receiving-device path for ciphertext
    /// another device uploaded: no plaintext or ciphertext bytes are needed
    /// here, and a later download still authenticates the object under this
    /// library key before use. Returns `false` when the server does not yet
    /// have the object.
    ///
    /// # Errors
    /// `InvalidShelf`: `bad_name`, `not_found`, `not_synced`, `not_supported`
    /// or corrupt local upload state; `SignedOut` when sign-in is needed;
    /// `device_not_registered` before registration; `Offline` for an uncertain
    /// network effect; `Rejected` for the server's stable refusal; or a
    /// store/server failure.
    pub fn library_hosted_complete_present(&self, item_id: &str, name: &str) -> Result<bool> {
        self.borrow().library_hosted_complete_present(item_id, name)
    }

    /// Uploads or completes one sealed chunk for a `synced` item. The bytes
    /// are first proven to open to the keyed chunk id their file name claims;
    /// corrupt local bytes are never certified to the hosted ledger. When the
    /// network is metered, an item over 100 MB stops before signing or object
    /// network use unless the person has allowed large uploads there.
    ///
    /// # Errors
    /// `InvalidShelf`: `bad_name`, `not_found`, `not_synced`, `not_supported`,
    /// `deleted` or `unreadable`; `SignedOut` when sign-in is needed;
    /// `device_not_registered` before registration; `Offline` for an uncertain
    /// network/object effect; `Rejected` for the server's stable refusal; or a
    /// store/server failure.
    pub fn library_hosted_put(
        &self,
        item_id: &str,
        name: &str,
        bytes: &[u8],
        unmetered: bool,
    ) -> Result<()> {
        self.borrow()
            .library_hosted_put(item_id, name, bytes, unmetered)
    }

    /// Commits every fully uploaded hosted manifest. Commit is idempotent;
    /// the number returned is only manifests newly confirmed in this pass.
    ///
    /// # Errors
    /// `SignedOut` when sign-in is needed, `device_not_registered` before
    /// hosted device registration, `Offline` for an uncertain network effect,
    /// `Rejected` for the server's stable refusal, or a store/server failure.
    pub fn library_hosted_commit_uploads(&self) -> Result<u32> {
        self.borrow().library_hosted_commit_uploads()
    }

    /// Downloads one hosted ciphertext chunk for a `synced` item and proves
    /// it opens to the keyed chunk id its file name claims. The app writes
    /// the returned bytes under the same name, then confirms them with
    /// [`LibraryCore::library_hosted_downloaded`].
    ///
    /// # Errors
    /// `InvalidShelf`: `bad_name`, `not_found`, `not_synced`, `not_supported`
    /// or `unreadable`; `SignedOut` when sign-in is needed;
    /// `device_not_registered` before registration; `Offline` for an uncertain
    /// object read; `Rejected` for the server's stable refusal; `Server` for
    /// a malformed/substituted object answer or a server failure.
    pub fn library_hosted_download(&self, item_id: &str, name: &str) -> Result<Vec<u8>> {
        self.borrow().library_hosted_download(item_id, name)
    }

    /// Confirms ciphertext bytes the app wrote after
    /// [`LibraryCore::library_hosted_download`]. The core proves them again
    /// before updating the local generation length used by later uploads.
    ///
    /// # Errors
    /// `InvalidShelf`: `bad_name`, `not_found`, `not_synced`, `not_supported`
    /// or `unreadable`, or a store failure.
    pub fn library_hosted_downloaded(&self, item_id: &str, name: &str, bytes: &[u8]) -> Result<()> {
        self.borrow()
            .library_hosted_downloaded(item_id, name, bytes)
    }

    pub(crate) fn borrow(&self) -> LibraryCoreRef<'_> {
        LibraryCoreRef { core: &self.core }
    }

    #[cfg(all(test, feature = "agent"))]
    pub(crate) fn agent_run_at(&self, now: time::OffsetDateTime) -> Result<crate::agent::AgentRun> {
        self.core.agent_run_at(now)
    }

    /// Starts an object-only backup, or returns the interrupted job exactly
    /// as the encrypted vault recorded it. The job captures one consistent
    /// snapshot and file inventory; the app publishes only ciphertext bytes.
    ///
    /// # Errors
    /// `Rejected("not_set")` before own object storage is configured,
    /// `InvalidShelf("busy")` while an import, recompaction, hosted rewrite
    /// or incompatible key lifecycle is open, or a store/network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_begin(&self) -> Result<crate::shelf_backup::BackupJob> {
        self.borrow().shelf_backup_begin()
    }

    /// The interrupted backup publication job, if one is active.
    ///
    /// # Errors
    /// A store failure or corrupt durable job state.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_job(&self) -> Result<Option<crate::shelf_backup::BackupJob>> {
        self.borrow().shelf_backup_job()
    }

    /// Publishes one part of the vault snapshot captured by the active job.
    ///
    /// # Errors
    /// `not_found` without an active job, `out_of_order` for a part outside
    /// the captured snapshot, `backup_changed` if object-storage location or
    /// retry bytes changed, `Offline` for an uncertain object write, or a
    /// store/network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_put_vault_part(
        &self,
        index: u32,
    ) -> Result<crate::shelf_backup::BackupJob> {
        self.borrow().shelf_backup_put_vault_part(index)
    }

    /// Validates and publishes one part of an external sealed file named by
    /// the active job. `count` is the app's exact part count for that file;
    /// every non-final part must have the job's full `part_size`.
    ///
    /// # Errors
    /// `not_found`, `bad_name`, `unreadable`, `backup_changed`, `Offline`,
    /// or a store/network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_put_file_part(
        &self,
        name: &str,
        index: u32,
        count: u32,
        bytes: &[u8],
    ) -> Result<crate::shelf_backup::BackupJob> {
        self.borrow()
            .shelf_backup_put_file_part(name, index, count, bytes)
    }

    /// Cancels the active incomplete backup exactly, removing only objects
    /// below its prefix before removing local job state. A backup whose
    /// manifest already exists is never cancelled as incomplete.
    ///
    /// # Errors
    /// `not_found` without an active job, `backup_complete` once its manifest
    /// exists, `incomplete` if foreign objects remain below the prefix,
    /// `Offline`, or a store/network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_cancel(&self) -> Result<()> {
        self.borrow().shelf_backup_cancel()
    }

    /// Sweeps expired incomplete backup prefixes without touching complete
    /// backup manifests or unknown foreign objects. A prefix is eligible only
    /// after a conservative 24-hour grace period; a still-active local job is
    /// never swept. Returned count is the number of incomplete prefixes whose
    /// objects were removed completely.
    ///
    /// # Errors
    /// `Rejected("not_set")` before own object storage is configured,
    /// `incomplete` if objects appear or remain below a swept prefix,
    /// `Offline`, or a store/network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_sweep(&self) -> Result<u32> {
        self.borrow().shelf_backup_sweep()
    }

    /// Validates every uploaded object by reading it back, writes the sealed
    /// manifest last and closes the durable job. Retrying after a lost answer
    /// publishes byte-identical ciphertext and manifest bytes.
    ///
    /// # Errors
    /// `incomplete` until every part is uploaded, `unreadable` for damaged or
    /// inconsistent ciphertext, `backup_changed` after object-storage location
    /// changes, `Offline`, or a store/network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_finish(&self) -> Result<crate::shelf_backup::BackupInfo> {
        self.borrow().shelf_backup_finish()
    }

    /// Lists every complete backup visible under this library's own-storage
    /// root, newest first.
    ///
    /// # Errors
    /// `not_set` before own storage is configured, `unreadable` for a manifest
    /// that does not authenticate or validate, `Offline`, or a network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_list(&self) -> Result<Vec<crate::shelf_backup::BackupInfo>> {
        self.borrow().shelf_backup_list()
    }

    /// Opens and validates one complete backup's sealed manifest.
    ///
    /// # Errors
    /// `not_found` for a malformed/absent backup, `unreadable` for a manifest
    /// that does not authenticate or validate, `Offline`, or a network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_manifest(&self, id: &str) -> Result<crate::shelf_backup::BackupManifest> {
        self.borrow().shelf_backup_manifest(id)
    }

    /// Reads one object part named by a validated manifest, proving its exact
    /// length and BLAKE3 ciphertext digest before handing it to the app.
    ///
    /// # Errors
    /// `not_found`, `unreadable`, `Offline`, or a network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_part(&self, id: &str, object: &str) -> Result<Vec<u8>> {
        self.borrow().shelf_backup_part(id, object)
    }

    /// Downloads the whole scrubbed vault snapshot for a restore, validating
    /// every part. This only produces restore input for an empty replacement
    /// library: the caller closes this core, publishes the bytes before the
    /// vault is opened again, then restores the manifest's external files.
    ///
    /// # Errors
    /// `not_empty` when this library already holds content or sync evidence,
    /// `not_found`, `unreadable`, `Offline`, or a store/network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_restore_vault(&self, id: &str) -> Result<Vec<u8>> {
        self.borrow().shelf_backup_restore_vault(id)
    }

    /// Downloads one validated ciphertext part of an external file for a
    /// restore. The app writes it under the file name already present in the
    /// validated manifest, in part order.
    ///
    /// # Errors
    /// `not_found`, `unreadable`, `Offline`, or a network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_restore_file_part(
        &self,
        id: &str,
        name: &str,
        index: u32,
    ) -> Result<Vec<u8>> {
        self.borrow()
            .shelf_backup_restore_file_part(id, name, index)
    }

    /// Proves bytes read back after the app writes one restored file part.
    ///
    /// # Errors
    /// `not_found` or `unreadable` when the bytes are not exactly the
    /// manifest's validated ciphertext for that part, or a network failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_backup_validate_file_part(
        &self,
        id: &str,
        name: &str,
        index: u32,
        bytes: &[u8],
    ) -> Result<()> {
        self.borrow()
            .shelf_backup_validate_file_part(id, name, index, bytes)
    }

    /// The vault's bytes at rest, for the app to keep.
    ///
    /// # Errors
    /// As the store's read of its file.
    pub fn vault_snapshot(&self) -> Result<Vec<u8>> {
        self.core.vault_snapshot()
    }

    /// How many changes the vault has taken since it opened.
    #[must_use]
    pub fn vault_changes(&self) -> u64 {
        self.core.vault_changes()
    }

    /// Puts a snapshot back at `db_path` before the vault is opened there.
    /// Never over a vault already there: the one in place wins.
    ///
    /// # Errors
    /// [`CoreError::Store`] when the bytes can't be written.
    pub fn restore_vault_snapshot(db_path: &std::path::Path, bytes: &[u8]) -> Result<()> {
        Core::restore_vault_snapshot(db_path, bytes)
    }

    /// The person's assistant settings.
    ///
    /// # Errors
    /// A store failure.
    #[cfg(feature = "agent")]
    pub fn agent_settings(&self) -> Result<crate::agent::AgentSettings> {
        self.core.agent_settings()
    }

    /// Sets how far the assistant may go.
    ///
    /// # Errors
    /// `Rejected` for an unknown level; a store failure.
    #[cfg(feature = "agent")]
    pub fn agent_set_level(&self, level: &str) -> Result<crate::agent::AgentSettings> {
        self.core.agent_set_level(level)
    }

    /// Pauses or resumes the assistant.
    ///
    /// # Errors
    /// A store failure.
    #[cfg(feature = "agent")]
    pub fn agent_set_paused(&self, paused: bool) -> Result<crate::agent::AgentSettings> {
        self.core.agent_set_paused(paused)
    }

    /// Turns one kind of act on or off.
    ///
    /// # Errors
    /// `Rejected` for an unknown kind; a store failure.
    #[cfg(feature = "agent")]
    pub fn agent_set_act(&self, kind: &str, on: bool) -> Result<crate::agent::AgentSettings> {
        self.core.agent_set_act(kind, on)
    }

    /// Sets how many acts the assistant may take in a day.
    ///
    /// # Errors
    /// A store failure.
    #[cfg(feature = "agent")]
    pub fn agent_set_daily_max(&self, max: u32) -> Result<crate::agent::AgentSettings> {
        self.core.agent_set_daily_max(max)
    }

    /// The effective level of one kind of act.
    ///
    /// # Errors
    /// `Rejected` for an unknown kind.
    #[cfg(feature = "agent")]
    pub fn agent_effective(&self, kind: &str) -> Result<crate::agent::Level> {
        self.core.agent_effective(kind)
    }

    /// Runs the assistant's due work.
    ///
    /// # Errors
    /// A store or sync failure.
    #[cfg(feature = "agent")]
    pub fn agent_run(&self) -> Result<crate::agent::AgentRun> {
        self.core.agent_run()
    }

    /// Runs the assistant because the person asked.
    ///
    /// # Errors
    /// A store or sync failure.
    #[cfg(feature = "agent")]
    pub fn agent_ask(&self) -> Result<crate::agent::AgentRun> {
        self.core.agent_ask()
    }

    /// The proposals waiting on the person.
    ///
    /// # Errors
    /// A store failure.
    #[cfg(feature = "agent")]
    pub fn agent_proposals(&self) -> Result<Vec<crate::agent::AgentProposal>> {
        self.core.agent_proposals()
    }

    /// The assistant's recent acts and proposals.
    ///
    /// # Errors
    /// A store failure.
    #[cfg(feature = "agent")]
    pub fn agent_log(&self, limit: u32) -> Result<Vec<crate::agent::AgentProposal>> {
        self.core.agent_log(limit)
    }

    /// Approves a proposal.
    ///
    /// # Errors
    /// `Rejected` when it is gone or no longer waiting; a store or sync failure.
    #[cfg(feature = "agent")]
    pub fn agent_approve(&self, id: &str) -> Result<crate::agent::AgentProposal> {
        self.core.agent_approve(id)
    }

    /// Declines a proposal.
    ///
    /// # Errors
    /// `Rejected` when it is gone or no longer waiting; a store failure.
    #[cfg(feature = "agent")]
    pub fn agent_decline(&self, id: &str) -> Result<crate::agent::AgentProposal> {
        self.core.agent_decline(id)
    }

    /// Undoes an act that can still be undone.
    ///
    /// # Errors
    /// `Rejected` when it is gone or can't be undone; a store or sync failure.
    #[cfg(feature = "agent")]
    pub fn agent_undo(&self, id: &str) -> Result<crate::agent::AgentProposal> {
        self.core.agent_undo(id)
    }

    /// Puts a proposal off for a number of days.
    ///
    /// # Errors
    /// `Rejected` when it is gone or no longer waiting; a store failure.
    #[cfg(feature = "agent")]
    pub fn agent_later(&self, id: &str, days: u32) -> Result<crate::agent::AgentProposal> {
        self.core.agent_later(id, days)
    }

    /// Mutes the kind of act a proposal belongs to.
    ///
    /// # Errors
    /// `Rejected` when it is gone; a store failure.
    #[cfg(feature = "agent")]
    pub fn agent_mute(&self, id: &str) -> Result<crate::agent::AgentSettings> {
        self.core.agent_mute(id)
    }

    /// Unmutes one kind of act.
    ///
    /// # Errors
    /// `Rejected` for an unknown kind; a store failure.
    #[cfg(feature = "agent")]
    pub fn agent_unmute(&self, action: &str) -> Result<crate::agent::AgentSettings> {
        self.core.agent_unmute(action)
    }

    /// Sets the assistant's weekly review day, or clears it.
    ///
    /// # Errors
    /// `Rejected` for a day outside zero through six; a store failure.
    #[cfg(feature = "agent")]
    pub fn agent_set_weekly(&self, day: Option<u32>) -> Result<crate::agent::AgentSettings> {
        self.core.agent_set_weekly(day)
    }

    // ── recovery and device transfer ─────────────────────────────────

    /// The library key encoded as the recovery code the person may print
    /// or keep in a password manager.
    ///
    /// # Errors
    /// `InvalidShelf` `not_library`.
    pub fn shelf_recovery_code(&self) -> Result<String> {
        self.borrow().shelf_recovery_code()
    }

    /// Decodes a recovery code for the platform's key store, before a
    /// vault can be opened. The core never keeps the result; the platform
    /// writes it exactly as it writes a generated library key.
    ///
    /// # Errors
    /// `InvalidShelf` `bad_code` when the code is malformed or mistyped.
    pub fn shelf_recovery_key_bytes(code: &str) -> Result<[u8; 32]> {
        Ok(*crate::shelf_key::recovery_key(code)
            .map_err(key_problem)?
            .expose())
    }

    /// Adopts the library key in a recovery code on this open vault. Only
    /// an empty vault may adopt one: adoption rekeys that empty store but
    /// does not rewrap items another key made.
    ///
    /// # Errors
    /// `InvalidShelf` `bad_code`, `not_empty`, `busy` or `not_library`.
    pub fn shelf_adopt_recovery_code(&self, code: &str) -> Result<()> {
        self.borrow().shelf_adopt_recovery_code(code)
    }

    /// Starts receiving the library key on this device and returns its
    /// one-time invitation code. The invitation is public; the secret
    /// stays in memory for ten minutes.
    ///
    /// # Errors
    /// `InvalidShelf` `not_empty` or `not_library`; `Store` `random`.
    pub fn shelf_transfer_begin(&self) -> Result<String> {
        self.borrow().shelf_transfer_begin()
    }

    /// Wraps this device's library key for a receiving device's
    /// invitation code. The reply can be shown or copied: the key inside
    /// is sealed and never travels unwrapped.
    ///
    /// # Errors
    /// `InvalidShelf` `bad_code`, `bad_transfer` or `not_library`; `Store` `random`.
    pub fn shelf_transfer_offer(&self, invitation: &str) -> Result<String> {
        self.borrow().shelf_transfer_offer(invitation)
    }

    /// Opens a transfer reply on the receiving device and adopts its key.
    /// A mistyped reply may be tried again; successful adoption consumes
    /// the invitation.
    ///
    /// # Errors
    /// `InvalidShelf` `bad_code`, `bad_transfer`, `no_transfer`, `not_empty`,
    /// `busy` or `not_library`.
    pub fn shelf_transfer_accept(&self, offer: &str) -> Result<()> {
        self.borrow().shelf_transfer_accept(offer)
    }

    // ── importing ─────────────────────────────────────────────────────

    /// Begins keeping a file: its name, its size and its first bytes (at
    /// least [`SNIFF_LEN`], or the whole file if shorter), from which its
    /// kind is judged. The file then comes in slices of `slice_size`.
    ///
    /// # Errors
    /// `InvalidShelf`: `empty_file`, `too_large`, `not_library`.
    pub fn shelf_import_begin(
        &self,
        file_name: &str,
        size: u64,
        head: &[u8],
    ) -> Result<ShelfImport> {
        self.borrow().shelf_import_begin(file_name, size, head)
    }

    /// Takes slice `index` of an import (every slice, in order). Returns
    /// the chunks new to the library: the app keeps each before finishing.
    ///
    /// # Errors
    /// `InvalidShelf`: `no_import`, `out_of_order`, `too_large` (a slice of
    /// the wrong length, or past the format's limit).
    pub fn shelf_import_chunk(&self, id: &str, index: u32, plain: &[u8]) -> Result<Vec<ShelfFile>> {
        self.borrow().shelf_import_chunk(id, index, plain)
    }

    /// Seals what is left once every slice is in: the last chunks new to
    /// the library, for the app to keep; then [`LibraryCore::shelf_import_finish`].
    ///
    /// # Errors
    /// `InvalidShelf`: `no_import`, `incomplete`.
    pub fn shelf_import_flush(&self, id: &str) -> Result<Vec<ShelfFile>> {
        self.borrow().shelf_import_flush(id)
    }

    /// Finishes an import once it is flushed and its chunks are kept:
    /// reads its words and makes its thumbnail where it can, seals its
    /// manifest, and keeps it.
    ///
    /// # Errors
    /// `InvalidShelf`: `no_import`, `incomplete`; a store failure.
    pub fn shelf_import_finish(&self, id: &str) -> Result<ShelfItem> {
        self.borrow().shelf_import_finish(id)
    }

    /// Drops an import under way; the app removes what it wrote (the
    /// files no item owns, at the latest when it next opens).
    pub fn shelf_import_cancel(&self, id: &str) {
        self.borrow().shelf_import_cancel(id);
    }

    /// The pieces an item is made of, in order: which file the app reads,
    /// where, and how many bytes each opens to.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found`; `unreadable` when its manifest or a
    /// chunk it lists is missing.
    pub fn shelf_pieces(&self, id: &str) -> Result<Vec<ShelfPiece>> {
        self.borrow().shelf_pieces(id)
    }

    /// Opens piece `index` of an item from the sealed bytes the app read.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found`; `unreadable` when the bytes don't open
    /// (changed, moved, another item's or another library's, or a chunk
    /// whose content isn't its name).
    pub fn shelf_open_piece(&self, id: &str, index: u32, sealed: &[u8]) -> Result<Vec<u8>> {
        self.borrow().shelf_open_piece(id, index, sealed)
    }

    /// An item's file from its stored stream (its pieces opened, in order,
    /// end to end), checked against what its manifest says it rebuilds
    /// to: the stream itself, the original JPEG of a `jpeg_jxl` item, or a
    /// fresh PNG of a `png_jxl_pixels` item's pixels. A `shelf@1` item's
    /// pieces are its file.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found`; `unreadable` when what was handed over
    /// doesn't rebuild to the original.
    pub fn shelf_original(&self, id: &str, stored: &[u8]) -> Result<Vec<u8>> {
        self.borrow().shelf_original(id, stored)
    }

    /// Library's settings the core keeps.
    ///
    /// # Errors
    /// `InvalidShelf("not_library")`; a store failure.
    pub fn shelf_settings(&self) -> Result<ShelfSettings> {
        self.borrow().shelf_settings()
    }

    /// Records whether the person agrees that a PNG may be kept as its
    /// pixels. Items already kept stay as they are.
    ///
    /// # Errors
    /// `InvalidShelf("not_library")`; a store failure.
    pub fn shelf_set_png_pixels(&self, agreed: bool) -> Result<ShelfSettings> {
        self.borrow().shelf_set_png_pixels(agreed)
    }

    /// Records whether hosted chunks for items over 100 MB may upload on a
    /// metered network from this device. Items already kept stay queued.
    ///
    /// # Errors
    /// `InvalidShelf("not_library")`; a store failure.
    pub fn shelf_set_large_uploads_on_metered(&self, allowed: bool) -> Result<ShelfSettings> {
        self.borrow().shelf_set_large_uploads_on_metered(allowed)
    }

    /// A book's chapters in reading order, from its whole file: EPUB's
    /// spine, each chapter's heading and paragraphs.
    ///
    /// # Errors
    /// `InvalidShelf("unreadable")` for a file that is not an EPUB.
    pub fn shelf_book_chapters(&self, bytes: &[u8]) -> Result<Vec<ShelfChapter>> {
        self.borrow().shelf_book_chapters(bytes)
    }

    // ── items ─────────────────────────────────────────────────────────

    /// One item, deleted or not.
    ///
    /// # Errors
    /// A store failure; `not_library`.
    pub fn shelf_item(&self, id: &str) -> Result<Option<ShelfItem>> {
        self.borrow().shelf_item(id)
    }

    /// The items on the shelf (Recently deleted left out).
    ///
    /// # Errors
    /// `InvalidShelf`: `bad_kind`, `bad_sort`.
    pub fn shelf_items(&self, filter: &ShelfFilter) -> Result<Vec<ShelfItem>> {
        self.borrow().shelf_items(filter)
    }

    /// An item's thumbnail (a JPEG), if it has one.
    ///
    /// # Errors
    /// A store failure.
    pub fn shelf_thumbnail(&self, id: &str) -> Result<Option<Vec<u8>>> {
        self.borrow().shelf_thumbnail(id)
    }

    /// Changes an item's title, tags, notes and author.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found`, `blank_title`, `too_long`,
    /// `too_many_tags`.
    pub fn shelf_update(&self, id: &str, edit: ShelfEdit) -> Result<ShelfItem> {
        self.borrow().shelf_update(id, edit)
    }

    /// Keeps where an item was left off.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found`, `too_long`.
    pub fn shelf_set_left_off(&self, id: &str, locator: &str, fraction: f64) -> Result<()> {
        self.borrow().shelf_set_left_off(id, locator, fraction)
    }

    /// Where an item is kept: `device` or `own` (`synced` needs Library's
    /// server, which isn't built; ADR-0028, decisions 7 and 14). Moving
    /// an item to `own` queues its upload; taking it back tells the
    /// server to forget it.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found`, `bad_place`, `not_supported` (`own` in a
    /// core built without that client, or a `shelf@1` item, whose one file
    /// has no remote chunk upload path). `Rejected("not_set")` when `own`
    /// isn't set up.
    #[cfg(feature = "shelf")]
    pub fn shelf_set_place(&self, id: &str, place: &str) -> Result<ShelfItem> {
        self.borrow().shelf_set_place(id, place)
    }

    // ── deleting ──────────────────────────────────────────────────────

    /// Moves an item to Recently deleted for [`KEEP_DELETED_DAYS`] days.
    ///
    /// # Errors
    /// `InvalidShelf("not_found")`.
    pub fn shelf_delete(&self, id: &str) -> Result<()> {
        self.borrow().shelf_delete(id)
    }

    /// Brings an item back from Recently deleted, into its collections.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found`, `not_deleted`.
    pub fn shelf_restore(&self, id: &str) -> Result<()> {
        self.borrow().shelf_restore(id)
    }

    /// What is in Recently deleted, most recently deleted first.
    ///
    /// # Errors
    /// A store failure.
    pub fn shelf_deleted(&self) -> Result<Vec<ShelfItem>> {
        self.borrow().shelf_deleted()
    }

    /// Deletes an item from Recently deleted for good. Returns the files
    /// the app removes: its own file (`shelf@1`), and the chunks no other
    /// manifest lists.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found`, `not_deleted`.
    pub fn shelf_delete_forever(&self, id: &str) -> Result<Vec<String>> {
        self.borrow().shelf_delete_forever(id)
    }

    /// Removes what has been in Recently deleted for [`KEEP_DELETED_DAYS`]
    /// days. Returns the files the app removes, as
    /// [`LibraryCore::shelf_delete_forever`] does. Run on open.
    ///
    /// # Errors
    /// A store failure; `unreadable` when a manifest doesn't open (then
    /// nothing is removed).
    pub fn shelf_sweep(&self) -> Result<Vec<String>> {
        self.borrow().shelf_sweep()
    }

    /// Every file the library keeps on this device. A file the app holds
    /// that isn't here is left from an import that didn't finish.
    ///
    /// # Errors
    /// A store failure.
    pub fn shelf_files(&self) -> Result<Vec<String>> {
        self.borrow().shelf_files()
    }

    // ── search ────────────────────────────────────────────────────────

    /// Items whose title, tags, notes, author or words match every word
    /// of `query` (each as a prefix), best first. Recently deleted is left
    /// out.
    ///
    /// # Errors
    /// A store failure.
    pub fn shelf_search(&self, query: &str) -> Result<Vec<ShelfHit>> {
        self.borrow().shelf_search(query)
    }

    // ── collections ───────────────────────────────────────────────────

    /// Every collection, by name.
    ///
    /// # Errors
    /// A store failure.
    pub fn shelf_collections(&self) -> Result<Vec<ShelfCollection>> {
        self.borrow().shelf_collections()
    }

    /// Makes a collection (no `id`) or renames one.
    ///
    /// # Errors
    /// `InvalidShelf`: `blank_name`, `too_long`, `name_taken`, `not_found`.
    pub fn shelf_save_collection(&self, id: Option<&str>, name: &str) -> Result<ShelfCollection> {
        self.borrow().shelf_save_collection(id, name)
    }

    /// Deletes a collection; its items stay on the shelf.
    ///
    /// # Errors
    /// `InvalidShelf("not_found")`.
    pub fn shelf_delete_collection(&self, id: &str) -> Result<()> {
        self.borrow().shelf_delete_collection(id)
    }

    /// Puts an item in a collection, or takes it out.
    ///
    /// # Errors
    /// `InvalidShelf("not_found")` for either.
    pub fn shelf_set_in_collection(
        &self,
        item: &str,
        collection: &str,
        member: bool,
    ) -> Result<()> {
        self.borrow()
            .shelf_set_in_collection(item, collection, member)
    }

    // ── streaming ─────────────────────────────────────────────────────

    /// A top-level MP4 box's header, from the item's bytes at its start
    /// (16 are enough): how the app walks to the file's index.
    ///
    /// # Errors
    /// `InvalidShelf("not_library")`.
    pub fn shelf_mp4_box(&self, head: &[u8]) -> Result<Option<ShelfBox>> {
        self.borrow().shelf_mp4_box(head)
    }

    /// Opens an MP4 video or song for streaming from its index (the whole
    /// `moov` box, read from the item): the init segment, and where
    /// each fragment starts. The file itself is never changed.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found`; `not_streamable` for anything but
    /// an MP4 whose tracks this names (H.264 video; AAC, Opus or FLAC
    /// audio) and whose samples are inside the file. The app then plays
    /// the whole decrypted copy.
    pub fn shelf_stream_open(&self, id: &str, moov: &[u8]) -> Result<ShelfStream> {
        self.borrow().shelf_stream_open(id, moov)
    }

    /// Fragment `index` of an open stream.
    ///
    /// # Errors
    /// `InvalidShelf`: `no_stream` (not opened, or closed); `not_found`
    /// past the last fragment.
    pub fn shelf_stream_fragment(&self, id: &str, index: u32) -> Result<ShelfFragment> {
        self.borrow().shelf_stream_fragment(id, index)
    }

    /// Closes a stream.
    pub fn shelf_stream_close(&self, id: &str) {
        self.borrow().shelf_stream_close(id);
    }

    // ── recompaction ──────────────────────────────────────────────────

    /// The chunks to recompact now (at most [`RECOMPACT_BATCH`] file
    /// names), given what the app reports of the device: charging, on an
    /// unmetered network (Wi-Fi or a wire), and idle for `idle_secs`
    /// seconds. Nothing unless all three hold and it has been idle
    /// [`RECOMPACT_IDLE_SECS`]; nothing once every chunk has been tried.
    ///
    /// # Errors
    /// `InvalidShelf("not_library")`; a store failure.
    pub fn shelf_recompact_due(
        &self,
        charging: bool,
        unmetered: bool,
        idle_secs: u32,
    ) -> Result<Vec<String>> {
        self.borrow()
            .shelf_recompact_due(charging, unmetered, idle_secs)
    }

    /// Recompacts one chunk from the sealed bytes the app read: its
    /// replacement, rewritten at zstd's high level and checked (it opens to
    /// the same content under the same id), for the app to write over the
    /// file and then report with [`LibraryCore::shelf_recompact_kept`]; or `None`
    /// when it isn't worth it (under 2%), and the chunk is not tried again.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found` for a name that isn't a chunk the
    /// library holds; `unreadable` when the bytes don't open.
    pub fn shelf_recompact_chunk(&self, name: &str, sealed: &[u8]) -> Result<Option<ShelfFile>> {
        self.borrow().shelf_recompact_chunk(name, sealed)
    }

    /// Records that the app wrote a recompacted chunk over its file: its
    /// new size counts from now on.
    ///
    /// # Errors
    /// `InvalidShelf("not_found")` for a chunk not handed out by
    /// [`LibraryCore::shelf_recompact_chunk`].
    pub fn shelf_recompact_kept(&self, name: &str) -> Result<()> {
        self.borrow().shelf_recompact_kept(name)
    }

    /// What the library holds on this device.
    ///
    /// # Errors
    /// A store failure.
    pub fn shelf_usage(&self) -> Result<ShelfUsage> {
        self.borrow().shelf_usage()
    }
    /// The person's own storage, if set up.
    ///
    /// # Errors
    /// A store failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_own(&self) -> Result<Option<OwnSite>> {
        self.borrow().shelf_own()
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
    #[cfg(feature = "shelf_own")]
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
        self.borrow()
            .shelf_own_set(url, bucket, prefix, region, key_id, secret, by_default)
    }

    /// "Test the connection": lists the bucket's first key. A refused
    /// call carries the plain code the app words (`wrong_key`,
    /// `no_bucket`, `Offline` for "can't reach it").
    ///
    /// # Errors
    /// `Rejected` `not_set` when there is nothing to test; the `S3`
    /// error contract otherwise.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_own_test(&self) -> Result<()> {
        self.borrow().shelf_own_test()
    }

    /// Forgets the person's own storage (the secret included). Items
    /// stay where they are; nothing is removed from the server.
    ///
    /// # Errors
    /// A store failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_own_clear(&self) -> Result<()> {
        self.borrow().shelf_own_clear()
    }

    /// The chunk files whose sealed bytes the app should hand to
    /// [`LibraryCore::shelf_own_put`]: every chunk an `own` item's manifest
    /// names that the server isn't known to hold yet.
    ///
    /// # Errors
    /// A store failure.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_own_uploads(&self) -> Result<Vec<String>> {
        self.borrow().shelf_own_uploads()
    }

    /// Sends one chunk file to the person's server (the bytes the app
    /// read from its own copy), after proving they open under the chunk's
    /// name, and marks it held there.
    ///
    /// # Errors
    /// `Rejected` `not_set`, `bad_name`; `InvalidShelf` `unreadable` for
    /// bytes that do not prove their chunk; the `S3` error contract.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_own_put(&self, name: &str, bytes: &[u8]) -> Result<()> {
        self.borrow().shelf_own_put(name, bytes)
    }

    /// Reads one piece of an `own` item: the sealed bytes fetched from
    /// the person's server, still sealed. For a `shelf@2` piece it is
    /// the whole chunk object; for a `shelf@1` item, the byte range of
    /// its `.shelf` object. The app validates it with `shelf_open_piece`
    /// before keeping it as its local copy.
    ///
    /// # Errors
    /// `InvalidShelf`: `not_found`, `not_own`. `Rejected` `not_found`
    /// when the object is gone; the `S3` error contract otherwise.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_fetch(&self, id: &str, index: u32) -> Result<Vec<u8>> {
        self.borrow().shelf_fetch(id, index)
    }

    /// The `own` half of sync: pushes queued forgets, collection records
    /// then changed item records; pulls what other devices changed; then,
    /// only when every newest object it pulled read cleanly, sweeps remote
    /// chunks a tomb captured for its forget and tombs past their expiry.
    ///
    /// # Errors
    /// The `S3` error contract; `InvalidShelf` `not_library`; a store
    /// failure. A record that won't open is skipped, not fatal.
    #[cfg(feature = "shelf_own")]
    pub fn shelf_own_sync(&self) -> Result<OwnSync> {
        self.borrow().shelf_own_sync()
    }
}

#[cfg_attr(not(feature = "all-products"), allow(dead_code))] // feature-dependent implementations
impl Core {
    #[cfg(feature = "agent")]
    pub(crate) fn library(&self) -> LibraryCoreRef<'_> {
        LibraryCoreRef { core: self }
    }
}

impl LibraryCoreRef<'_> {
    pub(crate) fn shelf_product(&self) -> Result<()> {
        if self.backend_is_library() {
            Ok(())
        } else {
            Err(invalid("not_library"))
        }
    }

    pub(crate) fn library_key(&self) -> Result<SecretKey> {
        lock(&self.shelf_state().key)
            .clone()
            .ok_or_else(|| invalid("not_library"))
    }

    pub(crate) fn library_sign_out_summary(&self) -> Result<LibrarySignOutSummary> {
        self.shelf_product()?;
        let db = self.db();
        let (device, own, synced) = db.conn.query_row(
            "SELECT \
             count(*) FILTER (WHERE place = 'device'), \
             count(*) FILTER (WHERE place = 'own'), \
             count(*) FILTER (WHERE place = 'synced') \
             FROM shelf_items",
            [],
            |r| {
                Ok((
                    r.get::<_, i64>(0)?,
                    r.get::<_, i64>(1)?,
                    r.get::<_, i64>(2)?,
                ))
            },
        )?;
        let waiting: i64 = db.conn.query_row(
            "SELECT \
             (SELECT count(*) FROM shelf_hosted_collections WHERE dirty = 1) + \
             (SELECT count(*) FROM shelf_hosted_items WHERE dirty = 1) + \
             (SELECT count(*) FROM shelf_hosted_items \
             WHERE dirty = 0 AND server_revision IS NOT NULL AND object_cleanup_done = 0) + \
             (SELECT count(*) FROM shelf_hosted_uploads WHERE committed = 0) + \
             (SELECT count(*) FROM shelf_hosted_rewrites)",
            [],
            |r| r.get(0),
        )?;
        Ok(LibrarySignOutSummary {
            device_items: u32::try_from(device).unwrap_or(u32::MAX),
            own_items: u32::try_from(own).unwrap_or(u32::MAX),
            synced_items: u32::try_from(synced).unwrap_or(u32::MAX),
            waiting_work: u32::try_from(waiting).unwrap_or(u32::MAX),
        })
    }

    pub(crate) fn library_sign_out(&self) -> Result<()> {
        self.shelf_product()?;
        self.core.end_session_preserving_data()
    }

    /// Erases the hosted account through its durable exact operation, then
    /// wipes this vault. A pending or post-commit cleanup failure is already
    /// server-owned erasure work, so the device still forgets its copy and the
    /// caller receives the platform's stable `delete_incomplete` state.
    pub(crate) fn library_erase_account(&self) -> Result<()> {
        self.shelf_product()?;
        let operation = self.core.erasure_operation_id()?;
        // Hold the hosted sequences for the whole server operation and local
        // wipe. Otherwise a background metadata/object/device completion could
        // write rows back into the vault after `sign_out` erased them. Taking
        // the outer sequence before the upload guard follows every hosted
        // operation's existing lock order.
        // A receiving transfer holds its secret while adoption waits for the
        // sync and key-lifecycle sequences, so this guard must be outermost
        // here. The plaintext manifest/recompaction guards then serialize
        // reads and rewrite handoff with the wipe instead of letting erased
        // library state survive in memory.
        let mut transfer = lock(&self.shelf_state().transfer);
        #[cfg(feature = "shelf_own")]
        let _own_sequence = lock(&self.shelf_state().own_sync);
        #[cfg(feature = "shelf_own")]
        let mut own_s3 = lock(&self.shelf_state().own_s3);
        let _hosted_sequence = lock(&self.shelf_state().hosted_sync);
        let _hosted_uploads = lock(&self.shelf_state().hosted_upload);
        let _hosted_devices = lock(&self.shelf_state().hosted_devices);
        let mut manifests = lock(&self.shelf_state().manifests);
        let mut recompacted = lock(&self.shelf_state().recompacted);
        let _key_lifecycle = lock(&self.shelf_state().key_lifecycle);
        // Keep these held for the whole operation as well: merely checking
        // them would let a new import/read start after the check and lose its
        // in-memory/plaintext boundary underneath the wipe.
        let imports = lock(&self.shelf_state().imports);
        let streams = lock(&self.shelf_state().streams);
        if !imports.is_empty() || !streams.is_empty() {
            return Err(invalid("busy"));
        }
        let erased = self
            .core
            .erasure_call(|token| self.core.remote.library_erase_account(token, &operation));
        let mut wipe = |core: &Self| -> Result<()> {
            core.core.sign_out()?;
            transfer.take();
            manifests.clear();
            recompacted.clear();
            #[cfg(feature = "shelf_own")]
            own_s3.take();
            // Erasure must not leave this device's library key able to open a
            // copy of the wiped vault. The vault is empty now, so the same
            // atomic empty-vault rekey path moves it to a fresh random key.
            let key = SecretKey::generate().map_err(|_| CoreError::Store("random".into()))?;
            core.shelf_rekey_empty(key)
        };
        let incomplete = || CoreError::Rejected("delete_incomplete".into());
        match erased {
            Ok(true) => match wipe(self) {
                Ok(()) => Ok(()),
                // The account is already erased server-side. A local cleanup
                // failure must stay in the platform's stable post-commit state
                // so the app still removes every ciphertext file it can reach.
                Err(_) => Err(incomplete()),
            },
            Ok(false) => {
                let _ = wipe(self);
                Err(incomplete())
            }
            Err(CoreError::Server(code)) if code == "erasure_incomplete" => {
                let _ = wipe(self);
                Err(incomplete())
            }
            Err(err) => Err(err),
        }
    }

    /// Proves the account's existing device ciphertext belongs to this
    /// vault's library key before hosted registration may write. A network
    /// or session failure stays retryable; ciphertext that does not open is
    /// a distinct incompatibility because the row may belong to an
    /// independently keyed vault or be damaged.
    fn ensure_hosted_device_key_compatible(&self) -> Result<()> {
        if let Err(err) = self.library_devices() {
            if matches!(&err, CoreError::InvalidShelf(code) if code == "unreadable") {
                return Err(invalid("incompatible_devices"));
            }
            return Err(err);
        }
        Ok(())
    }

    /// Registers this vault's durable hosted device id. The encrypted label
    /// is generated before the first network call that carries it and reused
    /// byte-for-byte on retry; the server sees only its ciphertext. Only
    /// authoritative revocation evidence retires that exact retry and starts a
    /// fresh replacement identity.
    pub(crate) fn library_register_device(&self, label: &str) -> Result<String> {
        let _registration = lock(&self.shelf_state().hosted_registration);
        self.library_register_device_inner(label, 0)
    }

    fn library_register_device_inner(&self, label: &str, recovery_attempts: u8) -> Result<String> {
        self.shelf_product()?;
        let label = valid_device_label(label)?;

        let (existing_id, existing_label, existing_cipher, existing_registered) = {
            let db = self.db();
            (
                db.meta_get(HOSTED_DEVICE_ID)?,
                db.meta_get(HOSTED_DEVICE_LABEL)?,
                db.meta_get(HOSTED_DEVICE_CIPHER)?,
                db.meta_get(HOSTED_DEVICE_REGISTERED)?,
            )
        };
        // Successful portable pairing seeds exactly this one-field partial
        // state before any label exists. It is not a sent registration: it is
        // the device id the `DLP1` credential is bound to, so registration
        // must reuse it rather than minting an unpaired id.
        let paired_device_id = if existing_id.is_some()
            && existing_label.is_none()
            && existing_cipher.is_none()
            && existing_registered.is_none()
        {
            existing_id.clone()
        } else {
            None
        };
        let mut key_lifecycle = None;
        let mut compatibility_proven = false;
        let (device_id, ciphertext, already_registered) =
            if let (Some(id), Some(saved_label), Some(cipher)) =
                (existing_id, existing_label, existing_cipher)
            {
                Uuid::parse_str(&id).map_err(|_| invalid("unreadable"))?;
                if saved_label != label {
                    return Err(invalid("device_conflict"));
                }
                if open_hosted_device_label(&self.library_key()?, &id, &cipher)? != label {
                    return Err(invalid("unreadable"));
                }
                (id, cipher, existing_registered.as_deref() == Some("1"))
            } else {
                // A partial triplet cannot represent a sent registration: the
                // complete ciphertext is always written before its first
                // registration network use. Prove key compatibility before
                // creating that durable identity, since
                // adopting the right key later must not inherit ciphertext sealed
                // under the wrong one. The key lifecycle is serialized only
                // until that evidence exists: once the triplet is durable,
                // adoption itself fails closed, so the network registration
                // need not hold up key recovery or transfer work.
                key_lifecycle = Some(match self.shelf_state().key_lifecycle.try_lock() {
                    Ok(guard) => guard,
                    Err(std::sync::TryLockError::Poisoned(poisoned)) => poisoned.into_inner(),
                    Err(std::sync::TryLockError::WouldBlock) => return Err(invalid("busy")),
                });
                self.ensure_hosted_device_key_compatible()?;
                compatibility_proven = true;
                let id =
                    paired_device_id.unwrap_or_else(|| Uuid::new_v4().hyphenated().to_string());
                Uuid::parse_str(&id).map_err(|_| invalid("unreadable"))?;
                let key = self.library_key()?;
                let cipher = seal_hosted_device_label(&key, &id, label)?;
                let db = self.db();
                let tx = db.conn.unchecked_transaction()?;
                for (meta_key, value) in [
                    (HOSTED_DEVICE_ID, id.as_str()),
                    (HOSTED_DEVICE_LABEL, label),
                    (HOSTED_DEVICE_CIPHER, cipher.as_str()),
                ] {
                    tx.execute(
                        "INSERT INTO meta (key, value) VALUES (?1, ?2) \
                         ON CONFLICT (key) DO UPDATE SET value = excluded.value",
                        params![meta_key, value],
                    )?;
                }
                tx.execute(
                    "DELETE FROM meta WHERE key = ?1",
                    [HOSTED_DEVICE_REGISTERED],
                )?;
                tx.commit()?;
                (id, cipher, false)
            };
        drop(key_lifecycle);
        if already_registered {
            return Ok(device_id);
        }

        // Before a first successful registration, prove every device row
        // already on the account opens under this vault's library key. An
        // independently keyed fresh vault must never become another hosted
        // writer merely because it can sign in: its later labels/metadata
        // would be unreadable to the library's real devices. Rows sealed
        // under the same key do not block a distinct transferred device.
        if !compatibility_proven {
            self.ensure_hosted_device_key_compatible()?;
        }
        // Inventory itself is server evidence: a first registration whose
        // answer was lost may already be present. If that read reconciled the
        // durable marker (including an authenticated rename made meanwhile),
        // no stale registration ciphertext may be sent again.
        if self.db().meta_get(HOSTED_DEVICE_REGISTERED)?.as_deref() == Some("1") {
            return Ok(device_id);
        }
        if !self.registration_matches(&device_id, &ciphertext)? {
            return self.restart_device_registration(label, recovery_attempts);
        }

        self.send_hosted_device_registration(label, &device_id, &ciphertext, recovery_attempts)
    }

    fn send_hosted_device_registration(
        &self,
        label: &str,
        device_id: &str,
        ciphertext: &str,
        recovery_attempts: u8,
    ) -> Result<String> {
        let mut session = self.core.fresh_session()?;
        let sent = match self.core.remote.library_register_device(
            &session.access_token,
            &session.user_id,
            device_id,
            ciphertext,
        ) {
            Ok(()) => Ok(()),
            Err(CoreError::SignedOut) => {
                session = self.core.renew(&session)?;
                self.core.remote.library_register_device(
                    &session.access_token,
                    &session.user_id,
                    device_id,
                    ciphertext,
                )
            }
            Err(err) => Err(err),
        };
        if let Err(err) = sent {
            // A rename can land between the pre-write inventory proof and an
            // exact registration retry, making that byte-for-byte retry a
            // ciphertext conflict even though the original registration did
            // land. Re-read server evidence before failing: authenticated
            // inventory for this device is proof of registration, while an
            // unreadable row remains an incompatibility rather than success.
            if matches!(&err, CoreError::Rejected(code) if code == "device_conflict") {
                let proven = self
                    .library_devices()
                    .is_ok_and(|rows| rows.iter().any(|row| row.id == device_id && !row.revoked));
                if proven {
                    return Ok(device_id.to_owned());
                }
            }
            if matches!(&err, CoreError::Rejected(code) if code == "device_revoked")
                && self.library_devices().is_ok()
                && !self.registration_matches(device_id, ciphertext)?
            {
                return self.restart_device_registration(label, recovery_attempts);
            }
            return Err(err);
        }
        // A second device can race the first check. Re-read after the write
        // before marking registration complete. When this proof cannot finish,
        // exact retry remains safe because the ciphertext is unchanged; when it
        // proves revocation, the revoked id is already a terminal registration
        // identity and only a replacement may continue.
        self.ensure_hosted_device_key_compatible()?;
        if !self.registration_matches(device_id, ciphertext)? {
            return self.restart_device_registration(label, recovery_attempts);
        }
        self.db().meta_set(HOSTED_DEVICE_REGISTERED, Some("1"))?;
        Ok(device_id.to_owned())
    }

    fn registration_matches(&self, device_id: &str, ciphertext: &str) -> Result<bool> {
        let db = self.db();
        Ok(db.meta_get(HOSTED_DEVICE_ID)?.as_deref() == Some(device_id)
            && db.meta_get(HOSTED_DEVICE_CIPHER)?.as_deref() == Some(ciphertext))
    }

    fn restart_device_registration(&self, label: &str, recovery_attempts: u8) -> Result<String> {
        if recovery_attempts >= 8 {
            return Err(invalid("busy"));
        }
        self.library_register_device_inner(label, recovery_attempts + 1)
    }

    /// This vault's durable registration state. A complete ciphertext can be
    /// owed its first exact retry, so presence alone is not server evidence;
    /// the separate completion marker is. Partial state never represents a
    /// network send and is replaced by registration.
    pub(crate) fn library_device_registration(&self) -> Result<Option<LibraryDeviceRegistration>> {
        self.shelf_product()?;
        let (id, saved_label, cipher, registered) = {
            let db = self.db();
            let (Some(id), Some(saved_label), Some(cipher)) = (
                db.meta_get(HOSTED_DEVICE_ID)?,
                db.meta_get(HOSTED_DEVICE_LABEL)?,
                db.meta_get(HOSTED_DEVICE_CIPHER)?,
            ) else {
                return Ok(None);
            };
            (
                id,
                saved_label,
                cipher,
                db.meta_get(HOSTED_DEVICE_REGISTERED)?.as_deref() == Some("1"),
            )
        };
        Uuid::parse_str(&id).map_err(|_| invalid("unreadable"))?;
        let label = open_hosted_device_label(&self.library_key()?, &id, &cipher)?;
        if label != saved_label {
            return Err(invalid("unreadable"));
        }
        Ok(Some(LibraryDeviceRegistration {
            id,
            label,
            registered,
        }))
    }

    fn send_hosted_device_rename(
        &self,
        caller_device_id: &str,
        target_device_id: &str,
        op: &HostedDeviceRenameOp,
    ) -> Result<()> {
        let mut session = self.core.fresh_session()?;
        match self.core.remote.library_rename_device(
            &session.access_token,
            caller_device_id,
            &op.operation_id,
            target_device_id,
            &op.ciphertext,
        ) {
            Ok(()) => Ok(()),
            Err(CoreError::SignedOut) => {
                session = self.core.renew(&session)?;
                self.core.remote.library_rename_device(
                    &session.access_token,
                    caller_device_id,
                    &op.operation_id,
                    target_device_id,
                    &op.ciphertext,
                )
            }
            Err(err) => Err(err),
        }
    }

    fn finish_hosted_device_rename(
        &self,
        current_device_id: &str,
        target_device_id: &str,
        op: &HostedDeviceRenameOp,
    ) -> Result<()> {
        let meta_key = format!("{HOSTED_DEVICE_RENAME_PREFIX}{target_device_id}");
        if target_device_id != current_device_id {
            return self.db().meta_set(&meta_key, None);
        }
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        for (key, value) in [
            (HOSTED_DEVICE_LABEL, op.label.as_str()),
            (HOSTED_DEVICE_CIPHER, op.ciphertext.as_str()),
        ] {
            tx.execute(
                "INSERT INTO meta (key, value) VALUES (?1, ?2)                  ON CONFLICT (key) DO UPDATE SET value = excluded.value",
                params![key, value],
            )?;
        }
        tx.execute("DELETE FROM meta WHERE key = ?1", [meta_key])?;
        tx.commit()?;
        Ok(())
    }

    fn send_hosted_device_revoke(
        &self,
        caller_device_id: &str,
        target_device_id: &str,
        op: &HostedDeviceRevokeOp,
    ) -> Result<()> {
        let mut session = self.core.fresh_session()?;
        match self.core.remote.library_revoke_device(
            &session.access_token,
            caller_device_id,
            &op.operation_id,
            target_device_id,
        ) {
            Ok(()) => Ok(()),
            Err(CoreError::SignedOut) => {
                session = self.core.renew(&session)?;
                self.core.remote.library_revoke_device(
                    &session.access_token,
                    caller_device_id,
                    &op.operation_id,
                    target_device_id,
                )
            }
            Err(err) => Err(err),
        }
    }

    /// Revokes another active hosted device through exact retry. Revocation is
    /// deliberately access housekeeping, not key-compromise remediation:
    /// device ids are client-generated, Auth sessions are account-level and
    /// hosted devices share the library key.
    pub(crate) fn library_revoke_device(&self, device_id: &str) -> Result<()> {
        self.shelf_product()?;
        Uuid::parse_str(device_id).map_err(|_| invalid("invalid_device"))?;
        let registration = self
            .library_device_registration()?
            .filter(|registration| registration.registered)
            .ok_or_else(|| invalid("device_not_registered"))?;
        if device_id == registration.id {
            return Err(invalid("invalid_device"));
        }
        let _devices = match self.shelf_state().hosted_devices.try_lock() {
            Ok(guard) => guard,
            Err(std::sync::TryLockError::Poisoned(poisoned)) => poisoned.into_inner(),
            Err(std::sync::TryLockError::WouldBlock) => return Err(invalid("busy")),
        };
        let meta_key = format!("{HOSTED_DEVICE_REVOKE_PREFIX}{device_id}");
        let existing = {
            let db = self.db();
            db.meta_get(&meta_key)?
        };
        let op = if let Some(text) = existing {
            parse_hosted_device_revoke(&text)?
        } else {
            let op = HostedDeviceRevokeOp {
                v: 1,
                operation_id: Uuid::new_v4().hyphenated().to_string(),
            };
            let text = serde_json::to_string(&op)?;
            self.db().meta_set(&meta_key, Some(&text))?;
            op
        };

        let sent = self.send_hosted_device_revoke(&registration.id, device_id, &op);
        if let Err(err) = sent {
            // A definite permanent refusal means this operation did not land.
            // Keeping it would block later access housekeeping even though no
            // uncertain server effect remains to reconcile.
            if matches!(
                err,
                CoreError::Rejected(ref code)
                    if matches!(
                        code.as_str(),
                        "device_revoked" | "device_not_registered" | "invalid_device"
                    )
            ) {
                self.db().meta_set(&meta_key, None)?;
            }
            return Err(err);
        }
        self.db().meta_set(&meta_key, None)
    }

    /// Renames one active hosted device through ciphertext-only exact retry.
    /// If an earlier uncertain operation is durable, that operation is first
    /// replayed byte-for-byte; only after it is reconciled can a newer label
    /// become a second, explicitly ordered operation.
    pub(crate) fn library_rename_device(&self, device_id: &str, label: &str) -> Result<()> {
        self.shelf_product()?;
        Uuid::parse_str(device_id).map_err(|_| invalid("invalid_device"))?;
        let label = valid_device_label(label)?;
        let registration = self
            .library_device_registration()?
            .filter(|registration| registration.registered)
            .ok_or_else(|| invalid("device_not_registered"))?;
        let _devices = match self.shelf_state().hosted_devices.try_lock() {
            Ok(guard) => guard,
            Err(std::sync::TryLockError::Poisoned(poisoned)) => poisoned.into_inner(),
            Err(std::sync::TryLockError::WouldBlock) => return Err(invalid("busy")),
        };
        let key = self.library_key()?;
        let meta_key = format!("{HOSTED_DEVICE_RENAME_PREFIX}{device_id}");

        loop {
            let existing = {
                let db = self.db();
                db.meta_get(&meta_key)?
            };
            let pending = match existing {
                Some(text) => Some(parse_hosted_device_rename(&key, device_id, &text)?),
                None => None,
            };
            let op = if let Some(op) = pending {
                op
            } else {
                let op = HostedDeviceRenameOp {
                    v: 1,
                    operation_id: Uuid::new_v4().hyphenated().to_string(),
                    label: label.to_owned(),
                    ciphertext: seal_hosted_device_label(&key, device_id, label)?,
                };
                let text = serde_json::to_string(&op)?;
                self.db().meta_set(&meta_key, Some(&text))?;
                op
            };

            let sent = self.send_hosted_device_rename(&registration.id, device_id, &op);
            if let Err(err) = sent {
                // A definite permanent refusal means this operation did not
                // land. Keeping it would block every later correction even
                // though there is no uncertain server effect left to reconcile.
                if matches!(
                    err,
                    CoreError::Rejected(ref code)
                        if matches!(
                            code.as_str(),
                            "device_revoked" | "device_not_registered" | "invalid_device"
                        )
                ) {
                    self.db().meta_set(&meta_key, None)?;
                }
                return Err(err);
            }

            self.finish_hosted_device_rename(&registration.id, device_id, &op)?;
            if op.label == label {
                return Ok(());
            }
            // The recovered operation belonged to an earlier requested label.
            // Its effect is now certain, so continue by creating the caller's
            // newer operation in a strictly later network position.
        }
    }

    /// Reads the hosted usage gauge through the current session, renewing an
    /// expired access token once as every hosted read does.
    pub(crate) fn library_hosted_usage(&self) -> Result<LibraryHostedUsage> {
        self.shelf_product()?;
        let device_id = self.db().meta_get(HOSTED_DEVICE_ID)?;
        let mut session = self.core.fresh_session()?;
        match self
            .core
            .remote
            .library_hosted_usage(&session.access_token, device_id.as_deref())
        {
            Ok(usage) => Ok(usage),
            Err(CoreError::SignedOut) => {
                session = self.core.renew(&session)?;
                self.core
                    .remote
                    .library_hosted_usage(&session.access_token, device_id.as_deref())
            }
            Err(err) => Err(err),
        }
    }

    /// Every hosted device row, paged by immutable device id until the
    /// server's terminal empty page. The display order is applied locally.
    fn library_device_rows(&self) -> Result<Vec<crate::remote::LibraryDeviceRow>> {
        let mut rows = Vec::new();
        let mut seen = std::collections::HashSet::new();
        let mut after: Option<String> = None;
        let device_id = self.db().meta_get(HOSTED_DEVICE_ID)?;
        let mut session = self.core.fresh_session()?;
        loop {
            let page = match self.core.remote.library_devices(
                &session.access_token,
                device_id.as_deref(),
                after.as_deref(),
            ) {
                Ok(page) => page,
                Err(CoreError::SignedOut) => {
                    session = self.core.renew(&session)?;
                    self.core.remote.library_devices(
                        &session.access_token,
                        device_id.as_deref(),
                        after.as_deref(),
                    )?
                }
                Err(err) => return Err(err),
            };
            if page.is_empty() {
                break;
            }
            for row in page {
                let valid_key = Uuid::parse_str(&row.device_id).is_ok()
                    && !row.device_id.bytes().any(|byte| byte.is_ascii_uppercase());
                let valid_times = crate::supabase::rfc3339_cursor(&row.registered_at)
                    && row
                        .revoked_at
                        .as_deref()
                        .is_none_or(crate::supabase::rfc3339_cursor);
                if !valid_key || !valid_times {
                    return Err(invalid("unreadable"));
                }
                if !seen.insert(row.device_id.clone())
                    || after
                        .as_deref()
                        .is_some_and(|cursor| row.device_id.as_str() <= cursor)
                {
                    return Err(invalid("unreadable"));
                }
                after = Some(row.device_id.clone());
                rows.push(row);
            }
        }
        rows.sort_by(|a, b| {
            (a.registered_at.as_str(), a.device_id.as_str())
                .cmp(&(b.registered_at.as_str(), b.device_id.as_str()))
        });
        Ok(rows)
    }

    /// Reads hosted devices and opens each ciphertext label locally. One
    /// malformed or wrongly-keyed row fails closed rather than being shown
    /// as a trustworthy device.
    pub(crate) fn library_devices(&self) -> Result<Vec<LibraryDevice>> {
        self.shelf_product()?;
        // Inventory normally only reads, but an authenticated remote rename of
        // this device reconciles local registration state. Serialize that
        // reconciliation with rename itself so an inventory snapshot taken
        // just before a successful rename cannot later write the old label
        // back over its local completion.
        let _devices = self
            .shelf_state()
            .hosted_devices
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner);
        let rows = self.library_device_rows()?;
        let key = self.library_key()?;
        let registration = self.library_device_registration()?;
        let mut current_server = None;
        let mut devices = Vec::with_capacity(rows.len());
        for row in rows {
            Uuid::parse_str(&row.device_id).map_err(|_| invalid("unreadable"))?;
            let hex_text = row
                .label_ciphertext
                .strip_prefix("\\x")
                .or_else(|| row.label_ciphertext.strip_prefix("\\X"))
                .ok_or_else(|| invalid("unreadable"))?;
            let sealed = unhex(hex_text).ok_or_else(|| invalid("unreadable"))?;
            let ad = format!("dutiva library hosted device v1:{}", row.device_id);
            let plain =
                crate::shelf_seal::open(&key, &ad, &sealed).ok_or_else(|| invalid("unreadable"))?;
            let record: serde_json::Value =
                serde_json::from_slice(&plain).map_err(|_| invalid("unreadable"))?;
            let label = record["label"]
                .as_str()
                .filter(|_| record["v"] == 1)
                .filter(|label| !label.is_empty() && chars(label) <= MAX_DEVICE_LABEL)
                .ok_or_else(|| invalid("unreadable"))?;
            if registration
                .as_ref()
                .is_some_and(|registration| registration.id == row.device_id)
            {
                current_server =
                    Some((base64(&sealed), label.to_owned(), row.revoked_at.is_some()));
            }
            devices.push(LibraryDevice {
                id: row.device_id,
                label: label.to_owned(),
                registered_at: row.registered_at,
                revoked: row.revoked_at.is_some(),
            });
        }

        // A rename or revocation may have been made from another key-holding
        // device. Once an inventory row authenticates under this library key it
        // is the server evidence for this device's registration state. An
        // active row's ciphertext is adopted locally so a later exact
        // registration retry does not offer stale pre-rename ciphertext as a
        // conflict; a revoked row retires the registration triplet because the
        // server will never re-register that revoked id. Hosted content state
        // and durable exact operation ids deliberately stay: the library key
        // and account did not change, and receipts remain user-scoped exact
        // retry evidence for a replacement registration.
        if let (Some(registration), Some((ciphertext, label, revoked))) =
            (registration, current_server)
        {
            if revoked {
                let db = self.db();
                let tx = db.conn.unchecked_transaction()?;
                for key in [
                    HOSTED_DEVICE_ID,
                    HOSTED_DEVICE_LABEL,
                    HOSTED_DEVICE_CIPHER,
                    HOSTED_DEVICE_REGISTERED,
                ] {
                    tx.execute("DELETE FROM meta WHERE key = ?1", [key])?;
                }
                tx.commit()?;
            } else {
                let saved_ciphertext = self.db().meta_get(HOSTED_DEVICE_CIPHER)?;
                if saved_ciphertext.as_deref() != Some(ciphertext.as_str())
                    || registration.label != label
                    || !registration.registered
                {
                    let db = self.db();
                    let tx = db.conn.unchecked_transaction()?;
                    for (key, value) in [
                        (HOSTED_DEVICE_LABEL, label.as_str()),
                        (HOSTED_DEVICE_CIPHER, ciphertext.as_str()),
                        (HOSTED_DEVICE_REGISTERED, "1"),
                    ] {
                        tx.execute(
                            "INSERT INTO meta (key, value) VALUES (?1, ?2)                              ON CONFLICT (key) DO UPDATE SET value = excluded.value",
                            params![key, value],
                        )?;
                    }
                    tx.commit()?;
                }
            }
        }
        Ok(devices)
    }

    // ── recovery and device transfer ─────────────────────────────────

    pub(crate) fn shelf_empty(&self) -> Result<bool> {
        let db = self.db();
        for table in [
            "shelf_items",
            "shelf_collections",
            "shelf_members",
            "shelf_chunks",
            "shelf_own_items",
            "shelf_own_tombs",
            "shelf_hosted_collections",
            "shelf_hosted_items",
            "shelf_hosted_uploads",
            "shelf_hosted_upload_chunks",
            "shelf_hosted_rewrites",
        ] {
            let rows: i64 = db.conn.query_row(
                &format!("SELECT EXISTS(SELECT 1 FROM {table} LIMIT 1)"),
                [],
                |r| r.get(0),
            )?;
            if rows != 0 {
                return Ok(false);
            }
        }
        let cursor: i64 = db.conn.query_row(
            "SELECT cursor FROM shelf_hosted_cursor WHERE one = 1",
            [],
            |r| r.get(0),
        )?;
        if cursor != 0 {
            return Ok(false);
        }
        // Device registration ciphertext is key-bound network evidence even
        // before its completion marker: rekeying would orphan an exact retry
        // or make a sent row unreadable. Signing in and a portable pairing's
        // bare credential-bound device id do not count; neither is sealed
        // under the library key, so endpoint access can be paired before the
        // key-transfer ceremony and then register under the adopted key.
        let registration: i64 = db.conn.query_row(
            "SELECT EXISTS(SELECT 1 FROM meta WHERE key IN (?1, ?2, ?3))",
            params![
                HOSTED_DEVICE_LABEL,
                HOSTED_DEVICE_CIPHER,
                HOSTED_DEVICE_REGISTERED
            ],
            |r| r.get(0),
        )?;
        Ok(registration == 0)
    }

    fn shelf_adopt_key(&self, key: SecretKey) -> Result<()> {
        self.shelf_product()?;
        #[cfg(feature = "shelf_own")]
        let _own_sync = match self.shelf_state().own_sync.try_lock() {
            Ok(guard) => guard,
            Err(std::sync::TryLockError::Poisoned(poisoned)) => poisoned.into_inner(),
            Err(std::sync::TryLockError::WouldBlock) => return Err(invalid("busy")),
        };
        let _hosted_sync = match self.shelf_state().hosted_sync.try_lock() {
            Ok(guard) => guard,
            Err(std::sync::TryLockError::Poisoned(poisoned)) => poisoned.into_inner(),
            Err(std::sync::TryLockError::WouldBlock) => return Err(invalid("busy")),
        };
        let _key_lifecycle = lock(&self.shelf_state().key_lifecycle);
        if !lock(&self.shelf_state().imports).is_empty()
            || !lock(&self.shelf_state().streams).is_empty()
        {
            return Err(invalid("busy"));
        }
        #[cfg(feature = "shelf_own")]
        if self.shelf_backup_job()?.is_some() {
            return Err(invalid("busy"));
        }
        if !self.shelf_empty()? {
            return Err(invalid("not_empty"));
        }
        self.shelf_rekey_empty(key)
    }

    /// Moves a proven-empty vault to `key`, leaving the one-open recovery
    /// probe if the exact rekey/promotion sequence is interrupted. Callers
    /// own the lifecycle and sync serialization that proves the vault empty.
    fn shelf_rekey_empty(&self, key: SecretKey) -> Result<()> {
        // The vault is empty, so moving its SQLCipher key under the newly
        // adopted library key rewrites no item metadata. Stage the probe
        // first: if the rekey lands and the promotion cannot, the next
        // opening can still prove this key and finish the promotion.
        let staged = LibraryCore::write_probe(&self.db(), &key, KEY_CHECK_PENDING)?;
        self.db().rekey(&crate::shelf_key::store_key(&key))?;
        // Only retire the pending probe after its promotion lands. If the
        // promotion itself cannot write, that pending copy is the next
        // opening's one chance to finish the adoption.
        if self.db().meta_set(KEY_CHECK, Some(&staged)).is_ok() {
            let _ = self.db().meta_set(KEY_CHECK_PENDING, None);
        }
        *lock(&self.shelf_state().pack) = Some(Keys::derive(&key));
        *lock(&self.shelf_state().key) = Some(key);
        Ok(())
    }

    pub(crate) fn shelf_recovery_code(&self) -> Result<String> {
        self.shelf_product()?;
        let _key_lifecycle = lock(&self.shelf_state().key_lifecycle);
        Ok(crate::shelf_key::recovery_code(&self.library_key()?))
    }

    pub(crate) fn shelf_adopt_recovery_code(&self, code: &str) -> Result<()> {
        let key = crate::shelf_key::recovery_key(code).map_err(key_problem)?;
        self.shelf_adopt_key(key)
    }

    pub(crate) fn shelf_transfer_begin(&self) -> Result<String> {
        self.shelf_product()?;
        if !self.shelf_empty()? {
            return Err(invalid("not_empty"));
        }
        let invite = crate::shelf_key::transfer_invite().map_err(key_problem)?;
        let expires = web_time::Instant::now() + std::time::Duration::from_mins(10);
        *lock(&self.shelf_state().transfer) =
            Some(((invite.secret, invite.decapsulation), expires));
        Ok(invite.code)
    }

    pub(crate) fn shelf_transfer_offer(&self, invitation: &str) -> Result<String> {
        self.shelf_product()?;
        let _key_lifecycle = lock(&self.shelf_state().key_lifecycle);
        crate::shelf_key::transfer_offer(&self.library_key()?, invitation).map_err(key_problem)
    }

    pub(crate) fn shelf_transfer_accept(&self, offer: &str) -> Result<()> {
        self.shelf_product()?;
        if !self.shelf_empty()? {
            return Err(invalid("not_empty"));
        }
        let mut waiting = lock(&self.shelf_state().transfer);
        let Some((secret, expires)) = waiting.as_ref() else {
            return Err(invalid("no_transfer"));
        };
        if web_time::Instant::now() >= *expires {
            *waiting = None;
            return Err(invalid("no_transfer"));
        }
        // A mistyped or corrupt reply is not the invitation's one use: the
        // person can scan it again. Only successful adoption consumes it.
        let key =
            crate::shelf_key::transfer_accept(&secret.0, &secret.1, offer).map_err(key_problem)?;
        self.shelf_adopt_key(key)?;
        *waiting = None;
        Ok(())
    }

    // ── importing ─────────────────────────────────────────────────────

    pub(crate) fn pack_keys(&self) -> Result<Keys> {
        lock(&self.shelf_state().pack)
            .clone()
            .ok_or_else(|| invalid("not_library"))
    }

    pub(crate) fn shelf_import_begin(
        &self,
        file_name: &str,
        size: u64,
        head: &[u8],
    ) -> Result<ShelfImport> {
        self.shelf_product()?;
        let _key_lifecycle = lock(&self.shelf_state().key_lifecycle);
        let keys = self.pack_keys()?;
        if size == 0 {
            return Err(invalid("empty_file"));
        }
        if size > MAX_SIZE {
            return Err(invalid("too_large"));
        }
        let file_key = SecretKey::generate().map_err(|_| CoreError::Store("random".into()))?;
        let sniffed = sniff(&head[..head.len().min(SNIFF_LEN)]);
        let item = Uuid::new_v4();
        let wants_whole = size <= READ_MAX
            && (sniffed.kind == "document"
                || sniffed.kind == "book"
                || sniffed.kind == "image"
                || sniffed.mime == "application/zip");
        let transforms = shelf_transform::CAN_ENCODE
            && size <= READ_MAX
            && (sniffed.mime == "image/jpeg"
                || (sniffed.mime == "image/png" && self.shelf_settings()?.png_pixels));
        let slices = size.div_ceil(u64::from(CHUNK));
        let import = ShelfImport {
            id: item.to_string(),
            kind: sniffed.kind.into(),
            mime: sniffed.mime.into(),
            slices: u32::try_from(slices).map_err(|_| invalid("too_large"))?,
            slice_size: CHUNK,
        };
        lock(&self.shelf_state().imports).insert(
            import.id.clone(),
            Import {
                item,
                file_key,
                file_name: base_name(file_name),
                sniffed,
                size,
                next: 0,
                slices,
                packer: Some(Packer::new(&keys)),
                sealed: Vec::new(),
                manifest: None,
                whole: (wants_whole || transforms)
                    .then(|| Vec::with_capacity(usize::try_from(size).unwrap_or(0))),
                transforms,
                transform: Transform::None,
            },
        );
        Ok(import)
    }

    fn chunk_held(&self, id: &ChunkId) -> bool {
        self.db()
            .conn
            .query_row(
                "SELECT EXISTS (SELECT 1 FROM shelf_chunks WHERE id = ?1)",
                [&id[..]],
                |r| r.get(0),
            )
            .unwrap_or(false)
    }

    pub(crate) fn shelf_import_chunk(
        &self,
        id: &str,
        index: u32,
        plain: &[u8],
    ) -> Result<Vec<ShelfFile>> {
        let mut imports = lock(&self.shelf_state().imports);
        let im = imports.get_mut(id).ok_or_else(|| invalid("no_import"))?;
        if u64::from(index) != im.next || im.next >= im.slices {
            return Err(invalid("out_of_order"));
        }
        let want = (im.size - im.next * u64::from(CHUNK)).min(u64::from(CHUNK));
        if plain.len() as u64 != want {
            return Err(invalid("too_large"));
        }
        let packer = im.packer.as_mut().ok_or_else(|| invalid("out_of_order"))?;
        let mut out = Vec::new();
        if !im.transforms {
            packer
                .push(plain, &mut |c| self.chunk_held(c), &mut out)
                .map_err(pack_problem)?;
        }
        if let Some(whole) = im.whole.as_mut() {
            whole.extend_from_slice(plain);
        }
        im.next += 1;
        Ok(files_of(&mut im.sealed, out))
    }

    pub(crate) fn shelf_import_flush(&self, id: &str) -> Result<Vec<ShelfFile>> {
        let mut imports = lock(&self.shelf_state().imports);
        let im = imports.get_mut(id).ok_or_else(|| invalid("no_import"))?;
        if im.next != im.slices {
            return Err(invalid("incomplete"));
        }
        let mut packer = im.packer.take().ok_or_else(|| invalid("incomplete"))?;
        let mut out = Vec::new();
        let mut transformed = None;
        if im.transforms {
            let whole = im.whole.as_deref().ok_or_else(|| invalid("incomplete"))?;
            transformed = transform(im.sniffed.mime, whole);
            let stored = transformed.as_ref().map_or(whole, |t| &t.stored[..]);
            packer
                .push(stored, &mut |c| self.chunk_held(c), &mut out)
                .map_err(pack_problem)?;
        }
        let mut manifest = packer
            .finish(&mut |c| self.chunk_held(c), &mut out)
            .map_err(pack_problem)?;
        if let Some(t) = transformed {
            manifest.transform = t.transform;
            manifest.original_len = t.original_len;
            manifest.original_hash = t.original_hash;
            im.transform = t.transform;
        }
        im.manifest = Some(manifest);
        Ok(files_of(&mut im.sealed, out))
    }

    pub(crate) fn shelf_import_finish(&self, id: &str) -> Result<ShelfItem> {
        let im = {
            let mut imports = lock(&self.shelf_state().imports);
            let im = imports.get(id).ok_or_else(|| invalid("no_import"))?;
            if im.manifest.is_none() {
                return Err(invalid("incomplete"));
            }
            imports.remove(id).ok_or_else(|| invalid("no_import"))?
        };
        let manifest = im.manifest.ok_or_else(|| invalid("incomplete"))?;
        let mut sniffed = im.sniffed;
        let read = match im.whole.as_deref() {
            Some(bytes) => {
                if sniffed.mime == "application/zip"
                    && let Some(better) = refine_zip(bytes)
                {
                    sniffed = better;
                }
                read_file(sniffed, bytes)
            }
            None => Read::default(),
        };
        let wrapped = shelf_crypt::wrap_file_key(&self.library_key()?, &im.item, &im.file_key)
            .map_err(|_| CoreError::Store("random".into()))?;
        let sealed_manifest = manifest
            .seal(&im.file_key, &im.item)
            .map_err(pack_problem)?;
        let now = now_rfc3339();
        #[cfg(feature = "shelf_own")]
        let place = if self.own_default_place() {
            "own"
        } else {
            "device"
        };
        #[cfg(not(feature = "shelf_own"))]
        let place = "device";
        let title = read.title.map_or_else(
            || title_of(&im.file_name),
            |t| t.chars().take(MAX_TITLE).collect::<String>(),
        );
        let author = read
            .author
            .map(|a| a.chars().take(MAX_TITLE).collect::<String>());
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        tx.execute(
            "INSERT INTO shelf_items (id, kind, mime, playable, title, file_name, size, header, \
             wrapped_key, author, pages, thumbnail, added_at, updated_at, format, manifest, \
             transform, place) \
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, x'', ?8, ?9, ?10, ?11, ?12, ?12, 2, ?13, ?14, ?15)",
            params![
                id,
                sniffed.kind,
                sniffed.mime,
                i64::from(sniffed.playable),
                title,
                im.file_name,
                i64::try_from(im.size).unwrap_or(i64::MAX),
                wrapped.to_vec(),
                author,
                read.pages.map(i64::from),
                read.thumbnail,
                now,
                sealed_manifest,
                i64::from(im.transform.code()),
                place,
            ],
        )?;
        for (chunk, len) in &im.sealed {
            tx.execute(
                "INSERT OR IGNORE INTO shelf_chunks (id, sealed_len) VALUES (?1, ?2)",
                params![&chunk[..], i64::from(*len)],
            )?;
        }
        tx.execute(
            "INSERT INTO shelf_text (item_id, title, meta, body) VALUES (?1, ?2, ?3, ?4)",
            params![id, title, author.clone().unwrap_or_default(), read.words],
        )?;
        tx.commit()?;
        drop(db);
        self.shelf_item(id)?.ok_or_else(|| invalid("not_found"))
    }

    pub(crate) fn shelf_import_cancel(&self, id: &str) {
        lock(&self.shelf_state().imports).remove(id);
    }

    // ── reading ───────────────────────────────────────────────────────

    fn shelf_row(&self, id: &str) -> Result<Row> {
        self.shelf_product()?;
        let row = self
            .db()
            .conn
            .query_row(
                "SELECT format, header, wrapped_key, manifest FROM shelf_items WHERE id = ?1",
                [id],
                |r| {
                    Ok((
                        u8::try_from(r.get::<_, i64>(0)?).unwrap_or(1),
                        r.get(1)?,
                        r.get(2)?,
                        r.get(3)?,
                    ))
                },
            )
            .optional()?;
        row.ok_or_else(|| invalid("not_found"))
    }

    pub(crate) fn file_key(&self, id: &str, wrapped: &[u8]) -> Result<SecretKey> {
        shelf_crypt::unwrap_file_key(&self.library_key()?, &parse_id(id)?, wrapped)
            .map_err(|_| invalid("unreadable"))
    }

    pub(crate) fn manifest(&self, id: &str) -> Result<std::sync::Arc<Manifest>> {
        if let Some(m) = lock(&self.shelf_state().manifests).get(id) {
            return Ok(m.clone());
        }
        let (_, _, wrapped, sealed) = self.shelf_row(id)?;
        let sealed = sealed.ok_or_else(|| invalid("unreadable"))?;
        let m = Manifest::open(&sealed, &self.file_key(id, &wrapped)?, &parse_id(id)?)
            .map_err(|_| invalid("unreadable"))?;
        let m = std::sync::Arc::new(m);
        lock(&self.shelf_state().manifests).insert(id.to_owned(), m.clone());
        Ok(m)
    }

    pub(crate) fn shelf_pieces(&self, id: &str) -> Result<Vec<ShelfPiece>> {
        let (format, header, wrapped, _) = self.shelf_row(id)?;
        if format == 1 {
            let header = Header::from_bytes(&header).map_err(|_| invalid("unreadable"))?;
            return (0..header.chunk_count())
                .map(|i| {
                    let len = header.chunk_len(i).ok_or_else(|| invalid("unreadable"))?;
                    Ok(ShelfPiece {
                        file: item_file(id),
                        offset: i * (u64::from(CHUNK) + TAG as u64),
                        length: u32::try_from(len + TAG).unwrap_or(u32::MAX),
                        plain: u32::try_from(len).unwrap_or(u32::MAX),
                    })
                })
                .collect();
        }
        let _ = wrapped;
        let m = self.manifest(id)?;
        let held: HashSet<Vec<u8>> = {
            let db = self.db();
            let mut stmt = db.conn.prepare("SELECT id FROM shelf_chunks")?;
            stmt.query_map([], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        m.chunks
            .iter()
            .map(|(chunk, len)| {
                if !held.contains(&chunk[..]) {
                    return Err(invalid("unreadable"));
                }
                // The whole file: recompaction may have changed its size.
                Ok(ShelfPiece {
                    file: chunk_file(chunk),
                    offset: 0,
                    length: 0,
                    plain: *len,
                })
            })
            .collect()
    }

    pub(crate) fn shelf_open_piece(&self, id: &str, index: u32, sealed: &[u8]) -> Result<Vec<u8>> {
        let (format, header, wrapped, _) = self.shelf_row(id)?;
        if format == 1 {
            let header = Header::from_bytes(&header).map_err(|_| invalid("unreadable"))?;
            let file_key = self.file_key(id, &wrapped)?;
            return shelf_crypt::open_chunk(
                &file_key,
                &header,
                &parse_id(id)?,
                u64::from(index),
                sealed,
            )
            .map_err(|_| invalid("unreadable"));
        }
        let m = self.manifest(id)?;
        let (chunk, _) = m
            .chunks
            .get(index as usize)
            .ok_or_else(|| invalid("not_found"))?;
        shelf_pack::open_chunk(&self.pack_keys()?, chunk, sealed).map_err(|_| invalid("unreadable"))
    }

    pub(crate) fn shelf_original(&self, id: &str, stored: &[u8]) -> Result<Vec<u8>> {
        let (format, _, _, _) = self.shelf_row(id)?;
        if format == 1 {
            return Ok(stored.to_vec());
        }
        let m = self.manifest(id)?;
        shelf_transform::original(&m, stored).ok_or_else(|| invalid("unreadable"))
    }

    pub(crate) fn shelf_settings(&self) -> Result<ShelfSettings> {
        self.shelf_product()?;
        let png_pixels = self.db().meta_get(PNG_PIXELS)?.as_deref() == Some("1");
        let large_uploads_on_metered =
            self.db().meta_get(LARGE_UPLOADS_ON_METERED)?.as_deref() == Some("1");
        Ok(ShelfSettings {
            can_transform: shelf_transform::CAN_ENCODE,
            png_pixels,
            large_uploads_on_metered,
        })
    }

    pub(crate) fn shelf_set_png_pixels(&self, agreed: bool) -> Result<ShelfSettings> {
        self.shelf_product()?;
        self.db().meta_set(PNG_PIXELS, agreed.then_some("1"))?;
        self.shelf_settings()
    }

    pub(crate) fn shelf_set_large_uploads_on_metered(
        &self,
        allowed: bool,
    ) -> Result<ShelfSettings> {
        self.shelf_product()?;
        self.db()
            .meta_set(LARGE_UPLOADS_ON_METERED, allowed.then_some("1"))?;
        self.shelf_settings()
    }

    pub(crate) fn shelf_book_chapters(&self, bytes: &[u8]) -> Result<Vec<ShelfChapter>> {
        self.shelf_product()?;
        epub(bytes)
            .map(|b| b.chapters)
            .filter(|c| !c.is_empty())
            .ok_or_else(|| invalid("unreadable"))
    }

    // ── items ─────────────────────────────────────────────────────────

    pub(crate) fn shelf_item(&self, id: &str) -> Result<Option<ShelfItem>> {
        self.shelf_product()?;
        let db = self.db();
        let item = db
            .conn
            .query_row(
                &format!("SELECT {COLUMNS} FROM shelf_items WHERE id = ?1"),
                [id],
                item_of,
            )
            .optional()?;
        let Some(mut item) = item else {
            return Ok(None);
        };
        let mut stmt = db
            .conn
            .prepare("SELECT collection_id FROM shelf_members WHERE item_id = ?1 ORDER BY 1")?;
        item.collections = stmt
            .query_map([id], |r| r.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        Ok(Some(item))
    }

    pub(crate) fn shelf_items(&self, filter: &ShelfFilter) -> Result<Vec<ShelfItem>> {
        self.shelf_product()?;
        if let Some(kind) = &filter.kind
            && !KINDS.contains(&kind.as_str())
        {
            return Err(invalid("bad_kind"));
        }
        let order = match filter.sort.as_deref() {
            None | Some("added") => "added_at DESC, title",
            Some("title") => "title COLLATE NOCASE, added_at DESC",
            Some("opened") => "left_at IS NULL, left_at DESC, added_at DESC",
            Some(_) => return Err(invalid("bad_sort")),
        };
        let ids: Vec<String> = {
            let db = self.db();
            let mut stmt = db.conn.prepare(&format!(
                "SELECT id FROM shelf_items WHERE deleted_at IS NULL \
                 AND (?1 IS NULL OR kind = ?1) \
                 AND (?2 IS NULL OR id IN (SELECT item_id FROM shelf_members WHERE collection_id = ?2)) \
                 ORDER BY {order}"
            ))?;
            stmt.query_map(params![filter.kind, filter.collection], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        ids.iter()
            .filter_map(|id| self.shelf_item(id).transpose())
            .collect()
    }

    pub(crate) fn shelf_thumbnail(&self, id: &str) -> Result<Option<Vec<u8>>> {
        self.shelf_product()?;
        Ok(self
            .db()
            .conn
            .query_row(
                "SELECT thumbnail FROM shelf_items WHERE id = ?1",
                [id],
                |r| r.get(0),
            )
            .optional()?
            .flatten())
    }

    pub(crate) fn shelf_update(&self, id: &str, edit: ShelfEdit) -> Result<ShelfItem> {
        self.shelf_product()?;
        let title = edit.title.split_whitespace().collect::<Vec<_>>().join(" ");
        if title.is_empty() {
            return Err(invalid("blank_title"));
        }
        let author = edit
            .author
            .map(|a| a.split_whitespace().collect::<Vec<_>>().join(" "))
            .filter(|a| !a.is_empty());
        let notes = edit.notes.trim().to_owned();
        if chars(&title) > MAX_TITLE
            || author.as_deref().is_some_and(|a| chars(a) > MAX_TITLE)
            || chars(&notes) > MAX_NOTES
        {
            return Err(invalid("too_long"));
        }
        let tags = clean_tags(edit.tags)?;
        let tags_json = serde_json::to_string(&tags).unwrap_or_else(|_| "[]".into());
        let meta = [
            tags.join(" "),
            notes.clone(),
            author.clone().unwrap_or_default(),
        ]
        .join("\n");
        let at = next_at(&self.db().conn, "shelf_items", id);
        {
            let db = self.db();
            let tx = db.conn.unchecked_transaction()?;
            let n = tx.execute(
                "UPDATE shelf_items SET title = ?2, tags = ?3, notes = ?4, author = ?5, \
                 updated_at = ?6 WHERE id = ?1",
                params![id, title, tags_json, notes, author, at],
            )?;
            if n == 0 {
                return Err(invalid("not_found"));
            }
            tx.execute(
                "UPDATE shelf_text SET title = ?2, meta = ?3 WHERE item_id = ?1",
                params![id, title, meta],
            )?;
            hosted_item_dirty(&tx, id, &at, 0, false)?;
            tx.commit()?;
        }
        self.shelf_item(id)?.ok_or_else(|| invalid("not_found"))
    }

    pub(crate) fn shelf_set_left_off(&self, id: &str, locator: &str, fraction: f64) -> Result<()> {
        self.shelf_product()?;
        if chars(locator) > MAX_LOCATOR {
            return Err(invalid("too_long"));
        }
        let fraction = if fraction.is_finite() {
            fraction.clamp(0.0, 1.0)
        } else {
            0.0
        };
        let at = next_at(&self.db().conn, "shelf_items", id);
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        let n = tx.execute(
            "UPDATE shelf_items SET locator = ?2, fraction = ?3, left_at = ?4, \
             updated_at = ?4 WHERE id = ?1",
            params![id, locator, fraction, at],
        )?;
        if n == 0 {
            return Err(invalid("not_found"));
        }
        hosted_item_dirty(&tx, id, &at, 0, false)?;
        tx.commit()?;
        Ok(())
    }

    #[cfg(feature = "shelf")]
    pub(crate) fn shelf_set_place(&self, id: &str, place: &str) -> Result<ShelfItem> {
        self.shelf_product()?;
        match place {
            "device" | "own" | "synced" => {}
            _ => return Err(invalid("bad_place")),
        }
        if place == "own" {
            #[cfg(feature = "shelf_own")]
            self.shelf_own()?
                .ok_or_else(|| CoreError::Rejected("not_set".into()))?;
            #[cfg(not(feature = "shelf_own"))]
            return Err(invalid("not_supported"));
        }
        if matches!(place, "own" | "synced") {
            // Only `shelf@2` items: a `shelf@1` item's one sealed file
            // has no remote chunk upload path.
            let format: Option<i64> = self
                .db()
                .conn
                .query_row("SELECT format FROM shelf_items WHERE id = ?1", [id], |r| {
                    r.get(0)
                })
                .optional()?;
            if format.is_some_and(|f| f != 2) {
                return Err(invalid("not_supported"));
            }
        }
        #[cfg(feature = "shelf_own")]
        let mirror = place == "device" && self.shelf_own()?.is_some();
        #[cfg(feature = "shelf_own")]
        let own_chunks = (place == "device").then(|| self.own_chunks_json(id));
        let at = next_at(&self.db().conn, "shelf_items", id);
        {
            let db = self.db();
            let tx = db.conn.unchecked_transaction()?;
            let old_place: Option<String> = tx
                .query_row("SELECT place FROM shelf_items WHERE id = ?1", [id], |r| {
                    r.get(0)
                })
                .optional()?;
            let n = tx.execute(
                "UPDATE shelf_items SET place = ?2, updated_at = ?3 WHERE id = ?1",
                params![id, place, at],
            )?;
            if n == 0 {
                return Err(invalid("not_found"));
            }
            if place == "synced" {
                hosted_item_dirty(&tx, id, &at, 0, false)?;
            } else if old_place.as_deref() == Some("synced") {
                hosted_item_dirty(&tx, id, &at, 1, true)?;
            }
            #[cfg(feature = "shelf_own")]
            if mirror {
                // Moving back and telling the server to forget are one write.
                crate::shelf_own::queue_forget(&tx, id, own_chunks.as_deref().unwrap_or("[]"))?;
            }
            tx.commit()?;
        }
        self.shelf_item(id)?.ok_or_else(|| invalid("not_found"))
    }

    // ── deleting ──────────────────────────────────────────────────────

    pub(crate) fn shelf_delete(&self, id: &str) -> Result<()> {
        self.shelf_product()?;
        let at = next_at(&self.db().conn, "shelf_items", id);
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        let n = tx.execute(
            "UPDATE shelf_items SET deleted_at = ?2, updated_at = ?2 \
             WHERE id = ?1 AND deleted_at IS NULL",
            params![id, at],
        )?;
        if n == 0 {
            return Err(invalid("not_found"));
        }
        hosted_item_dirty(&tx, id, &at, 0, false)?;
        tx.commit()?;
        Ok(())
    }

    pub(crate) fn shelf_restore(&self, id: &str) -> Result<()> {
        self.shelf_product()?;
        self.deleted_only(id)?;
        let at = next_at(&self.db().conn, "shelf_items", id);
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        tx.execute(
            "UPDATE shelf_items SET deleted_at = NULL, updated_at = ?2 WHERE id = ?1",
            params![id, at],
        )?;
        hosted_item_dirty(&tx, id, &at, 0, false)?;
        tx.commit()?;
        Ok(())
    }

    fn deleted_only(&self, id: &str) -> Result<()> {
        let deleted: Option<Option<String>> = self
            .db()
            .conn
            .query_row(
                "SELECT deleted_at FROM shelf_items WHERE id = ?1",
                [id],
                |r| r.get(0),
            )
            .optional()?;
        match deleted {
            None => Err(invalid("not_found")),
            Some(None) => Err(invalid("not_deleted")),
            Some(Some(_)) => Ok(()),
        }
    }

    pub(crate) fn shelf_deleted(&self) -> Result<Vec<ShelfItem>> {
        self.shelf_product()?;
        let ids: Vec<String> = {
            let db = self.db();
            let mut stmt = db.conn.prepare(
                "SELECT id FROM shelf_items WHERE deleted_at IS NOT NULL ORDER BY deleted_at DESC",
            )?;
            stmt.query_map([], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        ids.iter()
            .filter_map(|id| self.shelf_item(id).transpose())
            .collect()
    }

    pub(crate) fn shelf_delete_forever(&self, id: &str) -> Result<Vec<String>> {
        self.shelf_product()?;
        #[cfg(feature = "shelf_own")]
        let _backup_sequence = lock(&self.shelf_state().backup);
        #[cfg(feature = "shelf_own")]
        if self.shelf_backup_job()?.is_some() {
            return Err(invalid("busy"));
        }
        self.deleted_only(id)?;
        self.remove_items(&[id.to_owned()])
    }

    pub(crate) fn shelf_sweep(&self) -> Result<Vec<String>> {
        self.shelf_product()?;
        #[cfg(feature = "shelf_own")]
        let _backup_sequence = lock(&self.shelf_state().backup);
        #[cfg(feature = "shelf_own")]
        if self.shelf_backup_job()?.is_some() {
            return Err(invalid("busy"));
        }
        let now = OffsetDateTime::now_utc();
        let gone: Vec<String> = {
            let db = self.db();
            let mut stmt = db
                .conn
                .prepare("SELECT id, deleted_at FROM shelf_items WHERE deleted_at IS NOT NULL")?;
            stmt.query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, String>(1)?)))?
                .filter_map(std::result::Result::ok)
                .filter(|(_, at)| {
                    OffsetDateTime::parse(at, &Rfc3339)
                        .is_ok_and(|at| now - at >= time::Duration::days(KEEP_DELETED_DAYS))
                })
                .map(|(id, _)| id)
                .collect()
        };
        self.remove_items(&gone)
    }

    pub(crate) fn shelf_files(&self) -> Result<Vec<String>> {
        self.shelf_product()?;
        let db = self.db();
        let mut files: Vec<String> = {
            let mut stmt = db
                .conn
                .prepare("SELECT id FROM shelf_items WHERE format = 1")?;
            stmt.query_map([], |r| r.get::<_, String>(0))?
                .map(|id| id.map(|id| item_file(&id)))
                .collect::<rusqlite::Result<_>>()?
        };
        let mut stmt = db.conn.prepare("SELECT id FROM shelf_chunks")?;
        for id in stmt.query_map([], |r| r.get::<_, Vec<u8>>(0))? {
            let id = id?;
            if let Ok(id) = <ChunkId>::try_from(id.as_slice()) {
                files.push(chunk_file(&id));
            }
        }
        drop(stmt);
        drop(db);
        // An import under way owns the chunks it has handed out although no
        // row references them yet; orphan cleanup runs while syncs and
        // imports overlap, so those files are known too.
        for im in lock(&self.shelf_state().imports).values() {
            files.extend(im.sealed.iter().map(|c| chunk_file(&c.0)));
            if let Some(p) = &im.packer {
                files.extend(p.listed().iter().map(|c| chunk_file(&c.0)));
            }
            if let Some(m) = &im.manifest {
                files.extend(m.chunks.iter().map(|c| chunk_file(&c.0)));
            }
        }
        files.sort();
        files.dedup();
        Ok(files)
    }

    fn remove_items(&self, ids: &[String]) -> Result<Vec<String>> {
        let mut files = Vec::new();
        // Capture what each forgotten item's manifest names before its row
        // leaves. An `own` sweep may remove only chunks a tomb names; an
        // upload whose record has not reached this device must never look
        // like garbage to it.
        #[cfg(feature = "shelf_own")]
        let own_chunks: HashMap<String, String> = ids
            .iter()
            .filter_map(|id| {
                self.manifest(id).ok().map(|m| {
                    let chunks: Vec<String> =
                        m.chunks.iter().map(|(chunk, _)| hex(chunk)).collect();
                    (id.clone(), serde_json::json!(chunks).to_string())
                })
            })
            .collect();
        {
            let db = self.db();
            let tx = db.conn.unchecked_transaction()?;
            for id in ids {
                let format: Option<i64> = tx
                    .query_row("SELECT format FROM shelf_items WHERE id = ?1", [id], |r| {
                        r.get(0)
                    })
                    .optional()?;
                if format == Some(1) {
                    files.push(item_file(id));
                }
                // An `own` item leaving is a forget the server hears next.
                // Its stamp is causal: strictly after the visible record it
                // replaces, even when another device's clock was ahead.
                #[cfg(feature = "shelf_own")]
                tx.execute(
                    "INSERT OR REPLACE INTO shelf_own_tombs (id, at, chunks) \
                     SELECT ?1, ?2, ?3 WHERE EXISTS \
                     (SELECT 1 FROM shelf_items WHERE id = ?1 AND place = 'own')",
                    params![
                        id,
                        crate::shelf_own::forget_at(&tx, id),
                        own_chunks.get(id).map_or("[]", String::as_str),
                    ],
                )?;
                hosted_item_dirty(&tx, id, &next_at(&tx, "shelf_items", id), 2, false)?;
                tx.execute("DELETE FROM shelf_text WHERE item_id = ?1", [id])?;
                tx.execute("DELETE FROM shelf_items WHERE id = ?1", [id])?;
            }
            tx.commit()?;
        }
        {
            let mut manifests = lock(&self.shelf_state().manifests);
            for id in ids {
                manifests.remove(id);
            }
        }
        files.extend(self.unlisted_chunks()?);
        Ok(files)
    }

    pub(crate) fn unlisted_chunks(&self) -> Result<Vec<String>> {
        let ids: Vec<String> = {
            let db = self.db();
            let mut stmt = db
                .conn
                .prepare("SELECT id FROM shelf_items WHERE format = 2")?;
            stmt.query_map([], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        let mut listed: HashSet<ChunkId> = HashSet::new();
        for id in ids {
            listed.extend(self.manifest(&id)?.chunks.iter().map(|c| c.0));
        }
        for im in lock(&self.shelf_state().imports).values() {
            listed.extend(im.sealed.iter().map(|c| c.0));
            if let Some(p) = &im.packer {
                listed.extend(p.listed().iter().map(|c| c.0));
            }
            if let Some(m) = &im.manifest {
                listed.extend(m.chunks.iter().map(|c| c.0));
            }
        }
        let db = self.db();
        let held: Vec<Vec<u8>> = {
            let mut stmt = db.conn.prepare("SELECT id FROM shelf_chunks")?;
            stmt.query_map([], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        let tx = db.conn.unchecked_transaction()?;
        let mut gone = Vec::new();
        for id in held {
            let Ok(chunk) = <ChunkId>::try_from(id.as_slice()) else {
                continue;
            };
            if !listed.contains(&chunk) {
                tx.execute("DELETE FROM shelf_chunks WHERE id = ?1", [&id])?;
                // `remote` says the mirror has a copy, not that this device
                // lacks one: uploads are made from the local file and the
                // copy usually stays here. Deleting a missing file is safe,
                // so every dropped row is named for the app.
                gone.push(chunk_file(&chunk));
            }
        }
        tx.commit()?;
        Ok(gone)
    }

    // ── search ────────────────────────────────────────────────────────

    pub(crate) fn shelf_search(&self, query: &str) -> Result<Vec<ShelfHit>> {
        self.shelf_product()?;
        let terms: Vec<String> = query
            .split_whitespace()
            .map(|w| {
                w.chars()
                    .filter(|c| c.is_alphanumeric())
                    .collect::<String>()
            })
            .filter(|w| !w.is_empty())
            .take(12)
            .map(|w| format!("\"{w}\"*"))
            .collect();
        if terms.is_empty() {
            return Ok(Vec::new());
        }
        let found: Vec<(String, String)> = {
            let db = self.db();
            let mut stmt = db.conn.prepare(
                "SELECT t.item_id, snippet(shelf_text, -1, '', '', '…', 16) \
                 FROM shelf_text t JOIN shelf_items i ON i.id = t.item_id \
                 WHERE shelf_text MATCH ?1 AND i.deleted_at IS NULL \
                 ORDER BY bm25(shelf_text, 10.0, 4.0, 1.0) LIMIT 100",
            )?;
            stmt.query_map([terms.join(" ")], |r| Ok((r.get(0)?, r.get(1)?)))?
                .collect::<rusqlite::Result<_>>()?
        };
        let mut hits = Vec::new();
        for (id, snippet) in found {
            if let Some(item) = self.shelf_item(&id)? {
                hits.push(ShelfHit {
                    item,
                    snippet: snippet.split_whitespace().collect::<Vec<_>>().join(" "),
                });
            }
        }
        Ok(hits)
    }

    // ── collections ───────────────────────────────────────────────────

    pub(crate) fn shelf_collections(&self) -> Result<Vec<ShelfCollection>> {
        self.shelf_product()?;
        let db = self.db();
        let mut stmt = db.conn.prepare(
            "SELECT c.id, c.name, \
             (SELECT count(*) FROM shelf_members m JOIN shelf_items i ON i.id = m.item_id \
              WHERE m.collection_id = c.id AND i.deleted_at IS NULL) \
             FROM shelf_collections c ORDER BY c.name COLLATE NOCASE",
        )?;
        let out = stmt
            .query_map([], |r| {
                Ok(ShelfCollection {
                    id: r.get(0)?,
                    name: r.get(1)?,
                    items: u32::try_from(r.get::<_, i64>(2)?).unwrap_or(0),
                })
            })?
            .collect::<rusqlite::Result<_>>()?;
        Ok(out)
    }

    pub(crate) fn shelf_save_collection(
        &self,
        id: Option<&str>,
        name: &str,
    ) -> Result<ShelfCollection> {
        self.shelf_product()?;
        let name = name.split_whitespace().collect::<Vec<_>>().join(" ");
        if name.is_empty() {
            return Err(invalid("blank_name"));
        }
        if chars(&name) > MAX_COLLECTION {
            return Err(invalid("too_long"));
        }
        let taken: bool = self.db().conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM shelf_collections \
             WHERE lower(name) = lower(?1) AND id IS NOT ?2)",
            params![name, id],
            |r| r.get(0),
        )?;
        if taken {
            return Err(invalid("name_taken"));
        }
        let id = {
            let db = self.db();
            let tx = db.conn.unchecked_transaction()?;
            let id = if let Some(id) = id {
                let at = next_at(&tx, "shelf_collections", id);
                let created: String = tx
                    .query_row(
                        "SELECT created_at FROM shelf_collections WHERE id = ?1",
                        [id],
                        |r| r.get(0),
                    )
                    .map_err(|_| invalid("not_found"))?;
                tx.execute(
                    "UPDATE shelf_collections SET name = ?2, updated_at = ?3 WHERE id = ?1",
                    params![id, name, at],
                )?;
                hosted_collection_dirty(&tx, id, &name, &created, &at, false)?;
                id.to_owned()
            } else {
                let id = Uuid::new_v4().to_string();
                let now = now_rfc3339();
                tx.execute(
                    "INSERT INTO shelf_collections (id, name, created_at, updated_at) \
                     VALUES (?1, ?2, ?3, ?3)",
                    params![id, name, now],
                )?;
                hosted_collection_dirty(&tx, &id, &name, &now, &now, false)?;
                id
            };
            tx.commit()?;
            id
        };
        self.shelf_collections()?
            .into_iter()
            .find(|c| c.id == id)
            .ok_or_else(|| invalid("not_found"))
    }

    pub(crate) fn shelf_delete_collection(&self, id: &str) -> Result<()> {
        self.shelf_product()?;
        #[cfg(feature = "shelf_own")]
        let mirror = self.shelf_own()?.is_some();
        let db = self.db();
        let tx = db.conn.unchecked_transaction()?;
        let existing: Option<(String, String)> = tx
            .query_row(
                "SELECT name, created_at FROM shelf_collections WHERE id = ?1",
                [id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .ok();
        let Some((name, created)) = existing else {
            return Err(invalid("not_found"));
        };
        let tomb_at = forget_stamp(&tx, id);
        #[cfg(feature = "shelf_own")]
        if mirror {
            crate::shelf_own::queue_forget(&tx, &format!("coll:{id}"), "[]")?;
        }
        hosted_collection_dirty(&tx, id, &name, &created, &tomb_at, true)?;
        // Membership is part of each item record. Losing the collection row
        // changes those records too; without the same atomic dirtying, a
        // hosted item admitted after the collection delete could forever
        // name a collection its replicas can no longer apply.
        let item_ids: Vec<String> = {
            let mut stmt =
                tx.prepare("SELECT item_id FROM shelf_members WHERE collection_id = ?1")?;
            stmt.query_map([id], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        for item in &item_ids {
            let item_at = next_at(&tx, "shelf_items", item);
            tx.execute(
                "UPDATE shelf_items SET updated_at = ?2 WHERE id = ?1",
                params![item, item_at],
            )?;
            hosted_item_dirty(&tx, item, &item_at, 0, false)?;
        }
        tx.execute("DELETE FROM shelf_collections WHERE id = ?1", [id])?;
        tx.commit()?;
        Ok(())
    }

    pub(crate) fn shelf_set_in_collection(
        &self,
        item: &str,
        collection: &str,
        member: bool,
    ) -> Result<()> {
        self.shelf_product()?;
        let db = self.db();
        let both: bool = db.conn.query_row(
            "SELECT EXISTS (SELECT 1 FROM shelf_items WHERE id = ?1) \
             AND EXISTS (SELECT 1 FROM shelf_collections WHERE id = ?2)",
            params![item, collection],
            |r| r.get(0),
        )?;
        if !both {
            return Err(invalid("not_found"));
        }
        let at = next_at(&db.conn, "shelf_items", item);
        let tx = db.conn.unchecked_transaction()?;
        if member {
            tx.execute(
                "INSERT OR IGNORE INTO shelf_members (collection_id, item_id) VALUES (?1, ?2)",
                params![collection, item],
            )?;
        } else {
            tx.execute(
                "DELETE FROM shelf_members WHERE collection_id = ?1 AND item_id = ?2",
                params![collection, item],
            )?;
        }
        // The item's collections are part of its record: it is news.
        tx.execute(
            "UPDATE shelf_items SET updated_at = ?2 WHERE id = ?1",
            params![item, at],
        )?;
        hosted_item_dirty(&tx, item, &at, 0, false)?;
        tx.commit()?;
        Ok(())
    }

    // ── streaming ─────────────────────────────────────────────────────

    pub(crate) fn shelf_mp4_box(&self, head: &[u8]) -> Result<Option<ShelfBox>> {
        self.shelf_product()?;
        Ok(crate::shelf_media::box_at(head))
    }

    pub(crate) fn shelf_stream_open(&self, id: &str, moov: &[u8]) -> Result<ShelfStream> {
        let item = self.shelf_item(id)?.ok_or_else(|| invalid("not_found"))?;
        if item.mime != "video/mp4" && item.mime != "audio/mp4" {
            return Err(invalid("not_streamable"));
        }
        // The app already reads no larger index; enforce the same ceiling
        // here because an open stream keeps it in memory.
        if moov.len() > 64 << 20 {
            return Err(invalid("not_streamable"));
        }
        let plan = crate::shelf_media::plan(moov).ok_or_else(|| invalid("not_streamable"))?;
        if plan.end_offset() > item.size {
            return Err(invalid("not_streamable"));
        }
        let stream = ShelfStream {
            mime: plan.mime.clone(),
            init: plan.init.clone(),
            duration_ms: plan.duration_ms,
            starts_ms: plan.segments.iter().map(|s| s.0).collect(),
        };
        let mut streams = lock(&self.shelf_state().streams);
        // One film plays at a time. A stream keeps its index in memory, so
        // keeping several would multiply a large index for no player that
        // can use it.
        streams.clear();
        streams.insert(id.to_owned(), plan);
        Ok(stream)
    }

    pub(crate) fn shelf_stream_fragment(&self, id: &str, index: u32) -> Result<ShelfFragment> {
        let streams = lock(&self.shelf_state().streams);
        let plan = streams.get(id).ok_or_else(|| invalid("no_stream"))?;
        let f = plan
            .fragment(index as usize)
            .ok_or_else(|| invalid("not_found"))?;
        Ok(ShelfFragment {
            head: f.head,
            ranges: f
                .ranges
                .into_iter()
                .map(|(offset, length)| ShelfSpan { offset, length })
                .collect(),
        })
    }

    pub(crate) fn shelf_stream_close(&self, id: &str) {
        lock(&self.shelf_state().streams).remove(id);
    }

    // ── recompaction ──────────────────────────────────────────────────

    pub(crate) fn shelf_recompact_due(
        &self,
        charging: bool,
        unmetered: bool,
        idle_secs: u32,
    ) -> Result<Vec<String>> {
        self.shelf_product()?;
        if !(charging && unmetered && idle_secs >= RECOMPACT_IDLE_SECS) {
            return Ok(Vec::new());
        }
        #[cfg(feature = "shelf_own")]
        if self.shelf_backup_job()?.is_some() {
            return Ok(Vec::new());
        }
        let ids: Vec<Vec<u8>> = {
            let db = self.db();
            let mut stmt = db
                .conn
                .prepare("SELECT id FROM shelf_chunks WHERE packed = 0 ORDER BY id LIMIT ?1")?;
            stmt.query_map([RECOMPACT_BATCH], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        // A hosted chunk may rewrite only after at least one clean admitted
        // item gives the server a live reference to it. Before that point a
        // rewrite could deadlock the first upload: the server would have no
        // reference to rewrite, while the rewrite row would block the object
        // manifest that creates that reference. A row already handed out stays
        // due so crash recovery can finish its exact operation.
        let mut blocked = HashSet::new();
        for id in ids.iter().filter_map(|id| ChunkId::try_from(&id[..]).ok()) {
            if self.synced_chunk_protected(&id)?
                && self.hosted_rewrite(&id)?.is_none()
                && !self.synced_chunk_rewrite_ready(&id)?
            {
                blocked.insert(id);
            }
        }
        Ok(ids
            .iter()
            .filter_map(|id| ChunkId::try_from(&id[..]).ok())
            .filter(|id| !blocked.contains(id))
            .map(|id| chunk_file(&id))
            .collect())
    }

    pub(crate) fn hosted_rewrite(&self, id: &ChunkId) -> Result<Option<HostedRewrite>> {
        let row: Option<(String, i64, Vec<u8>)> = self
            .db()
            .conn
            .query_row(
                "SELECT operation_id, sealed_len, ciphertext \
                 FROM shelf_hosted_rewrites WHERE chunk_id = ?1",
                params![&id[..]],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .optional()?;
        let Some((operation_id, sealed_len, ciphertext)) = row else {
            return Ok(None);
        };
        let sealed_len =
            u32::try_from(sealed_len).map_err(|_| CoreError::Store("bad_rewrite".into()))?;
        if Uuid::parse_str(&operation_id).is_err()
            || ciphertext.len() != usize::try_from(sealed_len).unwrap_or(0)
        {
            return Err(CoreError::Store("bad_rewrite".into()));
        }
        Ok(Some(HostedRewrite {
            operation_id,
            sealed_len,
            ciphertext,
        }))
    }

    fn synced_items_with_chunk(&self, id: &ChunkId) -> Result<Vec<String>> {
        let items: Vec<String> = {
            let db = self.db();
            let mut stmt = db
                .conn
                .prepare("SELECT id FROM shelf_items WHERE place = 'synced' AND format = 2")?;
            stmt.query_map([], |r| r.get(0))?
                .collect::<rusqlite::Result<_>>()?
        };
        let mut out = Vec::new();
        for item in items {
            if self
                .manifest(&item)
                .is_ok_and(|manifest| manifest.chunks.iter().any(|(chunk, _)| chunk == id))
            {
                out.push(item);
            }
        }
        Ok(out)
    }

    fn synced_chunk_protected(&self, id: &ChunkId) -> Result<bool> {
        Ok(!self.synced_items_with_chunk(id)?.is_empty())
    }

    fn synced_chunk_rewrite_ready(&self, id: &ChunkId) -> Result<bool> {
        for item in self.synced_items_with_chunk(id)? {
            let upload_committed: Option<i64> = self
                .db()
                .conn
                .query_row(
                    "SELECT committed FROM shelf_hosted_uploads WHERE item_id = ?1",
                    [&item],
                    |r| r.get(0),
                )
                .optional()?;
            if upload_committed == Some(0) {
                continue;
            }
            let state: Option<(i64, i64, Option<i64>)> = self
                .db()
                .conn
                .query_row(
                    "SELECT dirty, deleted, server_revision \
                     FROM shelf_hosted_items WHERE id = ?1",
                    [&item],
                    |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
                )
                .optional()?;
            if let Some((0, 0, Some(_))) = state {
                return Ok(true);
            }
        }
        Ok(false)
    }

    fn hosted_recompact_chunk(
        &self,
        name: &str,
        id: &ChunkId,
        sealed: &[u8],
    ) -> Result<Option<ShelfFile>> {
        // Rewrite creation and object-upload preparation are mutually exclusive
        // through the same hosted sequence locks their network completion uses.
        let _hosted_sequence = lock(&self.shelf_state().hosted_sync);
        let _one_at_a_time = lock(&self.shelf_state().hosted_upload);
        if let Some(rewrite) = self.hosted_rewrite(id)? {
            // The durable replacement is authority after a crash. Returning it
            // also repairs a missing or partly written chunk file before the
            // exact server operation is retried.
            shelf_pack::open_chunk(&self.pack_keys()?, id, &rewrite.ciphertext)
                .map_err(|_| CoreError::Store("bad_rewrite".into()))?;
            lock(&self.shelf_state().recompacted).insert(*id, rewrite.sealed_len);
            return Ok(Some(ShelfFile {
                name: name.to_owned(),
                bytes: rewrite.ciphertext,
            }));
        }
        if !self.synced_chunk_rewrite_ready(id)? {
            return Err(invalid("not_supported"));
        }
        let better = shelf_pack::recompact(&self.pack_keys()?, id, sealed)
            .map_err(|_| invalid("unreadable"))?;
        let Some(bytes) = better else {
            self.db().conn.execute(
                "UPDATE shelf_chunks SET packed = 1, sealed_len = ?2 WHERE id = ?1",
                params![&id[..], i64::try_from(sealed.len()).unwrap_or(i64::MAX)],
            )?;
            return Ok(None);
        };
        let sealed_len = u32::try_from(bytes.len()).map_err(|_| invalid("unreadable"))?;
        if !(43..=262_186).contains(&sealed_len) {
            return Err(invalid("unreadable"));
        }
        let operation_id = Uuid::new_v4().hyphenated().to_string();
        // The operation id and exact replacement bytes are durable before the
        // file is handed to the app and before any rewrite network call. This
        // is the crash boundary that makes the later server operation exact.
        self.db().conn.execute(
            "INSERT INTO shelf_hosted_rewrites \
             (chunk_id, operation_id, sealed_len, ciphertext) VALUES (?1, ?2, ?3, ?4)",
            params![&id[..], operation_id, i64::from(sealed_len), bytes],
        )?;
        lock(&self.shelf_state().recompacted).insert(*id, sealed_len);
        let bytes = self
            .hosted_rewrite(id)?
            .ok_or_else(|| CoreError::Store("bad_rewrite".into()))?
            .ciphertext;
        Ok(Some(ShelfFile {
            name: name.to_owned(),
            bytes,
        }))
    }

    fn terminal_hosted_rewrite(error: &CoreError) -> bool {
        matches!(
            error,
            CoreError::Rejected(code)
                if code == "rewrite_cancelled"
                    || code == "rewrite_expired"
                    || code == "rewrite_incomplete"
                    || code == "rewrite_size_conflict"
        )
    }

    fn rotate_hosted_rewrite(&self, id: &ChunkId) -> Result<()> {
        let operation_id = Uuid::new_v4().hyphenated().to_string();
        self.db().conn.execute(
            "UPDATE shelf_hosted_rewrites SET operation_id = ?2 WHERE chunk_id = ?1",
            params![&id[..], operation_id],
        )?;
        Ok(())
    }

    fn hosted_upload_rewrite(&self, id: &ChunkId, rewrite: &HostedRewrite) -> Result<()> {
        let _hosted_sequence = lock(&self.shelf_state().hosted_sync);
        let _one_at_a_time = lock(&self.shelf_state().hosted_upload);
        shelf_pack::open_chunk(&self.pack_keys()?, id, &rewrite.ciphertext)
            .map_err(|_| CoreError::Store("bad_rewrite".into()))?;
        let device_id = self.hosted_device_id()?;
        let mut session = self.core.fresh_session()?;
        let chunk_hex = hex(id);
        let signed = match self.hosted_call(&mut session, |token| {
            self.core.remote.library_sign_rewrite(
                token,
                &device_id,
                &rewrite.operation_id,
                &chunk_hex,
                rewrite.sealed_len,
            )
        }) {
            Ok(signed) => signed,
            Err(error) if matches!(&error, CoreError::Rejected(code) if code == "invalid_rewrite") =>
            {
                // The server already holds an equal or smaller valid generation.
                // Missing only additional compression is not an integrity failure;
                // the local rewritten copy can be recorded without another object.
                return Ok(());
            }
            Err(error) if matches!(&error, CoreError::Rejected(code) if code == "operation_conflict") =>
            {
                // A completion answer can be lost after the server finishes. In
                // that case signing the same operation is a conflict; completion
                // is the exact read/retry that proves which side of the boundary
                // the operation reached.
                let completed = self.hosted_call(&mut session, |token| {
                    self.core.remote.library_complete_rewrite(
                        token,
                        &device_id,
                        &rewrite.operation_id,
                        &chunk_hex,
                    )
                })?;
                return if completed == rewrite.sealed_len {
                    Ok(())
                } else {
                    Err(CoreError::Server("bad_response".into()))
                };
            }
            Err(error) => return Err(error),
        };
        if signed.declared_sealed_bytes != rewrite.sealed_len
            || !valid_presigned_object_url(&signed.url)
        {
            return Err(CoreError::Server("bad_response".into()));
        }
        self.core
            .remote
            .library_put_object(&signed.url, &rewrite.ciphertext)?;
        let completed = self.hosted_call(&mut session, |token| {
            self.core.remote.library_complete_rewrite(
                token,
                &device_id,
                &rewrite.operation_id,
                &chunk_hex,
            )
        })?;
        if completed != rewrite.sealed_len {
            return Err(CoreError::Server("bad_response".into()));
        }
        Ok(())
    }

    pub(crate) fn shelf_recompact_chunk(
        &self,
        name: &str,
        sealed: &[u8],
    ) -> Result<Option<ShelfFile>> {
        self.shelf_product()?;
        #[cfg(feature = "shelf_own")]
        let _backup_sequence = lock(&self.shelf_state().backup);
        #[cfg(feature = "shelf_own")]
        if self.shelf_backup_job()?.is_some() {
            return Err(invalid("busy"));
        }
        let id = self.held_chunk(name)?;
        let protected = self.synced_chunk_protected(&id)?;
        if protected {
            return self.hosted_recompact_chunk(name, &id, sealed);
        }
        if self.hosted_rewrite(&id)?.is_some() {
            // The chunk is no longer hosted-live here. A signing operation left
            // on the server expires or is lifecycle-cancelled; locally the file
            // now follows the ordinary device/own recompaction path.
            self.db().conn.execute(
                "DELETE FROM shelf_hosted_rewrites WHERE chunk_id = ?1",
                params![&id[..]],
            )?;
        }
        let better = shelf_pack::recompact(&self.pack_keys()?, &id, sealed)
            .map_err(|_| invalid("unreadable"))?;
        let Some(bytes) = better else {
            // As it is: noted with the size it has (an earlier rewrite the
            // app kept but didn't report included).
            self.db().conn.execute(
                "UPDATE shelf_chunks SET packed = 1, sealed_len = ?2 WHERE id = ?1",
                params![&id[..], i64::try_from(sealed.len()).unwrap_or(i64::MAX)],
            )?;
            return Ok(None);
        };
        lock(&self.shelf_state().recompacted)
            .insert(id, u32::try_from(bytes.len()).unwrap_or(u32::MAX));
        Ok(Some(ShelfFile {
            name: name.to_owned(),
            bytes,
        }))
    }

    pub(crate) fn shelf_recompact_kept(&self, name: &str) -> Result<()> {
        self.shelf_product()?;
        #[cfg(feature = "shelf_own")]
        let _backup_sequence = lock(&self.shelf_state().backup);
        #[cfg(feature = "shelf_own")]
        if self.shelf_backup_job()?.is_some() {
            return Err(invalid("busy"));
        }
        let id = self.held_chunk(name)?;
        let len = lock(&self.shelf_state().recompacted)
            .remove(&id)
            .ok_or_else(|| invalid("not_found"))?;
        if self.synced_chunk_protected(&id)? {
            let rewrite = self
                .hosted_rewrite(&id)?
                .ok_or_else(|| CoreError::Store("bad_rewrite".into()))?;
            if rewrite.sealed_len != len {
                return Err(CoreError::Store("bad_rewrite".into()));
            }
            match self.hosted_upload_rewrite(&id, &rewrite) {
                Ok(()) => {}
                Err(error) if Self::terminal_hosted_rewrite(&error) => {
                    self.rotate_hosted_rewrite(&id)?;
                    return Err(error);
                }
                Err(error) => return Err(error),
            }
            let db = self.db();
            let tx = db.conn.unchecked_transaction()?;
            tx.execute(
                "UPDATE shelf_chunks SET packed = 1, sealed_len = ?2, remote = 0 WHERE id = ?1",
                params![&id[..], i64::from(len)],
            )?;
            tx.execute(
                "DELETE FROM shelf_hosted_rewrites WHERE chunk_id = ?1",
                params![&id[..]],
            )?;
            tx.commit()?;
            return Ok(());
        }
        self.db().conn.execute(
            "DELETE FROM shelf_hosted_rewrites WHERE chunk_id = ?1",
            params![&id[..]],
        )?;
        self.db().conn.execute(
            "UPDATE shelf_chunks SET packed = 1, sealed_len = ?2, remote = 0 WHERE id = ?1",
            params![&id[..], i64::from(len)],
        )?;
        Ok(())
    }

    fn held_chunk(&self, name: &str) -> Result<ChunkId> {
        let id = name
            .strip_suffix(".chunk")
            .and_then(unhex)
            .and_then(|b| ChunkId::try_from(&b[..]).ok())
            .ok_or_else(|| invalid("not_found"))?;
        if self.chunk_held(&id) {
            Ok(id)
        } else {
            Err(invalid("not_found"))
        }
    }

    pub(crate) fn shelf_usage(&self) -> Result<ShelfUsage> {
        self.shelf_product()?;
        let (items, bytes, deleted_items, deleted_bytes) = self.db().conn.query_row(
            "SELECT \
             count(*) FILTER (WHERE deleted_at IS NULL), \
             coalesce(sum(size) FILTER (WHERE deleted_at IS NULL), 0), \
             count(*) FILTER (WHERE deleted_at IS NOT NULL), \
             coalesce(sum(size) FILTER (WHERE deleted_at IS NOT NULL), 0) \
             FROM shelf_items",
            [],
            |r| {
                Ok((
                    r.get::<_, i64>(0)?,
                    r.get::<_, i64>(1)?,
                    r.get::<_, i64>(2)?,
                    r.get::<_, i64>(3)?,
                ))
            },
        )?;
        // What is stored: every chunk once, and each shelf@1 item's file.
        let stored: i64 = self.db().conn.query_row(
            "SELECT coalesce((SELECT sum(sealed_len) FROM shelf_chunks), 0) + \
             coalesce((SELECT sum(size + 16 * ((size + 1048575) / 1048576)) FROM shelf_items \
             WHERE format = 1), 0)",
            [],
            |r| r.get(0),
        )?;
        Ok(ShelfUsage {
            items: u32::try_from(items).unwrap_or(0),
            bytes: u64::try_from(bytes).unwrap_or(0),
            deleted_items: u32::try_from(deleted_items).unwrap_or(0),
            deleted_bytes: u64::try_from(deleted_bytes).unwrap_or(0),
            stored: u64::try_from(stored).unwrap_or(0),
        })
    }
}
// ── Alma's assistant rules in Library (ADR-0034) ───────────────────

#[cfg(feature = "agent")]
use crate::agent::Candidate;
#[cfg(feature = "agent")]
use serde_json::{Value, json};

#[cfg(feature = "agent")]
fn agent_rejected(code: &str) -> CoreError {
    CoreError::Rejected(code.into())
}

/// Library: a copy of a file already kept, moved to Recently deleted.
pub const SHELF_TRASH_DUPLICATE: &str = "shelf.trash_duplicate";
/// Library: the items by one author, gathered in a collection named for them.
pub const SHELF_COLLECT_AUTHOR: &str = "shelf.collect_author";
/// How many items by one author (none in a collection of that name yet)
/// make Library propose their collection.
pub const AUTHOR_MIN: usize = 3;

#[cfg(feature = "agent")]
impl LibraryCoreRef<'_> {
    /// Library's proposals, both `organize`:
    ///
    /// - **Exact copies.** Two live items whose original files have the
    ///   same BLAKE3 hash (`shelf@2` keeps it): the copy is moved to
    ///   Recently deleted, where it can be brought back for 30 days. Only
    ///   a copy that holds nothing of its own (no tags, notes, collection
    ///   or place left off) is proposed; the one kept is the one with the
    ///   most of these, then the oldest.
    /// - **An author's items.** [`AUTHOR_MIN`] or more live items by the
    ///   same author (the same words, case aside), with no collection of
    ///   that name: a collection named for the author, holding them.
    pub(crate) fn shelf_candidates(&self) -> Result<Vec<Candidate>> {
        use std::collections::BTreeMap;
        let items = self.shelf_items(&crate::shelf::ShelfFilter::default())?;
        let mut out = Vec::new();

        let mut by_hash: BTreeMap<[u8; 32], Vec<&crate::shelf::ShelfItem>> = BTreeMap::new();
        for item in items.iter().filter(|i| i.format >= 2) {
            if let Ok(m) = self.manifest(&item.id) {
                by_hash.entry(m.original_hash).or_default().push(item);
            }
        }
        let care = |i: &crate::shelf::ShelfItem| {
            usize::from(!i.tags.is_empty())
                + usize::from(!i.notes.trim().is_empty())
                + i.collections.len()
                + usize::from(i.left_off.is_some())
        };
        for (hash, mut group) in by_hash {
            if group.len() < 2 {
                continue;
            }
            group.sort_by(|a, b| {
                care(b)
                    .cmp(&care(a))
                    .then_with(|| a.added_at.cmp(&b.added_at))
                    .then_with(|| a.id.cmp(&b.id))
            });
            let keep = group[0];
            for copy in &group[1..] {
                if care(copy) > 0 {
                    continue;
                }
                out.push(Candidate {
                    kind: "organize",
                    action: SHELF_TRASH_DUPLICATE,
                    dedupe: format!("shelf.dup:{}:{}", crate::shelf::hex(&hash), copy.id),
                    subject: vec![copy.id.clone(), keep.id.clone()],
                    args: vec![copy.title.clone(), keep.title.clone()],
                    payload: json!({ "trash": copy.id, "keep": keep.id }),
                    sources: vec![copy.id.clone(), keep.id.clone()],
                });
            }
        }

        let names: Vec<String> = self
            .shelf_collections()?
            .into_iter()
            .map(|c| c.name.to_lowercase())
            .collect();
        let mut by_author: BTreeMap<String, (String, Vec<String>)> = BTreeMap::new();
        for item in &items {
            let Some(author) = item.author.as_deref() else {
                continue;
            };
            let author = author.split_whitespace().collect::<Vec<_>>().join(" ");
            if author.is_empty() || author.chars().count() > crate::shelf::MAX_COLLECTION {
                continue;
            }
            let e = by_author
                .entry(author.to_lowercase())
                .or_insert_with(|| (author.clone(), Vec::new()));
            e.1.push(item.id.clone());
        }
        for (key, (name, ids)) in by_author {
            if ids.len() < AUTHOR_MIN || names.contains(&key) {
                continue;
            }
            out.push(Candidate {
                kind: "organize",
                action: SHELF_COLLECT_AUTHOR,
                dedupe: format!("shelf.author:{key}"),
                subject: ids.clone(),
                args: vec![name.clone(), ids.len().to_string()],
                payload: json!({ "name": name, "items": ids }),
                sources: ids,
            });
        }
        Ok(out)
    }

    pub(crate) fn shelf_agent_do(&self, action: &str, payload: &Value) -> Result<Value> {
        let s = |k: &str| payload[k].as_str().unwrap_or_default().to_owned();
        match action {
            SHELF_TRASH_DUPLICATE => {
                let (trash, keep) = (s("trash"), s("keep"));
                // Checked again: both still here, still the same file, and
                // the copy still holds nothing of its own.
                let copy = self
                    .shelf_item(&trash)?
                    .filter(|i| i.deleted_at.is_none())
                    .ok_or_else(|| agent_rejected("gone"))?;
                let kept = self
                    .shelf_item(&keep)?
                    .filter(|i| i.deleted_at.is_none())
                    .ok_or_else(|| agent_rejected("gone"))?;
                let same = self.manifest(&copy.id)?.original_hash
                    == self.manifest(&kept.id)?.original_hash;
                let bare = copy.tags.is_empty()
                    && copy.notes.trim().is_empty()
                    && copy.collections.is_empty()
                    && copy.left_off.is_none();
                if !same || !bare {
                    return Err(agent_rejected("changed"));
                }
                self.shelf_delete(&trash)?;
                let deleted = self
                    .shelf_item(&trash)?
                    .and_then(|i| i.deleted_at)
                    .ok_or_else(|| agent_rejected("gone"))?;
                Ok(json!({ "restore": trash, "deleted_at": deleted }))
            }
            SHELF_COLLECT_AUTHOR => {
                let name = s("name");
                let ids: Vec<String> = payload["items"].as_array().map_or_default(|a| {
                    a.iter()
                        .filter_map(|v| v.as_str().map(str::to_owned))
                        .collect()
                });
                let live: Vec<String> = ids
                    .into_iter()
                    .filter(|id| {
                        self.shelf_item(id)
                            .ok()
                            .flatten()
                            .is_some_and(|i| i.deleted_at.is_none())
                    })
                    .collect();
                if live.len() < AUTHOR_MIN {
                    return Err(agent_rejected("changed"));
                }
                let c = self.shelf_save_collection(None, &name)?;
                for id in &live {
                    self.shelf_set_in_collection(id, &c.id, true)?;
                }
                Ok(json!({ "collection": c.id, "name": c.name, "items": live }))
            }
            _ => Err(agent_rejected("unknown_action")),
        }
    }

    pub(crate) fn shelf_agent_can_undo(&self, action: &str, undo: &Value) -> Result<bool> {
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        Ok(match action {
            SHELF_TRASH_DUPLICATE => self.shelf_item(&s("restore"))?.is_some_and(|i| {
                !s("deleted_at").is_empty()
                    && i.deleted_at.as_deref() == Some(s("deleted_at").as_str())
            }),
            SHELF_COLLECT_AUTHOR => {
                let id = s("collection");
                let name = s("name");
                let wanted: Vec<String> = undo["items"].as_array().map_or_default(|a| {
                    a.iter()
                        .filter_map(|v| v.as_str().map(str::to_owned))
                        .collect()
                });
                if wanted.is_empty() {
                    return Ok(false);
                }
                let Some(c) = self.shelf_collections()?.into_iter().find(|c| c.id == id) else {
                    return Ok(false);
                };
                if c.name != name {
                    return Ok(false);
                }
                let mut members: Vec<String> = {
                    let db = self.db();
                    let mut stmt = db
                        .conn
                        .prepare("SELECT item_id FROM shelf_members WHERE collection_id = ?1")?;
                    stmt.query_map([&id], |r| r.get(0))?
                        .collect::<rusqlite::Result<_>>()?
                };
                let mut wanted = wanted;
                members.sort();
                wanted.sort();
                members == wanted
            }
            _ => false,
        })
    }

    pub(crate) fn shelf_agent_undo(&self, action: &str, undo: &Value) -> Result<()> {
        let s = |k: &str| undo[k].as_str().unwrap_or_default().to_owned();
        match action {
            SHELF_TRASH_DUPLICATE => {
                if !self.shelf_agent_can_undo(action, undo)? {
                    return Err(agent_rejected("cannot_undo"));
                }
                self.shelf_restore(&s("restore"))
            }
            SHELF_COLLECT_AUTHOR => {
                if !self.shelf_agent_can_undo(action, undo)? {
                    return Err(agent_rejected("cannot_undo"));
                }
                self.shelf_delete_collection(&s("collection"))
            }
            _ => Err(agent_rejected("cannot_undo")),
        }
    }
}

#[cfg(test)]
#[allow(clippy::cast_possible_truncation)]
mod tests {
    use super::*;
    use crate::store::Store;

    const LIB: [u8; 32] = [9; 32];

    fn library() -> LibraryCore {
        LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &LIB).unwrap()
    }

    /// The files the app keeps, by name.
    type Files = HashMap<String, Vec<u8>>;

    /// Keeps `bytes` as the app would: begin, every slice in order (each
    /// new chunk kept), flush, finish. Returns the item and what the app
    /// keeps for it.
    fn keep(core: &LibraryCore, name: &str, bytes: &[u8]) -> (ShelfItem, Files) {
        let mut files = Files::new();
        let item = keep_into(core, name, bytes, &mut files);
        (item, files)
    }

    fn keep_into(core: &LibraryCore, name: &str, bytes: &[u8], files: &mut Files) -> ShelfItem {
        let im = core
            .shelf_import_begin(
                name,
                bytes.len() as u64,
                &bytes[..bytes.len().min(SNIFF_LEN)],
            )
            .unwrap();
        for (i, slice) in bytes.chunks(CHUNK as usize).enumerate() {
            for f in core.shelf_import_chunk(&im.id, i as u32, slice).unwrap() {
                files.insert(f.name, f.bytes);
            }
        }
        for f in core.shelf_import_flush(&im.id).unwrap() {
            files.insert(f.name, f.bytes);
        }
        core.shelf_import_finish(&im.id).unwrap()
    }

    fn read_back(core: &LibraryCore, item: &ShelfItem, files: &Files) -> Vec<u8> {
        let mut out = Vec::new();
        for (i, p) in core.shelf_pieces(&item.id).unwrap().iter().enumerate() {
            let at = p.offset as usize;
            let file = &files[&p.file];
            let sealed = if p.length == 0 {
                &file[..]
            } else {
                &file[at..at + p.length as usize]
            };
            let plain = core.shelf_open_piece(&item.id, i as u32, sealed).unwrap();
            assert_eq!(plain.len(), p.plain as usize);
            out.extend(plain);
        }
        out
    }

    fn code(e: CoreError) -> String {
        match e {
            CoreError::InvalidShelf(c) => c,
            other => panic!("not a shelf refusal: {other:?}"),
        }
    }

    #[derive(Clone)]
    struct HostedRow {
        kind: String,
        ciphertext: String,
        tombstoned: bool,
        revision: u64,
    }

    struct HostedReceipt {
        outcome: crate::remote::LibraryHostedWriteOutcome,
    }

    struct HostedUpload {
        item_id: String,
        expected_chunks: u32,
        total_sealed_bytes: u64,
        manifest_id: String,
        committed: bool,
        declarations: std::collections::BTreeMap<String, u32>,
    }

    struct HostedRewriteOp {
        chunk_id: String,
        sealed_bytes: u32,
        state: String,
    }

    #[derive(Default)]
    struct HostedServer {
        revision: u64,
        rows: std::collections::BTreeMap<String, HostedRow>,
        receipts: HashMap<String, HostedReceipt>,
        write_calls: Vec<crate::remote::LibraryHostedWrite>,
        offline_before_apply: usize,
        offline_after_apply: usize,
        signed_out_feeds: usize,
        device_rejections: usize,
        concurrent_write: Option<(String, String, String, bool)>,
        uploads: std::collections::BTreeMap<String, HostedUpload>,
        upload_operations: HashMap<String, String>,
        objects: HashMap<String, Vec<u8>>,
        pending_objects: HashMap<String, Vec<u8>>,
        open_calls: usize,
        add_calls: usize,
        sign_calls: usize,
        put_calls: usize,
        complete_calls: usize,
        commit_calls: usize,
        download_calls: usize,
        get_calls: usize,
        delete_item_calls: Vec<String>,
        delete_item_pending: HashMap<String, u64>,
        cleanup_status_calls: Vec<Vec<String>>,
        rewrite_ops: HashMap<String, HostedRewriteOp>,
        pending_rewrite_objects: HashMap<String, Vec<u8>>,
        rewrite_sign_calls: usize,
        rewrite_complete_calls: usize,
        offline_after_rewrite_sign: usize,
        offline_after_rewrite_complete: usize,
        offline_after_open: usize,
        offline_after_add: usize,
        offline_after_put: usize,
        offline_after_complete: usize,
        offline_after_commit: usize,
        expired_manifests: HashSet<String>,
        erasure_calls: Vec<(String, String)>,
        erasure_operations: HashSet<String>,
        erasure_finished: bool,
        erasure_incomplete_failures: usize,
        erasure_offline_after_apply: usize,
        erasure_precommit_refusals: usize,
        refresh_signed_out: bool,
        usage_stored_bytes: u64,
        usage_metadata_bytes: u64,
        usage_calls: Vec<String>,
        usage_signed_out: usize,
    }

    type DeviceRenameCalls = std::sync::Arc<Mutex<Vec<(String, String, String, String)>>>;
    type DeviceRevokeCalls = std::sync::Arc<Mutex<Vec<(String, String, String)>>>;

    #[derive(Default)]
    struct AuthFake {
        requested: Mutex<Vec<String>>,
        registration_calls: std::sync::Arc<Mutex<Vec<(String, String)>>>,
        registration_failures: std::sync::Arc<Mutex<usize>>,
        device_rows: std::sync::Arc<Mutex<Vec<crate::remote::LibraryDeviceRow>>>,
        device_read_afters: std::sync::Arc<Mutex<Vec<Option<String>>>>,
        registration_race_rows: std::sync::Arc<Mutex<Vec<crate::remote::LibraryDeviceRow>>>,
        registration_conflicts: std::sync::Arc<Mutex<usize>>,
        registration_revoked_refusals: std::sync::Arc<Mutex<usize>>,
        rename_calls: DeviceRenameCalls,
        rename_failures: std::sync::Arc<Mutex<usize>>,
        rename_after_apply_failures: std::sync::Arc<Mutex<usize>>,
        revoke_calls: DeviceRevokeCalls,
        revoke_failures: std::sync::Arc<Mutex<usize>>,
        revoke_after_apply_failures: std::sync::Arc<Mutex<usize>>,
        revoke_refusals: std::sync::Arc<Mutex<usize>>,
        sign_out_calls: std::sync::Arc<Mutex<Vec<String>>>,
        sign_out_failures: std::sync::Arc<Mutex<usize>>,
        sign_out_refusals: std::sync::Arc<Mutex<usize>>,
        hosted: std::sync::Arc<Mutex<HostedServer>>,
    }

    impl crate::remote::Remote for AuthFake {
        fn domain(&self) -> &'static str {
            "library"
        }

        fn request_code(&self, email: &str) -> Result<()> {
            lock(&self.requested).push(email.to_owned());
            Ok(())
        }

        fn verify_code(&self, email: &str, code: &str) -> Result<crate::remote::Session> {
            if code != "123456" {
                return Err(CoreError::Rejected("otp_expired".into()));
            }
            Ok(crate::remote::Session {
                access_token: "access".into(),
                refresh_token: "refresh".into(),
                expires_at: OffsetDateTime::now_utc().unix_timestamp() + 3600,
                user_id: if email.starts_with("other") {
                    "other-user"
                } else {
                    "user"
                }
                .into(),
                email: email.into(),
            })
        }

        fn get_user(&self, access_token: &str) -> Result<crate::remote::AuthUser> {
            (access_token == "access")
                .then(|| crate::remote::AuthUser {
                    id: "user".into(),
                    email: "ada@maple.ca".into(),
                })
                .ok_or(CoreError::SignedOut)
        }

        fn refresh(&self, refresh_token: &str) -> Result<crate::remote::Session> {
            if lock(&self.hosted).refresh_signed_out {
                return Err(CoreError::SignedOut);
            }
            (refresh_token == "refresh")
                .then(|| crate::remote::Session {
                    access_token: "renewed".into(),
                    refresh_token: "renewed-refresh".into(),
                    expires_at: OffsetDateTime::now_utc().unix_timestamp() + 3600,
                    user_id: "user".into(),
                    email: "ada@maple.ca".into(),
                })
                .ok_or(CoreError::SignedOut)
        }

        fn sign_out(&self, access_token: &str) -> Result<()> {
            lock(&self.sign_out_calls).push(access_token.to_owned());
            let mut failures = lock(&self.sign_out_failures);
            if *failures > 0 {
                *failures -= 1;
                return Err(CoreError::Offline);
            }
            drop(failures);
            let mut refusals = lock(&self.sign_out_refusals);
            if *refusals > 0 {
                *refusals -= 1;
                return Err(CoreError::SignedOut);
            }
            drop(refusals);
            (access_token == "access" || access_token == "renewed")
                .then_some(())
                .ok_or(CoreError::SignedOut)
        }

        fn record_cash(&self, _: &str, _: &crate::ledger::PendingCash) -> Result<()> {
            Err(CoreError::Offline)
        }

        fn fetch_accounts(&self, _: &str) -> Result<Vec<crate::ledger::ServerAccount>> {
            Err(CoreError::Offline)
        }

        fn fetch_cash_events(
            &self,
            _: &str,
            _: u32,
        ) -> Result<Vec<crate::ledger::ServerCashEvent>> {
            Err(CoreError::Offline)
        }

        fn library_register_device(
            &self,
            _: &str,
            _: &str,
            device_id: &str,
            label_ciphertext_base64: &str,
        ) -> Result<()> {
            lock(&self.registration_calls)
                .push((device_id.to_owned(), label_ciphertext_base64.to_owned()));
            let mut failures = lock(&self.registration_failures);
            if *failures > 0 {
                *failures -= 1;
                return Err(CoreError::Offline);
            }
            let mut revoked_refusals = lock(&self.registration_revoked_refusals);
            if *revoked_refusals > 0 {
                *revoked_refusals -= 1;
                drop(revoked_refusals);
                if let Some(bytes) = unbase64(label_ciphertext_base64) {
                    lock(&self.device_rows).push(crate::remote::LibraryDeviceRow {
                        device_id: device_id.to_owned(),
                        label_ciphertext: format!("\\x{}", hex(&bytes)),
                        registered_at: "2026-12-18T12:00:00+00:00".into(),
                        revoked_at: Some("2026-12-19T12:00:00+00:00".into()),
                    });
                }
                return Err(CoreError::Rejected("device_revoked".into()));
            }
            drop(revoked_refusals);
            let raced = lock(&self.registration_race_rows).clone();
            if !raced.is_empty() {
                let mut rows = lock(&self.device_rows);
                for row in raced {
                    if !rows
                        .iter()
                        .any(|existing| existing.device_id == row.device_id)
                    {
                        rows.push(row);
                    }
                }
            }
            let mut conflicts = lock(&self.registration_conflicts);
            if *conflicts > 0 {
                *conflicts -= 1;
                return Err(CoreError::Rejected("device_conflict".into()));
            }
            Ok(())
        }

        fn library_rename_device(
            &self,
            _: &str,
            caller_device_id: &str,
            operation_id: &str,
            target_device_id: &str,
            label_ciphertext_base64: &str,
        ) -> Result<()> {
            lock(&self.rename_calls).push((
                caller_device_id.to_owned(),
                operation_id.to_owned(),
                target_device_id.to_owned(),
                label_ciphertext_base64.to_owned(),
            ));
            let mut failures = lock(&self.rename_failures);
            if *failures > 0 {
                *failures -= 1;
                return Err(CoreError::Offline);
            }
            drop(failures);
            if let Some(bytes) = unbase64(label_ciphertext_base64)
                && let Some(row) = lock(&self.device_rows)
                    .iter_mut()
                    .find(|row| row.device_id == target_device_id)
            {
                row.label_ciphertext = format!("\\x{}", hex(&bytes));
            }
            let mut after = lock(&self.rename_after_apply_failures);
            if *after > 0 {
                *after -= 1;
                return Err(CoreError::Offline);
            }
            Ok(())
        }

        fn library_revoke_device(
            &self,
            _: &str,
            caller_device_id: &str,
            operation_id: &str,
            target_device_id: &str,
        ) -> Result<()> {
            lock(&self.revoke_calls).push((
                caller_device_id.to_owned(),
                operation_id.to_owned(),
                target_device_id.to_owned(),
            ));
            let mut failures = lock(&self.revoke_failures);
            if *failures > 0 {
                *failures -= 1;
                return Err(CoreError::Offline);
            }
            drop(failures);
            let mut refusals = lock(&self.revoke_refusals);
            if *refusals > 0 {
                *refusals -= 1;
                return Err(CoreError::Rejected("device_revoked".into()));
            }
            drop(refusals);
            let mut after = lock(&self.revoke_after_apply_failures);
            if *after > 0 {
                *after -= 1;
                return Err(CoreError::Offline);
            }
            Ok(())
        }

        fn library_devices(
            &self,
            _: &str,
            _: Option<&str>,
            after_device_id: Option<&str>,
        ) -> Result<Vec<crate::remote::LibraryDeviceRow>> {
            lock(&self.device_read_afters).push(after_device_id.map(str::to_owned));
            let mut rows = lock(&self.device_rows).clone();
            rows.sort_by(|a, b| a.device_id.cmp(&b.device_id));
            Ok(rows
                .into_iter()
                .filter(|row| after_device_id.is_none_or(|after| row.device_id.as_str() > after))
                .take(500)
                .collect())
        }

        fn library_hosted_usage(
            &self,
            access_token: &str,
            _: Option<&str>,
        ) -> Result<dutiva_types::shelf::LibraryHostedUsage> {
            let mut server = lock(&self.hosted);
            server.usage_calls.push(access_token.to_owned());
            if server.usage_signed_out > 0 {
                server.usage_signed_out -= 1;
                return Err(CoreError::SignedOut);
            }
            Ok(dutiva_types::shelf::LibraryHostedUsage {
                allowance_bytes: 5_000_000_000,
                stored_bytes: server.usage_stored_bytes,
                metadata_bytes: server.usage_metadata_bytes,
                updated_at: "2026-12-19T00:00:00Z".into(),
            })
        }

        fn library_erase_account(&self, access_token: &str, operation_id: &str) -> Result<bool> {
            let mut server = lock(&self.hosted);
            server
                .erasure_calls
                .push((access_token.to_owned(), operation_id.to_owned()));
            if access_token.is_empty() && !server.erasure_operations.contains(operation_id) {
                return Err(CoreError::SignedOut);
            }
            if server.erasure_precommit_refusals > 0 {
                server.erasure_precommit_refusals -= 1;
                return Err(CoreError::Rejected("rate_limited".into()));
            }
            let first = server.erasure_operations.insert(operation_id.to_owned());
            if first && server.erasure_offline_after_apply > 0 {
                server.erasure_offline_after_apply -= 1;
                return Err(CoreError::Offline);
            }
            if server.erasure_incomplete_failures > 0 {
                server.erasure_incomplete_failures -= 1;
                return Err(CoreError::Server("erasure_incomplete".into()));
            }
            Ok(server.erasure_finished)
        }

        fn library_sync_write(
            &self,
            _: &str,
            _: &str,
            write: &crate::remote::LibraryHostedWrite,
        ) -> Result<crate::remote::LibraryHostedWriteOutcome> {
            let mut server = lock(&self.hosted);
            server.write_calls.push(write.clone());
            if let Some(receipt) = server.receipts.get(&write.operation_id) {
                return Ok(receipt.outcome.clone());
            }
            match write.target_kind.as_str() {
                "collection" if write.manifest_id.is_none() => {}
                "item" => {
                    if write.write_kind == "upsert" {
                        let Some(manifest_id) = write.manifest_id.as_deref() else {
                            return Err(CoreError::Server("bad_response".into()));
                        };
                        let valid = server.uploads.get(manifest_id).is_some_and(|upload| {
                            upload.committed && upload.item_id == write.target_id
                        });
                        if !valid {
                            return Err(CoreError::Rejected("upload_incomplete".into()));
                        }
                    } else if write.write_kind != "delete" || write.manifest_id.is_some() {
                        return Err(CoreError::Server("bad_response".into()));
                    }
                }
                _ => return Err(CoreError::Server("bad_response".into())),
            }
            if server.offline_before_apply > 0 {
                server.offline_before_apply -= 1;
                return Err(CoreError::Offline);
            }
            if let Some((id, kind, ciphertext, tombstoned)) = server.concurrent_write.take() {
                server.revision += 1;
                let revision = server.revision;
                server.rows.insert(
                    id.clone(),
                    HostedRow {
                        kind,
                        ciphertext,
                        tombstoned,
                        revision,
                    },
                );
            }
            let current = server.rows.get(&write.target_id).map(|row| row.revision);
            let outcome = if write.base_revision == current {
                server.revision += 1;
                let revision = server.revision;
                server.rows.insert(
                    write.target_id.clone(),
                    HostedRow {
                        kind: write.target_kind.clone(),
                        ciphertext: write.ciphertext_base64.clone(),
                        tombstoned: write.write_kind == "delete",
                        revision,
                    },
                );
                crate::remote::LibraryHostedWriteOutcome {
                    outcome: "applied".into(),
                    server_revision: Some(revision),
                }
            } else {
                crate::remote::LibraryHostedWriteOutcome {
                    outcome: "conflict".into(),
                    server_revision: None,
                }
            };
            server.receipts.insert(
                write.operation_id.clone(),
                HostedReceipt {
                    outcome: outcome.clone(),
                },
            );
            if outcome.outcome == "applied" && server.offline_after_apply > 0 {
                server.offline_after_apply -= 1;
                return Err(CoreError::Offline);
            }
            Ok(outcome)
        }

        fn library_sync_feed(
            &self,
            _: &str,
            _: &str,
            cursor: u64,
            limit: u32,
        ) -> Result<crate::remote::LibraryHostedFeedPage> {
            let mut server = lock(&self.hosted);
            if server.signed_out_feeds > 0 {
                server.signed_out_feeds -= 1;
                return Err(CoreError::SignedOut);
            }
            if server.device_rejections > 0 {
                server.device_rejections -= 1;
                return Err(CoreError::Rejected("device_not_registered".into()));
            }
            let mut ordered: Vec<(&String, &HostedRow)> = server
                .rows
                .iter()
                .filter(|(_, row)| row.revision > cursor)
                .collect();
            ordered.sort_by_key(|(_, row)| row.revision);
            let rows: Vec<crate::remote::LibraryHostedFeedRow> = ordered
                .into_iter()
                .take(limit as usize)
                .map(|(id, row)| crate::remote::LibraryHostedFeedRow {
                    target_kind: row.kind.clone(),
                    target_id: id.clone(),
                    record_version: if row.kind == "item" { 2 } else { 1 },
                    ciphertext_base64: row.ciphertext.clone(),
                    tombstoned: row.tombstoned,
                    server_revision: row.revision,
                    server_updated_at: "2026-12-18T00:00:00Z".into(),
                })
                .collect();
            let next = rows.last().map_or(cursor, |row| row.server_revision);
            Ok(crate::remote::LibraryHostedFeedPage {
                complete: rows.len() < limit as usize,
                rows,
                cursor: next,
            })
        }

        fn library_open_upload(
            &self,
            _: &str,
            _: &str,
            operation_id: &str,
            item_id: &str,
            expected_chunks: u32,
            total_sealed_bytes: u64,
        ) -> Result<crate::remote::LibraryHostedManifest> {
            let mut server = lock(&self.hosted);
            server.open_calls += 1;
            if let Some(manifest_id) = server.upload_operations.get(operation_id) {
                let existing = &server.uploads[manifest_id];
                if existing.item_id != item_id
                    || existing.expected_chunks != expected_chunks
                    || existing.total_sealed_bytes != total_sealed_bytes
                {
                    return Err(CoreError::Rejected("operation_conflict".into()));
                }
                return Ok(crate::remote::LibraryHostedManifest {
                    manifest_id: existing.manifest_id.clone(),
                    state: if existing.committed {
                        "committed"
                    } else if server.expired_manifests.contains(&existing.manifest_id) {
                        "aborted"
                    } else {
                        "open"
                    }
                    .into(),
                });
            }
            let manifest_id = uuid::Uuid::new_v5(
                &uuid::Uuid::NAMESPACE_URL,
                format!("hosted-upload-test-{operation_id}").as_bytes(),
            )
            .hyphenated()
            .to_string();
            server.uploads.insert(
                manifest_id.clone(),
                HostedUpload {
                    item_id: item_id.into(),
                    expected_chunks,
                    total_sealed_bytes,
                    manifest_id: manifest_id.clone(),
                    committed: false,
                    declarations: std::collections::BTreeMap::new(),
                },
            );
            server
                .upload_operations
                .insert(operation_id.into(), manifest_id.clone());
            if server.offline_after_open > 0 {
                server.offline_after_open -= 1;
                return Err(CoreError::Offline);
            }
            Ok(crate::remote::LibraryHostedManifest {
                manifest_id,
                state: "open".into(),
            })
        }

        fn library_add_manifest_chunks(
            &self,
            _: &str,
            _: &str,
            manifest_id: &str,
            chunks: &[crate::remote::LibraryHostedChunkDecl],
        ) -> Result<u32> {
            let mut server = lock(&self.hosted);
            server.add_calls += 1;
            let expired = server.expired_manifests.contains(manifest_id);
            let upload = server
                .uploads
                .get_mut(manifest_id)
                .ok_or_else(|| CoreError::Rejected("manifest_expired".into()))?;
            if upload.committed || expired {
                return Err(CoreError::Rejected(
                    if upload.committed {
                        "manifest_not_open"
                    } else {
                        "manifest_expired"
                    }
                    .into(),
                ));
            }
            let mut inserted = 0;
            for chunk in chunks {
                match upload.declarations.get(&chunk.chunk_id) {
                    Some(prior) if *prior != chunk.sealed_bytes => {
                        return Err(CoreError::Rejected("shape_changed".into()));
                    }
                    Some(_) => {}
                    None => {
                        upload
                            .declarations
                            .insert(chunk.chunk_id.clone(), chunk.sealed_bytes);
                        inserted += 1;
                    }
                }
            }
            if server.offline_after_add > 0 {
                server.offline_after_add -= 1;
                return Err(CoreError::Offline);
            }
            Ok(inserted)
        }

        fn library_sign_rewrite(
            &self,
            _: &str,
            _: &str,
            operation_id: &str,
            chunk_id: &str,
            sealed_bytes: u32,
        ) -> Result<crate::remote::LibraryHostedRewriteSign> {
            let mut server = lock(&self.hosted);
            server.rewrite_sign_calls += 1;
            let current_len = server
                .objects
                .get(chunk_id)
                .map(|bytes| bytes.len() as u32)
                .ok_or_else(|| CoreError::Rejected("chunk_not_found".into()))?;
            if server
                .rewrite_ops
                .values()
                .any(|op| op.chunk_id == chunk_id && op.state == "signing")
                && !server.rewrite_ops.contains_key(operation_id)
            {
                return Err(CoreError::Rejected("rewrite_in_progress".into()));
            }
            if let Some(op) = server.rewrite_ops.get(operation_id) {
                if op.chunk_id != chunk_id || op.sealed_bytes != sealed_bytes {
                    return Err(CoreError::Rejected("operation_conflict".into()));
                }
                return match op.state.as_str() {
                    "completed" => Err(CoreError::Rejected("operation_conflict".into())),
                    "cancelled" => Err(CoreError::Rejected("rewrite_cancelled".into())),
                    _ => {
                        if server.offline_after_rewrite_sign > 0 {
                            server.offline_after_rewrite_sign -= 1;
                            return Err(CoreError::Offline);
                        }
                        Ok(crate::remote::LibraryHostedRewriteSign {
                            url: format!(
                                "https://objects.test/rewrite/{operation_id}?signature=test"
                            ),
                            object_key: format!(
                                "owner/user/chunks/{chunk_id}/rewrite/{operation_id}"
                            ),
                            declared_sealed_bytes: sealed_bytes,
                        })
                    }
                };
            }
            if sealed_bytes >= current_len {
                return Err(CoreError::Rejected("invalid_rewrite".into()));
            }
            server.rewrite_ops.insert(
                operation_id.into(),
                HostedRewriteOp {
                    chunk_id: chunk_id.into(),
                    sealed_bytes,
                    state: "signing".into(),
                },
            );
            if server.offline_after_rewrite_sign > 0 {
                server.offline_after_rewrite_sign -= 1;
                return Err(CoreError::Offline);
            }
            Ok(crate::remote::LibraryHostedRewriteSign {
                url: format!("https://objects.test/rewrite/{operation_id}?signature=test"),
                object_key: format!("owner/user/chunks/{chunk_id}/rewrite/{operation_id}"),
                declared_sealed_bytes: sealed_bytes,
            })
        }

        fn library_complete_rewrite(
            &self,
            _: &str,
            _: &str,
            operation_id: &str,
            chunk_id: &str,
        ) -> Result<u32> {
            let mut server = lock(&self.hosted);
            server.rewrite_complete_calls += 1;
            let op = server
                .rewrite_ops
                .get(operation_id)
                .ok_or_else(|| CoreError::Rejected("operation_not_found".into()))?;
            if op.chunk_id != chunk_id {
                return Err(CoreError::Rejected("operation_conflict".into()));
            }
            if op.state == "completed" {
                return Ok(op.sealed_bytes);
            }
            if op.state == "cancelled" {
                return Err(CoreError::Rejected("rewrite_cancelled".into()));
            }
            let bytes = server
                .pending_rewrite_objects
                .get(operation_id)
                .cloned()
                .ok_or_else(|| CoreError::Rejected("rewrite_incomplete".into()))?;
            if bytes.len() as u32 != op.sealed_bytes {
                return Err(CoreError::Rejected("rewrite_size_conflict".into()));
            }
            let len = bytes.len() as u32;
            server.objects.insert(chunk_id.into(), bytes);
            server
                .rewrite_ops
                .get_mut(operation_id)
                .ok_or_else(|| CoreError::Server("bad_response".into()))?
                .state = "completed".into();
            if server.offline_after_rewrite_complete > 0 {
                server.offline_after_rewrite_complete -= 1;
                return Err(CoreError::Offline);
            }
            Ok(len)
        }

        fn library_sign_upload(
            &self,
            _: &str,
            _: &str,
            manifest_id: &str,
            chunk_id: &str,
        ) -> Result<crate::remote::LibraryHostedUploadSign> {
            let mut server = lock(&self.hosted);
            server.sign_calls += 1;
            let upload = server
                .uploads
                .get(manifest_id)
                .ok_or_else(|| CoreError::Rejected("manifest_expired".into()))?;
            if upload.committed || server.expired_manifests.contains(manifest_id) {
                return Err(CoreError::Rejected(
                    if upload.committed {
                        "manifest_not_open"
                    } else {
                        "manifest_expired"
                    }
                    .into(),
                ));
            }
            if !upload.declarations.contains_key(chunk_id) {
                return Err(CoreError::Rejected("chunk_not_declared".into()));
            }
            if let Some(bytes) = server.objects.get(chunk_id) {
                return Ok(crate::remote::LibraryHostedUploadSign {
                    already_present: true,
                    url: None,
                    sealed_bytes: bytes.len() as u32,
                });
            }
            Ok(crate::remote::LibraryHostedUploadSign {
                already_present: false,
                url: Some(format!(
                    "https://objects.test/upload/{manifest_id}/{chunk_id}?signature=test"
                )),
                sealed_bytes: 0,
            })
        }

        fn library_put_object(&self, url: &str, bytes: &[u8]) -> Result<()> {
            let mut server = lock(&self.hosted);
            server.put_calls += 1;
            let chunk_id = url
                .split('/')
                .next_back()
                .and_then(|tail| tail.split('?').next())
                .ok_or_else(|| CoreError::Server("bad_object_url".into()))?;
            if url.contains("/rewrite/") {
                server
                    .pending_rewrite_objects
                    .insert(chunk_id.to_owned(), bytes.to_vec());
            } else {
                server
                    .pending_objects
                    .insert(chunk_id.to_owned(), bytes.to_vec());
            }
            if server.offline_after_put > 0 {
                server.offline_after_put -= 1;
                return Err(CoreError::Offline);
            }
            Ok(())
        }

        fn library_item_cleanup_status(
            &self,
            _: &str,
            _: &str,
            item_ids: &[String],
        ) -> Result<Vec<crate::remote::LibraryHostedItemCleanupStatus>> {
            let mut server = lock(&self.hosted);
            server.cleanup_status_calls.push(item_ids.to_vec());
            Ok(item_ids
                .iter()
                .map(|item_id| crate::remote::LibraryHostedItemCleanupStatus {
                    item_id: item_id.clone(),
                    item_remaining: server
                        .delete_item_pending
                        .get(item_id)
                        .copied()
                        .unwrap_or(0),
                })
                .collect())
        }

        fn library_delete_item_chunks(
            &self,
            _: &str,
            _: &str,
            item_id: &str,
        ) -> Result<crate::remote::LibraryHostedObjectCleanup> {
            let mut server = lock(&self.hosted);
            server.delete_item_calls.push(item_id.to_owned());
            let before = server
                .delete_item_pending
                .get(item_id)
                .copied()
                .unwrap_or(0);
            let item_remaining = before.saturating_sub(1);
            server
                .delete_item_pending
                .insert(item_id.to_owned(), item_remaining);
            Ok(crate::remote::LibraryHostedObjectCleanup { item_remaining })
        }

        fn library_sign_download(
            &self,
            _: &str,
            _: &str,
            chunk_id: &str,
        ) -> Result<crate::remote::LibraryHostedDownloadSign> {
            let mut server = lock(&self.hosted);
            server.download_calls += 1;
            let bytes = server
                .objects
                .get(chunk_id)
                .ok_or_else(|| CoreError::Rejected("chunk_not_found".into()))?;
            Ok(crate::remote::LibraryHostedDownloadSign {
                url: format!("https://objects.test/download/{chunk_id}?signature=test"),
                sealed_bytes: bytes.len() as u32,
            })
        }

        fn library_get_object(&self, url: &str) -> Result<Vec<u8>> {
            let mut server = lock(&self.hosted);
            server.get_calls += 1;
            let chunk_id = url
                .split('/')
                .next_back()
                .and_then(|tail| tail.split('?').next())
                .ok_or_else(|| CoreError::Server("bad_object_url".into()))?;
            server
                .objects
                .get(chunk_id)
                .cloned()
                .ok_or_else(|| CoreError::Server("object_http_404".into()))
        }

        fn library_complete_chunk(
            &self,
            _: &str,
            _: &str,
            manifest_id: &str,
            chunk_id: &str,
        ) -> Result<u32> {
            let mut server = lock(&self.hosted);
            server.complete_calls += 1;
            let upload = server
                .uploads
                .get(manifest_id)
                .ok_or_else(|| CoreError::Rejected("manifest_expired".into()))?;
            if server.expired_manifests.contains(manifest_id) {
                return Err(CoreError::Rejected("manifest_expired".into()));
            }
            let declared = *upload
                .declarations
                .get(chunk_id)
                .ok_or_else(|| CoreError::Rejected("chunk_not_declared".into()))?;
            if let Some(bytes) = server.objects.get(chunk_id) {
                if server.offline_after_complete > 0 {
                    server.offline_after_complete -= 1;
                    return Err(CoreError::Offline);
                }
                return Ok(bytes.len() as u32);
            }
            if upload.committed {
                return Err(CoreError::Rejected("manifest_not_open".into()));
            }
            let bytes = server
                .pending_objects
                .get(chunk_id)
                .ok_or_else(|| CoreError::Rejected("upload_incomplete".into()))?
                .clone();
            if bytes.len() as u32 != declared {
                return Err(CoreError::Rejected("upload_incomplete".into()));
            }
            server.objects.insert(chunk_id.into(), bytes.clone());
            if server.offline_after_complete > 0 {
                server.offline_after_complete -= 1;
                return Err(CoreError::Offline);
            }
            Ok(bytes.len() as u32)
        }

        fn library_commit_upload(&self, _: &str, _: &str, manifest_id: &str) -> Result<()> {
            let mut server = lock(&self.hosted);
            server.commit_calls += 1;
            let expired = server.expired_manifests.contains(manifest_id);
            let (already_committed, complete) = {
                let upload = server
                    .uploads
                    .get(manifest_id)
                    .ok_or_else(|| CoreError::Rejected("manifest_expired".into()))?;
                (
                    upload.committed,
                    upload
                        .declarations
                        .keys()
                        .all(|chunk| server.objects.contains_key(chunk))
                        && upload.declarations.len() == upload.expected_chunks as usize,
                )
            };
            if !already_committed {
                if expired {
                    return Err(CoreError::Rejected("manifest_expired".into()));
                }
                if !complete {
                    return Err(CoreError::Rejected("upload_incomplete".into()));
                }
                server
                    .uploads
                    .get_mut(manifest_id)
                    .ok_or_else(|| CoreError::Server("bad_response".into()))?
                    .committed = true;
            }
            if server.offline_after_commit > 0 {
                server.offline_after_commit -= 1;
                return Err(CoreError::Offline);
            }
            Ok(())
        }

        #[cfg(feature = "memory")]
        fn push_memory(
            &self,
            _: &str,
            _: &crate::memory::MemoryOp,
        ) -> Result<Option<crate::memory::MemoryReceipt>> {
            Err(CoreError::Offline)
        }

        #[cfg(feature = "memory")]
        fn fetch_memory_changes(
            &self,
            _: &str,
            _: i64,
            _: u32,
        ) -> Result<crate::memory::MemoryPull> {
            Err(CoreError::Offline)
        }

        #[cfg(feature = "checkin")]
        fn push_checkin(&self, _: &str, _: &crate::checkin::CheckinPush) -> Result<i64> {
            Err(CoreError::Offline)
        }

        #[cfg(feature = "checkin")]
        fn fetch_checkins(
            &self,
            _: &str,
            _: u32,
            _: &[String],
        ) -> Result<(
            Vec<crate::checkin::ServerCheckin>,
            Vec<crate::checkin::ServerCheckinState>,
        )> {
            Err(CoreError::Offline)
        }
    }

    fn hosted_core_with_server(hosted: std::sync::Arc<Mutex<HostedServer>>) -> LibraryCore {
        let fake = AuthFake {
            hosted,
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        core.library_register_device("Ada’s hosted laptop").unwrap();
        core
    }

    fn hosted_sync_core() -> (LibraryCore, std::sync::Arc<Mutex<HostedServer>>) {
        let hosted = std::sync::Arc::new(Mutex::new(HostedServer::default()));
        let core = hosted_core_with_server(hosted.clone());
        (core, hosted)
    }

    fn sealed_collection(core: &LibraryCore, id: &str, name: &str, updated_at: &str) -> String {
        let record = crate::shelf_record::CollRecord {
            v: 1,
            id: id.into(),
            name: name.into(),
            created_at: "2026-12-18T00:00:00Z".into(),
            updated_at: updated_at.into(),
        };
        let plain = crate::shelf_record::record_json(&record).unwrap();
        let sealed = crate::shelf_seal::seal(
            &core.borrow().library_key().unwrap(),
            "shelf@own coll",
            &plain,
        )
        .unwrap();
        base64(&sealed)
    }

    fn insert_remote_collection(
        core: &LibraryCore,
        hosted: &Mutex<HostedServer>,
        id: &str,
        name: &str,
        updated_at: &str,
        tombstoned: bool,
    ) -> u64 {
        let ciphertext = sealed_collection(core, id, name, updated_at);
        let mut server = lock(hosted);
        server.revision += 1;
        let revision = server.revision;
        server.rows.insert(
            id.into(),
            HostedRow {
                kind: "collection".into(),
                ciphertext,
                tombstoned,
                revision,
            },
        );
        revision
    }

    fn hosted_shelf_row_count(core: &LibraryCore) -> i64 {
        core.borrow()
            .db()
            .conn
            .query_row("SELECT count(*) FROM shelf_items", [], |row| row.get(0))
            .unwrap()
    }

    #[test]
    fn hosted_usage_reads_the_server_gauge_and_renews_an_expired_token() {
        let (core, hosted) = hosted_sync_core();
        {
            let mut server = lock(&hosted);
            server.usage_stored_bytes = 12_345;
            server.usage_metadata_bytes = 678;
            server.usage_signed_out = 1;
        }

        let usage = core.library_hosted_usage().unwrap();

        assert_eq!(usage.allowance_bytes, 5_000_000_000);
        assert_eq!(usage.stored_bytes, 12_345);
        assert_eq!(usage.metadata_bytes, 678);
        assert_eq!(usage.updated_at, "2026-12-19T00:00:00Z");
        assert_eq!(lock(&hosted).usage_calls, ["access", "renewed"]);
    }

    #[test]
    fn hosted_signed_in_unregistered_erasure_wipes_the_device_vault() {
        let hosted = std::sync::Arc::new(Mutex::new(HostedServer::default()));
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(AuthFake {
                hosted: hosted.clone(),
                ..AuthFake::default()
            }),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let (_item, _files) = keep(&core, "erase.txt", b"erase me");
        lock(&hosted).erasure_finished = true;

        core.library_erase_account().unwrap();

        assert_eq!(hosted_shelf_row_count(&core), 0);
        assert_eq!(core.signed_in_email().unwrap(), None);
        assert_eq!(lock(&hosted).erasure_calls.len(), 1);
    }

    #[test]
    fn hosted_finished_erasure_wipes_the_device_vault() {
        let (core, hosted) = hosted_sync_core();
        let (item, _files) = keep(&core, "erase.txt", b"erase me");
        lock(&hosted).erasure_finished = true;
        core.shelf_pieces(&item.id).unwrap();
        assert!(!lock(&core.borrow().shelf_state().manifests).is_empty());
        let before = core.shelf_recovery_code().unwrap();

        core.library_erase_account().unwrap();

        assert!(lock(&core.borrow().shelf_state().manifests).is_empty());
        assert_ne!(core.shelf_recovery_code().unwrap(), before);

        assert_eq!(hosted_shelf_row_count(&core), 0);
        assert_eq!(core.signed_in_email().unwrap(), None);
        assert!(core.library_device_registration().unwrap().is_none());
        let calls = &lock(&hosted).erasure_calls;
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].0, "access");
        Uuid::parse_str(&calls[0].1).unwrap();
    }

    #[cfg(feature = "shelf_own")]
    struct ErasureS3;

    #[cfg(feature = "shelf_own")]
    impl crate::shelf_s3::S3 for ErasureS3 {
        fn put(&self, _key: &str, _bytes: &[u8]) -> Result<()> {
            Err(CoreError::Offline)
        }

        fn get(&self, _key: &str, _from: Option<u64>) -> Result<Vec<u8>> {
            Err(CoreError::Offline)
        }

        fn check(&self) -> Result<()> {
            Err(CoreError::Offline)
        }

        fn list(&self, _prefix: &str) -> Result<Vec<String>> {
            Err(CoreError::Offline)
        }

        fn delete(&self, _key: &str) -> Result<()> {
            Err(CoreError::Offline)
        }
    }

    #[test]
    fn hosted_finished_erasure_clears_waiting_secret_and_own_client() {
        let hosted = std::sync::Arc::new(Mutex::new(HostedServer::default()));
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(AuthFake {
                hosted: hosted.clone(),
                ..AuthFake::default()
            }),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        core.shelf_transfer_begin().unwrap();
        core.library_register_device("Ada’s hosted laptop").unwrap();
        #[cfg(feature = "shelf_own")]
        core.borrow().set_own_s3(std::sync::Arc::new(ErasureS3));
        lock(&hosted).erasure_finished = true;
        assert!(lock(&core.borrow().shelf_state().transfer).is_some());
        #[cfg(feature = "shelf_own")]
        assert!(lock(&core.borrow().shelf_state().own_s3).is_some());

        core.library_erase_account().unwrap();

        assert!(lock(&core.borrow().shelf_state().transfer).is_none());
        #[cfg(feature = "shelf_own")]
        assert!(lock(&core.borrow().shelf_state().own_s3).is_none());
    }

    #[test]
    fn hosted_pending_erasure_wipes_without_claiming_success() {
        let (core, _hosted) = hosted_sync_core();
        let (_item, _files) = keep(&core, "pending.txt", b"pending erasure");

        let before = core.shelf_recovery_code().unwrap();
        let err = core.library_erase_account().unwrap_err();

        assert!(
            matches!(err, CoreError::Rejected(error_code) if error_code == "delete_incomplete")
        );
        assert_ne!(core.shelf_recovery_code().unwrap(), before);
        assert_eq!(hosted_shelf_row_count(&core), 0);
        assert_eq!(core.signed_in_email().unwrap(), None);
    }

    #[test]
    fn hosted_postcommit_erasure_failure_wipes_without_claiming_success() {
        let (core, hosted) = hosted_sync_core();
        let (_item, _files) = keep(&core, "failure.txt", b"failure erasure");
        lock(&hosted).erasure_incomplete_failures = 1;

        let err = core.library_erase_account().unwrap_err();

        assert!(
            matches!(err, CoreError::Rejected(error_code) if error_code == "delete_incomplete")
        );
        assert_eq!(hosted_shelf_row_count(&core), 0);
        assert_eq!(core.signed_in_email().unwrap(), None);
    }

    #[test]
    fn hosted_erasure_refuses_an_open_import_before_any_network_effect() {
        let (core, hosted) = hosted_sync_core();
        let import = core.shelf_import_begin("open.txt", 4, b"open").unwrap();

        let err = core.library_erase_account().unwrap_err();

        assert!(matches!(err, CoreError::InvalidShelf(error_code) if error_code == "busy"));
        assert_eq!(lock(&hosted).erasure_calls.len(), 0);
        core.shelf_import_cancel(&import.id);
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("ada@maple.ca")
        );
    }

    #[test]
    fn hosted_precommit_erasure_refusal_forgets_nothing() {
        let (core, hosted) = hosted_sync_core();
        let (_item, _files) = keep(&core, "keep.txt", b"keep erasure");
        lock(&hosted).erasure_precommit_refusals = 1;

        let err = core.library_erase_account().unwrap_err();

        assert!(matches!(err, CoreError::Rejected(error_code) if error_code == "rate_limited"));
        assert_eq!(hosted_shelf_row_count(&core), 1);
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("ada@maple.ca")
        );
    }

    #[test]
    fn hosted_uncertain_erasure_retries_the_same_operation_before_wiping() {
        let (core, hosted) = hosted_sync_core();
        let (_item, _files) = keep(&core, "retry.txt", b"retry erasure");
        {
            let mut server = lock(&hosted);
            server.erasure_offline_after_apply = 1;
            server.erasure_finished = true;
        }

        assert!(matches!(
            core.library_erase_account().unwrap_err(),
            CoreError::Offline
        ));
        assert_eq!(hosted_shelf_row_count(&core), 1);
        core.library_erase_account().unwrap();
        assert_eq!(hosted_shelf_row_count(&core), 0);
        let calls = &lock(&hosted).erasure_calls;
        assert_eq!(calls.len(), 2);
        assert_eq!(calls[0].1, calls[1].1);
    }

    #[test]
    fn hosted_erasure_retry_uses_its_operation_receipt_when_the_session_is_gone() {
        let (core, hosted) = hosted_sync_core();
        {
            let mut server = lock(&hosted);
            server.erasure_offline_after_apply = 1;
            server.erasure_finished = true;
        }
        assert!(matches!(
            core.library_erase_account().unwrap_err(),
            CoreError::Offline
        ));
        let mut session = crate::api::load_session(&core.borrow().db())
            .unwrap()
            .unwrap();
        session.expires_at = OffsetDateTime::now_utc().unix_timestamp() - 1;
        crate::api::save_test_session(&core.borrow().db(), &session).unwrap();
        lock(&hosted).refresh_signed_out = true;

        core.library_erase_account().unwrap();

        let calls = &lock(&hosted).erasure_calls;
        assert_eq!(calls.len(), 2);
        assert_eq!(calls[0].0, "access");
        assert_eq!(calls[1].0, "");
        assert_eq!(calls[0].1, calls[1].1);
        assert_eq!(hosted_shelf_row_count(&core), 0);
    }

    #[test]
    fn hosted_item_mutations_mark_sync_state_atomically() {
        let core = library();
        let (item, _) = keep(&core, "note.txt", b"hosted dirty state");
        let count: i64 = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT count(*) FROM shelf_hosted_items", [], |r| r.get(0))
            .unwrap();
        assert_eq!(count, 0);

        core.shelf_set_place(&item.id, "synced").unwrap();
        let first: (i64, i64, String) = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT dirty, deleted, local_stamp FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .unwrap();
        assert_eq!((first.0, first.1), (1, 0));

        core.shelf_update(
            &item.id,
            dutiva_types::shelf::ShelfEdit {
                title: "Renamed".into(),
                tags: Vec::new(),
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();
        let second: String = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT local_stamp FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |r| r.get(0),
            )
            .unwrap();
        assert!(second >= first.2);

        let coll = core.shelf_save_collection(None, "Hosted").unwrap();
        core.shelf_set_in_collection(&item.id, &coll.id, true)
            .unwrap();
        core.shelf_set_left_off(&item.id, "chapter:1", 0.5).unwrap();
        core.shelf_delete(&item.id).unwrap();
        let soft: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT deleted FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(soft, 0, "Recently deleted remains an item-record upsert");

        core.shelf_set_place(&item.id, "device").unwrap();
        let departed: (i64, i64) = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT dirty, deleted FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(departed, (1, 1));

        core.shelf_delete_forever(&item.id).unwrap();
        let erased: (i64, i64) = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT dirty, deleted FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(erased, (1, 2));
    }

    #[test]
    fn hosted_collection_uncertain_write_is_reconciled_from_feed() {
        let (core, hosted) = hosted_sync_core();
        let collection = core.shelf_save_collection(None, "Letters").unwrap();
        lock(&hosted).offline_after_apply = 1;

        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Offline)
        ));
        let first = lock(&hosted).write_calls.clone();
        assert_eq!(first.len(), 1);

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed, sync.conflicts), (1, 0, 0));
        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].target_id, collection.id);
        assert_eq!(calls[0].write_kind, "upsert");

        let borrowed = core.borrow();
        let db = borrowed.db();
        let (dirty, revision): (i64, i64) = db
            .conn
            .query_row(
                "SELECT dirty, server_revision FROM shelf_hosted_collections WHERE id = ?1",
                [&collection.id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(dirty, 0);
        assert_eq!(revision, 1);
    }

    #[test]
    fn hosted_collection_exact_write_survives_losing_an_unflushed_envelope() {
        let (core, hosted) = hosted_sync_core();
        let collection = core.shelf_save_collection(None, "Letters").unwrap();
        lock(&hosted).offline_after_apply = 1;
        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Offline)
        ));
        assert_eq!(lock(&hosted).write_calls.len(), 1);

        // Browser vault retention is asynchronous. Simulate a restart in which
        // the collection mutation survived but the just-prepared sync envelope
        // did not. Its row returning through the feed must reconcile as this
        // device's own applied write, not become a duplicate rebased operation.
        core.borrow()
            .db()
            .conn
            .execute(
                "UPDATE shelf_hosted_collections SET \
                   op_id = NULL, op_write_kind = NULL, op_base_revision = NULL, \
                   op_ciphertext = NULL, op_updated_at = NULL \
                 WHERE id = ?1",
                [&collection.id],
            )
            .unwrap();

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed), (1, 0));
        assert_eq!(lock(&hosted).write_calls.len(), 1);
        let dirty: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT dirty FROM shelf_hosted_collections WHERE id = ?1",
                [&collection.id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(dirty, 0);

        core.shelf_save_collection(Some(&collection.id), "Letters again")
            .unwrap();
        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);
        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 2);
        assert_ne!(calls[0].operation_id, calls[1].operation_id);
    }

    #[test]
    fn hosted_collection_lost_envelope_regenerates_byte_exact_before_apply() {
        let (core, hosted) = hosted_sync_core();
        let collection = core.shelf_save_collection(None, "Letters").unwrap();
        lock(&hosted).offline_before_apply = 1;
        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Offline)
        ));
        let first = lock(&hosted).write_calls.clone();
        assert_eq!(first.len(), 1);
        core.borrow()
            .db()
            .conn
            .execute(
                "UPDATE shelf_hosted_collections SET \
                   op_id = NULL, op_write_kind = NULL, op_base_revision = NULL, \
                   op_ciphertext = NULL, op_updated_at = NULL \
                 WHERE id = ?1",
                [&collection.id],
            )
            .unwrap();

        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);
        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 2);
        assert_eq!(calls[0], calls[1]);
    }

    #[test]
    fn hosted_collection_newer_mutation_survives_an_uncertain_older_write() {
        let (core, hosted) = hosted_sync_core();
        let collection = core.shelf_save_collection(None, "First name").unwrap();
        lock(&hosted).offline_after_apply = 1;
        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Offline)
        ));

        core.shelf_save_collection(Some(&collection.id), "Second name")
            .unwrap();
        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pushed, sync.conflicts), (2, 0));
        assert_eq!(core.shelf_collections().unwrap()[0].name, "Second name");

        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 3);
        assert_eq!(calls[0], calls[1]);
        assert_ne!(calls[1].operation_id, calls[2].operation_id);
        assert_eq!(calls[2].base_revision, Some(1));
        let server = lock(&hosted);
        let row = server.rows.get(&collection.id).unwrap();
        assert_eq!(row.revision, 2);
        assert!(!row.tombstoned);
    }

    #[test]
    fn hosted_collection_sync_renews_once_after_an_expired_session() {
        let (core, hosted) = hosted_sync_core();
        core.shelf_save_collection(None, "Letters").unwrap();
        lock(&hosted).signed_out_feeds = 1;

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pushed, sync.conflicts), (1, 0));
    }

    #[test]
    fn hosted_collection_pull_applies_remote_upsert_and_delete_idempotently() {
        let (core, hosted) = hosted_sync_core();
        let id = Uuid::new_v4().hyphenated().to_string();
        insert_remote_collection(
            &core,
            &hosted,
            &id,
            "Remote shelf",
            "2026-12-18T00:00:01Z",
            false,
        );

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed, sync.conflicts), (1, 0, 0));
        let collections = core.shelf_collections().unwrap();
        assert_eq!(collections.len(), 1);
        assert_eq!(collections[0].name, "Remote shelf");
        assert_eq!(core.library_sync_metadata().unwrap().pulled, 0);

        insert_remote_collection(
            &core,
            &hosted,
            &id,
            "Remote shelf",
            "2026-12-18T00:00:02Z",
            true,
        );
        let sync = core.library_sync_metadata().unwrap();
        assert_eq!(sync.pulled, 1);
        assert_eq!(core.shelf_collections().unwrap().len(), 0);
        assert_eq!(core.library_sync_metadata().unwrap().pulled, 0);
    }

    #[test]
    fn hosted_collection_conflict_rebases_with_a_new_operation() {
        let (core, hosted) = hosted_sync_core();
        let collection = core.shelf_save_collection(None, "Local name").unwrap();
        let concurrent =
            sealed_collection(&core, &collection.id, "Remote name", "2026-12-18T00:00:01Z");
        lock(&hosted).concurrent_write = Some((
            collection.id.clone(),
            "collection".into(),
            concurrent,
            false,
        ));

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed, sync.conflicts), (1, 1, 1));
        let collections = core.shelf_collections().unwrap();
        assert_eq!(collections.len(), 1);
        assert_eq!(collections[0].name, "Local name");

        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 2);
        assert_ne!(calls[0].operation_id, calls[1].operation_id);
        assert_eq!(calls[0].base_revision, None);
        assert_eq!(calls[1].base_revision, Some(1));
    }

    #[test]
    fn hosted_collection_sync_fails_closed_on_tampered_ciphertext_then_recovers() {
        let (core, hosted) = hosted_sync_core();
        let id = Uuid::new_v4().hyphenated().to_string();
        insert_remote_collection(
            &core,
            &hosted,
            &id,
            "Remote shelf",
            "2026-12-18T00:00:01Z",
            false,
        );
        let valid = {
            let mut server = lock(&hosted);
            let row = server.rows.get_mut(&id).unwrap();
            let mut bad = row.ciphertext.clone();
            let first = bad.remove(0);
            bad.insert(0, if first == 'A' { 'B' } else { 'A' });
            std::mem::replace(&mut row.ciphertext, bad)
        };

        assert_eq!(
            code(core.library_sync_metadata().unwrap_err()),
            "unreadable"
        );
        let cursor: i64 = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT cursor FROM shelf_hosted_cursor", [], |r| r.get(0))
            .unwrap();
        assert_eq!(cursor, 0);
        lock(&hosted).rows.get_mut(&id).unwrap().ciphertext = valid;
        assert_eq!(core.library_sync_metadata().unwrap().pulled, 1);
    }

    #[test]
    fn hosted_metadata_sync_fails_closed_on_a_malformed_item_feed_row() {
        let (core, hosted) = hosted_sync_core();
        let item = Uuid::new_v4().hyphenated().to_string();
        {
            let mut server = lock(&hosted);
            server.revision = 1;
            server.rows.insert(
                item,
                HostedRow {
                    kind: "item".into(),
                    ciphertext: "AAAA".into(),
                    tombstoned: false,
                    revision: 1,
                },
            );
        }

        assert_eq!(
            code(core.library_sync_metadata().unwrap_err()),
            "unreadable"
        );
        let cursor: i64 = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT cursor FROM shelf_hosted_cursor", [], |r| r.get(0))
            .unwrap();
        assert_eq!(cursor, 0);
    }

    #[test]
    fn hosted_collection_delete_cannot_cancel_a_prepared_uncertain_write() {
        let (core, hosted) = hosted_sync_core();
        let coll = core.shelf_save_collection(None, "Letters").unwrap();
        lock(&hosted).offline_before_apply = 1;
        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Offline)
        ));
        core.shelf_delete_collection(&coll.id).unwrap();

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pushed, sync.conflicts), (2, 0));
        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 3);
        assert_eq!(calls[0], calls[1]);
        assert_eq!(calls[1].write_kind, "upsert");
        assert_eq!(calls[2].write_kind, "delete");
    }

    #[test]
    fn hosted_collection_deleted_before_first_admission_sends_nothing() {
        let (core, hosted) = hosted_sync_core();
        let collection = core.shelf_save_collection(None, "Temporary").unwrap();
        core.shelf_delete_collection(&collection.id).unwrap();

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed, sync.conflicts), (0, 0, 0));
        assert_eq!(lock(&hosted).write_calls.len(), 0);
        let count: i64 = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT count(*) FROM shelf_hosted_collections", [], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(count, 0);
    }

    fn hosted_prepare_item(
        core: &LibraryCore,
    ) -> (ShelfItem, Files, crate::shelf::LibraryHostedUpload) {
        let (item, files) = keep(
            core,
            "hosted.txt",
            b"hosted ciphertext object upload test bytes",
        );
        core.shelf_set_place(&item.id, "synced").unwrap();
        let jobs = core.library_hosted_uploads().unwrap();
        assert_eq!(jobs.len(), 1);
        assert_eq!(jobs[0].item_id, item.id);
        let mut expected: Vec<String> = files
            .keys()
            .filter_map(|name| name.strip_suffix(".chunk").map(|_| name.clone()))
            .collect();
        expected.sort();
        assert_eq!(jobs[0].chunks, expected);
        assert_ne!(jobs[0].chunks.len(), 0);
        (item, files, jobs.into_iter().next().unwrap())
    }

    fn hosted_put_job(
        core: &LibraryCore,
        item: &ShelfItem,
        files: &Files,
        job: &crate::shelf::LibraryHostedUpload,
    ) {
        for name in &job.chunks {
            core.library_hosted_put(&item.id, name, &files[name], true)
                .unwrap();
        }
    }

    #[test]
    fn hosted_large_uploads_wait_for_metered_permission() {
        let (core, hosted) = hosted_sync_core();
        let (large, large_files) = keep(
            &core,
            "hosted-large.txt",
            b"hosted large upload network rule bytes",
        );
        core.borrow()
            .db()
            .conn
            .execute(
                "UPDATE shelf_items SET size = ?1 WHERE id = ?2",
                params![i64::try_from(LARGE_UPLOAD_BYTES + 1).unwrap(), large.id],
            )
            .unwrap();
        core.shelf_set_place(&large.id, "synced").unwrap();
        let jobs = core.library_hosted_uploads().unwrap();
        let first = jobs[0].chunks[0].clone();
        let before = {
            let server = lock(&hosted);
            (server.sign_calls, server.put_calls, server.complete_calls)
        };
        assert!(matches!(
            core.library_hosted_put(&large.id, &first, &large_files[&first], false),
            Err(CoreError::InvalidShelf(ref failure_code)) if failure_code == "large_upload_waits"
        ));
        let after = {
            let server = lock(&hosted);
            (server.sign_calls, server.put_calls, server.complete_calls)
        };
        assert_eq!(after, before);

        let (small, small_files) = keep(
            &core,
            "hosted-small.txt",
            b"hosted small upload network rule bytes",
        );
        core.shelf_set_place(&small.id, "synced").unwrap();
        let small_job = core
            .library_hosted_uploads()
            .unwrap()
            .into_iter()
            .find(|job| job.item_id == small.id)
            .unwrap();
        let small_first = small_job.chunks[0].clone();
        core.library_hosted_put(&small.id, &small_first, &small_files[&small_first], false)
            .unwrap();

        assert!(
            core.shelf_set_large_uploads_on_metered(true)
                .unwrap()
                .large_uploads_on_metered
        );
        let before_consent_put = lock(&hosted).put_calls;
        core.library_hosted_put(&large.id, &first, &large_files[&first], false)
            .unwrap();
        assert_eq!(lock(&hosted).put_calls, before_consent_put + 1);

        assert!(
            !core
                .shelf_set_large_uploads_on_metered(false)
                .unwrap()
                .large_uploads_on_metered
        );
        let (boundary, boundary_files) = keep(
            &core,
            "hosted-boundary.txt",
            b"hosted exact boundary network rule bytes",
        );
        core.borrow()
            .db()
            .conn
            .execute(
                "UPDATE shelf_items SET size = ?1 WHERE id = ?2",
                params![i64::try_from(LARGE_UPLOAD_BYTES).unwrap(), boundary.id],
            )
            .unwrap();
        core.shelf_set_place(&boundary.id, "synced").unwrap();
        let boundary_jobs = core
            .library_hosted_uploads()
            .unwrap()
            .into_iter()
            .find(|job| job.item_id == boundary.id)
            .unwrap();
        let boundary_first = boundary_jobs.chunks[0].clone();
        core.library_hosted_put(
            &boundary.id,
            &boundary_first,
            &boundary_files[&boundary_first],
            false,
        )
        .unwrap();
    }

    #[test]
    fn hosted_item_sync_waits_for_committed_objects_then_pushes_exact_metadata() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);

        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Server(ref refusal)) if refusal == "upload_incomplete"
        ));
        assert_eq!(lock(&hosted).write_calls.len(), 0);

        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed, sync.conflicts), (0, 1, 0));

        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].target_kind, "item");
        assert_eq!(calls[0].target_id, item.id);
        assert_eq!(calls[0].write_kind, "upsert");
        assert!(calls[0].manifest_id.is_some());
        let dirty: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT dirty FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(dirty, 0);
    }

    #[test]
    fn hosted_item_waiting_objects_does_not_block_an_independent_item() {
        let (core, hosted) = hosted_sync_core();
        let (waiting, _, _) = hosted_prepare_item(&core);
        let (ready, files) = keep(
            &core,
            "ready-independent.txt",
            b"ready independent hosted item bytes",
        );
        core.shelf_set_place(&ready.id, "synced").unwrap();
        let jobs = core.library_hosted_uploads().unwrap();
        assert_eq!(jobs.len(), 2);
        let ready_job = jobs
            .into_iter()
            .find(|job| job.item_id == ready.id)
            .unwrap();
        hosted_put_job(&core, &ready, &files, &ready_job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);

        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Server(ref refusal)) if refusal == "upload_incomplete"
        ));
        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].target_id, ready.id);
        let states: Vec<(String, i64)> = core
            .borrow()
            .db()
            .conn
            .prepare("SELECT id, dirty FROM shelf_hosted_items ORDER BY id")
            .unwrap()
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))
            .unwrap()
            .collect::<rusqlite::Result<Vec<_>>>()
            .unwrap();
        assert_eq!(states.len(), 2);
        assert_eq!(
            states
                .iter()
                .find(|(id, _)| id == &waiting.id)
                .map(|(_, dirty)| *dirty),
            Some(1)
        );
        assert_eq!(
            states
                .iter()
                .find(|(id, _)| id == &ready.id)
                .map(|(_, dirty)| *dirty),
            Some(0)
        );
    }

    #[test]
    fn hosted_pulled_live_item_without_cleanup_evidence_makes_no_cleanup_call() {
        let (first, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&first);
        hosted_put_job(&first, &item, &files, &job);
        assert_eq!(first.library_hosted_commit_uploads().unwrap(), 1);
        first.library_sync_metadata().unwrap();
        assert_eq!(lock(&hosted).delete_item_calls.len(), 0);

        let second = hosted_core_with_server(hosted.clone());
        assert_eq!(second.library_sync_metadata().unwrap().pulled, 1);
        assert_eq!(
            lock(&hosted).cleanup_status_calls,
            vec![vec![item.id.clone()]]
        );
        assert_eq!(lock(&hosted).delete_item_calls.len(), 0);
    }

    #[test]
    fn hosted_pulled_live_item_with_cleanup_evidence_calls_cleanup() {
        let (first, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&first);
        hosted_put_job(&first, &item, &files, &job);
        assert_eq!(first.library_hosted_commit_uploads().unwrap(), 1);
        first.library_sync_metadata().unwrap();

        lock(&hosted).delete_item_pending.insert(item.id.clone(), 1);
        let second = hosted_core_with_server(hosted.clone());
        assert_eq!(second.library_sync_metadata().unwrap().pulled, 1);
        assert_eq!(
            lock(&hosted).cleanup_status_calls,
            vec![vec![item.id.clone()]]
        );
        assert_eq!(lock(&hosted).delete_item_calls, vec![item.id.clone()]);
        let done: i64 = second
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT object_cleanup_done FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(done, 1);
    }

    #[test]
    fn hosted_live_item_cleanup_completion_keeps_upload_evidence() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);

        core.library_sync_metadata().unwrap();
        assert_eq!(lock(&hosted).delete_item_calls.len(), 0);
        core.borrow()
            .db()
            .conn
            .execute(
                "UPDATE shelf_hosted_items SET object_cleanup_done = 0 WHERE id = ?1",
                [&item.id],
            )
            .unwrap();

        lock(&hosted).delete_item_pending.insert(item.id.clone(), 1);
        core.library_sync_metadata().unwrap();
        assert_eq!(lock(&hosted).delete_item_calls, vec![item.id.clone()]);
        let state: (i64, i64) = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT object_cleanup_done,                   (SELECT count(*) FROM shelf_hosted_uploads WHERE item_id = ?1)                   FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(state, (1, 1));

        core.library_sync_metadata().unwrap();
        assert_eq!(lock(&hosted).delete_item_calls.len(), 1);
    }

    #[test]
    fn hosted_item_remove_after_committed_objects_still_leaves_cleanup_evidence() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        core.shelf_set_place(&item.id, "device").unwrap();

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!(sync.pushed, 1);
        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].target_kind, "item");
        assert_eq!(calls[0].write_kind, "delete");
        assert_eq!(lock(&hosted).delete_item_calls, vec![item.id.clone()]);
    }

    #[test]
    fn hosted_item_object_cleanup_retries_until_server_reports_item_complete() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        core.shelf_set_place(&item.id, "device").unwrap();
        lock(&hosted).delete_item_pending.insert(item.id.clone(), 2);

        core.library_sync_metadata().unwrap();
        let state: (i64, usize) = (
            core.borrow()
                .db()
                .conn
                .query_row(
                    "SELECT object_cleanup_done FROM shelf_hosted_items WHERE id = ?1",
                    [&item.id],
                    |r| r.get(0),
                )
                .unwrap(),
            lock(&hosted).delete_item_calls.len(),
        );
        assert_eq!(state, (0, 1));

        core.library_sync_metadata().unwrap();
        let done: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT object_cleanup_done FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(done, 1);
        assert_eq!(lock(&hosted).delete_item_calls.len(), 2);

        core.library_sync_metadata().unwrap();
        assert_eq!(lock(&hosted).delete_item_calls.len(), 2);
    }

    #[test]
    fn hosted_item_return_after_cleanup_uses_a_fresh_upload_and_reopens_cleanup() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        core.library_sync_metadata().unwrap();

        core.shelf_set_place(&item.id, "device").unwrap();
        core.library_sync_metadata().unwrap();
        assert_eq!(lock(&hosted).delete_item_calls.len(), 1);
        let missing_uploads: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT count(*) FROM shelf_hosted_uploads WHERE item_id = ?1",
                [&item.id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(missing_uploads, 0);

        core.shelf_set_place(&item.id, "synced").unwrap();
        let jobs = core.library_hosted_uploads().unwrap();
        assert_eq!(jobs.len(), 1);
        hosted_put_job(&core, &item, &files, &jobs[0]);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        core.library_sync_metadata().unwrap();
        let done: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT object_cleanup_done FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(done, 1);
        assert_eq!(lock(&hosted).delete_item_calls.len(), 1);

        core.shelf_set_place(&item.id, "device").unwrap();
        core.library_sync_metadata().unwrap();
        assert_eq!(lock(&hosted).delete_item_calls.len(), 2);
    }

    #[test]
    fn hosted_item_uncertain_write_is_reconciled_from_feed() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        lock(&hosted).offline_after_apply = 1;

        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Offline)
        ));
        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed), (1, 0));
        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 1);
    }

    #[test]
    fn hosted_item_exact_write_survives_losing_an_unflushed_envelope() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        lock(&hosted).offline_after_apply = 1;
        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Offline)
        ));
        assert_eq!(lock(&hosted).write_calls.len(), 1);

        // The item mutation and committed manifest survived this simulated
        // browser restart, but the sync envelope prepared just before network
        // use did not. Its row returning through the feed must reconcile as
        // this device's own applied write, not become a duplicate rebased operation.
        core.borrow()
            .db()
            .conn
            .execute(
                "UPDATE shelf_hosted_items SET \
                   op_id = NULL, op_write_kind = NULL, op_base_revision = NULL, \
                   op_ciphertext = NULL, op_updated_at = NULL, op_manifest_id = NULL \
                 WHERE id = ?1",
                [&item.id],
            )
            .unwrap();

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed), (1, 0));
        assert_eq!(lock(&hosted).write_calls.len(), 1);
        let dirty: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT dirty FROM shelf_hosted_items WHERE id = ?1",
                [&item.id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(dirty, 0);

        core.shelf_update(
            &item.id,
            dutiva_types::shelf::ShelfEdit {
                title: "Edited after reconciliation".into(),
                tags: Vec::new(),
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();
        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);
        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 2);
        assert_ne!(calls[0].operation_id, calls[1].operation_id);
    }

    #[test]
    fn hosted_item_lost_envelope_regenerates_byte_exact_before_apply() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        lock(&hosted).offline_before_apply = 1;
        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Offline)
        ));
        let first = lock(&hosted).write_calls.clone();
        assert_eq!(first.len(), 1);
        core.borrow()
            .db()
            .conn
            .execute(
                "UPDATE shelf_hosted_items SET \
                   op_id = NULL, op_write_kind = NULL, op_base_revision = NULL, \
                   op_ciphertext = NULL, op_updated_at = NULL, op_manifest_id = NULL \
                 WHERE id = ?1",
                [&item.id],
            )
            .unwrap();

        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);
        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 2);
        assert_eq!(calls[0], calls[1]);
    }

    fn push_one_hosted_item(
        core: &LibraryCore,
        hosted: &Mutex<HostedServer>,
    ) -> (ShelfItem, crate::remote::LibraryHostedWrite) {
        let (item, files, job) = hosted_prepare_item(core);
        hosted_put_job(core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);
        let write = lock(hosted)
            .write_calls
            .iter()
            .find(|write| write.target_kind == "item")
            .cloned()
            .unwrap();
        (item, write)
    }

    fn insert_hosted_write_row(
        hosted: &Mutex<HostedServer>,
        write: &crate::remote::LibraryHostedWrite,
    ) {
        let mut server = lock(hosted);
        server.revision += 1;
        let revision = server.revision;
        server.rows.insert(
            write.target_id.clone(),
            HostedRow {
                kind: write.target_kind.clone(),
                ciphertext: write.ciphertext_base64.clone(),
                tombstoned: write.write_kind == "delete",
                revision,
            },
        );
    }

    #[test]
    fn hosted_complete_present_is_false_until_the_server_ledgers_the_chunk() {
        let (core, _hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        let name = job.chunks[0].clone();

        assert!(
            !core
                .library_hosted_complete_present(&item.id, &name)
                .unwrap()
        );
        core.library_hosted_put(&item.id, &name, &files[&name], true)
            .unwrap();
        assert!(
            core.library_hosted_complete_present(&item.id, &name)
                .unwrap()
        );
    }

    #[test]
    fn hosted_item_pull_applies_a_sealed_record_without_object_bytes() {
        let hosted = std::sync::Arc::new(Mutex::new(HostedServer::default()));
        let first = hosted_core_with_server(hosted.clone());
        let (item, _write) = push_one_hosted_item(&first, &hosted);
        let second = hosted_core_with_server(hosted.clone());

        let sync = second.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed, sync.conflicts), (1, 0, 0));
        let pulled = second.shelf_item(&item.id).unwrap().unwrap();
        assert_eq!(pulled.place, "synced");
        assert_eq!(pulled.title, item.title);
        let chunk_state: (i64, i64) = second
            .borrow()
            .db()
            .conn
            .query_row("SELECT count(*), sum(remote) FROM shelf_chunks", [], |r| {
                Ok((r.get(0)?, r.get(1)?))
            })
            .unwrap();
        assert!(chunk_state.0 > 0);
        assert_eq!(chunk_state.0, chunk_state.1);

        // Clean pulled metadata already has server-committed ciphertext, so
        // receiving it must not create a duplicate upload session at all.
        assert_eq!(second.library_hosted_uploads().unwrap(), Vec::new());

        // When this device later changes the record, however, its metadata
        // write needs a committed manifest it may name. The byte-less
        // completion path uses the server ledger for ciphertext another device
        // already uploaded, without downloading or reuploading those bytes.
        second
            .shelf_update(
                &item.id,
                dutiva_types::shelf::ShelfEdit {
                    title: "Edited on the receiving device".into(),
                    tags: Vec::new(),
                    notes: String::new(),
                    author: None,
                },
            )
            .unwrap();
        let jobs = second.library_hosted_uploads().unwrap();
        assert_eq!(jobs.len(), 1);
        assert_ne!(jobs[0].chunks.len(), 0);
        let puts_before = lock(&hosted).put_calls;
        for name in &jobs[0].chunks {
            assert!(
                second
                    .library_hosted_complete_present(&item.id, name)
                    .unwrap()
            );
        }
        assert_eq!(second.library_hosted_commit_uploads().unwrap(), 1);
        assert_eq!(second.library_hosted_uploads().unwrap(), Vec::new());
        assert_eq!(lock(&hosted).put_calls, puts_before);
        assert_eq!(second.library_sync_metadata().unwrap().pushed, 1);
    }

    #[test]
    fn hosted_item_pull_preserves_a_valid_local_chunk_generation_length() {
        let plain = vec![b'x'; 150_000];
        let (first, first_hosted) = hosted_sync_core();
        let (first_item, first_files) = keep(&first, "same.bin", &plain);
        first.shelf_set_place(&first_item.id, "synced").unwrap();
        let jobs = first.library_hosted_uploads().unwrap();
        hosted_put_job(&first, &first_item, &first_files, &jobs[0]);
        assert_eq!(first.library_hosted_commit_uploads().unwrap(), 1);
        assert_eq!(first.library_sync_metadata().unwrap().pushed, 1);
        let write = lock(&first_hosted)
            .write_calls
            .iter()
            .find(|write| write.target_kind == "item")
            .cloned()
            .unwrap();

        let (second, second_hosted) = hosted_sync_core();
        let (_, second_files) = keep(&second, "same.bin", &plain);
        let name = second_files
            .keys()
            .find(|name| name.strip_suffix(".chunk").is_some())
            .cloned()
            .unwrap();
        let rewritten = second
            .shelf_recompact_chunk(&name, &second_files[&name])
            .unwrap()
            .expect("the compressible fixture must have a smaller generation");
        assert_ne!(rewritten.bytes.len(), second_files[&name].len());
        second.shelf_recompact_kept(&name).unwrap();
        let chunk_bytes = unhex(name.strip_suffix(".chunk").unwrap()).unwrap();
        let local_len: i64 = second
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT sealed_len FROM shelf_chunks WHERE id = ?1",
                [&chunk_bytes[..]],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(local_len, i64::try_from(rewritten.bytes.len()).unwrap());

        insert_hosted_write_row(&second_hosted, &write);
        assert_eq!(second.library_sync_metadata().unwrap().pulled, 1);
        let after: i64 = second
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT sealed_len FROM shelf_chunks WHERE id = ?1",
                [&chunk_bytes[..]],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(after, local_len);
    }

    #[test]
    fn hosted_item_remove_moves_other_devices_back_to_device() {
        let (first, first_hosted) = hosted_sync_core();
        let (item, upsert) = push_one_hosted_item(&first, &first_hosted);
        let (second, second_hosted) = hosted_sync_core();
        insert_hosted_write_row(&second_hosted, &upsert);
        assert_eq!(second.library_sync_metadata().unwrap().pulled, 1);

        first.shelf_set_place(&item.id, "device").unwrap();
        assert_eq!(first.library_sync_metadata().unwrap().pushed, 1);
        let delete = lock(&first_hosted).write_calls.last().cloned().unwrap();
        assert_eq!(delete.write_kind, "delete");
        insert_hosted_write_row(&second_hosted, &delete);

        assert_eq!(second.library_sync_metadata().unwrap().pulled, 1);
        let moved = second.shelf_item(&item.id).unwrap().unwrap();
        assert_eq!(moved.place, "device");
    }

    #[test]
    fn hosted_item_device_copy_edits_do_not_silently_resync_after_removal() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);
        core.shelf_set_place(&item.id, "device").unwrap();
        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);

        core.shelf_update(
            &item.id,
            dutiva_types::shelf::ShelfEdit {
                title: "Device-only edit".into(),
                tags: Vec::new(),
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();
        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed), (0, 0));

        core.shelf_set_place(&item.id, "synced").unwrap();
        let jobs = core.library_hosted_uploads().unwrap();
        assert_eq!(jobs.len(), 1);
        hosted_put_job(&core, &item, &files, &jobs[0]);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);
        let write = lock(&hosted).write_calls.last().cloned().unwrap();
        assert_eq!(write.write_kind, "upsert");
    }

    #[test]
    fn hosted_item_erase_removes_the_record_on_other_devices() {
        let (first, first_hosted) = hosted_sync_core();
        let (item, upsert) = push_one_hosted_item(&first, &first_hosted);
        let (second, second_hosted) = hosted_sync_core();
        insert_hosted_write_row(&second_hosted, &upsert);
        assert_eq!(second.library_sync_metadata().unwrap().pulled, 1);

        first.shelf_delete(&item.id).unwrap();
        first.shelf_delete_forever(&item.id).unwrap();
        assert_eq!(first.library_sync_metadata().unwrap().pushed, 1);
        let delete = lock(&first_hosted).write_calls.last().cloned().unwrap();
        assert_eq!(delete.write_kind, "delete");
        insert_hosted_write_row(&second_hosted, &delete);

        assert_eq!(second.library_sync_metadata().unwrap().pulled, 1);
        assert!(second.shelf_item(&item.id).unwrap().is_none());
    }

    #[test]
    fn hosted_metadata_push_orders_collections_before_dependent_items() {
        let (core, hosted) = hosted_sync_core();
        let collection = core.shelf_save_collection(None, "Hosted shelf").unwrap();
        let (item, files, job) = hosted_prepare_item(&core);
        core.shelf_set_in_collection(&item.id, &collection.id, true)
            .unwrap();
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!(sync.pushed, 2);
        let kinds: Vec<String> = lock(&hosted)
            .write_calls
            .iter()
            .map(|write| write.target_kind.clone())
            .collect();
        assert_eq!(kinds, ["collection", "item"]);

        let item_write = lock(&hosted)
            .write_calls
            .iter()
            .find(|write| write.target_kind == "item")
            .cloned()
            .unwrap();
        let collection_write = lock(&hosted)
            .write_calls
            .iter()
            .find(|write| write.target_kind == "collection")
            .cloned()
            .unwrap();
        let (second, second_hosted) = hosted_sync_core();
        insert_hosted_write_row(&second_hosted, &collection_write);
        insert_hosted_write_row(&second_hosted, &item_write);
        assert_eq!(second.library_sync_metadata().unwrap().pulled, 2);
        let members: i64 = second
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT count(*) FROM shelf_members WHERE collection_id = ?1 AND item_id = ?2",
                [&collection.id, &item.id],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(members, 1);
    }

    #[test]
    fn hosted_item_conflict_rebases_with_a_new_operation() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        core.shelf_update(
            &item.id,
            dutiva_types::shelf::ShelfEdit {
                title: "Local item".into(),
                tags: Vec::new(),
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        let mut record = core.borrow().item_record(&item.id).unwrap();
        record.title = "Remote item".into();
        let plain = crate::shelf_record::record_json(&record).unwrap();
        let sealed = crate::shelf_seal::seal(
            &core.borrow().library_key().unwrap(),
            "shelf@own item",
            &plain,
        )
        .unwrap();
        lock(&hosted).concurrent_write =
            Some((item.id.clone(), "item".into(), base64(&sealed), false));

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!((sync.pulled, sync.pushed, sync.conflicts), (1, 1, 1));
        let calls: Vec<crate::remote::LibraryHostedWrite> = lock(&hosted)
            .write_calls
            .iter()
            .filter(|write| write.target_kind == "item")
            .cloned()
            .collect();
        assert_eq!(calls.len(), 2);
        assert_ne!(calls[0].operation_id, calls[1].operation_id);
        assert_eq!(calls[0].base_revision, None);
        assert_eq!(calls[1].base_revision, Some(1));
        assert_eq!(
            core.shelf_item(&item.id).unwrap().unwrap().title,
            "Local item"
        );
    }

    #[test]
    fn hosted_item_newer_mutation_survives_an_uncertain_older_write() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        lock(&hosted).offline_after_apply = 1;
        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Offline)
        ));

        core.shelf_update(
            &item.id,
            dutiva_types::shelf::ShelfEdit {
                title: "Newer local title".into(),
                tags: Vec::new(),
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();
        let sync = core.library_sync_metadata().unwrap();
        assert_eq!(sync.pushed, 2);
        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 3);
        assert_eq!(calls[0].operation_id, calls[1].operation_id);
        assert_eq!(calls[0].ciphertext_base64, calls[1].ciphertext_base64);
        assert_ne!(calls[1].operation_id, calls[2].operation_id);
        assert_ne!(calls[1].ciphertext_base64, calls[2].ciphertext_base64);
    }

    #[test]
    fn hosted_item_recently_deleted_is_an_item_record_upsert() {
        let (first, first_hosted) = hosted_sync_core();
        let (item, upsert) = push_one_hosted_item(&first, &first_hosted);
        let (second, second_hosted) = hosted_sync_core();
        insert_hosted_write_row(&second_hosted, &upsert);
        assert_eq!(second.library_sync_metadata().unwrap().pulled, 1);

        first.shelf_delete(&item.id).unwrap();
        assert_eq!(first.library_sync_metadata().unwrap().pushed, 1);
        let write = lock(&first_hosted).write_calls.last().cloned().unwrap();
        assert_eq!(write.write_kind, "upsert");
        insert_hosted_write_row(&second_hosted, &write);
        assert_eq!(second.library_sync_metadata().unwrap().pulled, 1);
        let pulled = second.shelf_item(&item.id).unwrap().unwrap();
        assert!(pulled.deleted_at.is_some());
        assert_eq!(pulled.place, "synced");

        first.shelf_restore(&item.id).unwrap();
        assert_eq!(first.library_sync_metadata().unwrap().pushed, 1);
        let restore = lock(&first_hosted).write_calls.last().cloned().unwrap();
        assert_eq!(restore.write_kind, "upsert");
    }

    #[test]
    fn hosted_item_rejected_stale_manifest_rotates_for_object_reupload() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        let (stale_manifest, first_operation): (String, String) = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT manifest_id, operation_id FROM shelf_hosted_uploads",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        lock(&hosted).uploads.remove(&stale_manifest);

        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Rejected(ref refusal)) if refusal == "upload_incomplete"
        ));
        let (rotated_operation, manifest, committed, commit_started): (
            String,
            Option<String>,
            i64,
            i64,
        ) = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT operation_id, manifest_id, committed, commit_started FROM shelf_hosted_uploads",
                [],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
            )
            .unwrap();
        assert_ne!(rotated_operation, first_operation);
        assert!(manifest.is_none());
        assert_eq!(committed, 0);
        assert_eq!(commit_started, 0);

        let jobs = core.library_hosted_uploads().unwrap();
        assert_eq!(jobs.len(), 1);
        hosted_put_job(&core, &item, &files, &jobs[0]);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        assert_eq!(core.library_sync_metadata().unwrap().pushed, 1);
        let (second_operation, second_manifest): (String, String) = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT operation_id, manifest_id FROM shelf_hosted_uploads",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(rotated_operation, second_operation);
        assert_ne!(stale_manifest, second_manifest);
    }

    #[test]
    fn hosted_item_recently_deleted_still_completes_its_first_object_upload() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        core.shelf_delete(&item.id).unwrap();

        assert_eq!(core.library_hosted_uploads().unwrap()[0].chunks, job.chunks);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        let sync = core.library_sync_metadata().unwrap();
        assert_eq!(sync.pushed, 1);
        let write = lock(&hosted).write_calls.last().cloned().unwrap();
        assert_eq!(write.write_kind, "upsert");
    }

    #[test]
    fn hosted_collection_delete_marks_member_items_for_metadata_resync() {
        let (core, hosted) = hosted_sync_core();
        let collection = core.shelf_save_collection(None, "Temporary shelf").unwrap();
        let (item, files, job) = hosted_prepare_item(&core);
        core.shelf_set_in_collection(&item.id, &collection.id, true)
            .unwrap();
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        assert_eq!(core.library_sync_metadata().unwrap().pushed, 2);

        core.shelf_delete_collection(&collection.id).unwrap();
        let sync = core.library_sync_metadata().unwrap();
        assert_eq!(sync.pushed, 2);
        let writes = lock(&hosted).write_calls.clone();
        let delete_at = writes
            .iter()
            .position(|write| write.target_kind == "collection" && write.write_kind == "delete")
            .unwrap();
        let item_at = writes
            .iter()
            .position(|write| {
                write.target_kind == "item"
                    && write.write_kind == "upsert"
                    && write.operation_id != writes[1].operation_id
            })
            .unwrap();
        assert!(delete_at < item_at);
        let item_write = &writes[item_at];
        let sealed = unbase64(&item_write.ciphertext_base64).unwrap();
        let plain = crate::shelf_seal::open(
            &core.borrow().library_key().unwrap(),
            "shelf@own item",
            &sealed,
        )
        .unwrap();
        let plain = crate::shelf_record::record_opened(&plain).unwrap();
        let record: crate::shelf_record::ItemRecord = serde_json::from_slice(&plain).unwrap();
        assert_eq!(record.colls, Vec::<String>::new());
    }

    #[test]
    fn hosted_item_erase_cannot_silently_overwrite_a_dirty_replica() {
        let (first, first_hosted) = hosted_sync_core();
        let (item, upsert) = push_one_hosted_item(&first, &first_hosted);
        let (second, second_hosted) = hosted_sync_core();
        insert_hosted_write_row(&second_hosted, &upsert);
        assert_eq!(second.library_sync_metadata().unwrap().pulled, 1);
        second
            .shelf_update(
                &item.id,
                dutiva_types::shelf::ShelfEdit {
                    title: "Dirty local copy".into(),
                    tags: Vec::new(),
                    notes: String::new(),
                    author: None,
                },
            )
            .unwrap();

        first.shelf_delete(&item.id).unwrap();
        first.shelf_delete_forever(&item.id).unwrap();
        assert_eq!(first.library_sync_metadata().unwrap().pushed, 1);
        let erase = lock(&first_hosted).write_calls.last().cloned().unwrap();
        insert_hosted_write_row(&second_hosted, &erase);
        let before: i64 = second
            .borrow()
            .db()
            .conn
            .query_row("SELECT cursor FROM shelf_hosted_cursor", [], |r| r.get(0))
            .unwrap();

        assert_eq!(
            code(second.library_sync_metadata().unwrap_err()),
            "sync_conflict"
        );
        let after: i64 = second
            .borrow()
            .db()
            .conn
            .query_row("SELECT cursor FROM shelf_hosted_cursor", [], |r| r.get(0))
            .unwrap();
        assert_eq!(after, before);
        assert_eq!(
            second.shelf_item(&item.id).unwrap().unwrap().title,
            "Dirty local copy"
        );

        // The person can still explicitly choose the destructive resolution.
        // That delete is a new exact operation; it is not the erased server's
        // write blindly overwriting the dirty replica.
        second.shelf_delete(&item.id).unwrap();
        second.shelf_delete_forever(&item.id).unwrap();
        let sync = second.library_sync_metadata().unwrap();
        assert_eq!(sync.pushed, 1);
        assert!(second.shelf_item(&item.id).unwrap().is_none());
    }

    #[test]
    fn hosted_object_upload_declares_uploads_and_commits_idempotently() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        let unique = lock(&hosted)
            .uploads
            .values()
            .next()
            .unwrap()
            .declarations
            .len();
        assert_eq!(unique, job.chunks.len());

        hosted_put_job(&core, &item, &files, &job);
        let ready = core.library_hosted_uploads().unwrap();
        assert_eq!(ready.len(), 1);
        assert_eq!(ready[0].chunks, Vec::<String>::new());
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 0);
        assert_eq!(core.library_hosted_uploads().unwrap(), Vec::new());
    }

    #[test]
    fn hosted_object_download_returns_only_authenticated_ciphertext() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        let first = job.chunks[0].clone();

        let downloaded = core.library_hosted_download(&item.id, &first).unwrap();
        assert_eq!(downloaded, files[&first]);
        core.library_hosted_downloaded(&item.id, &first, &downloaded)
            .unwrap();
        assert_eq!(lock(&hosted).download_calls, 1);
        assert_eq!(lock(&hosted).get_calls, 1);

        let mut damaged = downloaded.clone();
        let last = damaged.len() - 1;
        damaged[last] ^= 1;
        assert!(matches!(
            core.library_hosted_downloaded(&item.id, &first, &damaged),
            Err(CoreError::InvalidShelf(ref problem)) if problem == "unreadable"
        ));
    }

    #[test]
    fn hosted_downloaded_generation_updates_the_local_sealed_length() {
        let (core, hosted) = hosted_sync_core();
        let plain = vec![b'x'; 150_000];
        let (item, files) = keep(&core, "generation.bin", &plain);
        core.shelf_set_place(&item.id, "synced").unwrap();
        let jobs = core.library_hosted_uploads().unwrap();
        hosted_put_job(&core, &item, &files, &jobs[0]);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        let first = jobs[0].chunks[0].clone();
        let chunk_id = first.strip_suffix(".chunk").unwrap().to_owned();
        let chunk_bytes = unhex(&chunk_id).unwrap();
        let chunk = ChunkId::try_from(&chunk_bytes[..]).unwrap();
        let rewritten = crate::shelf_pack::recompact(
            &core.borrow().pack_keys().unwrap(),
            &chunk,
            &files[&first],
        )
        .unwrap()
        .expect("the compressible fixture must have a smaller generation");
        assert_ne!(rewritten.len(), files[&first].len());
        lock(&hosted)
            .objects
            .insert(chunk_id.clone(), rewritten.clone());

        let downloaded = core.library_hosted_download(&item.id, &first).unwrap();
        assert_eq!(downloaded, rewritten);
        core.library_hosted_downloaded(&item.id, &first, &downloaded)
            .unwrap();
        let len: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT sealed_len FROM shelf_chunks WHERE id = ?1",
                [&chunk[..]],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(len, i64::try_from(rewritten.len()).unwrap());
    }

    #[test]
    fn hosted_object_download_refuses_a_substituted_object() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        let first = job.chunks[0].clone();
        let chunk_id = first.strip_suffix(".chunk").unwrap().to_owned();
        let mut substituted = lock(&hosted).objects[&chunk_id].clone();
        let last = substituted.len() - 1;
        substituted[last] ^= 1;
        lock(&hosted).objects.insert(chunk_id, substituted);

        assert!(matches!(
            core.library_hosted_download(&item.id, &first),
            Err(CoreError::Server(ref problem)) if problem == "bad_response"
        ));
    }

    #[test]
    fn hosted_open_upload_exact_retry_reuses_the_operation() {
        let (core, hosted) = hosted_sync_core();
        let (item, _files) = keep(&core, "retry.txt", b"open upload exact retry bytes");
        core.shelf_set_place(&item.id, "synced").unwrap();
        lock(&hosted).offline_after_open = 1;
        assert!(matches!(
            core.library_hosted_uploads(),
            Err(CoreError::Offline)
        ));
        assert_eq!(lock(&hosted).open_calls, 1);
        assert_eq!(lock(&hosted).uploads.len(), 1);

        let jobs = core.library_hosted_uploads().unwrap();
        assert_eq!(jobs.len(), 1);
        let server = lock(&hosted);
        assert_eq!(server.open_calls, 2);
        assert_eq!(server.uploads.len(), 1);
        let operation_count: i64 = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT count(*) FROM shelf_hosted_uploads", [], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(operation_count, 1);
    }

    #[test]
    fn hosted_uncertain_object_put_retries_deterministically() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        let first = job.chunks[0].clone();
        lock(&hosted).offline_after_put = 1;
        assert!(matches!(
            core.library_hosted_put(&item.id, &first, &files[&first], true),
            Err(CoreError::Offline)
        ));
        assert_eq!(lock(&hosted).put_calls, 1);

        core.library_hosted_put(&item.id, &first, &files[&first], true)
            .unwrap();
        assert_eq!(lock(&hosted).put_calls, 2);
    }

    #[test]
    fn hosted_uncertain_chunk_completion_deduplicates_the_retry() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        let first = job.chunks[0].clone();
        lock(&hosted).offline_after_complete = 1;
        assert!(matches!(
            core.library_hosted_put(&item.id, &first, &files[&first], true),
            Err(CoreError::Offline)
        ));
        let chunk_id = first.strip_suffix(".chunk").unwrap().to_owned();
        assert!(lock(&hosted).objects.contains_key(&chunk_id));

        core.library_hosted_put(&item.id, &first, &files[&first], true)
            .unwrap();
        let server = lock(&hosted);
        assert_eq!(server.put_calls, 1);
        assert!(server.complete_calls >= 2);
    }

    #[test]
    fn hosted_uncertain_commit_retries_the_same_manifest() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        lock(&hosted).offline_after_commit = 1;
        assert!(matches!(
            core.library_hosted_commit_uploads(),
            Err(CoreError::Offline)
        ));
        assert!(
            lock(&hosted)
                .uploads
                .values()
                .all(|upload| upload.committed)
        );

        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        assert_eq!(lock(&hosted).commit_calls, 2);
    }

    #[test]
    fn hosted_uncertain_commit_removal_still_leaves_cleanup_evidence() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        hosted_put_job(&core, &item, &files, &job);
        lock(&hosted).offline_after_commit = 1;
        assert!(matches!(
            core.library_hosted_commit_uploads(),
            Err(CoreError::Offline)
        ));
        core.shelf_set_place(&item.id, "device").unwrap();

        let sync = core.library_sync_metadata().unwrap();
        assert_eq!(sync.pushed, 1);
        let calls = lock(&hosted).write_calls.clone();
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].target_kind, "item");
        assert_eq!(calls[0].write_kind, "delete");
    }

    #[test]
    fn hosted_manifest_expiry_rotates_to_a_new_operation() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        let manifest_id: String = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT manifest_id FROM shelf_hosted_uploads", [], |r| {
                r.get(0)
            })
            .unwrap();
        lock(&hosted).expired_manifests.insert(manifest_id);
        let first = job.chunks[0].clone();

        core.library_hosted_put(&item.id, &first, &files[&first], true)
            .unwrap();
        assert_eq!(lock(&hosted).uploads.len(), 2);
        let operation_ids: Vec<String> = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT operation_id FROM shelf_hosted_uploads", [], |r| {
                r.get(0)
            })
            .map(|one| vec![one])
            .unwrap();
        assert_eq!(operation_ids.len(), 1);
    }

    #[test]
    fn hosted_upload_open_survives_losing_an_unflushed_operation_row() {
        let (core, hosted) = hosted_sync_core();
        let (item, _files) = keep(
            &core,
            "browser.txt",
            b"browser retention exact upload bytes",
        );
        core.shelf_set_place(&item.id, "synced").unwrap();
        lock(&hosted).offline_after_open = 1;
        assert!(matches!(
            core.library_hosted_uploads(),
            Err(CoreError::Offline)
        ));
        let first_operation: String = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT operation_id FROM shelf_hosted_uploads", [], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(lock(&hosted).uploads.len(), 1);

        // The item's synced placement survived, but neither the upload row nor
        // its declaration evidence reached the browser's durable vault copy.
        // A metadata edit before admission must not change the object-upload
        // epoch: the bytes and not-yet-admitted server revision are unchanged.
        core.borrow()
            .db()
            .conn
            .execute_batch(
                "DELETE FROM shelf_hosted_upload_chunks; DELETE FROM shelf_hosted_uploads;",
            )
            .unwrap();
        core.shelf_update(
            &item.id,
            dutiva_types::shelf::ShelfEdit {
                title: "Edited before admission".into(),
                tags: Vec::new(),
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();

        let jobs = core.library_hosted_uploads().unwrap();
        assert_eq!(jobs.len(), 1);
        let second_operation: String = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT operation_id FROM shelf_hosted_uploads", [], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(first_operation, second_operation);
        assert_eq!(lock(&hosted).open_calls, 2);
        assert_eq!(lock(&hosted).uploads.len(), 1);
    }

    #[test]
    fn hosted_open_of_a_swept_upload_rotates_the_operation() {
        let (core, hosted) = hosted_sync_core();
        let (item, files) = keep(&core, "swept.txt", b"swept open upload exact retry bytes");
        core.shelf_set_place(&item.id, "synced").unwrap();
        lock(&hosted).offline_after_open = 1;
        assert!(matches!(
            core.library_hosted_uploads(),
            Err(CoreError::Offline)
        ));
        let first_operation: String = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT operation_id FROM shelf_hosted_uploads", [], |r| {
                r.get(0)
            })
            .unwrap();
        let swept_manifest = lock(&hosted).uploads.keys().next().unwrap().clone();
        lock(&hosted).expired_manifests.insert(swept_manifest);

        let jobs = core.library_hosted_uploads().unwrap();
        assert_eq!(jobs.len(), 1);
        let second_operation: String = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT operation_id FROM shelf_hosted_uploads", [], |r| {
                r.get(0)
            })
            .unwrap();
        assert_ne!(first_operation, second_operation);
        assert_eq!(lock(&hosted).uploads.len(), 2);
        let first = jobs[0].chunks[0].clone();
        core.library_hosted_put(&item.id, &first, &files[&first], true)
            .unwrap();
    }

    #[test]
    fn hosted_upload_refuses_corrupt_chunk_bytes_before_network() {
        let (core, hosted) = hosted_sync_core();
        let (item, files, job) = hosted_prepare_item(&core);
        let first = job.chunks[0].clone();
        let mut damaged = files[&first].clone();
        let last = damaged.len() - 1;
        damaged[last] ^= 1;
        let before = lock(&hosted).sign_calls;

        assert!(matches!(
            core.library_hosted_put(&item.id, &first, &damaged, true),
            Err(CoreError::InvalidShelf(error_code)) if error_code == "unreadable"
        ));
        assert_eq!(lock(&hosted).sign_calls, before);
    }

    fn hosted_rewrite_fixture() -> (
        LibraryCore,
        std::sync::Arc<Mutex<HostedServer>>,
        Files,
        String,
        ShelfFile,
        String,
        String,
    ) {
        let (core, hosted) = hosted_sync_core();
        let plain = prose(200_000);
        let (item, files) = keep(&core, "hosted-retry.txt", &plain);
        core.shelf_set_place(&item.id, "synced").unwrap();
        let jobs = core.library_hosted_uploads().unwrap();
        let job = jobs.into_iter().next().unwrap();
        hosted_put_job(&core, &item, &files, &job);
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        core.library_sync_metadata().unwrap();
        let name = job.chunks[0].clone();
        let rewritten = core
            .shelf_recompact_chunk(&name, &files[&name])
            .unwrap()
            .expect("the compressible fixture must have a smaller generation");
        let chunk_hex = name.strip_suffix(".chunk").unwrap().to_owned();
        let chunk_bytes = unhex(&chunk_hex).unwrap();
        let operation_id: String = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT operation_id FROM shelf_hosted_rewrites WHERE chunk_id = ?1",
                [&chunk_bytes[..]],
                |r| r.get(0),
            )
            .unwrap();
        (
            core,
            hosted,
            files,
            name,
            rewritten,
            chunk_hex,
            operation_id,
        )
    }

    fn hosted_rewrite_operation(core: &LibraryCore, chunk_hex: &str) -> String {
        let chunk_bytes = unhex(chunk_hex).unwrap();
        core.borrow()
            .db()
            .conn
            .query_row(
                "SELECT operation_id FROM shelf_hosted_rewrites WHERE chunk_id = ?1",
                [&chunk_bytes[..]],
                |r| r.get(0),
            )
            .unwrap()
    }

    #[test]
    fn hosted_synced_chunk_recompaction_uses_the_hosted_rewrite_path() {
        let (core, hosted) = hosted_sync_core();
        let plain = prose(200_000);
        let (item, mut files) = keep(&core, "hosted-packed.txt", &plain);
        core.shelf_set_place(&item.id, "synced").unwrap();
        let jobs = core.library_hosted_uploads().unwrap();
        let job = jobs.into_iter().next().unwrap();
        for name in &job.chunks {
            core.library_hosted_put(&item.id, name, &files[name], true)
                .unwrap();
        }
        assert_eq!(core.library_hosted_commit_uploads().unwrap(), 1);
        core.library_sync_metadata().unwrap();

        let name = job.chunks[0].clone();
        assert!(
            core.shelf_recompact_due(true, true, u32::MAX)
                .unwrap()
                .contains(&name)
        );
        let original_len = files[&name].len();
        let rewritten = core
            .shelf_recompact_chunk(&name, &files[&name])
            .unwrap()
            .expect("the compressible fixture must have a smaller generation");
        assert!(rewritten.bytes.len() < original_len);
        let chunk_hex = name.strip_suffix(".chunk").unwrap().to_owned();
        let chunk_bytes = unhex(&chunk_hex).unwrap();
        let (operation_id, stored_len): (String, i64) = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT operation_id, sealed_len FROM shelf_hosted_rewrites WHERE chunk_id = ?1",
                [&chunk_bytes[..]],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert!(Uuid::parse_str(&operation_id).is_ok());
        assert_eq!(stored_len, i64::try_from(rewritten.bytes.len()).unwrap());

        files.insert(name.clone(), rewritten.bytes.clone());
        core.shelf_recompact_kept(&name).unwrap();
        assert_eq!(lock(&hosted).rewrite_sign_calls, 1);
        assert_eq!(lock(&hosted).rewrite_complete_calls, 1);
        assert_eq!(
            lock(&hosted).objects.get(&chunk_hex),
            Some(&rewritten.bytes)
        );
        let state: (i64, i64, i64) = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT packed, sealed_len,                  (SELECT count(*) FROM shelf_hosted_rewrites WHERE chunk_id = ?1)                  FROM shelf_chunks WHERE id = ?1",
                [&chunk_bytes[..]],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
            )
            .unwrap();
        assert_eq!(state.0, 1);
        assert_eq!(state.1, i64::try_from(rewritten.bytes.len()).unwrap());
        assert_eq!(state.2, 0);
        assert_eq!(read_back(&core, &item, &files), plain);
    }

    #[test]
    fn hosted_rewrite_state_is_erased_with_its_unreferenced_chunk() {
        let (core, _hosted, _files, _name, _rewritten, chunk_hex, _operation_id) =
            hosted_rewrite_fixture();
        let item_id: String = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT id FROM shelf_items", [], |r| r.get(0))
            .unwrap();
        core.shelf_delete(&item_id).unwrap();
        core.shelf_delete_forever(&item_id).unwrap();

        let chunk_bytes = unhex(&chunk_hex).unwrap();
        let rows: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT count(*) FROM shelf_hosted_rewrites WHERE chunk_id = ?1",
                [&chunk_bytes[..]],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(rows, 0);
    }

    #[test]
    fn hosted_rewrite_blocks_object_upload_shape_until_completed() {
        let (core, _hosted, _files, _name, _rewritten, _chunk_hex, _operation_id) =
            hosted_rewrite_fixture();
        let item_id: String = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT id FROM shelf_items", [], |r| r.get(0))
            .unwrap();

        // A clean admitted item is not re-admitted just because it is synced.
        // Once local metadata work does need an object manifest, the pending
        // rewrite still blocks byte-length certification until it completes.
        assert_eq!(core.library_hosted_uploads().unwrap(), Vec::new());
        core.shelf_update(
            &item_id,
            dutiva_types::shelf::ShelfEdit {
                title: "Rewrite pending edit".into(),
                tags: Vec::new(),
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();
        assert!(matches!(
            core.library_hosted_uploads(),
            Err(CoreError::InvalidShelf(ref error_code)) if error_code == "not_supported"
        ));
    }

    #[test]
    fn hosted_rewrite_recovers_exactly_after_a_lost_completion_answer() {
        let (core, hosted, mut files, name, rewritten, chunk_hex, operation_id) =
            hosted_rewrite_fixture();
        lock(&hosted).offline_after_rewrite_complete = 1;

        assert!(matches!(
            core.shelf_recompact_kept(&name),
            Err(CoreError::Offline)
        ));
        assert_eq!(
            lock(&hosted).objects.get(&chunk_hex),
            Some(&rewritten.bytes),
            "the server completed before its answer was lost"
        );
        assert_eq!(hosted_rewrite_operation(&core, &chunk_hex), operation_id);

        // A crash drops the in-memory recompacted map. The durable row alone
        // hands back the exact replacement bytes even when the chunk file is
        // unavailable, so the app passes no bytes here.
        let recovered = core
            .shelf_recompact_chunk(&name, &[])
            .unwrap()
            .expect("the durable rewrite must be recoverable");
        assert_eq!(recovered.bytes, rewritten.bytes);
        files.insert(name.clone(), recovered.bytes);
        core.shelf_recompact_kept(&name).unwrap();

        let server = lock(&hosted);
        assert_eq!(server.rewrite_sign_calls, 2);
        assert_eq!(server.rewrite_complete_calls, 2);
        assert_eq!(server.objects.get(&chunk_hex), Some(&rewritten.bytes));
        drop(server);
        let remaining: i64 = core
            .borrow()
            .db()
            .conn
            .query_row("SELECT count(*) FROM shelf_hosted_rewrites", [], |r| {
                r.get(0)
            })
            .unwrap();
        assert_eq!(remaining, 0);
    }

    #[test]
    fn hosted_rewrite_retries_the_same_generation_after_a_lost_put_answer() {
        let (core, hosted, mut files, name, rewritten, chunk_hex, operation_id) =
            hosted_rewrite_fixture();
        lock(&hosted).offline_after_put = 1;

        assert!(matches!(
            core.shelf_recompact_kept(&name),
            Err(CoreError::Offline)
        ));
        assert_ne!(
            lock(&hosted).objects.get(&chunk_hex).map(Vec::len),
            Some(rewritten.bytes.len())
        );
        assert_eq!(hosted_rewrite_operation(&core, &chunk_hex), operation_id);

        let recovered = core
            .shelf_recompact_chunk(&name, &[])
            .unwrap()
            .expect("the durable rewrite must be recoverable");
        files.insert(name.clone(), recovered.bytes);
        core.shelf_recompact_kept(&name).unwrap();

        let server = lock(&hosted);
        assert_eq!(server.rewrite_sign_calls, 2);
        assert_eq!(server.rewrite_complete_calls, 1);
        assert_eq!(server.objects.get(&chunk_hex), Some(&rewritten.bytes));
        assert_eq!(server.rewrite_ops[&operation_id].state, "completed");
    }

    #[test]
    fn hosted_rewrite_reuses_the_operation_after_a_lost_sign_answer() {
        let (core, hosted, mut files, name, rewritten, chunk_hex, operation_id) =
            hosted_rewrite_fixture();
        lock(&hosted).offline_after_rewrite_sign = 1;

        assert!(matches!(
            core.shelf_recompact_kept(&name),
            Err(CoreError::Offline)
        ));
        assert_eq!(hosted_rewrite_operation(&core, &chunk_hex), operation_id);

        let recovered = core
            .shelf_recompact_chunk(&name, &[])
            .unwrap()
            .expect("the durable rewrite must be recoverable");
        files.insert(name.clone(), recovered.bytes);
        core.shelf_recompact_kept(&name).unwrap();
        let server = lock(&hosted);
        assert_eq!(server.rewrite_sign_calls, 2);
        assert_eq!(server.rewrite_complete_calls, 1);
        assert_eq!(server.objects.get(&chunk_hex), Some(&rewritten.bytes));
    }

    #[test]
    fn hosted_rewrite_rotates_only_after_definitive_terminal_server_evidence() {
        let (core, hosted, mut files, name, rewritten, chunk_hex, operation_id) =
            hosted_rewrite_fixture();
        lock(&hosted).rewrite_ops.insert(
            operation_id.clone(),
            HostedRewriteOp {
                chunk_id: chunk_hex.clone(),
                sealed_bytes: rewritten.bytes.len() as u32,
                state: "cancelled".into(),
            },
        );

        assert!(matches!(
            core.shelf_recompact_kept(&name),
            Err(CoreError::Rejected(ref refusal)) if refusal == "rewrite_cancelled"
        ));
        let rotated = hosted_rewrite_operation(&core, &chunk_hex);
        assert_ne!(rotated, operation_id);

        let recovered = core
            .shelf_recompact_chunk(&name, &[])
            .unwrap()
            .expect("the rotated operation keeps the same ciphertext");
        assert_eq!(recovered.bytes, rewritten.bytes);
        files.insert(name.clone(), recovered.bytes);
        core.shelf_recompact_kept(&name).unwrap();
        assert_eq!(lock(&hosted).rewrite_ops[&rotated].state, "completed");
    }

    #[test]
    fn hosted_rewrite_defers_to_another_devices_signing_operation() {
        let (core, hosted, _files, name, rewritten, chunk_hex, operation_id) =
            hosted_rewrite_fixture();
        lock(&hosted).rewrite_ops.insert(
            Uuid::new_v4().hyphenated().to_string(),
            HostedRewriteOp {
                chunk_id: chunk_hex.clone(),
                sealed_bytes: rewritten.bytes.len() as u32,
                state: "signing".into(),
            },
        );

        assert!(matches!(
            core.shelf_recompact_kept(&name),
            Err(CoreError::Rejected(ref refusal)) if refusal == "rewrite_in_progress"
        ));
        assert_eq!(hosted_rewrite_operation(&core, &chunk_hex), operation_id);
    }

    #[test]
    fn hosted_rewrite_accepts_an_equal_or_smaller_server_generation() {
        let (core, hosted, mut files, name, rewritten, chunk_hex, _operation_id) =
            hosted_rewrite_fixture();
        lock(&hosted)
            .objects
            .insert(chunk_hex.clone(), rewritten.bytes.clone());

        files.insert(name.clone(), rewritten.bytes.clone());
        core.shelf_recompact_kept(&name).unwrap();
        assert_eq!(lock(&hosted).rewrite_sign_calls, 1);
        assert_eq!(lock(&hosted).rewrite_complete_calls, 0);
        let len: i64 = core
            .borrow()
            .db()
            .conn
            .query_row(
                "SELECT sealed_len FROM shelf_chunks WHERE id = ?1",
                [&unhex(&chunk_hex).unwrap()[..]],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(len, i64::try_from(rewritten.bytes.len()).unwrap());
    }

    #[test]
    fn synced_chunks_are_not_recompacted_before_hosted_rewrite_sync() {
        let (core, _hosted) = hosted_sync_core();
        let (item, files) = keep(&core, "packed.txt", b"chunks must stay stable while hosted");
        let before = core.shelf_recompact_due(true, true, u32::MAX).unwrap();
        assert!(before.iter().any(|name| files.contains_key(name)));

        core.shelf_set_place(&item.id, "synced").unwrap();
        let after = core.shelf_recompact_due(true, true, u32::MAX).unwrap();
        assert!(after.iter().all(|name| !files.contains_key(name)));
    }

    #[test]
    fn hosted_sign_in_is_library_scoped_and_kept_in_the_vault() {
        let fake = AuthFake::default();
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        assert_eq!(core.signed_in_email().unwrap(), None);
        core.request_code("ada@maple.ca").unwrap();
        assert!(core.verify_code("ada@maple.ca", "000000").is_err());
        core.verify_code("ada@maple.ca", "123456").unwrap();
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("ada@maple.ca")
        );
        core.accept_link(
            "https://library.dutiva.ca/app#access_token=access&refresh_token=refresh&expires_in=3600",
        )
        .unwrap();
    }

    #[test]
    fn another_library_account_is_refused_without_erasing_this_vault() {
        let fake = AuthFake::default();
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        let (item, files) = keep(&core, "only-copy.txt", b"the only copy stays");
        core.verify_code("ada@maple.ca", "123456").unwrap();

        assert!(matches!(
            core.verify_code("other@maple.ca", "123456"),
            Err(CoreError::Rejected(reason)) if reason == "different_account"
        ));
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("ada@maple.ca")
        );
        assert_eq!(
            core.shelf_item(&item.id).unwrap().unwrap().file_name,
            "only-copy.txt"
        );
        assert_eq!(read_back(&core, &item, &files), b"the only copy stays");

        // The same person can still return after their session expires.
        core.verify_code("ada@maple.ca", "123456").unwrap();
        assert_eq!(
            core.shelf_item(&item.id).unwrap().unwrap().file_name,
            "only-copy.txt"
        );
    }

    #[test]
    fn hosted_base64_is_the_canonical_padded_form() {
        assert_eq!(base64(b""), "");
        assert_eq!(base64(b"f"), "Zg==");
        assert_eq!(base64(b"fo"), "Zm8=");
        assert_eq!(base64(b"foo"), "Zm9v");
        assert_eq!(base64(&[0xff, 0xfe, 0x80]), "//6A");
        assert_eq!(unbase64("Zm9v"), Some(b"foo".to_vec()));
        assert_eq!(
            unbase64(
                "Zm9v
"
            ),
            None
        );
        assert_eq!(unbase64("Zm9!"), None);
        assert_eq!(unbase64("Zh=="), None);
    }

    #[test]
    fn hosted_device_registration_reuses_its_first_ciphertext_exactly() {
        let path =
            std::env::temp_dir().join(format!("dutiva-library-device-{}.db", Uuid::new_v4()));
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let failures = std::sync::Arc::new(Mutex::new(0usize));
        let fake = AuthFake {
            registration_calls: calls.clone(),
            registration_failures: failures.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open(&path, &[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        assert_eq!(
            code(core.library_register_device("   ").unwrap_err()),
            "bad_label"
        );
        *lock(&failures) = 1;
        assert!(matches!(
            core.library_register_device("Ada’s hosted laptop"),
            Err(CoreError::Offline)
        ));
        let pending = core.library_device_registration().unwrap().unwrap();
        assert!(!pending.registered);
        assert_eq!(pending.label, "Ada’s hosted laptop");
        let device = pending.id;
        drop(core);

        // Reopening the vault must recover the exact pre-network ciphertext,
        // not encrypt the same label under a fresh random nonce.
        let fake = AuthFake {
            registration_calls: calls.clone(),
            registration_failures: failures.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open(&path, &[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        assert_eq!(
            core.library_register_device("Ada’s hosted laptop").unwrap(),
            device
        );
        let recovered = core.library_device_registration().unwrap().unwrap();
        assert!(recovered.registered);
        assert_eq!(recovered.id, device);
        assert_eq!(recovered.label, "Ada’s hosted laptop");
        // Server evidence is durable too: asking again does not register the
        // same device twice or spend another network call.
        assert_eq!(
            core.library_register_device("Ada’s hosted laptop").unwrap(),
            device
        );
        Uuid::parse_str(&device).unwrap();
        assert!(device.contains('-'));
        let calls = lock(&calls).clone();
        assert_eq!(calls.len(), 2);
        assert!(calls.iter().all(|call| call == &calls[0]));
        assert_eq!(calls[0].0, device);
        let ciphertext = &calls[0].1;
        assert_eq!(ciphertext.len() % 4, 0);
        assert!(
            ciphertext
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'+' | b'/' | b'='))
        );
        assert!(!ciphertext.contains("Ada"));
        assert_eq!(
            code(
                core.library_register_device("A different laptop")
                    .unwrap_err()
            ),
            "device_conflict"
        );
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn portable_endpoint_base_is_public_input_validation() {
        assert_eq!(
            LibraryCore::portable_endpoint_base(" HTTPS://SYNC.EXAMPLE/library/ ").unwrap(),
            "https://sync.example/library"
        );
        assert!(matches!(
            LibraryCore::portable_endpoint_base("http://sync.example"),
            Err(CoreError::Rejected(reason)) if reason == "bad_endpoint"
        ));
    }

    #[test]
    fn portable_pairing_rejects_a_noncanonical_secret_before_network_use() {
        let path = std::env::temp_dir().join(format!(
            "dutiva-library-pairing-invalid-{}.db",
            Uuid::new_v4()
        ));
        let core = LibraryCore::open_portable(&path, &[1; 32], &LIB, "http://127.0.0.1:9").unwrap();
        for secret in [
            "dlp1-aaaa-aaaa-aaaa-aaaa-aaaa-aaaa-aaaa-aaaa",
            "DLP1-AAAA-AAAA",
            "DLP1-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAAA-AAA0",
        ] {
            assert!(matches!(
                core.library_pair_portable(secret),
                Err(CoreError::Rejected(reason)) if reason == "invalid_pairing"
            ));
        }
        assert_eq!(
            core.core.db().meta_get(PORTABLE_PAIRING_STATE).unwrap(),
            None
        );
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn portable_pairing_preparation_is_required_before_submission() {
        let path = std::env::temp_dir().join(format!(
            "dutiva-library-pairing-prepare-{}.db",
            Uuid::new_v4()
        ));
        let core = LibraryCore::open_portable(&path, &[1; 32], &LIB, "http://127.0.0.1:9").unwrap();
        let (pairing_secret, _) = crate::portable::generate_pairing_secret().unwrap();
        assert_eq!(
            code(
                core.library_finish_portable_pairing(&pairing_secret)
                    .unwrap_err()
            ),
            "pairing_not_prepared"
        );
        core.library_prepare_portable_pairing(&pairing_secret)
            .unwrap();
        assert!(
            core.core
                .db()
                .meta_get(PORTABLE_PAIRING_STATE)
                .unwrap()
                .is_some()
        );
        assert!(matches!(
            core.library_finish_portable_pairing(&pairing_secret),
            Err(CoreError::Offline)
        ));
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn portable_endpoint_correction_abandons_an_unsent_claim_before_pairing() {
        let member = "22222222-2222-4222-8222-222222222222";
        let (corrected, rx) = crate::portable::tests::serve(vec![(
            200,
            serde_json::json!({ "ok": true, "claimed": true, "memberId": member }),
        )]);
        let path = std::env::temp_dir().join(format!(
            "dutiva-library-endpoint-correction-{}.db",
            Uuid::new_v4()
        ));
        let core = LibraryCore::open_portable(&path, &[1; 32], &LIB, "http://127.0.0.1:9").unwrap();
        let (pairing_secret, _) = crate::portable::generate_pairing_secret().unwrap();
        core.library_prepare_portable_pairing(&pairing_secret)
            .unwrap();
        assert!(
            core.core
                .db()
                .meta_get(PORTABLE_PAIRING_STATE)
                .unwrap()
                .is_some()
        );

        assert_eq!(
            core.library_replace_unpaired_portable_endpoint(&format!("{corrected}/"))
                .unwrap(),
            corrected
        );
        assert_eq!(
            core.core.db().meta_get(PORTABLE_PAIRING_STATE).unwrap(),
            None
        );
        core.library_pair_portable(&pairing_secret).unwrap();
        let request = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert_eq!(request.0, "POST /pairing HTTP/1.1");
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some(corrected.as_str())
        );
        assert_eq!(
            code(
                core.library_replace_unpaired_portable_endpoint(&corrected)
                    .unwrap_err()
            ),
            "already_signed_in"
        );
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn portable_endpoint_correction_with_an_equivalent_endpoint_preserves_the_claim() {
        let path = std::env::temp_dir().join(format!(
            "dutiva-library-endpoint-equivalent-{}.db",
            Uuid::new_v4()
        ));
        let core =
            LibraryCore::open_portable(&path, &[1; 32], &LIB, "http://127.0.0.1:9/").unwrap();
        let (pairing_secret, _) = crate::portable::generate_pairing_secret().unwrap();
        core.library_prepare_portable_pairing(&pairing_secret)
            .unwrap();
        let before = core
            .core
            .db()
            .meta_get(PORTABLE_PAIRING_STATE)
            .unwrap()
            .unwrap();

        assert_eq!(
            core.library_replace_unpaired_portable_endpoint("http://127.0.0.1:9/")
                .unwrap(),
            "http://127.0.0.1:9"
        );
        assert_eq!(
            core.core.db().meta_get(PORTABLE_PAIRING_STATE).unwrap(),
            Some(before)
        );
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn portable_legacy_private_http_opens_without_transport() {
        let path = std::env::temp_dir().join(format!(
            "dutiva-library-legacy-endpoint-{}.db",
            Uuid::new_v4()
        ));
        let core =
            LibraryCore::open_portable(&path, &[1; 32], &LIB, "http://192.168.1.20:8080/library/")
                .unwrap();
        assert_eq!(
            core.portable_endpoint().unwrap(),
            "http://192.168.1.20:8080/library"
        );
        let (pairing_secret, _) = crate::portable::generate_pairing_secret().unwrap();
        assert!(matches!(
            core.library_prepare_portable_pairing(&pairing_secret),
            Err(CoreError::Rejected(reason)) if reason == "bad_endpoint"
        ));
        assert_eq!(
            core.core.db().meta_get(PORTABLE_PAIRING_STATE).unwrap(),
            None
        );
        assert_eq!(
            core.library_replace_unpaired_portable_endpoint("https://sync.example/library/")
                .unwrap(),
            "https://sync.example/library"
        );
        assert_eq!(
            core.portable_endpoint().unwrap(),
            "https://sync.example/library"
        );
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn portable_pairing_replays_the_exact_claim_after_a_dropped_answer() {
        let member = "22222222-2222-4222-8222-222222222222";
        let (address, rx) = crate::portable::tests::serve(vec![
            (0, serde_json::Value::Null),
            (
                200,
                serde_json::json!({ "ok": true, "claimed": true, "memberId": member }),
            ),
        ]);
        let path =
            std::env::temp_dir().join(format!("dutiva-library-pairing-{}.db", Uuid::new_v4()));
        let core = LibraryCore::open_portable(&path, &[1; 32], &LIB, &address).unwrap();
        let (pairing_secret, _) = crate::portable::generate_pairing_secret().unwrap();
        assert_eq!(
            code(
                core.library_replace_unpaired_portable_endpoint("https://sync.example/")
                    .unwrap_err()
            ),
            "already_registered"
        );

        assert!(matches!(
            core.library_pair_portable(&pairing_secret),
            Err(CoreError::Offline)
        ));
        assert!(
            core.core
                .db()
                .meta_get(PORTABLE_PAIRING_STATE)
                .unwrap()
                .is_some()
        );
        core.library_pair_portable(&pairing_secret).unwrap();

        let first = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        let second = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        assert_eq!(first.0, "POST /pairing HTTP/1.1");
        assert_eq!(second.0, "POST /pairing HTTP/1.1");
        assert_eq!(first.2, second.2);
        let claim: serde_json::Value = serde_json::from_str(&first.2).unwrap();
        assert_eq!(claim["action"], "claim_pairing");
        assert_eq!(claim["pairingSecret"], pairing_secret);
        let device_id = claim["deviceId"].as_str().unwrap();
        assert_eq!(
            core.core
                .db()
                .meta_get(HOSTED_DEVICE_ID)
                .unwrap()
                .as_deref(),
            Some(device_id)
        );
        assert_eq!(
            core.core.db().meta_get(PORTABLE_PAIRING_STATE).unwrap(),
            None
        );
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some(address.as_str())
        );

        // Endpoint access is intentionally independent of the library key:
        // the person can pair first, adopt the transferred key, and only then
        // register the credential-bound device under that key.
        let transferred_key = crate::shelf_crypt::SecretKey::from_bytes([9; 32]);
        let transferred_recovery = crate::shelf_key::recovery_code(&transferred_key);
        core.borrow()
            .shelf_adopt_recovery_code(&transferred_recovery)
            .unwrap();
        assert_eq!(
            core.borrow().shelf_recovery_code().unwrap(),
            transferred_recovery
        );
        assert_eq!(
            core.core
                .db()
                .meta_get(HOSTED_DEVICE_ID)
                .unwrap()
                .as_deref(),
            Some(device_id)
        );

        assert_eq!(
            code(core.library_pair_portable(&pairing_secret).unwrap_err()),
            "already_signed_in"
        );
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn portable_access_recovery_replaces_local_registration_identity() {
        let member = "22222222-2222-4222-8222-222222222222";
        let retired_device = "11111111-1111-4111-8111-111111111111";
        let (address, rx) = crate::portable::tests::serve(vec![(
            200,
            serde_json::json!({ "ok": true, "claimed": true, "memberId": member }),
        )]);
        let path = std::env::temp_dir().join(format!(
            "dutiva-library-access-recovery-{}.db",
            Uuid::new_v4()
        ));
        let core = LibraryCore::open_portable(&path, &[1; 32], &LIB, &address).unwrap();
        let key = crate::shelf_crypt::SecretKey::from_bytes(LIB);
        let cipher = seal_hosted_device_label(&key, retired_device, "Ada’s first laptop").unwrap();
        {
            let db = core.core.db();
            db.meta_set(crate::api::OWNER_KEY, Some(member)).unwrap();
            db.meta_set(HOSTED_DEVICE_ID, Some(retired_device)).unwrap();
            db.meta_set(HOSTED_DEVICE_LABEL, Some("Ada’s first laptop"))
                .unwrap();
            db.meta_set(HOSTED_DEVICE_CIPHER, Some(&cipher)).unwrap();
            db.meta_set(HOSTED_DEVICE_REGISTERED, Some("1")).unwrap();
        }

        let (recovery_secret, _) = crate::portable::generate_pairing_secret().unwrap();
        core.library_prepare_portable_pairing(&recovery_secret)
            .unwrap();
        assert!(
            core.core
                .db()
                .meta_get(PORTABLE_PAIRING_STATE)
                .unwrap()
                .unwrap()
                .contains("\"recovery\":true")
        );
        core.library_finish_portable_pairing(&recovery_secret)
            .unwrap();

        let request = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        let recovery_claim: serde_json::Value = serde_json::from_str(&request.2).unwrap();
        assert_eq!(recovery_claim["action"], "claim_pairing");
        let replacement = recovery_claim["deviceId"].as_str().unwrap();
        assert_ne!(replacement, retired_device);
        let db = core.core.db();
        assert_eq!(
            db.meta_get(HOSTED_DEVICE_ID).unwrap().as_deref(),
            Some(replacement)
        );
        assert_eq!(db.meta_get(HOSTED_DEVICE_LABEL).unwrap(), None);
        assert_eq!(db.meta_get(HOSTED_DEVICE_CIPHER).unwrap(), None);
        assert_eq!(db.meta_get(HOSTED_DEVICE_REGISTERED).unwrap(), None);
        assert_eq!(
            db.meta_get(crate::api::OWNER_KEY).unwrap().as_deref(),
            Some(member)
        );
        assert_eq!(db.meta_get(PORTABLE_PAIRING_STATE).unwrap(), None);
        drop(db);
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some(address.as_str())
        );
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn portable_recovery_wrong_member_is_terminal_and_unlocks_correction() {
        let member = "22222222-2222-4222-8222-222222222222";
        let other = "33333333-3333-4333-8333-333333333333";
        let (address, _rx) = crate::portable::tests::serve(vec![(
            200,
            serde_json::json!({ "ok": true, "claimed": true, "memberId": other }),
        )]);
        let path = std::env::temp_dir().join(format!(
            "dutiva-library-recovery-member-{}.db",
            Uuid::new_v4()
        ));
        let core = LibraryCore::open_portable(&path, &[1; 32], &LIB, &address).unwrap();
        core.core
            .db()
            .meta_set(crate::api::OWNER_KEY, Some(member))
            .unwrap();
        let (pairing_secret, _) = crate::portable::generate_pairing_secret().unwrap();

        assert!(matches!(
            core.library_pair_portable(&pairing_secret),
            Err(CoreError::Rejected(reason)) if reason == "different_account"
        ));
        assert_eq!(
            core.core.db().meta_get(PORTABLE_PAIRING_STATE).unwrap(),
            None
        );
        assert_eq!(core.signed_in_email().unwrap(), None);
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn portable_pairing_pending_state_is_not_overwritten_and_terminal_refusal_clears_it() {
        let member = "22222222-2222-4222-8222-222222222222";
        let (pending_address, rx) = crate::portable::tests::serve(vec![
            (0, serde_json::Value::Null),
            (
                200,
                serde_json::json!({ "ok": true, "claimed": true, "memberId": member }),
            ),
        ]);
        let path = std::env::temp_dir().join(format!(
            "dutiva-library-pairing-pending-{}.db",
            Uuid::new_v4()
        ));
        let core = LibraryCore::open_portable(&path, &[1; 32], &LIB, &pending_address).unwrap();
        let (first_secret, _) = crate::portable::generate_pairing_secret().unwrap();
        assert!(matches!(
            core.library_pair_portable(&first_secret),
            Err(CoreError::Offline)
        ));
        let first_body = rx.recv_timeout(std::time::Duration::from_secs(2)).unwrap();
        let (other_secret, _) = crate::portable::generate_pairing_secret().unwrap();
        assert_eq!(
            code(core.library_pair_portable(&other_secret).unwrap_err()),
            "pairing_pending"
        );
        assert!(
            core.core
                .db()
                .meta_get(PORTABLE_PAIRING_STATE)
                .unwrap()
                .unwrap()
                .contains(&first_secret)
        );
        drop(core);
        let _ = first_body;
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));

        let (refusing_address, _rx) = crate::portable::tests::serve(vec![(
            410,
            serde_json::json!({ "ok": false, "error": "pairing_expired" }),
        )]);
        let path = std::env::temp_dir().join(format!(
            "dutiva-library-pairing-expired-{}.db",
            Uuid::new_v4()
        ));
        let core = LibraryCore::open_portable(&path, &[1; 32], &LIB, &refusing_address).unwrap();
        let (expired_secret, _) = crate::portable::generate_pairing_secret().unwrap();
        assert!(matches!(
            core.library_pair_portable(&expired_secret),
            Err(CoreError::Rejected(reason)) if reason == "pairing_expired"
        ));
        assert_eq!(
            core.core.db().meta_get(PORTABLE_PAIRING_STATE).unwrap(),
            None
        );
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn a_bare_portable_pairing_device_id_does_not_block_key_adoption() {
        let core = LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &LIB).unwrap();
        assert!(core.borrow().shelf_empty().unwrap());
        core.borrow()
            .db()
            .meta_set(
                HOSTED_DEVICE_ID,
                Some("11111111-1111-4111-8111-111111111111"),
            )
            .unwrap();
        assert!(core.borrow().shelf_empty().unwrap());
        let key = crate::shelf_crypt::SecretKey::from_bytes([9; 32]);
        let recovery = crate::shelf_key::recovery_code(&key);
        core.borrow().shelf_adopt_recovery_code(&recovery).unwrap();
        assert_eq!(
            core.borrow()
                .db()
                .meta_get(HOSTED_DEVICE_ID)
                .unwrap()
                .as_deref(),
            Some("11111111-1111-4111-8111-111111111111")
        );
        assert_eq!(
            core.borrow().shelf_recovery_code().unwrap(),
            crate::shelf_key::recovery_code(&key)
        );
        core.borrow()
            .db()
            .meta_set(HOSTED_DEVICE_CIPHER, Some("ciphertext"))
            .unwrap();
        assert!(!core.borrow().shelf_empty().unwrap());
    }

    #[test]
    fn hosted_registration_reuses_a_portable_pairing_device_id() {
        let paired = "11111111-1111-4111-8111-111111111111";
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            registration_calls: calls.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        core.borrow()
            .db()
            .meta_set(HOSTED_DEVICE_ID, Some(paired))
            .unwrap();

        assert_eq!(
            core.library_register_device("Ada’s portable laptop")
                .unwrap(),
            paired
        );
        assert_eq!(lock(&calls)[0].0, paired);
        let registration = core.library_device_registration().unwrap().unwrap();
        assert_eq!(registration.id, paired);
        assert!(registration.registered);
    }

    #[test]
    fn hosted_registration_refuses_a_tampered_saved_ciphertext() {
        let path =
            std::env::temp_dir().join(format!("dutiva-library-device-bad-{}.db", Uuid::new_v4()));
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            registration_calls: calls.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open(&path, &[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let device = core.library_register_device("Validation laptop").unwrap();
        assert_eq!(lock(&calls).len(), 1);

        {
            let db = core.core.db();
            let mut cipher = db.meta_get(HOSTED_DEVICE_CIPHER).unwrap().unwrap();
            let replacement = if cipher.starts_with('A') { 'B' } else { 'A' };
            cipher.replace_range(..1, &replacement.to_string());
            db.meta_set(HOSTED_DEVICE_CIPHER, Some(&cipher)).unwrap();
            db.meta_set(HOSTED_DEVICE_REGISTERED, None).unwrap();
        }

        assert_eq!(
            code(
                core.library_register_device("Validation laptop")
                    .unwrap_err()
            ),
            "unreadable"
        );
        assert_eq!(
            code(core.library_device_registration().unwrap_err()),
            "unreadable"
        );
        assert_eq!(lock(&calls).len(), 1);
        Uuid::parse_str(&device).unwrap();
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn hosted_device_rename_seals_and_updates_current_registration() {
        let rename_calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            rename_calls: rename_calls.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let device = core.library_register_device("Ada’s hosted laptop").unwrap();

        core.library_rename_device(&device, "Ada’s office laptop")
            .unwrap();

        let registration = core.library_device_registration().unwrap().unwrap();
        assert_eq!(registration.id, device);
        assert_eq!(registration.label, "Ada’s office laptop");
        assert!(registration.registered);
        let calls = lock(&rename_calls).clone();
        assert_eq!(calls.len(), 1);
        let (caller, operation, target, ciphertext) = &calls[0];
        assert_eq!(caller, &device);
        assert_eq!(target, &device);
        Uuid::parse_str(operation).unwrap();
        assert!(!ciphertext.contains("Ada"));
        assert_eq!(
            open_hosted_device_label(&core.borrow().library_key().unwrap(), &device, ciphertext)
                .unwrap(),
            "Ada’s office laptop"
        );
        assert!(
            core.borrow()
                .db()
                .meta_get(&format!("{HOSTED_DEVICE_RENAME_PREFIX}{device}"))
                .unwrap()
                .is_none()
        );
        assert_eq!(
            code(core.library_rename_device(&device, "   ").unwrap_err()),
            "bad_label"
        );
        assert_eq!(lock(&rename_calls).len(), 1);
    }

    #[test]
    fn hosted_device_registration_accepts_inventory_evidence_before_retry() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let failures = std::sync::Arc::new(Mutex::new(1usize));
        let fake = AuthFake {
            device_rows: rows.clone(),
            registration_calls: calls.clone(),
            registration_failures: failures,
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        assert!(matches!(
            core.library_register_device("Ada’s hosted laptop"),
            Err(CoreError::Offline)
        ));
        assert_eq!(lock(&calls).len(), 1);
        let device = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_ID)
            .unwrap()
            .unwrap();
        let cipher = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_CIPHER)
            .unwrap()
            .unwrap();
        // The first network effect landed although its answer was lost. When
        // the compatibility read sees that row, it is already server evidence;
        // registration must not send a duplicate mutation merely to learn it.
        lock(&rows).push(crate::remote::LibraryDeviceRow {
            device_id: device.clone(),
            label_ciphertext: format!("\\x{}", hex(&unbase64(&cipher).unwrap())),
            registered_at: "2026-12-18T12:00:00+00:00".into(),
            revoked_at: None,
        });

        assert_eq!(
            core.library_register_device("Ada’s hosted laptop").unwrap(),
            device
        );
        assert_eq!(lock(&calls).len(), 1);
        assert!(
            core.library_device_registration()
                .unwrap()
                .unwrap()
                .registered
        );
    }

    fn hosted_inventory_row(
        core: &LibraryCore,
        device_id: &str,
        label: &str,
        registered_at: &str,
    ) -> crate::remote::LibraryDeviceRow {
        let key = core.borrow().library_key().unwrap();
        let cipher = seal_hosted_device_label(&key, device_id, label).unwrap();
        crate::remote::LibraryDeviceRow {
            device_id: device_id.into(),
            label_ciphertext: format!("\\x{}", hex(&unbase64(&cipher).unwrap())),
            registered_at: registered_at.into(),
            revoked_at: None,
        }
    }

    #[test]
    fn a_capped_hosted_device_inventory_still_lists_every_device() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let reads = std::sync::Arc::new(Mutex::new(Vec::new()));
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(AuthFake {
                device_rows: rows.clone(),
                device_read_afters: reads.clone(),
                ..AuthFake::default()
            }),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let target = "ffffffff-ffff-4fff-bfff-ffffffffffff";
        for index in 0usize..=500 {
            let id = if index == 500 {
                target.to_owned()
            } else {
                format!("00000000-0000-4000-8000-{index:012x}")
            };
            let registered = format!("2026-12-19T00:{:02}:{:02}Z", index / 60, index % 60);
            lock(&rows).push(hosted_inventory_row(
                &core,
                &id,
                &format!("Hosted device {index}"),
                &registered,
            ));
        }

        let devices = core.library_devices().unwrap();
        assert_eq!(devices.len(), 501);
        assert!(devices.iter().any(|row| row.id == target));
        assert_eq!(
            devices.first().map(|row| row.id.as_str()),
            Some("00000000-0000-4000-8000-000000000000")
        );
        assert!(
            lock(&reads)
                .iter()
                .any(|after| after.as_deref() == Some(target)),
            "the terminal empty-page read is required"
        );
    }

    #[test]
    fn malformed_hosted_device_paging_evidence_fails_closed() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(AuthFake {
                device_rows: rows.clone(),
                ..AuthFake::default()
            }),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        lock(&rows).push(hosted_inventory_row(
            &core,
            "00000000-0000-4000-8000-0000000000AA",
            "Uppercase evidence",
            "2026-12-19T00:00:00Z",
        ));
        assert_eq!(code(core.library_devices().unwrap_err()), "unreadable");
    }

    #[test]
    fn duplicated_hosted_device_paging_evidence_fails_closed() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(AuthFake {
                device_rows: rows.clone(),
                ..AuthFake::default()
            }),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let duplicated = "00000000-0000-4000-8000-0000000000d1";
        for index in 0usize..2 {
            lock(&rows).push(hosted_inventory_row(
                &core,
                duplicated,
                &format!("Duplicate {index}"),
                "2026-12-19T00:00:00Z",
            ));
        }
        assert_eq!(code(core.library_devices().unwrap_err()), "unreadable");
    }

    #[test]
    fn hosted_device_revocation_uses_one_durable_exact_operation() {
        let revoke_calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(AuthFake {
                revoke_calls: revoke_calls.clone(),
                ..AuthFake::default()
            }),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let device = core.library_register_device("Ada’s hosted laptop").unwrap();
        let target = "00000000-0000-0000-0000-000000000102";

        core.library_revoke_device(target).unwrap();

        let calls = lock(&revoke_calls).clone();
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].0, device);
        Uuid::parse_str(&calls[0].1).unwrap();
        assert_eq!(calls[0].2, target);
        assert!(
            core.borrow()
                .db()
                .meta_get(&format!("{HOSTED_DEVICE_REVOKE_PREFIX}{target}"))
                .unwrap()
                .is_none()
        );
        assert_eq!(
            code(core.library_revoke_device(&device).unwrap_err()),
            "invalid_device"
        );
        assert_eq!(lock(&revoke_calls).len(), 1);
    }

    #[test]
    fn hosted_device_revocation_recovers_uncertain_effect_exactly() {
        let path =
            std::env::temp_dir().join(format!("dutiva-library-revoke-{}.db", Uuid::new_v4()));
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let after_apply = std::sync::Arc::new(Mutex::new(1usize));
        let fake = AuthFake {
            revoke_calls: calls.clone(),
            revoke_after_apply_failures: after_apply.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open(&path, &[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        core.library_register_device("Ada’s hosted laptop").unwrap();
        let target = "00000000-0000-0000-0000-000000000102";
        assert!(matches!(
            core.library_revoke_device(target),
            Err(CoreError::Offline)
        ));
        assert!(
            core.borrow()
                .db()
                .meta_get(&format!("{HOSTED_DEVICE_REVOKE_PREFIX}{target}"))
                .unwrap()
                .is_some()
        );
        drop(core);

        let core = LibraryCore::with_store_remote(
            Store::open(&path, &[1; 32]).unwrap(),
            &LIB,
            Box::new(AuthFake {
                revoke_calls: calls.clone(),
                revoke_after_apply_failures: after_apply,
                ..AuthFake::default()
            }),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        core.library_revoke_device(target).unwrap();

        let calls = lock(&calls).clone();
        assert_eq!(calls.len(), 2);
        assert_eq!(
            calls[0], calls[1],
            "uncertain revocation retry must be exact"
        );
        assert!(
            core.borrow()
                .db()
                .meta_get(&format!("{HOSTED_DEVICE_REVOKE_PREFIX}{target}"))
                .unwrap()
                .is_none()
        );
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn hosted_device_revocation_definite_refusal_does_not_block_later_cleanup() {
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let refusals = std::sync::Arc::new(Mutex::new(1usize));
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(AuthFake {
                revoke_calls: calls.clone(),
                revoke_refusals: refusals,
                ..AuthFake::default()
            }),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        core.library_register_device("Ada’s hosted laptop").unwrap();
        let target = "00000000-0000-0000-0000-000000000102";

        assert!(matches!(
            core.library_revoke_device(target),
            Err(CoreError::Rejected(ref rejection)) if rejection == "device_revoked"
        ));
        core.library_revoke_device(target).unwrap();

        let calls = lock(&calls).clone();
        assert_eq!(calls.len(), 2);
        assert_ne!(
            calls[0].1, calls[1].1,
            "a definite pre-commit refusal is not replayed as if uncertain"
        );
    }

    #[test]
    fn hosted_device_inventory_adopts_an_authenticated_remote_rename() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            device_rows: rows.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let device = core.library_register_device("Ada’s hosted laptop").unwrap();
        let original = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_CIPHER)
            .unwrap()
            .unwrap();
        lock(&rows).push(crate::remote::LibraryDeviceRow {
            device_id: device.clone(),
            label_ciphertext: format!("\\x{}", hex(&unbase64(&original).unwrap())),
            registered_at: "2026-12-18T12:00:00+00:00".into(),
            revoked_at: None,
        });

        let key = core.borrow().library_key().unwrap();
        let renamed = seal_hosted_device_label(&key, &device, "Renamed elsewhere").unwrap();
        lock(&rows)[0].label_ciphertext = format!("\\x{}", hex(&unbase64(&renamed).unwrap()));
        let devices = core.library_devices().unwrap();
        assert_eq!(devices.len(), 1);
        assert_eq!(devices[0].label, "Renamed elsewhere");
        let registration = core.library_device_registration().unwrap().unwrap();
        assert_eq!(registration.label, "Renamed elsewhere");
        assert!(registration.registered);
        assert_eq!(
            core.borrow()
                .db()
                .meta_get(HOSTED_DEVICE_CIPHER)
                .unwrap()
                .as_deref(),
            Some(renamed.as_str())
        );
    }

    #[test]
    fn hosted_device_inventory_retires_revoked_registration_for_replacement() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let registration_calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            device_rows: rows.clone(),
            registration_calls: registration_calls.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let device = core.library_register_device("Ada’s hosted laptop").unwrap();
        let original = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_CIPHER)
            .unwrap()
            .unwrap();
        lock(&rows).push(crate::remote::LibraryDeviceRow {
            device_id: device.clone(),
            label_ciphertext: format!("\\x{}", hex(&unbase64(&original).unwrap())),
            registered_at: "2026-12-18T12:00:00+00:00".into(),
            revoked_at: None,
        });
        assert!(
            core.library_device_registration()
                .unwrap()
                .unwrap()
                .registered
        );

        lock(&rows)[0].revoked_at = Some("2026-12-19T12:00:00+00:00".into());
        let devices = core.library_devices().unwrap();
        assert_eq!(devices.len(), 1);
        assert!(devices[0].revoked);
        assert!(core.library_device_registration().unwrap().is_none());
        assert_eq!(
            code(core.library_sync_metadata().unwrap_err()),
            "device_not_registered"
        );

        let replacement = core
            .library_register_device("Ada’s replacement laptop")
            .unwrap();
        assert_ne!(replacement, device);
        assert!(
            core.library_device_registration()
                .unwrap()
                .unwrap()
                .registered
        );
        let calls = lock(&registration_calls).clone();
        assert_eq!(calls.len(), 2);
        assert_eq!(calls[1].0, replacement);
    }

    #[test]
    fn revoked_exact_registration_is_replaced_before_network_retry() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let registration_calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            device_rows: rows.clone(),
            registration_calls: registration_calls.clone(),
            registration_failures: std::sync::Arc::new(Mutex::new(1)),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        assert!(matches!(
            core.library_register_device("Ada’s hosted laptop"),
            Err(CoreError::Offline)
        ));
        let device = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_ID)
            .unwrap()
            .unwrap();
        let original = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_CIPHER)
            .unwrap()
            .unwrap();
        lock(&rows).push(crate::remote::LibraryDeviceRow {
            device_id: device.clone(),
            label_ciphertext: format!("\\x{}", hex(&unbase64(&original).unwrap())),
            registered_at: "2026-12-18T12:00:00+00:00".into(),
            revoked_at: Some("2026-12-19T12:00:00+00:00".into()),
        });

        let replacement = core.library_register_device("Ada’s hosted laptop").unwrap();
        assert_ne!(replacement, device);
        assert!(
            core.library_device_registration()
                .unwrap()
                .unwrap()
                .registered
        );
        let calls = lock(&registration_calls).clone();
        assert_eq!(calls.len(), 2);
        assert_eq!(calls[1].0, replacement);
    }

    #[test]
    fn registration_device_revoked_rejection_recovers_with_replacement() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let registration_calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let registration_revoked_refusals = std::sync::Arc::new(Mutex::new(1usize));
        let fake = AuthFake {
            device_rows: rows.clone(),
            registration_calls: registration_calls.clone(),
            registration_failures: std::sync::Arc::new(Mutex::new(1)),
            registration_revoked_refusals,
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        assert!(matches!(
            core.library_register_device("Ada’s hosted laptop"),
            Err(CoreError::Offline)
        ));
        let device = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_ID)
            .unwrap()
            .unwrap();

        let replacement = core.library_register_device("Ada’s hosted laptop").unwrap();
        assert_ne!(replacement, device);
        assert!(
            core.library_device_registration()
                .unwrap()
                .unwrap()
                .registered
        );
        assert!(
            lock(&rows)
                .iter()
                .any(|row| row.device_id == device && row.revoked_at.is_some())
        );
        let calls = lock(&registration_calls).clone();
        assert_eq!(calls.len(), 3);
        assert_eq!(calls[1].0, device);
        assert_eq!(calls[2].0, replacement);
    }

    #[test]
    fn registration_revoked_after_write_recovers_with_replacement() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let race_rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let registration_calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            device_rows: rows.clone(),
            registration_race_rows: race_rows.clone(),
            registration_calls: registration_calls.clone(),
            registration_failures: std::sync::Arc::new(Mutex::new(1)),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        assert!(matches!(
            core.library_register_device("Ada’s hosted laptop"),
            Err(CoreError::Offline)
        ));
        let device = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_ID)
            .unwrap()
            .unwrap();
        let original = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_CIPHER)
            .unwrap()
            .unwrap();
        lock(&race_rows).push(crate::remote::LibraryDeviceRow {
            device_id: device.clone(),
            label_ciphertext: format!("\\x{}", hex(&unbase64(&original).unwrap())),
            registered_at: "2026-12-18T12:00:00+00:00".into(),
            revoked_at: Some("2026-12-19T12:00:00+00:00".into()),
        });

        let replacement = core.library_register_device("Ada’s hosted laptop").unwrap();
        assert_ne!(replacement, device);
        assert!(
            core.library_device_registration()
                .unwrap()
                .unwrap()
                .registered
        );
        let calls = lock(&registration_calls).clone();
        assert_eq!(calls.len(), 3);
        assert_eq!(calls[1].0, device);
        assert_eq!(calls[2].0, replacement);
    }

    #[test]
    fn hosted_device_rejection_reconciles_revoked_inventory() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let hosted = std::sync::Arc::new(Mutex::new(HostedServer {
            device_rejections: 1,
            ..HostedServer::default()
        }));
        let fake = AuthFake {
            device_rows: rows.clone(),
            hosted,
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let device = core.library_register_device("Ada’s hosted laptop").unwrap();
        let original = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_CIPHER)
            .unwrap()
            .unwrap();
        lock(&rows).push(crate::remote::LibraryDeviceRow {
            device_id: device,
            label_ciphertext: format!("\\x{}", hex(&unbase64(&original).unwrap())),
            registered_at: "2026-12-18T12:00:00+00:00".into(),
            revoked_at: Some("2026-12-19T12:00:00+00:00".into()),
        });

        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Rejected(ref rejection)) if rejection == "device_not_registered"
        ));
        assert!(core.library_device_registration().unwrap().is_none());
        assert_eq!(
            code(core.library_sync_metadata().unwrap_err()),
            "device_not_registered"
        );
    }

    #[test]
    fn renewed_hosted_device_rejection_reconciles_revoked_inventory() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let hosted = std::sync::Arc::new(Mutex::new(HostedServer {
            signed_out_feeds: 1,
            device_rejections: 1,
            ..HostedServer::default()
        }));
        let fake = AuthFake {
            device_rows: rows.clone(),
            hosted,
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let device = core.library_register_device("Ada’s hosted laptop").unwrap();
        let original = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_CIPHER)
            .unwrap()
            .unwrap();
        lock(&rows).push(crate::remote::LibraryDeviceRow {
            device_id: device,
            label_ciphertext: format!("\\x{}", hex(&unbase64(&original).unwrap())),
            registered_at: "2026-12-18T12:00:00+00:00".into(),
            revoked_at: Some("2026-12-19T12:00:00+00:00".into()),
        });

        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Rejected(ref rejection)) if rejection == "device_not_registered"
        ));
        assert!(core.library_device_registration().unwrap().is_none());
    }

    #[test]
    fn hosted_device_rejection_without_inventory_row_preserves_exact_registration() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let hosted = std::sync::Arc::new(Mutex::new(HostedServer {
            device_rejections: 1,
            ..HostedServer::default()
        }));
        let registration_failures = std::sync::Arc::new(Mutex::new(1usize));
        let fake = AuthFake {
            device_rows: rows,
            hosted,
            registration_failures: registration_failures.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        assert!(matches!(
            core.library_register_device("Ada’s hosted laptop"),
            Err(CoreError::Offline)
        ));
        assert!(
            !core
                .library_device_registration()
                .unwrap()
                .unwrap()
                .registered
        );

        assert!(matches!(
            core.library_sync_metadata(),
            Err(CoreError::Rejected(ref rejection)) if rejection == "device_not_registered"
        ));
        let registration = core.library_device_registration().unwrap().unwrap();
        assert!(!registration.registered);
        assert_eq!(registration.label, "Ada’s hosted laptop");
    }

    #[test]
    fn hosted_device_rename_recovers_before_a_newer_label_exactly() {
        let path =
            std::env::temp_dir().join(format!("dutiva-library-rename-{}.db", Uuid::new_v4()));
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let after_apply = std::sync::Arc::new(Mutex::new(1usize));
        let fake = AuthFake {
            rename_calls: calls.clone(),
            rename_after_apply_failures: after_apply.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open(&path, &[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let device = core.library_register_device("Ada’s hosted laptop").unwrap();
        assert!(matches!(
            core.library_rename_device(&device, "First rename"),
            Err(CoreError::Offline)
        ));
        assert_eq!(
            core.library_device_registration().unwrap().unwrap().label,
            "Ada’s hosted laptop"
        );
        drop(core);

        let fake = AuthFake {
            rename_calls: calls.clone(),
            rename_after_apply_failures: after_apply,
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open(&path, &[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.library_rename_device(&device, "Final rename").unwrap();

        let registration = core.library_device_registration().unwrap().unwrap();
        assert_eq!(registration.label, "Final rename");
        let calls = lock(&calls).clone();
        assert_eq!(calls.len(), 3);
        assert_eq!(
            calls[0], calls[1],
            "uncertain rename retry must be byte-for-byte"
        );
        assert_ne!(
            calls[1].1, calls[2].1,
            "the newer label is a later operation"
        );
        assert_ne!(
            calls[1].3, calls[2].3,
            "the newer label has its own ciphertext"
        );
        assert!(
            calls
                .iter()
                .all(|call| call.0 == device && call.2 == device)
        );
        let key = core.borrow().library_key().unwrap();
        assert_eq!(
            open_hosted_device_label(&key, &device, &calls[0].3).unwrap(),
            "First rename"
        );
        assert_eq!(
            open_hosted_device_label(&key, &device, &calls[2].3).unwrap(),
            "Final rename"
        );
        drop(core);
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(format!("{}-wal", path.display()));
        let _ = std::fs::remove_file(format!("{}-shm", path.display()));
    }

    #[test]
    fn library_sign_out_summary_distinguishes_places_and_waiting_work() {
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(AuthFake::default()),
        )
        .unwrap();
        let mut files = Files::new();
        let device_item = keep_into(&core, "device.txt", b"device only", &mut files);
        let own_item = keep_into(&core, "own.txt", b"own storage", &mut files);
        let synced_item = keep_into(&core, "synced.txt", b"dutiva sync", &mut files);
        core.borrow()
            .db()
            .conn
            .execute(
                "UPDATE shelf_items SET place = 'own' WHERE id = ?1",
                [&own_item.id],
            )
            .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        core.library_register_device("Ada’s hosted laptop").unwrap();
        core.shelf_set_place(&synced_item.id, "synced").unwrap();
        core.borrow()
            .db()
            .conn
            .execute(
                "INSERT INTO shelf_hosted_uploads \
                 (item_id, operation_id, expected_chunks, total_sealed_bytes) \
                 VALUES (?1, '00000000-0000-4000-8000-000000000001', 0, 0)",
                [&synced_item.id],
            )
            .unwrap();

        let summary = core.library_sign_out_summary().unwrap();
        assert_eq!(summary.device_items, 1);
        assert_eq!(summary.own_items, 1);
        assert_eq!(summary.synced_items, 1);
        assert_eq!(summary.waiting_work, 2);
        assert_eq!(device_item.place, "device");
    }

    #[test]
    fn library_sign_out_preserves_the_vault_and_registration() {
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            sign_out_calls: calls.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let device = core.library_register_device("Ada’s hosted laptop").unwrap();
        let mut files = Files::new();
        let item = keep_into(&core, "keep.txt", b"still here", &mut files);

        core.library_sign_out().unwrap();

        assert_eq!(core.signed_in_email().unwrap(), None);
        assert_eq!(
            core.library_device_registration().unwrap().unwrap().id,
            device
        );
        assert_eq!(
            core.shelf_item(&item.id).unwrap().unwrap().file_name,
            "keep.txt"
        );
        assert_eq!(lock(&calls).as_slice(), &["access"]);
        // Signing out again is already the terminal state, not a failure.
        core.library_sign_out().unwrap();
        assert_eq!(lock(&calls).len(), 1);
        // Preserving the owner marker still fails closed for another account:
        // safe sign-out must never become a way to overwrite a library that
        // may hold the only copy.
        assert!(matches!(
            core.verify_code("other@maple.ca", "123456").unwrap_err(),
            CoreError::Rejected(ref refusal) if refusal == "different_account"
        ));
    }

    #[test]
    fn library_sign_out_renews_an_expired_access_token_before_revocation() {
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            sign_out_calls: calls.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let mut session = crate::api::load_session(&core.borrow().db())
            .unwrap()
            .unwrap();
        session.expires_at = OffsetDateTime::now_utc().unix_timestamp() - 1;
        crate::api::save_test_session(&core.borrow().db(), &session).unwrap();

        core.library_sign_out().unwrap();

        assert_eq!(lock(&calls).as_slice(), &["renewed"]);
        assert_eq!(core.signed_in_email().unwrap(), None);
    }

    #[test]
    fn library_sign_out_renews_when_the_access_token_is_refused() {
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            sign_out_calls: calls.clone(),
            sign_out_refusals: std::sync::Arc::new(Mutex::new(1)),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();

        core.library_sign_out().unwrap();

        assert_eq!(lock(&calls).as_slice(), &["access", "renewed"]);
        assert_eq!(core.signed_in_email().unwrap(), None);
    }

    #[test]
    fn library_sign_out_keeps_the_session_when_a_fresh_token_is_still_refused() {
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            sign_out_calls: calls.clone(),
            sign_out_refusals: std::sync::Arc::new(Mutex::new(2)),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();

        assert!(matches!(
            core.library_sign_out().unwrap_err(),
            CoreError::Server(ref err) if err == "sign_out_refused"
        ));
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("ada@maple.ca")
        );
        assert_eq!(lock(&calls).as_slice(), &["access", "renewed"]);
    }

    #[test]
    fn library_sign_out_accepts_an_already_revoked_refresh_token() {
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            sign_out_calls: calls.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let mut session = crate::api::load_session(&core.borrow().db())
            .unwrap()
            .unwrap();
        session.expires_at = OffsetDateTime::now_utc().unix_timestamp() - 1;
        session.refresh_token = "stale".into();
        crate::api::save_test_session(&core.borrow().db(), &session).unwrap();

        core.library_sign_out().unwrap();

        assert!(lock(&calls).is_empty());
        assert_eq!(core.signed_in_email().unwrap(), None);
    }

    #[test]
    fn library_sign_out_keeps_the_session_when_revocation_is_uncertain() {
        let failures = std::sync::Arc::new(Mutex::new(1usize));
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            sign_out_calls: calls.clone(),
            sign_out_failures: failures,
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();

        assert!(matches!(
            core.library_sign_out().unwrap_err(),
            CoreError::Offline
        ));
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("ada@maple.ca")
        );

        core.library_sign_out().unwrap();
        assert_eq!(core.signed_in_email().unwrap(), None);
        assert_eq!(lock(&calls).len(), 2);
    }

    #[test]
    fn hosted_registration_refuses_an_independently_keyed_device_inventory() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            device_rows: rows.clone(),
            registration_calls: calls.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();

        let foreign_id = Uuid::new_v4().hyphenated().to_string();
        let foreign_key = SecretKey::from_bytes([8; 32]);
        let label_ad = format!("dutiva library hosted device v1:{foreign_id}");
        let sealed_label = crate::shelf_seal::seal(
            &foreign_key,
            &label_ad,
            &serde_json::to_vec(&serde_json::json!({
                "v": 1,
                "label": "A differently keyed tablet",
            }))
            .unwrap(),
        )
        .unwrap();
        lock(&rows).push(crate::remote::LibraryDeviceRow {
            device_id: foreign_id,
            label_ciphertext: format!("\\x{}", hex(&sealed_label)),
            registered_at: "2026-12-18T12:00:00+00:00".into(),
            revoked_at: None,
        });

        assert_eq!(
            code(core.library_register_device("This browser").unwrap_err()),
            "incompatible_devices"
        );
        assert!(lock(&calls).is_empty());
        assert!(core.library_device_registration().unwrap().is_none());

        // Because no wrongly keyed durable registration was written first,
        // adopting the account library's real recovery key leaves this empty
        // vault able to activate as a distinct compatible device.
        let recovery = crate::shelf_key::recovery_code(&SecretKey::from_bytes([8; 32]));
        core.shelf_adopt_recovery_code(&recovery).unwrap();
        assert!(core.library_register_device("This browser").is_ok());
        assert_eq!(lock(&calls).len(), 1);
    }

    #[test]
    fn hosted_device_registration_conflict_accepts_authenticated_inventory_evidence() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let raced = std::sync::Arc::new(Mutex::new(Vec::new()));
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let conflicts = std::sync::Arc::new(Mutex::new(1usize));
        let fake = AuthFake {
            device_rows: rows,
            registration_race_rows: raced.clone(),
            registration_calls: calls.clone(),
            registration_conflicts: conflicts.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        assert!(matches!(
            core.library_register_device("Ada’s hosted laptop"),
            Err(CoreError::Rejected(failure_code)) if failure_code == "device_conflict"
        ));
        let device = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_ID)
            .unwrap()
            .unwrap();
        let cipher = core
            .borrow()
            .db()
            .meta_get(HOSTED_DEVICE_CIPHER)
            .unwrap()
            .unwrap();
        // A rename or same-key registration can land between the pre-write
        // inventory proof and the byte-for-byte retry. The retry then
        // conflicts, but the authenticated row itself proves registration.
        lock(&raced).push(crate::remote::LibraryDeviceRow {
            device_id: device.clone(),
            label_ciphertext: format!("\\x{}", hex(&unbase64(&cipher).unwrap())),
            registered_at: "2026-12-18T12:00:00+00:00".into(),
            revoked_at: None,
        });
        *lock(&conflicts) = 1;

        assert_eq!(
            core.library_register_device("Ada’s hosted laptop").unwrap(),
            device
        );
        assert_eq!(lock(&calls).len(), 2);
        assert!(
            core.library_device_registration()
                .unwrap()
                .unwrap()
                .registered
        );
    }

    #[test]
    fn hosted_registration_rechecks_device_keys_after_a_racing_registration() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let raced = std::sync::Arc::new(Mutex::new(Vec::new()));
        let calls = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            device_rows: rows,
            registration_race_rows: raced.clone(),
            registration_calls: calls.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();

        let foreign_id = Uuid::new_v4().hyphenated().to_string();
        let foreign_key = SecretKey::from_bytes([8; 32]);
        let label_ad = format!("dutiva library hosted device v1:{foreign_id}");
        let sealed_label = crate::shelf_seal::seal(
            &foreign_key,
            &label_ad,
            &serde_json::to_vec(&serde_json::json!({
                "v": 1,
                "label": "A racing differently keyed tablet",
            }))
            .unwrap(),
        )
        .unwrap();
        lock(&raced).push(crate::remote::LibraryDeviceRow {
            device_id: foreign_id,
            label_ciphertext: format!("\\x{}", hex(&sealed_label)),
            registered_at: "2026-12-18T12:00:00+00:00".into(),
            revoked_at: None,
        });

        assert_eq!(
            code(core.library_register_device("This browser").unwrap_err()),
            "incompatible_devices"
        );
        let registration = core.library_device_registration().unwrap().unwrap();
        assert!(!registration.registered);
        assert_eq!(lock(&calls).len(), 1);

        // The owed exact retry must not continue into an inventory this key
        // cannot read; it fails before another network registration call.
        assert_eq!(
            code(core.library_register_device("This browser").unwrap_err()),
            "incompatible_devices"
        );
        assert_eq!(lock(&calls).len(), 1);
    }

    #[test]
    fn hosted_devices_open_only_authenticated_ciphertext_labels() {
        let rows = std::sync::Arc::new(Mutex::new(Vec::new()));
        let fake = AuthFake {
            device_rows: rows.clone(),
            ..AuthFake::default()
        };
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &LIB,
            Box::new(fake),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();

        let id = Uuid::new_v4().hyphenated().to_string();
        let key = SecretKey::from_bytes(LIB);
        let ad = format!("dutiva library hosted device v1:{id}");
        let sealed = crate::shelf_seal::seal(
            &key,
            &ad,
            &serde_json::to_vec(&serde_json::json!({
                "v": 1,
                "label": "Ada’s hosted laptop",
            }))
            .unwrap(),
        )
        .unwrap();
        lock(&rows).push(crate::remote::LibraryDeviceRow {
            device_id: id.clone(),
            label_ciphertext: format!("\\x{}", hex(&sealed)),
            registered_at: "2026-12-17T12:00:00+00:00".into(),
            revoked_at: None,
        });
        let devices = core.library_devices().unwrap();
        assert_eq!(
            devices,
            vec![LibraryDevice {
                id: id.clone(),
                label: "Ada’s hosted laptop".into(),
                registered_at: "2026-12-17T12:00:00+00:00".into(),
                revoked: false,
            }]
        );

        lock(&rows)[0].label_ciphertext = format!("\\x{}00", hex(&sealed));
        assert_eq!(code(core.library_devices().unwrap_err()), "unreadable");
    }

    /// A zip with stored entries, in the order given.
    fn zip(entries: &[(&str, &[u8])]) -> Vec<u8> {
        let mut out = Vec::new();
        let mut central = Vec::new();
        for (name, data) in entries {
            let at = out.len() as u32;
            let mut h = vec![
                0x50, 0x4B, 0x03, 0x04, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            ];
            h.extend((data.len() as u32).to_le_bytes());
            h.extend((data.len() as u32).to_le_bytes());
            h.extend((name.len() as u16).to_le_bytes());
            h.extend(0u16.to_le_bytes());
            out.extend(h);
            out.extend(name.as_bytes());
            out.extend(*data);
            let mut c = vec![
                0x50, 0x4B, 0x01, 0x02, 20, 0, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            ];
            c.extend((data.len() as u32).to_le_bytes());
            c.extend((data.len() as u32).to_le_bytes());
            c.extend((name.len() as u16).to_le_bytes());
            c.extend([0u8; 12]);
            c.extend(at.to_le_bytes());
            c.extend(name.as_bytes());
            central.extend(c);
        }
        let start = out.len() as u32;
        let size = central.len() as u32;
        out.extend(central);
        out.extend([0x50, 0x4B, 0x05, 0x06, 0, 0, 0, 0]);
        out.extend((entries.len() as u16).to_le_bytes());
        out.extend((entries.len() as u16).to_le_bytes());
        out.extend(size.to_le_bytes());
        out.extend(start.to_le_bytes());
        out.extend(0u16.to_le_bytes());
        out
    }

    fn book() -> Vec<u8> {
        zip(&[
            ("mimetype", b"application/epub+zip"),
            (
                "META-INF/container.xml",
                br#"<?xml version="1.0"?><container><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>"#,
            ),
            (
                "OEBPS/content.opf",
                br#"<package><metadata><dc:title>The Quiet Harbour</dc:title><dc:creator>Anne Tremblay</dc:creator></metadata><manifest><item id="c1" href="one.xhtml" media-type="application/xhtml+xml"/><item id="c2" href="two%20b.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="c1"/><itemref idref="c2"/></spine></package>"#,
            ),
            (
                "OEBPS/one.xhtml",
                b"<html><head><title>x</title><style>p{}</style></head><body><h1>Arrival</h1><p>The ferry came in at dawn &amp; the gulls rose.</p></body></html>",
            ),
            (
                "OEBPS/two b.xhtml",
                b"<html><body><h2>Lighthouse</h2><p>A keeper named Odile.</p><p>Fog.</p></body></html>",
            ),
        ])
    }

    #[test]
    fn kinds_come_from_the_bytes() {
        let mp4 = b"\0\0\0\x18ftypisom\0\0\0\0isomavc1";
        let m4a = b"\0\0\0\x18ftypM4A \0\0\0\0";
        let cases: Vec<(&[u8], &str, &str, bool)> = vec![
            (b"%PDF-1.7\n", "document", "application/pdf", true),
            (mp4, "video", "video/mp4", true),
            (m4a, "audio", "audio/mp4", true),
            (
                b"\x1A\x45\xDF\xA3\x9F\x42\x86\x81\x01\x42\x82\x84webm",
                "video",
                "video/webm",
                true,
            ),
            (
                b"\x1A\x45\xDF\xA3\x9F\x42\x86\x81\x01\x42\x82\x88matroska",
                "video",
                "video/x-matroska",
                false,
            ),
            (b"ID3\x04\0\0\0\0\0\0", "audio", "audio/mpeg", true),
            (&[0xFF, 0xFB, 0x90, 0x64], "audio", "audio/mpeg", true),
            (&[0xFF, 0xF1, 0x50, 0x80], "audio", "audio/aac", true),
            (
                b"OggS\0\x02\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\x01\x13OpusHead",
                "audio",
                "audio/ogg",
                true,
            ),
            (b"fLaC\0\0\0\x22", "audio", "audio/flac", true),
            (b"RIFF\0\0\0\0WAVEfmt ", "audio", "audio/wav", false),
            (b"RIFF\0\0\0\0WEBPVP8 ", "image", "image/webp", true),
            (&[0xFF, 0xD8, 0xFF, 0xE0], "image", "image/jpeg", true),
            (b"\x89PNG\r\n\x1a\n\0\0", "image", "image/png", true),
            (b"GIF89a\x01\0", "image", "image/gif", true),
            (
                b"WEBVTT\n\n00:00.000 --> 00:01.000\nHi",
                "document",
                "text/vtt",
                true,
            ),
            (
                b"1\n00:00:01,000 --> 00:00:02,000\nHello\n",
                "document",
                "application/x-subrip",
                true,
            ),
            (
                "Une note, en fran\u{e7}ais.\n".as_bytes(),
                "document",
                "text/plain",
                true,
            ),
            (
                &[0x00, 0x01, 0x02, 0x03, 0xFE],
                "other",
                "application/octet-stream",
                false,
            ),
        ];
        for (bytes, kind, mime, playable) in cases {
            let got = sniff(bytes);
            assert_eq!(
                (got.kind, got.mime, got.playable),
                (kind, mime, playable),
                "{mime}"
            );
        }
        assert_eq!(sniff(&book()).mime, "application/epub+zip");
        let docx = zip(&[
            ("[Content_Types].xml", b"<Types/>"),
            ("word/document.xml", b"<w:document/>"),
        ]);
        assert_eq!(sniff(&docx).mime, DOCX);
    }

    #[test]
    fn the_name_never_decides() {
        let core = library();
        let (item, _) = keep(&core, "holiday.mp4", b"just some words, not a film\n");
        assert_eq!(
            (item.kind.as_str(), item.mime.as_str()),
            ("document", "text/plain")
        );
        assert_eq!(item.title, "holiday");
    }

    #[test]
    fn a_kept_file_comes_back_whole() {
        let core = library();
        let bytes: Vec<u8> = (0..(2 * CHUNK as usize + 12_345))
            .map(|i| (i % 251) as u8)
            .collect();
        let (item, file) = keep(&core, "C:\\scans\\data.bin", &bytes);
        assert_eq!(item.format, 2);
        assert_eq!(item.size, bytes.len() as u64);
        assert_eq!(item.file_name, "data.bin");
        assert_eq!(item.place, "device");
        assert_eq!(read_back(&core, &item, &file), bytes);
    }

    #[test]
    fn another_items_chunk_does_not_open() {
        let core = library();
        let (a, files_a) = keep(&core, "a.txt", b"first file");
        let (b, _) = keep(&core, "b.txt", b"other file");
        let piece = &core.shelf_pieces(&a.id).unwrap()[0];
        let sealed = &files_a[&piece.file];
        assert_eq!(
            code(core.shelf_open_piece(&b.id, 0, sealed).unwrap_err()),
            "unreadable"
        );
        let mut changed = sealed.clone();
        changed[30] ^= 1;
        assert_eq!(
            code(core.shelf_open_piece(&a.id, 0, &changed).unwrap_err()),
            "unreadable"
        );
        assert_eq!(
            code(core.shelf_open_piece(&a.id, 9, sealed).unwrap_err()),
            "not_found"
        );
    }

    #[test]
    fn a_library_keeps_a_chunk_once_and_lets_it_go_last() {
        let core = library();
        let film: Vec<u8> = (0..(3 << 20))
            .map(|i: u32| (i.wrapping_mul(2_654_435_761) >> 13) as u8)
            .collect();
        let mut files = Files::new();
        let a = keep_into(&core, "film.bin", &film, &mut files);
        let after_one = files.len();
        let stored_one = core.shelf_usage().unwrap().stored;
        // The same film again: nothing new to keep, nothing more stored.
        let im = core
            .shelf_import_begin("copy.bin", film.len() as u64, &film[..SNIFF_LEN])
            .unwrap();
        let mut new = 0;
        for (i, slice) in film.chunks(CHUNK as usize).enumerate() {
            new += core
                .shelf_import_chunk(&im.id, i as u32, slice)
                .unwrap()
                .len();
        }
        new += core.shelf_import_flush(&im.id).unwrap().len();
        let b = core.shelf_import_finish(&im.id).unwrap();
        assert_eq!(new, 0);
        let usage = core.shelf_usage().unwrap();
        assert_eq!(usage.stored, stored_one);
        assert_eq!(usage.bytes, 2 * film.len() as u64, "both count as files");
        assert_eq!(read_back(&core, &b, &files), film);
        assert_eq!(core.shelf_files().unwrap().len(), after_one);
        // Deleting one lets nothing go; deleting both lets every chunk go.
        core.shelf_delete(&a.id).unwrap();
        assert_eq!(
            core.shelf_delete_forever(&a.id).unwrap(),
            Vec::<String>::new()
        );
        assert_eq!(read_back(&core, &b, &files), film);
        core.shelf_delete(&b.id).unwrap();
        let mut gone = core.shelf_delete_forever(&b.id).unwrap();
        gone.sort();
        let mut kept: Vec<String> = files.keys().cloned().collect();
        kept.sort();
        assert_eq!(gone, kept);
        assert_eq!(core.shelf_usage().unwrap().stored, 0);
        assert_eq!(core.shelf_files().unwrap().len(), 0);
    }

    #[test]
    fn a_shelf1_item_is_still_read_and_let_go() {
        let core = library();
        // A shelf@1 item, as the first testing builds kept it.
        let bytes = b"kept by an earlier build".to_vec();
        let id = Uuid::new_v4();
        let header = Header::new(bytes.len() as u64).unwrap();
        let file_key = SecretKey::generate().unwrap();
        let sealed = shelf_crypt::seal_chunk(&file_key, &header, &id, 0, &bytes).unwrap();
        let wrapped =
            shelf_crypt::wrap_file_key(&SecretKey::from_bytes(LIB), &id, &file_key).unwrap();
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
        let files: Files = [(format!("{id}.shelf"), sealed)].into();
        assert_eq!(read_back(&core, &item, &files), bytes);
        assert_eq!(core.shelf_files().unwrap(), vec![format!("{id}.shelf")]);
        assert_eq!(core.shelf_usage().unwrap().stored, bytes.len() as u64 + 16);
        core.shelf_delete(&item.id).unwrap();
        assert_eq!(
            core.shelf_delete_forever(&item.id).unwrap(),
            vec![format!("{id}.shelf")]
        );
    }

    #[test]
    fn an_import_under_way_keeps_its_chunks_from_a_sweep() {
        let core = library();
        let data = vec![3u8; 600 << 10];
        let mut files = Files::new();
        let a = keep_into(&core, "a.bin", &data, &mut files);
        // A second import of the same bytes is under way, relying on a's
        // chunks, when a is deleted for good.
        let im = core
            .shelf_import_begin("b.bin", data.len() as u64, &data[..SNIFF_LEN])
            .unwrap();
        assert_eq!(core.shelf_import_chunk(&im.id, 0, &data).unwrap().len(), 0);
        core.shelf_delete(&a.id).unwrap();
        let gone = core.shelf_delete_forever(&a.id).unwrap();
        // What b had already cut stays; its last, uncut chunk may go, and
        // is sealed again when b flushes.
        assert!(gone.len() <= 1, "{gone:?}");
        for g in &gone {
            files.remove(g);
        }
        for f in core.shelf_import_flush(&im.id).unwrap() {
            files.insert(f.name, f.bytes);
        }
        let b = core.shelf_import_finish(&im.id).unwrap();
        assert_eq!(read_back(&core, &b, &files), data);
    }

    #[test]
    fn imports_go_in_order_and_whole() {
        let core = library();
        let bytes = vec![7u8; CHUNK as usize + 10];
        let im = core
            .shelf_import_begin("x", bytes.len() as u64, &bytes[..16])
            .unwrap();
        assert_eq!((im.slices, im.slice_size), (2, CHUNK));
        let err = core
            .shelf_import_chunk(&im.id, 1, &bytes[CHUNK as usize..])
            .unwrap_err();
        assert_eq!(code(err), "out_of_order");
        let err = core
            .shelf_import_chunk(&im.id, 0, &bytes[..10])
            .unwrap_err();
        assert_eq!(code(err), "too_large", "a slice of the wrong length");
        core.shelf_import_chunk(&im.id, 0, &bytes[..CHUNK as usize])
            .unwrap();
        assert_eq!(
            code(core.shelf_import_flush(&im.id).unwrap_err()),
            "incomplete"
        );
        assert_eq!(
            code(core.shelf_import_finish(&im.id).unwrap_err()),
            "incomplete"
        );
        core.shelf_import_chunk(&im.id, 1, &bytes[CHUNK as usize..])
            .unwrap();
        assert_eq!(
            code(core.shelf_import_finish(&im.id).unwrap_err()),
            "incomplete",
            "not flushed"
        );
        core.shelf_import_cancel(&im.id);
        assert_eq!(
            code(core.shelf_import_finish(&im.id).unwrap_err()),
            "no_import"
        );
        assert_eq!(
            code(core.shelf_import_begin("e", 0, &[]).unwrap_err()),
            "empty_file"
        );
        let err = core
            .shelf_import_begin("big", MAX_SIZE + 1, &[0])
            .unwrap_err();
        assert_eq!(code(err), "too_large");
        assert_eq!(core.shelf_items(&ShelfFilter::default()).unwrap().len(), 0);
    }

    #[test]
    fn a_recovery_code_restores_an_empty_vaults_key() {
        let source = library();
        let recovery = source.shelf_recovery_code().unwrap();
        assert_eq!(
            LibraryCore::shelf_recovery_key_bytes(&recovery).unwrap(),
            LIB
        );
        assert_eq!(
            code(LibraryCore::shelf_recovery_key_bytes("DLR1-AAAA").unwrap_err()),
            "bad_code"
        );

        let restored =
            LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &[7; 32]).unwrap();
        restored.shelf_adopt_recovery_code(&recovery).unwrap();
        assert_eq!(restored.shelf_recovery_code().unwrap(), recovery);
        let (item, files) = keep(&restored, "restored.txt", b"restored bytes");
        assert_eq!(read_back(&restored, &item, &files), b"restored bytes");
    }

    #[test]
    fn a_device_transfer_moves_the_key_without_exposing_it() {
        let source = library();
        let target =
            LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &[7; 32]).unwrap();
        let invitation = target.shelf_transfer_begin().unwrap();
        let offer = source.shelf_transfer_offer(&invitation).unwrap();
        assert_ne!(offer, source.shelf_recovery_code().unwrap());
        assert_eq!(
            code(target.shelf_transfer_accept("DLT2-AAAA").unwrap_err()),
            "bad_code"
        );
        // A well-formed reply sealed for someone else may be tried again:
        // only successful adoption is the invitation's one use.
        let other_target =
            LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &[7; 32]).unwrap();
        let other_invitation = other_target.shelf_transfer_begin().unwrap();
        let wrong_offer = source.shelf_transfer_offer(&other_invitation).unwrap();
        assert_eq!(
            code(target.shelf_transfer_accept(&wrong_offer).unwrap_err()),
            "bad_transfer"
        );
        target.shelf_transfer_accept(&offer).unwrap();
        assert_eq!(
            target.shelf_recovery_code().unwrap(),
            source.shelf_recovery_code().unwrap()
        );
        assert_eq!(
            code(target.shelf_transfer_accept(&offer).unwrap_err()),
            "no_transfer"
        );
    }

    fn file_path(name: &str) -> (std::path::PathBuf, std::path::PathBuf) {
        let dir = std::env::temp_dir().join(format!("dutiva-shelf-{}", Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        (dir.join(name), dir)
    }

    #[test]
    fn a_legacy_store_key_migrates_without_letting_a_wrong_library_key_rekey() {
        let (path, dir) = file_path("library.db");
        let legacy = [7; 32];
        let wrong = [3; 32];
        {
            let store = Store::open(&path, &legacy).unwrap();
            let core = LibraryCore::with_store(store, &LIB).unwrap();
            keep(&core, "legacy.txt", b"legacy words");
            // Simulate a vault written before key-check probes existed.
            core.core.db().meta_set(KEY_CHECK, None).unwrap();
        }

        assert_eq!(
            code(LibraryCore::open(&path, &legacy, &wrong).err().unwrap()),
            "wrong_key"
        );
        // The failed opening validated first: the vault is still under its
        // legacy store key, not the wrong key's derived one.
        assert!(Store::open(&path, &legacy).is_ok());

        let migrated = LibraryCore::open(&path, &legacy, &LIB).unwrap();
        assert_eq!(
            migrated.shelf_items(&ShelfFilter::default()).unwrap()[0].title,
            "legacy"
        );
        assert!(matches!(
            Store::open(&path, &legacy),
            Err(CoreError::StoreLocked)
        ));
        Store::open(
            &path,
            &crate::shelf_key::store_key(&SecretKey::from_bytes(LIB)),
        )
        .unwrap();
        // Once migrated, the platform's old random store key is no longer
        // needed: the recovery library key alone derives the metadata key.
        LibraryCore::open(&path, &[8; 32], &LIB).unwrap();
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn adoption_rekeys_an_empty_vault_to_the_adopted_library_key() {
        let (path, dir) = file_path("library.db");
        let first = [4; 32];
        let adopted = [5; 32];
        let recovery = crate::shelf_key::recovery_code(&SecretKey::from_bytes(adopted));
        {
            let core = LibraryCore::open(&path, &[7; 32], &first).unwrap();
            core.shelf_adopt_recovery_code(&recovery).unwrap();
        }
        assert_eq!(
            code(LibraryCore::open(&path, &[7; 32], &first).err().unwrap()),
            "wrong_key"
        );
        let core = LibraryCore::open(&path, &[8; 32], &adopted).unwrap();
        assert_eq!(core.shelf_recovery_code().unwrap(), recovery);
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn a_probe_staged_before_rekey_finishes_an_interrupted_adoption() {
        let (path, dir) = file_path("library.db");
        let first = [4; 32];
        let adopted = [5; 32];
        {
            let core = LibraryCore::open(&path, &[7; 32], &first).unwrap();
            let adopted_key = SecretKey::from_bytes(adopted);
            LibraryCore::write_probe(&core.core.db(), &adopted_key, KEY_CHECK_PENDING).unwrap();
            core.core
                .db()
                .rekey(&crate::shelf_key::store_key(&adopted_key))
                .unwrap();
            // Drop here, before the pending probe is promoted: the process
            // was interrupted in the one window rekey cannot make atomic.
        }
        let core = LibraryCore::open(&path, &[8; 32], &adopted).unwrap();
        assert_eq!(core.core.db().meta_get(KEY_CHECK_PENDING).unwrap(), None);
        assert!(LibraryCore::probe_matches(
            &SecretKey::from_bytes(adopted),
            &core.core.db().meta_get(KEY_CHECK).unwrap().unwrap()
        ));
        let _ = std::fs::remove_dir_all(dir);
    }

    #[cfg(feature = "shelf_own")]
    #[test]
    fn key_adoption_refuses_to_wait_behind_own_sync() {
        let source = library();
        let recovery = source.shelf_recovery_code().unwrap();
        let target =
            LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &[7; 32]).unwrap();
        let _syncing = lock(&target.core.shelf.own_sync);
        assert_eq!(
            code(target.shelf_adopt_recovery_code(&recovery).unwrap_err()),
            "busy"
        );
    }

    #[test]
    fn hosted_sign_in_alone_does_not_block_key_adoption() {
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &[7; 32],
            Box::new(AuthFake::default()),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let recovery = crate::shelf_key::recovery_code(&SecretKey::from_bytes([8; 32]));

        core.shelf_adopt_recovery_code(&recovery).unwrap();

        assert_eq!(core.shelf_recovery_code().unwrap(), recovery);
        assert_eq!(
            core.signed_in_email().unwrap().as_deref(),
            Some("ada@maple.ca")
        );
    }

    #[test]
    fn hosted_registration_refuses_to_race_key_adoption() {
        let core = LibraryCore::with_store_remote(
            Store::open_in_memory(&[1; 32]).unwrap(),
            &[7; 32],
            Box::new(AuthFake::default()),
        )
        .unwrap();
        core.verify_code("ada@maple.ca", "123456").unwrap();
        let _key_lifecycle = lock(&core.core.shelf.key_lifecycle);

        assert_eq!(
            code(
                core.library_register_device("Ada’s hosted laptop")
                    .unwrap_err()
            ),
            "busy"
        );
    }

    #[test]
    fn hosted_device_registration_counts_as_library_content_for_adoption() {
        let (core, _hosted) = hosted_sync_core();
        let recovery = crate::shelf_key::recovery_code(&SecretKey::from_bytes([8; 32]));

        assert_eq!(
            code(core.shelf_adopt_recovery_code(&recovery).unwrap_err()),
            "not_empty"
        );
    }

    #[test]
    fn hosted_sync_cursor_counts_as_library_content_for_adoption() {
        let target =
            LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &[7; 32]).unwrap();
        target
            .core
            .db()
            .conn
            .execute("UPDATE shelf_hosted_cursor SET cursor = 1", [])
            .unwrap();
        let recovery = crate::shelf_key::recovery_code(&SecretKey::from_bytes([8; 32]));

        assert_eq!(
            code(target.shelf_adopt_recovery_code(&recovery).unwrap_err()),
            "not_empty"
        );
    }

    #[test]
    fn hosted_collection_sync_state_counts_as_library_content_for_adoption() {
        let source = library();
        let recovery = source.shelf_recovery_code().unwrap();
        let target =
            LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &[7; 32]).unwrap();
        let coll = target.shelf_save_collection(None, "Letters").unwrap();
        target.shelf_delete_collection(&coll.id).unwrap();
        assert_eq!(
            code(target.shelf_adopt_recovery_code(&recovery).unwrap_err()),
            "not_empty"
        );
    }

    #[test]
    fn hosted_item_and_upload_evidence_count_as_library_content_for_adoption() {
        let source = library();
        let recovery = source.shelf_recovery_code().unwrap();
        let target =
            LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &[7; 32]).unwrap();
        target
            .core
            .db()
            .conn
            .execute(
                "INSERT INTO shelf_hosted_items (id, dirty, deleted, local_stamp)                 VALUES ('00000000-0000-4000-8000-000000000099', 1, 2, '2026-12-01T00:00:00Z')",
                [],
            )
            .unwrap();
        assert_eq!(
            code(target.shelf_adopt_recovery_code(&recovery).unwrap_err()),
            "not_empty"
        );

        let target =
            LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &[7; 32]).unwrap();
        target
            .core
            .db()
            .conn
            .execute(
                "INSERT INTO shelf_hosted_uploads                 (item_id, operation_id, expected_chunks, total_sealed_bytes)                 VALUES ('00000000-0000-4000-8000-000000000099',                 '00000000-0000-4000-8000-000000000001', 1, 43)",
                [],
            )
            .unwrap();
        assert_eq!(
            code(target.shelf_adopt_recovery_code(&recovery).unwrap_err()),
            "not_empty"
        );
    }

    #[test]
    fn transfer_never_replaces_a_library_that_holds_anything() {
        let source = library();
        let target =
            LibraryCore::with_store(Store::open_in_memory(&[1; 32]).unwrap(), &[7; 32]).unwrap();
        assert_eq!(
            code(target.shelf_transfer_offer("DLT1-AAAA").unwrap_err()),
            "bad_code"
        );
        let invitation = target.shelf_transfer_begin().unwrap();
        keep(&target, "already-here.txt", b"already here");
        let offer = source.shelf_transfer_offer(&invitation).unwrap();
        assert_eq!(
            code(target.shelf_transfer_accept(&offer).unwrap_err()),
            "not_empty"
        );
        assert_eq!(
            code(target.shelf_transfer_begin().unwrap_err()),
            "not_empty"
        );
    }

    #[test]
    fn only_its_own_library_key_opens_it() {
        let path = std::env::temp_dir().join(format!("dutiva-shelf-{}.db", Uuid::new_v4()));
        {
            let core = LibraryCore::open(&path, &[1; 32], &LIB).unwrap();
            keep(&core, "a.txt", b"hello");
        }
        let err = LibraryCore::open(&path, &[1; 32], &[8; 32]).err().unwrap();
        assert_eq!(code(err), "wrong_key");
        let core = LibraryCore::open(&path, &[1; 32], &LIB).unwrap();
        assert_eq!(core.shelf_items(&ShelfFilter::default()).unwrap().len(), 1);
        drop(core);
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn the_owned_facade_opens_and_keeps_a_file() {
        let path = std::env::temp_dir().join(format!("dutiva-library-{}.db", Uuid::new_v4()));
        let core = LibraryCore::open(&path, &[1; 32], &LIB).unwrap();
        let bytes = b"the owned facade keeps this";
        let im = core
            .shelf_import_begin("owned.txt", bytes.len() as u64, bytes)
            .unwrap();
        for f in core.shelf_import_chunk(&im.id, 0, bytes).unwrap() {
            drop(f);
        }
        for f in core.shelf_import_flush(&im.id).unwrap() {
            drop(f);
        }
        let item = core.shelf_import_finish(&im.id).unwrap();
        assert_eq!(item.title, "owned");
        assert_eq!(core.shelf_items(&ShelfFilter::default()).unwrap().len(), 1);
        drop(core);
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn search_finds_words_inside_files() {
        let core = library();
        let words = "Le notaire a confirm\u{e9} la succession.";
        let (letter, _) = keep(&core, "letter.txt", words.as_bytes());
        keep(&core, "list.txt", b"eggs, flour, butter");
        let hits = core.shelf_search("notaire confirme").unwrap();
        assert_eq!(hits.len(), 1, "diacritics are folded, prefixes match");
        assert_eq!(hits[0].item.id, letter.id);
        assert!(hits[0].snippet.contains("notaire"));
        assert_eq!(core.shelf_search("  \"*) ").unwrap().len(), 0);
        core.shelf_update(
            &letter.id,
            ShelfEdit {
                title: "Estate letter".into(),
                tags: vec!["family".into()],
                notes: String::new(),
                author: None,
            },
        )
        .unwrap();
        assert_eq!(core.shelf_search("famil").unwrap().len(), 1);
        assert_eq!(core.shelf_search("estate").unwrap().len(), 1);
        assert_eq!(
            core.shelf_search("notaire").unwrap().len(),
            1,
            "the file's words stay"
        );
        core.shelf_delete(&letter.id).unwrap();
        assert_eq!(core.shelf_search("notaire").unwrap().len(), 0);
    }

    #[test]
    fn an_epub_is_a_book_with_its_chapters() {
        let core = library();
        let bytes = book();
        let (item, file) = keep(&core, "harbour.epub", &bytes);
        assert_eq!(item.kind, "book");
        assert!(item.playable);
        assert_eq!(item.title, "The Quiet Harbour");
        assert_eq!(item.author.as_deref(), Some("Anne Tremblay"));
        let chapters = core
            .shelf_book_chapters(&read_back(&core, &item, &file))
            .unwrap();
        assert_eq!(chapters.len(), 2);
        assert_eq!(chapters[0].title, "Arrival");
        assert!(chapters[0].text.contains("dawn & the gulls"));
        assert!(!chapters[0].text.contains("p{}"));
        assert_eq!(
            chapters[1].text,
            "Lighthouse\n\nA keeper named Odile.\n\nFog."
        );
        assert_eq!(core.shelf_search("odile").unwrap().len(), 1);
        let err = core.shelf_book_chapters(b"not a book").unwrap_err();
        assert_eq!(code(err), "unreadable");
    }

    #[test]
    fn an_image_gets_a_small_thumbnail() {
        let core = library();
        let img = image::RgbImage::from_pixel(800, 600, image::Rgb([200, 40, 40]));
        let mut png = Vec::new();
        image::DynamicImage::ImageRgb8(img)
            .write_to(&mut std::io::Cursor::new(&mut png), image::ImageFormat::Png)
            .unwrap();
        let (item, _) = keep(&core, "red.png", &png);
        assert_eq!(item.kind, "image");
        assert!(item.has_thumbnail);
        let thumb = core.shelf_thumbnail(&item.id).unwrap().unwrap();
        let t = image::load_from_memory(&thumb).unwrap();
        assert_eq!((t.width(), t.height()), (320, 240));
    }

    #[test]
    fn recently_deleted_keeps_thirty_days() {
        let core = library();
        let (a, _) = keep(&core, "a.txt", b"a");
        let (b, _) = keep(&core, "b.txt", b"b");
        assert_eq!(code(core.shelf_restore(&a.id).unwrap_err()), "not_deleted");
        assert_eq!(
            code(core.shelf_delete_forever(&a.id).unwrap_err()),
            "not_deleted"
        );
        core.shelf_delete(&a.id).unwrap();
        core.shelf_delete(&b.id).unwrap();
        assert_eq!(core.shelf_items(&ShelfFilter::default()).unwrap().len(), 0);
        let deleted = core.shelf_deleted().unwrap();
        assert_eq!(deleted.len(), 2);
        let at = OffsetDateTime::parse(deleted[0].deleted_at.as_ref().unwrap(), &Rfc3339).unwrap();
        let purge = OffsetDateTime::parse(deleted[0].purge_at.as_ref().unwrap(), &Rfc3339).unwrap();
        assert_eq!(purge - at, time::Duration::days(30));
        core.shelf_restore(&a.id).unwrap();
        assert_eq!(core.shelf_items(&ShelfFilter::default()).unwrap().len(), 1);
        // b has waited its 30 days.
        let long_ago = (OffsetDateTime::now_utc() - time::Duration::days(31))
            .format(&Rfc3339)
            .unwrap();
        core.borrow()
            .db()
            .conn
            .execute(
                "UPDATE shelf_items SET deleted_at = ?2 WHERE id = ?1",
                params![b.id, long_ago],
            )
            .unwrap();
        assert_eq!(core.shelf_sweep().unwrap().len(), 1, "b's one chunk");
        assert!(core.shelf_item(&b.id).unwrap().is_none());
        assert_eq!(core.shelf_sweep().unwrap().len(), 0);
        core.shelf_delete(&a.id).unwrap();
        assert_eq!(
            core.shelf_delete_forever(&a.id).unwrap().len(),
            1,
            "its one chunk"
        );
        let empty = core.shelf_usage().unwrap();
        assert_eq!(
            (
                empty.items,
                empty.bytes,
                empty.deleted_items,
                empty.deleted_bytes,
                empty.stored
            ),
            (0, 0, 0, 0, 0)
        );
    }

    #[cfg(feature = "agent")]
    #[test]
    fn alma_duplicate_cleanup_never_deletes_forever() {
        let core = library();
        let bytes = b"the same book";
        let (first, _) = keep(&core, "first.txt", bytes);
        let (copy, _) = keep(&core, "copy.txt", bytes);
        let shelf = core.borrow();
        let candidate = shelf
            .shelf_candidates()
            .unwrap()
            .into_iter()
            .find(|c| c.action == SHELF_TRASH_DUPLICATE)
            .unwrap();
        assert_eq!(candidate.kind, "organize");
        let undo = shelf
            .shelf_agent_do(SHELF_TRASH_DUPLICATE, &candidate.payload)
            .unwrap();
        let trashed = shelf.shelf_item(&copy.id).unwrap().unwrap();
        assert!(
            trashed.deleted_at.is_some(),
            "the copy is only in Recently deleted"
        );
        assert_eq!(undo["restore"].as_str().unwrap(), copy.id);
        assert!(
            shelf
                .shelf_agent_can_undo(SHELF_TRASH_DUPLICATE, &undo)
                .unwrap()
        );
        shelf
            .shelf_agent_undo(SHELF_TRASH_DUPLICATE, &undo)
            .unwrap();
        assert!(
            shelf
                .shelf_item(&copy.id)
                .unwrap()
                .unwrap()
                .deleted_at
                .is_none(),
            "undo brings the copy back"
        );
        assert!(shelf.shelf_item(&first.id).unwrap().is_some());
        // A later delete is the person's own act, even when it is the same
        // item: the old proposal must not resurrect it.
        core.shelf_delete(&copy.id).unwrap();
        assert!(
            !shelf
                .shelf_agent_can_undo(SHELF_TRASH_DUPLICATE, &undo)
                .unwrap()
        );
        assert!(
            shelf
                .shelf_agent_undo(SHELF_TRASH_DUPLICATE, &undo)
                .is_err()
        );
    }

    #[cfg(feature = "agent")]
    #[test]
    fn alma_collection_undo_stops_once_the_person_changes_it() {
        let core = library();
        let mut ids = Vec::new();
        for n in 0..AUTHOR_MIN {
            let (item, _) = keep(&core, &format!("b{n}.txt"), format!("book {n}").as_bytes());
            core.shelf_update(
                &item.id,
                ShelfEdit {
                    title: item.title.clone(),
                    tags: Vec::new(),
                    notes: String::new(),
                    author: Some("Odile Bever".into()),
                },
            )
            .unwrap();
            ids.push(item.id);
        }
        let shelf = core.borrow();
        let candidate = shelf
            .shelf_candidates()
            .unwrap()
            .into_iter()
            .find(|c| c.action == SHELF_COLLECT_AUTHOR)
            .unwrap();
        let undo = shelf
            .shelf_agent_do(SHELF_COLLECT_AUTHOR, &candidate.payload)
            .unwrap();
        assert!(
            shelf
                .shelf_agent_can_undo(SHELF_COLLECT_AUTHOR, &undo)
                .unwrap()
        );
        // One membership the person added afterwards is theirs, not Alma's:
        // undoing must not carry it away with the collection.
        let (extra, _) = keep(&core, "extra.txt", b"extra");
        core.shelf_set_in_collection(&extra.id, undo["collection"].as_str().unwrap(), true)
            .unwrap();
        assert!(
            !shelf
                .shelf_agent_can_undo(SHELF_COLLECT_AUTHOR, &undo)
                .unwrap()
        );
        assert!(shelf.shelf_agent_undo(SHELF_COLLECT_AUTHOR, &undo).is_err());
        assert!(
            shelf
                .shelf_collections()
                .unwrap()
                .iter()
                .any(|c| c.id == undo["collection"].as_str().unwrap())
        );
        // Take the person's addition back out and the action is exactly as
        // Alma left it, so undo still works.
        core.shelf_set_in_collection(&extra.id, undo["collection"].as_str().unwrap(), false)
            .unwrap();
        shelf.shelf_agent_undo(SHELF_COLLECT_AUTHOR, &undo).unwrap();
        assert_eq!(
            shelf.shelf_collections().unwrap(),
            Vec::<crate::shelf::ShelfCollection>::new()
        );
        assert_eq!(ids.len(), AUTHOR_MIN);
    }

    #[test]
    fn collections_hold_items_of_any_kind() {
        let core = library();
        let (a, _) = keep(&core, "a.txt", b"a");
        let (b, _) = keep(&core, "b.png", b"\x89PNG\r\n\x1a\nnot really");
        let trip = core.shelf_save_collection(None, "  Trip   2026 ").unwrap();
        assert_eq!(trip.name, "Trip 2026");
        let err = core.shelf_save_collection(None, "trip 2026").unwrap_err();
        assert_eq!(code(err), "name_taken");
        assert_eq!(
            code(core.shelf_save_collection(None, " ").unwrap_err()),
            "blank_name"
        );
        let long = "x".repeat(MAX_COLLECTION + 1);
        assert_eq!(
            code(core.shelf_save_collection(None, &long).unwrap_err()),
            "too_long"
        );
        core.shelf_set_in_collection(&a.id, &trip.id, true).unwrap();
        core.shelf_set_in_collection(&b.id, &trip.id, true).unwrap();
        core.shelf_set_in_collection(&b.id, &trip.id, true).unwrap();
        let filter = ShelfFilter {
            collection: Some(trip.id.clone()),
            ..ShelfFilter::default()
        };
        assert_eq!(core.shelf_items(&filter).unwrap().len(), 2);
        assert_eq!(
            core.shelf_item(&a.id).unwrap().unwrap().collections,
            vec![trip.id.clone()]
        );
        core.shelf_delete(&b.id).unwrap();
        assert_eq!(core.shelf_collections().unwrap()[0].items, 1);
        core.shelf_restore(&b.id).unwrap();
        assert_eq!(
            core.shelf_collections().unwrap()[0].items,
            2,
            "back in its collection"
        );
        let renamed = core.shelf_save_collection(Some(&trip.id), "Trip").unwrap();
        assert_eq!(renamed.id, trip.id);
        core.shelf_delete_collection(&trip.id).unwrap();
        assert_eq!(core.shelf_items(&ShelfFilter::default()).unwrap().len(), 2);
        let err = core
            .shelf_set_in_collection(&a.id, &trip.id, true)
            .unwrap_err();
        assert_eq!(code(err), "not_found");
    }

    #[test]
    fn edits_and_filters_keep_their_rules() {
        let core = library();
        let (a, _) = keep(&core, "a.txt", b"a");
        let edit = |title: &str, tags: Vec<&str>| ShelfEdit {
            title: title.into(),
            tags: tags.into_iter().map(String::from).collect(),
            notes: String::new(),
            author: Some("  ".into()),
        };
        let err = core.shelf_update(&a.id, edit("  ", vec![])).unwrap_err();
        assert_eq!(code(err), "blank_title");
        let many: Vec<String> = (0..=MAX_TAGS).map(|i| format!("t{i}")).collect();
        let many: Vec<&str> = many.iter().map(String::as_str).collect();
        let err = core.shelf_update(&a.id, edit("T", many)).unwrap_err();
        assert_eq!(code(err), "too_many_tags");
        let long_tag = "y".repeat(MAX_TAG + 1);
        let err = core
            .shelf_update(&a.id, edit("T", vec![&long_tag]))
            .unwrap_err();
        assert_eq!(code(err), "too_long");
        let done = core
            .shelf_update(&a.id, edit("Taxes", vec!["2025", " tax ", "TAX", ""]))
            .unwrap();
        assert_eq!(done.tags, vec!["2025", "tax"]);
        assert_eq!(done.author, None);
        let err = core.shelf_update("nope", edit("T", vec![])).unwrap_err();
        assert_eq!(code(err), "not_found");
        let bad = ShelfFilter {
            kind: Some("films".into()),
            ..ShelfFilter::default()
        };
        assert_eq!(code(core.shelf_items(&bad).unwrap_err()), "bad_kind");
        let bad = ShelfFilter {
            sort: Some("size".into()),
            ..ShelfFilter::default()
        };
        assert_eq!(code(core.shelf_items(&bad).unwrap_err()), "bad_sort");
        let docs = ShelfFilter {
            kind: Some("document".into()),
            ..ShelfFilter::default()
        };
        assert_eq!(core.shelf_items(&docs).unwrap().len(), 1);
    }

    #[test]
    fn where_it_was_left_off_is_kept() {
        let core = library();
        let (a, _) = keep(&core, "a.txt", b"a");
        let (b, _) = keep(&core, "b.txt", b"b");
        core.shelf_set_left_off(&a.id, "page:12", 1.7).unwrap();
        let left = core.shelf_item(&a.id).unwrap().unwrap().left_off.unwrap();
        assert_eq!((left.locator.as_str(), left.fraction), ("page:12", 1.0));
        core.shelf_set_left_off(&b.id, "ms:9000", f64::NAN).unwrap();
        let left = core.shelf_item(&b.id).unwrap().unwrap().left_off.unwrap();
        assert!(left.fraction.abs() < f64::EPSILON);
        let long = "z".repeat(MAX_LOCATOR + 1);
        let err = core.shelf_set_left_off(&a.id, &long, 0.5).unwrap_err();
        assert_eq!(code(err), "too_long");
        let err = core.shelf_set_left_off("nope", "p", 0.5).unwrap_err();
        assert_eq!(code(err), "not_found");
    }

    #[test]
    fn usage_counts_what_is_kept() {
        let core = library();
        keep(&core, "a.txt", &[b'a'; 1000]);
        let (b, _) = keep(&core, "b.txt", &[b'b'; 500]);
        core.shelf_delete(&b.id).unwrap();
        let usage = core.shelf_usage().unwrap();
        assert_eq!(
            (
                usage.items,
                usage.bytes,
                usage.deleted_items,
                usage.deleted_bytes
            ),
            (1, 1000, 1, 500)
        );
        // One chunk each, compressed: far less stored than kept.
        assert!(usage.stored > 0 && usage.stored < 200, "{}", usage.stored);
    }

    #[test]
    fn a_kept_film_streams_from_its_own_index() {
        let core = library();
        let clip: &[u8] = include_bytes!("fixtures/shelf_clip.mp4");
        let (film, sealed) = keep(&core, "clip.mp4", clip);
        assert_eq!(film.mime, "video/mp4");
        // The app walks the top-level boxes of the decrypted file to the index.
        let plain = read_back(&core, &film, &sealed);
        let mut at = 0usize;
        let moov = loop {
            let b = core.shelf_mp4_box(&plain[at..at + 16]).unwrap().unwrap();
            if b.kind == "moov" {
                break &plain[at..at + b.size as usize];
            }
            at += b.size as usize;
        };
        let stream = core.shelf_stream_open(&film.id, moov).unwrap();
        assert!(stream.mime.starts_with("video/mp4; codecs=\"avc1."));
        assert_eq!(stream.starts_ms.len(), 2);
        let f = core.shelf_stream_fragment(&film.id, 1).unwrap();
        assert!(
            f.ranges
                .iter()
                .all(|r| r.offset + u64::from(r.length) <= film.size)
        );
        let err = core.shelf_stream_fragment(&film.id, 2).unwrap_err();
        assert_eq!(code(err), "not_found");
        core.shelf_stream_close(&film.id);
        let err = core.shelf_stream_fragment(&film.id, 0).unwrap_err();
        assert_eq!(code(err), "no_stream");
        // Not an MP4, or an index that isn't this file's: the whole copy plays.
        let (text, _) = keep(&core, "a.txt", b"words");
        let err = core.shelf_stream_open(&text.id, moov).unwrap_err();
        assert_eq!(code(err), "not_streamable");
        let short = &clip[..2000];
        let mut fake = short.to_vec();
        fake[4..8].copy_from_slice(b"ftyp");
        let (small, _) = keep(&core, "small.mp4", &fake);
        let err = core.shelf_stream_open(&small.id, moov).unwrap_err();
        assert_eq!(code(err), "not_streamable");
    }

    /// The file the app hands back to someone: its pieces opened end to
    /// end, then through the core when the item is transformed.
    fn original_back(core: &LibraryCore, item: &ShelfItem, files: &Files) -> Vec<u8> {
        core.shelf_original(&item.id, &read_back(core, item, files))
            .unwrap()
    }

    const BASELINE: &[u8] = include_bytes!("fixtures/shelf_baseline.jpg");
    const PROGRESSIVE: &[u8] = include_bytes!("fixtures/shelf_progressive.jpg");
    const GREY: &[u8] = include_bytes!("fixtures/shelf_grey.jpg");
    const CMYK: &[u8] = include_bytes!("fixtures/shelf_cmyk.jpg");
    const TRUNCATED: &[u8] = include_bytes!("fixtures/shelf_truncated.jpg");
    const ARITHMETIC: &[u8] = include_bytes!("fixtures/shelf_arithmetic.jpg");
    const PLAIN_PNG: &[u8] = include_bytes!("fixtures/shelf_plain.png");
    const GREY16_PNG: &[u8] = include_bytes!("fixtures/shelf_grey16.png");
    const TEXT_PNG: &[u8] = include_bytes!("fixtures/shelf_text.png");
    const DPI_GAMMA_PNG: &[u8] = include_bytes!("fixtures/shelf_dpi_gamma.png");
    const OTHER_GAMMA_PNG: &[u8] = include_bytes!("fixtures/shelf_other_gamma.png");

    #[test]
    fn png_pixels_wait_for_the_person_to_agree() {
        let core = library();
        let s = core.shelf_settings().unwrap();
        assert!(!s.png_pixels);
        assert_eq!(s.can_transform, cfg!(feature = "shelf_jxl"));
        assert!(!s.large_uploads_on_metered);
        assert!(core.shelf_set_png_pixels(true).unwrap().png_pixels);
        assert!(core.shelf_settings().unwrap().png_pixels);
        assert!(!core.shelf_set_png_pixels(false).unwrap().png_pixels);
    }

    #[test]
    fn every_odd_image_comes_back_as_it_was_kept() {
        // Whatever this build does with them, each file comes back
        // byte for byte (a PNG kept as pixels, once agreed, is the one
        // exception: below).
        let core = library();
        for bytes in [
            BASELINE,
            PROGRESSIVE,
            GREY,
            CMYK,
            TRUNCATED,
            ARITHMETIC,
            PLAIN_PNG,
            GREY16_PNG,
            TEXT_PNG,
            DPI_GAMMA_PNG,
            OTHER_GAMMA_PNG,
        ] {
            let (item, files) = keep(&core, "photo", bytes);
            assert_eq!(original_back(&core, &item, &files), bytes);
            assert_eq!(item.size, bytes.len() as u64);
        }
    }

    #[test]
    fn a_jpeg_xl_item_reads_in_every_build() {
        // A manifest that says `jpeg_jxl`, over the JPEG XL libjxl made of
        // the baseline fixture (`shelf_baseline.jxl`): a build without the
        // encoder, the browser's included, gives back the JPEG.
        let jxl = include_bytes!("fixtures/shelf_baseline.jxl");
        let keys = Keys::derive(&SecretKey::from_bytes(LIB));
        let mut store = HashMap::new();
        let mut m = shelf_pack::pack(
            &keys,
            &jxl[..],
            |_| false,
            |id, s| {
                store.insert(id, s);
                Ok(())
            },
        )
        .unwrap();
        m.transform = Transform::JpegJxl;
        m.original_len = BASELINE.len() as u64;
        m.original_hash = *blake3::hash(BASELINE).as_bytes();
        let mut out = Vec::new();
        shelf_pack::rebuild(&keys, &m, |id| Ok(store[id].clone()), &mut out).unwrap();
        assert_eq!(out, BASELINE);
        // The wrong original is refused.
        m.original_hash[0] ^= 1;
        assert!(shelf_transform::original(&m, jxl).is_none());
    }

    #[cfg(feature = "shelf_jxl")]
    #[test]
    fn a_jpeg_is_kept_as_jpeg_xl_and_given_back_byte_for_byte() {
        let core = library();
        let (item, files) = keep(&core, "photo.jpg", BASELINE);
        assert_eq!(item.transform, "jpeg_jxl");
        let stored: usize = files.values().map(Vec::len).sum();
        assert!(stored < BASELINE.len(), "{stored} of {}", BASELINE.len());
        assert_eq!(original_back(&core, &item, &files), BASELINE);
        // The pieces are JPEG XL, not the JPEG.
        assert_ne!(read_back(&core, &item, &files), BASELINE);
        let (jxl_item, jxl_files) = (item, files);
        // What isn't repacked, or wouldn't come back exactly, stays as it
        // is: progressive (not tried), greyscale (jxl-oxide gives back other
        // bytes), CMYK (libjxl refuses), truncated, arithmetic coding.
        for bytes in [PROGRESSIVE, GREY, CMYK, TRUNCATED, ARITHMETIC] {
            let (item, files) = keep(&core, "photo.jpg", bytes);
            assert_eq!(item.transform, "none");
            assert_eq!(read_back(&core, &item, &files), bytes);
        }
        // A changed stream doesn't rebuild.
        let mut stored = read_back(&core, &jxl_item, &jxl_files);
        let last = stored.len() - 1;
        stored[last] ^= 1;
        assert_eq!(
            code(core.shelf_original(&jxl_item.id, &stored).unwrap_err()),
            "unreadable"
        );
    }

    #[cfg(feature = "shelf_jxl")]
    #[test]
    fn a_png_is_kept_as_its_pixels_only_once_agreed() {
        let core = library();
        // One library's files: items with the same pixels share chunks.
        let mut files = Files::new();
        let item = keep_into(&core, "chart.png", PLAIN_PNG, &mut files);
        assert_eq!(item.transform, "none");
        assert_eq!(read_back(&core, &item, &files), PLAIN_PNG);

        core.shelf_set_png_pixels(true).unwrap();
        // A PNG with its DPI and sRGB's own gamma: those two are dropped.
        for bytes in [PLAIN_PNG, GREY16_PNG, DPI_GAMMA_PNG] {
            let item = keep_into(&core, "chart.png", bytes, &mut files);
            assert_eq!(item.transform, "png_jxl_pixels");
            let back = original_back(&core, &item, &files);
            // The same pixels, not the same bytes.
            assert_eq!(
                shelf_transform::png_pixels(&back),
                shelf_transform::png_pixels(bytes)
            );
        }
        // A PNG with more than its pixels (a text chunk, another gamma)
        // stays as it is.
        for bytes in [TEXT_PNG, OTHER_GAMMA_PNG] {
            let item = keep_into(&core, "chart.png", bytes, &mut files);
            assert_eq!(item.transform, "none");
            assert_eq!(read_back(&core, &item, &files), bytes);
        }
    }

    /// Writes `fixtures/shelf_baseline.jxl` for the test above it reads it:
    /// `cargo test -p dutiva-core --features shelf_jxl -- --ignored
    /// write_jxl_fixture`, after a libjxl update.
    #[cfg(feature = "shelf_jxl")]
    #[test]
    #[ignore = "regenerates a fixture"]
    fn write_jxl_fixture() {
        let t = shelf_transform::from_jpeg(BASELINE).unwrap();
        std::fs::write(
            concat!(
                env!("CARGO_MANIFEST_DIR"),
                "/src/fixtures/shelf_baseline.jxl"
            ),
            t.stored,
        )
        .unwrap();
    }

    /// Text that zstd's high level shrinks well past its import level.
    fn prose(n: usize) -> Vec<u8> {
        let words = [
            "the",
            "river",
            "keeps",
            "a",
            "library",
            "of",
            "stones",
            "and",
            "every",
            "stone",
            "remembers",
            "where",
            "the",
            "water",
            "turned",
            "in",
            "spring",
        ];
        let mut out = String::new();
        let mut x = 7u32;
        while out.len() < n {
            x = x.wrapping_mul(1_103_515_245).wrapping_add(12345);
            out.push_str(words[(x >> 16) as usize % words.len()]);
            out.push(if x.is_multiple_of(13) { '\n' } else { ' ' });
        }
        out.into_bytes()
    }

    /// One pass as the app runs it: each chunk due read, recompacted,
    /// written over its file, and reported. Returns how many were rewritten.
    fn recompact_all(core: &LibraryCore, files: &mut Files) -> usize {
        let mut rewritten = 0;
        loop {
            let due = core
                .shelf_recompact_due(true, true, RECOMPACT_IDLE_SECS)
                .unwrap();
            if due.is_empty() {
                return rewritten;
            }
            for name in due {
                if let Some(f) = core.shelf_recompact_chunk(&name, &files[&name]).unwrap() {
                    assert!(f.bytes.len() < files[&name].len());
                    files.insert(f.name, f.bytes);
                    core.shelf_recompact_kept(&name).unwrap();
                    rewritten += 1;
                }
            }
        }
    }

    #[test]
    fn recompaction_waits_for_charging_an_unmetered_network_and_idle() {
        let core = library();
        let _ = keep(&core, "notes.txt", &prose(300_000));
        let idle = RECOMPACT_IDLE_SECS;
        assert_eq!(
            core.shelf_recompact_due(false, true, idle).unwrap(),
            Vec::<String>::new()
        );
        assert_eq!(
            core.shelf_recompact_due(true, false, idle).unwrap(),
            Vec::<String>::new()
        );
        assert_eq!(
            core.shelf_recompact_due(true, true, idle - 1).unwrap(),
            Vec::<String>::new()
        );
        let due = core.shelf_recompact_due(true, true, idle).unwrap();
        assert!(!due.is_empty() && due.len() <= RECOMPACT_BATCH as usize);
        let held = core.shelf_files().unwrap();
        assert!(due.iter().all(|n| held.contains(n)));
    }

    #[test]
    fn recompaction_saves_space_and_changes_nothing_read() {
        let core = library();
        let text = prose(400_000);
        let (item, mut files) = keep(&core, "notes.txt", &text);
        let before = core.shelf_usage().unwrap().stored;
        assert!(recompact_all(&core, &mut files) > 0);
        let after = core.shelf_usage().unwrap().stored;
        assert!(after < before, "{after} of {before}");
        // The stored count is what the files hold.
        assert_eq!(after, files.values().map(|f| f.len() as u64).sum::<u64>());
        assert_eq!(read_back(&core, &item, &files), text);
        // Every chunk tried once: nothing more is due.
        assert_eq!(
            core.shelf_recompact_due(true, true, RECOMPACT_IDLE_SECS)
                .unwrap(),
            Vec::<String>::new()
        );
    }

    #[test]
    fn a_rewrite_kept_but_not_reported_is_counted_on_the_next_pass() {
        let core = library();
        let text = prose(200_000);
        let (item, mut files) = keep(&core, "notes.txt", &text);
        let name = core
            .shelf_recompact_due(true, true, RECOMPACT_IDLE_SECS)
            .unwrap()[0]
            .clone();
        let f = core
            .shelf_recompact_chunk(&name, &files[&name])
            .unwrap()
            .unwrap();
        // The app wrote it and closed before reporting it.
        files.insert(f.name, f.bytes);
        let core2 = core;
        lock(&core2.borrow().shelf_state().recompacted).clear();
        // The file reads, whatever size it now has.
        assert_eq!(read_back(&core2, &item, &files), text);
        recompact_all(&core2, &mut files);
        assert_eq!(
            core2.shelf_usage().unwrap().stored,
            files.values().map(|f| f.len() as u64).sum::<u64>()
        );
    }

    #[test]
    fn noise_is_tried_once_and_left_as_it_is() {
        let core = library();
        let mut x = 1u64;
        let noise: Vec<u8> = (0..300_000)
            .map(|_| {
                x ^= x << 13;
                x ^= x >> 7;
                x ^= x << 17;
                (x >> 24) as u8
            })
            .collect();
        let (item, mut files) = keep(&core, "noise.bin", &noise);
        let before = files.clone();
        assert_eq!(recompact_all(&core, &mut files), 0);
        assert_eq!(files, before);
        assert_eq!(read_back(&core, &item, &files), noise);
    }

    #[test]
    fn recompaction_refuses_what_isnt_a_held_chunk() {
        let core = library();
        let (_, files) = keep(&core, "notes.txt", &prose(100_000));
        let (name, bytes) = files.iter().next().unwrap();
        assert_eq!(
            code(core.shelf_recompact_chunk("x.chunk", bytes).unwrap_err()),
            "not_found"
        );
        assert_eq!(
            code(core.shelf_recompact_kept(name).unwrap_err()),
            "not_found"
        );
        let mut changed = bytes.clone();
        let last = changed.len() - 1;
        changed[last] ^= 1;
        assert_eq!(
            code(core.shelf_recompact_chunk(name, &changed).unwrap_err()),
            "unreadable"
        );
    }
}
