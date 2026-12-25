//! Local Library hosted-sync end-to-end cryptographic fixture helper.
//!
//! This example is validation tooling, not a client API. It packs bytes with
//! the core's real `shelf@2` implementation, wraps them in the sealed item
//! record transport `shelf_own` already defines, and later opens what a second
//! device downloaded to prove the original bytes survive the hosted path.

use chacha20poly1305::aead::{Aead, KeyInit, Payload};
use chacha20poly1305::{Key, XChaCha20Poly1305, XNonce};
use dutiva_core::shelf_crypt::{self, SecretKey};
use dutiva_core::shelf_pack::{self, ChunkId, Keys, Manifest};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::error::Error;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use uuid::Uuid;

type Result<T> = std::result::Result<T, Box<dyn Error>>;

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
    text_title: String,
    text_meta: String,
    text_body: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    chunks: Vec<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    chunk_lens: Vec<u32>,
    colls: Vec<String>,
}

#[derive(Serialize, Deserialize)]
struct Fixture {
    item_id: String,
    library_key: String,
    chunks: Vec<FixtureChunk>,
}

#[derive(Serialize, Deserialize)]
struct FixtureChunk {
    id: String,
    sealed_bytes: usize,
}

fn hex(bytes: &[u8]) -> String {
    const DIGITS: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        out.push(char::from(DIGITS[usize::from(byte >> 4)]));
        out.push(char::from(DIGITS[usize::from(byte & 15)]));
    }
    out
}

fn unhex(text: &str) -> Result<Vec<u8>> {
    if !text.len().is_multiple_of(2) {
        return Err("odd hex length".into());
    }
    let value = |c: u8| -> Result<u8> {
        match c {
            b'0'..=b'9' => Ok(c - b'0'),
            b'a'..=b'f' => Ok(c - b'a' + 10),
            _ => Err("invalid hex".into()),
        }
    };
    text.as_bytes()
        .as_chunks::<2>()
        .0
        .iter()
        .map(|pair| Ok((value(pair[0])? << 4) | value(pair[1])?))
        .collect()
}

fn record_json<T: Serialize>(record: &T) -> Result<Vec<u8>> {
    let json = serde_json::to_vec(record)?;
    let compressed = zstd::bulk::compress(&json, 3)?;
    if compressed.len() + 1 < json.len() {
        Ok([&[1], compressed.as_slice()].concat())
    } else {
        Ok(json)
    }
}

fn record_opened(plain: &[u8]) -> Result<Vec<u8>> {
    if plain.first() == Some(&1) {
        Ok(zstd::bulk::decompress(&plain[1..], 128 * 1024 * 1024)?)
    } else {
        Ok(plain.to_vec())
    }
}

fn seal_record(library: &SecretKey, plain: &[u8]) -> Result<Vec<u8>> {
    let mut nonce = [0u8; 24];
    getrandom::fill(&mut nonce)?;
    let ciphertext = XChaCha20Poly1305::new(&Key::from(*library.expose())).encrypt(
        &XNonce::from(nonce),
        Payload {
            msg: plain,
            aad: b"shelf@own item",
        },
    )?;
    Ok([nonce.as_slice(), &ciphertext].concat())
}

fn open_record(library: &SecretKey, sealed: &[u8]) -> Result<Vec<u8>> {
    if sealed.len() < 24 + 16 {
        return Err("sealed record too short".into());
    }
    let nonce: [u8; 24] = sealed[..24].try_into()?;
    Ok(
        XChaCha20Poly1305::new(&Key::from(*library.expose())).decrypt(
            &XNonce::from(nonce),
            Payload {
                msg: &sealed[24..],
                aad: b"shelf@own item",
            },
        )?,
    )
}

fn key_from_hex(text: &str) -> Result<SecretKey> {
    let bytes: [u8; 32] = unhex(text)?
        .try_into()
        .map_err(|_| "key must be 32 bytes")?;
    Ok(SecretKey::from_bytes(bytes))
}

fn chunk_path(dir: &Path, id: &ChunkId) -> PathBuf {
    dir.join("chunks").join(hex(id))
}

fn core_failure(error: impl std::fmt::Debug) -> Box<dyn Error> {
    io::Error::new(io::ErrorKind::InvalidData, format!("{error:?}")).into()
}

#[allow(clippy::too_many_lines)] // the fixture record is one field list in storage order
fn pack_command(input: &Path, output: &Path) -> Result<()> {
    let original = fs::read(input)?;
    if original.is_empty() {
        return Err("empty fixture input".into());
    }
    fs::create_dir_all(output.join("chunks"))?;
    let library_key = SecretKey::generate().map_err(core_failure)?;
    let file_key = SecretKey::generate().map_err(core_failure)?;
    let keys = Keys::derive(&library_key);
    let item = Uuid::new_v4();
    let mut sealed_lengths = HashMap::new();
    let manifest = shelf_pack::pack(
        &keys,
        original.as_slice(),
        |_| false,
        |id, sealed| {
            let len = u32::try_from(sealed.len()).map_err(|_| {
                io::Error::new(io::ErrorKind::InvalidData, "sealed chunk length overflow")
            })?;
            sealed_lengths.insert(id, len);
            fs::write(chunk_path(output, &id), sealed)
        },
    )
    .map_err(core_failure)?;
    let sealed_manifest = manifest.seal(&file_key, &item).map_err(core_failure)?;
    let wrapped =
        shelf_crypt::wrap_file_key(&library_key, &item, &file_key).map_err(core_failure)?;
    let file_name = input
        .file_name()
        .and_then(|name| name.to_str())
        .ok_or("input file name is not UTF-8")?
        .to_owned();
    let title = file_name
        .rsplit_once('.')
        .map_or(file_name.clone(), |(stem, _)| stem.to_owned());
    let text = String::from_utf8_lossy(&original).into_owned();
    let chunk_lens = manifest
        .chunks
        .iter()
        .map(|(id, _)| {
            sealed_lengths
                .get(id)
                .copied()
                .ok_or("chunk length missing")
        })
        .collect::<std::result::Result<Vec<_>, _>>()?;
    let at = "2026-12-17T00:00:00Z".to_owned();
    let record = ItemRecord {
        v: 2,
        id: item.to_string(),
        kind: "document".into(),
        mime: "text/plain".into(),
        playable: false,
        title: title.clone(),
        file_name,
        size: u64::try_from(original.len())?,
        format: 2,
        transform: 0,
        header: String::new(),
        wrapped_key: hex(&wrapped),
        manifest: Some(hex(&sealed_manifest)),
        thumbnail: None,
        tags: String::new(),
        notes: String::new(),
        author: None,
        pages: None,
        locator: None,
        fraction: None,
        left_at: None,
        added_at: at.clone(),
        updated_at: at,
        deleted_at: None,
        text_title: title,
        text_meta: String::new(),
        text_body: text,
        chunks: Vec::new(),
        chunk_lens,
        colls: Vec::new(),
    };
    let plain_record = record_json(&record)?;
    fs::write(
        output.join("record.bin"),
        seal_record(&library_key, &plain_record)?,
    )?;
    let mut listed = HashSet::new();
    let chunks = manifest
        .chunks
        .iter()
        .filter(|(id, _)| listed.insert(*id))
        .map(|(id, _)| {
            let len = sealed_lengths
                .get(id)
                .copied()
                .ok_or("chunk length missing")?;
            Ok(FixtureChunk {
                id: hex(id),
                sealed_bytes: usize::try_from(len)?,
            })
        })
        .collect::<std::result::Result<Vec<_>, Box<dyn Error>>>()?;
    let fixture = Fixture {
        item_id: item.to_string(),
        library_key: hex(library_key.expose()),
        chunks,
    };
    fs::write(
        output.join("fixture.json"),
        serde_json::to_vec_pretty(&fixture)?,
    )?;
    println!("CRYPTO PACK PASSED");
    Ok(())
}

fn verify_command(original_path: &Path, fixture_path: &Path, download: &Path) -> Result<()> {
    let original = fs::read(original_path)?;
    let fixture: Fixture = serde_json::from_slice(&fs::read(fixture_path)?)?;
    let library_key = key_from_hex(&fixture.library_key)?;
    let item = Uuid::parse_str(&fixture.item_id)?;
    let sealed_record = fs::read(download.join("record.bin"))?;
    let plain_record = record_opened(&open_record(&library_key, &sealed_record)?)?;
    let record: ItemRecord = serde_json::from_slice(&plain_record)?;
    if record.id != fixture.item_id || record.format != 2 || !record.header.is_empty() {
        return Err("downloaded record does not match its fixture".into());
    }
    let wrapped = unhex(&record.wrapped_key)?;
    let file_key =
        shelf_crypt::unwrap_file_key(&library_key, &item, &wrapped).map_err(core_failure)?;
    let manifest_hex = record.manifest.ok_or("record has no manifest")?;
    let sealed_manifest = unhex(&manifest_hex)?;
    let manifest = Manifest::open(&sealed_manifest, &file_key, &item).map_err(core_failure)?;
    if record.chunk_lens.len() != manifest.chunks.len() {
        return Err("record chunk length count mismatch".into());
    }
    let keys = Keys::derive(&library_key);
    let mut rebuilt = Vec::with_capacity(original.len());
    shelf_pack::rebuild(
        &keys,
        &manifest,
        |id| fs::read(chunk_path(download, id)),
        &mut rebuilt,
    )
    .map_err(core_failure)?;
    if rebuilt != original {
        return Err("rebuilt bytes differ from original".into());
    }
    for chunk in &fixture.chunks {
        let path = chunk_path(
            download,
            &unhex(&chunk.id)?.try_into().map_err(|_| "bad chunk id")?,
        );
        if fs::metadata(path)?.len() != u64::try_from(chunk.sealed_bytes)? {
            return Err("downloaded chunk byte length mismatch".into());
        }
    }
    println!("CRYPTO VERIFY PASSED");
    Ok(())
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    match args.as_slice() {
        [_, command, input, output] if command == "pack" => {
            pack_command(Path::new(input), Path::new(output))
        }
        [_, command, original, fixture, download] if command == "verify" => {
            verify_command(Path::new(original), Path::new(fixture), Path::new(download))
        }
        _ => Err(
            "usage: pack <input> <out-dir> | verify <input> <fixture.json> <download-dir>".into(),
        ),
    }
}
