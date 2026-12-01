# Plan: Invest calls (ADR-0036)

What to buy, where to hold it, when to enter and when to exit, for the
holder's own book at Invest's internal tier. The decisions are in
[ADR-0036](../adr/0036-invest-calls.md). Each phase ships on its own and
leaves the external tier untouched.

## Phase 1: the engine and Tally's read

**Built 2026-12-01** (`invest` 6e18315, 60dfc41): 31 engine tests, the
sweep and tool tests; `invest_calls` applied to production. Waiting on
deploying `invest-bot` and `invest-ai`. On the founder's book today every
call is `hold`: five check-ups aren't checked yet, six holdings are over
A6's template caps (a review without a signed Charter), and there's no
cash to size a buy.

The server computes calls; Tally can explain them. No new screens yet.

- `invest` repo, `src/data/calls.ts`: pure functions from a symbol's
  snapshot (close, 50- and 200-day averages, 52-week high, RSI,
  volatility, earnings date), its thesis (status, kind of bet, normal
  drop, last review), the position (quantity, cost, highest close since
  entry), the book (weights, cash by account) and the Charter (or A6's
  defaults) to a call: stance, reason codes with observed values, entry
  tranches, exit lines, size and what bound it, account and currency.
  Tests cover every rule in ADR-0036 decisions 3 to 6, missing data, and
  the no-Charter defaults.
- A migration: `invest_calls` (user, symbol, stance, reasons, entry,
  exit, size, account, mark and benchmark at issue, computed_at,
  superseded_at), owner-scoped RLS, written only by the sweep.
- `invest-bot`: a calls pass after the thesis pass, internal tier only;
  a call is rewritten only when its content changes.
- `invest-ai`: a `read_calls` tool at the internal tier, so "what should
  I do with AMD?" is answered from the stored call, cited.
- Gate: the engine's tests, the sweep's tests, `eval:tally`'s golden
  cases on both tiers (the external tier must still refuse).

## Phase 2: drafts on crossings and the score

- The sweep files a draft order when a tranche's level or an exit line
  is crossed, through `draftGate` and `charterGate`; one open draft per
  call.
- Scorekeeping: each call measured at 1, 3, 6 and 12 months against the
  benchmark and against doing nothing; `rule_tune` when a rule keeps
  losing.

## Phase 3: ideas

- `invest-ai` `draft-ideas` (weekly, and on request): up to three
  `idea` suggestions from the watchlist and the holder's themes, every
  claim cited, no price, size or account. Accepting adds the symbol to
  the watchlist and starts its thesis draft.

## Phase 4: the native app

- The core reads `invest_calls` and the score (store migration, both
  bindings, parity in `docs/wiki/Core.md`).
- Today: "This week's calls". A holding: its stance, levels and reasons,
  with "Draft the order" when a call's level is crossed. Ideas in
  Tally's inbox. A calls screen with the track record.
- Every string in `dutiva_l10n`, French marked `[FR self-authored]`.

## Phase 5: the web app

- The same views in the web app, if it is still in use by then.

## Before phase 1

- Sign a Charter on the founder's book, or accept that calls run on
  A6's defaults and say so.
- Add the watchlist and themes (the book has none today).
