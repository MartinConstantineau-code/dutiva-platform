# Library implementation and playback validation

Source: [ADR-0028](../adr/0028-library-native-app.md). Dated evidence and implementation history preserved from the ADR; not a new decision. Where the record contains a founder-approved condition it remains applicable as referenced by the ADR.


Build order step 1 (the spike) started: the `shelf@1` format is in the
core (`shelf_crypt.rs`, feature `shelf`), with 10 tests and a measurement
behind `--ignored`: 906 MB/s opening on a cloud x86 machine. Re-run
2026-11-24 in release: 824 MB/s on a Windows laptop (AMD Ryzen AI 5
340), and 442 to 558 MB/s over three runs on an x86_64 Android emulator
(API 37, 4 cores, same host), the test binary cross-compiled with
`cargo ndk -t x86_64` and run through `adb shell`. That is over 100
times the 4 MB/s budget, but an emulator on a laptop is not a modest
ARM phone; the number on one is still owed.
Playback in Chrome, 2026-11-24 (Chrome 158, same laptop): a 3-minute
1080p H.264 film at 8.1 Mbit/s (183 MB, 175 chunks), sealed as
`shelf@1` and fetched by byte range from a local stand-in for the
storage provider, opened by the core's `shelf_crypt` built to
WebAssembly in a worker and fed to Media Source Extensions. Three runs
each, against the same film unencrypted in a plain `<video>`:
opening ran at 160 to 207 MB/s; first frame 1.63 to 1.76 s encrypted
against 1.88 to 2.42 s plain; a seek had its data ready (`seeked`) in
85 to 367 ms encrypted against 107 to 576 ms plain, and the next frame
painted about 1.0 s after a seek in both, so that second is the
browser's, not the decryption's. The finding: Media Source Extensions
take fragmented MP4 with an index (`sidx`), so an ordinary MP4 has to
be fragmented on the device at import or by a demuxer in the worker;
which one is still open.
Playback on Android is not measured: the only emulator image here (API
37.2, 16 KB pages) restarts its framework every 30 seconds on this
host (its compositor fails an assertion on the host's
`ReadColorBufferDma`, and its UWB service panics), under every GPU
mode tried. The Android harness is built, outside the repo (ExoPlayer
with a data source that opens each 1 MiB chunk in memory, against a
full decrypt to a cache file and the unencrypted file), and waits for a
phone or another image. Gate 1 stays open until it runs.
The founder then chose to finish the web app first (2026-11-24), the
Android measurement deferred. Build order steps 2 and 3 are built for
the web: the core's `shelf` domain (`shelf.rs`, migration 28) and
`apps/library` as a testing build, seen in Chrome on the real core
([Library app](../wiki/Library-App.md)). Its limits, confirmed by the
founder the same day: 16 GiB a file on a device, words read and thumbnails
made for files up to 64 MiB, 2 MiB of words kept per item, titles and
authors 200 characters, 20 tags of 40, notes 4,000, collection names
80. Fragmented MP4 is settled without changing the file: the core
plans fragments over the file's own index and the app streams them
(`shelf_media.rs`); a 183 MB film with its index at the end played
2.9 s after the tap, seeks ready in 180 to 312 ms. A browser that
hasn't made the site's storage persistent can clear the library when
the disk runs short (seen in Chrome): the app says so and asks people
to install it. The app pages' security
policy needs `blob:` in `connect-src`, `media-src` and `frame-src` for
this app.
Decision 14 is built (2026-11-25): the `own` place in the core —
`shelf_own.rs` behind a minimal S3 client (`shelf_s3.rs`, feature
`shelf_own`, store migration 32) — and in the app (`apps/library`'s
own-storage screen, a place move on an item, `shelf_fetch` for a piece
the device doesn't hold). Item and collection records sync
last-writer-wins on sealed `rec-`/`tomb-` keys; sealed chunks upload
by name under `chunks/`. `synced` and `shelf@1` items are refused for
`own` (`not_supported`): the former has no backend, the latter no
remote upload path. First verified by core tests over an in-memory `S3`
fake simulating two devices; a live SigV4 round-trip against a real
S3 server (`rclone serve s3`) checked the signing — the ignored test
`shelf_s3::tests::live_round_trip`, run with `DUTIVA_OWN_E2E` set.

Audit hardening of 2026-12-12: item records are version 2 and
compressed before sealing (version 1 remains readable); Library's S3
transport alone is bounded at 64 MiB because a worst-case 16 GiB item's
chunk-id entropy cannot fit the ordinary 16 MiB member-endpoint ceiling;
an item record is written only after every chunk its manifest names is
present. Timestamps
compare by their fixed-width digit stamp, collection records pull before
item memberships, copied records/tombs are rejected by their sealed object
id and timestamp, a tomb is written before the records it replaces are
removed, and one unreadable object is skipped without stopping or being
trusted against the rest. Missing mirror chunks are requeued, an upload is certified only after
its bytes prove the chunk name they are written under, a remote-only
piece is validated and cached when read, and moving an item back to
`device` downloads every missing piece before the forget is queued. Zip
directory scans are bounded (8,192 central entries, read once through an
index rather than once per chapter, beside the existing per-entry and
cumulative inflation caps), and untrusted MP4 indexes are validated before
allocation with one open stream and a 64 MiB index ceiling. Collection
records push before the item records whose memberships they must precede;
a forget is stamped one nanosecond after the visible row it replaces when
another device's clock was ahead, and older remote collection state cannot
overwrite a newer local row merely because mirror bookkeeping was lost;
a tomb already carried locally is not pulled back as another device's
delete, so moving an item back to `device` survives its own mirror forget;
remote garbage collection is authorized only by the chunks a tomb captured
when its forget was made, so chunks of an upload whose record has not
landed are preserved; upgraded pre-`own` collections keep a truthful sync
stamp; an unmirrored deletion never expires before it is sent; a remote
record missing after the tomb horizon is uploaded again; and the sweep is
skipped when any newest object was unreadable. The own-sync fake now carries 28 tests.
Library's page also permits scheme-wide HTTPS in `connect-src`, because a
member-owned endpoint cannot be named in the deployed policy; scripts
remain first-party. On 2026-12-13 the Linux desktop build was exercised in
English and French, light and dark, against disposable files and a local
rclone S3 service: encrypted import/open, collections, search refresh after
delete/restore, persistence across restart, encrypted upload to `own`, and
moving back to `device` with the item and bytes preserved all passed.
