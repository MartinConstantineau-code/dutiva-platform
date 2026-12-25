# Validation 0080: Library hosted two-device transfer in the browser

Date: 2026-12-18. This record covers independent browser evidence for the
Library device-transfer flow implemented and hardened in validations 0074,
0075, 0076 and 0077. It is local disposable-backend evidence only; it is not
production deployment, B2 behavior, physical-device evidence or release
evidence.

## Purpose and starting states

The drill used the clean committed tree at `1c71f90d` and two independent
headed-Chromium profiles with separate persistent browser storage. The build
was compile-time configured for disposable local Supabase and ran as the real
Flutter web/WASM application. Mailpit supplied real emailed one-time codes and
a disposable SigV4-validating flat object store held ciphertext objects. No
production resource, production credential, mock core, authentication bypass
or session copying was used.

The required starting states were verified before transfer:

- profile A activated hosted sync as `Transfer Browser Alder` with a real
  Mailpit code, created unique collection `Transfer Shelf 630071`, imported a
  70-byte synthetic text file, explicitly moved it to Dutiva sync, and reached
  exactly `Encrypted sync is up to date.`;
- profile B was a separate fresh empty vault and was not signed into hosted
  sync.

## Browser evidence

The copy/paste transfer path passed end to end:

1. B produced a shaped hyphenated DLT1 invitation. Its displayed comparison
   check was `AGVGG43PO2 · WW4EXDRCTO`.
2. A received that exact invitation through the send-transfer field, displayed
   the same invitation check, and its confirmation control was checked.
3. A produced a shaped hyphenated DLT2 reply. Its displayed comparison check
   was `AHOQHPQ4TV · DPRVMDLIQJ`.
4. B received that exact reply, displayed the same transfer check, checked its
   confirmation control and accepted.
5. B showed `This device now uses the same library key.`
6. Only after acceptance, B requested a second fresh real Mailpit code and
   activated the same synthetic account as distinct device
   `Transfer Browser Birch`.
7. B's inventory showed both `Transfer Browser Alder` and
   `Transfer Browser Birch`, with Birch marked `This device`.
8. B showed `Transfer Shelf 630071` and `transfer-note-630071` as a 70-byte
   document stored with Dutiva sync.
9. Opening the file triggered a real authenticated object download and visibly
   rendered exactly:
   `DLT browser byte check 630071: exact synthetic text survives transfer.`
10. A post-download manual sync then reached exactly
    `Encrypted sync is up to date.`

The first post-registration sync on B truthfully said some encrypted files
were still waiting because its object chunks were not yet local. Opening the
file performed the authenticated download, after which manual sync reached the
exact up-to-date copy. That is correct lazy object retrieval, not a transfer
failure.

The complete DLT1/DLT2 strings are deliberately not copied into this record.
They were consumed in the drill. The retained cropped evidence focuses on the
public comparison checks rather than complete transfer codes.

## Runtime and network evidence

- Both emailed activation codes appeared in the English and French sections of
  their respective bilingual Mailpit messages.
- Nine `shelf_devices` inventory reads returned HTTP 200.
- Two object-store responses returned HTTP 200: A's upload and B's
  authenticated download.
- Zero browser console errors and zero page errors were reported.
- Zero application, authentication, inventory, edge or object-store requests
  failed.
- Zero horizontal-overflow violations were reported at the tested desktop
  size.
- Chromium reported four static font `net::ERR_ABORTED` events
  (`MaterialIcons-Regular.otf` in A and three Lucide fonts in B). These are
  the known Chromium/Flutter cancellation artifacts for font downloads, not
  application/API failures; they are not counted as product defects or hidden
  in the network summary.

Flutter web does not expose every canvas-rendered string in DOM semantics.
The automation used the product's visible Copy controls for exact code
capture and verified rendered comparison checks/opened text from
full-resolution screenshots. This limitation is recorded rather than treated
as invisible coverage.

## Supporting validation suites

Independent validation run against the same tree:

- targeted Rust transfer tests: 4/4 passed, including no library key in either
  code, wrong-invitation rejection and refusal to replace a nonempty library;
- `flutter analyze` in Library: passed;
- `flutter test` in Library: 103/103 passed;
- WASM Clippy for the Library core composition: passed with warnings denied;
- UniFFI compile check: passed;
- documentation/binding parity: clean across 244 Markdown files;
- product binding surface and product feature composition: passed;
- Library Deno tests: 69/69 passed;
- Library PostgreSQL/RLS schema, storage, sync, export-erasure, lifecycle,
  recovery-key, sweep, recompaction, rollback, quota-race and sync-race
  suites: passed;
- edge configuration contract: 2/2 passed;
- dependency security scan: 847 locked packages, no known vulnerabilities.

The full repository `tool/gates.sh` had already passed on this exact product
code tree in validation 0079; this record adds documentation/evidence only.

## Artifacts

The session retains the executable harness
`library_transfer_two_device_e2e.py`, `evidence.json`, an evidence archive,
the edited recording, full-resolution audit screenshots and cropped comparison
images. The cropped images evidence matching invitation/transfer checks,
two-device inventory and byte-correct opened text. They do not contain the
complete transfer codes.

## Boundaries and remaining defects

- QR camera scanning was not exercised; the copy/enter path was.
- Negative paths were not exercised in the browser: mismatched checks,
  tampered DLT1/DLT2, cancellation, expiry or interruption/retry.
- The file was small and single-chunk; large/multi-chunk browser transfer was
  not exercised here.
- The file was not added as a member of the collection; collection and file
  synced independently.
- French, dark theme, mobile layout, physical devices, two separate machines,
  production Auth/B2 behavior and deployment were not exercised.
- Device rename/revocation/replacement UX and semantics, recovery-envelope
  format/rotation/replacement, simultaneous first-registration race behavior,
  Auth-user deletion, erasure retention/purge and browser quota/eviction proof
  remain open.
- No production deployment or merge exists.
