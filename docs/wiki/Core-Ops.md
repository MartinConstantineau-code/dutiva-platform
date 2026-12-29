# Core product rules: Ops

Gestion applies rules for organizational work through its core and service. A simulated service used in tests is not proof that the hosted system is ready. See [Gestion](Ops-App.md).

## More technical details

## Contents

- [Ops](#ops)

## Ops

Dutiva Ops ([ADR-0053](../adr/0053-ops.md)), `ops_workspace`.
The backend source is `backends/ops`; its migrations, RPCs and refusals
are the contract. Without the project's build settings, Ops is tested
over an in-memory fake, as Press is. Internally, Ops's crate-private
implementation context borrows the shared core but exposes only the shared
store, account/session/model and organization assistant-ceiling services
and Ops's remote; it never dereferences to the whole core.

**Reach** mirrors the server's helpers. Every role reads every module but
a consultant, who reads and drafts (inserts, updates) only in the modules
granted and never deletes. Relationships, work and records write at
`member` and delete at `manager`; finance and governance write at
`professional` and delete at `admin`; a viewer writes nothing. An entity
and a party are reached through finance or governance. Past
`access_expires_at` (any role but owner) the member reaches nothing: the
door still lists the membership, flagged, the sync physically erases the
organization's server-scoped copies (including writes still queued from
before expiry) and organization-scoped assistant proposals, and the member
may leave. A closing organization (`closing`, its `purge_after`)
reaches no member at all, the same way, until an owner keeps it. The audit trail is owners' and admins'. A list
returns nothing outside the member's reach (absent, not greyed); a save
or delete outside it is refused `not_allowed` before it is queued.
`OpsMembership` carries `modules_read`, `modules_written`,
`modules_deleted` and `manages`, so the app never reimplements them; and
`ops_record_kinds()` gives each kind of record its table, its modules,
whether a document links to it or an approval names it, and this
member's `reach` (`read`, `write`, `delete`), so the app keeps no list of
its own.

**The outbox** is Ops's per-row revision outbox (`ops_records`,
migration 25) with `on_server`: a row the server holds is updated, a
new one inserted, and a deletion is a first-class queued mutation. Every
mutable collaborative row (and the member's own notifications) is admitted
through `ops_row_sync_write`: the server owns `sync_revision`, compares the
base revision the device read, writes the row and its durable exact-facts
operation receipt in one transaction, and tombstones a deleted key. A stale
write is `sync_conflict`; a reused operation id with different facts is
`key_conflict`. The hidden operation UUID is minted once per deliberate
local mutation and stripped before the row body is sent. Immutable document
versions keep their narrower exact-row duplicate reconciliation. Parents go
before children. Columns the server sets are never sent (`created_by`,
`created_at`, `updated_at`; a commitment's `called`; an approval's
requester, decider and time; a plan's activation time; an activity,
draft, document version or decision journal entry's member attribution;
a comms log's writer; a task's source and recurrence lineage). References
to rows the same sync may only just send (a document's status, a plan's
activation, an entity's parent, a merged contact, a holding's deal) go in
a second compare-write pass. That mutation stays queued with the first
phase's server revision until the deferred phase lands, so a crash or lost
response retries both phases exactly. A held row's update keeps its nulls,
so a field cleared here is cleared there; approvals send only `status` and
`note`, notifications only `read_at`. A plan step's place is never patched:
a new step is inserted past every other, then each plan whose steps changed
is put in the device's order one step at a time through
`ops_move_plan_step`, so two never share a position. A refusal stays on its
row with its code in the core's words (`refusal_code`: a trigger's `P0001`
message where the core names the rule otherwise, `currency_in_use` as
`currency_fixed`, `back_to_draft` as `bad_status`; `23505` as `duplicate`,
`23503` as `not_found`, a CHECK as `bad_value`, row security as
`not_allowed`); an online act's refusal is the same `InvalidOps`. An export
taken here is sent to the trail on the next sync (`ops_record_export`, one
row each). A `numeric` is read as text (`value_text:value::text`), so no
float ever holds an amount; money is parsed and written through `ops_money`
(two places, 18 digits before them, the sign each column allows) beside
`ops_currency` (ISO 4217).

| Call | What it does | Fails with |
| ---- | ------------ | ---------- |
| `ops_door()` / `ops_create_organization(name)` / `ops_leave_organization()` | Online: claims waiting invitations, reads the memberships (the member's id, the organization's profile, role, modules, window, `expired`) and each team (`ops_team`); creates the member's organization (they own it); leaves the active one (an expired member may). A membership gone takes its records and organization-scoped assistant proposals off the device. | `InvalidOps` (`blank_name`, `too_long`, `not_signed_in`, `last_owner`, `not_a_member`, `no_organization`); `Offline`, `SignedOut` |
| `ops_memberships()` / `ops_active_membership()` / `set_ops_active_organization(id)` / `ops_my_member_id()` | Offline: the organizations as last read (`member_id`, `legal_name`, `country`, `default_locale`, `closing` and `purge_after` with the rest), the one worked in, choosing another, and the member's own id in it (what an assignee or an author names), from the door with no other read. Membership replacement physically enforces the current module scope: unreachable rows leave the device, cached server Helm threads/messages are filtered by their server-written provenance, a narrowed or already partial scope drops assistant evidence not known to belong to a still-reachable module, and the owner/admin audit trail leaves when team-management power does. Server row security hides a transcript row while any of its provenance modules is unreachable; the device filter covers copies already cached before that server evidence arrived. A queued write or delete in a still-readable module is held out of sync while that power is reduced; a held plan-step deletion holds that plan's sibling step writes, ordering and activation with it. | `InvalidOps` (`not_a_member`, `not_ops`) |
| `ops_agent_ceiling()` / `ops_set_agent_ceiling(caps)` | The active organization's assistant ceiling, as last synced, and replacing it (an admin's, online): only kinds lowered below their own ceilings are kept. What a kind turned off still waits on is withdrawn. | `Rejected` (`unknown_kind`, `unknown_level`); `InvalidOps` (`no_organization`, `not_allowed`) |
| `ops_update_organization(name, legal_name, country, default_locale)` | Online, owners and admins (`ops_update_org`): the organization's profile, a `None` keeping its field; the door is read again. | `InvalidOps` (`not_allowed`, `blank_name`, `too_long`, `bad_country`, `bad_locale`) |
| `ops_team()` / `ops_set_display_name(name)` / `ops_set_role(user, role, modules, expires)` / `ops_remove_member(user)` | The team as last read, each with the address they sign in with and the name they give themselves; online, the member's own name (their `profiles` row, 120 characters); owners and admins set a role, a consultant's modules and the window together, or remove someone (the server keeps the last owner and an owner's rules). | `InvalidOps` (`not_allowed`, `too_long`, `bad_role`, `bad_modules`, `bad_expiry`, `not_found`, `last_owner`) |
| `ops_invite(email, role, modules, expires)` / `ops_invitation_mailto(email, role, lang)` / `ops_invitations()` / `ops_withdraw_invitation(id)` | Online, owners and admins: an invitation through `ops_invite` (any role but owner; its id; nothing sent); offline, the note for the inviter's own mail as a `mailto:`, written here in `lang` (the organization, the role, where to sign in, `OPS_SIGN_IN_URL` = `https://ops.dutiva.ca/app`, and with which address); the open ones, read in complete ascending id keyset pages and then shown newest-first; withdrawing one. | `InvalidOps` (`not_allowed`, `bad_email`, `bad_role`, `bad_modules`, `bad_expiry`, `already_member`, `already_invited`) |
| `ops_companies()` / `ops_save_company(c)` / `ops_contacts()` / `ops_save_contact(c)` / `ops_merge_contact(from, into)` | Companies and contacts by name; a contact's dedupe key made here, a duplicate refused; a merge points one at the other and moves its activities (a merged contact leaves the list, not the record). | `InvalidOps` (`blank_name`, `bad_kind`, `bad_email`, `duplicate`, `bad_merge`, `not_found`) |
| `ops_opportunities()` / `ops_save_opportunity(o)` | Newest first; a company required; open stages move freely, won and lost stay, `closed_at` stamped on closing, a reason only when lost; the value exact with its currency. | `InvalidOps` (`no_company`, `bad_stage`, `terminal_stage`, `bad_reason`, `bad_amount`, `bad_currency`, `bad_member`) |
| `ops_activities()` / `ops_save_activity(a)` / `ops_comms_log()` / `ops_save_comms_log(l)` | What happened and what was said, latest first; links stored here; the member the author when blank. | `InvalidOps` (`bad_kind`, `bad_channel`, `bad_direction`, `bad_date`, `not_found`) |
| `ops_comms_drafts()` / `ops_save_comms_draft(d)` / `ops_comms_mailto(id, lang)` / `ops_record_comms_sent(id, at)` | Drafts `draft ⇄ approved` or dismissed, each with its recipient (`to_address`, one address or blank); the `mailto:` that hands one to the member's own mail, to that recipient; `sent_recorded` only by the member's mark, final. Nothing transmits. | `InvalidOps` (`bad_status`, `terminal_stage`, `bad_email`) |
| `ops_tasks()` / `ops_save_task(t)` / `ops_set_task_status(id, status)` | Open tasks by due date, then the closed; `overdue` derived as of now; done and cancelled final; a source both or neither; recurrence `every` `day`, `week`, `month` or `year`, until a day. A bare day is its noon in UTC. | `InvalidOps` (`blank_title`, `bad_status`, `bad_priority`, `bad_source`, `bad_recurrence`, `bad_date`, `bad_member`) |
| `ops_plans()` / `ops_save_plan(p)` / `ops_activate_plan(id, start)` / `ops_plan_steps(plan)` / `ops_save_plan_step(s)` / `ops_move_plan_step(id, position)` | Plans `draft ⇄ proposed`, `active → completed`, archived final; activating is its own act (each step a task due `offset_days` after the start, sourced to the step); steps in unique places, renumbered here on a move (offline) and sent through `ops_move_plan_step`. | `InvalidOps` (`bad_status`, `no_steps`, `no_plan`, `bad_position`, `bad_offset`, `bad_date`) |
| `ops_workflows()` / `ops_save_workflow(w)` / `ops_workflow_runs()` / `ops_start_workflow(id, subject_type, subject_id)` | Workflows (steps in order, a recurrence, active or not); their runs as the server wrote them (with what one started by hand is about, and who started it), never written here; online, an active workflow fired by hand (`ops_start_workflow`, Work's write), about one linkable record or none: what waits is sent first, the server writes the run and an open task per step, which are read back; the run's id. | `InvalidOps` (`blank_title`, `bad_recurrence`, `not_allowed`, `not_found`, `workflow_paused`, `no_steps`, `bad_subject`) |
| `ops_approvals()` / `ops_request_approval(type, id, note)` / `ops_decide_approval(id, approve, note)` | Pending first; a request on one of the fifteen subject tables (a subject the member reaches must be stored here); a decision once, by a manager or above who didn't ask (the server stamps who and when). | `InvalidOps` (`bad_subject`, `approval_needs_manager`, `approval_not_own`, `approval_decided`, `not_found`) |
| `ops_documents()` / `ops_save_document(d)` / `ops_document_versions(doc)` / `ops_add_document_version(doc, path, content)` / `ops_document_duplicates(id)` | Documents, latest changed first; a version numbered after the last here, then renumbered by the server when another device minted one first, its path (blank: `<org>/<doc>/v<n>`), its text kept with it (`content`, 1 MiB at most) and the text's SHA-256 computed here; the server makes it current without changing the document's lifecycle, and a duplicate retry is accepted only after the arriving row matches apart from that server-owned renumbering; active needs one, nothing returns to draft; documents with the same hash (a warning). | `InvalidOps` (`bad_folder`, `bad_tag`, `bad_status`, `no_version`, `immutable`, `too_long`) |
| `ops_document_links()` / `ops_save_document_link(l)` / `ops_documents_for(type, id)` | Links from documents to records, each once; a record's documents by link. | `InvalidOps` (`bad_entity`, `duplicate`, `not_found`) |
| `ops_knowledge()` / `ops_save_knowledge(k)` / `ops_mark_knowledge_reviewed(id)` | SOPs, references and notes by title, EN and FR; reviewed by a person. | `InvalidOps` (`bad_kind`, `bad_status`, `bad_tag`) |
| `ops_entities()` / `ops_save_entity(e)` / `ops_parties()` / `ops_save_party(p)` | Entities (the holdings tree never cycles; a parent's share 0 to 100) and parties (a CRM company stored here when the member reaches relationships). | `InvalidOps` (`entity_cycle`, `bad_percent`, `bad_type`, `bad_email`) |
| `ops_accounts()` / `ops_save_account(a)` / `ops_movements()` / `ops_save_movement(m)` / `ops_account_balance(id)` / `ops_account_balances()` | Accounts and their signed movements, in the account's currency, booked today when blank; an account's currency fixed once it has movements; the exact sum of what was booked, for one account or every account the member reaches in one call (each with its currency). | `InvalidOps` (`no_entity`, `no_account`, `bad_amount`, `bad_currency`, `wrong_currency`, `currency_fixed`) |
| `ops_holdings()` / `ops_save_holding(h)` / `ops_deals()` / `ops_save_deal(d)` | Holdings (quantity to four places, cost and value exact, a currency, a day) and deals (open stages move freely, closed and passed stay). | `InvalidOps` (`bad_number`, `bad_amount`, `bad_stage`, `terminal_stage`) |
| `ops_commitments()` / `ops_save_commitment(c)` / `ops_capital_calls()` / `ops_save_capital_call(c)` | Commitments with `called` the exact sum of their received calls (never sent); calls in the commitment's currency, received dated and never past `committed`, cancelled final. | `InvalidOps` (`no_party`, `no_commitment`, `over_committed`, `wrong_currency`, `currency_fixed`, `bad_status`) |
| `ops_finance_decisions()` / `ops_save_finance_decision(d)` | The decision journal, latest first, in the member's words. | `InvalidOps` (`blank_title`, `not_found`) |
| `ops_gov_records()` / `ops_save_gov_record(r)` / `ops_gov_decisions()` / `ops_save_gov_decision(d)` | The minute book (`draft → final → archived`) and its decisions. | `InvalidOps` (`no_entity`, `bad_kind`, `bad_status`) |
| `ops_officers()` / `ops_save_officer(o)` / `ops_shareholders()` / `ops_save_shareholder(h)` | Directors and officers (serving first; resigned not before appointed) and shareholders (largest first, the count exact). | `InvalidOps` (`no_party`, `bad_role`, `ends_before_start`, `bad_number`, `bad_percent`) |
| `ops_filings()` / `ops_save_filing(f)` / `ops_mark_filing_filed(id, on)` / `ops_unfile_filing(id)` | Filings by due day, each with `display_status` derived as of today (never stored: `filed` once recorded, else `overdue` past its day, `due` within `FILING_DUE_DAYS` = 30, `upcoming` beyond) beside `status` as stored (the server's sweep moves it by date); a new one is `upcoming` or `filed` (on its day, today when blank), a held one keeps its status; `filed` by the member's record with the day; the mark taken back to `upcoming`. | `InvalidOps` (`bad_date`, `bad_status`, `already_filed`, `filing_status_by_sweep`) |
| `ops_notifications()` / `ops_mark_notification_read(id)` / `ops_audit_events()` / `ops_helm_proposals()` | What the server writes, as the last sync read it: the member's notifications (marked read here; cleared through `ops_delete_record`), the trail (owners and admins), Helm's proposals (each with `decided_at`, a failure's `error`, and `may_confirm` / `may_dismiss` for this member; settled through Helm, below). | A store failure |
| `ops_record_kinds()` / `ops_records_of(table)` / `ops_record_title(table, id)` | Offline, the rules' lists the app asks for: every kind of record (the team aside) with its table, modules, `linkable`, `approvable` and this member's `reach`; a table's stored records the member reaches, each with what a person would call it (a name, a subject, a party's name, an amount with its currency; a merged contact left out), by title; one record's title (an approval's subject). | `InvalidOps` (`bad_entity`) |
| `ops_export(lang)` / `ops_export_csv()` | Offline, the member takes their data: everything they reach in the active organization, from the device's copy (what waits to be sent included), as one JSON document (`dutiva-ops-export`, version 1: the profile, the member, the team, each module's records by table with money as exact decimal text beside its currency and dates as stored, their notifications, the trail for owners and admins; a note in `lang`), or as one CSV file per table that holds a record (`crm_companies.csv`, RFC 4180, `id` first; exported text that a spreadsheet would read as a formula carries its leading text marker, while numbers and the JSON export keep their exact characters). No other organization's rows, no key or token. Each export goes to the trail on the next sync. | `InvalidOps` (`no_organization`, `not_allowed` past the window) |
| `ops_delete_record(kind, id)` | Deletes a record (offline, queued) by its module's delete floor; rows the server cascades are hidden while the delete waits and leave once admission and the following server read confirm their removal; a version only with its document; what the server writes is not deleted. | `InvalidOps` (`not_allowed`, `immutable`, `not_found`) |
| `ops_use_server_row(kind, id)` / `ops_keep_local_row(kind, id)` | Resolves one conflicted mutable record explicitly: accept the authoritative server copy read with the conflict, or reapply this device's mutation over that revision as a new operation. A conflicted deletion is reapplied as a deletion; if the server already deleted the row, a kept write is reinserted and a kept deletion resolves to that deletion. | `InvalidOps` (`bad_kind`, `not_conflicted`, `no_organization`) |
| `ops_home(now)` | Home as of `now` (RFC 3339 with the member's offset): their tasks due that day and those late, approvals they may decide, open opportunities, the ten records changed last, filings due within 30 days or late, unread notifications. | `InvalidOps` (`bad_date`) |

**Helm** (`ops_helm.rs`) thinks where this device says. On `dutiva` every
call is one `POST` to `ops-ai` with the active organization's id (the role,
the tier and the member id are the server's, never the request's); its
refusal comes back as `Rejected` with the function's code. The crisis rule
reads the words and the conversation's last turns before any model: a
crisis turn gets Ops's fixed reply (lead, then 988, or 911 first when someone
else is in danger, then the after line, word for word the server's) and the
crisis card, and nothing is sent or kept; a crisis in a drafting brief
writes nothing either. A server conversation is cached here never-sent
(kind `helm_thread`, so it reads offline; signing out, an expired window or
a closing organization drops it); a `device` or `own` conversation lives
here only (`helm_local`, `local-…`), goes in the JSON export
(`helm_conversations`) and never to the server. A turn's actions come back
typed: a `draft` ran and waits (undoable while still as written), a
`proposal` is a commit filed in `helm_proposals` that runs only on a
person's confirm, a `refused` action carries the gate's code
(`unknown_tool`, `not_in_tier`, `bad_params`, `not_an_action`).

| Call | What it does | Fails with |
| ---- | ------------ | ---------- |
| `ops_helm_brain()` / `set_ops_helm_brain(b)` / `ops_helm_own_model()` / `set_ops_helm_own_model(url, model, key)` / `clear_ops_helm_own_model()` / `ops_helm_own_probe(url, key)` | Where Helm thinks on this device, and the member's own model (a private address, or a cloud provider with their own key, kept in the vault and sent only there; a new address forgets the key). | `Rejected` (`unknown_brain`, `no_own_model`, `needs_key`); `chat_base`'s refusals |
| `ops_helm_tools()` | Online (`tools`): the member's role, the tier the server derives from it (`viewer`, `member`, `governing`, `consultant`) and the tools the model is told of, each with its risk and module. | `Rejected`; `Offline` |
| `ops_helm_threads()` / `ops_helm_refresh_threads()` / `ops_helm_messages(id)` / `ops_helm_history(id)` | The conversations, newest first, offline; read again from the server (`chat_threads`; one gone leaves); a conversation's messages as kept (each proposal with its status as last read), or read again (`chat_history`, 120 turns). Server row security returns only transcript rows whose conservative module provenance the member still reaches; the cached copy preserves that provenance and applies the same boundary when membership evidence narrows. | `Rejected` (`thread_not_found`, the server's codes); `Offline` |
| `ops_helm_send(thread, text, lang, files)` | The crisis rule, then where he thinks: `dutiva` (`chat`, up to four files: an image png, jpeg, webp or gif up to 5 MB, a `.txt`, `.md` or `.csv` up to 20,000 characters, 40,000 in all; 4,000 characters of words) or `own` (text files inlined; called here). The reply, its outcomes, its sources (`read` with a count, `record` with a label) and what to ask next. | `Rejected` (`empty_message`, `message_too_long`, `use_device`, `thread_not_found`, `attach_too_many`, `attach_too_large`, `attach_too_much_text`, `attach_unsupported`, `image_dutiva_only`, `image_not_supported`, `ai_usage_limit`, `no_route`); `InvalidOps` (`bad_locale`, `not_allowed`); `Offline` |
| `ops_helm_local_turn(thread, text, lang, files)` / `ops_helm_local_answer(thread, text, reply, file_names)` | A turn for this device's model (Helm's rules, the conversation kept here, the words and any text files; never a record, never an image), and its reply filed in a conversation kept here. | `Rejected` (`thread_not_found`, `image_dutiva_only`); `Server("local_empty")` |
| `ops_helm_regenerate(thread, lang)` / `ops_helm_undo(thread, message)` / `ops_helm_feedback(thread, message, rating, reason)` | Online, a server conversation: the last answer asked again (the crisis rule first; the server names the exact visible pair it replaced, the cache swaps exactly that pair rather than borrowing a stale trailing question, and the stale one goes once the fresh one lands); a turn's drafts undone (how many); a rating `1`, `-1` (a reason up to 80 characters) or `0`. | `Rejected` (`thread_not_found`, `nothing_to_regenerate`, `not_undoable`, `not_found`, `bad_feedback`); `Server` (`bad_response`); `Offline` |
| `ops_helm_rename_thread(id, title)` / `ops_helm_clear_thread(id)` / `ops_helm_delete_thread(id)` | A conversation renamed (1 to 200 characters), cleared of its messages, or deleted: a server one online (`chat_thread_rename`, `chat_clear`, `chat_thread_delete`), one kept here at once (deleting it forgets it). | `Rejected` (`bad_title`, `thread_not_found`); `Offline` |
| `ops_helm_inbox()` / `ops_helm_confirm(id)` / `ops_helm_dismiss(id)` | The proposals waiting for a person (`proposed`), offline; online, through `ops-ai` only (a member's REST patch may only dismiss, so neither patches): confirming sends what waits first, the server checks the confirmer's tier again, runs the tool under their session, and the records are read back (`executed`, or `failed` with the database's code in the core's words); dismissing runs nothing. A viewer or a consultant confirms nothing and dismisses only their own. | `Rejected` (`not_in_tier`, `not_allowed`, `not_pending`, `not_found`, `bad_params`, `unknown_tool`, `not_a_commit`); `Offline` |
| `ops_helm_draft_comms(purpose, contact, to, channel, lang)` / `ops_helm_draft_document(title, brief, kind, folder, lang)` / `ops_helm_draft_plan(goal, title, lang)` | Online, each through its tool (the tier and row security decide as in a turn): a comms draft (origin `helm`) with the `mailto:` for the member's own mail, a `draft` document with its first version (of the kind the form gives, sent as `document_kind`: the request's own `kind` is the action), a `proposed` plan with its steps; each read back. Nothing transmits; activating a plan stays the person's act. | `Rejected` (`purpose_required`, `bad_to_address`, `bad_contact_id`, `unknown_contact`, `title_and_brief_required`, `bad_folder_path`, `goal_required`, `not_in_tier`); `InvalidOps` (`not_allowed`, `too_long`, `bad_locale`); `Offline` |
| `ops_helm_review_memories(thread, lang)` / `ops_helm_keep_memory(id)` / `ops_helm_forget_memory(id)` | Up to three memories Helm proposes from a server conversation, drafts until a person keeps one (its `confirmed_at`, the column a member may set) or forgets it. | `Rejected` (`not_in_tier` for a viewer, `thread_not_found`, `unknown_thread`); `InvalidOps` (`not_found`, `not_allowed`); `Offline` |
| `ops_helm_summary(scope, lang)` | Online (`summary`): `overview` or a module the member reads; the server counts within their reach (`stats`, money as decimal text per currency), a model only words the counts (`source` `model`), else the fixed line (`lines`). Writes nothing. | `InvalidOps` (`bad_scope`, `not_allowed`); `Rejected`; `Offline` |
| `ops_close_organization(confirm_name)` / `ops_cancel_close_organization()` | Online, the active organization's owner: closing it, its name typed (trimmed, any case; what waits is sent first), closes it at once to every member and purges it 30 days later; keeping it takes that back before `purge_after`. The door is read again. | `InvalidOps` (`not_allowed`, `wrong_name`, `already_closing`, `not_closing`, `too_late`); `Offline` |
| `ops_delete_account()` | Online (`delete-account` with the vault-held `operationId`, no organization named): the member's Helm conversations, memories and attachments, invitations carrying their address, memberships and profile, then the account; the organizations keep their records, one left with no member closes (its id listed). Then this device forgets everything, as signing out does. | `InvalidOps("last_owner")` while they are the only owner of an open organization with other members (the door is read again first, so `ops_delete_account_blockers()` names them as the server did); `Offline`, `Rejected` (nothing forgotten here) |
| `ops_delete_account_blockers()` | Offline: the member's organizations that keep the account, those they alone own while others still belong (open ones only), as the door last read each team: the server's `last_owner` rule, by name, for the app to say which. | `InvalidOps("not_ops")` |
