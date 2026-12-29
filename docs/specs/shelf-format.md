# Spec: the `shelf` file formats

**Status:** implemented_local durable format contract in the device core and Library
backend source (as of 2026-12-26); hosted production verification remains
separate because Library has no hosted project yet.

**Decision frame:** [ADR-0055](../adr/0055-library.md) is the current Library decision record. Detailed references below to archived ADR-0028/ADR-0029 decision numbers are format provenance, not independent current decision truth.

Library's on-disk and on-server formats: `shelf@1` (ADR-0028, decision 2,
built in `core/dutiva-core/src/shelf_crypt.rs`) and `shelf@2` (ADR-0029,
accepted 2026-11-24; built in `shelf_pack.rs`, every new item written in
it). This page is what the core implements;
when it and the code disagree, fix one of them in the same change.

## In plain language

Archive uses these formats to protect and verify stored files. The exact formats must remain compatible so existing files can still be read. Hosted production verification is separate. See [Archive](../wiki/Library-App.md).

## More technical details

## Keys

| Key | What it is | Where it lives |
|---|---|---|
| Library key `LK` | 256 random bits per library | The platform key store; the recovery code; wrapped for a new device (ADR-0028, decision 3) |
| Store key `SK` | `BLAKE3.derive_key("dutiva library store v1", LK)` | Derived on use as Library's SQLCipher key; a legacy random platform store key only migrates an older vault once |
| Dedup key `DK` | `BLAKE3.derive_key("dutiva shelf@2 dedup 2026-11-24", LK)` | Derived on use, never stored |
| Chunk-key key `CKK` | `BLAKE3.derive_key("dutiva shelf@2 chunk 2026-11-24", LK)` | Derived on use, never stored |
| File key `FK` | 256 random bits per item | Wrapped under `LK` (`shelf@1` `wrap_file_key`) and stored with the item |

The derive-key contexts are fixed strings. Changing one is a new format.

## Recovery and device-transfer codes

These are the key ceremonies of ADR-0028, decision 3, built in
`core/dutiva-core/src/shelf_key.rs`. Every code is uppercase base32 with
the RFC 4648 alphabet and no padding, grouped in five-character chunks
after its prefix. A decoder accepts whitespace and hyphens for a person
copying by hand, uppercases letters, and rejects a non-canonical final
symbol whose unused low bits are not zero.

| Code | Payload after the prefix | Meaning |
|---|---|---|
| `DLR1` | `version` (1 byte, `1`) \|\| `LK` (32 bytes) \|\| checksum (4 bytes) | The recovery code. The checksum is the first four bytes of `BLAKE3("dutiva-library-recovery-v1" \|\| LK)`. Anyone who reads it holds the library key. |
| `DLT1` | `version` (1 byte, `2`) \|\| recipient X25519 public key (32 bytes) \|\| recipient ML-KEM-768 encapsulation key (1184 bytes) | The receiving device's one-time invitation, kept in memory for ten minutes. |
| `DLT2` | `version` (1 byte, `2`) \|\| sender X25519 public key (32 bytes) \|\| ML-KEM-768 ciphertext (1088 bytes) \|\| nonce (24 bytes) \|\| sealed `LK` (32 bytes) \|\| Poly1305 tag (16 bytes) | The transfer reply. |

Version 2 is the hybrid key agreement of ADR-0039: X25519 and ML-KEM-768
(FIPS 203) run in parallel, and an attacker must break both. Version 1
codes are refused rather than silently downgraded to classical-only key
agreement. ML-KEM keys and ciphertexts are the raw FIPS 203 byte
encodings; key generation and encapsulation use the standard deterministic
entry points fed by the platform's single randomness source.

For `DLT2`, sender and recipient each use a fresh X25519 secret. A
non-contributory shared secret is refused. The XChaCha20-Poly1305 key is

```text
BLAKE3.derive_key(
  "dutiva library transfer v2",
  x25519_shared || mlkem_shared ||
    sender_public || recipient_public || recipient_encapsulation_key
)
```

and the associated data is `sender_public || recipient_public`. ML-KEM
decapsulation never fails on a malformed ciphertext (implicit rejection):
a substituted ciphertext yields the wrong shared secret, the derived key
differs, and the Poly1305 tag refuses the reply. Stripping either
primitive from the derivation — or substituting the encapsulation key the
sender actually encapsulated to — fails closed the same way. Neither
transfer code carries `LK` unwrapped. The invitation itself is public-key
material, not proof of identity, and authenticated encryption of the reply
still cannot prove that the sender wrapped the library's true key rather
than an attacker-chosen one. Each side of the copied path therefore has a
human check: the invitation check (the first ten base32 symbols after
`DLT1`, a middle dot, and the final ten) before wrapping, and the transfer
check (the same encoding of `DLT2`) before accepting. The person compares
both on the two devices. A reply that does not open is not the
invitation's one use; successful adoption is.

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

1. **Transform** (optional, decision 4; `shelf_transform.rs`): `none`
   (0), `jpeg_jxl` (1: JPEG XL with JPEG reconstruction; must give back
   the original bytes) or `png_jxl_pixels` (2: lossless JPEG XL; must give
   back the same pixels; only once the person has agreed). The transform
   runs first, on the whole file (at most 64 MiB), and is kept only when
   the stored JPEG XL is at least 2% smaller and decoding it with
   `jxl-oxide` (the decoder every build reads with, the browser's
   included) gives back the original exactly; else `none`. It is tried
   only on:
   - a JPEG whose frame is sequential with Huffman coding (SOF0 or SOF1):
     `jxl-oxide` 0.12.6 stops on an internal check rebuilding a
     progressive JPEG, and libjxl refuses arithmetic coding;
   - a PNG holding only `IHDR`, `PLTE`, `tRNS`, `IDAT`, `sRGB`, `pHYs`,
     `gAMA` at sRGB's own value (45455, that is 1/2.2) and `IEND`, ending
     at `IEND`. A fresh PNG drops `pHYs` (its DPI) and that `gAMA`, as the
     founder allowed (2026-11-25): the image shows the same. A colour
     profile, another gamma, chromaticities, text or an animation would be
     lost, so such a PNG is kept as it is. Its pixels: palettes
     expanded, bit depths under 8 widened to 8, 16-bit samples
     big-endian, channels interleaved.

   Encoding needs libjxl (feature `shelf_jxl`, native builds); a build
   without it stores every file as `none` and still reads the others.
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
   ‖ original length (u64) ‖ original BLAKE3 (32) ‖ [layout] ‖ count
   (u32) ‖ count × (id (32) ‖ length (u32))`, big-endian:
   - version, transform, the stored stream's length, the original
     file's length and its BLAKE3 hash; for `png_jxl_pixels` the
     "original" is the pixel buffer, since the PNG's own bytes aren't
     kept;
   - `layout`, only for `png_jxl_pixels` (9 bytes): width (u32), height
     (u32), and the pixel format, one byte: channels (1 grey, 2 grey and
     alpha, 3 RGB, 4 RGBA) in the high four bits, bytes per sample (1 or
     2) in the low four; the original length must be width × height ×
     channels × bytes;
   - the chunks in order: `(id, plaintext length)`. Each chunk's offset
     in the stored stream is the sum of the lengths before it, so a
     player seeks with a binary search over the running sum.
9. **Rebuild and compare.** On import, the original's hash is compared
   with the hash of what rebuilds from the stored chunks (after the
   inverse transform) before the original is let go. Export checks the
   hash again: a transformed item is read whole, its stored stream
   decoded, the JPEG (or the pixels) hashed and compared, and for
   `png_jxl_pixels` a fresh PNG written from the checked pixels
   (`Core::shelf_original`).

### Limits

- The format holds one item up to 64 GiB (about a million chunk entries
  at the average size; a manifest of about 40 MB at that extreme); the
  product import gate is lower, 16 GiB a file as the founder accepted
  (the validation record, 2026-11-25).
- A chunk is at most 256 KiB of plaintext; a sealed chunk at most
  256 KiB + 42 bytes, plus zstd's worst-case overhead for raw-stored
  data being impossible (raw is stored as raw).

### What the server sees

Per library: chunk ids, sealed chunk sizes, which manifests exist and
their sealed sizes. For the hosted Dutiva backend, ADR-0029 expressly
accepts the deduplication disclosure that the service can see
which of one person's items share chunks; plaintext item/chunk positions
and offsets still belong only inside the sealed manifest. Not: names,
kinds or contents. Through upload timing it can also infer which chunks
were sent together; the privacy notice says so (ADR-0029, decision 3).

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

Built (2026-11-25), on the device only (nothing is uploaded yet):

- **When:** the app reports whether the device is charging, whether its
  network is unmetered (Wi-Fi or a wire), and how many seconds it has
  been idle; the core names chunks only when all three hold and the idle
  time is at least 120 s, at most 8 at a time, each chunk once
  (`shelf_chunks.packed`, migration 31).
- **What:** the chunk is opened; one stored raw is first tried at level
  1 and skipped unless that saves 2%; else it is compressed at level 19
  and kept only when that saves 2% over what is stored. No dictionaries
  yet.
- **Checked:** the replacement is sealed with a fresh nonce under the
  same id, opened again and compared with the plaintext before it is
  handed out. The app writes it over the file whole or not at all, then
  reports it; only then does the core count its new size. A rewrite
  written but not reported is found on the next pass (it no longer saves
  2%) and counted at the size the file has.
- **Reading:** a `shelf@2` piece is the whole chunk file (its length is 0
  in `ShelfPiece`), so a file of either size opens.

## The `own` place (ADR-0028, decision 14)

An item can be kept on an S3-compatible server the person runs
(`shelf_own.rs`, feature `shelf_own`, a minimal path-style SigV4 client
in `shelf_s3.rs` — no SDK). The client signs the exact authority the URL
serializer will send (an explicit default port is dropped) and the exact
sorted, percent-encoded query. Everything that lands there is already
sealed; the server is transport, not a party. Layout under
`{person prefix}libraries/<library>/`, where `<library>` is BLAKE3 of
the library key (any device holding the key computes it; it names
nothing readable):

- `chunks/<chunk id>.chunk` — a `shelf@2` sealed chunk, the file name
  the device already uses;
- `items/<item>/rec-<stamp>` — the item's sealed record: every column
  `shelf_items` and `shelf_text` hold, its sealed manifest, the sealed
  length of each manifest chunk in manifest order, and its collections;
- `items/<item>/tomb-<stamp>` — a forget, stamped strictly later than
  the record it replaces; kept 30 days, then swept;
- `colls/<collection>/rec-<stamp>` and `…/tomb-<stamp>` — the same for
  a collection.

`<stamp>` is the row's `updated_at` as its digits, with the fractional
second padded to nine digits. That fixed-width digit form is the key and
comparison order; RFC 3339 text does not order chronologically when
fraction widths differ. A stamp written before nanosecond ordering reads
as `.0`.

A record or tomb's plaintext is JSON. A record JSON may be zstd-compressed
before sealing, marked by a first byte `1`; without that byte it is the
JSON itself. Compression matters because the manifest's binary bytes are
hex in JSON. At the product's 16 GiB ceiling a worst-case import made of
minimum-size chunks carries over 32 MiB of chunk-id entropy even after
compression, so Library's S3 transport is the member endpoint allowed up
to 64 MiB; ordinary member endpoints keep their 16 MiB ceiling. Item
record version 1 carried
`(chunk id, sealed length)` pairs; version 2 carries only the lengths
because the manifest already carries the ids. Version 1 remains readable.
Collection records are version 1. Every record and tomb payload repeats
its object id and timestamp; a copied sealed object does not apply under
another key or at another time.

Merge is last writer wins on `updated_at`, mirrored per device in
`shelf_own_items` / `shelf_own_tombs` (migrations 32, 44, 45 and 46): a device
pushes a record newer than what it mirrored, and only once every chunk the
item's manifest names is present in the mirror. Collection records are
pushed before item records because item records carry memberships, and
pulled in that same order so the collections exist when memberships apply.
It pulls a key newer than its row, and a tomb wins a tie with a record. A
tomb is written before the record keys it replaces are removed, so a
network break cannot leave neither. One object whose seal or embedded key
fields do not prove it is left unread; it does not stop unrelated objects,
and it is never trusted to remove or replace local state. Tomb rows are
both the outgoing queue and the expiry memory: they stay after the tomb is
mirrored, but are removed when a newer record applies or is already
present. Migration 46 marks whether a tomb has reached the mirror. Only a
mirrored tomb expires; one still queued never does, so a deletion made
while offline cannot resurrect when the device comes back after Recently
deleted's retention has ended. Migration 44 adds the chunks a tomb's manifest named when the
forget was made; those names are the sweep's only deletion authority.
Migration 45 gives a collection made before `own` its creation stamp as
its sync stamp, so it is not invisible to the first push. A
device away past the tomb sweep that still holds a forgotten item
re-uploads it — "kept on that device" means it.

The remote sweep runs only when every newest object it pulled was
readable; an unreadable object means visible state is not authoritative.
It compares the objects present with the chunks manifests of `own` items
reference. A referenced chunk absent from the mirror is marked
`remote = 0` so the device holding it uploads it again. A record absent
from the mirror has its mirrored-stamp row removed, so the ordinary push
rule uploads it again in the same sync; this is how a device that was
away past the tomb horizon keeps what it still holds. Only an
unreferenced object named by a live tomb's captured chunk list is
deleted: chunks uploaded before their record lands must never look like
garbage to another device. When a device-only item shares a removed
chunk, its local row and file stay and only the mirror bit clears. Rows
for chunks no local or active-import manifest lists are removed, which
lets the app remove local files after a remote forget without racing an
import. `shelf@1` and `synced` items are refused `own` (`not_supported`).

The app validates a fetched sealed piece with `shelf_open_piece` before
keeping it. Moving an item back to `device` first downloads every
missing piece; only then may the server forget it.

## Tests the core keeps

Round trips for empty files, one-byte files, files of exactly one
maximum chunk, files that end on a cut point, and a 1 GiB generated
stream (`--ignored`, release); deduplication across two items and
inside one; a renamed, swapped, truncated or changed chunk refused; a
manifest from another item refused; a chunk sealed in another library
refused; the incompressible shortcut taken on random bytes and not on
text; seeking to every chunk boundary and one byte either side; the
transforms over a corpus of odd images (`src/fixtures/shelf_*`: baseline,
progressive, greyscale, CMYK, truncated and arithmetic-coded JPEGs; a
plain RGBA PNG, a 16-bit grey PNG, a PNG with a text chunk), each given
back as it was kept; a JPEG XL item read by a build without libjxl.
