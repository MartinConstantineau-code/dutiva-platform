# Spec: the `shelf` file formats

Library's on-disk and on-server formats: `shelf@1` (ADR-0028, decision 2,
built in `core/dutiva-core/src/shelf_crypt.rs`) and `shelf@2` (ADR-0029,
accepted 2026-11-24; the format built in `shelf_pack.rs`, not yet used
by the `shelf` domain). This page is what the core implements;
when it and the code disagree, fix one of them in the same change.

## Keys

| Key | What it is | Where it lives |
|---|---|---|
| Library key `LK` | 256 random bits per library | The platform key store; the recovery code; wrapped for a new device (ADR-0028, decision 3) |
| Dedup key `DK` | `BLAKE3.derive_key("dutiva shelf@2 dedup 2026-11-24", LK)` | Derived on use, never stored |
| Chunk-key key `CKK` | `BLAKE3.derive_key("dutiva shelf@2 chunk 2026-11-24", LK)` | Derived on use, never stored |
| File key `FK` | 256 random bits per item | Wrapped under `LK` (`shelf@1` `wrap_file_key`) and stored with the item |

The derive-key contexts are fixed strings. Changing one is a new format.

## `shelf@1` (built)

Fixed 1 MiB chunks of one item, XChaCha20-Poly1305 under `FK`. Nonce:
the item's 16-byte random prefix, then the chunk index (u64, big-endian).
Associated data: `"shelf@1"`, the item id, the index, the chunk size,
the file length. The 33-byte header: `"DSH1"`, version 1, chunk size
(u32), length (u64), nonce prefix. See the module's docs and tests.
`shelf@1` items stay readable forever; new items are written as
`shelf@2`.

## `shelf@2`

### The pipeline on import

1. **Transform** (optional, decision 4): `none`, `jpeg_jxl` (JPEG XL with
   JPEG reconstruction; must decode to the original bytes) or
   `png_jxl_pixels` (lossless JPEG XL; must decode to the same pixels;
   only when the person has opted in). The transform runs first and is
   checked before anything else happens. Step 3 of the ADR; until then
   only `none`.
2. **Cut** the stored stream (the transformed bytes, else the original)
   into content-defined chunks: FastCDC 2020, minimum 16 KiB, average
   64 KiB, maximum 256 KiB. Streaming: memory stays at one maximum chunk
   plus the compressor's buffer, whatever the file's size.
3. **Name** each chunk: `id = BLAKE3.keyed_hash(DK, plaintext)` (32
   bytes). Same bytes in the same library, same id; never equal across
   libraries.
4. **Skip** a chunk the library already holds (the caller answers
   `has(id)`); it is referenced, not sealed again.
5. **Compress** a new chunk with zstd (level 3 on import; the C
   library, chosen on measurements, ADR-0029's status). Keep the
   result only if it is at least 2% smaller; else store it raw. If the
   item's first 256 KiB don't compress by 2%, the rest of the item is
   stored raw without trying (films, music, archives): the phone's time
   and battery go where they pay.
6. **Seal** it: chunk key `CK = BLAKE3.keyed_hash(CKK, id)`;
   XChaCha20-Poly1305 under `CK` with a random 24-byte nonce; associated
   data `"shelf@2 chunk" ‖ id`. The sealed chunk is
   `version (1 byte, 2) ‖ nonce (24) ‖ ciphertext`. The plaintext under
   the seal is `method (1 byte: 0 raw, 1 zstd, 2 zstd with dictionary
   n) ‖ [dictionary id, u16, for method 2] ‖ payload`.
7. **Check** before the chunk is handed out: decompress the payload and
   compare it with the plaintext; after opening, recompute `id` from the
   plaintext and compare. A chunk whose content doesn't match its name
   is refused.
8. **The manifest**, one per item, sealed under `FK` with associated data
   `"shelf@2 manifest" ‖ item id`, as `nonce (24) ‖ ciphertext`; the
   plaintext is `version (2) ‖ transform (1 byte) ‖ stored length (u64)
   ‖ original length (u64) ‖ original BLAKE3 (32) ‖ count (u32) ‖
   count × (id (32) ‖ length (u32))`, big-endian:
   - version, transform, the stored stream's length, the original
     file's length and its BLAKE3 hash;
   - for `png_jxl_pixels`, the image's width, height and pixel format;
   - the chunks in order: `(id, plaintext length)`. Each chunk's offset
     in the stored stream is the sum of the lengths before it, so a
     player seeks with a binary search over the running sum.
9. **Rebuild and compare.** On import, the original's hash is compared
   with the hash of what rebuilds from the stored chunks (after the
   inverse transform) before the original is let go. Export checks the
   hash again.

### Limits

- One item is at most 64 GiB in `shelf@2` (about a million chunk entries
  at the average size; a manifest of about 40 MB at that extreme).
- A chunk is at most 256 KiB of plaintext; a sealed chunk at most
  256 KiB + 42 bytes, plus zstd's worst-case overhead for raw-stored
  data being impossible (raw is stored as raw).

### What the server sees

Per library: chunk ids, sealed chunk sizes, which manifests exist and
their sealed sizes. Not: names, kinds, contents, or which chunks belong
to which item (the manifest is sealed). Through upload timing it can
infer which chunks were sent together; the privacy notice says so
(ADR-0029, decision 3).

### Deleting

A chunk is referenced by the manifests that list it. When an item leaves
Recently deleted, its manifest is removed; a chunk no manifest lists is
removed by a sweep that runs only after the device has every manifest
of the library. A sweep that can't see every manifest removes nothing.

### Recompaction (step 4)

While charging, on Wi-Fi and idle, the device rewrites chunks at a high
zstd level, or with a shipped dictionary, when that saves at least 2%.
The chunk's id doesn't change (it names the plaintext), so manifests
don't change. The new sealed chunk replaces the old one only after it is
uploaded and checked.

## Tests the core keeps

Round trips for empty files, one-byte files, files of exactly one
maximum chunk, files that end on a cut point, and a 1 GiB generated
stream (`--ignored`, release); deduplication across two items and
inside one; a renamed, swapped, truncated or changed chunk refused; a
manifest from another item refused; a chunk sealed in another library
refused; the incompressible shortcut taken on random bytes and not on
text; seeking to every chunk boundary and one byte either side.
