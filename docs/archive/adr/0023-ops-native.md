# ADR-0023: Dutiva Ops, native and self-serve, with Helm [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0053](../../adr/0053-ops.md).
**Date:** 2026-11-23
**Deciders:** Martin Constantineau (founder)
**Applies to:** Dutiva Ops: `apps/ops`, `dutiva-core`'s Ops domain, and
its backend in `dutiva-canada/ops`.
**Builds on:** [ADR-0019](0019-hr-press-ops-sentinel-native.md) (Ops on
the native platform, its own repo and project, no demo, the shared
look), [ADR-0018](0018-one-ai-pattern.md) (one AI pattern; its
decision 10 asks each product to adopt it),
[ADR-0022](0022-press-native.md) (Press, the pattern Ops follows),
[ADR-0008](0008-web-apps.md) (the web app at parity).

## Current reading

The Ops backend is live per ADR-0031. Product authority, organization scope, consultant expiry and fixed-precision amounts remain explicit. ADR-0034 governs autonomy: shared records, money and sends cannot act alone, and correspondence remains draft/log only. Own-cloud routing is an open platform-policy reconciliation. Production stand-ins are retired; test-only fakes are permitted.

The dated text below retains original rationale and decision history; explicitly superseded deployment and implementation descriptions are historical.

## Context

- Ops's repo (`dutiva-canada/ops`) holds a spec set (2026-10-31) and no
  code. The specs plan a React + Vite site with its own "dark console"
  design, admission gated by a config row (`ops_admission`, invite mode,
  seeded to Dutiva's own organizations, no public signup), an assistant
  named Helm, four modules (relationships, work, records, finance and
  governance) over about thirty-five tables, and eight workspace
  destinations.
- Since then: ADR-0019 put Ops on the native platform in the shared
  look; the founder's direction (2026-11-17, AGENTS.md) made every
  product self-serve, business-to-business included; Press (ADR-0022)
  set the pattern for a product carved out of the HR repo.

## Decision

1. **Self-serve for any organization.** Anyone signs in with an email
   code, creates their organization (they are its owner), invites
   their team, works, exports and leaves, without Dutiva. The specs'
   tenancy stands (every business row keys `organization_id`, members
   and roles in `organization_members`, Dutiva's own entities are
   organizations among others); `ops_admission` and the seeded orgs
   are dropped, and the door is Press's (claim waiting invitations,
   read the memberships, or create the organization). The specs' seven
   roles stay, the consultant's `granted_modules` and
   `access_expires_at` included: a consultant reads and drafts only in
   the modules granted, until the grant expires (RLS, not the app).
2. **The specs hold where the platform doesn't override them.** Their
   domain stands: the modules and their tables, lifecycles and RLS
   (ported per `DATA_MODEL.md` and `MODULES.md`), "the book of record,
   not an accounting package", "drafts and logs correspondence; never
   transmits", the audit trail, real data only. What changes: the
   client is a Flutter app on `dutiva-core`; the look is ADR-0017's
   shared base (`BRAND.md`'s dark console retires; Ops keeps its name);
   the sweep is scheduled by `pg_cron` in its own project, as Press's.
3. **Five destinations, Helm at the top of every page.** A phone's bar
   holds five (AGENTS.md rule 8): **Home**, **Relationships**, **Work**,
   **Records**, and **Entities**, where finance and governance meet on
   the entity both are keyed on (its parties, accounts, deals,
   commitments and decisions; its minute book, officers, shareholders
   and filings). Helm opens from a button at the top of every page, as
   Paige does (ADR-0022, decision 5 as amended); Settings opens from
   Home.
4. **Rules in the core.** The lifecycles and who may move them (tasks,
   plans, workflow runs, approvals, opportunities' stages, deals,
   commitments and capital calls, filings), recurrence, dedupe (a
   contact's `dedupeKey`, a document's content hash), what a consultant
   may reach, and every amount in fixed-precision decimal with its
   currency (AGENTS.md rule 6; one conversion path, no float) live in
   `dutiva-core`. The organization's records are cached on the device
   with the per-row revision outbox, as HR's and Press's are; signing
   out wipes them.
5. **Helm adopts ADR-0018.** He is "Helm" in both languages. He thinks
   on `dutiva` (`ops-ai`, which grounds on the organization's records
   under RLS), `device` or `own` (the member's own model, with their
   own key allowed, kept in the vault and sent only to that model); a
   local model sees Helm's rules, the conversation and the words, no
   record. A crisis turn never reaches a model: it gets Ops's fixed
   safety reply and the crisis card. The specs' grammar holds: drafts
   wait for a person, commit-tier actions render a confirm, what must
   not run is never a tool, and the member's tier (decided from their
   role on the server) chooses which tools the model is even told of.
6. **Nothing transmits.** Comms drafts and logs; a draft is handed to
   the person's own mail (`mailto:`), as Press's pitches are. The
   integrations seam stays specced and unconnected.
7. **Mobile first, and a web app**, as every app (AGENTS.md rules 7 and
   8; ADR-0008).

## Build order

1. This ADR; Ops's specs aligned to it in `dutiva-canada/ops`.
2. The backend in `dutiva-canada/ops`: the shared schema, the modules'
   tables, self-serve, RLS, tested on a local Postgres; applied once
   the project exists.
3. The core: domain `ops`, `Core::open_ops`, the door, the records and
   their sync, the rules of decision 4; both bindings.
4. `apps/ops`: the shell and the five destinations over a `CorePort`
   and an in-memory fake, phone and laptop, EN and FR, light and dark.
5. Helm (decision 5) and the sweep (`ops-sweep`).
6. Hardening; the project, live.

## Consequences

- Ops is reachable by anyone, so its RLS carries the weight the
  admission gate used to: a test enumerates what each role, a
  consultant out of scope and an expired grant can reach.
- Finance and governance share one destination; a module a consultant
  isn't granted is absent from it, not greyed.
- Until Press's and Ops's projects exist, both apps are tested only
  over fakes; going live is one step per product once the plan allows
  it.
