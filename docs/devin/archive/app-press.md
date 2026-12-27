# Devin: Dutiva Press, over its fake, ready for its project

Paste after `shared-rules.md`.

---

## Task

Finish ADR-0022's client steps for `apps/press` (the core's `press`
domain, the six surfaces, Paige) over the in-memory fake, and make the
client ready for the day Press's Supabase project exists: the core's
requests match the backend written in `dutiva-canada/pr`, and a build
with `SUPABASE_URL` set leaves the testing build behind cleanly.

## Repositories

- `martin.constantineau/dutiva-platform` (write): `apps/press`, the core's
  `press*` modules, the bindings.
- `dutiva-canada/pr` (read-only): its specs, `docs/FACTS.md`, and the
  migrations and functions (the contract to match).

## Read first

`docs/wiki/Press-App.md`, `docs/wiki/Core.md` (Press), ADR-0019,
ADR-0022, ADR-0018 (Paige follows it), ADR-0027 decision 5 (the testing
build).

## Where it stands

Being built over `apps/press/test/fake_core.dart`. With no
`SUPABASE_URL` the app opens on an empty stand-in with a standing
notice that nothing is saved or sent; it holds no sample data. The
project waits on a paid Supabase plan.

## Work, one merge request each

1. **Build-order audit.** For ADR-0022's steps 3 to 6, list what is
   built (file, test) and what is not. Commit it to the wiki page.
2. **Contract match.** Compare every request the core's `press*` modules
   send (`/rest/v1/`, `/functions/v1/`, `/rpc/`, `/storage/v1/`) with
   the tables, columns, functions and refusal codes in `dutiva-canada/pr`.
   Write the table into the wiki; fix the client where the backend is
   right, and list for `backend-press.md` where the backend is missing
   something.
3. **What is not built**, from item 1, in order: the desk's records and
   their sync, the rules of decision 3 in the core, the six surfaces,
   Paige on ADR-0018 with its crisis rule, each over the fake with tests
   at phone and laptop, EN and FR, light and dark.
4. **Testing build to real build.** A test that a build with a server
   set carries none of the stand-in, and one that the stand-in never
   writes a verdict, a finding or a model's answer.
5. **Seen** on an Android emulator and in Chrome (testing build).

## Rules that bite here

- Pitches are sent from the person's own mail; the app never sends mail.
- The newsroom is plain HTML outside the app.
- Press is self-serve for any organization: sign-up, set-up, billing,
  help, export and leaving all work without Dutiva staff.

## Done

Pre-commit gate passes; the audit and contract tables are in the wiki;
the testing build is seen on an emulator and in Chrome.
