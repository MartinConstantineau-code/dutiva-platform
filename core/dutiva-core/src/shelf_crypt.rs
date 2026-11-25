//! Library's file encryption (ADR-0028, decision 2): `shelf@1`. Every
//! item's bytes are sealed on the device before they leave it, in 1 MiB
//! chunks, so the server only ever holds ciphertext and a player can open
//! any chunk on its own to seek.
//!
//! The rules live here, not in the apps:
//! - each item has its own random 256-bit file key; the file key is sealed
//!   under the person's library key, bound to the item's id;
//! - a chunk is XChaCha20-Poly1305 under the file key. Its nonce is the
//!   item's random 16-byte prefix and the chunk's index; its associated
//!   data binds the format, the item's id, the index, the chunk size and
//!   the file's length. A chunk moved to another place, another item or a
//!   file of another length does not open;
//! - every chunk is full except the last, which may be short; an empty
//!   file is one empty chunk, so it still authenticates;
//! - nothing here writes a key anywhere. Pure functions: no store, no I/O.

use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use chacha20poly1305::{Key, XChaCha20Poly1305, XNonce};
use uuid::Uuid;

/// The format's name, bound into every chunk and wrapped key.
pub const FORMAT: &[u8; 7] = b"shelf@1";
/// The size of every chunk but the last, before sealing (1 MiB).
pub const CHUNK: u32 = 1 << 20;
/// What sealing adds to each chunk (the Poly1305 tag).
pub const TAG: usize = 16;
/// The length of a serialized [`Header`].
pub const HEADER_LEN: usize = 4 + 1 + 4 + 8 + 16;
/// The length of a wrapped file key: its nonce, the key and the tag.
pub const WRAPPED_LEN: usize = 24 + 32 + TAG;
/// The largest file `shelf@1` seals (1 TiB), well past any plan.
pub const MAX_LEN: u64 = 1 << 40;

const MAGIC: &[u8; 4] = b"DSH1";
const VERSION: u8 = 1;

/// Why sealing or opening refused.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CryptProblem {
    /// A chunk's plaintext is not the length its index requires, or the
    /// index is past the file's last chunk.
    Length,
    /// A header that is not `shelf@1`, or a file over [`MAX_LEN`].
    Header,
    /// A chunk or wrapped key that does not open: the wrong key, the
    /// wrong item or place, or bytes changed.
    Open,
    /// The device's random source failed.
    Random,
}

/// A 256-bit key: a file key or the library key. Never printed.
#[derive(Clone, PartialEq, Eq)]
pub struct SecretKey([u8; 32]);

impl SecretKey {
    /// A new key from the device's random source.
    ///
    /// # Errors
    /// [`CryptProblem::Random`].
    pub fn generate() -> Result<Self, CryptProblem> {
        let mut k = [0u8; 32];
        getrandom::fill(&mut k).map_err(|_| CryptProblem::Random)?;
        Ok(Self(k))
    }

    /// A key the platform's key store handed back.
    #[must_use]
    pub const fn from_bytes(bytes: [u8; 32]) -> Self {
        Self(bytes)
    }

    /// Its bytes, for the platform's key store only.
    #[must_use]
    pub const fn expose(&self) -> &[u8; 32] {
        &self.0
    }

    fn cipher(&self) -> XChaCha20Poly1305 {
        XChaCha20Poly1305::new(&Key::from(self.0))
    }
}

impl std::fmt::Debug for SecretKey {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("SecretKey(..)")
    }
}

/// What a sealed file says about itself. Stored beside its chunks; not
/// secret, but every chunk is bound to it.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Header {
    /// The plaintext size of every chunk but the last.
    pub chunk_size: u32,
    /// The file's length in bytes, before sealing.
    pub total_len: u64,
    /// The item's random nonce prefix.
    pub nonce_prefix: [u8; 16],
}

impl Header {
    /// A header for a new file of `total_len` bytes.
    ///
    /// # Errors
    /// [`CryptProblem::Header`] over [`MAX_LEN`]; [`CryptProblem::Random`].
    pub fn new(total_len: u64) -> Result<Self, CryptProblem> {
        if total_len > MAX_LEN {
            return Err(CryptProblem::Header);
        }
        let mut nonce_prefix = [0u8; 16];
        getrandom::fill(&mut nonce_prefix).map_err(|_| CryptProblem::Random)?;
        Ok(Self {
            chunk_size: CHUNK,
            total_len,
            nonce_prefix,
        })
    }

    /// How many chunks the file has (an empty file has one).
    #[must_use]
    pub fn chunk_count(&self) -> u64 {
        self.total_len.div_ceil(u64::from(self.chunk_size)).max(1)
    }

    /// The plaintext length chunk `index` must have, if it exists.
    #[must_use]
    pub fn chunk_len(&self, index: u64) -> Option<usize> {
        let count = self.chunk_count();
        if index >= count {
            return None;
        }
        let size = u64::from(self.chunk_size);
        let len = if index + 1 < count {
            size
        } else {
            self.total_len - size * index
        };
        usize::try_from(len).ok()
    }

    /// The chunk holding byte `offset`, and where in it: what a player
    /// asks for when it seeks.
    #[must_use]
    pub fn locate(&self, offset: u64) -> Option<(u64, usize)> {
        if offset >= self.total_len {
            return None;
        }
        let size = u64::from(self.chunk_size);
        let within = usize::try_from(offset % size).ok()?;
        Some((offset / size, within))
    }

    /// Its bytes, as stored.
    #[must_use]
    pub fn to_bytes(&self) -> [u8; HEADER_LEN] {
        let mut out = [0u8; HEADER_LEN];
        out[0..4].copy_from_slice(MAGIC);
        out[4] = VERSION;
        out[5..9].copy_from_slice(&self.chunk_size.to_be_bytes());
        out[9..17].copy_from_slice(&self.total_len.to_be_bytes());
        out[17..33].copy_from_slice(&self.nonce_prefix);
        out
    }

    /// A stored header read back.
    ///
    /// # Errors
    /// [`CryptProblem::Header`] for anything but a `shelf@1` header.
    pub fn from_bytes(bytes: &[u8]) -> Result<Self, CryptProblem> {
        if bytes.len() != HEADER_LEN || &bytes[0..4] != MAGIC || bytes[4] != VERSION {
            return Err(CryptProblem::Header);
        }
        let chunk_size =
            u32::from_be_bytes(bytes[5..9].try_into().map_err(|_| CryptProblem::Header)?);
        let total_len =
            u64::from_be_bytes(bytes[9..17].try_into().map_err(|_| CryptProblem::Header)?);
        let nonce_prefix: [u8; 16] = bytes[17..33].try_into().map_err(|_| CryptProblem::Header)?;
        if chunk_size != CHUNK || total_len > MAX_LEN {
            return Err(CryptProblem::Header);
        }
        Ok(Self {
            chunk_size,
            total_len,
            nonce_prefix,
        })
    }

    fn nonce(&self, index: u64) -> XNonce {
        let mut n = [0u8; 24];
        n[..16].copy_from_slice(&self.nonce_prefix);
        n[16..].copy_from_slice(&index.to_be_bytes());
        XNonce::from(n)
    }

    fn aad(&self, item: &Uuid, index: u64) -> [u8; 7 + 16 + 8 + 4 + 8] {
        let mut a = [0u8; 43];
        a[0..7].copy_from_slice(FORMAT);
        a[7..23].copy_from_slice(item.as_bytes());
        a[23..31].copy_from_slice(&index.to_be_bytes());
        a[31..35].copy_from_slice(&self.chunk_size.to_be_bytes());
        a[35..43].copy_from_slice(&self.total_len.to_be_bytes());
        a
    }
}

/// Chunk `index` of an item, sealed.
///
/// # Errors
/// [`CryptProblem::Length`] when `plain` is not that chunk's length.
pub fn seal_chunk(
    key: &SecretKey,
    header: &Header,
    item: &Uuid,
    index: u64,
    plain: &[u8],
) -> Result<Vec<u8>, CryptProblem> {
    if header.chunk_len(index) != Some(plain.len()) {
        return Err(CryptProblem::Length);
    }
    let aad = header.aad(item, index);
    key.cipher()
        .encrypt(
            &header.nonce(index),
            Payload {
                msg: plain,
                aad: &aad,
            },
        )
        .map_err(|_| CryptProblem::Open)
}

/// Chunk `index` of an item, opened.
///
/// # Errors
/// [`CryptProblem::Length`] for an index past the end or a chunk of the
/// wrong length; [`CryptProblem::Open`] when it does not authenticate.
pub fn open_chunk(
    key: &SecretKey,
    header: &Header,
    item: &Uuid,
    index: u64,
    sealed: &[u8],
) -> Result<Vec<u8>, CryptProblem> {
    let want = header.chunk_len(index).ok_or(CryptProblem::Length)?;
    if sealed.len() != want + TAG {
        return Err(CryptProblem::Length);
    }
    let aad = header.aad(item, index);
    key.cipher()
        .decrypt(
            &header.nonce(index),
            Payload {
                msg: sealed,
                aad: &aad,
            },
        )
        .map_err(|_| CryptProblem::Open)
}

fn wrap_aad(item: &Uuid) -> [u8; 7 + 9 + 16] {
    let mut a = [0u8; 32];
    a[0..7].copy_from_slice(FORMAT);
    a[7..16].copy_from_slice(b" file-key");
    a[16..32].copy_from_slice(item.as_bytes());
    a
}

/// An item's file key sealed under the library key, bound to the item.
///
/// # Errors
/// [`CryptProblem::Random`].
pub fn wrap_file_key(
    library: &SecretKey,
    item: &Uuid,
    file: &SecretKey,
) -> Result<[u8; WRAPPED_LEN], CryptProblem> {
    let mut nonce = [0u8; 24];
    getrandom::fill(&mut nonce).map_err(|_| CryptProblem::Random)?;
    let aad = wrap_aad(item);
    let sealed = library
        .cipher()
        .encrypt(
            &XNonce::from(nonce),
            Payload {
                msg: file.expose(),
                aad: &aad,
            },
        )
        .map_err(|_| CryptProblem::Open)?;
    let mut out = [0u8; WRAPPED_LEN];
    out[..24].copy_from_slice(&nonce);
    out[24..].copy_from_slice(&sealed);
    Ok(out)
}

/// An item's file key, unwrapped with the library key.
///
/// # Errors
/// [`CryptProblem::Open`] for the wrong library key, the wrong item or
/// changed bytes.
pub fn unwrap_file_key(
    library: &SecretKey,
    item: &Uuid,
    wrapped: &[u8],
) -> Result<SecretKey, CryptProblem> {
    if wrapped.len() != WRAPPED_LEN {
        return Err(CryptProblem::Open);
    }
    let nonce: [u8; 24] = wrapped[..24].try_into().map_err(|_| CryptProblem::Open)?;
    let aad = wrap_aad(item);
    let plain = library
        .cipher()
        .decrypt(
            &XNonce::from(nonce),
            Payload {
                msg: &wrapped[24..],
                aad: &aad,
            },
        )
        .map_err(|_| CryptProblem::Open)?;
    let bytes: [u8; 32] = plain
        .as_slice()
        .try_into()
        .map_err(|_| CryptProblem::Open)?;
    Ok(SecretKey(bytes))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sealed_file(len: usize) -> (SecretKey, Header, Uuid, Vec<u8>, Vec<Vec<u8>>) {
        let key = SecretKey::generate().unwrap();
        let header = Header::new(len as u64).unwrap();
        let item = Uuid::new_v4();
        let plain: Vec<u8> = (0..len)
            .map(|i| u8::try_from(i * 31 % 251).unwrap())
            .collect();
        let size = CHUNK as usize;
        let chunks = (0..header.chunk_count())
            .map(|i| {
                let start = usize::try_from(i).unwrap() * size;
                let end = (start + size).min(len);
                seal_chunk(&key, &header, &item, i, &plain[start..end]).unwrap()
            })
            .collect();
        (key, header, item, plain, chunks)
    }

    #[test]
    fn a_file_comes_back_whole() {
        let len = 2 * CHUNK as usize + 12_345;
        let (key, header, item, plain, chunks) = sealed_file(len);
        assert_eq!(header.chunk_count(), 3);
        let back: Vec<u8> = chunks
            .iter()
            .enumerate()
            .flat_map(|(i, c)| open_chunk(&key, &header, &item, i as u64, c).unwrap())
            .collect();
        assert_eq!(back, plain);
        assert_ne!(&chunks[0][..64], &plain[..64]);
    }

    #[test]
    fn an_empty_file_is_one_chunk_that_authenticates() {
        let (key, header, item, _, chunks) = sealed_file(0);
        assert_eq!(chunks.len(), 1);
        assert_eq!(chunks[0].len(), TAG);
        assert_eq!(
            open_chunk(&key, &header, &item, 0, &chunks[0])
                .unwrap()
                .len(),
            0
        );
    }

    #[test]
    fn an_exact_multiple_has_no_empty_tail() {
        let header = Header::new(2 * u64::from(CHUNK)).unwrap();
        assert_eq!(header.chunk_count(), 2);
        assert_eq!(header.chunk_len(1), Some(CHUNK as usize));
        assert_eq!(header.chunk_len(2), None);
    }

    #[test]
    fn a_chunk_out_of_place_does_not_open() {
        let (key, header, item, _, chunks) = sealed_file(3 * CHUNK as usize);
        // Swapped places.
        assert_eq!(
            open_chunk(&key, &header, &item, 1, &chunks[0]),
            Err(CryptProblem::Open)
        );
        // Another item.
        assert_eq!(
            open_chunk(&key, &header, &Uuid::new_v4(), 0, &chunks[0]),
            Err(CryptProblem::Open)
        );
        // Another key.
        let other = SecretKey::generate().unwrap();
        assert_eq!(
            open_chunk(&other, &header, &item, 0, &chunks[0]),
            Err(CryptProblem::Open)
        );
    }

    #[test]
    fn a_changed_byte_or_length_does_not_open() {
        let (key, header, item, _, mut chunks) = sealed_file(CHUNK as usize + 10);
        chunks[1][3] ^= 1;
        assert_eq!(
            open_chunk(&key, &header, &item, 1, &chunks[1]),
            Err(CryptProblem::Open)
        );
        // A file that claims to be shorter: every chunk is bound to the length.
        let mut shorter = header;
        shorter.total_len = u64::from(CHUNK) + 9;
        assert_eq!(
            open_chunk(&key, &shorter, &item, 0, &chunks[0]),
            Err(CryptProblem::Open)
        );
    }

    #[test]
    fn dropping_the_tail_is_seen() {
        let (key, header, item, _, chunks) = sealed_file(2 * CHUNK as usize + 1);
        // The header says three chunks; a server that keeps two cannot
        // make the second pass as the last.
        assert_eq!(header.chunk_count(), 3);
        assert_eq!(
            open_chunk(&key, &header, &item, 2, &chunks[1]),
            Err(CryptProblem::Length)
        );
    }

    #[test]
    fn sealing_refuses_the_wrong_length() {
        let key = SecretKey::generate().unwrap();
        let header = Header::new(10).unwrap();
        let item = Uuid::new_v4();
        assert_eq!(
            seal_chunk(&key, &header, &item, 0, b"short"),
            Err(CryptProblem::Length)
        );
        assert_eq!(
            seal_chunk(&key, &header, &item, 1, b""),
            Err(CryptProblem::Length)
        );
    }

    #[test]
    fn the_header_round_trips_and_rejects_others() {
        let header = Header::new(123_456_789).unwrap();
        assert_eq!(Header::from_bytes(&header.to_bytes()), Ok(header));
        let mut bad = header.to_bytes();
        bad[4] = 2;
        assert_eq!(Header::from_bytes(&bad), Err(CryptProblem::Header));
        assert_eq!(Header::from_bytes(&bad[..10]), Err(CryptProblem::Header));
        assert_eq!(Header::new(MAX_LEN + 1), Err(CryptProblem::Header));
        // Two files never share a nonce prefix in practice.
        assert_ne!(
            Header::new(1).unwrap().nonce_prefix,
            Header::new(1).unwrap().nonce_prefix
        );
    }

    #[test]
    fn seeking_finds_the_chunk() {
        let header = Header::new(3 * u64::from(CHUNK) + 5).unwrap();
        assert_eq!(header.locate(0), Some((0, 0)));
        assert_eq!(header.locate(u64::from(CHUNK)), Some((1, 0)));
        assert_eq!(header.locate(3 * u64::from(CHUNK) + 4), Some((3, 4)));
        assert_eq!(header.locate(3 * u64::from(CHUNK) + 5), None);
    }

    #[test]
    fn a_file_key_unwraps_only_for_its_item_and_library() {
        let library = SecretKey::generate().unwrap();
        let file = SecretKey::generate().unwrap();
        let item = Uuid::new_v4();
        let wrapped = wrap_file_key(&library, &item, &file).unwrap();
        assert_eq!(unwrap_file_key(&library, &item, &wrapped).unwrap(), file);
        assert_eq!(
            unwrap_file_key(&library, &Uuid::new_v4(), &wrapped),
            Err(CryptProblem::Open)
        );
        let other = SecretKey::generate().unwrap();
        assert_eq!(
            unwrap_file_key(&other, &item, &wrapped),
            Err(CryptProblem::Open)
        );
        assert_eq!(format!("{file:?}"), "SecretKey(..)");
    }

    /// The decision's budget: opening runs at least four times faster than
    /// a 1080p film plays (taken as 8 Mbit/s, so 4 MB/s). Release only:
    /// `cargo test --release -- --ignored --nocapture`.
    #[test]
    #[ignore = "a measurement, run in release on the device class it judges"]
    fn opening_beats_the_playback_budget() {
        let (key, header, item, _, chunks) = sealed_file(64 * CHUNK as usize);
        let start = std::time::Instant::now();
        for (i, c) in chunks.iter().enumerate() {
            std::hint::black_box(open_chunk(&key, &header, &item, i as u64, c).unwrap());
        }
        let secs = start.elapsed().as_secs_f64();
        let mb_s = 64.0 * f64::from(CHUNK) / 1_000_000.0 / secs;
        println!("opened 64 MiB at {mb_s:.0} MB/s");
        assert!(mb_s >= 4.0, "{mb_s:.1} MB/s is under the 4 MB/s budget");
    }
}
