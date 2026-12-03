# Devin: Invest's Supabase backend

Paste after `shared-rules.md` and `supabase-conventions.md`.

---

## Task

Make Invest's backend serve every request the native core sends, so the
live sync can be verified: `invest-bot` with every action the core
calls (starting with `record-cash`), `invest-ai` for Tally's server
turns, and the tables and views the core reads, all under RLS. Prepare;
the founder applies and deploys.

## Repositories

- `dutiva-canada/invest` (write): `supabase/migrations`,
  `supabase/functions/invest-bot`, `supabase/functions/invest-ai`,
  `docs/FACTS.md`.
- `martin.constantineau/dutiva-platform` (read-only): the contract.
  `docs/wiki/Backend.md` has the full table of calls; the source is
  `core/dutiva-core/src/supabase.rs` and the Invest modules
  (`ledger.rs`, `portfolio.rs`, `checkups.rs`, `charter*.rs`,
  `trades.rs`, `tally.rs`, `news.rs`, `steady.rs`, and others the grep
  finds).

## Where it stands

The Invest web app runs against this project today; the native core is
built and its live sync is not verified. Sign-in is invite-only
(`create_user: false`; unknown emails get no code), and `redirect_to`
is `https://invest.dutiva.ca/app`.

## Work, one merge request each

1. **Contract audit.** For every row of the Backend wiki page's table,
   confirm the table, columns, filters, ordering and `::text` casts
   exist, and every `invest-bot` and `invest-ai` action exists with the
   body and answer the core expects. One table in the merge request:
   call, present or missing, the file that serves it.
2. **`invest-bot` actions the core needs**, missing ones first:
   `record-cash` (applied once per `opId`; server computes
   `balance_after`), `answer-check`, `save-checks` (409
   `rewrite_reason_required`), `sign-charter`, `confirm-charter`,
   `withdraw-charter`, `answer-decision`, `accept-suggestion`,
   `execute-order` (the charter's 409 codes with `breaks, glass, needs,
   words, minWords, coolingUntil`), `import-fill`, `record-dividend`,
   `record-split`, `delete-account`. `ledger_write_failed` and
   `rate_limited` mean "try later".
3. **`invest-ai`**: `chat`, `reaction`, `undo-chat-action`,
   `model-status`, through the AI gateway's provider chain. A crisis
   turn never reaches a model (the device keeps it; the server refuses
   one if it arrives).
4. **RLS tests**: the enumeration test for every table the core reads or
   writes; order approval and cancel only on `draft` or `queued`; a
   holder reaches only their own rows.
5. **AI gateway spend caps and per-route cost telemetry** (roadmap item
   6): a cap per member per day, a refusal code when it is reached, and
   a cost row per call.
6. **Export and erasure** tested: the export reads each table in 1,000-row
   pages; `delete-account` removes only Invest's account and data.
7. **Founder actions**: the commands to apply the migrations and deploy
   both functions, the redirect allow-list entry, and how to invite a
   test holder so the platform's live sync can be checked.

## Rules that bite here

- Informational tooling, not investment advice: the AI's system prompt
  and refusals hold to `docs/FACTS.md`.
- Every check-up status, goal evaluation, signal and balance is written
  by the server; no client policy may write those columns.
- Vocabulary: "portfolio", never "book", in every user-facing string the
  functions return, in English and French.

## Done

`supabase db reset` passes; function and RLS tests pass; the contract
table has no "missing"; the founder actions are listed.
