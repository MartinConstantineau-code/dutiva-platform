# Core product rules: Invest

Investissement applies shared rules to portfolio calculations, check-ins, the Charter and Tally. A check-in changes presentation, not investment rules or outcomes. See [Investissement](Invest-App.md).

## More technical details

## Contents

- [Steadying](#steadying)
- [The portfolio](#the-portfolio)
- [Check-ups](#check-ups)
- [The Charter](#the-charter)
- [Writing the Charter](#writing-the-charter)
- [Headlines](#headlines)
- [Tally](#tally)
  - [One assistant on the device](#one-assistant-on-the-device)
- [Trades](#trades)

## Steadying

`steady.rs` is Invest's side of [ADR-0050](../adr/0050-invest.md):
how the holder feels about money today, and what that changes on
Today. It changes only how a screen looks, never a rule, an alert, an
order or a verdict.

- **One answer a day**, the holder's own calendar day as the device
  reads it: `settled`, `uneasy`, `anxious`, or `skipped` (not asked
  again that day). A new answer replaces the old one.
- **The question asks** only while the daily check-in is on (the
  default) and the day has no answer.
- **Amounts are hidden** with "Hide dollar amounts" on, or on an
  `anxious` day, unless the holder chose "Show amounts anyway"; that
  choice holds for the rest of the day, whatever they answer again.
- **On this device only.** Nothing syncs; Wellness (or any other
  product) gets `InvalidCheckin`; `forget_money_feelings` deletes the
  answers on their own. The device keeps the last 84 days
  (`money_feelings`, migration 14; the settings are `meta` keys).

## The portfolio

`portfolio.rs` is phase 1 of the native Invest plan
([plan](../archive/plans/invest-native.md)). Each Invest sync, after the
ledger, reads the portfolio whole through `Remote::fetch_portfolio` and
replaces the device's copy in one transaction (migration 15). A failed
read, or a number that is not a number, fails the sync and keeps the
last copy; sign-out wipes it with everything else. Wellness never asks.

What it reads ([Backend](Backend-Invest.md#what-the-core-calls-invest)): every
holding, the prices for the symbols held, every exchange rate, the last
400 whole-book daily values and closes of the market index (XEQT.TO),
and up to five new insights from the daily check. Holdings are read in
complete ascending `(created_at, id)` keyset pages because one `PostgREST`
response can be capped; only an empty page ends the read, and malformed
or duplicated rows fail closed. Prices for the symbols held are read in
bounded 32-symbol chunks; a chunk stays below the 1,000-row answer ceiling even when
manual and feed marks exist across asset classes, so no held mark is
silently absent.

The book is marked by the web app's rules (`markBook`, Invest repo
`src/data/bookkeeping.ts`), ported so every client agrees:

- **A holding's price** is its feed price, else the last price recorded
  on it, else what was paid; the holder's own mark (`manual`) wins over
  a feed's for the same instrument. `unpriced` lists the holdings
  valued at what was paid.
- **A feed price is in the feed's currency** (`fundamentals->>currency`),
  not the holding's.
- **One conversion path:** the stored rate, or the inverse of the
  opposite one; a zero, negative or malformed rate is no rate. With no
  rate there is no converted amount and **no total**: `unconverted`
  names the currency. The device never adds a guess.
- **The base currency** is the first active account's (CAD with none);
  archived accounts and their holdings are left out.
- **What was paid** is said only when every holding's cost converts.
  Each marked holding also carries its converted cost as `cost`, so a
  client can show cost basis without recomputing it.
- **Shares** are of the whole book, cash included; biggest first, and a
  holding with no value goes last.

The **daily value** (`invest_book_snapshots`, the whole book) and the
**overnight insights** (`invest_signals`, kind `insight`, status `new`)
are the server's verdicts, read as they are: the device never
recomputes them. `value_trend` says the latest value against the one
before (Today, D20) and the first against the last (D21), and the
market index from the trend's first day to its last, in words. Every
change is `up`, `down` or `flat` (under 0.05 %), with its size in
percent to one decimal, never signed. Money is rounded half away from
zero to two decimals, as the web does.

## Check-ups

`checkups.rs` is phase 2 of the native Invest plan
([plan](../archive/plans/invest-native.md)). Each Invest sync, after the
portfolio, reads the check-ups whole through `Remote::fetch_checkups`
and replaces the device's copy in one transaction (migration 16): every
check-up (`invest_theses`, with its structure since migration 36), up
to 2,000 answers, every goal, every topic, up to 50 alerts not dismissed,
every alert rule and their last 100 runs, and the last 500 entries of the
check-ups' history (`invest_thesis_events`). Check-ups, goals, topics
and alert rules are read in complete ascending `(created_at, id)` keyset
pages because one `PostgREST` response can be capped; only an empty page
ends the read, and malformed or duplicated rows fail closed. A
failed read keeps the last copy; sign-out wipes it. Wellness never asks.

Every verdict is the server's: a check-up's status, a goal's, an
alert's firing, a rule's run. What the core works out is what the web
app's screens work out from those rows, ported so every client says
the same thing:

- **When each question comes back** (`checkResult`, Invest repo
  `src/data/checks.ts`): a new one is due at once; after "yes" in a
  quarter (91 days, or its own cadence, 30 for a monthly figure);
  after "not sure" in 14 days; a question asked on results comes back
  the day after the next report; a dated one on its date. Answering
  again within a day is a correction, not a second reading.
- **Whether it was reached:** one "no" reaches it in its own bucket;
  "2 quarters in a row" needs two "no" at least 60 days apart; two
  "not sure" in a row reach it as an early warning.
- **What's left to finish** (`lintThesis`, in `thesis_spec.rs`): the
  kind of bet and role (`L1`), the reason's 60 to 120 words (`L2`, a
  suggestion), 2 to 4 things that must go right (`L3`), each linked to a
  check and each check to one of them (`L4`), each check's measure,
  level and source (`L5`), no price rules (`L6`), 1 to 3 deal-breakers
  and 2 to 5 early warnings (`L7`), a normal drop (`L8`), a milestone's
  date (`L9`), what it isn't betting on (`L13`), the next review ahead
  (`L18`, a suggestion)
  and numbers beside vague words (`L19`, a suggestion). Ids and counts
  only; the app says them.
- **What a check-up shows** (`shownThesisStatus`): a reached
  deal-breaker or warning it can explain; else `not_ready` ("Not
  ready") while the lint finds an error; else a warning with no reason
  to give reads `unscanned` ("Not checked yet"), and one never
  evaluated with questions reads `awaiting`. Today orders them broken,
  drifting, not ready, awaiting, not checked yet, on track.
- **The reason** (`thesisReason`), as parts the app words: questions
  waiting (an on-track check-up with one waiting says so, D15), the
  question reached and how it was answered, or the clean checks still
  needed to heal; a reached deal-breaker adds the day to decide by
  (14 days after it went off track).

Writes go straight to `invest-bot` and land on the device only once
it has answered: `answer-check` (its new status is kept),
`save-checks` for an added or removed question (the server refuses a
reached one's removal without a reason, `rewrite_reason_required`),
and an alert's triage by `PATCH` of `invest_signals.status`. None takes
an operation id on the server, so none is queued offline.

The holder's own rows go to their tables as the web app writes them,
under their row rules (`Remote::put_invest_row`, `delete_invest_row`),
and the row the server kept is what lands on the device:

- **A check-up** (`save_checkup`, `delete_checkup`): a new one for a
  holding (`invest_theses`; one per holding, `checkup_exists`), its
  reason (4,000 characters at most), role, kind of bet
  (`invalid_archetype`), up to 4 drivers (`drivers_max`; each 240
  characters, `driver_text`; a kept one keeps its id and its French
  while its words stay the same), the normal drop (two whole percents,
  low to high, `drawdown_range`), the next review (its kind and day; a
  results day the market gave stays the market's while it's unchanged)
  and what it isn't betting on (600 characters); or a change to them.
  The server's guard keeps every verdict, so a new one is `unscanned`
  until the daily check; a new reason clears its French. Changing one
  that is off track is a rewrite: without a reason the core refuses
  (`rewrite_reason_required`) before anything is sent, and the reason
  goes to `last_rewrite`, which the history trigger logs. Nothing
  changed sends nothing.
- **A business check with how it's measured** (`save_check`): a new
  one or a change, through `save-checks` as a question is: the
  question, deal-breaker or early warning, the driver it tests (one of
  the check-up's, `check_driver`), what it measures (120 characters),
  the direction, the level (an exact whole number stays numeric JSON so
  pre-decimal-text clients can still edit it; a fraction is exact decimal
  text; legacy JSON numbers still read) and its unit, how long it must
  last, where it's reported, and the
  holder's own words for it. A cleared field goes; a changed question
  or label drops its French. Loosening a reached one needs a reason
  (`rewrite_reason_required`).
- **The history** (`checkup_history`): a check-up's events newest
  first, as the web's `ThesisHistory` reads them: saves of the same
  fields on the same day of the holder's merged with their count, what
  each edit added, removed or changed in the checks and drivers (named
  in the reader's language), the reason of a rewrite, an answer and its
  question, a status's move, and which entries are marked.
- **A goal** (`save_goal`, `delete_goal`; `invest_goals`): a title (200
  characters), one of six measures, at least or at most a target typed
  either way and written exactly (whole numbers as numeric JSON, fractions
  as decimal text), and an optional deadline.
  New criteria set it back to `unscanned` until the daily check.
- **A topic** (`save_topic`, `review_topic`, `delete_topic`;
  `invest_scan_items`): its theme, its effect, the tickers it touches
  (none: the whole portfolio; 50 at most) and a note (200 characters).
  Saving or marking it counts as looking at it today.
- **An alert rule** (`save_rule`, `set_rule_enabled`, `delete_rule`;
  `invest_strategies`): a name, how often it runs, on or off, what it
  watches (`{watchlist, symbols}`) and one to six conditions, each the
  server's rule model (`src/data/rules.ts`): one of seven measures,
  `lt`, `gt` or `between`, a number typed either way (`5,5`, `−3`,
  `12 %`) and written exactly: an exact whole number stays numeric JSON so
  pre-decimal-text clients can still edit it, while a fraction is decimal
  text because binary floating point cannot represent every decimal. Legacy
  JSON numbers still read. A client that cannot represent a fractional text
  threshold must treat the rule as not editable rather than rewrite it.
  The alert says what it watches in at most 120 characters. A new condition is
  a `signal` of severity `alert`, so it reaches Alerts, with its own id
  (`withRuleId`); a changed one keeps its id, so it doesn't fire again.
  Watching nothing is refused (`rule_scope`), unless every condition is
  the book's cash. The view carries each rule's conditions and scope
  (store migration 35) and says whether the app can change them: a rule
  that also drafts orders (`order_proposal`) can only be turned on or
  off, or deleted (`rule_not_editable`).

## The Charter

`charter.rs` is phase 5 of the native Invest plan
([plan](../archive/plans/invest-native.md)). Each Invest sync reads every
Charter version and up to 200 decisions whole through
`Remote::fetch_charters` (migration 19). Charter versions are read in
complete ascending `(created_at, id)` keyset pages because one response
can be capped, then restored to the API's version-descending order before
the replacement cache is written. The server's sweep writes
each signed Charter's state (`eval_state`) and its detail; the core
reads it as it is. Drop mode is that verdict: `stress` once the
portfolio has fallen past a drop line the holder set, with the fired
pre-commitment and the drop. The core finds the holder's words for
that line in the Charter's body, so Today can put them before any
number. What it works out itself is the web's: which version is in
force (`activeCharter`: the newest signed one not waiting), which risk
edit waits (`waitingCharter`) and whether its wait is over
(`waitOver`), and which decisions are due (`planAnswer`).

Writes go to `invest-bot` and land after a sync: `sign-charter` (a
draft written on the web or with Tally; a reason of twenty words once
a Charter is in force), `confirm-charter`, `withdraw-charter`,
`answer-decision`; a draft's unsent edits go out before signing.

## Writing the Charter

`charter_draft.rs` is phase 8 of the native Invest plan
([plan](../archive/plans/invest-native.md)). It ports the Invest repo's
`charterTypes.ts` (the body), `charterRules.ts` (the blank body with
the spec's defaults, `normalizeBody`, the clause compiler),
`charterMath.ts` (runway, savings rate, required return by bisection,
funded ratio, the shortfall levers, the horizon glide, the rehearsal's
tolerance, capacity with its six factors, the binding profile and its
mismatches), `charterLint.ts` (CH1 to CH25 and the rehearsal, with the
same live context: what is invested, the whole portfolio, held
check-ups and logged overrides), `rulesPack.ts`, and the builder's
`compiled.ts`, whose lines come out as keys and values for the app to
word. The server stays the judge: `sign-charter` lints the draft again
against the live portfolio; the port is so the holder sees what it
will say.

A draft is the `invest_charters` row with `status = 'draft'` (one per
holder, owner RLS). Direct member writes are closed: admission is
`invest_charter_draft_sync_write`, which compares the server-owned
`sync_revision` the edit was made from, writes the row and a durable
operation receipt in one transaction, and returns the new revision. An
exact uncertain retry replays its receipt; the same operation id with
different facts is `key_conflict`, and a stale base is `sync_conflict`
rather than overwrite authority. `start_charter_draft` creates through
that RPC, from the Charter in force or blank; a draft written elsewhere
wins and is read. Each edit (`edit_charter_draft`: `set` a field by
path, `add` to or `remove` from one of eight lists, move a waterfall
step `up` or `down`) goes
through the field's own rule, as the web's article code applies it:
numbers read as decimals (`1 234,50`, `$500`) and converted once to the
body's legacy JSON number, with a decimal that representation cannot
round-trip refused rather than reshaped; empty meaning the field's default
or nothing,
cooling-off kept between 24 and 72 hours, the momentum window at 30
days at most (CH24), dependants whole, tier caps only positive, a
rehearsal answer stamping the day and the value it was shown with, a
new pre-commitment taking the next level and, first, the rehearsal's
words. An unknown path, list, choice, date or time is refused. Edits
land in the store at once and mark the draft unsent (meta
`charter.draft_dirty`) with a durable operation id (`charter.draft_op`);
the working copy is also written to meta `charter.unsent_draft` with its
id, body and base revision. The `charters` rows remain the server's copy:
the server can sign or discard the same draft row id, so one row cannot
represent both server truth and the member's unsent work.
`save_charter_draft` compare-writes the sidecar body, and a sync sends it
first; server rows are then replaced without overwriting the sidecar. The
revision kept with an unsent edit stays the revision it was made from
even when sync reads a newer server row, so the newer row is not silently
turned into overwrite authority. Signing sends it too.
`discard_charter_draft` compare-deletes it with its own durable operation
id, first reading the server when a conflict means the draft may already
be gone. A pre-cutover cached draft without a server revision fails
closed as `sync_conflict`; a stored body that doesn't read shows as CH0
and is never read as clean. A revision or lifecycle conflict preserves
the unsent sidecar. A save response that arrives after the device has read
newer server truth is stale and never rolls that truth back. The draft view
computes that conflict from the held base revision and the current
server-truth row, so it stays visible even when the failed write happened
inside a background sync. The app's
explicit **Use the server version** choice
calls `accept_server_charter_draft`, which reads the server before
replacing the server rows and clearing only this device's sidecar; it is
not a merge and does not reapply the discarded edits. Comparing or
reapplying those edits remains the unresolved conflict-resolution
workstream.

Signing the draft is a server compare-commit too. `invest-bot` re-lints
and computes the verdict, while the database owns the lifecycle commit. The
current client sends a stable operation id over the exact client-owned
mutation facts — the draft id, admitted body and base revision, signing
name, reason and review answers. `invest_charter_lifecycle_commit` takes
the same draft-lifecycle advisory lock, fails a stale, missing or altered
draft as `sync_conflict`, and commits the superseded prior version, signed
draft, review decision and durable receipt in one transaction. The edge
checks that receipt before first-time preconditions such as "the draft
exists", so the exact retry after a lost response returns the committed
response rather than a misleading `draft_not_found`.

Confirming, withdrawing and answering use the same receipted lifecycle
commit. Confirmation checks under the row lock that the version is still
signed, still a stress edit, still unconfirmed and past its wait; a
withdraw that won first is `nothing_waiting`, never a confirmed withdrawn
row. The commit also checks that the named prior version is exactly the one
signed version in force. Withdraw and decision answers are state-checked in
the database too, and their exact replays succeed after the waiting row or
unanswered-decision precondition is gone. Reusing an operation id with
different client-owned facts is `key_conflict`. Lifecycle receipts are
service-only, are not readable by members, and are included in account
erasure.

`Core::tally_interview` sends a chat turn with `mode: "interview"` and
the article (`a1` to `a10`): only on Dutiva's server, only with a
draft, the draft sent first so Tally reads what was typed.

Quiet hours keep the zone they were set in (A8.3): turning them on or
setting either hour stamps the device's IANA zone, read through `jiff`
(the system's on a device, `Intl`'s in the browser).
The draft view names the articles that differ from the Charter in force
(`changedArticles`), for the review's "what changes".

The annual review: `CharterView.review_due` follows the web's
`reviewDue` (from thirty days before the next review, which is a year
after the last one logged, else the Charter's own review day, else a
year after its last review or its signing), and `goals` carries the
server's goal reads. `sign_charter_review` signs the draft with every
written falsification test answered `held`, `failed` or `unclear`
(`review_incomplete` otherwise); the server sets the next review and
logs it.

## Headlines

`news.rs` is phase 7 of the native Invest plan
([plan](../archive/plans/invest-native.md)). Each Invest sync, after the trades
(the watchlist says what to ask for), reads the shared `invest_market_news`
through `Remote::fetch_news`.
The core posts the held/watched symbol scope to the server-side `invest_market_news_latest` read (migration 0071) and keeps up to 100 headlines for those symbols plus the general rows (`symbol = ''`), newest first with the id breaking equal-time ties.
The scope goes in the RPC body rather than an `in(...)` request URL because a large scope otherwise makes the request line itself fail.
Muted sources are read in complete ascending `(created_at, source)` keyset pages because one response can be capped.
Sign-out wipes them.

Every rule that shapes a list is the web's, ported from the Invest
repo's `src/data/newsDedupe.ts` and `listNews`, and lives here: a
title's mojibake repaired; one copy per symbol and canonical link
(tracking parameters, `www.`, `http` and fragments don't count); junk
page titles dropped (`JUNK_HEADLINE`, kept in step with the server's
`_shared/news.ts`); a muted source matched after normalizing, so
"Reuters" also hides "Reuters Canada"; a publisher's sign-off trimmed
from the title when it repeats the source; a row with no symbol
recovering one from a ticker in parentheses or the company's name
(never a bare word); same-day stories clustered on shared words
(Jaccard 0.35, two words at least, against the cluster's first story),
the free copy winning over a hard-paywalled one and a symbol the holder
owns over one they don't; and within a day, stories about what the
holder owns first, template price churn last, then by kind (event,
news, analysis, price move, filing). A stored `news` kind is read again
from the title; stronger kinds stand. Only an `http` or `https` link is
handed to a screen.

Today shows five at most and never grows: stories filed under what the
holder owns, or the general market's when there are none. A holding's
list shows five, twelve once expanded, its price stories apart and its
own ticker left off. Steadying ([ADR-0050](../adr/0050-invest.md))
is the core's call too: on a day the holder answered `anxious`, or
while the Charter is in `stress`, Today's `news` is `hidden` and
carries no row; "Show amounts anyway" brings back amounts only. Hard-
paywalled sources hide unless the holder chose to see them, a setting
in the store's meta that never syncs.

Muting and unmuting write `invest_news_source_mutes` directly under
owner RLS, as the web does (an insert that ignores a duplicate, a
delete by source), and land on the device once the server answers;
nothing is queued offline. Tally's news digest is not built: D26 has it
switched off on the web too.

## Tally

`tally.rs` is phase 4 of the native Invest plan
([plan](../archive/plans/invest-native.md)). Each Invest sync reads Tally
whole through `Remote::fetch_tally` and replaces the device's copy
(migration 18): the 50 most recent conversations, up to 600 of their
messages and up to 100 pending proposals. Sign-out wipes it.

Safety comes first. Every message goes through `crisis_signal` (the
core's crisis data, `safety.rs`) before it leaves the
device: a crisis turn is never sent, no model sees it, and the app
shows fixed words with the 9-8-8 and 911 route. The Invest repo's
`invest-ai` runs the same matcher over the same export
(`_shared/crisis.ts`, synced from `export/crisis.json`) and answers a
crisis turn that reaches it with the same words, filed with
`meta.crisis`, which the app shows with the same card.

Any other turn goes to `invest-ai` `chat` (a two-minute client, the
server allows a turn 100 s) and lands once the server answers: its
thread is read again in complete ascending `(created_at, id)` keyset
pages — one `PostgREST` response can be capped — so the device shows what
was filed. A failed
turn is never posted again on its own (it may have arrived); the
holder sends it again if the next sync doesn't show it. Proposals
never apply themselves: accepting goes through `invest-bot`
`accept-suggestion`, dismissing patches `agent_suggestions`, and the
book is read again after an accept or an undo. Attachments are sent
from the web app for now; what they propose shows in the inbox here.

### One assistant on the device

`assistant.rs` ([ADR-0047](../adr/0047-ai-speech-autonomy.md); shared implementation work began
2026-11-22; ADR-0047 and ADR-0050 for the shared pattern and Invest product scope) is one module
for every product's assistant. The person chooses where it thinks, on
this device only (vault meta `assistant_brain`): the product's server, a
model on this device, or their own model.

- **Their own model** is any server that speaks the `OpenAI` chat API.
  `chat_base` takes a well-formed `https` authority anywhere (a cloud
  provider: OpenRouter, `OpenAI`, Gemini's `OpenAI`-compatible address)
  and `http` only at a private address (`private_endpoint`); userinfo,
  an empty host, an invalid port and an unbracketed IPv6 host are
  refused. An address with no path gets `/v1`. Their key (or a home
  server's token) is typed by them, kept in
  vault meta (`own_model_key`), never synced or returned (`has_key`
  only), and sent only in `Authorization` to that address. A new address
  forgets it. The core calls the model itself (`call_own`), streamed off
  the browser, with a three-minute client.
- **A model on this device** is the app's: the engines are
  `dutiva_device_ai`'s platform code (ADR-0045), never a server. The core
  builds the turn (`assistant_turn`) and files the reply
  (`assistant_answer`); `tally_send` and `mira_send` refuse with
  `device_brain` so a turn never goes elsewhere by mistake (a crisis
  turn needs no model, so Mira's is still answered).
- **Safety first.** `turn_signal` checks the words and the thread's
  recent turns (`crisis_window`; the person's words and any fixed reply
  already given): a crisis turn reaches no model. The product's
  `Persona` decides what it gets: Mira's fixed reply, filed with the
  words and shown with the 9-8-8 card; Tally has none, so nothing is kept
  and the app shows the card.
- **Kept here only.** These conversations live in `assistant_threads`
  and `assistant_messages` (migration 22, which moved Mira's migration-13
  and Tally's migration-20 tables in and renamed the stored choices;
  Wellness's `local` became `own`, or `device` where it was the phone's
  old model server). New ids start `local-`. Tally lists them with the
  server's (`on_device`); for Mira they are all her threads while she
  thinks here. They are never sent; reactions and undo are the server's
  and don't apply. Sign-out and erase wipe them; the export carries them
  (`on_this_device`: Tally's `tally_conversations`, Wellness's
  `assistant_threads` and `assistant_messages`). Back on the server, a
  device conversation reads but doesn't send (`thread_on_device`).
- **What each sees** is its `Persona`'s: Tally's rules
  (`TALLY_LOCAL_PROMPT_EN`/`_FR`: not advice, no live data, say when
  unsure), the portfolio's holdings with their shares and targets (no
  amounts), the Charter's read and the rules that need a look; Mira's
  rules (`LOCAL_PROMPT_EN`/`_FR`). Both see only the memories the person
  lets the assistant read.
- **Proposals.** Tally's prompt lets her end a reply with up to two
  lines: `REMEMBER:` a fact about the holder, or `WATCH:` a symbol
  (`RETENIR:`/`SUIVRE:` in French). `lift_proposals` takes them out of
  the reply, checks each (a sentence of up to 300 characters; a symbol
  the watchlist would take) and keeps them with the message (`open`,
  `kept`, `dismissed`). Nothing applies until the person says so; a
  trade is never proposed. Mira's grammar has none yet.

## Trades

`trades.rs` is phase 3 of the native Invest plan
([plan](../archive/plans/invest-native.md)). Each Invest sync, after the
check-ups, reads the trades whole through `Remote::fetch_trades` and
replaces the device's copy in one transaction (migration 17): up to
500 orders and 2,000 fills, newest first, plus every watchlist,
recurring-contribution and saved-scenario row. The latter three are read
in complete ascending `(created_at, id)` keyset pages because one
`PostgREST` response can be capped; only an empty page ends the read, and
malformed or duplicated rows fail closed. Numbers are read as text; one that
doesn't parse keeps the last copy. A scenario shock percentage is written as
decimal text so binary floating point cannot reshape the member's input;
legacy JSON numbers are still accepted when reading older rows. Sign-out
wipes it.

Only the holder makes a trade, at their broker; every settlement is
the server's. Recording one (`execute-order`), a past one
(`import-fill`), a dividend and a split go to `invest-bot`, which moves
the positions and the cash, and the core then syncs to read the book
again. The Charter's out-of-plan gate (D34, A8.2 to A8.4) is the
server's too: a 409 `charter_*` answer comes back as a
`TradeOutcome` with the ways the trade is outside the plan, the rules
it goes past, the holder's own words and the fewest words a reason
takes (`reason_words` counts them as the server does). A reason starts
the cooling-off; recording after it ends logs the override there.

What the core works out is what the web's Trades page works out:
the group (`waiting`, `approved`, `done`, `closed`), a draft older
than seven days ending soon (`draftExpired`), where an order came from
(an alert, `import`, `rebalance → N%`, the holder's note), the quote's
currency from the feed (never guessed) and the average price of its
fills. "What if prices moved?" is the web's `replayStress` through the
portfolio's marking (`portfolio::Shocks`): a price shock moves every
matching holding, a base-currency shock divides the foreign ones and
foreign cash, a shock can wipe a value out but never flip its sign.
The deeper stress (alerts, check-ups and goals at those prices) is not
ported.

Drafts, approvals and cancels still go straight to the server because
they move a verdict-bearing order. The watchlist, recurring contributions
and scenarios use the generic row replication layer: the write lands in
the encrypted store and `row_outbox` in one transaction with a
client-generated id, and a sync pushes it before reading the trades
again. Conflicts are row-level last-writer-wins; the server wins ties.
Their verdict-bearing neighbors (orders, fills, settlements) stay
server-owned.
