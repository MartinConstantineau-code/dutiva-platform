# Plan: Invest calls (ADR-0050)

**Status:** active plan (2026-12-26). Phases 1–4 are recorded as built;
phase 5 (the same views in the web app, if still needed) remains pending.
Implementation claims below are historical phase notes and must be read with
their dates and evidence.
**Next review:** Before implementing the conditional web-view follow-up or changing internal/external call authority; confirm whether the web view is still required.

What to buy, where to hold it, when to enter and when to exit, for the
holder's own book at Invest's internal tier. The decisions are in
[ADR-0050](../adr/0050-invest.md). Each phase ships on its own and
leaves the external tier untouched.

## How to read this plan

This is the dated delivery plan for internal-tier investment calls. It does not extend them to external holders or authorize trades. See [the product decision](../adr/0050-invest.md) and [the current app reference](../wiki/Invest-App.md); the remaining web-view question is [phase 5](#phase-5-the-web-app).

## More technical details

## Phase 1: the engine and Tally's read

**Built 2026-12-01** (`invest` 6e18315, 60dfc41): 31 engine tests, the
sweep and tool tests; `invest_calls` applied to production. `invest-bot`
v83 and `invest-ai` v94 are deployed and the 2026-12-02 sweep wrote the
founder's first live calls. On the founder's book today every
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
  Tests cover every rule in ADR-0050 decisions 3 to 6, missing data, and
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

**Built 2026-12-02**: the sweep files draft orders from an open tranche
or a trim/exit call, deduped daily; scores are measured at 1, 3, 6 and
12 months against the sleeve benchmark and against doing nothing. The
benchmarks and wider crypto defaults are server constants. Once enough
calls are measured, a persistently underperforming rule files a
bilingual `rule_tune` review card with its measured evidence; accepting
that card is only the holder's acknowledgement and never rewrites the
engine or Charter without a separate human decision.

## Phase 3: ideas

**Built 2026-12-02**: `invest-ai` files up to three cited `idea`
suggestions weekly and on request; accepting one watches the symbol and
starts its unscanned thesis draft. Tally never sets a price, size or
account. The holder can edit the research themes through the calls
surface; the server defaults apply until then.

## Phase 4: the native app

**Built 2026-12-02**: the core reads and stores calls, scores and idea
themes through `invest-ai` and exposes them in both bindings. Today has
"This week's calls", a holding links its stance to the calls surface,
the calls surface shows levels, reasons, non-registered sell tax
context (an estimated capital gain/loss and the superficial-loss window
when the estimate is a loss), the track record, an ask-Tally action and
theme editing, and ideas arrive in Tally's existing review inbox. Every string is in `dutiva_l10n`, French marked
`[FR self-authored]`. The external tier reads an empty surface and sees
nothing new.

## Phase 5: the web app

- The same views in the web app, if it is still in use by then.

## Before phase 1

- Sign a Charter on the founder's book, or accept that calls run on
  A6's defaults and say so.
- Add the watchlist and themes (the book has none today).
