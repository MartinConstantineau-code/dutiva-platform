# Validation 0187 — Invest split and position numeric database boundary

Date: 2026-12-22
Status: local validation passed; controlled CI pending

## Scope

Invest position rows are server-owned ledger state, but split execution was
still a read/compute/direct-update sequence in `invest-bot`, and direct
position rows had no quantity or average-cost precision/finite/nonnegative
database boundary. This slice moves split execution into an atomic
service-only PostgreSQL RPC, constrains the ledger numerics it writes, keeps
exact fixed-decimal arithmetic aligned with the core, and adds live transport,
concurrency, replay, migration-cutover and mutation evidence.

This is not a production migration or deployment. All live evidence uses
fresh disposable loopback PostgreSQL/PostgREST fixtures.

## Reproduced defect

Before the change, a disposable database accepted all five invalid direct
position writes probed: negative quantity, over-precision quantity, NaN
quantity, negative average cost and over-precision average cost. No
`invest_apply_split` RPC existed. The edge function read a position, computed
new values in TypeScript and performed a direct guarded table update.

Pre-fix log: `/home/ubuntu/split-prefix-probe.log`
SHA-256: `13ee1502f08b21d677bc429814ecb7d8cf52b3474d1cec66ae781eb16ca67ca3`

## Root cause

The position table defined `quantity` and `avg_cost` as unconstrained
PostgreSQL `numeric`. Split execution used application-side arithmetic and a
separate direct table update rather than a database transaction at the ledger
boundary. PostgreSQL numeric division also does not implement the client
contract's exact scale-28 rounding by itself, so moving arithmetic into SQL
required explicit integer-scaled rounding rather than `/` or `round()`.

## Implementation

- Added migration `0070_split_position_bounds.sql`.
- Added finite/nonnegative scale-28 helpers and canonical fixed-decimal text
  rendering.
- Added service-only `invest_apply_split`, which validates caller shape,
  locks the account and position in the same order as fill settlement,
  requires exactly one matching position, computes exact scale-28 split
  quantity multiplication and average-cost division with integer-scaled
  half-away arithmetic, writes `last_split_op_id`, and returns replay
  evidence for an exact retry.
- Canonicalized existing representation-only trailing zeros and added fully
  validated direct-row quantity/average-cost constraints. Truly invalid
  existing rows fail the migration closed rather than being repaired by
  inference.
- Replaced `record-split`'s edge-side read/compute/direct-update path with
  the atomic RPC. Member ratio input is canonicalized once; invalid ratios
  are refused before the RPC, and stable database refusal codes are not
  collapsed.
- Added exact retry concurrency evidence, representation-only cutover
  fixtures, invalid-existing-row evidence, Deno edge tests, static wiring
  contracts, and real disposable PostgREST transport evidence.

## Evidence

### Fixed-decimal arithmetic cross-check

`/home/ubuntu/split-arithmetic-dev.log`
SHA-256: `bedbe071ec7842371c982697a0b5e59d46e273b5639f511368ffe5c480afb3aa`

Twenty-five deterministic SQL cases matched an independent Python decimal
implementation exactly, including minimum positive scale-28 values, large
magnitudes, ratios above and below one, repeating quotients and boundary
rounding cases.

### Invalid existing rows fail migration validation closed

`/home/ubuntu/split-invalid-cutover.log`
SHA-256: `8d04519669971b404598a2ac5e106865e8ff047a97a50301e7082b9b87f38c97`

Applying the migration to a fixture containing a truly invalid position row
failed with the new quantity check constraint. Raw `psql` is not the migration
runner transaction boundary, so this log is evidence of fail-closed validation
rather than of partial-production state. The migration leaves transaction
control to the runner as required.

### PostgreSQL/RLS and concurrency suite

`/home/ubuntu/invest-sql-0187-final.log`
SHA-256: `21af16111096c393a0db27060bcba1a79f7e33e07b4b87a943b936ccb8f11f7e`

`rls_enumeration: 312 checks, 0 failed`; `split retry concurrency passed`;
`test:rls passed`. The assertions cover direct negative/over-precision/NaN
quantity and cost refusals, exact split arithmetic at scale 28, exact retry
without a second write, invalid ratio/op refusals, ambiguous-position
fail-closed behavior, authenticated RPC refusal and cutover canonicalization.
The concurrent same-key split race completed as one first write plus one
replayed receipt, leaving quantity exactly `20.0000000000000000000000000000`.

### Edge Deno suite

`/home/ubuntu/invest-deno-0187-final.log`
SHA-256: `2f8d79682ef093563d3c613461367c8a3e538d000187ced70dab3e7b59a38757`

357 passed, 0 failed. The new split tests prove invalid ratios never call the
RPC, canonical `2` and `2.0` derive the same semantic retry key and pass
canonical ratio text, exact database arithmetic/replay is returned, stable
database refusal codes are mapped distinctly, and malformed caller operation
keys are refused before the RPC.

### Real disposable PostgREST transport

`/home/ubuntu/split-postgrest-final.log`
SHA-256: `cc3a62d26efaa35c1f7b17261992e65d6ba89dac06c1c58d1a85213787d1686f`

The permanent `split_postgrest.py` harness passed against fresh disposable
PostgreSQL 18 and PostgREST v14.1: an authenticated member received 403
`permission denied for function invest_apply_split` without changing the
position, the service role received exact scale-28 arithmetic, an exact retry
returned `replayed: true` without writing twice, and an over-precision ratio
returned stable `invalid_ratio`.

### Mutation evidence

`/home/ubuntu/split-mutations.log`
SHA-256: `766f49b4819ea89e306a3178fb80d09553dd4b8a9e57befd4be3f70f439b26ad`

Three targeted mutations were detected:

1. removing exact half-away quantity arithmetic made the permanent SQL suite
   fail four assertions, including exact retry and minimum-positive rounding;
2. replacing the quantity constraint with `check (true)` made the permanent
   SQL suite fail five assertions, including NaN and over-precision direct-row
   refusals;
3. removing the edge's pre-RPC ratio validation made the permanent Deno
   regression fail.

All mutated files were restored byte-exact; the log records matching original
and restored SHA-256 hashes.

## Architectural effect

The ledger write now occurs at the database transaction boundary rather than
in edge-controlled read/compute/update steps. PostgreSQL constraints make
invalid position numerics unrepresentable even for service-owned direct
writes. Clients still draft the action; they do not compute or write ledger
verdicts. No cross-product data, member data, production project or privacy
boundary is involved.

## Boundaries

- No production migration, deployment, provider activation or merge.
- The disposable PostgREST fixture proves the transport and role boundary; it
  is not a managed Supabase project.
- Exact retry reconciliation uses the persisted position operation key. It
  does not by itself decide a broader cross-row operation-fingerprint design.
- This slice does not implement member-facing conflict UX and does not alter
  legacy-client cutoff policy.

## Final tree checks

Canonical full gates on the final source tree passed with rc 0 and
`== all gates passed`.

Log: `/home/ubuntu/gates-0187.log`
SHA-256: `5601d693cb35f3738618340b776ec79b12e0f8e1aad6c7e62d9c35f62c379518`

Controlled CI and the final commit hash are recorded on the linked issue
after push.
