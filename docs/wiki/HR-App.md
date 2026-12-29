# HR app

[Lire le survol en français (à réviser)](../fr/HR-App.md)

## Overview

**Dutiva Personnel** is the [current product name](../brand/product-names.md). The implementation reference below retains the earlier name, HR, used by the code and existing app strings.

**Purpose.** Personnel helps organizations manage people and workplace responsibilities.

**What you can do.** The built workspace includes people, cases, tasks, policies, documents, hiring and statutory estimates, with Ellis as an assistant. See [what it shows](#what-it-shows).

**Your information and choices.** Access depends on the person’s role. Ellis may prepare shared-record changes, but they wait for approval; there is no switch that lets those suggestions run on their own. See [people and cases](#what-it-shows) and [Ellis’s suggestions](#elliss-suggestions).

**Availability and limits.** The app requires its own configured server. The older React repository is retired; missing public functions and parity checks must be resolved within this repository before a new production cutover. Public signing is a separate path for invited signers, not general access to the organization’s records. See [remaining work](#not-yet) and [build and test modes](Testing.md#build-and-test-modes).

For shared information boundaries, see [Privacy and security](../README.md#privacy-and-security). For other shared topics, return to [Understanding Dutiva](../README.md). For deeper product rules, see [the detailed product reference](Core-HR.md).

## More technical details

## Contents

- [Overview](#overview)
- [More technical details](#more-technical-details)
- [Scan structure](#scan-structure)
- [What it shows](#what-it-shows)
- [Ellis's suggestions](#elliss-suggestions)
- [The look](#the-look)
- [Files](#files)
- [Strings](#strings)
- [Not yet](#not-yet)
- [Android and iOS](#android-and-ios)

Back to [Home](Home.md). Dutiva HR's Flutter app (`apps/hr`, package
`dutiva_hr`), the native HR product of
[ADR-0051](../adr/0051-hr-careers.md): phone first, a
rail on wide windows, and the same app installed from the browser
([ADR-0043](../adr/0043-platform-public-surface.md)). It is being built to the whole
HR workspace ([ADR-0051](../adr/0051-hr-careers.md)), at full
parity before release; the retired React repository is not a fallback. Built so far:
sign-in, the organization door, People, Cases and their notes over the
core's `hr_work`; tasks, policies, compliance (the score, findings,
obligations) and notifications over `hr_compliance`; Ellis over
`hr_advisor` ([ADR-0051](../adr/0051-hr-careers.md)); documents
and signing over `hr_documents`; workflows and knowledge over
`hr_flows`; a person's notes, leaves, onboarding, reviews, expiries and
pay, hiring, wellbeing and the message log over `hr_more`; and the
statutory estimates.

## Scan structure

Every tab answers "what needs me right now?" in its first screenful (the
founder's neurodivergent-friendly organization, 2026-12-10). `lib/sections.dart`
holds the one pattern everywhere: `SectionLabel` names a chunk,
`Disclosure` opens and closes a section with its count in the header
(closed content is not in the widget tree at all), and `CappedList` shows
at most three rows behind a counted "Show all N". Attention groups start
open; finished, healthy, earlier and reference groups start closed. This
applies to Home's reference counts, Ellis's conversations, People and
Cases, case notes, Tasks, Policies, findings, obligations, notifications,
Calendar deadlines, Documents and template categories, stored exports and
document history, Applications, Analytics rows, workflow runs and
catalogues, Knowledge, schema-driven records, memory facts, team lists,
and the model choices found for a member-owned endpoint.

## What it shows

- **Sign-in with an emailed code**, as every Dutiva app, then **the
  door**: a member in no organization names one and starts with an
  empty workspace (self-serve, `create_organization`); a full platform
  puts them on the waitlist, said plainly. A build with no server set
  says so; there is no demo to fall back on. Open in another window or
  tab, the browser says so and offers Use it here, which takes the copy
  over (`takeOverVault`), as Invest does.
- **People and Cases from the core's copy.** The lists read the
  device's encrypted copy, so the app opens offline. Active people and
  open cases come first in bounded groups; former people and resolved
  cases start closed with counts. Owners and admins
  add and edit people (a manager picked from the team, never someone
  who reports to them; the core's list), open cases and write notes; every other role
  reads, and is told why. A case's note composer sits before its newest
  three notes, the rest behind the counted choice. Each record says when it is waiting to sync,
  or the server's refusal. A case's page carries the gold care edge and
  a reminder to write what the person would be comfortable reading.
- **Home** puts what needs the member first under **Needs you**: overdue
  or due tasks (the gold edge when any is overdue), Ellis's question and
  proposals, and the notifications bell with its unread count. When none
  waits it says so. The score shows once there is one; open-case and
  people counts are reference, closed in one counted disclosure while the
  workspace is healthy. Getting set up stays beside it only while its
  record-keeping milestones are incomplete. A quiet banner says when the
  last sync could not finish (offline, session ended), with Try again.
- **Tasks** (All areas, Your workspace): add, edit, tick done; any
  workspace member writes them (never a viewer or consultant). Open work is grouped overdue first, then current;
  finished work starts closed, each bounded at three. **Policies**:
  owners and admins add and mark them for review; ones needing review
  start open ahead of current ones. **Compliance**: HR's score from the
  core with its four parts, "a working signal, not a certification", held
  at 69 while a critical finding is open; the months the server recorded
  sit closed as reference; findings (any workspace member, never a viewer or consultant) and obligations (owners
  and admins) put what needs attention first and finished work behind a
  closed counted section. **Notifications**: unread first, read behind a
  closed counted section, in the member's language, read by tapping, all
  at once from the bar (online).

- **Five destinations**, from the prototype's bottom bar: Home, Ellis,
  People, Cases and All areas. A Material navigation bar on phones, the
  Cupertino tab bar on iOS, a navigation rail from 840 px; each tab keeps
  its own stack, and tapping the current tab returns to its first screen.
- **On a computer** (the desktop audit, 2026-11-30): every page has an
  address and a tab title (`/app/people/<id>`, "Ada Lovelace · People ·
  Dutiva HR"; `lib/hr_places.dart`), so Back, Forward, a bookmark and a
  link reach it. The rail carries HR's mark and the organization at the
  top, Settings at the bottom, and names its places beside their icons
  from 1280 px. From 1200 px a person, a case or a conversation with Ellis
  opens beside its list; Home sets what waits beside Getting set up; All
  areas is a grid; Analytics' cards sit in even rows; long forms take two
  columns with Save in view. Ctrl+K finds a place, an area, a person, a
  case or a template; Escape goes back; dates are typed (`YYYY-MM-DD`) or
  picked; the lock is worded for a computer and says first what the
  browser will ask. `test/desktop_test.dart` checks it at laptop and
  phone sizes ([On a computer](Design-System.md#on-a-computer)).
- **An empty workspace, on purpose.** Home, People and Cases say there
  is nothing yet. No sample person, case or number is in the app, in any
  build (ADR-0051); a demo lives only on a separate test or
  landing site.
- **Ellis** (ADR-0051): new conversations and the earlier ones
  (the server's, and those kept on this device, marked so), a
  conversation with the server's jurisdiction, legal basis and notices
  under each reply, and the standing disclaimer. **Proposed actions**:
  when Dutiva proposes a change (a task, the message log, a document's
  approval or signing), a card under the reply says what it would do;
  nothing runs until the member confirms. A write carries the server's
  one-use proposal identity; `advisor-agent-action` rereads membership,
  role, module scope, consultant expiry, organization ceiling, exact
  target, payload and expiry before writing through the member's own RLS,
  with no offline or local fallback. A role the server will not allow is
  told so. Cards are not kept with the conversation. **Files**: up to four
  images or documents (PDF, Word, Excel, text) picked with the system's
  picker go with a message, read on the device by the core; a
  conversation keeps only their names. Images go to Dutiva only; a
  model on this device or the member's own reads the documents' text. A crisis message shows
  HR's fixed reply and the 988 card (911 first when someone else is in
  danger) and goes nowhere. **Where Ellis thinks**: Dutiva, this
  device (the platform's model, or Gemma downloaded on the member's say
  with its size shown first) or their own model ("Find it for me", the
  address, key and model under Advanced; a cloud provider is named as
  one). On this device the app runs the model between the core's turn
  and the core's filing of the reply, its words showing as they come.
  "Dutiva" shows off while Dutiva's cloud AI is.
- **Ellis's conversations** (the Advisor audit, 2026-11-30; the assistant
  was Hart from then until renamed Ellis on 2026-12-06; old `/hart` and
  `/advisor` links still land). Each has an address (`/ellis/<id>`,
  `/ellis/new`; `/ellis/device` and `/ellis/estimates` for the two pages
  under it). A conversation opens at
  its newest message, and a new reply shows from its start. Every reply
  keeps what it showed when it came (jurisdiction, legal basis, notes,
  "have it reviewed"), copies as plain text, and, the newest one having
  stopped before it was finished, says so with **Continue**. The list
  gives each conversation's day and a menu to **rename** (on this
  device, 80 characters at most; empty gives back its first question)
  or **delete** it (asked first; a server conversation is deleted there
  first, online). The newest three show first; the rest wait behind the
  counted choice, and past ten a box finds one. An empty conversation
  offers what to ask from the workspace (an overdue task, the policies
  an employer this size needs, notice in its province); a starter fills
  the box, the person sends it. On a computer the conversation sits
  beside the list with its own title, menu and close, Enter sends and
  Shift+Enter adds a line (a phone's return key adds a line), and an
  answer is as wide as the pane allows, up to a comfortable line.
- **Documents** (All areas): the organization's documents, grouped with
  unfinished work first and signed or archived copies closed behind a
  count, and the template library by category, each
  category capped at three until asked. Every template says whether it
  is required, applies or sits below a threshold for this organization.
  A template's questions under their sections, with the document drawn
  beside them on a wide window (folded under them on a phone) as they
  are answered: a field not yet answered shows by name. Owners and
  admins create the document (its first version frozen by the core),
  approve it, send it for signature (signers in order, each emailed a
  private link, no account needed; online), take it back, or archive it.
  A document's page draws its frozen content, its signers and its
  history; stored exports and the history are closed reference sections,
  each capped. Once signed, owners and admins download it as a PDF (the
  core's, every page marked with who exported it and an export ID; a
  copy kept for the organization, opened again from Stored exports), and
  anyone may download the completion record. Anyone who may read
  documents exports a copy of any document, signed or not, as Word or
  PDF (the current version as text, watermarked the same way, not
  stored), as the web's document studio does. Too many exports in a short
  time are refused, as on the web.
- **Calendar** (All areas): the due dates of open cases and tasks, a
  month at a time; a grid on a wide window, the month's list everywhere,
  overdue first and then current, each capped at three.
- **Workflows** (All areas): the calculators and the guided decisions,
  and the runs on this device. Runs, calculators and guides are capped
  at three until asked. A run asks one thing at a time (a choice,
  a task, a number), shows what to watch, can go back, and ends with
  what to do: a calculator's figures (an amount as money), a scored
  run's band, and the templates that make it official, opened in
  Documents. Runs never leave the device.
- **Knowledge** (All areas): the reference guides (lists, "instead of
  this, say that", notes by jurisdiction, related workflows), the short
  articles, and the law changes Dutiva noticed, a machine's summary
  marked as one, with the source a tap away. Each shelf is capped at
  three until asked.
- **The rest of the records**, one list and one form drawn from the
  core's schema for each kind: on a person's page, their notes (kept as
  written), leaves, onboarding steps, reviews, certifications and pay;
  in All areas, Hiring (postings and candidates), Wellbeing, the Message
  log and Compensation (everyone's pay, as money, with each person's
  name). Every schema-driven list is capped at three until asked. The
  core checks every save; a required field it misses is
  asked for. Readers see, and are told why they cannot change.
- **Applications** (Hiring): what candidates sent through the careers
  portal to the organization's postings (ADR-0051), newest
  first; open applications come first capped at three, hired, rejected
  and withdrawn ones closed behind their count. One opens to the
  applicant, the posting, the server's match score (a working signal; a
  person decides), the cover letter, the résumé as sent and the server's
  suggestions. An owner or admin moves its status among the employer's
  (never `withdrawn`, the candidate's); a withdrawn one says so and
  offers no change; a reader reads and is told why.
- **Settings** (All areas, under the organization): the organization's
  profile, where it has people, the language its documents are in, the
  areas it uses (one turned off is hidden for everyone; its records
  stay), and its review and reminder days. Owners and admins also see
  **Team and access** (online: invite by email with a role, withdraw an
  invitation, change a role, a consultant's areas and end date, remove
  someone; members and invitations are capped at three until asked;
  your own access is not yours to change here, and only an
  owner touches an owner) and **Plan and billing** (the current plan;
  choosing one or managing billing opens Stripe in the browser).
- **Leave the organization** (Settings, every member): asked first; the
  only owner names another owner or deletes the organization instead.
- **Delete my account** (Settings, every member): warned first; online,
  the server deletes the personal HR/Careers account, candidate profile,
  memberships, personal rows and uid-prefixed files, then this device is
  signed out and wiped. Organization-owned records stay with their
  organizations. It is refused while the member is the last active owner
  of an open organization.
- **This device's choices** (All areas, Settings): language and theme,
  kept between visits, and **the app lock** (Face ID, a fingerprint or
  the passcode; a passkey in the browser), asked for on launch and on
  every return, where the device can verify the member. A device that
  can no longer unlock offers signing out instead. **AI models**, for
  Dutiva staff only: where Ellis runs on Dutiva for every organization
  (its routes and providers), as the web's Settings has it. **Delete the
  organization**, for its owner: closed at once to every member, deleted
  for good after 30 days unless kept (from the door or Settings); refused
  while a paid plan is live or a record is under legal hold. Its owners
  and admins are emailed when it is asked, kept and deleted (the server's
  doing). **Sensory and
  access**, every app's six (`dutiva_access`): low stimulation (no
  ripple on a tap, no shadow), reduce motion, larger text, reading-friendly
  type, hide counts (Home says it in words, the bell shows a dot) and
  focus (Home keeps to the tasks that are due).
- **Ellis's statutory estimates**, on their own page from the
  Ellis's tab, from the core's `hr` module
  ([Core](Core.md)): Ontario's termination pay in lieu of notice (ESA
  s. 57 bands and the salary over 52) and one week's overtime (ESA
  s. 22(1)). Québec and Federal show their statute's name and a hedge,
  never a figure. Every result carries "Estimate — verify", and the
  page carries the standing disclaimer.
- **All areas**: the prototype's areas, grouped as it groups them; each
  opens its screen.
- **Analytics**: the web's HR cards, every figure the core's
  (`hr_analytics`): the score and its six months, needs attention, headcount
  by jurisdiction, open cases by age, certifications and document expiries
  in their buckets, probations ending, who is on leave, headcount and
  turnover. One column on a phone, two on a wide window; a bar's figure is
  also written out. Every row list is capped at three until asked. Each
  row opens its record.
  Below them, the organization (switching between the member's
  organizations, Sync now, Sign out, which erases the device's copy),
  the language and theme, and the crisis line: 988, in fixed words, with
  "Dutiva HR does not screen, assess or diagnose anyone."

## Ellis's suggestions

[ADR-0047](../adr/0047-ai-speech-autonomy.md); `assistant.dart`, the shared screens of `dutiva_assistant`, the
core's `agent.rs` (see [Core](Core-Assistant-Autonomy.md#the-assistants-autonomy)). Once the
workspace has a person or a case, Home asks once how much Ellis
should do (not in focus, which keeps Home to what is due). At "Do the
legwork for me" the core looks each time the device's copy is read
(opening, every sync): certifications and documents expiring within 30
days, policies due for review, performance reviews within 14 days and
overdue tasks. Each suggestion, a task or a new due date the whole team
will see, waits on Home with "Do it" and "No, thanks"; there is no switch
to let any of them run alone. All areas, under the organization, holds the
level, what Ellis looks at, "Pause Ellis", "Look now" and "What
Ellis did" with Undo (a task made and not yet touched is cancelled, a
moved date put back). Each member chooses for themselves, under the
organization's ceiling: on the organization's screen an admin sets how far
Ellis may go for everyone ("Changing records": as each person
chooses, only when asked, or off), saved with the organization's settings;
each member's section then says what the organization lowers, and the
lower of the two holds. A change Ellis proposes in a conversation
also waits here (`hr.advisor_action`), done from either its card or the
suggestions; declining asks the server to withdraw the one-use proposal
first, and the local refusal stands only when withdrawal is confirmed. If
the server is unreachable or says the row is no longer pending, the
proposal stays pending for recovery instead of hiding an uncertain
execution as declined. When one answer proposes two or more writes
the member may run, they wait as one `hr.advisor_plan`: its steps are
listed together, one approval runs them in order through the server, the
run stops at the first refusal, and Undo takes back the steps that still
can be (a created task not yet touched, a completed task returned to its
earlier status). A person
starting soon gets their first weeks as one
suggestion: each task listed under it, all written by one "Do it". Every
suggestion has "Why this?" (how it came, from what, why it waits, when it
goes) and "Later" (back in three days).

## The look

`hrTheme` (`package:dutiva_design/hr.dart`): the one palette every app
shares ([ADR-0044](../adr/0044-experience-accessibility.md)), the top bar
on the cream page, and Lora for page and card titles, HR's one face of
its own. A care moment (a decision about a person) takes the shared
gold edge. Money goes through `formatMoney` and `dataStyle`.

## Files

| File | What it holds |
|---|---|
| `lib/main.dart` | Boot: edge to edge, Lora's licence, the core's library, HR's encrypted copy (`DutivaCore.openHr`, its key `dutiva.hr.db_key.v1` in the secure store, `hr.db`; in the browser `openWebCore`), the `Workspace` listening for connectivity's return, `HrApp`. `SUPABASE_URL` and `SUPABASE_ANON_KEY` come from `--dart-define`. |
| `lib/web_core.dart` | The core in the browser: `openWebVault` (`dutiva_web`) with the vault named `hr`. |
| `lib/app.dart` | `HrApp` (themes, locales, the system bars, foreground and fifteen-minute syncs, and the stage: sign-in, the door, the shell; or, for a signing link, the signing page), `Prefs` (language, theme and the lock, kept in the platform's plain preferences, `hr.*`, read before the first frame; a signing link's language wins), the lock over the whole navigator once signed in (never over the signing page), and `NotConfigured`. |
| `lib/app_lock.dart`, `lib/web_lock*.dart` | The app lock: Face ID, a fingerprint or the device's passcode on launch and on every return from the background (`local_auth`), a passkey on the device's own authenticator in the browser (`web/passkey_lock.js`). Wellness's lock in HR's look: it covers sheets and dialogs too, leaves the app under it untouched, and offers signing out (asked first) on a device that can no longer unlock. The switch is in Settings, shown only where the device can verify the member, and turning it on asks once. |
| `lib/signing.dart` | `SigningPage`, the public signing page a counterparty opens from their invitation (`/sign/<token>`, `/fr/sign/<token>` in the web build, read by `signingLink` and kept as the page's reloadable address by `signingPlace`): the document, whose turn it is (looked at again every 15 seconds while someone earlier has it), the name and the mark drawn or typed (`SignaturePad`), the consent, sign or decline. `renderSignature` draws the mark as a PNG, dark ink, whatever the theme. No account: the core's `hr_sign`. |
| `lib/core_port.dart` | `CorePort`, the app's whole view of the core (the estimates, sign-in, the door, memberships, people, cases, notes, sync), `Jurisdiction`, and `BridgeCore`, the real one. |
| `lib/workspace.dart` | `Workspace`, the app's state over the core: the stage, the active membership, people and cases from the device's copy, a coalesced sync that turns offline or a lost session into a quiet notice, explicit conflict resolution through the core, and `ruleMessage` (the core's `InvalidHr` codes in words). |
| `lib/sign_in.dart` | `SignInScreen` (email, then the code) and `OrganizationDoor` (name, legal name, the waitlist). |
| `lib/advisor.dart` | `AdvisorScreen` (the tab), `ConversationScreen`, `CrisisCard`, `EstimatesScreen`, the files attached to a message (`pickAdvisorFiles` through `file_selector`, swapped in tests by `advisorFilePicker`; chips to remove; `attachFailure`), and `askAdvisor` (where Ellis thinks: the core's send, or the core's turn, a device engine, the core's answer). |
| `lib/actions.dart` | `ActionCard`: one action Ellis proposed under its reply (what it is, reads or writes, the summary, its details), confirmed or declined; a role that may not run it is told so with no confirm. A write runs through the server's one-use proposal endpoint, never a local or offline fallback. Then what it did, or why the core/server refused (`actionFailure`, `actionOutcome`). Never kept. |
| `lib/models.dart` | `ModelsScreen`, where Ellis runs on Dutiva (Dutiva staff only, the link in Settings shown once the server says so): the routes (each pointed at a provider and model, with what it accepts), the providers (tested from this device, turned on or off), and registering one. Each change's words show under its own button. |
| `lib/close.dart` | `CloseOrganizationScreen`, an organization's own deletion (its owner only, the link in Settings): what happens (closed at once, purged after 30 days, payment records kept by the processor, each person's sign-in theirs), the export first, the name typed to confirm, the server's refusals (a live paid plan, with Plan and billing a tap away; a legal hold). `LeaveLink`, in Settings for every member: leaving, asked first in an adaptive dialog; the only owner is told to name another owner or delete the organization. `ClosingOrganizations`, on the door and in Settings: each organization this owner closed, the day it goes, and Keep. `DeleteAccountLink`: the member's own account deletion, confirmed first; the last active owner of an open organization is told to transfer ownership or close it first. |
| `lib/calendar.dart` | `CalendarScreen` (All areas, Workspace): the core's deadlines a month at a time, previous and next and back to this month; a Sunday-first grid on a wide window (each day's first two items and a count, the kind as a dot, today ringed), the month's list everywhere (one past its day said overdue, as the Tasks list says it), each opening its case or task. |
| `lib/advisor_settings.dart` | `AdvisorSettings`: "Where Ellis thinks". |
| `lib/device_model.dart` | `DeviceEngine` (the platform's model, Gemma) and `DeviceModels` (status, download, remove) over `dutiva_device_ai`, as Invest's. |
| `lib/documents.dart` | `DocumentsScreen` (documents and the library), `GenerateScreen` (questions and the live preview), `DocumentScreen` (approve, send, take back, archive; once signed, the PDF, the completion record and the stored copies), `DocPaper` (draws the core's blocks), and the signers sheet. |
| `lib/flows.dart` | `WorkflowsScreen`, `FlowRunScreen` (a run, step by step, and its ending), `KnowledgeScreen` and `GuideScreen`. |
| `lib/more_records.dart` | `RecordsScreen` and `RecordForm` (any schema-driven kind, labels from `HrFields`), `HiringScreen`, and `PersonRecords` (the links on a person's page). |
| `lib/settings.dart` | `SettingsLinks`, `OrganizationScreen`, `TeamScreen` (with the invite and member sheets) and `BillingScreen`. |
| `lib/analytics.dart` | `AnalyticsScreen`: the cards over `hr_analytics`, for the device's local day. |
| `lib/applications.dart` | `ApplicationsScreen` (the inbox) and `ApplicationScreen` (one application, its status moved through the core), from Hiring. |
| `lib/assessment.dart` | `AssessmentScreen`: a candidate's evidence screening, work sample, interview and authenticity scores in four tabs, read only, from a candidate's record for owners and admins. |
| `lib/care.dart` | `ExportScreen` (the core's one JSON file through the share sheet, a download in the browser), `HelpScreen` (a request to Dutiva, its reference back; online only) and `MemoryScreen` (what Ellis keeps, for the organization or one person: inferred facts first and open, confirmed facts closed behind their count; confirm an inferred fact, correct, forget; a fact under legal hold stays). |
| `lib/compliance.dart` | Tasks (`TasksScreen`, `TaskForm`), policies (`PoliciesScreen`, `PolicyForm`), compliance (`ComplianceScreen`, `ScoreCard`, `FindingForm`, `ObligationForm`) and `NotificationsScreen`; `overdueTasks` and `tasksDueThisWeek` for Home. |
| `lib/records.dart` | People (`PeopleScreen`, `PersonForm`) and cases (`CasesScreen`, `CaseForm`, `CaseScreen` with its notes); `SyncLine` (including explicit server-copy or device-copy conflict resolution), `DateField`, `ChoiceField`. |
| `lib/shell.dart` | The five destinations, a bar or a rail, each tab with its own stack. |
| `lib/screens.dart` | `HrPage`, `HrCard`, `Quiet`, `SyncNotice`, Home, Ellis's page and All areas. |
| `lib/sections.dart` | The scan structure every tab shares (the founder's neurodivergent-friendly organization, 2026-12-10): `SectionLabel`, `Disclosure` with counted headers, and `CappedList` bounded at three. |
| `lib/assistant.dart` | Ellis's suggestions in HR's words (`hrProposalWords`, `hrLook`) for the shared screens of `dutiva_assistant`. |
| `lib/estimates.dart` | The two estimate cards: the jurisdiction, the fields, the answer or the hedge. |
| `lib/adaptive.dart` | `isCupertino` and `Feel` (haptics), as Invest's. |
| `web/` | The installable web app: manifest, page, offline shell (`sw.js`), the vault's page side (`vault_store.js`, shared), HR's own mark as its icons. No share target: HR never receives a carried memory (ADR-0046); `tool/check_pwa.dart` checks that it has none. The app lock's passkey (`passkey_lock.js`, the same as Invest's and Wellness's). |
| `test/fake_core.dart`, `test/app_test.dart` | The fake core (records pending until a sync, the core's refusal codes, roles) and 140 tests, five for Ellis's suggestions (asked once and answered off; at prepare an overdue task moved only once approved; declined in French; settings with no act switch and Undo in the log, laptop and dark; Look now at suggest while paused), four for sensory and access (`test/access_test.dart`: hide counts turned on and kept, Home in words; focus in French and dark; larger text, reduce motion and reading type at the root; low stimulation), and six for the lock (`test/app_lock_test.dart`: turned on asking once and covering on return, locked at launch with signing out asked first, French and dark, no switch where the device cannot verify, never over the signing page, language and theme kept and read back): sign-in, the door and the waitlist, people, cases and notes, the calendar (a month on a laptop, the next and back, a task opened; a past deadline said overdue; a phone's list alone in French and dark), leaving (asked first, cancelled, then gone to the door; the only owner told how, in French), a copy of any document as Word and PDF by a reader (French, the guard's refusal), an organization deleted by its owner (refused for a wrong name and a live paid plan, then closed to the door and kept; never offered to an admin; offline in French, laptop, dark), where Ellis runs (never shown to an owner who is not staff; staff register a provider, refused over plain http, and point the route at it; French, laptop, dark), a manager picked (French, dark) with one who reports never offered, a reading role, offline, sign-out, tasks, policies by role, explicit server-copy, device-copy and cancelled resolution for a conflicted task (English, and French on a laptop), the score, notifications, Ellis on Dutiva and on the device, files sent alone with one removed and the rest dropped on leaving, a file too large and a model that cannot see images (laptop, French, dark), a proposed action confirmed, declined (laptop, French, dark), a read and a refusal, one the role may not run, a crisis message, where it thinks, a document from the library to signature, a reader in the library, a calculator run to its template, knowledge and the law feed, a leave from a person's page, a note kept as written, pay for a reader, the organization's areas, the team, billing offline, a reader's settings, the export, help offline then sent, memory confirmed and a held fact kept, analytics with nothing yet, every card in both languages at both sizes, an overdue task opened from it, a role without it, a candidate's assessment read tab by tab with nothing to change in both languages, a reader with none to open, an application read and its status moved (never to withdrawn) with a withdrawn one fixed in both languages, the inbox empty in French and dark, a reader who cannot move one, a signed document exported as a PDF with its copy opened again and the guard's refusal, a reader with the record and no PDF, the public signing page (a typed signature with no account, a later signer who waits their turn then draws in French and dark, a bad link, the server's limit and a decline, a signing link read from its path and kept reloadable, no empty parentheses where an earlier signer has no email, the real PNG renderer), the estimates; phone and laptop, English and French, light and dark, iOS. |

## Strings

`package:dutiva_l10n/hr.dart`: `HrCommon` (the shell, the areas, the
notices), `HrEstimates`, `HrAccess` (sign-in, the door, sync and the
core's rules), `HrRecords` (people and cases), `HrCompliance` (tasks,
policies, compliance, notifications), `HrAdvisor`, `HrDocuments`, `HrFlows`, `HrFields` (the schema-driven records' labels, keyed by kind and field), `HrSettings`, `HrCare`, `HrStats` (analytics), `HrHiring` (a candidate's assessment), `HrSigning` (the public signing page), `HrActions` (Ellis's proposed actions) and `HrAgent` (Ellis's suggestions; the levels and the log are the shared `AgentText`). The disclaimer, the estimate's hedge, the
statute names and several area names are ported with the HR web app's
authored French; the rest is `[FR self-authored]`, and all of it is on
the French review list (`tool/fr_review.dart`).

## Not yet

Everything else in ADR-0051, in its build order: the web's on-device browser models (captioning, transcribing; never Ellis), not brought over; the
web's own screen for an organization's deletion (the server path is the native app's); seen on a device and the web build served (its host must send `/sign/*` and `/fr/sign/*` to the app's page, as the web's does; the invitation emails link there).

## Android and iOS

Android store ID: `ca.dutiva.hr`. Product mark: maple leaf
(`tool/brand_icons.py hr`). See [shared native packaging](Architecture.md#shared-native-packaging)
for the common build, signing, backup, icon and launch-screen rules. See [shared background sync and suggestions](Sync.md#background-sync-and-suggestions)
for the settings and privacy rules. Product-specific evidence follows. Checked on an Android 17 emulator with a synthetic organization:
the closed worker completed live sync, an offline-created task reached the
server, and the quiet word was low-importance, private and not repeated by a
second look.
