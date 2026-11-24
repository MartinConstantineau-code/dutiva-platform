# Devin: Dutiva HR, the native workspace to cutover

Paste after `shared-rules.md`.

---

## Task

Finish ADR-0020's build order for `apps/hr` so the native workspace
reaches full parity with HR's React workspace, is seen on a device and
in the browser at `hr.dutiva.ca/app`, and is ready for cutover. HR's
backend changes are `backend-hr.md`.

## Repositories

- `dutiva-canada/dutiva-platform` (write): `apps/hr`, the core's `hr*`
  modules, the bindings, the shared packages.
- `dutiva-canada/hr` (read-only): the React workspace
  (`src/features/app`) as the parity reference, `docs/CANONICAL_FACTS.md`,
  HR's specs.

## Read first

`docs/wiki/HR-App.md` (its "Not yet" section is the gap list),
`docs/wiki/Core.md`, `docs/wiki/Sync.md`; ADR-0019, ADR-0020, ADR-0021
(the Advisor), ADR-0018, ADR-0026 (the applications inbox in Hiring),
ADR-0027.

## Where it stands

Built over the fake with 80-odd widget tests: sign-in and the door,
people, cases, tasks, policies, compliance, notifications, the Advisor,
documents and signing (including the public `/sign/<token>` page),
hiring and the applications inbox, analytics, settings, billing, help,
export and deletion. Not yet: the web's on-device browser models
(captioning, transcribing; never the Advisor); the web's screen for an
organization's deletion; seen on a device; the web build served with
`/sign/*` and `/fr/sign/*` routed to the app's page.

## Work, one merge request each

1. **Parity table.** Walk the React workspace screen by screen and list
   each feature with its native counterpart (file and test) or "missing".
   Commit it to the HR wiki page. Every "missing" becomes an item below
   or a question for the founder.
2. **Organization deletion on the web build.** The native path exists;
   make the same screen work in the browser build, refusals and all.
3. **On-device captioning and transcribing in the browser**, if the
   parity table shows the workspace uses them, through
   `packages/dutiva_device_ai`; never for the Advisor.
4. **Missing features** from the table, smallest first, each over the
   core with its fake and tests (phone and laptop, EN and FR, light and
   dark, iOS platform).
5. **Seen on an Android emulator and in Chrome**, signing page included,
   keyboard-only pass. Screenshots.
6. **Cutover plan** in the HR wiki page: what is switched, in which
   order, how both workspaces keep working until the switch (backend
   changes must not break the React workspace), and the rollback.

## Rules that bite here

- Statutory estimates come from the core; the app never computes them.
- Roles and scopes come from the server; a role that may not act never
  sees the action.
- The Advisor's crisis turn gets HR's fixed reply and 9-8-8 everywhere.
- The HR app has no share target and never receives a carried memory.

## Done

Pre-commit gate passes; the parity table has no unexplained "missing";
the app is seen on an emulator and in Chrome; the cutover plan is ready.
