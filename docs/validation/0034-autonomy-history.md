# Historical decision and implementation record: ADR-0034

Preserved from the merged [baseline ADR](https://gitlab.com/martin.constantineau/dutiva-platform/-/blob/8a748e80f9498782a2a2fd7df6dd33d7efb47212/docs/adr/0034-assistant-autonomy.md). The current [ADR-0034](../archive/adr/0034-assistant-autonomy.md) governs; this historical record is not a competing source of current requirements. Relative ADR links were adjusted for the new directory.

# ADR-0034: How much each assistant may do, chosen by the person

**Status:** Accepted (2026-12-03, the founder's go-ahead). Built across
the platform (2026-11-26 to 2026-11-28): the core's `agent.rs` (the level,
the kinds and their ceilings, proposals, the log; both bindings), the
shared screens in all eight apps, each product's proposals, the
organization ceiling, one queue for conversation offers, grouped
suggestions, background looks and the quiet word. A proposal waits 7 days.
Remaining work is rollout or proof outside this repo, listed in the close-out
amendment below.
**Date:** 2026-11-26
**Deciders:** Martin Constantineau (founder)
**Applies to:** every Dutiva assistant (HR's Ellis, Careers' Claire,
Invest's Tally, Wellness's Mira, Press's Paige, Ops's Helm, Sentinel's
Vigil, Library's Alma), `core/dutiva-core`, both binding surfaces, every
app's settings.
**Builds on:** [ADR-0018](../archive/adr/0018-one-ai-pattern.md) (one AI pattern:
`dutiva`, `device` or `own`; the core builds every turn; safety before
any model), [ADR-0002](../archive/adr/0002-identity-and-cross-domain-memory.md)
(nothing crosses between products), AGENTS.md's architecture rules 1, 3
and 4 (the core holds the rules; the server writes verdicts; a
model-proposed memory stays a draft until the person confirms it).

## Current reading

Current rule: per-product autonomy is bounded by the person's level, action-kind ceiling and organization ceiling; deterministic core actions are distinct from model outputs. The final Careers amendment permits only the recorded server auto-apply consent, daily cap and revocation mechanism; it does not lift the general send ceiling. Press's recorded memory exception must be reconciled with ADR-0001/0002's explicit confirmation rule; no cross-product memory transfer is authorized. The general reversible-act promise does not authorize irreversible deletion, publication, external sends, financial actions or verdicts. Library's permanent deletion example needs clarification before autonomous use. Implementation proof remains as recorded in close-out.

The dated text below preserves decision history; later accepted amendments govern where they explicitly supersede earlier text.

## Context

- **The founder's direction (2026-11-26):** the apps can be agentic,
  with the person choosing how much. Some people want the assistant to
  do the legwork; some want none of it.
- **Where the apps are today.** Every assistant answers and drafts when
  asked; the decisions stay the person's. A memory a model proposes stays
  a draft until it is confirmed (AGENTS.md, rule 4). That is one level
  of autonomy, the same for everyone.
- **What "agentic" would add.** An assistant that works without being
  asked: notices what needs doing, prepares it, and, where the person
  allows it, does routine things itself.
- **What must not change.** The server writes verdicts (rule 3). Invest
  is informational tooling, not advice. A crisis turn never goes to a
  model the person chose and never to an automated path (ADR-0011,
  ADR-0015, ADR-0021, ADR-0026). Nothing joins one product's people with
  another's (ADR-0002). Every app works fully with no assistant at all.

## Decision

1. **One setting, four levels, per app.** Each product's vault keeps the
   person's level:
   - `off`: no assistant. The app works by hand, every screen included.
   - `suggest`: the assistant answers and drafts when asked. The default
     for everyone, and today's behaviour.
   - `prepare`: the assistant also works unasked and queues what it
     prepares as proposals (decision 3). Nothing changes, and nothing
     leaves the device, until the person approves.
   - `act`: routine actions the person has allowed run on their own,
     inside limits the person sets (decision 4), each logged and
     undoable. Anything outside the limits becomes a proposal.
2. **Kinds of action, and a ceiling for each.** The core names every
   action an assistant can take by kind, and each kind has a ceiling no
   setting can lift:

   | Kind | Examples | Highest level |
   |---|---|---|
   | `read` | summarize, search, explain | `act` |
   | `organize` | tag, file, group the person's own items | `act` |
   | `remind` | set or move a reminder for the person | `act` |
   | `draft` | write a document, a reply, a plan, kept on the device | `act` |
   | `record` | change a record others in the organization see | `prepare` |
   | `send` | anything that reaches another person | `prepare` |
   | `money` | a trade, a payment, a price, a cash entry | `prepare` |
   | `verdict` | a compliance finding, a legal step, a termination | `suggest` |

   A crisis turn is outside the scheme: the crisis rule answers it, as
   today, at every level.
3. **A proposal is a record, like a memory.** The core keeps each
   proposal with the action it would take, its kind, its provenance (the
   turn or scheduled run that made it, and the sources it read), what it
   touches, and when it expires. Approving it turns it into the ordinary
   change through the existing outbox, so the server checks it exactly as
   if the person had made it by hand. Declining it, or letting it expire,
   leaves nothing behind but the log line.
4. **Limits for `act`.** Per kind, the person can narrow what runs on its
   own: which collections or record types, which hours (Invest's quiet
   hours, A8.3, apply), and how many actions a day. An action at `act`
   is an approved proposal with its approval made by the rule; it keeps
   the same record and log.
5. **People can always see and stop it.** Each app shows "What
   [assistant] did" (every action, its proposal, and undo while the change
   can still be undone) and one switch, "Pause [assistant]", which drops
   the app to `suggest` until turned back on.
6. **The core enforces the level, not the screens.** The level, the
   ceilings and the limits live in `dutiva-core`; every client, the
   browser, the watch and native ones included, gets the same rules.
   No screen can run an action the core would not.
7. **Where it runs.** Work the person can do on the device runs on the
   device or with the person's own model (ADR-0018). A scheduled run that
   needs the product's server (HR's weekly sweep) runs in that product's
   project only, reads only that organization's records, and writes only
   proposals. The product's usage limits (`ai_usage_limit`) cap it.
8. **Organizations set a ceiling.** In HR, Ops, Press and Sentinel an
   organization's owner or admin chooses the highest level allowed for
   the organization, per kind; each member chooses at or below it.
9. **Choosing is easy and never pushed.** On first use the app asks once,
   with three choices ("Just let me work", "Help when I ask", "Do the
   legwork for me", which map to `off`, `suggest`, `prepare`); `act` is
   opened per kind from settings. No screen, notification or assistant
   turn nudges anyone toward a higher level, and turning it down is as
   easy as turning it up. Wellness's Mira never asks for more autonomy and
   steps back on a hard day (the day's mode).
10. **Bilingual and worded like the rest.** Every level, kind, proposal
    and log line is a `Msg`; the hedge strength is the same in English
    and French.

## What each assistant does at `prepare` (first cut)

- **HR (Ellis):** a weekly sweep that returns what needs the
  organization: a policy due for review, a change in the law that touches
  one of its documents, a probation period ending, each with its draft
  and the statute named. Filing a signed document and setting a reminder
  can run at `act`; sending anything to an employee never runs alone.
- **Careers (Claire):** watches the board for roles that match the
  profile, prepares a tailored résumé and cover letter for each, tracks
  deadlines. Applying is always the candidate's tap.
- **Invest (Tally):** checks holdings against the Charter, prepares
  answers to check-ups, flags a broken rule and drafts the trade for
  review. It never places or approves one (`money`).
- **Wellness (Mira):** prepares the Sunday letter, suggests a smaller
  habit on a low-battery week, moves a reminder. Nothing more.
- **Library:** tags, builds collections, finds duplicates, makes scans
  searchable, empties Recently deleted on its schedule: all on the device
  and reversible, so the first assistant to reach `act`.
- **Press (Paige), Ops (Helm), Sentinel (Vigil):** Paige drafts
  follow-ups; Helm proposes the next move and prepares the workflow;
  Vigil sorts findings and drafts the ticket for each. Sentinel's
  findings stay findings (`verdict` stays at `suggest`).

## Consequences

- Every assistant gains a queue of proposals and a log; the apps gain one
  settings section and one first-use question.
- A server-side scheduled run is new for the products that use one (HR
  first): it needs its own consent line in each product's privacy notice
  and fact sheet before it ships.
- The fact sheets govern what the site and the apps may say about it
  (no "autopilot", no "it handles compliance for you").

## Open questions

1. Does `act` for `record` ever make sense for an organization (an admin
   allowing, say, the Advisor to update the policy register itself)? The
   table above says no until there is a reason.
2. How long does a proposal live by default: a week, or until the
   underlying record changes?
3. Is the log kept on the device only, or synced so another device shows
   what ran?

## Build order

1. The core: the level, the kinds and their ceilings, the proposal record
   (a migration), approval through the outbox, the log. Both bindings.
2. Library at `prepare` and `act` (all on the device): tags, collections,
   duplicates.
3. The shared screens: the first-use question, the settings section,
   "What [assistant] did" and the pause switch, in every app.
4. HR's weekly sweep at `prepare`, with the organization ceiling, behind
   its privacy-notice line. (Amended 2026-11-27, below: on the device;
   the ceiling later.)
5. Careers, Invest and Sentinel at `prepare`; Wellness last, with its own
   review of what Mira may prepare.

## Amended 2026-11-27: HR's sweep runs on the device

Step 4 is built on the device, not as a server job. The core reads the
active organization's records it already keeps on the device (expiries,
policies, reviews, tasks) each time the app reads its copy (opening, every
sync), and writes only proposals, kept in the member's own vault; approving
one writes the task through the same path as the Tasks screen, queued for
the server. So nothing new runs on the server, no organization's records
are read by anything but the member's own device, and the privacy-notice
line the server run needed is not needed. The cost: it looks only when
someone opens HR, and each member sees their own suggestions.

What it prepares, all `record` (decision 2, so never alone): a renewal task
for a certification or document expiring within 30 days, a review task
for a policy marked `needs_review` or `missing` or past the organization's
`policy_review_days`, a task for a performance review whose next date is
within 14 days, and a new due date a week on for an overdue task. A change
in the law that touches a document needs the law feed on the device and
waits; so does a probation ending (no probation date is kept yet).

The organization ceiling (decision 8) is not built yet: each member
chooses their own level, and since every HR kind is capped at `prepare`,
no member can let the Advisor act alone. It needs a server column and an
admin setting, and comes with the first HR kind that may act.

## Amended 2026-11-27: Careers, Invest and Sentinel (step 5)

**Careers (historical decision, replaced by the later consent amendment).** The job-search agent's `auto_submit` (ADR-0026, decision 9)
is retired: it let the server apply on the candidate's behalf, which
decision 2 never allows for `send`. The core refuses it when saved, and a
row still saying it (set before, or by another client) goes back to
`review` on the next sync, with a note in the candidate's log. Each
package waiting is a `send` proposal: approving sends it, declining skips
it. The server's own check still accepts `auto_submit`; closing that
needs a migration on HR's project and the web portal's setting removed.

**Invest.** Tally prepares from the device's copy: reminders for the
check-up questions due and the decisions to look back on (`remind`, done
by opening them), cancelling a draft about to end (`money`), and, when
the server reads the Charter in breach on one holding above its limit, a
draft sale back to the limit (`money`). A draft is never a trade: the
holder approves it and makes it at their broker. A breach on a sleeve or
a theme is left to the holder: no single sale answers it.

**Sentinel.** Vigil prepares the renewal of an attestation (`record`) and,
only when asked, accepting a lapsing risk again or acknowledging a finding
untouched for a week (`verdict`). The server's review queue shows in the
same card, by what accepting each item changes; declining dismisses it
there. To make `verdict` reachable at all, "Look now" proposes every kind
up to its ceiling, `verdict` included; a run nobody asked for still
proposes only at `prepare`.

## Amended 2026-11-27 (later): auto-apply kept, on consent; Wellness

**Careers' auto-apply is kept, on the candidate's consent.** This replaces
the retirement above. Sending applications in the candidate's name stays
a `send`, which never runs alone on the device; the job-search agent on
the server may send them only while the candidate's consent stands. The
consent is a record, kept with the agent's settings on HR's project
(migration `candidate_auto_submit_consent`): when they agreed, which
wording (a version the core and the app share), and the daily limit they
agreed to. The server's check refuses `auto_submit` without it or above
that limit, so another client cannot turn it on unasked; the core refuses
the same. Raising the limit asks again; stopping is one tap and clears
the consent. Giving and withdrawing it are noted in the log. Packages
that wait (the candidate's `review`) stay `send` suggestions.

**Wellness (step 5).** Mira prepares from the member's own week on the
device, and approving only opens what the member finishes: this week's
Sunday letter (`draft`), a low-battery version of a habit on a week with
low-battery days (`organize`), a better time for the check-in reminder
when most of the week's check-ins came at another time (`remind`).
Nothing is sent, nothing counts against anyone, and the words keep the
field guide's rule (no "missed", no streaks).

## Amended 2026-11-27 (last): the organization's ceiling, one queue, Ops and Press, a quiet word

**The organization's ceiling (decision 8), on HR first.** An admin lowers
a kind for every member on the organization's screen; it is kept on the
organization's row on the server (`organizations.agent_ceiling`, HR
project migration 0253, checked there to name only real kinds and
levels) and synced with its other settings. On every member's device the
lowest of three holds: the person's own level, the kind's ceiling, the
organization's. A kind the organization turned off is not proposed even
when asked, what waits in it is withdrawn, and approving one is refused;
a kind kept below `act` cannot be let run alone. The settings section
says what the organization lowers. Ops, Press and Sentinel have no live
backend yet; their organizations will carry the same column when they
do.

**One queue for the assistant's own proposals in a conversation.**
What Tally or Mira offered in a conversation kept on the device (a
memory, a ticker to watch) and each change the HR Advisor proposed in a
conversation wait in the same suggestions, settled from either side.
Nothing new is proposed: the queue shows what the conversation already
offered, under the same levels (none at `off` for the Advisor's).

**Ops and Press (step 5).** Helm moves the member's own late task a week
on (`record`, undoable) and points a manager at an approval that has
waited a week (`remind`; the decision stays theirs). Paige reminds of a
planned follow-up (`remind`), marks a campaign past its end done
(`record`), and shows the review queue. Nothing is sent or published.
The testing builds run the same rules on a stand-in.

**The log stays on the device**, for now: it is the person's record of
what their assistant did there, and syncing it would put it on a server
no rule here needs it on.

**Background looks and a quiet word.** Where the app already syncs while
closed (Invest and Wellness, Android), the background sync is followed by
the same unasked look the app makes when it opens (nothing below
`prepare` or while paused). A per-app switch, off by default and only
with the background sync on, lets a notification say that a suggestion
waits, once per suggestion, never what it is (Wellness's: no count).
Neither has run on a device yet.

## Amended 2026-11-27 (evening): "Why this?", "Later", grouped suggestions

**"Why this?"** on every suggestion says, from the proposal itself, how it
came (a look the person didn't ask for, "Look now", or a conversation),
the day and how many of their records it was made from, why its kind
waits (a record others see, another person, money, a judgment) and when
it expires. No new data: a proposal now keeps its origin.

**"Later"** sets a suggestion aside for three days (at most thirty): out
of sight, not made again meanwhile, not in the log, then back with its
seven days to wait. Declining stays what it was: not suggested again.

**Grouped suggestions.** One proposal can hold several steps, shown one
by one and applied by one approval: HR proposes a new person's first
weeks (their first day prepared, the policies gone over, a 30-day
check-in, the probation review) as one; Press folds two or more of one
campaign's follow-ups into one reminder. Undo takes back the steps not
yet worked on. The group's kind is its steps' kind, so its ceiling is
theirs.

**Paige may keep the review queue's memories without asking**, at "Do
the legwork for me" with the switch (`organize`), logged. A kept memory
carries its server id in the proposal's undo record, and Undo asks
Press's server to forget it (`press-ai`'s `forget-memory`, RLS-checked as
the member's own) while it is there.

**Background looks for HR, Ops, Press, Sentinel, Careers and Library.**
They get Android projects (store IDs `ca.dutiva.hr`, `.ops`, `.press`,
`.sentinel`, `.careers`, `.library`; permanent once published) and the
same two switches as Invest and Wellness, now shared in `dutiva_notice`:
the look while closed (about hourly, synced first where the app has a
server, which waits for a network; Library has none, so it only looks,
offline too) and, with it on, the quiet word. A look with the word off
does not count as being told of, so what still waits can be fresh when it
is turned on.
A browser tab can't look while closed, so the web builds don't offer them.
Every app's Rust build for Android now shares one folder outside the
repository (`~/.dutiva/cargo-android`, or `DUTIVA_CARGO_TARGET_DIR`): one
app's took about 10 GB. Library's look and quiet word have run on an
Android 17 emulator. Invest, Wellness, HR and Careers release builds have
run there with synthetic accounts: their closed workers ran live server
reads in fresh processes; HR also proved an offline-created write reaching
the server; Wellness's and HR's quiet words posted once per new suggestion,
private and without content, and were not repeated by a second look.
Invest's and Careers' quiet words remain unposted because their fresh
accounts had no suggestion and producing one needs domain seeding. Ops's,
Press's and Sentinel's release testing builds showed the closed look
truthfully unavailable and no job scheduled; they have no backend project,
so no server-backed look of those three has run.

## Amended 2026-11-27 (night): one assistant across the apps; fewer like this; a weekly look

**One assistant, each app its own.** The names stay (the Advisor, Helm,
Paige, Vigil, Tally, Mira, Claire, Alma); every settings section now says
the same line: it is part of Dutiva, the same help working the same way in
every app, and what the person chooses and what it sees stay in that
app (ADR-0002 holds: nothing is shared between products). Every app
draws the suggestions first on its main screen, after the screen's own
opening, and the settings in its settings place, with the look while
closed beside them. Invest and Wellness now use the shared background
look too (their system task names kept). `tool/check_assistant.dart`
fails the gates and CI when an app misses a shared piece or leaves an
action the core can propose without words.

**"Fewer like this"**, in "Why this?", declines a suggestion and stops
that kind of suggestion on the device, even when asked; Settings lists
what was stopped, each with "Suggest again".

**A weekly look.** The person may pick a day: on it, the assistant looks
as "Look now" does, even at "Help when I ask", and prepares suggestions
for them to decide; nothing acts that wouldn't otherwise. The card and
"Why this?" say it came from the weekly look; with the look while closed
on, the quiet word tells them it's there.

## Amended 2026-11-27 (late): the direction is acting on their own, once approved

The founder set the direction: the assistants move toward acting on their
own wherever the person has approved it, and, in an organization, its
admin's limit allows it (decision 8). The levels already allow this for
`read`, `organize`, `remind` and `draft` at `act`.

What this changes today: no ceiling moves. `record`, `send` and `money`
stay at `prepare`, and `verdict` at `suggest`, until an amendment lifts
one kind at a time. Each such amendment says:

- the kind, and which apps' actions it covers;
- who must approve it: the person, and the organization's admin where
  there is one;
- the limits the person sets (amounts, recipients, how often);
- how an action is taken back, or, where it can't be (a message sent, a
  payment made), how the person is told before and after;
- the tests that hold it.

Open: which kinds come first. Until then, what the site and the
marketing say matches what's built: the assistants act on their own only
for the kinds and the limits the person has allowed.

## Amended 2026-11-27 (late night): one answer, one plan

**A conversation's writes are grouped.** When one answer of HR's Advisor
proposes two or more writes the member may run, the core files one
proposal, `hr.advisor_plan`, rather than one for each. Its steps are the
answer's actions in order; one approval runs them through the same
`hr_run_action` checks as a card. The run stops at the first refusal, and
the undo record keeps what ran. Undo takes back the steps that still can
be (a created task not yet touched is cancelled; a task the plan completed
returns to its earlier status). Records that are attestations or external
acts — a message logged or marked sent, a document approved or sent for
signature — stay, as a person's own undo would.

## Amended 2026-11-28: the ceiling reaches Ops, Press and Sentinel

The organization ceiling of the 2026-11-27 amendment is no longer HR's
alone. Ops, Press and Sentinel carry the same `agent_ceiling` object on
their organization rows (migration 0007 in each backend repository,
committed there but not applied by the client); the core reads it with
the organization record, and an owner or admin sets it from the app's
organization settings. Ops lists Helm's `record` and `remind`; Press
lists Paige's `remind`, `record` and `organize`; Sentinel lists Vigil's
`record`, `organize` and `verdict`. The same rule holds everywhere: the
lowest of the person's choice, the kind's own ceiling and the
organization's applies, a kind turned off is not proposed even when
asked, what waited in it is withdrawn, and nothing the organization
keeps below `act` may run alone.

## Amended 2026-11-27 (late night): the same two switches on iOS

HR, Ops, Press, Sentinel, Careers and Library now have iOS projects, and
all eight apps use the same two switches there. `dutiva_notice` treats
iOS as a background-look platform; the workmanager plugin's
BGTaskScheduler path submits each app's existing identifier as a
`BGAppRefreshTask`, with the next hour as its earliest-begin hint. iOS
still chooses when the task runs. The quiet word is a passive,
badgeless, soundless notification and still says only that something
waits.

The UIScene lifecycle makes each app's AppDelegate re-register the
persisted launch handlers before `application(_:didFinishLaunchingWithOptions:)`
returns, as workmanager_apple requires. The Rust bridge's Apple static
library now carries SQLCipher's objects (`static:+bundle`); without that
the iOS linker saw SQLite's API as undefined. `dutiva_device_ai` builds
in Swift 5 language mode because Flutter's platform-channel types are
not yet Swift-6 concurrency-safe.

Every app's debug iOS device build passed without code signing. Library's
normally signed simulator build opened its encrypted store; the unsigned
simulator build could not use the keychain. No closed BGTaskScheduler run,
notification-permission flow, physical device, TestFlight build or App Store
signing has been verified.

## Amended 2026-12-03: implementation close-out

The platform feature work above is built. The remaining gaps are external
rollout or proof, not more core rules:

- Ops, Press and Sentinel have live backend projects with their
  `agent_ceiling` migrations applied; their server-backed closed looks
  still need an end-to-end signed-in device run.
- Careers' candidate portal is the native web app; its consent surface,
  the server-side refusal and the shared consent wording are built. There
  is no separate React portal surface left to wire.
- Android closed looks were exercised on an emulator for Invest,
  Wellness, HR, Careers and Library. Invest's and Careers' quiet words
  still need seeded domain data before they can be observed; physical
  hardware remains unchecked.
- iOS builds compile, and Library opened its encrypted store in a signed
  simulator build, but no closed BGTaskScheduler run, notification
  permission flow, physical device, TestFlight build or App Store signing
  has been verified.
- Press's live `forget-memory` path was proved with a seeded memory on
  2026-11-28; a production member flow still waits for a signed-in device
  run.

Until those are closed, the product rule stays narrower than the direction:
assistants act on their own only for the kinds and limits the person and,
in an organization, its admin have allowed.
