# Devin: HR's Supabase backend (HR and Careers)

Paste after `shared-rules.md` and `supabase-conventions.md`.

---

## Task

Reshape HR's backend for the native workspace and Careers (ADR-0020
step 3 of ADR-0019's order): serve every request the core's `hr*` and
`careers*` modules send, keep the React workspace working until
cutover, take demo mode out, and leave the repo holding HR only.

## Repositories

- `dutiva-canada/hr` (write): `supabase/migrations`, `supabase/functions`,
  `docs/CANONICAL_FACTS.md`.
- `martin.constantineau/dutiva-platform` (read-only): the contract, in
  `core/dutiva-core/src/hr*.rs`, `careers*.rs`, `application_status.rs`,
  and the fakes `apps/hr/test/fake_core.dart`,
  `apps/careers/test/fake_core.dart`; ADR-0019, ADR-0020, ADR-0021,
  ADR-0026, ADR-0027; `docs/wiki/HR-App.md`, `docs/wiki/Careers-App.md`.

## Where it stands

HR's project is live and serves the React workspace. The native apps
are built over fakes. Function names the core already uses include
`advisor-chat`, `send-org-invite`, `send-signing-invite`,
`record-export`, `hr-document-exports`, `create-support-ticket`,
`create-checkout-session`, `create-portal-session`, `candidate-ai`
(`match-score`, `cover-letter`, `interview-prep`, `tailor-resume`) and
`candidate-job-agent`; confirm each by grepping the core. Tables include
`organizations`, `organization_members`, `organization_invitations`,
`org_invites`, `hr_generated_documents`, `hr_document_recipients`,
`hr_document_signatures`, `hr_authenticity_scores`,
`candidate_profiles`, `candidate_applications`, `ai_model_providers`,
`ai_model_routes`.

## Work, one merge request each

1. **Contract audit** of every call, table, column and refusal code the
   core and the fakes use; present, missing, or different, with the file.
2. **Missing pieces** from the audit, each without breaking the React
   workspace (its tests stay green).
3. **Organization scope in RLS**: memberships, roles and scopes; the
   enumeration test for every role, a reader, a stranger, an
   out-of-scope manager; a candidate reaching only their own profile
   and applications and never an employer's records.
4. **Self-serve gaps**: sign-up, creating an organization, billing
   through checkout and the portal, help, export and deletion, all with
   no staff step. An owner deleting an organization with a live paid
   plan is refused with a code.
5. **The Advisor** (ADR-0021): the server decides what `dutiva` sees;
   providers and routes registered by staff, refused over plain http;
   a crisis turn gets HR's fixed reply and 9-8-8, no model.
6. **Demo mode out** of the backend (ADR-0019); anything Press, Ops or
   Sentinel left in this project listed for removal, with no
   cross-product path remaining.
7. **Founder actions**: migrations, functions, and the redirect
   allow-list entries for `https://hr.dutiva.ca/app` and
   `https://careers.dutiva.ca/app`.

## Rules that bite here

- Statutory estimates and authenticity scores are server or core
  results; no client policy writes them.
- An application's status is moved only by the employer, never to
  withdrawn; only the candidate withdraws.
- The public signing page needs no account and is limited by token.

## Done

`supabase db reset`, function and RLS tests pass; the React workspace's
tests still pass; the audit has no unexplained gap; founder actions
listed.
