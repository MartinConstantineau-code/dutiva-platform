# Plan: the native Invest app, redesigned

Back to [Home](../../wiki/Home.md).

**Status:** historical implementation plan with phases 0–8 recorded as built
(2026-11-20 to 2026-11-22). The plan remains useful as implementation history
and for any unfinished parity follow-up; current truth is [Invest app](../../wiki/Invest-App.md).

The native Invest app (`apps/invest`) is redesigned from the ground up
to reach parity with the Invest web app, with the steadying layer of
[ADR-0013](../adr/0013-invest-steadying.md) on top. The prototype
[`docs/prototypes/invest-calm.html`](../../prototypes/invest-calm.html)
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
rules, and the check-up history (`invest_thesis_events`). Phase 9
brought writing a check-up's reason and role, and alert rules.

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

**7. Headlines (built, 2026-11-22).** The one part of Today the
shape promises that no phase built. What the web does now (Invest repo,
`src/components/NewsList.tsx`, `src/data/newsDedupe.ts`,
`listNews` in `src/data/provider.ts`): it reads `invest_market_news`
(shared; `symbol = ''` is the general market) for the symbols held and
watched plus the general rows, newest first, 100 at most, and drops
the holder's muted sources (`invest_news_source_mutes`, matched after
normalizing, so "Reuters" catches "Reuters Canada") and junk page titles.
It then dedupes by canonical URL, clusters same-day stories, recovers a
symbol tag from the company's name, and sorts each day so stories about
what you own come first, template price churn sinks, then by kind (event,
analysis, filing, price move). Headlines are third-party and shown word
for word. Hard-paywall sources hide behind a per-device preference.

- **Core `news.rs`** (feature `news`, migration 21; watch builds leave
  it out). Each Invest sync reads the two tables into the store, so the
  list reads offline. All of `newsDedupe.ts` moves into the core: the
  junk filter, URL canonicalizing, mojibake repair, the kind fallback,
  churn and price-story tests, clustering, symbol recovery, source
  normalizing, the paywall list, and the day sort. Nothing of it lives
  in Dart (rule 1). The core also owns the link rule: only `http` and
  `https` URLs open (the web's `safeHref`). The paywall preference is a
  device setting in the store, next to `steady.rs`'s, and never syncs.
- **Mutes** go straight to the table (insert and delete under RLS, as
  the web does). Check-ups' writes set the precedent: there is no
  operation id, so nothing is queued offline. Muting shows "Hid {source}
  headlines" with Undo. A failed mute read never unmutes anything: the
  list then shows the read's failure instead of unfiltered rows, as the
  web does.
- **Today: "Headlines about what you own"**, below what changed
  overnight. At most five rows, never a feed and never an endless
  scroll. With no story about what you own, the card shows general
  market headlines under the web's "market news" title. Each row has
  the title (two lines, opening in the browser), its kind as a plain
  grey label (never a status colour), the ticker chip, source, age and
  "via {theme}", and a row menu with "Hide {source} headlines". Under
  the card: the third-party note, the paywalled count with its toggle,
  and "Muted: …" linking to Your plan.
- **Steadying (ADR-0013).** The card is not drawn on a day the holder
  answered *anxious*, or while the Charter is in `stress` (drop mode).
  The core answers whether headlines show today, from the day's
  check-in and the Charter's state, so the screen holds no rule. "Show amounts anyway" brings back amounts only, not headlines:
  this is a proposal, and the founder's to confirm. Hard-paywalled
  sources stay hidden by the same rule on Today and on a holding.
- **Check-ups: a holding's headlines**, opened from its card (**News**,
  a sheet on phones and a dialog when wide, as the web's drawer tab).
  Five shown, the rest
  behind "{n} more headlines — show", 12 at most, its own ticker chip
  left off, and price stories last under "Price moves", folded (a
  check-up watches the business, not the price).
- **Your plan: muted sources**, each with Unmute, beside the other
  preferences, plus the "show paywalled sources" switch
  (`Switch.adaptive`).
- **Words.** The ported `InvestCommon.news*` strings. New, and marked
  `[FR self-authored]`: "Manage in Your plan", replacing the web's
  "Manage on You", which names a tab this app doesn't have. When this
  lands, `S.todayComing` goes: trades shipped in phase 3, and headlines
  now ship here.
- **Tests.** Rust: the dedupe and sort rules ported with the web's
  `newsDedupe` cases, mutes against the fake server, the offline read,
  and when headlines are hidden. Widgets, over `FakeCore`: Today's card,
  the holding's list, the mutes, and the hidden states, at phone and
  laptop size, in EN and FR, light and dark. Both bindings regenerated.
  The wiki's Invest app and Core pages updated in the same commit.

Not built: Tally's news digest (`invest-ai` `news-digest`), which
D26 switches off on the web too. Left on the web for now: the Topics
news context (15 rows keyed by theme), and the "may bear on"
note on a holding's rows. No server work is needed: the tables, RLS
and the hourly rebuild of `invest_market_news` are already there.

**8. Writing the Charter (built, 2026-11-22).** Phase 5 left
writing the Charter on the web, but every sign-in now lands on `/app`,
so no holder can reach the web's builder: the live database holds no
Charter at all, and Your plan can only say "No Charter yet. Write it on
the web app". This is a self-serve gap (AGENTS.md), and it blocks
everything the Charter carries: drop mode, the trade gate's plan, the
decision log. What the web does (Invest repo): a draft is one row in
`invest_charters` (`status = 'draft'`, one per holder, owner RLS),
written in place as the holder types (`saveCharterDraft`), from
`emptyCharterBody` (`src/data/charterRules.ts`); ten articles, A1 to
A10 (`src/surfaces/charter/articles/`); what's left before signing is
`lintCharter` (`src/data/charterLint.ts`, about 300 lines, shared with
the server's `charterContext.ts`); Tally can interview the holder one
article at a time (`invest-ai` `chat` with `mode: "interview"` and the
article), and each clause she proposes waits in the review inbox until
the holder accepts it into the draft. Signing is native already.

- **8a. Start a draft and write it with Tally.** Core: the empty body
  ported (`emptyCharterBody`), `start_charter_draft` (insert, or the
  existing draft), `discard_charter_draft`, the lint ported whole so
  "what's left" is the core's and the same as the server's, and
  `tally_send` taking an interview article. App: the Charter screen with
  no Charter offers **Start my Charter**; a draft shows its ten
  articles, each with what's left and **Talk it through with Tally**,
  which opens an interview conversation; accepted clauses land in the
  draft on the next read; **Sign** appears once nothing blocks it. The
  card's words stop pointing at the web.
- **8b. The builder.** The ten articles as native forms (sheets on
  phones, a two-pane view on wide windows with what each answer became),
  saving the draft as the holder types; money as the core's decimal at
  the boundary (the body's JSON numbers converted on the one path), about
  450 strings ported from the web's `articles/messages.ts` and
  `messages.ts`. With 8b the holder can write it without Tally.

Built as core `charter_draft.rs` (in the `charter` feature, no new
migration: the draft is the `charters` row it always was) and the app's
`charter_builder.dart`; both parts landed together. The strings are the
web's own, French included (`InvestCharterArticles`,
`InvestCharterChecks`, `InvestCharterBuilder`). Then (2026-11-22, the web
app being the native one from now on) the last two pieces: quiet hours
keep the device's zone (`iana-time-zone`), and the guided annual review
(`charter_review.dart`, `sign_charter_review`) signs with every test
answered. Nothing of writing the Charter is left on the old web app.

**9. Writing check-ups, alert rules and accounts (built, 2026-12-01).**
The same self-serve gap as phase 8: every sign-in lands on `/app`, yet
the app said a new check-up, a rule and an account "aren't in the app
yet". The web wrote all three straight to their tables under owner RLS
(`invest_theses`, `invest_strategies`, `invest_accounts`), and the
server's guards keep what is the server's: a new check-up is
`unscanned` and keeps its verdict on a change
(`invest_guard_verdict`), an account's cash is the server's
(`invest_guard_account`), the history trigger logs every change and a
change to an off-track check-up as a rewrite with its reason
(`last_rewrite`). So no server work is needed.

- **Core.** `Remote::put_invest_row` and `delete_invest_row`, the row
  the server kept landing on the device. `save_checkup` (one per
  holding; its reason and role; an off-track one needs a reason) and
  `delete_checkup`; `save_rule`, `set_rule_enabled`, `delete_rule`,
  checked as `sanitizeRules` checks a draft (one to six conditions, the
  seven measures of `rules.ts`, below, above or between, a number
  either way, a title), a new condition an alert with its own id, a
  changed one keeping its id; a rule that drafts orders stays the
  web's to change, on, off and delete aside. Its conditions and scope
  are read now (store migration 35). `add_account` (at a broker or
  practice, CAD or USD) and `rename_account`.
- **App.** **Write a check-up** and **Edit** on each card
  (`checkup_forms.dart`), the alert rules with a switch each and their
  form, **Add an account** and **Rename** in Portfolio
  (`account_form.dart`). EN and FR, the French self-authored.

What phase 9 left (a check-up's drivers, expected drop and next
review, the spec's lint, goals and topics, the history) is phase 10.

**10. A check-up's structure, goals, topics and history (built,
2026-12-01).** What phase 9 left of Check-ups, so the app says what the
web says about a check-up and writes everything the web writes:

- **Core.** `thesis_spec.rs` ports the web's `thesisSpec.ts` (D17): the
  kinds of bet with their usual normal drop and role, what a driver is
  about, how a check is measured, the drivers, normal drop, next review
  and check as the server keeps them, and the lint (`L1`…`L19`), so an
  error makes a check-up "Not ready" (`not_ready`) unless a reached
  deal-breaker or warning explains its status. `save_checkup` writes the
  kind of bet, drivers (up to 4), normal drop, next review and what it
  isn't betting on; `save_check` writes a business check with how it's
  measured (loosening a reached one needs a reason); `checkup_history`
  reads `invest_thesis_events` (the last 500, read on each sync) merged
  as the web merges them, with what moved in the checks and drivers;
  `save_goal`, `delete_goal`, `save_topic`, `review_topic`,
  `delete_topic`. Store migration 36. No server work: the tables, their
  owner RLS, the verdict guard and the history trigger were there.
- **App.** On each card: the kind of bet, normal drop, next review
  (with "expected, from market data" when the market gave the day) and
  what it isn't betting on (each "Not set" when blank), what must go
  right, **To finish this check-up** and **Worth fixing**, each check's
  measure ("Revenue growth below 15% · 2 quarters in a row · Results
  report"), an edit for each check (`CheckForm`) and **History**
  (`CheckupHistory`). `CheckupForm` writes the whole structure; goals
  (`GoalForm`) and topics (`TopicForm`, **Mark as looked at**) are
  written, changed and removed; Today groups check-ups **To finish**.
  The words are the web's (`InvestThesis`), the rest self-authored.

Nothing of Check-ups is left on the old web app.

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
