# Validation 0262 — Library DLS1 adversarial doubles harness

<!-- evidence-metadata
date: 2026-12-29
environment: disposable
result: passed
products: library
-->

Date: 2026-12-29
Status: passed — adversarial meta-evidence complete for the implemented
double classes; rollback/fork, object resurrection and clock skew recorded as
stated limits per the design, **not** as passes. **a conformance or
adversarial pass is a gate for client integration, not production
authorization** (docs/architecture/backend/library-sync-conformance.md section 8)

## Scope

Design section 5 of
[library-sync-conformance.md](../architecture/backend/library-sync-conformance.md): the
conformance corpus proves what correct endpoints do; this milestone proves
the corpus and the client-visible invariants **detect incorrect behavior**,
and that exact-retry semantics recover from transport loss. Deliverables:

- `tool/library_sync_adversarial.py` — the adversarial meta-harness;
- `docs/specs/library-sync-adversarial-matrix.json` — the machine-readable
  detection matrix and stated-limit register, structurally validated in
  `tool/library_sync_vector_test.py` (drift-checked against the conformance
  manifest: anchors must be real corpus cases);
- conformance corpus strengthening in `tool/library_sync_conformance.py`:
  `need_wellformed_feed_page` asserts the protocol 7.3 wire contract
  (strictly ascending integer `serverRevision` beyond the incoming cursor,
  page-cursor consistency, truthful boolean completion, row-limit adherence,
  empty-page progress) at 12 success-path feed reads across 10 cases.

## Evidence

`py -3 tool/library_sync_adversarial.py --fixture-dir … --report …` —
exit 0, `clean`, on this Dockerless Windows machine, all arrangements
host-only (the harness reuses the adaptive provisioning of validation 0261).

### Lossy transport double (design 5.1) — 3/3 probes recovered

The conformance corpus already proved drop-after-forward recovery per
operation. The generalized remaining fault types, each injected once around
a committed mutation through a one-shot MITM fault proxy:

- `lossy.truncated-body-exact-retry` — response body truncated mid-stream
  (declared content-length, partial bytes); exact retry recovered the
  byte-identical committed receipt;
- `lossy.delay-beyond-timeout-exact-retry` — response held beyond the client
  timeout; exact retry recovered byte-identically;
- `lossy.duplicate-request-dedupe` — identical mutation bytes fired
  concurrently (the transport shape of a retry racing the original): both
  posts succeeded with **identical receipts**, one application, exactly one
  feed row.

### Misordering endpoint double (design 5.2) — 4/4 modes detected

A persistent MITM interposed at the sync endpoint rewrites responses per
mode while the upstream arrangement stays honest; the full 26-case corpus
then runs against the rigged surface. Matrix contract per mode: the corpus
must go red, anchor cases must fail, and no failure may be a harness error.
All four modes satisfied it:

| mode | corpus result | anchor detection |
|---|---|---|
| reverse-feed-rows | 2 failed, 20 passed, 4 skipped | `sync.mixed-feed-paging` failed |
| reuse-feed-revisions | 2 failed, 20 passed, 4 skipped | `sync.mixed-feed-paging` failed |
| false-completion | 1 failed, 12 passed, 13 skipped | `sync.write-exact-retry-feed` failed |
| rewrite-conflict | 1 failed, 12 passed, 13 skipped | `sync.write-exact-retry-feed` failed |

Detection shapes differ honestly by mode. Ordering violations (reverse,
reuse) pass the early single-row pages undetected — one row cannot be out
of order — and fail at the first deterministic multi-row page. Completion
and conflict violations fail at first opportunity and cascade-skip the
dependency chain, which is what a real broken endpoint does to a client;
the skips are recorded as evidence, not enforcement.

**The double immediately earned its keep**: the first reverse-feed-rows run
passed `write-exact-retry-feed` green because the corpus asserted per-row
content but never sequence — a real conformance vacuum, since protocol 7.3
makes ascending `serverRevision` order and truthful completion the wire
contract (and section 15 requires ordering/completion conformance evidence).
The corpus strengthening above is the fix; it passes 26/26 against the
honest arrangement and is what the anchors now detect with.

### Object-tampering store (design 5.4) — 3/3 probes evidenced

The fixture store is in-process, so tampering is exact:

- `tamper.wrong-length-completion-refused` — a truncated object in the
  store is refused at completion with 409 `upload_incomplete`: endpoint
  byte-length verification fires;
- `tamper.wrong-bytes-same-length-visibility` — substituted bytes **at the
  declared length** are accepted endpoint-side (`endpointAcceptedSubstitution:
  true`). This is correct-by-design transparency, now evidenced: chunk
  content is opaque ciphertext to the endpoint, so same-length substitution
  is invisible there and integrity is the client-side encryption MAC;
- `tamper.download-substitution-comparison` — after an honest commit,
  substituting store bytes and re-downloading shows the endpoint still signs
  the download without error while the byte comparison observes the
  substitution: detection is exactly the client-visible invariant a real
  client exercises.

### Stated limits (design 5.3–5.5) — recorded, not passed

`docs/specs/library-sync-adversarial-matrix.json` carries the honesty
register, embedded verbatim in every adversarial report:

- **rollback/fork** — DLS1 revisions are server-assigned ordering evidence,
  not a signed transcript; within the replayed window a rolled-back endpoint
  is indistinguishable to black-box evidence. Detection requires
  client-persistent cross-time state or signed-transcript hardening, which
  protocol section 17 lists as an open profile decision. The corpus asserts
  the invariants such hardening would build on (strictly ascending
  revisions, truthful completion, receipt stability);
- **object resurrection** — neither endpoint nor client can distinguish a
  resurrected object from a never-deleted one through the protocol;
  detection is out-of-band (store audit, billing/quota reconciliation);
- **clock skew** — scoped out with reason: device clocks are never ordering
  authority in DLS1 (7.2), so there is no endpoint-conformance surface on
  which device time varies behavior at all. Adjacent evidence (expired/
  revoked credential refusal, rotation renewal) already exists in the
  corpus; client-local scheduling testing belongs to client test suites.

## Honest limits

- The misordering double rewrites responses of an otherwise honest endpoint.
  Endpoints that are wrong at write time (accepting mutations they should
  refuse, losing rows at rest) are different defect classes; some are
  covered by the corpus itself (shape/conflict refusals), others belong to
  future fault-injection at the storage layer.
- `rewrite-conflict` covers write-action conflict receipts only; device and
  storage surfaces have their own conflict shapes.
- Adversarial runs are not wired into default gates: a full pass provisions
  six disposable arrangements serially (on the order of ten minutes host-only).
  The matrix is statically validated in `tool/library_sync_vector_test.py`,
  which remains in `tool/gates.sh`.
- None of this is evidence about real object-store behavior, client
  implementations, or production availability — unchanged from 0261.

## Reproduce

```bash
py -3 tool/library_sync_adversarial.py \
    --fixture-dir temp/adversarial-fixture \
    --report temp/adversarial-report.json
py -3 tool/library_sync_vector_test.py
```

Requires the same host arrangement as 0261. Everything is loopback-only and
disposable; each provisioned member fixture is throwaway.
