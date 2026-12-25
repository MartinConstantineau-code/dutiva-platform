# Validation 0178: Wellness field-guide conditional writes

Date: 2026-12-21  
Status: implemented; focused live, regression and mutation evidence passed; canonical full gates pending

## Scope

Validations 0176 and 0177 made Wellness journal and health-record writes
conditional on server-issued revisions. Issue #3's last-writer-wins defect
also applied to the field guide: line and section RPCs assigned
`sync_revision` but neither the client nor the RPC used it as a
compare-write precondition. This validation covers guide lines and guide
section consent rows only; habits, ticks, check-ins, day modes and journey
switches remain separate slices rather than being silently treated as fixed
here.

## Reproduction and root cause

The legacy fifteen-argument guide-line RPC preserves the pre-fix admission
contract during client cutover. The live drill uses it to reproduce the
original defect directly: one row is created, a first edit is admitted, and
an independently staged overwrite is then admitted without any base check.
PostgreSQL converges to the later overwrite and holds three successful
mutation receipts (`state=1|3`). That is silent last-writer-wins, not conflict
evidence.

The root cause matched the journal/record defect class: guide admission
carried no authoritative base revision. Two offline mutations of one line or
section therefore collapsed to write order even though every individual write
was authenticated, receipted and server ordered.

Implementation hardening exposed one concrete SQL defect before live evidence
could pass: the conditional upsert referenced the table by its original name
inside an aliased `INSERT ... ON CONFLICT` statement, so PostgreSQL rejected
the conditional write with `invalid reference to FROM-clause entry`. The
compare-write guard now references the row alias actually in scope. Static
mutation evidence covers that guard.

## Implementation

Server migration
`backends/wellness/supabase/migrations/20261221020000_guide_conditional_writes.sql`
adds a sixteen-argument conditional `portal_guide_line_write` and a
four-argument conditional `portal_guide_section_write`, while keeping the
fifteen-argument line and three-argument section legacy functions as the
client-cutover compatibility paths. Each conditional form:

- accepts `p_base_revision` in addition to the exact operation identity and
  mutation facts;
- includes the base revision in the exact-operation receipt fingerprint;
- creates a genuinely new row only with no base;
- requires a mutation of an existing server row to match its current server
  `sync_revision`;
- raises `sync_conflict` for a stale, unknown or impossible base without
  writing;
- returns the admitted server revision;
- preserves the legacy fingerprint byte-for-byte for old receipts;
- lets an upgraded client's otherwise identical retry replay such a
  pre-conditional legacy receipt, while changing only the base on a new
  conditional receipt remains `key_conflict`;
- serializes independent operations for the same member row in the admission
  transaction.

Local migration `core/dutiva-core/src/migrations/0071_guide_server_revisions.sql`
adds `server_revision` to encrypted guide-line and guide-section rows. The
core now:

- reads each row's authoritative server revision into `GuideLinePush` or
  `GuideSectionPush`;
- sends it as `p_base_revision` through the Supabase adapter;
- requires the RPC response's returned server `revision`;
- writes that returned revision when the exact local revision is admitted;
- stores server revisions for rows replaced by a clean pull, which also
  reconciles a clean pre-upgrade row whose base metadata did not exist;
- leaves conflicted/held rows unrebased instead of guessing;
- marks a stale write `sync_conflict` instead of overwriting the first
  admitted server row;
- presents a visible conflicted guide-line mutation as still pending rather
  than falsely reporting it as synchronized.

`core/dutiva-core/examples/wellness_row_sync_probe.rs` gains guide modes so
the live drill can create, edit, archive, share and unshare guide state
through the public Wellness facade. The PostgREST harness now exercises both
conditional RPCs directly: correct create/update/archive/share, exact receipt
replay, altered-operation `key_conflict`, base-only altered reuse
`key_conflict`, stale and unknown-base `sync_conflict`, upgraded retries
replaying legacy pre-conditional receipts, and exact final PostgreSQL
row/receipt state.

`tool/ci_static_contracts_test.py` requires the schema, core, adapter,
harness, probe and migration evidence end to end. `docs/wiki/Sync.md` and
`docs/wiki/Store-and-Encryption.md` document the behavior in the same commit.

## Regression evidence

The focused Rust regressions pass:

- `api::tests::a_stale_guide_removal_is_refused_without_overwriting_the_edit`:
  the first admitted edit remains server truth, the second device's stale
  archive is marked `sync_conflict`, no third receipt is written, and the
  first device still sees the edited line as synchronized;
- `api::tests::a_stale_guide_section_share_is_refused_without_overwriting_the_unshare`:
  the first admitted unshare remains server truth and the stale share writes
  no receipt;
- `api::tests::a_refused_guide_edit_remains_visibly_pending`: a visible
  conflicting edit remains pending with `sync_conflict` rather than being
  falsely presented as synchronized;
- `api::tests::a_clean_legacy_guide_line_reconciles_its_server_revision_on_pull`:
  a clean row written before base metadata existed is rebased from the
  authoritative server pull, after which a conditional edit succeeds.

The Wellness core suite passed 408 tests with one pre-existing ignored test
(`/home/ubuntu/wellness-core-tests-0178.log`, SHA-256
`e426a9910480d3e90851823aeadc5278de61b97f744f75157a9aa0691944e527`).
`cargo clippy -p dutiva-core --features wellness --all-targets -- -D warnings`
passed (`/home/ubuntu/clippy-0178.log`, SHA-256
`91723be51b5b02c5a286e0a203a34a64eab30eaa6a740f29ebf4e8cb68cfd756`). The
Wellness migration contract passed
(`/home/ubuntu/wellness-migration-contract-0178.log`, SHA-256
`901cde19990121c96e27fcf32b4c833d7cee69e1eb82e7b2a8fccf8a4c6ccc47`), and the
migration scanner passed (`/home/ubuntu/migration-scanner-0178.log`, SHA-256
`fe008aab760eb03ccac7578e2b84665b1b50b0d7f855b17a0c7a8d039435b658`).

## Focused live evidence

`python3 backends/wellness/supabase/tests/member_row_sync_postgrest.py` passed
against disposable loopback-only `postgres:18` and `postgrest/postgrest:v14.1`
(`/home/ubuntu/wellness-guide-conditional-0178-final.log`, SHA-256
`0b3a55812cd25d4802b67b9753138cebeb9c4014dafd11d330d7a538cec0a1f2`). The final
evidence included:

- validation 0176's journal conditional write/delete/clock-skew evidence and
  real-core same-row conflict preservation;
- validation 0177's direct record conditional-write evidence and real-core
  same-row conflict preservation;
- the legacy guide last-writer-wins reproduction converging to the stale
  overwrite with exact state `1|3`;
- a timed same-base conditional guide-line race admitting exactly one write,
  refusing the other as `sync_conflict`, and leaving exactly the winner's body
  plus two mutation receipts;
- direct conditional guide-line create/update/archive evidence, including
  exact replay, altered-operation `key_conflict`, base-only altered reuse
  `key_conflict`, stale-update and unknown-base-update `sync_conflict`,
  upgraded retries replaying legacy pre-conditional create/update receipts,
  and exact final state `1|4` (one archived row, four successful mutation
  receipts);
- direct conditional guide-section create/update evidence, including exact
  replay, altered-operation and base-only altered reuse `key_conflict`,
  stale and unknown-base `sync_conflict`, upgraded legacy receipt replay, and
  exact final state `1|2` (one unshared row, two successful mutation
  receipts);
- the real-core same-row guide-line probe: gamma's first admitted offline
  edit remained authoritative, delta's stale archive was rejected, and
  PostgreSQL held exact state `1|2`;
- the real-core same-row guide-section probe: gamma's first admitted unshare
  remained authoritative, delta's stale share was rejected, and PostgreSQL
  held exact state `1|2`.

## Mutation evidence

Static mutation rehearsals restored every file byte-identically and failed as
required (`/home/ubuntu/mutations-0178-static.log`, SHA-256
`c18f78d5e4041153e430ff2b824dbd8f67f53fcbbc6b6645d8784758b6bfb060`):

- removing the base revision from the server receipt-fingerprint contract;
- disconnecting legacy-receipt compatibility;
- removing the conditional upsert guard;
- removing the core's durable server-revision writeback contract;
- making a conflicted visible guide line falsely synchronized;
- removing the visible-pending guide regression contract;
- removing the adapter's line or section base payload contract;
- removing the stale-guide regression contract;
- removing the harness's same-row guide conflict assertion;
- removing the probe's guide-unshare mode contract.

A dynamic mutation removed only the guide base payload keys from the Supabase
adapter, causing PostgREST to choose the legacy unconditional overloads. The
live harness failed as required with `mutationrc:1`: gamma's first admitted
same-row guide edit was present immediately after gamma synced, then delta's
stale archive overwrote it and the final gamma pull was empty. The adapter was
restored byte-identically afterward
(`/home/ubuntu/dynamic-0178-no-base-mutation.log`, SHA-256
`0b7ff001654ef1076ce9109780144f360cdc9f68204f1ff62811b454ee18c84e`; restored
adapter SHA-256 `f5e4236ed358a32a1f260ea304cce8cb058ff46e4582d5c44fd3af86929be2a1`).

## Architectural assessment

The conditional-write rule is implemented in PostgreSQL's admission
transaction, not in the harness or either UI. The Rust core only carries the
base the server issued and preserves uncertainty fail-closed. The Flutter and
UniFFI public surfaces did not change, so binding regeneration is not required
for this validation.

Guide rows have no member-facing conflict-resolution experience in this
slice. The implemented floor is that the server never silently accepts a
stale write and the device never discards the held local mutation or presents
visible conflicted data as synchronized. A future product decision can choose
how the member compares or resolves those mutations; that decision is
separate from the now-implemented conditional-write prerequisite.

## Boundaries

- This is disposable loopback evidence, not hosted Supabase, production,
  production migration or member-data evidence.
- The fifteen-argument legacy line RPC and three-argument legacy section RPC
  remain admitted during client cutover with their historic unconditional
  behavior. That compatibility window cannot provide same-row conflict safety
  for clients still using it. Retiring it or otherwise hardening
  old-client/direct-write admission is a rollout decision outside this
  validation; no policy is invented here.
- A conflicted local archive is hidden as an archive even though it remains
  held for synchronization. The live drill therefore proves preservation
  through exact server/client convergence state, not a member-facing archived
  row. Exact conflict-resolution UX remains undecided.
- This validation does not claim conditional-write remediation for habits,
  ticks, check-ins, day modes or journey switches.
- No hosted AI provider, real member data, production endpoint, merge or
  deployment was involved.

## Final tree checks

Canonical `tool/gates.sh` passed on the exact final tree, including the
required Rust, Flutter, WASM, product-feature, dependency-security,
documentation, migration-contract, generated-catalogue, browser-matrix and
static-contract gates (`/home/ubuntu/gates-0178.log`, SHA-256
`3f383f3c41c9015b80835e244264d6909f9a6c81e4ceb297ae4fe3c06cbc3649`).
