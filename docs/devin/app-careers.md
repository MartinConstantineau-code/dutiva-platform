# Devin: Dutiva Careers, the candidate app

Paste after `shared-rules.md`.

---

## Task

Carry Careers through ADR-0026's step 5, the cutover from the web's
candidate portal to `careers.dutiva.ca/app`: seen on a device and in the
browser, signed-in flows checked against HR's project names, and the
cutover plan ready.

## Repositories

- `martin.constantineau/dutiva-platform` (write): `apps/careers`, the core's
  `careers*` modules, the bindings.
- `dutiva-canada/hr` (read-only): the current candidate portal and the
  public job board, as the parity reference.

## Read first

`docs/wiki/Careers-App.md`, `docs/wiki/HR-App.md` (the applications
inbox), ADR-0026, ADR-0018, ADR-0027.

## Where it stands

Steps 0 to 4 are built: the inbox in HR's Hiring, the core's `careers`
domain in both bindings, the app with the board, applications, Claire,
the profile, the résumé read on the device, the tools and the
job-search agent set up here and run on the server. It runs on HR's
Supabase project and HR's accounts. The public job board stays crawlable
HTML on the site. The cutover is prepared, not done.

## Work, one merge request each

1. **Parity check** against the web portal; list any gap in the wiki.
2. **Seen on an Android emulator and in Chrome**: the board filtered, a
   posting, applying with the résumé read from a file, withdrawing,
   Claire (a crisis message reaching no model), the agent's settings,
   export, delete, sign-out; keyboard only once; both themes and
   languages. Screenshots.
3. **Links.** A web board link (`portalLink`) opens the right posting in
   the app; the old `dutiva.ca/careers/portal` redirect lands correctly.
4. **Gaps found**, with tests over the fake.
5. **Cutover plan** in the wiki: the order, what HR's project needs (the
   redirect allow-list entry is a founder action), the rollback.

## Rules that bite here

- A candidate's status words are the same on both sides
  (`CareersBoard.status`); only HR moves a status, never to withdrawn.
- Claire sees only the conversation and the profile parts the candidate
  shares. The job-search agent runs on the server, never in the app.
- One account per product: a candidate's Careers account is HR's
  project's account, and nothing joins it to another product.

## Done

Pre-commit gate passes; seen on an emulator and in Chrome; the cutover
plan is written.
