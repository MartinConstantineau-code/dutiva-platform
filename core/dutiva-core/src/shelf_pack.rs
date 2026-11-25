//! Library's `shelf@2` (ADR-0029; `docs/specs/shelf-format.md`): compress,
//! then encrypt, in content-defined chunks that one library stores once.
//!
//! - **Cut:** `FastCDC` 2020 over the stored stream, 16 / 64 / 256 KiB, as
//!   the stream is read: memory stays at one maximum chunk and the
//!   compressor's buffer, whatever the file's size.
//! - **Name:** a chunk's id is BLAKE3 keyed with the library's dedup key,
//!   over its plaintext: the same bytes in one library share an id; two
//!   libraries never do. A chunk the library already holds (`has`) is
//!   referenced, not sealed again.
//! - **Compress:** zstd at a fast level, kept only when 2% smaller; when
//!   an item's first 256 KiB don't compress by 2%, the rest is stored raw
//!   without trying. Every compressed chunk is decompressed and compared
//!   before it is handed out.
//! - **Seal:** XChaCha20-Poly1305 under the chunk's own key (BLAKE3 keyed
//!   with the chunk-key key, over the id), a random nonce, the id bound in.
//!   Opening recomputes the id from the plaintext: a chunk whose content
//!   isn't its name is refused.
//! - **The manifest:** one per item, sealed under the item's file key and
//!   bound to the item: the chunks in order with their lengths, the
//!   stored stream's length, and the original's length and BLAKE3 hash,
//!   checked when the item is rebuilt.
//!
//! The library key itself is never used here: [`Keys::derive`] takes it
//! and keeps only the two derived keys. Nothing logs a key, a chunk's
//! content, or a chunk id next to a name.

use std::collections::HashSet;
use std::io::{Read, Write};

use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use chacha20poly1305::{Key, XChaCha20Poly1305, XNonce};
use uuid::Uuid;

use crate::shelf_crypt::SecretKey;

/// The smallest, average and largest chunk `FastCDC` cuts.
pub const MIN_CHUNK: u32 = 16 << 10;
/// The average chunk.
pub const AVG_CHUNK: u32 = 64 << 10;
/// The largest chunk.
pub const MAX_CHUNK: u32 = 256 << 10;
/// The largest item `shelf@2` stores (64 GiB).
pub const MAX_ITEM: u64 = 64 << 30;
/// How much of an item's start judges whether the rest compresses.
pub const PROBE: usize = 256 << 10;
/// The zstd level at import: fast on a phone.
pub const IMPORT_LEVEL: i32 = 3;
/// The zstd level recompaction tries while charging and idle.
pub const RECOMPACT_LEVEL: i32 = 19;
/// Whether `stored` is at least 2% smaller than `plain` (at most 49/50).
pub(crate) const fn saves(stored: usize, plain: usize) -> bool {
    stored * 50 <= plain * 49
}

const DEDUP_CONTEXT: &str = "dutiva shelf@2 dedup 2026-11-24";
const CHUNK_CONTEXT: &str = "dutiva shelf@2 chunk 2026-11-24";
const CHUNK_AAD: &[u8] = b"shelf@2 chunk";
const MANIFEST_AAD: &[u8] = b"shelf@2 manifest";
const VERSION: u8 = 2;
const METHOD_RAW: u8 = 0;
const METHOD_ZSTD: u8 = 1;
/// What sealing adds: the version byte, the nonce and the tag.
pub const SEAL_OVERHEAD: usize = 1 + 24 + 16;

/// A chunk's id: BLAKE3 keyed with the dedup key, over its plaintext.
pub type ChunkId = [u8; 32];

/// Why packing or opening refused.
#[derive(Debug)]
pub enum PackProblem {
    /// Reading the source or writing a chunk failed.
    Io(std::io::Error),
    /// Over [`MAX_ITEM`].
    TooLarge,
    /// A chunk or manifest that does not open: the wrong library or item,
    /// changed bytes, or content that isn't its name.
    Refused,
    /// What rebuilt is not the original: the wrong length or hash.
    Mismatch,
    /// The device's random source failed.
    Random,
}

impl From<std::io::Error> for PackProblem {
    fn from(e: std::io::Error) -> Self {
        Self::Io(e)
    }
}

/// The two keys `shelf@2` derives from a library key.
#[derive(Clone)]
pub struct Keys {
    dedup: [u8; 32],
    chunk: [u8; 32],
}

impl Keys {
    /// Derives the dedup key and the chunk-key key from the library key.
    #[must_use]
    pub fn derive(library: &SecretKey) -> Self {
        Self {
            dedup: blake3::derive_key(DEDUP_CONTEXT, library.expose()),
            chunk: blake3::derive_key(CHUNK_CONTEXT, library.expose()),
        }
    }

    /// The id of a chunk with this plaintext.
    #[must_use]
    pub fn id(&self, plain: &[u8]) -> ChunkId {
        *blake3::keyed_hash(&self.dedup, plain).as_bytes()
    }

    fn cipher(&self, id: &ChunkId) -> XChaCha20Poly1305 {
        let key = blake3::keyed_hash(&self.chunk, id);
        XChaCha20Poly1305::new(&Key::from(*key.as_bytes()))
    }
}

impl std::fmt::Debug for Keys {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("Keys(..)")
    }
}

fn chunk_aad(id: &ChunkId) -> Vec<u8> {
    let mut a = CHUNK_AAD.to_vec();
    a.extend_from_slice(id);
    a
}

fn nonce() -> Result<[u8; 24], PackProblem> {
    let mut n = [0u8; 24];
    getrandom::fill(&mut n).map_err(|_| PackProblem::Random)?;
    Ok(n)
}

/// Seals a chunk whose plaintext under the seal (`method ‖ payload`) is
/// `inner`.
fn seal(keys: &Keys, id: &ChunkId, inner: &[u8]) -> Result<Vec<u8>, PackProblem> {
    let n = nonce()?;
    let aad = chunk_aad(id);
    let ct = keys
        .cipher(id)
        .encrypt(
            &XNonce::from(n),
            Payload {
                msg: inner,
                aad: &aad,
            },
        )
        .map_err(|_| PackProblem::Refused)?;
    let mut out = Vec::with_capacity(SEAL_OVERHEAD + inner.len());
    out.push(VERSION);
    out.extend_from_slice(&n);
    out.extend_from_slice(&ct);
    Ok(out)
}

/// The plaintext under the seal: compressed when that saves 2%, checked.
fn inner(plain: &[u8], try_compress: bool, level: i32) -> Vec<u8> {
    if try_compress
        && let Ok(c) = zstd::bulk::compress(plain, level)
        && saves(c.len(), plain.len())
        && zstd::bulk::decompress(&c, MAX_CHUNK as usize).is_ok_and(|d| d == plain)
    {
        let mut out = Vec::with_capacity(1 + c.len());
        out.push(METHOD_ZSTD);
        out.extend_from_slice(&c);
        return out;
    }
    let mut out = Vec::with_capacity(1 + plain.len());
    out.push(METHOD_RAW);
    out.extend_from_slice(plain);
    out
}

/// Seals one chunk's plaintext; its id comes back with it.
///
/// # Errors
/// [`PackProblem::Random`].
pub fn seal_chunk(
    keys: &Keys,
    plain: &[u8],
    try_compress: bool,
) -> Result<(ChunkId, Vec<u8>), PackProblem> {
    let id = keys.id(plain);
    Ok((
        id,
        seal(keys, &id, &inner(plain, try_compress, IMPORT_LEVEL))?,
    ))
}

fn open_inner(keys: &Keys, id: &ChunkId, sealed: &[u8]) -> Result<Vec<u8>, PackProblem> {
    if sealed.len() < SEAL_OVERHEAD || sealed[0] != VERSION {
        return Err(PackProblem::Refused);
    }
    let aad = chunk_aad(id);
    keys.cipher(id)
        .decrypt(
            &XNonce::from(<[u8; 24]>::try_from(&sealed[1..25]).map_err(|_| PackProblem::Refused)?),
            Payload {
                msg: &sealed[25..],
                aad: &aad,
            },
        )
        .map_err(|_| PackProblem::Refused)
}

/// Opens a sealed chunk named `id`: decrypts it, decompresses it, and
/// checks that its plaintext is what `id` names.
///
/// # Errors
/// [`PackProblem::Refused`] for the wrong library, changed bytes, or
/// content that isn't its name.
pub fn open_chunk(keys: &Keys, id: &ChunkId, sealed: &[u8]) -> Result<Vec<u8>, PackProblem> {
    let inner = open_inner(keys, id, sealed)?;
    let plain = match inner.split_first() {
        Some((&METHOD_RAW, rest)) => rest.to_vec(),
        Some((&METHOD_ZSTD, rest)) => {
            zstd::bulk::decompress(rest, MAX_CHUNK as usize).map_err(|_| PackProblem::Refused)?
        }
        _ => return Err(PackProblem::Refused),
    };
    if plain.len() > MAX_CHUNK as usize || keys.id(&plain) != *id {
        return Err(PackProblem::Refused);
    }
    Ok(plain)
}

/// A sealed chunk compressed harder for recompaction (ADR-0029, step 4):
/// `None` when the high level doesn't save 2% over what is stored. The id
/// is unchanged, so no manifest changes; the new chunk is checked here,
/// and replaces the old one only once it is kept.
///
/// # Errors
/// As [`open_chunk`]; [`PackProblem::Random`].
pub fn recompact(keys: &Keys, id: &ChunkId, sealed: &[u8]) -> Result<Option<Vec<u8>>, PackProblem> {
    let raw = open_inner(keys, id, sealed)?.first() == Some(&METHOD_RAW);
    let plain = open_chunk(keys, id, sealed)?;
    // A chunk stored raw (a film's, a song's) is tried at the fastest
    // level first: what doesn't shrink there won't at the high one.
    if raw && !zstd::bulk::compress(&plain, 1).is_ok_and(|c| saves(c.len(), plain.len())) {
        return Ok(None);
    }
    let better = inner(&plain, true, RECOMPACT_LEVEL);
    let now = sealed.len() - SEAL_OVERHEAD;
    if better[0] != METHOD_ZSTD || !saves(better.len(), now) {
        return Ok(None);
    }
    let resealed = seal(keys, id, &better)?;
    if open_chunk(keys, id, &resealed)? != plain {
        return Err(PackProblem::Mismatch);
    }
    Ok(Some(resealed))
}

// ---------------------------------------------------------------- manifest

/// How the stored stream was made from the original (decision 4;
/// `shelf_transform.rs`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Transform {
    /// Stored as it is.
    None,
    /// A JPEG repacked as JPEG XL that gives back its bytes.
    JpegJxl,
    /// A PNG's pixels as lossless JPEG XL, laid out as said.
    PngJxlPixels(PngLayout),
}

/// A `png_jxl_pixels` item's pixels: size, channels (1 grey, 2 grey and
/// alpha, 3 RGB, 4 RGBA) and bytes per sample (1 or 2, big-endian).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PngLayout {
    /// Its width in pixels.
    pub width: u32,
    /// Its height in pixels.
    pub height: u32,
    /// Channels per pixel, 1 to 4.
    pub channels: u8,
    /// Bytes per sample, 1 or 2.
    pub bytes: u8,
}

impl PngLayout {
    /// How many samples it has.
    #[must_use]
    pub fn samples(&self) -> u64 {
        u64::from(self.width) * u64::from(self.height) * u64::from(self.channels)
    }

    /// The pixel format byte: channels in the high four bits, bytes per
    /// sample in the low four.
    fn format(self) -> u8 {
        (self.channels << 4) | self.bytes
    }
}

impl Transform {
    /// The transform's code, as the manifest and the store keep it: 0
    /// none, 1 `jpeg_jxl`, 2 `png_jxl_pixels`.
    #[must_use]
    pub fn code(self) -> u8 {
        match self {
            Self::None => 0,
            Self::JpegJxl => 1,
            Self::PngJxlPixels(_) => 2,
        }
    }

    /// Its name: `none`, `jpeg_jxl` or `png_jxl_pixels`.
    #[must_use]
    pub fn name(self) -> &'static str {
        match self {
            Self::None => "none",
            Self::JpegJxl => "jpeg_jxl",
            Self::PngJxlPixels(_) => "png_jxl_pixels",
        }
    }
}

/// An item's manifest: its chunks in order, and what it rebuilds to.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Manifest {
    /// How the stored stream was made.
    pub transform: Transform,
    /// The stored stream's length.
    pub stored_len: u64,
    /// The original file's length.
    pub original_len: u64,
    /// The original file's BLAKE3 hash.
    pub original_hash: [u8; 32],
    /// The chunks in order: id and plaintext length.
    pub chunks: Vec<(ChunkId, u32)>,
}

impl Manifest {
    fn to_bytes(&self) -> Vec<u8> {
        let mut b = Vec::with_capacity(63 + 36 * self.chunks.len());
        b.push(VERSION);
        b.push(self.transform.code());
        b.extend_from_slice(&self.stored_len.to_be_bytes());
        b.extend_from_slice(&self.original_len.to_be_bytes());
        b.extend_from_slice(&self.original_hash);
        if let Transform::PngJxlPixels(layout) = self.transform {
            b.extend_from_slice(&layout.width.to_be_bytes());
            b.extend_from_slice(&layout.height.to_be_bytes());
            b.push(layout.format());
        }
        b.extend_from_slice(
            &u32::try_from(self.chunks.len())
                .unwrap_or(u32::MAX)
                .to_be_bytes(),
        );
        for (id, len) in &self.chunks {
            b.extend_from_slice(id);
            b.extend_from_slice(&len.to_be_bytes());
        }
        b
    }

    fn from_bytes(b: &[u8]) -> Option<Self> {
        if *b.first()? != VERSION {
            return None;
        }
        let stored_len = u64::from_be_bytes(b.get(2..10)?.try_into().ok()?);
        let original_len = u64::from_be_bytes(b.get(10..18)?.try_into().ok()?);
        let original_hash: [u8; 32] = b.get(18..50)?.try_into().ok()?;
        let (transform, head) = match *b.get(1)? {
            0 => (Transform::None, 50),
            1 => (Transform::JpegJxl, 50),
            2 => {
                let format = *b.get(58)?;
                let layout = PngLayout {
                    width: u32::from_be_bytes(b.get(50..54)?.try_into().ok()?),
                    height: u32::from_be_bytes(b.get(54..58)?.try_into().ok()?),
                    channels: format >> 4,
                    bytes: format & 0x0f,
                };
                let sane = (1..=4).contains(&layout.channels)
                    && (layout.bytes == 1 || layout.bytes == 2)
                    && layout.width > 0
                    && layout.height > 0
                    && layout.samples() * u64::from(layout.bytes) == original_len;
                if !sane {
                    return None;
                }
                (Transform::PngJxlPixels(layout), 59)
            }
            _ => return None,
        };
        let count = u32::from_be_bytes(b.get(head..head + 4)?.try_into().ok()?) as usize;
        let start = head + 4;
        if b.len() != start + 36 * count {
            return None;
        }
        let chunks: Vec<(ChunkId, u32)> = (0..count)
            .map(|i| {
                let at = start + 36 * i;
                let id: ChunkId = b[at..at + 32].try_into().ok()?;
                let len = u32::from_be_bytes(b[at + 32..at + 36].try_into().ok()?);
                Some((id, len))
            })
            .collect::<Option<_>>()?;
        let total: u64 = chunks.iter().map(|c| u64::from(c.1)).sum();
        (total == stored_len).then_some(Self {
            transform,
            stored_len,
            original_len,
            original_hash,
            chunks,
        })
    }

    /// Each chunk's offset in the stored stream.
    #[must_use]
    pub fn offsets(&self) -> Vec<u64> {
        let mut at = 0u64;
        self.chunks
            .iter()
            .map(|c| {
                let o = at;
                at += u64::from(c.1);
                o
            })
            .collect()
    }

    /// The chunk holding byte `offset` of the stored stream, and where in
    /// it; `None` at or past the end.
    #[must_use]
    pub fn locate(&self, offset: u64) -> Option<(usize, u32)> {
        if offset >= self.stored_len {
            return None;
        }
        let offsets = self.offsets();
        let i = match offsets.binary_search(&offset) {
            Ok(i) => i,
            Err(i) => i - 1,
        };
        Some((i, u32::try_from(offset - offsets[i]).ok()?))
    }

    /// Seals the manifest under the item's file key, bound to the item.
    ///
    /// # Errors
    /// [`PackProblem::Random`].
    pub fn seal(&self, file_key: &SecretKey, item: &Uuid) -> Result<Vec<u8>, PackProblem> {
        let n = nonce()?;
        let mut aad = MANIFEST_AAD.to_vec();
        aad.extend_from_slice(item.as_bytes());
        let ct = XChaCha20Poly1305::new(&Key::from(*file_key.expose()))
            .encrypt(
                &XNonce::from(n),
                Payload {
                    msg: &self.to_bytes(),
                    aad: &aad,
                },
            )
            .map_err(|_| PackProblem::Refused)?;
        let mut out = n.to_vec();
        out.extend_from_slice(&ct);
        Ok(out)
    }

    /// Opens a sealed manifest.
    ///
    /// # Errors
    /// [`PackProblem::Refused`] for another item's, the wrong key, or
    /// changed bytes.
    pub fn open(sealed: &[u8], file_key: &SecretKey, item: &Uuid) -> Result<Self, PackProblem> {
        if sealed.len() < 24 + 16 {
            return Err(PackProblem::Refused);
        }
        let mut aad = MANIFEST_AAD.to_vec();
        aad.extend_from_slice(item.as_bytes());
        let plain = XChaCha20Poly1305::new(&Key::from(*file_key.expose()))
            .decrypt(
                &XNonce::from(
                    <[u8; 24]>::try_from(&sealed[..24]).map_err(|_| PackProblem::Refused)?,
                ),
                Payload {
                    msg: &sealed[24..],
                    aad: &aad,
                },
            )
            .map_err(|_| PackProblem::Refused)?;
        Self::from_bytes(&plain).ok_or(PackProblem::Refused)
    }
}

// ---------------------------------------------------------------- packing

/// An item being packed as its bytes arrive ([`Packer::push`], then
/// [`Packer::finish`]): the import path, where the app hands over the
/// file a slice at a time. A content-defined cut depends only on the bytes
/// from the chunk's start, so cutting a buffer and keeping its last,
/// unfinished chunk gives the same chunks as cutting the whole stream.
pub struct Packer {
    keys: Keys,
    hasher: blake3::Hasher,
    sealed_here: HashSet<ChunkId>,
    chunks: Vec<(ChunkId, u32)>,
    total: u64,
    /// Bytes not cut yet.
    buf: Vec<u8>,
    /// The first chunks, waiting until it is known whether the item
    /// compresses at all.
    pending: Vec<Vec<u8>>,
    pending_len: usize,
    compressible: Option<bool>,
}

/// A chunk sealed for the first time: what the library keeps under `id`.
pub type NewChunk = (ChunkId, Vec<u8>);

impl Packer {
    /// A packer for one item of this library.
    #[must_use]
    pub fn new(keys: &Keys) -> Self {
        Self {
            keys: keys.clone(),
            hasher: blake3::Hasher::new(),
            sealed_here: HashSet::new(),
            chunks: Vec::new(),
            total: 0,
            buf: Vec::new(),
            pending: Vec::new(),
            pending_len: 0,
            compressible: None,
        }
    }

    /// Takes the next bytes of the item; chunks sealed for the first time
    /// (neither `has` in the library nor already in this item) go to `out`.
    ///
    /// # Errors
    /// `TooLarge` past [`MAX_ITEM`]; `Random`.
    pub fn push(
        &mut self,
        data: &[u8],
        has: &mut dyn FnMut(&ChunkId) -> bool,
        out: &mut Vec<NewChunk>,
    ) -> Result<(), PackProblem> {
        self.total += data.len() as u64;
        if self.total > MAX_ITEM {
            return Err(PackProblem::TooLarge);
        }
        self.hasher.update(data);
        self.buf.extend_from_slice(data);
        if self.buf.len() >= 2 * MAX_CHUNK as usize {
            self.cut(false, has, out)?;
        }
        Ok(())
    }

    /// The chunks listed so far, in order.
    #[must_use]
    pub fn listed(&self) -> &[(ChunkId, u32)] {
        &self.chunks
    }

    /// Takes the last bytes and returns the item's manifest.
    ///
    /// # Errors
    /// As [`Packer::push`].
    pub fn finish(
        mut self,
        has: &mut dyn FnMut(&ChunkId) -> bool,
        out: &mut Vec<NewChunk>,
    ) -> Result<Manifest, PackProblem> {
        self.cut(true, has, out)?;
        if !self.pending.is_empty() {
            let decided = probe(&self.pending);
            for p in std::mem::take(&mut self.pending) {
                self.put(&p, decided, has, out)?;
            }
        }
        Ok(Manifest {
            transform: Transform::None,
            stored_len: self.total,
            original_len: self.total,
            original_hash: *self.hasher.finalize().as_bytes(),
            chunks: self.chunks,
        })
    }

    /// Cuts what is buffered; unless this is the end, the last chunk waits
    /// for more bytes.
    fn cut(
        &mut self,
        end: bool,
        has: &mut dyn FnMut(&ChunkId) -> bool,
        out: &mut Vec<NewChunk>,
    ) -> Result<(), PackProblem> {
        let cuts: Vec<(usize, usize)> = fastcdc::v2020::FastCDC::new(
            &self.buf,
            MIN_CHUNK as usize,
            AVG_CHUNK as usize,
            MAX_CHUNK as usize,
        )
        .map(|c| (c.offset, c.length))
        .collect();
        let take = if end {
            cuts.len()
        } else {
            cuts.len().saturating_sub(1)
        };
        let mut used = 0usize;
        for &(offset, length) in &cuts[..take] {
            let chunk = self.buf[offset..offset + length].to_vec();
            used = offset + length;
            self.take(chunk, has, out)?;
        }
        self.buf.drain(..used);
        Ok(())
    }

    fn take(
        &mut self,
        chunk: Vec<u8>,
        has: &mut dyn FnMut(&ChunkId) -> bool,
        out: &mut Vec<NewChunk>,
    ) -> Result<(), PackProblem> {
        if let Some(try_compress) = self.compressible {
            return self.put(&chunk, try_compress, has, out);
        }
        self.pending_len += chunk.len();
        self.pending.push(chunk);
        if self.pending_len >= PROBE {
            let decided = probe(&self.pending);
            self.compressible = Some(decided);
            for p in std::mem::take(&mut self.pending) {
                self.put(&p, decided, has, out)?;
            }
        }
        Ok(())
    }

    fn put(
        &mut self,
        plain: &[u8],
        try_compress: bool,
        has: &mut dyn FnMut(&ChunkId) -> bool,
        out: &mut Vec<NewChunk>,
    ) -> Result<(), PackProblem> {
        let id = self.keys.id(plain);
        if !self.sealed_here.contains(&id) && !has(&id) {
            out.push((
                id,
                seal(&self.keys, &id, &inner(plain, try_compress, IMPORT_LEVEL))?,
            ));
            self.sealed_here.insert(id);
        }
        self.chunks.push((
            id,
            u32::try_from(plain.len()).map_err(|_| PackProblem::TooLarge)?,
        ));
        Ok(())
    }
}

/// Packs an item as `shelf@2` from a stream: cuts, names, skips what the
/// library holds (`has`, and what this item already sealed), compresses
/// where it pays, seals, and hands each new chunk to `sink`. Returns the
/// manifest. Transform `None`: the stored stream is the original.
///
/// # Errors
/// [`PackProblem::Io`] from the source or the sink; `TooLarge`; `Random`.
pub fn pack<R: Read>(
    keys: &Keys,
    mut source: R,
    mut has: impl FnMut(&ChunkId) -> bool,
    mut sink: impl FnMut(ChunkId, Vec<u8>) -> std::io::Result<()>,
) -> Result<Manifest, PackProblem> {
    let mut packer = Packer::new(keys);
    let mut block = vec![0u8; 1 << 20];
    let mut out = Vec::new();
    loop {
        let n = source.read(&mut block)?;
        if n == 0 {
            break;
        }
        packer.push(&block[..n], &mut has, &mut out)?;
        for (id, s) in out.drain(..) {
            sink(id, s)?;
        }
    }
    let manifest = packer.finish(&mut has, &mut out)?;
    for (id, s) in out {
        sink(id, s)?;
    }
    Ok(manifest)
}

/// Whether an item's first bytes compress by 2% at the import level.
fn probe(first: &[Vec<u8>]) -> bool {
    let head: Vec<u8> = first.concat();
    let head = &head[..head.len().min(PROBE)];
    zstd::bulk::compress(head, IMPORT_LEVEL).is_ok_and(|c| saves(c.len(), head.len()))
}

/// Rebuilds an item into `out` from its chunks (`get` hands back each
/// sealed chunk by id), checking each chunk's name and, at the end, the
/// original's length and hash. A transformed item is rebuilt whole and
/// given back as its original (`shelf_transform::original`).
///
/// # Errors
/// [`PackProblem::Refused`] for a chunk that doesn't open; `Mismatch` when
/// what rebuilt is not the original; `Io`.
pub fn rebuild<W: Write>(
    keys: &Keys,
    manifest: &Manifest,
    mut get: impl FnMut(&ChunkId) -> std::io::Result<Vec<u8>>,
    mut out: W,
) -> Result<(), PackProblem> {
    if manifest.transform != Transform::None {
        let mut stored = Vec::with_capacity(usize::try_from(manifest.stored_len).unwrap_or(0));
        for (id, len) in &manifest.chunks {
            let plain = open_chunk(keys, id, &get(id)?)?;
            if plain.len() != *len as usize {
                return Err(PackProblem::Mismatch);
            }
            stored.extend_from_slice(&plain);
        }
        let original =
            crate::shelf_transform::original(manifest, &stored).ok_or(PackProblem::Mismatch)?;
        out.write_all(&original)?;
        return Ok(());
    }
    let mut hasher = blake3::Hasher::new();
    let mut total = 0u64;
    for (id, len) in &manifest.chunks {
        let plain = open_chunk(keys, id, &get(id)?)?;
        if plain.len() != *len as usize {
            return Err(PackProblem::Mismatch);
        }
        hasher.update(&plain);
        total += plain.len() as u64;
        out.write_all(&plain)?;
    }
    if total != manifest.original_len || *hasher.finalize().as_bytes() != manifest.original_hash {
        return Err(PackProblem::Mismatch);
    }
    Ok(())
}

#[cfg(test)]
#[allow(
    clippy::cast_possible_truncation,
    clippy::cast_precision_loss,
    clippy::many_single_char_names,
    clippy::items_after_statements
)]
mod tests {
    use super::*;
    use std::collections::HashMap;

    fn keys(n: u8) -> Keys {
        Keys::derive(&SecretKey::from_bytes([n; 32]))
    }

    /// A library's chunk store, in memory.
    #[derive(Default)]
    struct Store {
        chunks: HashMap<ChunkId, Vec<u8>>,
        sealed: usize,
    }

    impl Store {
        fn pack(&mut self, keys: &Keys, data: &[u8]) -> Manifest {
            let known: HashSet<ChunkId> = self.chunks.keys().copied().collect();
            let mut fresh = Vec::new();
            let m = pack(
                keys,
                data,
                |id| known.contains(id),
                |id, s| {
                    fresh.push((id, s));
                    Ok(())
                },
            )
            .unwrap();
            self.sealed += fresh.len();
            self.chunks.extend(fresh);
            m
        }

        fn rebuild(&self, keys: &Keys, m: &Manifest) -> Result<Vec<u8>, PackProblem> {
            let mut out = Vec::new();
            rebuild(keys, m, |id| Ok(self.chunks[id].clone()), &mut out)?;
            Ok(out)
        }
    }

    /// Bytes that look like a text, and bytes that look random.
    fn text(n: usize) -> Vec<u8> {
        let words = [
            "harbour ", "ferry ", "keeper ", "light ", "fog ", "quay ", "gull ", "dawn ",
        ];
        let mut out = Vec::with_capacity(n);
        let mut x = 7u64;
        while out.len() < n {
            x = x.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1);
            out.extend_from_slice(words[(x >> 33) as usize % words.len()].as_bytes());
        }
        out.truncate(n);
        out
    }

    fn noise(n: usize, seed: u64) -> Vec<u8> {
        let mut x = seed;
        (0..n)
            .map(|_| {
                x ^= x << 13;
                x ^= x >> 7;
                x ^= x << 17;
                (x >> 24) as u8
            })
            .collect()
    }

    #[test]
    fn files_of_every_awkward_size_come_back_whole() {
        let k = keys(1);
        for data in [
            Vec::new(),
            vec![42u8],
            text(MAX_CHUNK as usize),
            noise(MAX_CHUNK as usize * 3 + 17, 9),
            text(5 << 20),
        ] {
            let mut s = Store::default();
            let m = s.pack(&k, &data);
            assert_eq!(m.original_len, data.len() as u64);
            assert!(m.chunks.iter().all(|c| c.1 <= MAX_CHUNK));
            assert_eq!(s.rebuild(&k, &m).unwrap(), data, "{} bytes", data.len());
        }
    }

    #[test]
    fn slices_of_any_size_cut_the_same_chunks() {
        let k = keys(1);
        let data = [text(700 << 10), noise(900 << 10, 23)].concat();
        let whole = Store::default().pack(&k, &data);
        for slice in [1usize << 20, 100_003, 7_777, 300 << 10] {
            let mut p = Packer::new(&k);
            let mut out = Vec::new();
            for part in data.chunks(slice) {
                p.push(part, &mut |_| false, &mut out).unwrap();
            }
            let m = p.finish(&mut |_| false, &mut out).unwrap();
            assert_eq!(m, whole, "slices of {slice}");
        }
    }

    #[test]
    fn a_file_that_ends_on_a_cut_comes_back_whole() {
        let k = keys(1);
        let data = noise(3 << 20, 3);
        let m = Store::default().pack(&k, &data);
        // Cut the file at its second chunk's end: that end is a cut point.
        let end = (m.chunks[0].1 + m.chunks[1].1) as usize;
        let mut s = Store::default();
        let short = s.pack(&k, &data[..end]);
        assert_eq!(short.chunks.len(), 2);
        assert_eq!(s.rebuild(&k, &short).unwrap(), &data[..end]);
    }

    #[test]
    fn a_library_keeps_a_chunk_once() {
        let k = keys(1);
        let mut s = Store::default();
        let film = noise(4 << 20, 5);
        let a = s.pack(&k, &film);
        let after_one = s.sealed;
        // The same file again: nothing new is sealed.
        let b = s.pack(&k, &film);
        assert_eq!(s.sealed, after_one);
        assert_eq!(a.chunks, b.chunks);
        // An edited copy: only what changed is new.
        let mut edited = film.clone();
        edited[2 << 20] ^= 1;
        s.pack(&k, &edited);
        let new = s.sealed - after_one;
        assert!(
            (1..=3).contains(&new),
            "{new} new chunks for one changed byte"
        );
        // Inside one item: a block repeated is stored once.
        let block = noise(1 << 20, 11);
        let twice = [block.clone(), block].concat();
        let mut one = Store::default();
        let m = one.pack(&k, &twice);
        assert!(
            one.sealed < m.chunks.len(),
            "{} sealed for {} chunks",
            one.sealed,
            m.chunks.len()
        );
        assert_eq!(one.rebuild(&k, &m).unwrap(), twice);
    }

    #[test]
    fn two_libraries_never_share_an_id_or_a_chunk() {
        let data = text(300 << 10);
        let (a, b) = (keys(1), keys(2));
        let mut sa = Store::default();
        let ma = sa.pack(&a, &data);
        let mb = Store::default().pack(&b, &data);
        assert!(ma.chunks.iter().zip(&mb.chunks).all(|(x, y)| x.0 != y.0));
        let (id, _) = ma.chunks[0];
        assert!(matches!(
            open_chunk(&b, &id, &sa.chunks[&id]),
            Err(PackProblem::Refused)
        ));
    }

    #[test]
    fn a_renamed_swapped_cut_or_changed_chunk_is_refused() {
        let k = keys(1);
        let mut s = Store::default();
        let m = s.pack(&k, &noise(1 << 20, 13));
        let (id0, id1) = (m.chunks[0].0, m.chunks[1].0);
        let c0 = s.chunks[&id0].clone();
        // Under another name.
        assert!(matches!(
            open_chunk(&k, &id1, &c0),
            Err(PackProblem::Refused)
        ));
        // Swapped in the store: the rebuild refuses it.
        let mut swapped = Store {
            chunks: s.chunks.clone(),
            ..Store::default()
        };
        swapped.chunks.insert(id0, s.chunks[&id1].clone());
        assert!(matches!(swapped.rebuild(&k, &m), Err(PackProblem::Refused)));
        // Cut short, or one bit changed.
        assert!(open_chunk(&k, &id0, &c0[..c0.len() - 1]).is_err());
        let mut changed = c0.clone();
        changed[40] ^= 1;
        assert!(open_chunk(&k, &id0, &changed).is_err());
        assert!(open_chunk(&k, &id0, &c0[..10]).is_err());
    }

    #[test]
    fn a_manifest_opens_only_for_its_own_item() {
        let k = keys(1);
        let m = Store::default().pack(&k, &text(200 << 10));
        let fk = SecretKey::from_bytes([5; 32]);
        let (item, other) = (Uuid::from_u128(1), Uuid::from_u128(2));
        let sealed = m.seal(&fk, &item).unwrap();
        assert_eq!(Manifest::open(&sealed, &fk, &item).unwrap(), m);
        assert!(Manifest::open(&sealed, &fk, &other).is_err());
        assert!(Manifest::open(&sealed, &SecretKey::from_bytes([6; 32]), &item).is_err());
        let mut changed = sealed;
        changed[30] ^= 1;
        assert!(Manifest::open(&changed, &fk, &item).is_err());
    }

    #[test]
    fn what_doesnt_compress_is_stored_raw_without_trying() {
        let k = keys(1);
        let mut s = Store::default();
        let m = s.pack(&k, &noise(2 << 20, 17));
        // Random bytes: every chunk raw (the version, nonce and tag only).
        for (id, len) in &m.chunks {
            assert_eq!(s.chunks[id].len(), *len as usize + SEAL_OVERHEAD + 1);
        }
        let mut t = Store::default();
        let m = t.pack(&k, &text(2 << 20));
        let stored: usize = m.chunks.iter().map(|c| t.chunks[&c.0].len()).sum();
        assert!(stored < (2 << 20) / 2, "text compresses: {stored}");
    }

    #[test]
    fn every_chunk_boundary_is_found_and_one_byte_either_side() {
        let k = keys(1);
        let data = text(3 << 20);
        let mut s = Store::default();
        let m = s.pack(&k, &data);
        let offsets = m.offsets();
        for (i, &o) in offsets.iter().enumerate() {
            assert_eq!(m.locate(o), Some((i, 0)));
            if o > 0 {
                let before = m.locate(o - 1).unwrap();
                assert_eq!(before, (i - 1, m.chunks[i - 1].1 - 1));
            }
            assert_eq!(
                m.locate(o + 1).unwrap().0,
                if m.chunks[i].1 > 1 { i } else { i + 1 }
            );
        }
        assert_eq!(m.locate(m.stored_len), None);
        // A located byte is that byte.
        let (i, at) = m.locate(1_234_567).unwrap();
        let chunk = open_chunk(&k, &m.chunks[i].0, &s.chunks[&m.chunks[i].0]).unwrap();
        assert_eq!(chunk[at as usize], data[1_234_567]);
    }

    #[test]
    fn a_rebuild_that_isnt_the_original_is_refused() {
        let k = keys(1);
        let mut s = Store::default();
        let mut m = s.pack(&k, &text(400 << 10));
        m.original_hash[0] ^= 1;
        assert!(matches!(s.rebuild(&k, &m), Err(PackProblem::Mismatch)));
    }

    #[test]
    fn recompaction_keeps_the_id_and_the_bytes() {
        let k = keys(1);
        let mut s = Store::default();
        let data = text(1 << 20);
        let m = s.pack(&k, &data);
        let mut smaller = 0;
        for (id, _) in &m.chunks {
            if let Some(better) = recompact(&k, id, &s.chunks[id]).unwrap() {
                assert!(better.len() < s.chunks[id].len());
                s.chunks.insert(*id, better);
                smaller += 1;
            }
        }
        assert!(smaller > 0, "the high level saves on text");
        assert_eq!(s.rebuild(&k, &m).unwrap(), data);
        // Random bytes: nothing to gain.
        let mut r = Store::default();
        let m = r.pack(&k, &noise(300 << 10, 21));
        assert!(
            recompact(&k, &m.chunks[0].0, &r.chunks[&m.chunks[0].0])
                .unwrap()
                .is_none()
        );
    }

    /// The spec's 1 GiB stream, in release: memory stays at a chunk; prints
    /// the packing speed.
    #[test]
    #[ignore = "1 GiB: run in release with --ignored --nocapture"]
    fn a_gibibyte_stream_packs_and_rebuilds() {
        struct Gen {
            left: u64,
            x: u64,
        }
        impl Read for Gen {
            fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
                let n = buf
                    .len()
                    .min(usize::try_from(self.left).unwrap_or(usize::MAX));
                for b in &mut buf[..n] {
                    self.x ^= self.x << 13;
                    self.x ^= self.x >> 7;
                    self.x ^= self.x << 17;
                    // Half text-like, half noise: some compresses.
                    *b = if self.x & 1 == 0 {
                        b'a' + (self.x >> 40) as u8 % 8
                    } else {
                        (self.x >> 32) as u8
                    };
                }
                self.left -= n as u64;
                Ok(n)
            }
        }
        let k = keys(1);
        let size = 1u64 << 30;
        let mut sealed_bytes = 0u64;
        let mut store: HashMap<ChunkId, Vec<u8>> = HashMap::new();
        let t = std::time::Instant::now();
        let m = pack(
            &k,
            Gen { left: size, x: 99 },
            |_| false,
            |id, s| {
                sealed_bytes += s.len() as u64;
                store.insert(id, s);
                Ok(())
            },
        )
        .unwrap();
        let secs = t.elapsed().as_secs_f64();
        println!(
            "packed 1 GiB in {secs:.1} s ({:.0} MB/s), {} chunks, stored {:.1}%",
            size as f64 / 1e6 / secs,
            m.chunks.len(),
            100.0 * sealed_bytes as f64 / size as f64
        );
        struct Count(u64);
        impl Write for Count {
            fn write(&mut self, b: &[u8]) -> std::io::Result<usize> {
                self.0 += b.len() as u64;
                Ok(b.len())
            }
            fn flush(&mut self) -> std::io::Result<()> {
                Ok(())
            }
        }
        let mut out = Count(0);
        let t = std::time::Instant::now();
        rebuild(&k, &m, |id| Ok(store[id].clone()), &mut out).unwrap();
        println!("rebuilt and checked in {:.1} s", t.elapsed().as_secs_f64());
        assert_eq!(out.0, size);
    }
}
