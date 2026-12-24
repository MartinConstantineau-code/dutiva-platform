# Validation 0073: Library hosted recompaction client

Date: 2026-12-18. This record covers the client/core orchestration that writes
a recompacted hosted Library chunk through the backend's rewrite-specific
object-generation protocol. It is local disposable-backend/object-store evidence
only; it is not production deployment, B2 behavior, physical-device evidence or
release evidence.

## Reproduced defects and root causes

The focused pre-fix core regression placed a compressible chunk in a clean
admitted `synced` item and asked for recompaction work. The chunk was omitted
from `shelf_recompact_due`, and direct recompaction was refused as unsupported
because the client had no hosted rewrite orchestration. The first-upload guard
was correct, but it had become permanent: after admission the server did have
the live item reference needed for a rewrite, while the client still treated
the chunk as impossible to recompact.

The absence of durable client operation state was a second root cause. A
rewrite involves sign, object PUT and completion. Without the random operation
id and exact replacement ciphertext durable before first network use, a crash
or lost answer could not distinguish “not sent”, “object landed” and
“completion committed”; retrying as a fresh operation would violate exact-retry
semantics.

While validating the first implementation, three additional concrete defects
were reproduced and corrected:

- forgetting the last local reference to a chunk removed `shelf_chunks` but
  left its rewrite row behind (`left: 1, right: 0`); the migration now makes
  the rewrite row ciphertext owned by that chunk with `ON DELETE CASCADE`;
- the first object-server drill failed the rewrite PUT with
  `object_http_409` because filesystem-backed POSIX emulation cannot represent
  both `owner/<user>/chunks/<chunk>` and a second object beneath that key's
  textual prefix; S3/B2 namespaces are flat, so the drill now uses the
  repository's disposable SigV4-validating flat object server;
- the artificial lifecycle clock initially aged first-upload signs but not
  rewrite signs, so cleanup completion truthfully remained `0` rather than
  `1`; the fixture now ages rewrite signing evidence too.

The app-level fake initially treated every empty chunk read as an ordinary
replacement, making the pre-existing missing-piece widget test expect two
writes but observe three. The fake now distinguishes an ordinary unreadable
chunk from durable hosted rewrite evidence, and a regression proves the real
app contract: empty input is handed to the core so durable ciphertext can
repair the missing file before the report.

## Correction

Core store migration 66 adds `shelf_hosted_rewrites`: one row per chunk with a
random hyphenated operation id, exact replacement length and exact replacement
ciphertext. The row is inserted before replacement bytes are handed to the app
or any rewrite network call is made, authenticates as a shelf chunk before
use, and cascades away if the chunk itself is forgotten.

The hosted recompaction path now:

- keeps a first-upload deadlock impossible: a chunk may create a rewrite only
  when at least one clean admitted item gives the server a live reference;
- keeps an already handed-out row due so crash recovery can finish exactly
  that operation;
- serializes rewrite creation/completion with hosted object upload through
  the existing hosted sequence locks;
- refuses object-upload preparation for a manifest chunk while that chunk's
  rewrite is unresolved, so a byte-length declaration cannot certify the wrong
  local generation;
- returns durable ciphertext even when the app's chunk file is missing or the
  caller supplies empty bytes, allowing the app to repair the file before the
  exact retry;
- signs the stored operation id, PUTs only the authenticated durable
  ciphertext to the validated rewrite object URL, and completes the same
  operation;
- exact-retries after lost sign/PUT/completion answers; a completed operation
  that conflicts at signing is proven by completion rather than replaced;
- defers to another device's `rewrite_in_progress` instead of stealing it;
- rotates only the operation id after definitive terminal server evidence
  (`rewrite_cancelled`, `rewrite_expired`, `rewrite_incomplete` or
  `rewrite_size_conflict`), preserving exact ciphertext;
- treats `invalid_rewrite` as an already existing equal-or-smaller valid
  server generation, since missing only additional compression is not an
  integrity failure;
- updates local packed state and sealed length and deletes the rewrite row in
  one transaction only after server completion.

The Library app now still asks the core after a chunk-file read failure. With
durable hosted rewrite evidence the core can return exact replacement bytes;
without it the core refuses empty input and the existing unreadable-file
behavior remains.

No product facade public API changed. The new remote methods are internal
transport primitives, so neither Flutter bridge nor UniFFI generated surface
required regeneration.

## Regression evidence

Commands run locally on 2026-12-18:

- `cargo test -q -p dutiva-core --features library hosted_rewrite`: passed
  10/10 focused tests. Coverage includes hosted rewrite sign/PUT/complete,
  recovery after lost sign, PUT and completion answers, missing-file repair
  from durable ciphertext, terminal-only operation rotation, deference to
  another device's signing operation, equal/smaller server generations,
  first-upload exclusion, object-upload-shape exclusion while a rewrite is pending,
  and cascade erasure with an unreferenced chunk.
- `cargo test -q -p dutiva-core --features library`: passed 222/222 runnable
  tests (5 pre-existing optional-input tests ignored, not counted).
- `cargo clippy -q -p dutiva-core --features library --all-targets -- -D warnings`: passed.
- `flutter analyze` and `flutter test` in `apps/library`: passed with 72/72
  tests, including the durable-rewrite missing-piece regression.
- `bash tool/backend_checks_local.sh library-sql`: passed `LIBRARY PASSED`,
  `LIBRARY STORAGE PASSED`, `LIBRARY SYNC PASSED`,
  `LIBRARY EXPORT ERASURE PASSED`, `LIBRARY LIFECYCLE PASSED`,
  `LIBRARY RECOVERY KEY PASSED`, `LIBRARY SWEEP SCHEDULE PASSED`,
  `LIBRARY RECOMPACTION PASSED`, `LIBRARY MIGRATION ROLLBACK PASSED`,
  `LIBRARY QUOTA RACE PASSED` and `LIBRARY SYNC RACE PASSED`.
- `bash tool/backend_checks_local.sh library-deno`: passed Deno check and
  69/69 tests.
- `bash tool/backend_checks_local.sh library-live`: passed, including the
  real disposable PostgreSQL/PostgREST/object-server lifecycle and replacement
  cleanup evidence.
- `bash tool/backend_checks_local.sh library-supabase`: passed local Supabase
  reset/auth/device/recovery/upload/second-device/export/erasure evidence and
  `LIBRARY HOSTED OBJECT CLIENT PASSED`. Through the real core, edge and flat
  object server, a compressible hosted chunk was rewritten to a smaller
  generation, downloaded byte-exactly as that generation, and then downloaded
  byte-exactly by a second vault/device identity.
- `python3 tool/library_migration_contract_test.py`,
  `python3 tool/request_envelope_contract_test.py`,
  `python3 tool/ci_static_contracts_test.py`,
  `dart run tool/check_docs.dart` and `git diff --check`: passed.
- Full `tool/gates.sh`: passed on the implementation tree, ending
  `all gates passed`; after this evidence line was finalized,
  `dart run tool/check_docs.dart` and `git diff --check` were rerun.

No skipped test was counted as passed.

## Boundaries and remaining release defects

- This is local validation only. There is no production project, production
  migration, deployed scheduler, deployed edge runtime, B2 bucket, Canada East
  object evidence or production smoke.
- The flat object server validates SigV4 and S3 object-key semantics for the
  used operations, but it is not Backblaze B2 behavior.
- A server-side equal/smaller generation can leave this device's copy larger
  than the server's current generation. Both generations authenticate to the
  same keyed chunk id, so integrity is preserved; adopting the smaller server
  generation locally would require separate download/replacement UX and is not
  claimed here.
- Finishing an interrupted rewrite still happens through Library's existing
  recompaction pass; no background execution or metered-network policy change
  is claimed.
- Hosted sign-in/sync UI, recovery-envelope/second-device UX, device
  revocation/rename UX, safe sign-out, Auth-user deletion, erasure-receipt
  retention/purge and physical-device/browser evidence remain open.
