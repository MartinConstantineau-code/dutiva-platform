# Validation 0139: Invest internal-tier export and role freshness

Date: 2026-12-20

## Scope

This validation extends validation 0138 in two directions:

1. the real public Invest core, compiled in its Invest-only feature
   composition, must be able to produce the member's export through the
   disposable PostgreSQL/PostgREST transport; and
2. internal-tier proof must be positive as well as negative: confirmed rows
   must reach the confirmed owner's export, while unconfirmed and
   stale-identity bearers must receive none. The deliberate admin exception
   must also disappear immediately after demotion to client.

The evidence uses disposable PostgreSQL 18, PostgREST 14.1, synthetic locally
signed JWTs and synthetic rows. It is not production Supabase/GoTrue,
production migration, deployment or member-data evidence.

## Reproduction and root cause

The new real-core export probe first reproduced a product defect independent
of the identity fixture. After the row-sync probe succeeded, the first
Invest-only export run failed before producing any copy:

```text
cargo run ... --example invest-export-probe --features invest ... failed
Error: Offline
```

The root cause was a Cargo-feature gate mismatch. The remote trait's
`get_rows` method is available for `feature = "invest"`, but the concrete
Supabase implementation was compiled only when one of several other product
features was enabled. Invest's umbrella feature does not include those
unrelated Wellness/workspace features, so an Invest-only build silently fell
back to the trait's offline stub. Account export used that stub and failed as
`Offline` even though the network transport was available. All-products
compilation hid the defect because an unrelated feature compiled the real
implementation.

The correction compiles the concrete Supabase `get_rows` implementation for
`journal` and `invest`, matching the remote trait surface. No UI or binding
rule was added.

`tool/remote_feature_parity_test.py` is a required static regression guard
inside `tool/check_product_features.sh`. It compares the real Supabase
adapter's method-level feature gates with the `Remote` trait, detects the
exact missing-`invest` mutation, and rejects any unimplemented trait method
whose default is an offline stub rather than a provided convenience method.
Compile-only product-feature checks cannot detect that runtime substitution;
this guard can.

## Implemented proof

`core/dutiva-core/examples/invest_export_probe.rs` is validation tooling,
not a client API. It opens a fresh encrypted local core, signs in through
the disposable Supabase-shaped loopback gateway, calls the public
`export_data()` facade and reports exact counts for internal calls, scores,
research themes and pending idea cards in the exported JSON document.

`row_sync_postgrest.py` now seeds one internal row of each kind for three
synthetic holders:

- an unconfirmed internal-domain holder;
- a confirmed internal-domain holder; and
- a confirmed internal-domain holder whose server-side address is later
  changed to an external domain.

The harness runs the export probe in fresh local vaults for each holder. It
also keeps the existing row-sync proof intact. The loopback gateway's
`invest-ai` fixture reads through PostgREST with the caller's own bearer so
migration 0066's real RLS decides row visibility; that fixture is transport
scaffolding, not production edge deployment evidence. The export assertions
themselves read the exported document produced by the real core.

`internal_tier_confirmation_test.sql` and `internal_tier_postgrest.py` now
also prove operator-role freshness: after an admin is demoted to client, the
same bearer reads no internal calls, scores, themes or idea cards.

`invest-ai/internalTier.test.ts` now proves the same freshness requirement
at the edge boundary: one mutable access fixture first returns `admin` and
then `client`; the same bearer is accepted before demotion and receives
`403 {"error":"forbidden"}` on the next request.

## Regression evidence

Canonical Invest SQL passed after the demotion regression, preserving the
existing RLS enumeration, row-sync, export, concurrency, Charter, erasure,
memory-consent and invite suites. The run ended `test:rls passed`; the RLS
enumeration again reported `263 checks, 0 failed`.

Canonical Invest Deno passed: 333 tests, 0 failed, including the new
operator-demotion edge regression.

Canonical Invest PostgREST passed. Its real-core output was:

```text
row-sync core: {"delete_pushed": 1, "delete_rejected": 0, "pushed": 1, "rejected": 0, "retried_after_lost_response": true, "row_id": "a6626cda-3a46-436f-9983-9452e2af3f7b"}
unconfirmed export core: {"idea_cards": 0, "invest_call_scores": 0, "invest_calls": 0, "invest_idea_themes": 0, "sync": "complete"}
confirmed export core: {"idea_cards": 1, "invest_call_scores": 1, "invest_calls": 1, "invest_idea_themes": 1, "sync": "complete"}
pre-change export core: {"idea_cards": 1, "invest_call_scores": 1, "invest_calls": 1, "invest_idea_themes": 1, "sync": "complete"}
stale-email export core: {"idea_cards": 0, "invest_call_scores": 0, "invest_calls": 0, "invest_idea_themes": 0, "sync": "complete"}
invest row-sync PostgREST concurrency passed: exact retry/key conflict, device-order and never-present races, legacy direct delete/upsert compatibility, late/uppercase tombstones, RPC-delete/direct-create, merge/delete race, and real-core lost-response retry plus upsert/delete round trip; confirmed/unconfirmed/stale internal-tier export counts
internal-tier PostgREST passed: unconfirmed=empty confirmed=own direct_call_write=refused stale_jwt=empty admin=own demotion=empty
```

This proves, in one disposable authenticated transport run:

- the pre-existing real-core row-sync exact-retry behavior still passes;
- an unconfirmed internal-domain holder exports zero internal calls, scores,
  themes and idea cards;
- a confirmed internal-domain holder exports exactly one of each seeded
  internal row, with sync complete;
- the same positive export succeeds before the server-side email change;
- after the server-side email change, a freshly issued bearer carrying the
  stale internal-domain email exports zero of each internal row, with sync
  complete; and
- the demoted operator's live PostgREST reads become empty while the same
  bearer had previously read its admin row.

Focused Rust validation also passed:

```text
cargo fmt --all --check
cargo check -p dutiva-core --example invest-export-probe --features invest
cargo clippy -p dutiva-core --example invest-export-probe --features invest -- -D warnings
cargo test -p dutiva-core --features invest
```

The Invest-only core suite passed 203 tests with one artifact-dependent
ignore. `python3 tool/remote_feature_parity_test.py` passed both its live
parity check and its mutation check. `python3 -m py_compile` passed for both
touched PostgREST harnesses.

The final platform-wide `tool/gates.sh` run completed with
`== all gates passed` in this same worktree after those focused proofs.

## Boundary

The disposable fixture proves direct REST/RLS behavior and real-core export
behavior with synthetic identities. It does not prove production Supabase or
GoTrue token issuance, production auth settings, live Deno deployment,
production migration, hosted provider behavior, browser UI, physical devices,
deployment, merge or release.

The export proof covers the internal-tier rows in the member copy. It does
not close the separate Invest annual realized-export timezone decision or
the remaining ADR-0036 writer/tool/browser/release evidence.
