# Invest app screens

This is a screen-by-screen reference for Investissement. It explains the app’s navigation, financial records, assistant and settings. For the overall purpose and availability, start with [Investissement](Invest-App.md).

## More technical details

## Contents

- [Screens](#screens)
  - [Navigation](#navigation)
  - [Sign-in](#sign-in)
  - [Ledger](#ledger)
  - [Record cash](#record-cash)
  - [Today and steadying](#today-and-steadying)
  - [Check-ups](#check-ups)
  - [The Charter and drop mode](#the-charter-and-drop-mode)
  - [Tally](#tally)
  - [Trades](#trades)
  - [The portfolio](#the-portfolio)
  - [Memories](#memories)
  - [Your data](#your-data)
  - [You](#you)

## Screens

The app is built to feel native on each device
([Design system](Design-System.md#native-feel)).

### Navigation

Signed in, the app has five destinations, in the web's words where it
has them ([plan](../archive/plans/invest-native.md)):

- **Today** (opens first): the money check-in, the portfolio's value and
  trend, the one next step and what changed overnight. See [Today and
  steadying](#today-and-steadying) and [The portfolio](#the-portfolio).
- **Portfolio:** the value, the holdings, then the cash ledger.
- **Check-ups:** each holding's reason and its questions, goals,
  topics, alerts and rules. See [Check-ups](#check-ups).
- **Tally:** the way into Memories, and the count waiting on the tab.
- **Your plan:** steadying, preferences, the lock and the account.

Here is how the shell navigates:

- **On a phone,** a bottom bar: Material 3's navigation bar on Android,
  the Cupertino tab bar on iOS.
- **On a wide window** (840 px and up), a navigation rail at the side,
  naming its places beside their icons from 1280 px (Tally's count still
  on its icon).
- **On a computer,** each place has an address and a tab title
  (`/app/portfolio`, `/app/tally`, "Portfolio · Dutiva Invest"), so Back,
  Forward and a bookmark reach it. Escape goes back a page, Ctrl+K (⌘K) finds a place, and the wheel scrolls the page from anywhere in the window ([On a computer](Design-System.md#on-a-computer)). Tally's replies are drawn
  (lists, bold, links); the lock is worded for a computer and says first
  what the browser will ask. `test/desktop_test.dart`.
- **Each tab keeps its own stack,** so the bar stays while you drill
  in, and switching tabs keeps each tab's place.
- **Back** pops within the current tab first (predictive back on
  Android, swipe back on iOS).
- **Tapping the current tab** returns it to its first screen.
- **The You tab carries a badge** with the number of memories waiting.

### Sign-in

Email, then the emailed link — or the email's code, typed by hand
(2026-12-09). The code is the robust path: an email app's link scanner
can burn a single-use link merely by looking at it, never a code typed
by hand. The screen offers the code field once the email is sent; a
wrong one says so kindly, never a dead end. **Pending:** the project
still sends Supabase's default magic-link email, whose template can't
carry the code on the free tier with the built-in mail service — until
a custom SMTP provider (or a paid plan) lets the template carry
`{{ .Token }}`, the field waits for a code no email holds yet. Sign-in
is invite-only: the server sends links only to
invited emails (`create_user: false`), and an email with no invitation
gets the web's "This email has no invitation" message. Once sent, the
screen says to check the email, with "Send a new link" and "Use a
different email"; too many links in an hour (`rate_limited`) says so.
The standing disclaimer sits at the foot of the screen.

Every link points at `https://invest.dutiva.ca/app`:

- The core names it in the request (`redirect_to`, in the query string).
- The Invest site's own sign-in asks for the same landing
  (`emailRedirectTo`), and its `index.html` hands on any link that
  still lands on its pages (an older request, a stale page) to `/app`,
  fragment and all, before its own auth client can read it.

In the browser, at boot `sign_in_link` reads the address,
`book.acceptLink` lets the core turn its tokens into a session, and the
address is cleaned.

On a phone or tablet the same address opens the app instead of the
browser:

- **Android App Links.** `MainActivity` has an `autoVerify` intent
  filter for `https://invest.dutiva.ca` paths `/app` and `/app/…`,
  verified against the site's `/.well-known/assetlinks.json` (package
  `ca.dutiva.invest` and the release signing certificate's SHA-256).
- **iOS Universal Links.** `Runner.entitlements` carries
  `applinks:invest.dutiva.ca`; the site's
  `/.well-known/apple-app-site-association` names the app
  (Team ID + `ca.dutiva.dutivaInvest`) for `/app` and `/app/*` only, so
  the rest of the site stays in the browser.
- Both files live in the Invest site repo's `public/.well-known/`;
  its `vercel.json` keeps them out of the page rewrite and serves them as
  `application/json`.
- Flutter's own deep linking is off (`flutter_deeplinking_enabled`,
  `FlutterDeepLinkingEnabled`): the app has no routes to push.
- `lib/incoming_links.dart` reads the system's links through
  `app_links` (`deviceLinks()`): the one that launched the app, then any
  that arrive while it runs. Only the web app's address with a session or
  a refusal in its fragment (`isSignInLink`) is handed on, the whole URL,
  to `book.acceptIncomingLink`. A link that reaches an app already signed
  in is left alone, so a link for another email never swaps the book's
  account.

Either way, a link that was used or ran out (`link_expired`) or didn't
work (`bad_link`) opens this screen saying so, ready to send a new one;
a refusal while the screen is already showing re-keys it
(`book.linkRefusals`) so it says so too.

The watch build (`apps/invest-wear`) does not answer links and can't
sign in from one.

To try a link on an emulator before the site's files are live, let the
app take the domain by hand, then open a link:

```bash
adb shell pm set-app-links-user-selection --user 0 --package ca.dutiva.invest true invest.dutiva.ca
adb shell am start -a android.intent.action.VIEW -d "https://invest.dutiva.ca/app#access_token=fake&refresh_token=fake"
```

On a phone, the same works from the app's system settings: Open by
default, then add `invest.dutiva.ca`.

**Deferred until native release identities exist (2026-12-23).** Both
site files are live, but each holds a placeholder, so neither platform
verifies them yet. A link opens the app only after the person allows
the domain by hand, as above. The deploy and live smoke treat exactly
this paired-placeholder state as deferred rather than an incident;
replacing only one file is a production error until both validate.

- **iOS:** replace `REPLACE_WITH_TEAM_ID` in
  `public/.well-known/apple-app-site-association` (Invest site repo)
  with the Apple Team ID (Apple Developer account, Membership). Check
  that the App Store bundle ID is `ca.dutiva.dutivaInvest`, as in
  `project.pbxproj`; if it isn't, change both. The app must be signed by
  that team with the Associated Domains capability on.
- **Android, when Invest goes to Google Play:** a release build without
  the upload key now fails rather than silently signing with the debug
  key (`signingConfig` in `android/app/build.gradle.kts`), so there is
  no release certificate yet. Once Play App Signing is set up, replace
  `REPLACE_WITH_RELEASE_SIGNING_SHA256` in
  `public/.well-known/assetlinks.json` with the app-signing
  certificate's SHA-256 from Play Console (App integrity). Add the
  upload key's SHA-256 too if builds are installed outside Play.
- Then deploy the site and check that both URLs return the new values as
  `application/json`. Android re-verifies when the app is installed or
  updated; iOS fetches the file through Apple's cache, which can lag by
  hours.
- Not yet run on a device or emulator: on this machine the emulator ran
  out of memory before the link opened. The widget tests cover the app's
  side.

### Ledger

- **Phone:** the account list; tapping an account opens its ledger as
  its own page.
- **Wide** (840 px and up: tablet, laptop window, desktop): the list,
  360 px wide, beside the selected account's ledger. The first account
  is selected by default.

The account list shows:

- **A status line:** "Synced just now", "Synced N min ago", or a time;
  "Not synced yet" before the first sync. A sync failure replaces it with
  a pill-shaped chip, not a banner (the brand keeps banners for blocking
  states): outlined and quiet for offline, warning-tinted for anything
  else, gone after the next good sync. The preview build shows a fixed
  banner instead: sample accounts, on this device only, nothing syncs.
- **Cash per currency** across accounts, shown only with two or more
  accounts, with the projected total when entries are pending.
- **Each account** with its balance; a practice one says so.
- **Add an account** (hidden in preview) opens a sheet on phones and a
  dialog when wide: its name (80 characters at most), **At a broker**
  or **Practice**, and CAD or USD. It starts with no cash (the server
  keeps every balance); a deposit brings its balance in. Adding one
  needs a connection: offline, the form stays open and says so.
- **Two standing lines:** this records cash moved elsewhere, and Dutiva
  does not move money; then Invest's disclaimer: informational and
  educational tooling, not investment advice, and Dutiva is not a
  registered dealer or adviser (Invest `docs/FACTS.md` requires those
  phrases).

An account's ledger has **Rename** beside its balance (hidden in
preview) and shows the synced balance, the projected one when
entries are pending, and entries grouped under month headers ("November
2026", "novembre 2026"). Each amount carries its sign (`+` in, `−` out).
A pending entry, in the `signal` colour, says it is waiting to sync and,
while it can still be taken back, offers **Cancel entry**, which asks to
confirm first. A rejected entry, in `neg`, shows the server's reason and
offers **Dismiss**. The actions sit under the description, so long
French labels never squeeze it.

The app bar has **Sync** (hidden in preview). Pull to refresh works too,
with the platform's own indicator.

### Record cash

Deposit or withdrawal, the amount (any of the accepted formats, see
[Core](Core.md#money)), and an optional note of up to 200 characters.
Errors show under the field. On a phone the sheet reads the keyboard
height from its own context and scrolls, so the keyboard never covers
the form or the Record button; a widget test opens a simulated keyboard
to hold that.

### Today and steadying

Today opens on **"How do you feel about money today?"**
([ADR-0050](../adr/0050-invest.md)): Au calme / Un peu
d'inquiétude / De l'anxiété in French, nouns so they read the same for
anyone, and **Skip for today**. The core decides when to ask and when
to hide amounts (`Core::steady`); the app draws it.

- **An answer** folds the question into one line in the calm wash, with
  **Change my answer**. *Anxious* hides every amount on Today and in the
  ledger ("Amount hidden") and says nothing needs a decision today;
  **Show amounts anyway** brings them back for the rest of the day.
- **Your plan, Steadying:** the daily check-in on or off, **Hide dollar
  amounts** every day, a line on where the answers stay (this device
  only), and **Delete my check-ins** after a confirm.
- **Attention before information** (the founder's neurodivergent-friendly
  organization, 2026-12-08): the one next step — a waiting trade first,
  then Tally's waiting items with **Open Tally**, then due check-up
  questions pointing at the question below, or "Nothing needs your
  attention today" and "This list ends here" only when none of those
  waits. Once the day's question budget is spent with more still due,
  it instead says nothing else needs the holder today and the rest can
  wait until tomorrow — never "done" while a backlog remains — and what
  Tally prepared leads the page, before the portfolio's value and the
  rest. What changed overnight is bounded to its newest three behind a
  counted **Show all** (`CappedList`), so a busy night never pushes the
  day into an endless scroll. Holdings by check-up state are reference,
  not work: they start closed behind one counted line and open on their
  own only when a holding needs a look or finishing.
- **Tally's first-use question starts folded** (folded first-use drawing
  2026-12-10): the autonomy choice is one quiet line that a tap opens
  into the three choices. The fold is not an answer — until one is
  chosen the question stays, one line instead of a card that crowds
  Today beside the check-in and the day's questions.
- **A newer build says so** (2026-12-09): `UpdateNotice` compares the
  running build's stamp with the server's once per session and offers
  the reload when they differ; Your plan shows the running build's stamp,
  so "is production deployed?" never needs asking.
- **Questions come in a small daily budget** (2026-12-09; enforced as
  one-at-a-time on 2026-12-10): `TodayQuestions` collects every due
  check-up question across the portfolio, counts the distinct checks
  already answered on the device's day, and shows only the oldest due
  question inside a budget of three answers a day. One quiet line orients
  the holder ("Question 1 of 3 today"); another says how many more can
  wait until tomorrow, without repeating the mountain. English calls
  them check-up questions, matching the plainer French wording, rather
  than the internal "business check" jargon.
  Answering retires the question and surfaces the next; after three, the
  card says the day is done and the rest can wait until tomorrow. The
  full queue stays in Check-ups. The card hides when nothing is due, in
  preview, before the first account, and in drop mode.
- **Headlines about what you own,** last
  ([Core, Headlines](Core-Invest.md#headlines)): collapsed behind their one
  header line (`Disclosure`) — reading material, never work — five at
  most when opened, never a feed,
  or **Market news** when no story is about what the holder owns. Each
  row has the title word for word (two lines; a tap opens it in the
  browser), its kind as a plain grey label (never a status colour), the
  ticker, the source, how long ago, and a menu with **Hide {source}
  headlines** (then a note with **Undo**). Under the list: the
  third-party note, the count of subscription-only stories hidden with
  a way to show them, and "Muted: …" with **Manage in Your plan**. The
  card is not drawn on a day the holder answered *anxious* (Show
  amounts anyway doesn't bring it back), in drop mode, or before the
  first read; the core says which.

### Check-ups

Phases 2, 9 and 10 of the plan, in the web app's words
(`InvestCheckups` and `InvestThesis`, ported with their French; D15 and
D17 in the Invest repo's `docs/EXPERIENCE.md`). The server writes every
status; the core says which to show, what's left to finish and when
each question comes back ([Core](Core-Invest.md#check-ups)).

- **The triage first** (the web's D42 structure, adapted to the native
  shell): one clear next step ("Start with …"), the count that needs
  the holder and when the daily check last looked. Four state cards —
  All, Needs you, Waiting and On track — are both overview and filters.
  Search matches the company, ticker, role and, where it needs the
  holder, the reason. Compact rows are a persisted preference
  (`invest.checkups-compact`).
- **Fixed collapsible groups:** **Needs you** stays open first, ordered
  broken, drifting, not ready, then waiting for an answer, with fixed
  ticker order inside each state so market moves never rearrange rows;
  **Waiting on the app** and **On track** start closed
  with a short preview of names. Needs you shows three rows before
  **Show more**; filtering or searching opens the groups that match. On
  wide windows the rows keep the web's columns (position, share since
  bought, check-up or role, next step); on phones compact rows keep one
  scan line. Tapping a row opens its detailed card inline, and a newly
  written check-up opens itself.
- **The detailed card:** the status chip in its one colour, the ticker
  and role, the holder's reason in their words, and the reason for the
  status in a sentence. An on-track check-up with a question waiting
  says "Nothing you set has been reached, but 1 check-up question is
  waiting for your answer."; a reached deal-breaker adds the day to
  decide by.
- **Its structure,** under the reason: the kind of bet, the normal drop
  ("40–60% from a high"), the next review ("Next results report · Feb
  12, 2027 (expected, from market data)" when the market gave the day)
  and what it isn't betting on, each "Not set" when blank; then **What
  must go right**, each with its kind and the day to check a milestone
  by. **To finish this check-up** lists what the web's lint finds
  missing, as fix-it lines ("Name 2 to 4 things that must go right (you
  have 1)."), and **Worth fixing** what would make it better. While
  something is left to finish the status reads **Not ready** and its
  line says how many items are left ("1 item to finish before it can be
  checked."), unless a reached deal-breaker or warning explains it.
- **Business checks:** each says deal-breaker or early warning, the
  question, how it's measured ("Revenue growth below 15% · 2 quarters
  in a row · Results report"), and its line ("Not answered yet",
  "Reached", when it was answered and when it comes back). A question that is due shows **Yes,
  still true**, **No** and **Not sure yet**; "Not sure yet" is a fine
  answer. Answers need a connection and are never queued: offline, a
  calm line says so and nothing changes. The list is paced, never a
  wall (2026-12-09): questions waiting for an answer sort first and at
  most three show, the rest behind a counted **Show all** — answering
  one uncovers the next, so the work shrinks one question at a time.
- **Write a check-up,** at the top, opens a sheet on phones and a
  dialog on wide windows: the holdings without one first (the first
  chosen), or any ticker and its kind; why the holder owns it (4,000
  characters at most, with its word count against the 60 to 120 the
  web asks for); the kind of bet (its hint under it; choosing one fills
  its usual normal drop, and its usual role on a new check-up the
  holder hasn't set); the role; the normal drop, from and to, in
  percent; up to 4 things that must go right, each with its kind and,
  for a milestone, a day to check it by; the next review (the next
  results report, a date or an event, with its day); and what it isn't
  betting on. Anything left blank shows on the card as left to finish
  and never blocks the save. A new one reads "Not checked yet" (or "Not
  ready") until the next daily check, and its questions are added on
  its card. A holding has one check-up: a second says to edit the
  first. When holdings still have no reason, the count card under the
  triage opens the same form with those holdings first.
- **Edit** on each card changes all of it. One that is off track asks
  why first (a rewrite, kept in its history); **Delete the check-up**
  asks first, and its questions go with it.
- **Add a question**, and the pencil on each question, open its form:
  the question (200 characters at most) and what a "no" means; then
  how it's measured: which thing that must go right it tests, what it
  measures, the direction and level with its unit, how long it must
  last and where it's reported, read back as one line ("Reads as:
  …"), and the condition in the holder's own words. These watch the
  business, never the price. Loosening a reached one asks why. **Remove**
  asks first; a reached one then asks why, and the reason goes to the
  check-up's history.
- **History** on each card: the check-up's log under the holder's own
  days, newest first, each with its time: added (as its role), edited
  (what changed; saves of the same thing in a row merged, "2 saves"),
  rewritten (and why), answered (and the question), checked again (and
  its status from and to), still agreed, deleted. What moved in the
  checks and drivers is named ("Added “Revenue growth below 15%”"). An
  answer or a status change is marked; a routine edit stays quiet.
- **News** on each card opens that holding's headlines (a sheet on
  phones, a dialog when wide): five, then "{n} more headlines — show"
  up to twelve, its own ticker left off its rows, and stories mostly
  about the price last under **Price moves**, folded ("Your check-up
  watches the business"). Muting works as on Today.
- **Goals** show the server's status and the web's sentence ("Now
  11.8%. Target: at least 10%."); a portfolio-value goal hides its
  amounts on an anxious day. **Add a goal**, or a tap on one, opens its
  form: its name, what it tracks (the portfolio's value, the share in
  cash, the largest holding's share, the gain since bought, the
  holdings with a reason, how many holdings), at least or at most a
  target, and by when (facultatif: without a date it's never late);
  **Remove this goal**. New criteria read "Not checked yet" until the
  daily check.
- **The tab in one line first** (2026-12-08): what needs a look, how
  many alerts wait, how many rules run — the counts, not the scroll,
  say how the portfolio stands.
- **Goals, topics and the alert rules are collapsible sections**
  (`Disclosure`), closed by default with their count in the header,
  opening on their own when something inside needs the holder: a goal
  missed or behind, a topic not looked at in over 45 days, a rule whose
  last run failed.
- **Topics** say their theme, effect, the holdings they touch and when
  they were last looked at; one not looked at in over 45 days says so
  and offers **Mark as looked at**. **Add a topic**, or a tap on one,
  opens its form: its kind, how it could affect the holder, a few words
  and the holdings it touches (none ticked: the whole portfolio);
  **Remove this topic**. Saving one counts as looking at it.
- **Alerts** can be marked **Seen** or **Dismiss**ed. Alerts sharing one
  condition sentence roll up (2026-12-09): the sentence reads once as the
  group's header and each position keeps only its own line under it
  ("ETH — Today it's -26.8%."), so ten alerts from one rule scan as one
  thought; an alert whose text matches neither the symbol's dash nor the
  observed-value sentence stands alone with its whole text. The newest
  three groups show; the rest wait behind a counted **Show all**
  (`CappedList`), so a heavy week never buries the rules below.
- **Alert rules** list what each watches for, how often it runs and
  when it last ran, with a switch to turn it on or off. **Add an alert
  rule**, or a tap on one, opens its form: a name; up to six conditions,
  each a measure (today's move, the price against its 50-day average,
  the price, the holding's value, its share of the portfolio, its gain
  since bought, the cash across accounts) below, above or between its
  values, percent ones saying so; everything held and watched, or only
  the tickers named (cash needs neither); how often it runs; on or off;
  and **Delete the rule**. What an alert says is written from the
  condition in the holder's language, and kept while the condition
  stays as it was. A rule that also drafts orders keeps its conditions:
  its form only turns it on or off, or deletes it. Every write needs a
  connection; offline, the form stays open and says so.
- **Today** lists every holding by its check-up's state (needs a look,
  to finish, waiting for your answers, not checked yet, on track; a
  holding with no check-up says so), how many questions wait, and
  **Open Check-ups**.

### The Charter and drop mode

Phase 5 of the plan (`InvestCharter`). Your plan opens with **Your
Charter**: its state in a line and how many decisions ask how they
went.

- **Drop mode:** when the server says a drop line was crossed, Today
  opens with the plan, before the money check-in and any number: how
  far below its high the portfolio is (hidden on a day amounts are),
  the line the holder set, and their own words for it, then "Nothing
  needs doing today" and **Open your Charter**.
- **The Charter:** the server's state in words, the version and who
  signed it, why it reads stale, every drop line with the holder's
  words, the cooling-off, each rule as the server last read it, and
  the annual review (due: go over it on the web).
- **A risk edit's wait:** a change signed while markets are down says
  when it may be confirmed; then **Confirm the change** or **Keep the
  version in force**.
- **Writing it** (phase 8, [Core, Writing the Charter](Core-Invest.md#writing-the-charter)):
  with no Charter, "You don't have a Charter yet" and **Write your
  Charter**; with one in force, **Change your Charter** (the draft starts
  from it); with a draft, how many items are left, **Continue your
  draft** and **Discard the draft** (after the platform's question).
  The builder (`charter_builder.dart`) lists the ten articles with what
  is left in each: on a phone each opens its own page, on a wide window
  it sits beside the list. Each article has the web's fields in the
  web's words (chips for choices, the platform's date and time pickers,
  cards for list rows), the figures under them (runway, savings rate,
  each goal's needed return and levers, the rehearsal in the holder's
  dollars, the risk read with every capacity factor, the fee drag),
  **What this part becomes**, what is left in it, and **Ask Tally about
  this**, which opens an interview conversation on that article (every
  turn carries it; Tally's clauses wait in the review inbox). Each
  change goes through the core and is sent 700 ms after the last one,
  and on leaving; the status line says saving, saved or why not. When the
  server reports a newer or changed draft, the unsent local copy stays on
  the device and the draft is marked conflicted even when the failed write
  happened inside a background sync; the member may explicitly choose
  **Use the server version**. That confirmed choice discards the unsent
  local copy, it does not merge it.
- **A draft** is signed here with the holder's name and, once a Charter
  is in force, what changed and why in twenty words at least; until
  nothing blocks it, the screen says to finish the items marked To
  finish instead of offering to sign.
- **The decision log:** each out-of-plan trade or rule passed, why and
  what was expected; when its day comes, **As I expected**, **Partly**
  or **Not as I expected**, with a note.

- **The annual review** (`charter_review.dart`): due from thirty days
  before its day, the Charter screen says so with **Start the annual
  review**. It runs on a draft started from the Charter in force, in the
  web's order: did your tests hold (Held, Failed, Unclear for each
  written test, before anything that could colour the answer), where
  your goals stand as the server last read them, the drop rehearsed
  again (the builder's A3), what changes (the parts that differ, and why
  in twenty words at least), then **Sign it again** with your name. The
  server sets the next review a year on and logs it.

Quiet hours keep the device's own zone (the core reads it), as the web
does.

### Tally

Phase 4 of the plan, in the web app's words (`InvestTally`).

- **The tab:** the review inbox with how many proposals wait, the
  memories, and the conversations (open first); **New conversation**.
- **A conversation:** the holder's words and Tally's answers in the
  holder's language, each answer's warnings, how many proposals it
  filed ("proposed": nothing changes until accepted), **Undo**, and a
  menu to say it was helpful, wrong, unclear or risky. The composer
  sends on Enter. A failed turn keeps its words and says it may have
  arrived; nothing is sent again on its own.
- **A crisis turn** never leaves the device: the core's check catches
  it before sending, and the screen shows fixed words, the 9-8-8 route
  (911 first when someone else could be hurt) with buttons to call or
  text, that the portfolio will wait, and that the message stayed on
  the phone. A crisis reply from the server shows the same card.
- **The review inbox:** each proposal with its kind and title; a
  position extraction also lists the rows it would write (a cost the
  statement did not carry is marked as priced when accepted). An idea
  also shows dated market-expectation inputs, the shallow gap label, the
  rough price-implied owner-cash-flow requirement with its assumptions
  and sensitivity, business shape/status, dated evidence inputs and
  source links — never raw payload keys, fair value, a target, or proof.
  A reply's warning codes show as holder-facing sentences, never as raw
  codes. **Accept** (the server applies it; the book is read again) or
  **Dismiss** (or swipe).

- **Where Tally thinks** (ADR-0047 and ADR-0050; `tally_thinks.dart`, from
  the tab's first card): the shared screen (`dutiva_device_ai`'s
  `WhereItThinks`) in Invest's words, the same one Wellness's Mira has.
  **Dutiva**, **This device** (offered where the device has a model) or
  **Your own model**: **Find it for me** tries the usual local addresses
  and names what it found; under **Advanced**, the address, their key
  (kept on the device, never shown again) and the model. The screen says
  when the address is a cloud provider (what they type goes to it, under
  its terms) or their own computer (Ollama must allow the site). With a
  device or own model, conversations stay on this device, marked **On
  this device** in the list; they have no reactions or undo, can be
  deleted, and read without sending while Tally is back on Dutiva's
  server.
- **This device** (`dutiva_device_ai`): the platform's own model first
  (Gemini Nano through ML Kit on Android, Apple Intelligence on iOS 26,
  Chrome's built-in model in a desktop Chrome), then Gemma 4 E2B on
  Android and in the browser (none on iOS): **Download** (its size shown
  first; Wi-Fi only on a phone; an optional Hugging Face token under
  Advanced, sent only to Hugging Face and never kept; checked by SHA-256
  before use), its progress, **Stop**, **Remove** (asked first). In the
  browser Gemma runs in the shared worker
  (`packages/dutiva_device_ai/web/gemma_worker.js`, installed with
  LiteRT-LM for the web by `tool/fetch_web_gemma.sh invest`), on WebGPU.
  Downloading it, or getting the platform's model, puts Tally on this
  device. A device turn: the core builds it (`assistant_turn`, after the
  crisis check), the engine streams her words into the conversation as
  they come, the core files the whole reply (`assistant_answer`); a
  model that can't answer gives the words back; a crisis turn reaches no
  engine.
- **Her proposals** under a local reply: **Keep** a fact (it becomes a
  memory), **Add to watchlist** (the watchlist form opens with the
  symbol; it is marked once saved), **Not now**.

Left on the web for now: attachments, renaming, closing and deleting
server conversations, and the inbox's history.

### Trades

Phase 3 of the plan, in the web app's words (`InvestTrades`, ported
with its French). Opened from Portfolio's **Trades** card and from
Today, whose one next step is a trade waiting for the holder's OK
when there is one. Every settlement is the server's
([Core](Core-Invest.md#trades)); every write needs a connection and is never
queued: offline, a calm line says so and nothing moves.

- **The groups:** waiting for your OK, approved, done (five, then
  "Show all") and closed, under a summary sentence ("1 trade is
  waiting for your OK."). A row says real or practice, when it was
  drafted, "ends soon", and "Outside your plan" once a wait started.
- **A trade's sheet** (a sheet on phones, a dialog when wide) says
  where it came from, the account, how many, the price asked, how it
  went through and its average price, and that only the holder makes
  a trade, at their broker. **I made this trade** takes the price
  got (empty for the price asked) and asks first in the platform's
  dialog, with **Sleep on it** as the other answer; **Approve for
  later**, **Sleep on it** and **Cancel this trade** (asked first) sit
  beside it. Never a countdown.
- **The Charter's pause** (D34): when the server says the trade is
  outside the plan, the sheet says how, shows the holder's own words,
  and asks why in at least twenty words (counted as the server counts
  them) and what they expect; the button stays off until the reason
  is long enough. Then the wait starts, and the sheet says the day
  and time it can be recorded from. A rule the holder set (quiet
  hours, a fresh headline, a run-up, the month's cap) asks for its
  reason the same way, and **Go ahead anyway**.
- **Draft a trade** (the button at the bottom): account, buy or sell,
  the ticker and its kind, how many, market or limit with its price,
  real or practice, a note. The form passes the typed quantity and price
  text unchanged to the core: English grouping such as `1,234.50` and
  French grouping such as `1 234,50` are parsed there under the core's
  strict locale rules, never reinterpreted by the thin screen. **Record
  something done:** a past trade, a dividend or a split on a holding.
- **The watchlist** with last prices (swipe or the cross to stop
  watching), **recurring contributions** (an adaptive switch pauses
  one; tap to change or stop it), **What if prices moved?** (everything
  -10, -20 or -30 %, replayed on the device, kept by name to run
  again), and **this year's gains on sales** shared as the web's CSV
  through the share sheet.

A refusal while a sheet or form is open shows at its foot, not behind
it. Seen (2026-11-21, the preview at phone width, the desktop app's
browser pane, the real core in Wasm): Today's next step, Portfolio's
card, the groups, a trade's sheet and its confirm, a refusal in the
sheet, the watchlist, a contribution, and everything -10 % (CA$11,628.00
to CA$10,590.20). Not yet seen: a device, signed in, the Charter's
pause against the server.

Left on the web for now: per-holding shocks typed in, the deeper
stress (alerts, check-ups and goals at those prices), and the
Charter's own pages.

### The portfolio

Phase 1 of the plan, in the web app's words (`InvestPortfolio`, ported
with its French, with native-only additions marked self-authored; D20
and D21 in the Invest repo's `docs/EXPERIENCE.md`). The core marks the
book and words every change ([Core](Core-Invest.md#the-portfolio)); the
screens only say it.

- **Today's value** is the server's latest daily value of the whole
  book, with "Up 0.2% since the last check" beside an arrow, never a
  colour, then the trend. Before the first daily check: "No value yet",
  or "Add a holding to see what it's worth." with nothing held.
- **The trend** is one quiet line with no fill, the latest check as a
  dot in the accent, and an honest scale: the height never spans less
  than a tenth of the value. Low and high are labelled; screen readers
  hear "Portfolio value over the last 30 daily checks, from … to …".
  Under it: "Since Oct 22, 2026: up 1.1%. The market index, over the
  same days: down 0.8%." The index is words, never a second line.
- **Portfolio's top** is the book's value at the last prices, "Your
  holdings are up 5.9% from what you paid (CA$9,800.00)", "Plus
  CA$1,250.00 in cash" (never paid for, so said apart), the trend over
  up to 400 daily checks, and when the prices were checked. With a
  missing exchange rate there is no total: "Some prices are missing, so
  the total isn't known yet.", and the holdings name the currency.
- **Holdings**, in fixed ticker order so market moves never rearrange
  them, bounded to three behind a counted **Show all** (`CappedList`) so
  the inventory never becomes an endless scroll. Each holding is one
  self-contained card with four
  stable groups: identity (ticker, then company), financial performance
  (value, then percent and money), portfolio allocation (share, target
  and progress) and investment guidance (the call and **View
  reasoning**). The default Comfortable card keeps identity, value,
  performance, share and guidance together; Focus removes the company,
  money gain and allocation from the overview; Detailed adds cost basis,
  quantity, account, the currency amounts are shown in, target and price source.
  Tapping the card opens the holding's details as a sheet on phones and
  a dialog when wide, where hidden overview facts remain available. The
  sliders button beside **Holdings** opens the same display preferences
  with a live preview of the first holding. Cost basis is the core's
  converted per-holding cost, never recomputed
  in Flutter. A holding priced at its last trade or at what was paid says
  so in those details, and in the card itself in Detailed density.
- **What changed overnight:** the daily check's newest three insights
  in the holder's language behind a counted **Show all**, then "This
  list ends here". Nothing new is one quiet line, not a card.
- **On an anxious day** every amount reads "Amount hidden"; the
  percentages, the arrows and the trend's shape stay, and the low and
  high labels go.

Holdings by check-up state are implemented on Today (`HeldByStateCard` in `checkups_screen.dart`, used by `today_screen.dart`). See [Check-ups](#check-ups) for the status and review rules; an unchecked holding must not be described as checked.

### Memories

Opened from the **Memories** row on Tally, which says how many
memories are waiting ("2 waiting"). It is the web app's You page memory
section, in its words (ported to `InvestMemoryText`), over the core's
memory record ([Core](Core.md#memory)).

- **Still true?** Memories whose review date has passed, with **Still
  true** (asked again in 90 days) and **Not anymore** (deleted).
- **Waiting for your OK:** Tally's drafts, with **Accept** (kept, and
  Tally may read it) and **Dismiss** (deleted).
- **The kept memories:** each shows its kind, its source ("Added by
  you" or "From Tally"; a copy carried in from another app reads "Added
  by you", per ADR-0046), its subject (a symbol) and badges:
  - "On this device only";
  - an eye-off icon when Tally can't read it;
  - a clock while a change waits to sync.

  **Stop Tally reading all memories** asks first, then withdraws
  consent from every memory.
- **Add a memory, or tap one to edit:**
  - the words, up to 4,000 characters, with the web's example;
  - the kind: fact, preference, plan or philosophy;
  - **Tally can read this**;
  - **Keep on this device only**, which never syncs and which Tally
    never reads.

  The form is a bottom sheet on a phone (above the tab bar, like every
  sheet in the app) and a dialog on a wide window.
  Its fields scroll, and its buttons stay above the keyboard and clear of
  the system's navigation bar (the record sheet does the same).
- **Send to another app** (in a kept memory's form, never for a draft or
  one kept on this device only): a sheet shows the exact words and names
  Dutiva Wellness, then the share sheet. A memory shared into Invest opens
  "Keep this?": the words in full, a kind, "Keep on this device only", and
  nothing kept until **Keep it** ([Carrying memories](Carrying-Memories.md)).
- **Swipe a memory away,** or tap Remove in its form.
- **Removing is undoable:** the memory leaves the screen at once with a
  "Removed: …" notice and **Undo**, and is deleted only when the notice
  closes without Undo (it times out; it is not left on screen).

### Your data

Phase 6 (`S.yourData`). Under the account on Your plan:

- **Get a copy:** the core syncs, then hands over one JSON file
  (`dutiva-invest-export-<day>.json`) through the share sheet: every
  table the web's export has plus check-up answers, a check-up's
  history, chat attachments' records, live calls and their measured
  scores, research themes, the holder's profile, access, row-sync and
  AI usage records, and the money check-ins kept only on this device.
  On desktop Linux and macOS the temporary file is created owner-only (`0600`)
  before any byte is written and atomically replaces a same-day copy; a
  filesystem that cannot enforce that fails closed with the bilingual
  save/share error. In the browser, from memory.
- **Erase my account** asks first in the platform's dialog (the
  destructive action in red on iOS), then the server deletes
  everything and the app returns to sign-in. Other Dutiva apps are not
  touched.

### You

Your plan, top to bottom:

- **Appearance:** follow the system, light or dark.
- **Language:** follow the system, English or French.
- **Display preferences:** Focus, Comfortable or Detailed holding
  cards, with separate controls for investment performance, portfolio
  allocation and investment guidance. Comfortable is the default and is
  stored by removing the preference; switching a group back on removes
  its `off` marker.
- **Display and accessibility** (`dutiva_access`): low stimulation,
  reduce motion, larger text, reading-friendly type, hide counts and
  focus mode. Low stimulation removes tap ripples and shadows; reduce
  motion joins the device's own setting through `MediaQuery`; larger
  text scales the platform's text setting; reading-friendly type loosens
  line and letter spacing; hide counts turns the scan structure's
  counted labels into words where Invest can; focus mode keeps Today to
  what needs an answer and leaves reference cards out.
- **Muted news sources** (Your plan, after the preferences): each with
  its remove button ("Showing again: …"), **Mute a source** by name,
  and **Show subscription-only sources**, on this device only.
- **Account,** outside preview: "Signed in as" the email, and **Sign
  out** (in `neg`).
- **The core's version** and the standing disclaimer.

Appearance and language are native segmented controls: sliding on iOS,
Material 3 elsewhere. Signing out asks first in the platform's own
dialog, with Sign out as the destructive action. When entries are
pending it says how many will be lost, with a separate sentence for
exactly one.

Before sign-in there is no tab bar. The sign-in screen keeps a settings
sheet with appearance, language, the display preferences and the same
six display and accessibility choices.

Preferences are stored in plain platform preferences
(`shared_preferences`, keys `invest.theme`, `invest.language` and
`invest.<setting>`), not
in the encrypted book. They hold nothing personal, and they must apply
before the book opens and after sign-out. Values the app does not
understand fall back to the system's.
