# Devin: Dutiva Ops, over its fake, ready for its project

Paste after `shared-rules.md`.

---

## Task

Finish ADR-0023's client steps for `apps/ops` (the core's `ops` domain,
the five destinations, Helm) over the in-memory fake, and make the
client ready for Ops's Supabase project: the core's requests match the
backend in `dutiva-canada/ops`.

## Repositories

- `martin.constantineau/dutiva-platform` (write): `apps/ops`, the core's
  `ops*` modules (`ops.rs`, `ops_finance.rs`, `ops_governance.rs`,
  `ops_helm.rs`, `ops_records.rs`, `ops_relationships.rs`,
  `ops_work.rs`), the bindings, `package:dutiva_l10n/ops.dart`.
- `dutiva-canada/ops` (read-only): specs, `docs/FACTS.md`, migrations
  and functions.

## Read first

`docs/wiki/Ops-App.md`, `docs/wiki/Core.md` (Ops), ADR-0019, ADR-0023,
ADR-0018 (Helm), ADR-0027 decision 5.

## Where it stands

Over `apps/ops/test/fake_core.dart`, through the `ops_workspace`
feature; reach comes from the membership and every rule is the core's,
including exact amounts. Finance and governance meet under Entities.
Drafts and invitations are handed to the person's mail. A build with no
server set is the testing build. The project waits on a paid plan.

## Work, one merge request each

1. **Build-order audit** of ADR-0023's steps 3 to 6 into the wiki.
2. **Contract match** between the core's `ops*` requests and
   `dutiva-canada/ops`: a table in the wiki; client fixes here, backend
   gaps listed for `backend-ops.md`.
3. **What is not built**, each over the fake with tests (phone and
   laptop, EN and FR, light and dark): Helm at the top of every page on
   ADR-0018 with its crisis rule; reach for a consultant with a scope
   and an expiry (a module not granted is absent, not greyed); filings
   whose status follows their due day as the core shows it.
4. **Testing build to real build**, as in Press: no stand-in in a build
   with a server; the stand-in writes no verdict.
5. **Seen** on an Android emulator and in Chrome.

## Rules that bite here

- Money is exact decimal from the core; the app never adds up a figure.
- No one sets a filing's displayed status; the core derives it.
- Ops is reachable by anyone, so the server's RLS carries the weight;
  the app never hides a rule the server does not also enforce.

## Done

Pre-commit gate passes; the audit and contract tables are in the wiki;
the testing build is seen on an emulator and in Chrome.
