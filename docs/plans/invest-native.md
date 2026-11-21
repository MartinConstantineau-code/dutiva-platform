# Plan: the native Invest app, redesigned

Back to [Home](../wiki/Home.md). Status: phase 0 built (2026-11-20);
phases 1 to 6 built (2026-11-21).

The native Invest app (`apps/invest`) is redesigned from the ground up
to reach parity with the Invest web app, with the steadying layer of
[ADR-0013](../adr/0013-invest-steadying.md) on top. The prototype
[`docs/prototypes/invest-calm.html`](../prototypes/invest-calm.html)
is the reference for what each screen holds. The founder's choices
(2026-11-20): the prototype's five tabs; its palette from
`dutiva_design` tokens with native shapes and the platform's own font;
a plan and a first slice before the rest.

## Shape

Five destinations, a bottom bar on phones and a rail on wide windows,
each with its own stack (as today):

| Tab | Holds | Today's code it absorbs |
|---|---|---|
| Today | The check-in, the portfolio's value and trend, the one next step, holdings by state, what changed overnight, headlines | — |
| Portfolio | Holdings, accounts, the cash ledger, watchlist, recurring, stress test, trades and orders | `ledger_screen.dart`, `record_sheet.dart` |
| Check-ups | Check-ups per holding, business checks, goals, topics, alerts | — |
| Tally | Chat, the review inbox, memories | `memories_screen.dart`, `carry_screens.dart` |
| Your plan | The Charter, steadying, the decision log, preferences, the lock, account, your data | `you_screen.dart`, `settings.dart` |

Rules that hold in every phase: the core owns state and rules (AGENTS.md
rule 1), the server writes verdicts (rule 3), money is the core's
decimal formatted by `formatMoney`, every string is a `Msg` pair, and
every screen gets widget tests at phone and laptop size, EN and FR,
light and dark, over `FakeCore`.

## The server already there

Everything the app needs exists in the Invest repo: `invest-bot` and
`invest-ai` (one POST endpoint each, an `action` field, the holder's
JWT, `invest_access` checked) and RLS tables read directly. Verdicts the
client never computes: check-up status, goal verdicts, alert firing,
Charter monitors, the sweep's outputs, and every ledger (fills, cash,
balances). `record-cash` already takes an `opId`, so an offline entry is
never applied twice.

## Phases

Each phase is one branch: core module(s) with Rust tests against the
fake server, both bindings regenerated, the screens, widget tests, the
wiki page updated in the same commit.

**0. The shell and steadying (built).** The five tabs; Today with the
money check-in (core `steady.rs`, on this device only), cash across
accounts, sync state and the one next step; Portfolio holds the cash
ledger; Tally holds memories and Tally's drafts; Your plan holds
steadying, preferences, the lock, account; Check-ups says what comes and
where it lives today.

**1. Reading the portfolio (built).** Core `portfolio.rs`: each sync
reads `invest_positions`, `invest_market_snapshots` (for the symbols
held), `fx_rates`, `invest_book_snapshots`, `invest_benchmark_marks`
and `invest_signals` into the store (migration 15), offline-readable;
`invest_accounts` already came with the ledger. The book is marked by
the web's `markBook` rules. Today gains the value, its change since the
last check in words (D20: never coloured), the trend (D21: no red fill)
and the overnight list; Portfolio gains its top (against what was paid,
cash apart, the index in words) and the holdings. Amounts honour
`Steady.amounts_hidden`. Holdings by state move to phase 2: they need
the check-ups, and without them every holding would read "not checked
yet".

**2. Check-ups (built).** `invest_theses`, `invest_check_answers`,
`invest_goals`, `invest_scan_items`, `invest_strategies`,
`invest_bot_runs` and alerts (`invest_signals`, kind `alert`); writes
through `answer-check`, `save-checks` (a loosening needs a reason), and
signal triage. Unsure is a fine answer; an unanswered check never reads
as fine (D15). Today gains holdings by check-up state (moved from phase
1). Built as core `checkups.rs` (migration 16): the web's scheduling of
each question and its shown status ported, the writes straight to the
server (it takes no operation id for them, so none is queued offline).
Left on the web for now: writing a check-up itself (its reason,
drivers, the spec's lint and "To finish"), editing goals, topics and
rules, and the check-up history (`invest_thesis_events`).

**3. Trades (built).** `invest_orders`, `invest_order_fills`; drafts, queue,
cancel, `execute-order` (human only, a calm confirm, never a
countdown), `import-fill`, `record-dividend`, `record-split`,
watchlist, recurring, the stress test, CSV export. "Sleep on it" beside
every yes; an out-of-plan trade takes its reason and shows the
cooling-off date (D34). Built as core `trades.rs` (migration 17): the
Charter's gate stays the server's, its 409 read as an outcome the app
words; "what if" replays on the device through the portfolio's
marking; the realized-gains CSV goes out through the share sheet.
Left on the web for now: per-holding shocks typed in and the deeper
stress.

**4. Tally (built).** `invest-ai` `chat` over SSE (never re-post a failed
turn), threads, attachments as review cards, reactions,
`undo-chat-action`, `model-status`; the review inbox through
`agent_suggestions` and `accept-suggestion`. Crisis: the core's
`crisis_signal` runs on every message before it leaves the device; a
crisis turn gets fixed words and the 9-8-8 card and is never sent to a
model. Built as core `tally.rs` (migration 18); the server's crisis
rule landed first in the Invest repo (`_shared/crisis.ts`, the same
export). A turn is read whole rather than streamed: the server's
stream only slices the finished reply. Left on the web for now:
attachments and managing conversations.

**5. The Charter and drop mode (built).** `invest_charters`,
`invest_decisions`; the builder, `sign-charter`, `confirm-charter`,
`withdraw-charter`, `answer-decision`, the annual review. Today opens
plan-first once the sweep says the drop line was crossed. Built as core
`charter.rs` (migration 19). The drop verdict was already the
server's: the sweep writes the Charter's `eval_state`, `stress` with
the fired pre-commitment, so no new server work was needed. Left on
the web for now: writing the Charter (the builder and the interview).

**6. Your data, the web and the watch (built).** Export (the web's list misses
`invest_check_answers`, `invest_thesis_events` and
`invest_chat_attachments`; the native export includes them),
`delete-account`, the web build (ADR-0008), the Wear app's Today. The
web build's shell is already in place (2026-11-21): `apps/invest/web`
is an installable, offline web app that `tool/check_pwa.dart` guards,
the book is kept in the browser through `dutiva_web`, and Your plan
offers the install. What phase 6 adds is serving it in place of the
Invest repo's web app, checked signed in, in Chrome and Safari,
installed and in a tab. Built: the export (with the three tables the
web misses) and erasing through the core, Your data on Your plan, and
Today on the watch. The web build is served beside the Invest repo's
web app at `/app/` rather than in its place: writing a check-up or the
Charter, attachments and managing conversations are still the web
app's, so it is not yet parity.

## Server work this needs (Invest repo)

- **A crisis rule in `invest-ai`** (done, 2026-11-21: `_shared/crisis.ts`). It should load
  the core's export (`core/dutiva-core/export/crisis.json`) as Wellness
  does, so the server and the device agree, and answer a crisis turn
  with fixed words, never a model.
- **The drop line and quiet hours** (not needed, 2026-11-21: they live in
  the Charter's body, and the sweep already writes the drop as the
  Charter's `stress` state).
- **Sign-up:** invite-only today (`invest-invite`, `invest_access`);
  AGENTS.md asks for self-serve. A decision for the founder, open in
  ADR-0013.

## Decisions taken in phase 0

- **Money check-ins stay on the device** and never sync (ADR-0013,
  decision 7). If they ever sync, that is a new decision.
- **"Show amounts anyway" holds for the rest of the day**, whatever the
  holder answers again.
- **Check-ups is a placeholder** until phase 2: it says what will be
  there and that the web app has it now, with no dead buttons.
