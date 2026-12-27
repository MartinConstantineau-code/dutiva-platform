# Phase 7 — Plan ahead: dated intentions and cash-flow previews

## Purpose

Phase 7 adds a separate forward-looking planning workflow without turning the daily dashboard
into a financial terminal. It continues the Canadian, personal-first architecture of phases 1–6.
The focus home still presents one estimate and one next action. Plans are never transactions.

## User workflow

1. Open **Today → Other tools → Plan ahead**, or **Insights → Plan ahead**.
2. **Planned items**: add an expected expense, income, tax reserve, savings allocation, TFSA,
   FHSA or RRSP contribution. Name it, enter a positive CAD amount and choose the date. New
   dates must be today or within the following 365 days; the storage date bounds are 2000–2100.
   Past items are tucked away and can be edited without changing their original date or deleted.
3. A review action becomes eligible on Today if a confirmed, unreviewed, non-income plan
   falls today or within the next three calendar days. Marking an item reviewed acknowledges
   it only: it is still included in forecasts until its date passes or the item is removed.
   Edits to an item's details clear its review acknowledgement. No push alert, payment,
   contribution or transaction is created.
4. **Cash-flow preview**: enter the amount of cash actually checked (zero and negative values
   are accepted). Choose 7, 30 or 60 days, inclusive of today. Every planned item in the period
   is included. Optionally select individual recurring bill/debt references that have not
   already been counted. Calculate the preview.
5. The result shows lowest projected cash, first possible shortfall, end-of-period cash,
   total expected inflows/outflows and a no-expected-income stress case if income is included.
   Open the timeline for dated details. A changed input or loss of confirmation invalidates the
   result; calculate again. The starting balance and selected reference scenario stay in screen
   memory only, not in Firestore, the AI coach, or the widget.
6. **Goals and contributions**: one existing unfinished savings goal is shown by default
   (earliest target date first; choose another when needed). Planned registered contributions
   are checked across account types for the next 60 days. Account tracking opens explicitly.

## Calculation contract

- All new monetary planning fields are signed or unsigned integer CAD cents, not floating
  point. Each positive input is capped at 1,000,000,000 cents (CAD 10 million); the manual
  opening amount may also be negative up to that magnitude.
- The forecast covers `today .. today + horizon - 1`. Past items are excluded; future
  items outside the chosen horizon are excluded. For each day:
  `low = previous closing - outgoing`, `closing = low + incoming`.
  Outflows precede same-day expected receipts, a conservative timing assumption. The opening
  balance also counts in the lowest amount, and the first negative low is a projected
  shortfall even if same-day receipts later cover it. Zero is not a shortfall.
- The stress case removes all forecast income, not the opening cash. No rates, automatic
  deposits, monthly budget allocations, bank balances, stock returns, taxes, interest or
  unentered spending are inferred. Enter expected **net receipts** and your own spending
  assumptions; using all planned outflows with the same bill separately will double count.
- Recurring references use actual calendar month lengths, skip confirmed handled bill
  months and exclude trials and paid-off debts. An earlier current-month due date is counted
  today only if explicitly selected. A minimum can already have been paid or its balance
  may change, so references are neither overdue verification nor amortization. Reference
  amounts are calculated from the recorded bill or the smaller of current debt balance
  and the recorded minimum. Repeated future debt references are assumptions, not capped
  cumulatively against the debt balance.
- Savings pace = remaining target gap × 7 / days until target, rounded up to cents, capped
  at the gap for deadlines within a week. No pace is suggested if the date is absent, due or
  passed. This is arithmetic, not a recommendation or an interest projection.
- Registered checks aggregate upcoming planned amounts by TFSA/FHSA/RRSP kind, not by
  account. They use only manually recorded, current-year room and posted entries available
  in the confirmed registered stream; a cross-year plan, unknown, stale or complex room
  requires verification. They do not combine other payday allocations or outside holdings,
  recalculate tax or validate eligibility. National ceilings never substitute for personal room.

## Architecture and data contract

`finance/PersonalForecast.kt` is pure forecast, goal pace and room-check logic.
`data/ForecastEventRepository.kt` is the owner-bound persistence adapter.
`ui/screens/PersonalForecastScreen.kt` implements the progressive-disclosure planner.
`MainActivity.kt` observes a per-user metadata-aware stream and routes to the screen.
`HomeFocusPolicy.kt` selects one action using existing priority: bill review → set plan →
review spending → review expired payday plan → review upcoming forecast → log activity.

New collection: `/users/{userId}/plannedEvents/{eventId}`.

| Field | Type / contract |
| --- | --- |
| `userId` | owner UID matching path |
| `title` | trimmed, nonblank, 1–80 chars in app; no control characters |
| `dateDay` | integer epoch day (2000-01-01 through 2100-12-31) |
| `kind` | EXPENSE, INCOME, TAX_RESERVE, SAVINGS, TFSA, FHSA, RRSP |
| `amountCents` | integer 1–1,000,000,000 |
| `reviewed` | boolean, not payment status |
| `revision` | 1 on create, increments by 1 for edits |
| `editToken` | random 32 lowercase hex chars, changes on each edit |
| `createdAt` / `updatedAt` | Firestore timestamps, creation preserved |

All writes go only to `plannedEvents`. Creation, edit and deletion use Firestore
transactions with owner and expected-token checks, protecting app clients from stale
versions; server rules enforce ownership, required fields, allowed fields, bounds and
revision progression. Rules are not a full semantic validation of every string, and a
malformed owner-written record may fail closed during loading. An uncertain timeout
requires refreshing and checking the actual item before trying again. A successful
review operation does not affect the ledger, goal balance, personal contribution room,
daily budget, reminders or notifications.

Only server-confirmed plan records can be edited; previews additionally require confirmed
main financial data. Registered estimates require their own confirmed state. Opening cash,
reference selections and computed scenarios are not persisted; closing the screen discards
them. Signed-out state is keyed by owner. New planning records are included in the
Phase 6 encrypted backup, but remain excluded from CSV exports, the widget and AI requests.
Restore recreates missing item IDs only; user-facing dates, amounts, kinds and Reviewed status
are retained while the internal revision counter restarts at 1 because the recreated document is new.
Past planned items do not expire automatically; delete them when no longer wanted. There is
no bank integration, cloud AI forecast or background notification.

## Deployment and test checklist

1. Run all four Python static checks from the repository root. Run
   `./gradlew testDebugUnitTest assembleDebug` with the project's Android SDK and
   JDK available. New tests include exact cents, date boundaries, conservative timing,
   stress cases, reference keys, review precedence, room uncertainty and goal pace.
2. Start a disposable Firestore emulator, install rules-test dependencies and execute
   `node --test firestore.test.js`. Verify anonymous and cross-owner reads/writes are denied,
   malformed fields fail, stale edits fail at the app transaction, and review/edit/delete
   cannot alter the transaction or registered ledgers. Test a write timeout/reconnect,
   duplicate retries, cache-only/permission error, rotation, app restore and switching owner.
3. Apply rule/blueprint changes to a **test** Firebase project before using the planner.
   Existing collections are unchanged; new collection is additive and requires no old-data
   migration. Test both old and new app versions. Do not deploy rules or install live data
   until tests pass. If rolling back the app, leave the collection accessible only by its owner
   or preserve/export it intentionally; reverting the rules may make plans inaccessible.
4. Visual check: real Android phone, light/dark, low-stimulation, all existing palettes,
   English/French, 200% system font, screen reader, landscape/tablet and keyboard. The menu,
   home and summary have source previews with synthetic data, not a verified runtime render.
5. Confirm that a changed input or a disconnected stream clears an old result; check review
   precedence, navigation back, past items, date picker, malformed money input, zero/negative
   cash, shortfalls, and that no forecast data appears in the widget or Coach.

## Verification status and limitations

Existing static UI contrast (104 text-role pairs, minimum 5.33:1), bilingual resources,
payday schema and reliability checks passed. Phase 7 adds 83 paired strings, 10 schema
fields, isolated repository checks, unit regressions and Firestore access tests.
Branch validation completed the Python checks, APK compilation, Kotlin unit tests, Android
lint, JavaScript syntax checks, `git diff --check`, and the Firestore emulator rules suite.
Production Firebase behavior, real-device rendering, TalkBack validation, deployment and
live-data migration remain **unverified**. No real financial data was used, no live rules
or app were deployed.
