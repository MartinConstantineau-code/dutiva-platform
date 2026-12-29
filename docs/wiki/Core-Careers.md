# Core product rules: Careers

Carrières keeps a candidate’s own profile and applications separate from an employer’s records. The reference below describes how those rules are enforced, including what requires a connection. See [Carrières](Careers-App.md).

## More technical details

## Contents

- [Careers](#careers)

## Careers

Dutiva Careers (ADR-0051) is the candidate's side of Dutiva Web: HR's
project and HR's accounts, in a vault and a sign-in of its own
(`CareersCore::open`), apart from the HR app's even on one device. Its
records are the person's own, never an organization's. Internally,
Careers' crate-private implementation context borrows the shared core but
exposes only the shared store, session/model services and Careers' remote;
it never dereferences to the whole core.

| Method | Does | Fails with |
|---|---|---|
| `careers_profile()` / `careers_save_profile(profile)` | The candidate's profile as last read (`None` before the first save); saving it, queued, its id kept across saves. | `SignedOut`; `InvalidCareers` (`blank_name`, `bad_email`, `bad_url`, `bad_work_authorization`, `too_long`) |
| `careers_board(filter, today)` / `careers_board_facets(today)` / `careers_posting(id)` | The board as last read: the postings open on `today` (a closing day not past), filtered and sorted as the web board does; the filters' choices from what is open; one posting. Offline. | A store failure |
| `careers_applications()` | The candidate's applications, newest first, a draft first of all; each with its posting's title while it is on the board, and whether it may be withdrawn. | A store failure |
| `careers_apply(posting, cover_letter, resume, today)` | Applies to an open posting, once; an empty résumé sends the profile's. Queued; inserted at the next sync through an operation-identified server receipt, so a lost response retries exactly. | `InvalidCareers` (`no_profile`, `no_posting`, `posting_closed`, `already_applied`, `blank_resume`, `too_long`) |
| `careers_withdraw(id)` | Withdraws one not yet closed, queued; the server compares the row revision before admitting the status change. | `InvalidCareers` (`not_found`, `application_closed`) |
| `careers_export()` / `careers_delete_profile()` | Everything the candidate owns as one JSON file: after a best-effort sync, the server's profile, applications, discoveries, packages, settings and Claire conversations read page by page, plus device-only Claire conversations and whether local changes were still refused or unsent; deleting the profile and its applications (online), then this device's copy. | `InvalidCareers("no_profile")`; `Offline`, `SignedOut`, `Rejected` |
| `careers_delete_account()` | Online: deletes the candidate's own HR/Careers account through `delete-personal-account`, then wipes this device. Organization-owned records stay with their organizations. | `InvalidCareers` (`last_owner`, `not_careers`); `Offline`, `SignedOut`, `Rejected` |
| `careers_agent_settings()` / `careers_save_agent_settings(s)` | The agent's settings as last read (the web's defaults before the first save), with the candidate's consent to applications sent in their name (when, and the daily limit agreed to; read only); saving them, queued. `auto_submit` saves only while that consent stands and never above its limit: raising the limit asks again. | `InvalidCareers` (`bad_autonomy`, `bad_board`, `bad_number`, `too_long`, `consent_needed`) |
| `careers_consent_auto_submit(version, daily_cap)` / `careers_withdraw_auto_submit()` | The candidate agrees, in the consent words of `version` (`AUTO_SUBMIT_CONSENT_VERSION`, the app's `CareersAgent.consentVersion`), to applications sent in their name up to `daily_cap` a day: `auto_submit` on at that limit, the consent kept with the settings (queued; the server's check holds the same rule). Withdrawing goes back to `review` and clears it. Each noted in the assistant's log. | `InvalidCareers` (`bad_consent`, `bad_number`); `SignedOut` |
| `careers_agent_applications()` / `careers_agent_skip(id)` / `careers_agent_submit(id)` / `careers_agent_scan()` | The packages it prepared, newest first, read page by page; skipping exactly a waiting one (queued); approving exactly a waiting one (online: the server sends it or marks it for applying by hand); a search now (online, rate-limited by the server). | `InvalidCareers` (`not_found`, `application_closed`); `Offline`, `Rejected` |
| `careers_tool(tool, title, description, requirements, resume, lang)` | One of `tailor-resume`, `cover-letter`, `match-score`, `interview-prep` on `candidate-ai` (online), over the résumé given or the profile's. | `InvalidCareers` (`unknown_tool`, `blank_resume`, `blank_job`, `too_long`); `Rejected` (`daily_limit`) |
| `careers_claire_brain()` / `set_careers_claire_brain(b)` / `careers_claire_shares_profile()` / `set_careers_claire_shares_profile(on)` / `careers_claire_own_model()` / `set_careers_claire_own_model(url, model, key)` / `clear_careers_claire_own_model()` / `careers_claire_own_probe(url, key)` | Where Claire thinks on this device, whether a local model reads the profile, and the candidate's own model (`https`, or `http` at a private address). | `Rejected` (`unknown_brain`, `no_own_model`, `bad_address`, `not_private`, `needs_key`) |
| `careers_claire_threads()` / `careers_claire_messages(id)` / `careers_claire_refresh()` / `careers_claire_send(thread, text, lang)` / `careers_claire_local_turn(…)` / `careers_claire_local_answer(…)` / `forget_careers_claire_thread(id)` | Claire's conversations and a turn on her place; a crisis turn answered here with the fixed reply, sent nowhere. | `Rejected` (`empty_message`, `message_too_long`, `bad_language`, `thread_not_found`, `use_device`, `daily_limit`); `Offline` |
| `careers_read_resume(name, bytes)` / `careers_prefill_profile(profile, read)` | Free functions (feature `resume`): a PDF, Word or text file's words read into the profile's fields, on the device; the profile with them, filling only empty fields. | `InvalidCareers` (`unsupported_file`, `file_too_large`, `unreadable_file`) |

A sync reads the profile by the signed-in user, the applications by that
profile (a candidate who is also an organization member reads its
applicants too under RLS, so the filter keeps only their own), and every
posting from `public_job_postings` in ascending id keyset pages, salaries
cast to text. PostgREST can cap one response below the requested page size;
only an empty page ends the read, and malformed or duplicated cursor evidence
fails closed rather than replacing the board with partial history. Sign-out
wipes it all.
