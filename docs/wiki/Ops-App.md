# Ops app

[Lire le survol en français (à réviser)](../fr/Ops-App.md)

## Overview

**Dutiva Gestion** is the [current product name](../brand/product-names.md). The implementation reference below retains the earlier name, Ops, used by the code and existing app strings.

**Purpose.** Gestion helps organizations manage their work and records.

**What you can do.** See and change work, governance and financial records according to your permissions. Gestion records work; it does not send, file or sign anything on your behalf. See [what it shows](#what-it-shows).

**Your information and choices.** Ops has its own backend. Helm is the assistant; see [Helm’s suggestions](#helms-suggestions-on-the-device).

**Availability and limits.** A build without its server settings shows a configuration error. Tests can use a simulated core. See [build and test modes](Testing.md#build-and-test-modes), [tests](#tests) and [native verification](#android-and-ios) for the scope of evidence.

For shared information boundaries, see [Privacy and security](../README.md#privacy-and-security). For other shared topics, return to [Understanding Dutiva](../README.md). For deeper product rules, see [the detailed product reference](Core-Ops.md).

## More technical details

## Contents

- [Overview](#overview)
- [More technical details](#more-technical-details)
- [The pattern](#the-pattern)
- [Helm](#helm)
- [Helm's suggestions on the device](#helms-suggestions-on-the-device)
- [What it shows](#what-it-shows)
- [Web](#web)
- [Tests](#tests)
- [Android and iOS](#android-and-ios)

Back to [Home](Home.md). Dutiva Ops's Flutter app (`apps/ops`, package
`dutiva_ops`), the native Ops product of
[ADR-0053](../adr/0053-ops.md): phone first, a rail on wide
windows, and the same app installed from the browser
([ADR-0043](../adr/0043-platform-public-surface.md)). Self-serve for any organization.
It reads and writes the organization's records through the core's
`ops_workspace` feature ([Core](Core-Ops.md#ops)); every rule is the core's,
reach included, and the app shows its refusal codes in words
(`OpsRules.codes`, in `package:dutiva_l10n/ops.dart`).

Its backend (its own Supabase project) lives in `backends/ops`. The app requires its server settings to open. Without them it shows a configuration error; the in-memory fake is injected by tests (`apps/ops/test/fake_core.dart`), not a fallback for an ordinary build. See [build and test modes](Testing.md#build-and-test-modes).
Helm, the assistant, opens from a button at the top of every page.

## The pattern

Built as Press is ([Press app](Press-App.md)): `core_port.dart`
(`CorePort` and `BridgeCore`, one method per core call), `workspace.dart`
(the `Stage`, the lists as the core last gave them, `load`, coalesced `sync`,
`changed`), `ui.dart` (the building blocks), `app.dart` (with the shared connectivity/foreground/periodic sync triggers), `main.dart` and
`web_core.dart` (the vault `ops`). In the browser an emailed sign-in link's fragment is read before the router rewrites the address, handed to the core once (`accept_link`) when nobody is signed in, then removed from the address bar; a refusal is shown on the sign-in card. What Ops adds:

- **One record form** (`OpsForm`): the fields, Save for a member who
  writes the record's kind, Delete for one who deletes it (asked first;
  the core's reason in a snackbar), the refusal under the form, then
  what the record offers once it exists: its own acts, **Ask for
  approval** (for the core's fifteen approval subjects, to a member who
  writes Work) and **the documents linked to it** (`ops_documents_for`,
  to a member who reads Records). A member who only reads sees the
  fields as they are, with no button to change them. A final record
  (a draft recorded sent, a filing recorded filed, a task done or
  cancelled, an archived plan, a cancelled call) says why it no longer
  changes.
- **Reach and the rules' lists from the core**: `Workspace.reads` and
  `writes` read the membership's `modules_read` and `modules_written`;
  `readsKind`, `writesKind` and `deletesKind` read each kind's `reach`
  from `ops_record_kinds`, which also says which tables a document links
  to (`Workspace.linkable`) and which an approval names. What a person
  calls a record (a link's target, an approval's subject, a picker's
  rows) is the core's `ops_records_of`, kept per table as
  `Workspace.refs`. The app keeps no list of its own. A destination the
  member doesn't read has no tab, an add button shows only where they
  write, Delete only where they delete.
- **Lifecycles as pills** (`Moves`): a stage, a status, a document's
  state; the core refuses a move its rules don't allow
  (`terminal_stage`, `bad_status`, `no_version`).
- **Money** is the core's exact decimal text with its currency, shown
  with `formatMoney`; the balances (`ops_account_balances`, every
  account in one call, as `Workspace.balances`) and a commitment's
  received sum (`called`) are the core's, never added up in the app. Amounts are typed as the person writes them (`1500,50`
  in French); the core reads them exactly.

## Helm

Helm (ADR-0053; [ADR-0047](../adr/0047-ai-speech-autonomy.md)) is
the core's (`ops_helm.rs`, [Core](Core-Ops.md#ops)): the app writes no prompt
and reads no reply. Built as Paige is ([Press app](Press-App.md)):

- **The button** (`helm.dart`, `HelmButton`, a ship's wheel) at the top of
  Home, Relationships, Work, Records and Entities: a phone's bar holds
  five, so Helm is no sixth tab.
- **His conversations**, newest first (the server's read again when online;
  those on this device marked so), and **a conversation**: the reply, what
  it stood on (the records it names; how many it looked through), what to
  ask next, up to four files from the system's picker (`file_selector`;
  images to Dutiva only); their bytes are used for that turn and not kept.
  Legacy server attachment rows are read-only for members, and any future
  server-written storage path is scoped to its organization, member and
  attachment. Each action is drawn as what it is: a **draft** (it
  waits for the person, with **Undo** while it is as written), a
  **proposal** with **Confirm** (asked first: it runs as the person, within
  their role) and **Dismiss** right there, then its outcome (done,
  dismissed, or failed with the core's reason in words), or a **refusal**
  in words. The last answer can be asked again; an answer rated helpful or
  not; the conversation renamed, cleared, deleted, and (on Dutiva, not for
  a viewer) **What should Helm remember?**: up to three proposals, each kept
  or forgotten by the person. The newest words stay in view.
- **A crisis** reaches no model anywhere: the core's fixed reply and the
  crisis card, **Call or text 988**, and **Call 911** first when someone
  else is in danger. Nothing is sent or kept; a crisis in a drafting brief
  drafts nothing.
- **Where Helm thinks** (`helm_settings.dart`, the shared shape): Dutiva,
  this device (the platform's model, or Gemma downloaded with its size
  shown first, `device_model.dart` over `dutiva_device_ai`), or the
  member's own model ("Find it for me", the address, key and model under
  Advanced, the cloud note); the crisis line; and **What Helm may do for
  you**: the tier the server derives from the role and how many tools of
  each risk he is told of.
- **On Home**: **Waiting for your confirm**, Helm's proposals (the
  organization's and the scheduled pass's said so), Confirm and Dismiss
  only where the core says this member may; and **Summarize with Helm**,
  the server's counts worded (or the fixed line), the figures never the
  model's.
- **In the forms**: **Draft with Helm** on the comms drafts (what it is for,
  and to whom), **Draft a document with Helm** on the documents (a title, a
  brief, and the document's kind as its own form takes it) and **Plan with Helm** on the plans (a goal), each only for a
  member who writes that kind; what he drafts lands as a draft, read back,
  and opens in its own form for the person to read, change, and act on.

## Helm's suggestions on the device

[ADR-0047](../adr/0047-ai-speech-autonomy.md); `assistant.dart`
over the shared screens of `dutiva_assistant`, the core's `agent.rs` and
`ops_work.rs` (see [Core](Core-Assistant-Autonomy.md#the-assistants-autonomy)), apart from
Helm's server inbox. Once the organization has a record, Home asks once
how much Helm should do (not in focus). At "Do the legwork for me" he
prepares, on Home: moving the member's own late task a week on (undoable
from "What Helm did"), and, for a manager or above, pointing at an
approval that has waited a week (Do it opens it; the decision stays
theirs). Settings holds the level, what Helm looks at, pause, Look now
and the log.

## What it shows

- **Sign-in with an emailed code**, then **the door**: a member in no
  organization names one and becomes its owner
  (`ops_create_organization`). Waiting invitations are claimed at the
  door. A member whose access window has passed is told so, with the
  day, and may check again, work in another of their organizations,
  leave, or sign out. An organization that is closing says so, with the
  day it is deleted; an owner may **Keep the organization**, anyone may
  work in another one or sign out. There is no demo. Open in another window or tab,
  the browser says so and offers Use it here.
- **Five destinations**: Home, Relationships, Work, Records and
  Entities (ADR-0053). A bottom bar on phones (the
  Cupertino tab bar on iOS), a navigation rail on wide windows; each tab
  keeps its own stack. A consultant granted Work alone has Home and
  Work; Entities shows for finance or governance.
- **On a computer**: each place has an address and a tab title
  (`/app/relationships`, Settings at `/app/settings`); the rail carries the mark at the
  top and Settings at the bottom, and names its places beside their icons
  from 1280 px; Escape goes back a page, Ctrl+K (⌘K) finds a place, and the wheel scrolls the page from anywhere in the window ([On a computer](Design-System.md#on-a-computer)). Helm's replies are drawn (lists, bold, links). `test/desktop_test.dart`.
- **Home** (`ops_home`, as of now with the member's own offset): their
  tasks due today and late, approvals waiting on their decision,
  filings coming due within 30 days, open opportunities, the documents
  and entries changed lately, and notifications (in the reader's
  language, marked read). Counts above; hide counts drops them, focus
  mode keeps what is due and what waits. Before the first record, the
  setup path: the first company, the first plan, inviting the team.
  Settings open from its corner.
- **Relationships**: the pipeline with stage pills to filter (a company
  required; won and lost stay; a reason only when lost; the value in
  its currency), companies, contacts (a duplicate refused by the core's
  dedupe key; a merge into another keeps history and moves its
  activities), activities, **drafts** handed to the member's own mail
  (the recipient kept on the draft; the core writes the `mailto:`,
  `ops_comms_mailto`; what is on screen is kept first) and recorded sent only by the member's "I sent it",
  asked first and final, and the correspondence log. Nothing transmits.
- **Work**: tasks (all or mine; late marked; status moves; repeating
  every so many days, weeks, months or years until a day), approvals
  (pending first; a manager or above who didn't ask decides, once; the
  core's `approval_not_own` and `approval_needs_manager` in words),
  plans with ordered steps (numbered by their visible order, never sync's parking value; moved up and down, `ops_move_plan_step`)
  and Activate on a start day (the open form shows the act at once; each step a read-only preview task until activation is accepted; "no steps" refused),
  workflows (steps one per line, a schedule, paused or running), **Start
  it now** on a running one (`ops_start_workflow`, online), about one
  record or none (a kind, then the record), and their runs as the server
  wrote them, read only, with who started one and what it was about.
- **Records**: documents (folder, tags, kind; in force only with a
  version), their versions added as text (kept with the version, never
  changed; the server serializes the number and marks the current one), a possible-duplicate warning when
  another document has the same text's hash (never merged), links to any
  linkable record (the core's `linkable` kinds the member reads), and
  knowledge entries
  (procedures, references, notes, EN and FR) with when a person last
  reviewed them, never hidden, and "I reviewed it".
- **Entities**: the registry as a holdings tree (who holds how much;
  the core refuses a cycle) and the parties. Per entity, **finance**
  (accounts with their recorded balance and movements, deals with stage
  pills and "log a decision", commitments with their capital calls and
  the sum received, never past what was committed, holdings, the
  decision journal) and **governance** (the minute book, decisions,
  directors and officers, shareholders, filings whose status follows
  their due day as the core shows it (`display_status`; no one sets it)
  with "Record it as filed", its day picked and asked first, and "Take
  back the filed mark" for a mistake), each only for a
  member who reads that module. The standing lines: Ops keeps the
  record and your books stay where they are; a minute records what was
  decided and certifies nothing.
- **Settings**: the organization (its legal name and country), how far
  Helm may go for everyone here for owners and admins (`ops_agent_ceiling`,
  `record` and `remind`), **Edit
  the organization** for owners and admins (name, legal name, country,
  the language it works in; `ops_update_organization`), **your name on
  the team** (`ops_set_display_name`), the member's role, modules and
  window, switching organization, sync now, leave (refused for the only
  owner, said why), sign out (which erases the device's copy). **The
  team**, each person by the name they gave or the address they sign in
  with, and their role (so in every assignee picker); for owners and
  admins: each member's role, a consultant's modules and the access
  window set together (`ops_set_role`), removing someone, **inviting** by
  email (any role but owner) and then the inviter's own mail opens with
  the core's note in the reader's language (`ops_invitation_mailto`: the
  organization, the role, the sign-in address and the address to sign in
  with; the app hard-codes none of it); open invitations to write again
  or withdraw; the audit trail is kept only while the member manages the
  team. When an owner or admin narrows a member's modules or write power, the
  member's next door read removes what is no longer reached. Server Helm cache
  and assistant evidence leave too unless the action is known to belong to a
  module still reached. Work queued in a module they still read stays on the
  device but is not sent while they may not write or delete it; it can finish
  if that power returns. A held step deletion keeps the plan's ordering and
  activation waiting too, because the server still has that step.
  Others see the team and that owners and
  admins manage it. **Your data**: everything the member reaches, as the
  core's JSON (`ops_export`, with Helm's conversations) or one CSV per
  table (`ops_export_csv`), handed to the platform's share sheet
  (`share_plus`; a download in the browser), the trail told on the sync
  that follows. Language, theme, and the shared sensory and access
  settings. **Close the organization** (`leaving.dart`): its owner types
  its name; it closes to every member at once and is deleted 30 days later
  unless an owner keeps it (others are told only an owner can). **Delete my
  account**, asked first: the core refuses the only owner of an
  organization with other members, said in words with the organizations
  that keep the account named (`ops_delete_account_blockers`); otherwise the account
  goes and the device forgets everything, back at sign-in.

Every date is picked from the platform's calendar (`DateField`), kept
as `YYYY-MM-DD` (a moment's unchanged day keeps its time). Each record
says when it waits to sync, or the server's refusal in words. A
compare-write conflict says that Dutiva has the newer version and offers
two asked-first bilingual choices where the record is listed in its module
(plan steps and document links inline, an approval or entity also on its
detail):
use Dutiva's version, or try this device's change again over it. A
conflicted delete retried this way deletes the cascade again; choosing
Dutiva's version restores the cascade when the parent still exists. The
standing line on every destination: Ops keeps the organization's
records and never sends, files or signs anything.

## Web

`apps/ops/web` is Press's shell with Ops's names: an installable,
offline web app, the vault `ops`, and no share target (Ops keeps no
memory yet, so `tool/check_pwa.dart` lists it with HR and Press under
no carry). Its colours are the shared base's (`tokens/dutiva.json`).

## Tests

`apps/ops/test/app_test.dart` drives the whole app over the fake at
phone and laptop sizes, in English and French, light and dark: the
shell (bar, rail, iOS), the build with no server, signing in and a refused
emailed link, the door, an expired consultant, Home's picture and hide counts, the setup
path, companies, contacts with the duplicate and the merge, the
pipeline with money both ways, activities, a draft from mail to
recorded sent, the log, tasks and their moves, plans with steps and
activation (the open form included) and step numbering, workflows and runs, approvals (one's own refused, a
manager decides, a member can't), documents with versions, the
duplicate and links, knowledge reviewed, the entity tree and its cycle,
an account's exact balance in both languages, commitments and calls
past committed, deals and the journal, governance through a filing
recorded filed and taken back, a filing's status shown from its day and
never chosen, conflict resolution cancelled and completed in English and
French, a workflow started by hand about a record and a paused one
with no start, reach (a one-module consultant, a governance consultant,
a viewer with no add or edit button, a member who writes no finance),
deleting, invitations to the person's own mail in the core's words, the
team by name and address in its list and in a picker, the member's own
name and the organization's profile, the export through the share
sheet (the core's JSON and CSV), roles and grants, settings, and that
every `InvalidOps` code in this wiki has its words and the catalogue
makes no claim beyond the current product rules and evidence. `apps/ops/test/helm_test.dart`
drives Helm the same way, with a `FakeDeviceModels` for the device: the
button on every page, a conversation's draft undone, proposal confirmed
and dismissed, failure and refusal in words, files, asking again, rating,
renaming, clearing, remembering and deleting, offline, the crisis card
(988; 911 for someone else; on the device; in a brief) with nothing sent,
the device's turn and no model, an image refused off Dutiva, Where Helm
thinks with the own model and a viewer's tools, the inbox on Home (a
viewer confirms nothing), the summary, the three drafts in the forms,
closing the organization and keeping it, a member of a closing one, and
deleting the account with the last owner's refusal. The mail app, the share sheet and
the file picker are swapped out (`ui.openLink`, `ui.shareFiles`,
`helm.helmFilePicker`).

## Android and iOS

Android store ID: `ca.dutiva.ops`. Product mark: helm
(`tool/brand_icons.py ops`). See [shared native packaging](Architecture.md#shared-native-packaging)
for the common build, signing, backup, icon and launch-screen rules. See [shared background sync and suggestions](Sync.md#background-sync-and-suggestions)
for the settings and privacy rules. Product-specific evidence follows. Ops's backend project is live; a server-backed closed
look still needs an end-to-end signed-in device run.
