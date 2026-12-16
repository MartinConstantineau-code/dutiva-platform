# Devin: Invest's Supabase backend

Paste after `shared-rules.md` and `supabase-conventions.md`.

---

## Task

Verify and finish Invest's live backend rollout for the native core. The
backend implementation now exists in the repository; the remaining work is
deployment evidence, live contract verification, and any mismatch fixes.
Do not redo already implemented schema or function work merely because the
older prompt listed it.

## Repositories

- `martin.constantineau/dutiva-platform` (write): `backends/invest` is the
  deployed backend source of truth after the verified cutover. Its
  `supabase/migrations`, `supabase/functions/invest-bot` and
  `supabase/functions/invest-ai` are the trees to change; `docs/FACTS.md`
  in the legacy repository remains claim evidence unless copied here.
- `dutiva-canada/invest` (read-only reference): historical backend
  evidence and frontend inputs. Do not make backend fixes there.
- The client contract is in the same platform repository:
  `docs/wiki/Backend.md` has the call table; the source is
  `core/dutiva-core/src/supabase.rs` and the Invest modules (`ledger.rs`,
  `portfolio.rs`, `checkups.rs`, `charter*.rs`, `trades.rs`, `tally.rs`,
  `news.rs`, `steady.rs`, and others the grep finds).

## Where it stands (2026-12-06)

- `invest-bot` implements the actions the native core calls, including
  `record-cash` with one-application-per-`opId` handling, trade/dividend/
  split actions, Charter actions, suggestion acceptance and
  `delete-account`.
- Migration `0030_invest_memory_vault` implements
  `invest_memory_items`; migration `0034_memory_housekeeping_cron`
  schedules the vault sweep. `invest-ai` reads confirmed, consented,
  unexpired rows from the vault for Tally's context.
- Migration `0039_row_sync` is the new member-row replication contract:
  `updated_at` on `invest_watchlist`, `invest_recurring_contributions`
  and `invest_stress_scenarios`, a stamping trigger for writes that omit
  it, and `invest_sync_tombstones` under holder-scoped RLS. It must be
  applied before the platform release that queues those rows, or sync
  correctly treats the project as behind the client and keeps them queued.
- The provider-chain implementation includes OpenRouter routing
  preferences with `provider.data_collection: "deny"`, usage claims,
  priced telemetry and monthly budget/ceiling machinery. Provider rows
  are still disabled and Dutiva cloud AI is off under ADR-0018.
- What is **not** verified from the platform repository: whether the
  current migrations and functions are applied/deployed live, and whether
  a signed-in native holder can complete sync end to end.

## Work, one merge request each

1. **Live deployment evidence.** Without changing production data, verify
   and record which migrations are applied and which function revisions
   are deployed. Produce one table: migration/function, live or missing,
   evidence, action needed. Any live access or deployment remains a
   founder-approved action under `shared-rules.md`.
2. **Contract audit refresh.** Compare every row of the platform's
   Backend wiki table with the current tables, columns, filters, ordering
   and `::text` casts, and every `invest-bot`/`invest-ai` action, body,
   answer and refusal code. Fix real mismatches; do not treat already
   implemented actions as missing.
3. **Signed-in native smoke.** With the founder's invited test holder,
   verify the smallest live path: sign-in, one offline `record-cash`
   resend with the same `opId` applied once, memory create/confirm/
   consent/edit/delete sync, one offline watchlist/scenario write with
   the same client-generated id resent once, and pull. Clean up synthetic rows. Record
   exact evidence and any failure codes.
4. **Memory cutover verification.** Check the vault's row counts,
   invariants, mirror behaviour, context view and housekeeping outcome on
   scratch/local first; then verify live state where founder-approved.
   Keep legacy `invest_memories` compatibility until the deliberate
   cutover step.
5. **Export and erasure verification.** Prove the export reads every
   member-owned table in pages and `delete-account` removes only Invest's
   account and data. Use synthetic data and clean it up.
6. **Cloud re-enable preparation only after the legal/consent gate.**
   Confirm budget rows and prices, unreadable/unpriced cost behaviour,
   near/at-ceiling notices, eval results for the candidate route, consent
   copy naming the aggregator, and rollback. Do not enable a provider row
   in this session.
7. **Founder actions** listed exactly: migrations/functions to apply or
   deploy, auth/invite settings, test-account steps, provider secrets if
   later approved, and rollback commands.

## Rules that bite here

- Informational tooling, not investment advice: the AI's system prompt
  and refusals hold to `docs/FACTS.md`.
- Every check-up status, goal evaluation, signal and balance is written
  by the server; no client policy may write those columns.
- Money and quantities are decimal text at the client boundary.
- A crisis turn never reaches a model.
- Vocabulary: "portfolio", never "book", in every user-facing string the
  functions return, in English and French.

## Done

`supabase db reset`, function tests and RLS tests pass; the contract
table distinguishes implemented, live-verified, missing and not yet
deployed; live evidence is recorded without exposing secrets or member
data; founder actions are listed exactly.
