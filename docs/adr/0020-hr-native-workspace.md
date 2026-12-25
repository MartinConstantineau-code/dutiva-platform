# ADR-0020: HR's whole workspace, native, and the React app retired

**Status:** Accepted (2026-11-22). See the cutover amendment and ADR-0027 for the subsequent deployment decision; current implementation verification is separate.
**Amended 2026-11-24** by [ADR-0027](0027-one-project-app-subdomains.md): the app moves to `hr.dutiva.ca/app`; `dutiva.ca/app` redirects there.

**Amended 2026-12-12:** decision 8's template count is corrected to the authored catalogue's 50, including T17–T20; the platform core now ships those four rather than leaving them in the React app's custom-template module.
**Date:** 2026-11-22
**Deciders:** Martin Constantineau (founder)
**Applies to:** `apps/hr`, `dutiva-core`'s HR domain, and
`dutiva-canada/hr` (HR's backend and the React app it retires).
**Builds on:** [ADR-0019](0019-hr-press-ops-sentinel-native.md) (HR on
the native platform, one product per repo, no demo in any build),
[ADR-0018](0018-one-ai-pattern.md) (one AI pattern),
[ADR-0008](0008-web-apps.md) (the web app at parity),
[ADR-0005](0005-local-first.md) (local-first),
[ADR-0002](0002-identity-and-cross-domain-memory.md) (one account per
product).

## Current reading

The November 23 cutover amendment is historical; ADR-0027 governs the current HR host at hr.dutiva.ca/app and redirects. ADR-0031 governs the product facade; ADR-0021 names Ellis and limits own/device model context and writes. The server remains the authority for organization membership, roles, scope and writes. Offline authorization revocation and stale-cache treatment are enforced locally when current membership evidence is synchronized: dropped organizations lose their cached rows, queued-write state and organization-scoped assistant proposals in the membership-replacement transaction, as verified in [validation 0256](../validation/0256-membership-revocation-stale-cache.md). This does not replace server RLS or the other authorization checks still owed for direct server admission.

The dated text below retains original rationale and decision history; explicitly superseded deployment and implementation descriptions are historical.

## Context

- **The React workspace is large and mostly real.** About 129,000
  lines under `src/features/app`, 248 migrations, 46 edge functions and
  about 4,500 workspace strings. Most modules read and write Supabase
  under row-level security keyed on the organization; CRM alone keeps
  its data in the browser.
- **About half of it is not HR.** Finance, revenue, CRM, operations,
  comms, governance, security and specialists are the business
  functions ADR-0019 carves into Ops and Sentinel.
- **Beside the workspace** the repo carries the marketing site
  (landing, pricing, guides, legal, SEO), the candidate careers portal,
  and the Invest, press and health portals.
- **The founder's direction (2026-11-22):** build the native HR app
  end to end, at full parity before it ships, then retire the React
  workspace; HR modules only; the careers portal becomes its own app
  later; the marketing site moves to its own website repo.

## Decision

1. **HR modules only, all of them.** The native app carries Home (the
   command centre), the Advisor, People (profiles, notes, leaves,
   onboarding, reviews, expiries), Cases, Tasks and the calendar,
   Policies, Compliance (score, findings, obligations), guided
   Workflows, Documents (the template library, generation, versions,
   native signing, DOCX and PDF export), Knowledge and law changes,
   Hiring, Wellbeing, the Communications log, Compensation, Analytics
   over those, Memory, Settings (team, roles and module scopes,
   organization profile, modules, billing, AI models), Support and
   notifications. Finance, revenue, CRM, operations and comms wait for
   Ops; security waits for Sentinel. They stay in the React app until
   then.
2. **Full parity before it ships.** No store release and no cutover
   until every module in decision 1 is native. The React workspace
   stays live meanwhile.

   **Amended 2026-11-23 (the founder's decision):** every module in
   decision 1 is native, and the web cutover happens now, before the app
   is seen on a device or used against the live server: `dutiva.ca/app` (the HR site's address; there is no `hr.dutiva.ca`)
   serves the native web app and `/workspace` links redirect there.
   Android and iOS are on hold; no store release yet. Until decision 10
   is finished, the public signing page (`/sign/<token>`) stays on the
   React app, and the React workspace's code stays in the repo, no
   longer reached.
3. **HR keeps its Supabase project.** Same tables, same RLS, same edge
   functions; the backend stays in `dutiva-canada/hr`. Nothing is
   copied. The app talks to it through the core (`Core::open_hr`,
   domain `hr`), never directly.
4. **An organization's records, cached on the device.** HR data is an
   organization's, shared by its members under RLS, not one person's.
   The core keeps the active organization's records the member may read
   in the encrypted store, so the app opens and reads offline. Writes
   are drafted locally and sent through the per-row revision outbox
   (the client's id is the idempotency key); the server's RLS and RPCs
   decide, and a refusal comes back to the row. Switching organization
   keeps each organization's rows apart by `organization_id`; signing
   out wipes them.
5. **Rules in the core.** Roles and module scopes (what a member may
   see and do), the compliance score, statutory estimates, the guided
   workflows' engine and data, document merge fields, plan limits as
   the client shows them, and the crisis check all live in
   `dutiva-core`. The server stays the authority on every write.
6. **Sign-in as everywhere.** An email code or link, with the
   `/employer` door's steps in the core: claim invitations, read the
   membership, create the organization (self-serve), or join the
   waitlist when capacity says so.
7. **The Advisor adopts ADR-0018.** `dutiva` is `advisor-chat`, with
   its server-built response (route, jurisdiction, risk, legal basis,
   retrieval, proposed actions). `device` and `own` run a local model
   on a turn the core builds; those conversations stay in the vault;
   an own cloud key is allowed, kept the same way. A crisis turn never
   reaches a model: the core's crisis rule gives HR's fixed safety
   reply and the 988 card. Proposed actions run only after the member
   confirms, each written through the server.
8. **Documents.** The 50 authored bilingual templates ship as data;
   the core fills merge fields and renders DOCX and PDF (behind a
   feature, so a watch leaves it out). Signing uses the existing
   signing RPCs; a signer opens `/sign/<token>` in the HR web app
   without an account.
9. **Self-serve gaps closed.** A full workspace export and the
   organization's own deletion, both from Settings, join the app; a
   member can leave an organization.
10. **Retirement.** At cutover the HR web app (the Flutter build,
    ADR-0008) serves the workspace and `/sign/<token>`; the React
    workspace (`src/features/app`) is deleted; the marketing site moves
    to its own website repo, where any demo may live; the careers
    portal stays on the web until its own app
    ([ADR-0026](0026-careers-native-app.md)); `dutiva-canada/hr` keeps
    HR's backend, fact sheet and specs.

## Build order

1. Core: domain `hr`, `Core::open_hr`, sign-in and the organization
   door, memberships, roles and scopes, the store's HR tables, and sync
   for people and cases. Both bindings. The app's sign-in, organization
   and People and Cases over it.
2. Tasks, policies, compliance, notifications, Home.
3. The Advisor on ADR-0018.
4. Documents and signing; guided workflows; knowledge.
5. Hiring, wellbeing, communications, compensation, analytics, memory.
6. Settings, billing, support, export and deletion.
7. The web build and `/sign/<token>`; seen on devices; cutover.

## Consequences

- The core's notion of a product grows a third domain; checks that
  assumed "not Invest means Wellness" become explicit.
- HR's records are an organization's, so the core gains organization
  scope beside the person's own.
- The React workspace and the app run side by side until cutover;
  backend changes must keep both working.
