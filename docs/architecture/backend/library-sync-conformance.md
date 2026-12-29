# Library synchronization endpoint conformance design

**Status:** implemented_local (2026-12-29); the vector validator and a
27-case endpoint-neutral runner pass in full against the disposable
portable-local profile (27/27, including both `DLP1` pairing cases) and
against reference-local (25 pass, 2 skip — the pairing cases correctly
requiring the portable binding), host-only without Docker. Protocol section
15 coverage is mapped in validation 0263; the lossy/misordering/object-tamper
doubles of section 5 are implemented with detection evidence in validation
0262, and rollback/fork, object resurrection and clock skew are recorded as
stated limits rather than passes.
**Protocol:** [`DLS1`](../../specs/library-sync-protocol.md)
**Pilot plan:** [Library pilot preparation](../../plans/library-pilot.md)

This design turns the existing reference-specific Library tests into a
portable conformance suite. Passing it is evidence that one endpoint binding
implements `DLS1` behavior; it is not evidence that a production provider,
hosted deployment or client integration is safe.

## 1. Existing evidence and why it is not yet conformance

The repository already has valuable reference evidence:

- PostgreSQL function/state-machine tests under
  `backends/library/supabase/tests/*_test.sql`, run against the migrations and
  Supabase stand-ins;
- `library_supabase_e2e.py`, a disposable local Supabase/Auth/PostgREST plus
  host-edge and POSIX-backed S3-compatible end-to-end fixture;
- `library_live_postgrest.py`, a disposable bare PostgreSQL/PostgREST fixture
  with a small Supabase-shaped auth proxy, direct edge servers and a
  SigV4-validating object double;
- focused Deno router tests beside `backends/library/supabase/functions`.

`library_live_postgrest.py` already proves that the schema and direct database
surface can run without Supabase local services, but it still embeds its
assertions in one fixture-specific script, uses reference function shapes and a
Supabase-shaped auth proxy, and does not expose a reusable operation corpus or
machine-readable case manifest. None of these tests can yet run unchanged
against a member-controlled endpoint or a malicious/lossy test double.

`DLS1` conformance therefore uses three separable layers:

1. offline canonicalization/fingerprint vectors;
2. an endpoint-neutral HTTP operation runner;
3. stateful failure/adversarial fixtures.

## 2. Implemented vector validation

[`library-sync-vectors.json`](../../specs/library-sync-vectors.json) is the
machine-readable canonical corpus. `tool/library_sync_vector_test.py`
independently validates:

- canonical padded base64 acceptance/refusal, including unused padding bits;
- hyphenated UUID normalization to lowercase;
- sync-write fingerprint version 2;
- device rename/revocation fingerprint version 1;
- wrapped recovery-envelope ciphertext fingerprints.

The checker intentionally reimplements the rules rather than importing
endpoint code, so a bad transcription in either place is detected. It is part
of `tool/gates.sh`. In addition, the reference `library-sync` Deno tests load
the same checked-in vector file and prove the edge implementation's canonical
base64 and payload-fingerprint helpers match it. That is implementation-level
vector evidence, not live transport or database conformance.

The endpoint-neutral runner must still send valid and invalid
canonical-base64 cases to a live reference fixture and compare stable
refusals, then compute/send payloads whose fingerprint behavior is observable
through exact retry and `operation_conflict`.

## 3. Endpoint-neutral operation runner

`tool/library_sync_conformance.py` is the initial Python runner. It has no
Supabase SDK dependency. Its reference-local and portable-local profiles create
their own disposable database/object/endpoint fixtures; the external `other`
profile uses these inputs:

```text
--sync-base-url <url>
--storage-base-url <url>
--member-token <credential-reference-or-file>
--fixture-dir <directory>
--profile <reference-local|portable-local|other>
--report <json path>
```

`--sweep-base-url`, `--expired-token`, `--revoked-token` and `--sweep-secret`
are optional capability inputs. Secret values use `env:NAME`, `file:PATH` or an
existing file path; literal credentials are rejected. The portable-local
profile requires only `--fixture-dir` and `--report` because it provisions its
own disposable credentials. The external profile mutates and then erases the
supplied member fixture; it requires `--destructive-member-fixture` and must
never be pointed at production or a member's real account.

Credentials must come from environment/secret references, never command-line
literals that persist in shell history or test output. External endpoint URLs
must be HTTPS, except loopback HTTP for local fixtures, so member credentials
are not sent over plaintext network transport. The runner treats URLs as
deployment bindings, not protocol semantics. For member-controlled
implementations one base URL may serve both surfaces.

The endpoint fixture owner supplies a small control hook outside the member
API:

- create a fresh member and provisioning state;
- produce one valid member credential and controlled expired/revoked variants;
- reset object storage;
- expose object bytes/metadata through a test-only operator interface;
- advance lifecycle retention time or invoke a lifecycle pass;
- inject controlled transport loss where possible.

That control hook is conformance-test infrastructure, not part of `DLS1`. A
profile that cannot provide it cannot complete lifecycle/adversarial
conformance, though it may still run positive member-operation cases.

The runner emits a stable JSON report with each case id, outcome, stable
refusal, retry count and state evidence. It must distinguish:

- no response/transport uncertainty;
- definitive stable refusal;
- successful durable outcome;
- incorrect state discovered by later reads or object evidence.

A report with only HTTP 2xx results is not conformance evidence.

## 4. Case manifest

[`library-sync-conformance-cases.json`](../../specs/library-sync-conformance-cases.json)
is the checked-in machine-readable manifest, with one entry per case: id,
protocol section, required capability, dependencies and expected durable
evidence summary. The implemented subset currently covers inactive-token
refusal, device registration/rename/revocation exact retry and conflict,
post-revocation credential/access failure and revoked-device resurrection
refusal, `DLP1` bootstrap pairing claim exact retry after response loss,
pairing expiry/consumption/alteration refusal, member/device credential
binding, additional-device pairing creation exact retry, credential rotation
exact retry/fallback and revocation, all seven invalid canonical-base64 vectors, uppercase UUID normalization,
upload open retry/conflict, chunk declaration idempotence/conflict/overflow,
missing-object and partial-object completion refusal, premature commit refusal,
interrupted object PUT retry, byte-exact object round trip, sync write shape
refusals, exact retry/conflict/feed, response-loss exact retry, mixed
item/collection feed paging, decoded-ciphertext byte-budget paging,
rate-limited exact retry with unchanged durable
state, wrapped recovery-envelope exact retry/replacement, stale/correct
compare-write evidence, concurrent compare-write serialization,
recompaction cancellation/exact-retry/generation download evidence, delete
tombstones, tombstone object-cleanup preparation/download-capability refusal
during signed-URL drainage, accelerated tombstone-retention preparation,
lifecycle sweep deletion to exact per-item zero, export metadata, batched cleanup-status transport,
quota-reservation refusal, sweep authorization and the
drainage/account-erasure exact-retry path. Every
endpoint-neutral case passes in both disposable local profiles; the two
profile-specific `DLP1` cases pass in portable-local and skip in reference-local. That is still a
small positive/control-hook subset, not full `DLS1` conformance. The full
target matrix remains:

### 4.1 Canonical transport and fingerprints

- valid base64 variants accepted byte-for-byte;
- whitespace, URL-safe substitution, interior/excess padding and nonzero
  padding bits refused;
- uppercase UUID normalized before exact retry fingerprinting;
- same operation id plus altered ciphertext, target, revision or manifest is
  `operation_conflict`;
- exact retry under an exhausted rate window is recorded as the documented
  liveness boundary and never as license to mint a replacement operation id;
- duplicate JSON member names are rejected when the binding promises that
  hardening; otherwise the profile records the reference last-value-wins
  limitation rather than silently diverging.

### 4.2 Device inventory

- register exact retry and same-id different-label `device_conflict`;
- rename exact retry, altered reuse, missing target and revoked target;
- revoke exact retry, altered reuse, post-revocation refusal and replacement
  registration;
- revocation of the calling registration after another mutation commits makes
  that mutation's later retry fail closed at the access boundary rather than
  applying twice;
- revoked registration cannot be resurrected with the same device id.

### 4.3 Recovery envelope

- first insert, exact replay, replacement by a distinct operation, then exact
  replay of the first operation after replacement;
- altered reuse is `operation_conflict`;
- malformed or noncanonical ciphertext is refused before storage.

### 4.4 Compare-write and feed

- first insert with `baseRevision:null`;
- exact retry after simulated response loss returns original revision;
- stale base returns a durable conflict outcome and leaves ciphertext/revision
  unchanged;
- correct base updates atomically;
- item upsert without a committed same-item manifest is refused;
- collection writes reject manifests and item upserts require them;
- mixed item/collection rows order by one server sequence;
- cursor paging, maximum rows, byte budget and truthful `complete` are exact;
- malformed/unknown feed rows cause client-side fail-closed evidence in the
  client integration phase, not endpoint conformance alone.

### 4.5 Upload sessions

- open exact retry and altered reuse;
- batched chunk declaration exact/idempotent behavior and conflicting byte
  declaration;
- sign before declaration, wrong object byte length, missing object, partial
  object and already-present dedupe;
- concurrent same-length and different-length first uploads where the fixture
  can create real concurrency, including a completion that commits before the
  endpoint's post-signing-evidence ledger re-check: no overwriting PUT
  capability may be issued after that already-ledgered state is observed;
- commit before/after all chunks, byte-total mismatch, commit retry and use
  of an uncommitted, expired or orphan-cleaned manifest in sync admission;
- expired committed-but-unadmitted upload cleanup, including deterministic
  handoff when another open or committed upload still protects the chunk;
- interruption after sign, after object PUT and after completion uncertainty.

### 4.6 Recompaction

- rewrite must shrink;
- signed rewrite objects use generation-specific keys and never overwrite a
  currently readable object;
- wrong-sized/missing rewrite completion cancels without accounting mutation;
- successful rewrite switches object key/size/usage atomically;
- superseded and cancelled generations drain before deletion;
- exact retry after uncertain completion is stable.

### 4.7 Download, deletion and lifecycle

- signed download length/content matches ledger evidence;
- deleting chunk is `chunk_deleting`;
- replacement cleanup never captures current live item content;
- tombstoned item cleanup captures the correct retained references;
- per-item `cleanup_status` reaches exact zero only after object evidence is
  absent/confirmed;
- retention does not delete before the configured boundary and does delete
  after it;
- deletion rows with noncanonical or wrong-owner object keys are never used
  to mutate objects;
- provider already-absent and externally failing DELETE cases remain honest.

### 4.8 Export and erasure

- export paging, metadata minimization, usage bytes, device labels and
  recovery-envelope ciphertext;
- object export pages do not repeat chunks and signed bytes match;
- erasure begins without requiring an active device;
- objects-pending state is honest before lifecycle completion;
- finish removes external identity only in the same atomic final stage where
  the profile has one;
- unauthenticated retry succeeds only with the original operation id;
- a different or missing receipt is refused;
- minimal erasure receipt remains while member rows are gone.

## 5. Lossy and adversarial doubles

The same member-operation corpus must run against controlled test doubles.
A double is not an endpoint candidate; it proves the harness and client-visible
invariants detect incorrect behavior.

Required doubles:

1. **lossy transport proxy**: drops a response after forwarding a committed
   mutation, truncates response bodies, delays beyond client timeout and
   duplicates requests;
2. **misordering endpoint**: returns rows out of sequence, reuses revisions,
   truncates pages while claiming completion or loses a conflict receipt;
3. **rollback/fork endpoint**: replays older state or gives two devices
   incompatible ordering evidence;
4. **object-tampering store**: returns wrong bytes, wrong length, stale object
   metadata or silently retains/reappears deleted objects;
5. **clock-skewed fixture**: advances device time independently of endpoint
   and lifecycle time.

Expected results differ by case. Exact retry must recover from transport loss;
protocol violations must be reported as nonconformance. Where `DLS1` currently
cannot cryptographically detect rollback/forking, the report must state that
limit explicitly rather than converting it into a pass.

## 6. Reference fixture arrangement

For the disposable Supabase reference, reuse the existing pinned VersityGW
POSIX-backed object fixture and local Supabase/Auth services. Extract reusable
member operations from `library_supabase_e2e.py` rather than deleting that
test; it remains the high-value reference integration fixture.

The reference runner should layer as follows:

```text
tool/library_sync_reference_fixture.py
  starts/stops disposable Supabase services and object fixture
  exposes conformance control hook
tool/library_sync_conformance.py --profile reference-local
  runs endpoint-neutral cases against live edge handlers
```

The SQL migration tests remain authoritative for database-internal atomicity
details that black-box HTTP cannot observe directly. The conformance report
links both black-box HTTP evidence and SQL-internal evidence instead of
pretending either alone covers the whole protocol.

## 7. Portable endpoint arrangement

The first member-controlled endpoint adapter should expose the same operation
semantics without Supabase Auth, PostgREST, edge paths or service-role RPC
names. Portable PostgreSQL is acceptable where it supplies the required
transactions, unique constraints, sequences and serialization.

The adapter must document its binding map:

- authentication/pairing proof to member identity;
- operation URL/path mapping;
- error/status mapping;
- object signing and credential custody;
- lifecycle scheduler;
- backup/restore of endpoint metadata;
- identity/key rotation and migration behavior.

It does not pass conformance merely because it reuses the same SQL. It must
pass the same black-box member corpus and lifecycle evidence under its own
authentication and deployment binding.

## 8. Non-goals and evidence limits

This harness does not prove:

- real Backblaze B2 or Google Drive behavior, hidden versions, lifecycle,
  CORS, quota, egress or cost;
- browser/native client integration;
- recovery-code or pairing user experience;
- endpoint backup/disaster recovery;
- production availability, monitoring or abuse economics;
- freedom from endpoint metadata inference;
- cryptographic fork/rollback detection, which remains an open hardening
  question.

Those remain separate pilot evidence rows. A conformance pass is a gate for
client integration, not production authorization.
