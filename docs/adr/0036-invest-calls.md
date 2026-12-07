# ADR-0036: Invest makes calls on the holder's own book

**Status:** Accepted (2026-12-01). The founder chose who it is for, how
calls are made, the horizon and where ideas come from that day, then
chose one benchmark per sleeve, wider crypto defaults inside the same
rules, and default idea themes the holder can edit. The server and the
native surfaces are built in the `invest` and platform repos; the
[plan](../plans/invest-calls.md) records each phase.
**Date:** 2026-12-01
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Invest: its server (the `invest` repo's engine in
`src/data` and the `invest-bot` and `invest-ai` functions), its native
and web apps, and `core/dutiva-core`'s Invest modules.
**Builds on:** Invest's internal tier (Invest `docs/VISION.md`,
`docs/TALLY.md` "Advice tiers", `docs/ENGINE.md` suggestion pass),
the Charter (Invest `docs/CHARTER.md`: A4 placement, A5 sleeves and
bands, A6 position rules, A7 deployment, A8 behaviour contract), the
Thesis spec (Invest `docs/THESIS-PRINCIPLES.md`),
[ADR-0013](0013-invest-steadying.md) (steadying),
[ADR-0034](0034-assistant-autonomy.md) (money never acts alone).

## Current reading

Internal-tier-only tailored calls are an explicit product exception, not a relaxation of the external informational-only boundary. The server must enforce access on writers, reads, tools and exports; hiding UI alone is insufficient. ADR-0034 keeps money actions non-autonomous, and the product has no broker execution. ADR-0018 governs hosted model availability; a scheduled research feature cannot assume a disabled provider is enabled. The legal rationale is recorded, not independently verified by this documentation audit.

The dated text below preserves decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **The founder's direction (2026-12-01):** Invest should tell him where
  to invest, what to invest in, when to enter and when to exit.
- **Where Invest is today.** The server already names postures ("trim
  candidate", "exit candidate") and files order proposals, but only at
  the internal tier (`@dutiva.ca` sign-ins and the admin role), and only
  to sell: a broken check-up files `exit_proposal`, and a holder's own
  rules can draft orders. Nothing proposes what to buy, where to hold
  it, when to start buying, how much, or when to take profits.
- **Why the line stays at the internal tier.** In Canada, advice on
  buying or selling securities that is tailored to a person's needs and
  circumstances is advising under securities law; carried on as a
  business, it needs registration (NI 31-103 and its companion policy;
  the "advising generally" exemption in section 8.25 covers only advice
  that isn't tailored). Calls built from someone's own portfolio, plan
  and accounts are tailored. For the founder's own book they're his
  own decisions; for invited holders they would be advice. Invest's
  public posture (`docs/FACTS.md`: informational and educational, not
  investment advice, not a registered dealer or adviser) stays true
  because external holders never get calls.
- **What no method does.** No rule set reliably times a market. What a
  call engine can do is apply the holder's own plan every day, without
  mood, and keep score so the holder can see whether it helps.

## Decision

1. **Calls are internal-tier only.** The tier comes from the same
   server-side check that gates `propose_order` and `exit_proposal`
   (the auth email or the admin role). External holders see nothing new
   and no copy changes for them. A call says it is for the holder's own
   book and built from the holder's own plan.

2. **A call is the server's verdict** (AGENTS.md rule 3), computed in a
   new sweep pass after the thesis pass, once a day after the overnight
   prices. One call per symbol the holder owns, watches, or accepted as
   an idea:
   - **Stance:** `buy` (not held, entry open), `add` (held, entry
     open), `hold`, `wait` (wanted, but the entry conditions aren't
     met), `trim`, `exit`.
   - **Why:** reason codes with the observed values they rest on (the
     same evidence rule as check-ups: no observed value, no verdict;
     a call on missing data says what's missing).
   - **Entry plan, exit plan, size and account** (decisions 3 to 6).
   - **The mark and benchmark at issue**, for the track record
     (decision 9).

3. **When to enter (weeks to months).** Defaults, every one editable
   later through the Charter:
   - **Preconditions** (A6, "Adding to a position"): a checked thesis
     whose status is healthy and that was reviewed after the last
     earnings report; no earnings date in the next 5 trading days;
     the cost cap not breached; no behaviour-contract wait open (A8).
     A missing precondition makes the stance `wait` and names it.
   - **Tranches:** three equal tranches unless A7's deployment method
     says otherwise.
   - **In an uptrend** (close above the 200-day average): tranche 1 at
     the last close, tranche 2 at the 50-day average or a third of the
     thesis's normal drop below the 52-week high, whichever is lower,
     tranche 3 at the 200-day average or two thirds of the normal drop.
   - **In a downtrend** (close below the 200-day average): no tranche
     until a close back above the 50-day average, except a T1
     compounder, which may stage in at half and at the full normal drop
     from the 52-week high.
   - **Stretched** (14-day RSI above 75): tranche 1 waits for tranche
     2's level.

4. **When to exit.** Checked in this order; the first that applies sets
   the stance:
   - **Thesis broken** → `exit` (the existing `exit_proposal`, kept as
     it is).
   - **Below the trailing line:** a close more than the thesis's normal
     drop below the highest close since entry (when the thesis has no
     normal drop: T1 25%, T2 35%, T3 45%, T4 60%) → `exit`, for review.
   - **Over the cap:** weight above the A6 market cap → `trim` back to
     the cost cap, unless the Charter says `let_run` with a reason.
     Without a signed Charter the caps are A6's template, not the
     holder's plan, so an over-cap is a review (`hold`), never a trim.
   - **Trend break with doubt:** ten closes in a row under the 200-day
     average while the thesis is drifting → `trim` half.
   - **Review due** → `hold` with "review due"; a date alone never
     sells.
   - In a non-registered account, a sell shows its estimated capital
     gain or loss and the superficial-loss window (A4.4).

5. **How much.** New money per position is capped by the A6 cost cap
   for the thesis's kind of bet (T1 10%, T2 6%, T3 3%, T4 1.5% at cost),
   then by the sleeve's room against its target and band (A5), then by
   the cash the chosen account holds. The engine never sizes past any
   of the three and says which one bound it.

6. **Where.** The account comes from the A4.3 placement rules among the
   accounts the holder has: US dividend payers in the RRSP first (PL-1),
   the most speculative or highest-growth in the TFSA (PL-2), direct
   crypto outside registered accounts (PL-3), interest-bearing in
   registered accounts first (PL-4), FHSA by the home goal's horizon
   (PL-5), with a warning on frequent TFSA trading (PL-6). Invest
   accounts carry no registered type, so it is read from the account's
   name. A tracked-only account (where real money sits at a broker) may
   be named, marked not orderable. The currency follows the listing;
   the call says when the account would need a conversion first.

7. **What to buy: Tally researches, the engine decides.** Once a week,
   and when asked, Tally (internal tier, `invest-ai`) looks across the
   holder's watchlist and the themes they name (AI, semiconductors,
   infrastructure, crypto, emerging tech to start) and files up to three
   `idea` suggestions: the symbol, its theme, the case with every
   figure and claim cited (stored snapshots or news links, the same
   source rules as SWOT), what would prove it wrong, and the kind of bet.
   Tally never sets a price, a size or an account. Accepting an idea adds
   it to the watchlist and starts its thesis draft; it gets a call (and
   can reach `buy`) only once that thesis is checked.

8. **Orders still wait for a yes.** When a tranche's level or an exit
   line is crossed, the sweep files a draft order through the existing
   gates (`draftGate`, `charterGate`), which waits for the holder's
   approval with "Sleep on it" beside it (ADR-0013). Invest never sends
   an order anywhere (it has no broker connection), and money never acts
   alone (ADR-0034).

9. **Every call keeps score.** A call is stored with the mark and the
   benchmark at issue, and measured at 1, 3, 6 and 12 months against
   the benchmark and against doing nothing. The holder sees each call's
   result and the totals by stance and by rule. A rule whose calls keep
   losing to doing nothing files a `rule_tune` (the suggestion pass's
   existing kind).

10. **Data and its limits.** Daily closes from the free feeds already in
    use (Yahoo's keyless endpoints, CoinGecko): the 50- and 200-day
    averages, the 52-week high and low, RSI, volatility, the earnings
    date. No intraday prices, so calls move once a day, after the sweep.

## Consequences

- **The server:** an `invest_calls` table (owner-scoped RLS like every
  Invest table, internal tier enforced in the writer), the calls pass in
  `invest-bot`, a pure `src/data/calls.ts` with its tests, the `idea`
  suggestion kind, a `read_calls` tool for Tally at the internal tier,
  and a scorekeeping job.
- **The Charter matters more.** Without a signed Charter the engine uses
  A6's defaults and says so on every call; the holder has none signed
  today.
- **The apps:** Today gains "This week's calls" (the few that changed),
  a holding shows its stance with its levels and reasons, ideas arrive
  in Tally's inbox, and a calls screen shows the track record. The core
  reads the calls; it never computes them.
- **Words:** every new string is an `{ en, fr }` pair in `dutiva_l10n`,
  French marked `[FR self-authored]`; FACTS.md's required phrases stay
  in the product, and nothing at the external tier changes.
- **Not reversible by copy alone.** Opening calls to invited holders
  would need registration or a model that gives only untailored content;
  that is a separate decision, not a setting.

## Resolved questions

- **The themes list:** the engine starts with the default themes in the
  ADR, and the holder can edit that list. Tally uses the holder's list
  once one exists.
- **The benchmark** for the track record: one benchmark per sleeve,
  stored with the call at issue.
- **Crypto:** the same entry and exit rules, with wider defaults for
  crypto's deeper normal drops.
