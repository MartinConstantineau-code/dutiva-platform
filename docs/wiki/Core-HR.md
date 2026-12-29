# Core product rules: HR

Personnel handles organization-owned records and member access. A local copy can help people work, but it does not grant organization permissions. See [Personnel](HR-App.md).

## More technical details

## Contents

- [HR](#hr)

## HR

Dutiva HR's workspace ([ADR-0051](../adr/0051-hr-careers.md)).
HR's records are an organization's, shared by its members under the HR
project's row-level security, so the core keeps the active
organization's records the member may read, not one person's.

| Method | Does | Fails with |
|---|---|---|
| `hr_door()` | Online, after sign-in: claims any invitation waiting for the email (`claim_org_invitations`), then reads the member's active, unexpired memberships with their organization's name. `NeedsOrganization` when there are none. An organization no longer among them (closed, or the member removed) leaves the device with its records and organization-scoped assistant proposals. | `SignedOut`, `Offline`, `Server`, `InvalidHr("not_hr")` |
| `hr_close_organization(confirm_name)` | Online, the active organization's owner only: asks to delete it, `confirm_name` its name as typed (case and surrounding spaces aside). It closes to every member at once and is purged in 30 days unless kept; the door as it now stands. | `InvalidHr` (`no_organization`, `not_allowed`, `wrong_name`, `already_requested`, `billing_active`, `legal_hold`); `Offline`, `SignedOut` |
| `hr_closing_organizations()` | Online: the organizations the signed-in person owns and asked to delete (`my_organization_deletions`), soonest purge first. | `Offline`, `SignedOut` |
| `hr_keep_organization(id)` | Online, before the purge: keeps it (it opens again to its members and becomes the active one); the door as it now stands. | `InvalidHr` (`not_allowed`, `not_requested`, `too_late`); `Offline`, `SignedOut` |
| `hr_leave_organization()` | Online: the member leaves the active organization (their own membership goes; its copy leaves the device); the door as it now stands. | `InvalidHr` (`no_organization`, `not_a_member`, `last_owner`); `Offline`, `SignedOut` |
| `hr_delete_account()` | Online: deletes the member's own HR/Careers account through `delete-personal-account`, then wipes this device. Organization-owned records stay with their organizations. | `InvalidHr` (`last_owner`, `not_hr`); `Offline`, `SignedOut`, `Rejected` |
| `hr_deadlines()` | Offline: the open cases' and tasks' due days (`kind`, `id`, `title`, `date`), soonest first. | — |
| `hr_create_organization(name, legal_name)` | Self-serve: `create_organization`, which returns the member's existing organization rather than a second one; the new one becomes active. | `InvalidHr("blank_name")`, `Rejected("waitlist")`, `Rejected("capacity_reached")` |
| `hr_memberships()` / `hr_active_membership()` | The organizations as last read; the active one is the one chosen, else the first. Offline. | `Store` |
| `set_hr_active_organization(id)` | Works in another of the member's organizations. | `InvalidHr("not_a_member")` |
| `hr_use_server_row(kind, id)` / `hr_keep_local_row(kind, id)` | Resolves one conflicted mutable record explicitly: accept the authoritative server copy read with the conflict, or reapply this device's mutation over that revision as a new operation. | `InvalidHr` (`bad_kind`, `not_conflicted`, `no_organization`) |
| `hr_people()` / `hr_save_person(person)` | The team by name; a new person (empty id) or a change, queued. Empty when the member's scope leaves People out. | `InvalidHr` (`blank_name`, `bad_email`, `bad_date`, `ends_before_start`, `bad_jurisdiction`, `bad_status`, `bad_employment_type`, `bad_manager`, `not_allowed`) |
| `hr_manager_choices(person_id)` | Who may manage a person (empty id for someone new), by name: anyone else still employed, never someone who reports to them directly or through others; the current manager stays listed once gone. A save with any other manager is `bad_manager`. | A store failure |
| `hr_cases()` / `hr_save_case(case)` | Open cases first by due date, resolved ones at the end; a new case or a change, queued. | `InvalidHr` (`blank_title`, `bad_case_type`, `bad_status`, `bad_person`, `not_allowed`) |
| `hr_case_notes(case_id)` / `hr_add_case_note(case_id, body)` | A case's notes, oldest first; a new note, queued, its author the signed-in member. | `InvalidHr` (`blank_note`, `no_case`, `not_allowed`) |

| `hr_tasks()` / `hr_save_task(task)` | Unfinished tasks first by due date, then the rest; a new task or a change, queued. Completing stamps `completed_at` once; reopening clears it. A task's `metadata` (what made it) survives an edit. Any workspace member who may open Compliance writes tasks (not a viewer or consultant). | `InvalidHr` (`blank_title`, `bad_category`, `bad_priority`, `bad_status`, `bad_date`, `too_long`, `not_allowed`) |
| `hr_policies()` / `hr_save_policy(policy)` | By name; owners and admins write. | `InvalidHr` (`blank_name`, `bad_status`, `bad_date`, `not_allowed`) |
| `hr_findings()` / `hr_save_finding(finding)` | Open first, most severe first; resolving or dismissing stamps `resolved_at`. Any workspace member writes (not a viewer or consultant). | `InvalidHr` (`blank_title`, `bad_severity`, `bad_status`, `too_long`, `not_allowed`) |
| `hr_obligations()` / `hr_save_obligation(o)` | By due date; owners and admins write. | `InvalidHr` (`blank_title`, `bad_status`, `bad_date`, `too_long`, `not_allowed`) |
| `hr_compliance_score()` | HR's score from the device's copy (`hr_score`). The server's monthly snapshot still blends the other modules until Ops and Sentinel take theirs, so the two can differ. | `Store` |
| `hr_score_history()` | The score by month as the server recorded it, newest first. | `Store` |
| `hr_notifications()` / `hr_mark_notifications_read(id)` | The member's own notifications, newest first; marking one (or all, with none) read is online, and the device's copy follows without queuing anything. | `Offline`, `SignedOut`, `Rejected`, `InvalidHr("not_found")` |

| `hr_advisor_brain()` / `set_hr_advisor_brain(b)` | Where Ellis thinks on this device; `own` needs a model kept. | `Rejected` (`unknown_brain`, `no_own_model`) |
| `hr_advisor_own_model()` / `set_hr_advisor_own_model(url, model, key)` / `clear_hr_advisor_own_model()` / `hr_advisor_own_probe(url, key)` | The member's own model: kept in the vault's meta, the key never shown, forgotten with a new address; the probe lists the models an address serves. | `Rejected` (`bad_address`, `not_private`, `needs_key`), `Offline` |
| `hr_advisor_threads()` / `hr_advisor_messages(id, lang)` | The member's conversations in the active organization, the server's and this device's, newest first, each by the name given it here or its first question; one conversation's messages, each reply with what it showed when it came (jurisdiction, legal basis, notes, professional review) and whether it stopped before it was finished (`cut_short`: the model's `finish_reason` of `length`, a reply past its limit, or one ending mid-sentence); a server reply synced from elsewhere reads the conversation's last response in `lang`. | `Rejected("thread_not_found")`, `InvalidLanguage` |
| `rename_hr_advisor_thread(id, title)` | Names a conversation on this device (80 characters at most); an empty title gives back the one from its first question. | `Rejected("thread_not_found", "title_too_long")` |
| `hr_advisor_send(thread, text, lang)` | The crisis rule, then `advisor-chat` (`dutiva`) or the own model (`own`); `use_device` when the app must run the model. The server's response mode, jurisdiction, legal basis, notes and proposed actions come back in the member's language. | `Rejected` (`empty_message`, `message_too_long`, `thread_not_found`, `use_device`, `rate_limited`, the server's codes such as `ai_usage_limit`), `Offline`, `SignedOut` |
| `hr_run_action(tool, params, lang, today)` | Runs a proposed action the member confirmed, checked again whole; what it touched, or what a read found (the first five and the count). `today` is the member's day, stamped on a message marked sent. | `InvalidHr` (`unknown_tool`, `bad_param`, `not_allowed`, `not_found`, `bad_status`, `already_sent`, `bad_email`, and the writes' own); `Offline` (sending a document) |
| `hr_advisor_attach(name, bytes)` | Reads a file into an attachment for the next message: what it is, its size, whether its text was cut. | `InvalidHr` (`too_many_files`, `unsupported_file`, `file_too_large`, `empty_file`, `unreadable_file`, `too_much_text`, `not_allowed`) |
| `hr_advisor_attachments()` / `hr_advisor_detach(id)` / `hr_advisor_clear_attachments()` | What is attached, removing one, removing all (leaving the conversation). The next send takes them: files alone are a message. | None |
| `hr_is_staff()` | Whether the signed-in person is Dutiva staff (`is_admin_user`), who manage where Ellis runs. | `Offline`, `SignedOut` |
| `hr_model_providers()` / `hr_model_routes()` | The providers by name, the routes by key. Staff only. | `InvalidHr` (`not_allowed`); `Offline` |
| `hr_register_model_provider(name, base_url, secret, accepts)` / `hr_assign_model_route(route, provider, model, accepts)` / `hr_set_model_provider_active(id, active)` | Registers a provider (its id), points a route at a provider and model, turns a provider on or off. Staff only, asked of the server first. | `InvalidHr` (`blank_name`, `too_long`, `bad_address`, `bad_secret_name`, `bad_modality`, `blank_model`, `not_found`, `not_allowed`); `Offline` |
| `hr_advisor_local_turn(thread, text, lang)` / `hr_advisor_local_answer(thread, text, reply)` | A device model's turn (the rules, up to 16 earlier turns, the words; `crisis` with the fixed reply and no lines) and its reply filed on this device. | `Rejected("thread_not_found")`, `Server("local_empty")` |
| `forget_hr_advisor_thread(id)` | Deletes a conversation: one kept on this device, here; a server one on the server first (online, the member's own row), then here; its name goes too. | `Rejected("thread_not_found")`, `Offline`, `SignedOut`, `Rejected(code)` the server's refusal |

| `hr_documents(lang)` / `hr_document(id, lang)` | The organization's documents (archived ones last); one with its current version drawn from its frozen content, its audit trail and its signers. | `InvalidHr("not_found")` |
| `hr_create_document(new)` | A document from a template: the record, version 1 (blocks and values frozen), the audit entry; queued. | `InvalidHr` (`no_template`, `missing_answers`, `bad_jurisdiction`, `bad_language`, `bad_person`, `not_allowed`) |
| `hr_approve_document(id)` / `hr_archive_document(id)` | Approves a draft; archives a document not out for signature. Queued, each with its audit entry. | `InvalidHr` (`bad_status`, `not_found`, `not_allowed`) |
| `hr_send_for_signature(id, signers, lang)` / `hr_void_signature(id)` | Online. An approved document on the server goes to its signers in order; voiding takes it back. | `InvalidHr` (`pending_sync`, `bad_status`, `no_signers`, `bad_email`), `Rejected` (`invite_failed`…), `Offline` |

| `hr_flow_start(slug, lang)` / `hr_flow_run(id, lang)` / `hr_flow_runs(lang)` | A workflow run on this device: where it stands (the step drawn, progress, the path so far, an ending's figures or score); the runs, newest first. | `InvalidHr` (`no_flow`, `not_found`) |
| `hr_flow_answer(id, answer, lang)` / `hr_flow_back(id, lang)` / `forget_hr_flow_run(id)` | Answers the step (a choice's id, a number as typed, nothing past a task); goes back; forgets. An answer that leads nowhere leaves the run where it is. | `InvalidHr("bad_answer")` |
| `hr_law_updates(lang)` | The watched laws' changes, newest first, with Dutiva's analysis in the member's language and whether a person has reviewed it; sync reads the filtered feed completely in ascending id keyset pages before the replacement cache is written. | `Store` |

| `hr_records(kind, person_id)` / `hr_save_record(kind, id, person_id, values)` | A schema-driven kind's records (one person's, when given), newest first by its date; a new record or a change, checked against the kind's schema and queued. | `InvalidHr` (`no_kind`, `missing_answers`, `too_long`, `bad_date`, `bad_number`, `bad_status`, `bad_email`, `bad_person`, `not_allowed`) |

| `hr_organization()` / `hr_save_organization(o)` | The organization's settings as last synced; a change queued (name, legal name, website, industry, jurisdictions, language, modules, review and reminder days). | `InvalidHr` (`blank_name`, `bad_jurisdiction`, `bad_language`, `bad_module`, `bad_number`, `not_allowed`) |
| `hr_team()` / `hr_invitations()` / `hr_invite(email, role, modules, until)` / `hr_revoke_invitation(id)` | Online. The team and who is invited; open invitations are read in complete ascending id keyset pages and then shown newest-first; an invitation (whether its email went comes back); withdrawing one. | `InvalidHr` (`bad_email`, `bad_role`, `bad_module`, `not_allowed`), `Offline`, `Rejected` |
| `hr_set_member_role(id, role)` / `hr_set_member_scope(id, modules, until)` / `hr_remove_member(id)` | Online changes to a membership. | `InvalidHr` (`not_yourself`, `not_allowed`, `bad_role`, `not_found`), `Offline`, `Rejected` |
| `hr_billing_checkout(plan, period)` / `hr_billing_portal()` | Online: Stripe's addresses, to open in the browser. The plan changes when Stripe tells the server. | `InvalidHr` (`bad_plan`, `not_allowed`), `Offline`, `Server("billing_no_url")` |

| `hr_export()` | Everything the member may read in the organization, as JSON. Offline. | `InvalidHr("no_organization")` |
| `hr_support_request(category, subject, description, lang)` | Online: a request to Dutiva; its reference. | `InvalidHr` (`bad_category`, `blank_title`, `blank_note`), `Offline`, `Rejected` |
| `hr_memory_facts(scope, entity, lang)` / `hr_confirm_memory(id)` / `hr_correct_memory(id, words)` / `hr_forget_memory(id)` | Ellis's facts; confirming one it inferred, correcting its words, forgetting it; queued, each with its audit line. | `InvalidHr` (`legal_hold`, `not_found`, `not_allowed`, `blank_note`) |
| `hr_analytics(today)` | Every analytics figure as of the member's local day (`YYYY-MM-DD`). Offline; a figure whose module the member may not open is empty. | `InvalidHr` (`no_organization`, `not_allowed`, `bad_date`) |
| `hr_applications()` / `hr_set_application_status(id, status)` | The applications to the organization's postings, newest first (offline; empty without Hiring); moving one to a status the employer may set, queued and admitted by server revision comparison at the next sync. `application_status_choices(status)` (free) lists the choices: none for a withdrawn one. | `InvalidHr` (`not_allowed`, `not_found`, `bad_status`, `application_withdrawn`) |
| `hr_candidate_assessment(candidate)` | A candidate's screening, work sample, latest interview and scores, each `None` until the server has it. Offline; empty for anyone but owners and admins. | A store failure |
| `hr_export_document_pdf(id, lang)` | A signed document as a watermarked PDF, its copy stored and listed, the document marked exported. Online; owners and admins. | `InvalidHr` (`not_signed`, `export_limit`, `not_allowed`, `not_found`); `Offline`, `Rejected` |
| `hr_export_document(id, lang, format)` | Any document's current version, signed or not, as a watermarked `pdf` or `docx` (the web's document studio), past the device's guard and the server's claim; not stored. Anyone who may read documents. | `InvalidHr` (`not_found`, `bad_param`, `export_limit`, `not_allowed`); `Offline` only for the claim |
| `hr_document_exports(id)` / `hr_stored_export_link(export, lang)` | A document's stored copies, newest first (offline); a signed link to one, good for an hour (online, after the guard and the claim). | `InvalidHr` (`not_found`, `export_limit`); `Offline` |
| `hr_completion_record(id, lang)` | A signed document's completion record as text, after the guard and the claim. | `InvalidHr` (`not_signed`, `export_limit`) |
| `hr_signing_package(token)` | What a signing link opens: the document drawn, the signer's part, whether they may sign now and whose turn it is otherwise. No session. | `InvalidHr` (`bad_link`, `sign_limit`); `Offline` |
| `hr_signing_viewed(token)` | Notes on the trail that the signer opened it; best effort. | As above |
| `hr_sign_by_token(token, signed_name, png)` / `hr_decline_by_token(token)` | Signs (whether the document is now signed by everyone) or declines. | `InvalidHr` (`blank_name`, `too_long`, `no_signature`, `already_done`, `bad_link`, `sign_limit`); `Offline` |

A change is saved over the row as last read, so a column the app does
not edit survives the round trip. Every record view carries its sync state: `pending` until the server
accepts the change, or the server's refusal code. A refused change stays
on the device with its code; the next edit clears the code and queues it
again. A pull replaces the organization's rows of each kind with the
server's, except those still held on the device. Writes need owner or
admin (`is_org_admin`); the server's RLS decides every write regardless.
Sign-out wipes the memberships and records with everything else.
