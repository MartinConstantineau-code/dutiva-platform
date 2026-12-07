# ADR-0026: Dutiva Careers, the candidate portal as its own native app

**Status:** Accepted (2026-11-23). Build order steps 0 to 4 built
(2026-11-24): the HR app's applications inbox (`hr_applications.rs`,
`apps/hr/lib/applications.dart`); the core's `careers` domain
(`careers.rs`, `careers_resume.rs`, `application_status.rs`,
`careers_more.rs`, `careers_claire.rs`) in both bindings; and the app,
`apps/careers`, with Claire, the four tools and the agent's screens. Step
5 prepared, not done: `tool/deploy_careers_web.sh` and the HR repo's
routing for `/careers/portal`; the cutover waits for the app to be seen on
a device and its web build deployed.
**Amended 2026-11-24** by [ADR-0027](0027-one-project-app-subdomains.md): the app is served at `careers.dutiva.ca/app`; `dutiva.ca/careers/portal` redirects there.
**Date:** 2026-11-23
**Deciders:** Martin Constantineau (founder)
**Applies to:** a new app, `apps/careers`; `dutiva-core`'s new domain
`careers`; the careers portal and job board in `dutiva-canada/hr`
(`src/features/careers`), with its tables and edge functions.
**Builds on:** [ADR-0002](0002-identity-and-cross-domain-memory.md)
(one account per product),
[ADR-0008](0008-web-apps.md) (web apps at parity),
[ADR-0018](0018-one-ai-pattern.md) (one AI pattern),
[ADR-0019](0019-hr-press-ops-sentinel-native.md) (apps here, backends
in the product repo; no demo in any app),
[ADR-0020](0020-hr-native-workspace.md) (its decision 10: "the careers
portal stays on the web until its own app").

## Current reading

ADR-0027 governs the current careers.dutiva.ca/app address. The accepted HR/Careers account/backend arrangement in decision 2 is an explicit existing exception to general product isolation, with separate app vaults and candidate/employer access boundaries. Its continued scope must be decided against the standalone-product direction; do not migrate or merge identities without approval. ADR-0034's final consent amendment governs auto-apply; earlier retirement text is superseded. ADR-0031 governs the product facade.

The dated text below retains original rationale and decision history; explicitly superseded deployment and implementation descriptions are historical.

## Context

- **The portal is the last React app in the HR repo.** The workspace
  was removed on 2026-11-23 (`dutiva-canada/hr` `f9a4b38`). Still
  there, about 7,100 lines in `src/features/careers` and 333 strings
  in `src/i18n/messages/careers`, are two parts:
  - **The public job board.** `/careers`, `/careers/jobs/:id` and the
    French pair `/fr/carrieres/...`. No sign-in. It is prerendered with
    `JobPosting` structured data so search engines and job aggregators
    pick the postings up.
  - **The candidate portal.** Everything under `/careers/portal`, behind
    a sign-in: a profile and résumé (the résumé is parsed in the browser
    to prefill the profile), applying to a posting, tracking and
    withdrawing applications, four AI tools (tailor a résumé, write a
    cover letter, score a match, prepare for an interview), Claire the
    search coach, the job-search agent, and settings (language, theme,
    sign-out, deleting the profile).
- **Its backend lives in HR's Supabase project.** The tables are
  `candidate_profiles` (the résumé is its `resume_text`; migration 0153's
  `candidate_resumes` is not on the live project), `candidate_applications`,
  `candidate_agent_settings`, `candidate_discovered_jobs`,
  `candidate_external_applications`, `candidate_chat_threads`,
  `candidate_chat_messages` and `candidate_ai_usage`. There is also the
  `public_job_postings` view over `hr_job_postings`, and two edge
  functions, `candidate-ai` and `candidate-job-agent`. RLS gives each
  candidate their own rows. Members of an organization can read the
  applications to their own postings.
- **The job-search agent is the server's.** A candidate who opts in
  names the Greenhouse and Lever boards to watch. Each night the server
  finds postings, scores them, prepares a package, and either queues it
  for review or submits it through Greenhouse's API, up to a daily cap.
  The log never reports a submission that did not happen
  (`docs/CANDIDATE_JOB_AGENT.md` in the HR repo).
- **Gaps today:**
  - Claire has no crisis rule. `candidate-ai` passes every turn to a
    model, although a job search is a hard time for many people.
  - A candidate cannot export their data. They can only delete it.
  - The native HR app has no applications inbox. Its Hiring module
    reads postings, `hr_candidates` and assessments, but not
    `candidate_applications`. Since the cutover, an employer has no
    screen to see who applied through the board or to move an
    application along.
- **The founder's direction (2026-11-22, ADR-0020):** the careers portal
  becomes its own app.

## Decision

1. **Its own app, for candidates only.** The app is Dutiva Careers,
   `apps/careers`, a Flutter app on `dutiva-core` like the others. It
   ships for phone, tablet, laptop and the web (ADR-0008). Employers
   stay in `apps/hr`: the employer door (`/employer`) and anything an
   organization does with an application belong there, never here.
2. **Part of the HR product, on HR's project.** Careers is the
   candidate side of Dutiva Web, so it uses HR's Supabase project and
   HR's accounts (ADR-0002: one account per product). The backend stays
   in `dutiva-canada/hr`, and no rows move. A person who is both a
   candidate and an organization member has one account there. The two
   apps still sign in on their own and share no keychain group, app
   group or container. Carrying memories (ADR-0002) does not apply,
   since Dutiva Web never receives a carried item.
3. **A domain of its own in the core.** `Core::open_careers` opens the
   domain `careers`. A candidate's records belong to that person, not
   to an organization, so they get their own vault and store. They are
   kept apart from the `hr` domain's organization cache, even on a
   device that has both apps. The core caches the profile, résumés,
   applications, the agent's settings and log, and the postings last
   read, so the app opens and reads offline. Writes (profile, résumés,
   applying, withdrawing, the agent's settings, skipping a package) go
   through the outbox, and the server's RLS decides. Signing out wipes
   the domain.
4. **Rules in the core:**
   - which fields a profile needs, and their bounds (the web's
     `clampYearsExperience`);
   - the application statuses and what each one allows (a terminal
     status cannot be withdrawn);
   - the board's filters;
   - whether a posting is still open;
   - turning a PDF or DOCX résumé into text and prefilling the profile
     from it. This sits behind a Cargo feature (`resume`) so a watch
     leaves it out.

   The words for a status are shared with `apps/hr`, so both sides
   describe an application the same way.
5. **A candidate sees only their own side.** The app shows an
   application and its status. It never shows the employer's
   `hr_candidates` record, notes, assessment or scores: the assessment
   stays for owners and admins only (ADR-0020, `hr_hiring.rs`). Rule 3
   holds: the app drafts and reads. A match score is the server's, and
   so is everything the agent decides.
6. **The public board stays crawlable HTML.** Search engines and job
   aggregators cannot read a Flutter web build. So the board's pages
   stay prerendered with `JobPosting` data, in both languages, and move
   with the marketing site to the website repo (ADR-0020, decision 10).
   Inside the app the board is native: browse, filter, open a posting,
   apply. A posting's Apply opens the app: on the web at its posting,
   on a phone through an app link when the app is installed.
7. **Original portal route (superseded by ADR-0027): `/careers/portal`.** It replaces the React
   portal at the same paths, so links in sent emails keep working. Like
   `/app`, it is an installable, offline web app with its own
   permissions policy (ADR-0008, `tool/check_pwa.dart`).
8. **Claire and the tools adopt ADR-0018:**
   - `dutiva` is `candidate-ai`.
   - Claire runs in all three places (`dutiva`, `device`, `own`) and
     sees only the conversation and the parts of the profile the
     candidate chooses to share. Following ADR-0015 and ADR-0021,
     `device` and `own` conversations stay in the vault, and an own
     cloud key is typed by the candidate and kept the same way.
   - The four tools run on `dutiva` first, since they tailor documents
     from the profile. A later amendment may let them run on a local
     model.
   - Every tool keeps the rule that it never invents experience. The
     core puts that rule in every turn it builds.
   - **A crisis turn never reaches a model.** In any of the three
     places, the core's crisis rule answers with HR's fixed safety
     reply and the 988 card. This closes today's gap.
   - Claire keeps no memory in this ADR.
9. **The job-search agent stays on the server.** The app offers its
   settings, Run a search now, the log, and approving or skipping a
   package. `auto_submit` is offered only after the candidate opts in,
   in words that say it applies on their behalf up to their cap.
   (Amended 2026-11-27 by [ADR-0034](0034-assistant-autonomy.md):
   `auto_submit` runs only on the candidate's recorded consent, in its
   own words and up to the limit they agreed to; the server's check holds
   it.)
   Nothing about the agent runs on the device.
10. **Self-serve, closed.** Sign-up is open, by email code or link,
    with no invite. The app adds an export of everything the candidate
    has: profile, résumés, applications, the agent's log and Claire's
    conversations, as JSON and PDF. Deleting the profile stays.

    **Amended 2026-11-24:** the export is one JSON file for now; a PDF of
    it waits for the document renderer to leave HR's workspace feature, so
    Careers does not carry the HR workspace to print one.
    Withdrawing an application stays. Help is offered in the app and
    never required.
11. **Everything else, as every app.** Bilingual: the web's 333
    strings are ported into `package:dutiva_l10n/careers.dart`, and new
    French is marked `[FR self-authored]`. The shared look applies
    (ADR-0017) and the native feel (AGENTS.md rule 8). There is no demo
    in any build (ADR-0019). A widget test drives the app over a
    `CorePort` fake at phone and laptop sizes, in EN and FR, light and
    dark.
12. **Retirement.** Once the app reaches the portal's features, the
    React portal (`src/features/careers/portal`, `careersSurface.tsx`'s
    portal half) is deleted from the HR repo. The public board's pages
    leave with the marketing site. `candidate-ai`, `candidate-job-agent`
    and the tables stay in `dutiva-canada/hr`.

## Build order

0. **The HR app's applications inbox**, in `apps/hr`'s Hiring. This is
   ADR-0020's parity, not this app's, and it comes first because
   employers have nothing today. It reads `candidate_applications` for
   the organization's postings and moves an application through the
   employer's statuses, with the core's status rules shared as in
   decision 4.
1. **The core.** The domain `careers`: `Core::open_careers`, sign-in,
   the profile and its résumé, applications, the board and sync, and the
   `resume` feature. Both bindings. Tested in Rust against a fake
   server.
2. **The app.** The board, a posting, applying, applications, the
   profile and résumé, settings, export and deletion. Then the web
   build at `/careers/portal`.
3. **Claire and the four tools** on ADR-0018, with the crisis rule.
4. **The job-search agent's screens.**
5. **Cutover.** The app is checked on devices, the web build goes live
   at `/careers/portal`, and the React portal is deleted.

## Consequences

- The core gains a fourth domain, and its first with two apps on one
  product's project, both signing in separately.
- AGENTS.md rule 5 gains Claire as an exception, on the same terms as
  Tally and the Advisor.
- `candidate-ai` gains the server-side crisis check, so the `dutiva`
  place refuses the same turns the core does.
- Until the cutover, the React portal and the app run side by side, and
  backend changes must keep both working.
- **Open, for the founder:**
  - the app's name;
  - whether it ships to the stores with the HR app, or on the web first
    while Android and iOS stay on hold (ADR-0020, amended);
  - whether Claire's tools should also run on a local model from the
    start.
