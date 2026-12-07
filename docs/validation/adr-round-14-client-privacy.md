# Round 14 — rejected privacy operations and client integration gate

Baseline platform main 163ff3d8020e5b101b9b44acf8e925b21e39320e. Actual Rust source correction on
this review branch, not deployed. No production data accessed or
configuration modified. The full v2 consent contract remains staged.

## Reproduced issue: local pull can undo rejected privacy intent

In core/dutiva-core/src/memory.rs, memory_op_rejected marks a non-
tombstone refusal rejected. apply_memory_changes imports the server
row, then calls reapply_unsent, which selects only pending operations.
A rejected withdrawal is no longer overlaid: a server row still
carrying consent can restore local assistant eligibility. A rejected
delete likewise permits a live server row to restore text and derived
content locally. The server may still retain the memory; a refusal
must not be represented as a successful remote deletion.

Candidate commit e92fd2abe2404cb2a3516cba8b0d1f2e144e2e5e adds a
separate local privacy overlay after reapply_unsent, within the same
existing pull transaction. A rejected delete reapplies the existing
content-free tombstone (including embedding removal); a rejected
explicit false consent clears local consent. The delete takes precedence.
Rejected positive grants and content edits are not replayed. Rejected
operations stay rejected and do not automatically resend. A server
tombstone still clears local row and its outbox. Three actual Rust
regression tests are added (rejected withdrawal, rejected deletion
and rejected positive grant); none was compiled or run here.

**Review before merge:** this conservative overlay suppresses a pulled
positive state while the rejected privacy intent remains, including a
newer server grant. The existing local grant API and pending positive
dispatch are not changed. A subsequently explicit grant, a rejected
withdrawal that later succeeds remotely, rejected-status visibility,
retry/reconciliation UX, and safe disposal of old rejected entries
need a reviewed recovery policy; do not call the overlay the complete
revocation fix. In particular it only runs on pulls, does not block
all other grant paths, and cannot establish remote deletion or
withdrawal. No new v2 eligibility rules accepted. Do not clear the
rejected queue blindly or silently claim success to a member.

## Executed verification on actual SQLite migration

[Fixture](../../tool/round14-prototypes/rejected_privacy_sql.py)
reads the current memory migration and extracts the three SQL
statements from the Rust source. Local execution used an exact
copy of merged 0002_memory.sql, SHA-256:
14a7f64465a468be42b88643c37abb065e5c5c88d958eedcf48d567f3b2f1935
(verified against GitLab). The two Rust function excerpts were
transcribed and all three SQL statements checked against the
candidate repository source, including Rust line continuation
normalization. This is not compilation of the Rust functions.

Eight synthetic SQLite tests passed: old pending-only filter
reproduces the missing rejection overlay; withdrawal suppression
with rejected state retained; deletion clears content and embedding;
deletion priority; rejected positive grant does not override the
pulled state; unrelated row and content operation isolation; pending
operations remain the responsibility of the existing overlay; and
injected failure rolls back. The last check exercises the overlay
transaction only, not the full Rust pull/cursor transaction.
Fixture SHA-256: 64b869c9ca9d045f662c0a411b707893e56179b4d69b204d95b75738f98f23f6.

Run from the reviewed platform checkout:

```sh
python3 tool/round14-prototypes/rejected_privacy_sql.py
cd core/dutiva-core
cargo test --features memory memory::tests
```

Confirm the feature configuration and run full product-feature gates
for Invest and Wellness, including actual Rust/bindings and sync
tests, on the authorized runner. A Python test is not Rust evidence.

All earlier local suites also reran: 36 Node consent/receipt/
compatibility tests, 10 SQLite versioned reference cases, 4
confirmation-overlay SQL checks, 3 cleanup tests, and 3 actual
Careers helper test groups: 56 previous + 8 new = 64 passing
cases/groups. Strict TypeScript helper check passed. Counts include
deliberate defect reproduction and reference models. No browser
or PostgreSQL execution occurred.

## V2 integration: actual seam and release prerequisites

The merged core still has the legacy MemoryOp Create/Patch/Confirm/
Consent/Delete enum, local memory_outbox with pending/rejected states,
direct table create/patch/delete dispatch, legacy confirm/consent
RPCs and updated_at/id pull cursor. Existing local revoke-all loops
through known rows. Rounds 12–13 candidates remain withheld from
application roles. Activating them without migrating the real core
and the legacy writers is unsafe.

1. Obtain Rust and disposable PostgreSQL capability. Run the previous
   candidates and fixture SQL in the corresponding fully migrated
   synthetic backend: round 12 existing-row candidate, round 13
   create candidate, then both respective test files. Inspect
   grants/triggers with round 13 read-only catalog script. Use
   separate sessions for grant/create vs withdrawal and account
   revocation, not a reference model. Never apply to a live project.
2. Review D12-01/02/03: stale create content retention, old clients,
   receipt retention and pattern restoration. Define rejected privacy
   UX and authorized retry explicitly. Add version-aware local
   migration of actual 0002_memory schema and account metadata,
   separate acknowledged state from desired state, durable stable
   operation IDs, and atomically persist receipts and cursor.
3. Replace the core dispatch in supabase.rs, extend actual pull and
   binding/UI surfaces, and make global withdrawal a durable account
   operation. Prove no positive legacy operation can dispatch through
   an alternate path, no old client can grant without version, no
   service-role bypass, and no cursor loss. Old clients and rollback
   must not restore unversioned positive consent.
4. Run real Rust/SQL/binding integration with synthetic two-device
   records; apply the separately reviewed backend and client
   cutover only after all legacy writers/readers are reconciled.

No new v2 SQL migration or Rust wire migration was activated.
The earlier candidate SQL has not been parsed or executed by
PostgreSQL; no claim of its runtime correctness.

## Environment and delivery

Platform main pipeline 3165733659 still reports ci_quota_exceeded
for all six required jobs, including adr-links. Wellness project and
group access still null; prior 403 remains unresolved. Local cargo,
rustc, psql, postgres, pg_ctl, Deno, Dart and Flutter absent.
Attempted to locate a PostgreSQL-compatible package runtime; npm
registry lookup failed EAI_AGAIN (DNS); no installation completed.
No CI/protection configuration changed.

Keep the actual Rust correction in a draft MR until compilation,
integration and rejected-operation recovery behavior are reviewed.
The review branch is not a production release. Existing merged
rounds remain unchanged. This round makes a specific integration
correction, rather than adding another abstract consent model,
but the principal v2 runtime and permission blockers remain.
