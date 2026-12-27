# Devin: Library's backend (Supabase and Backblaze B2), built locally

Paste after `shared-rules.md` and `supabase-conventions.md`. Read the current Library validation record before starting. The founder
approved web-first work, with Android playback measurement deferred;
that is not a completed native playback gate. Local backend work must
respect the remaining build-order and founder authorization gates.

---

## Task

ADR-0028 step 4, prepared locally: Library's tables, RLS and sign-in in
its own Supabase project (Canada), and the file path to Backblaze B2
Canada East for encrypted chunks, so resumable uploads and sync of
ciphertext work end to end against a local stack and a local
S3-compatible store. Do not create a Supabase project or a B2 bucket.

## Repositories

- `martin.constantineau/dutiva-platform`: backend source is consolidated
  under `backends/`; Library's backend source belongs in
  `backends/library`, with the same layout as the other product backends.
  Read ADR-0028 in full, ADR-0029 (accepted; use the current `shelf@2`
  contract, not a new format), `core/dutiva-core/src/shelf_crypt.rs` and
  the `shelf` domain, and `docs/wiki/Store-and-Encryption.md`.

## Rules that decide the design

- **The server holds ciphertext only.** It never sees a key, a file
  name, a title, a thumbnail or a search term in the clear; metadata the
  server stores is encrypted on the device, except what quota and sync
  need (sizes, chunk counts, timestamps, opaque ids).
- **The app never holds a B2 key.** An edge function verifies the
  member's JWT and their quota, then returns short-lived presigned URLs
  per chunk; chunks go device to B2 directly.
- Supabase Storage is not used for chunks. ADR-0028 decision 11 names
  R2 as a possible fallback if B2's download terms do not hold up; it
  also records the Canadian-residency constraint. Do not change the
  provider or region without an explicit reconciliation and approval.
- No sharing and no public links in v1. 5 GB synced free; the quota
  counts what is stored. Local storage has no plan allowance; device and
  browser capacity/accepted import limits still apply. Over-quota uploads
  stop; existing content remains readable/downloadable and is never deleted.

## Work, one merge request each

1. **Schema**: items, chunks, manifests, devices and the recovery-code
   envelope (wrapped keys only), quota; RLS by `auth.uid()` with the
   enumeration test.
2. **`library-storage` function**: resumable upload sessions, presigned
   PUT and GET per chunk, a commit that checks every chunk landed and
   the quota held (refusal codes: `quota_exceeded`, `upload_incomplete`,
   `rate_limited`), deletion that removes the chunks from B2.
3. **Sync**: a change feed of items per member for a second device,
   applied once per `opId`.
4. **Local end to end**: a script that, against `supabase start` and a
   local S3-compatible server, uploads an encrypted file in chunks,
   resumes after a cut, downloads on a second device identity and
   decrypts to the same bytes.
5. **Export and erasure**: the member's ciphertext and manifests out;
   erasure removes rows and chunks, and a test proves no chunk is left.
6. **Founder actions**: the Supabase project in `ca-central-1`, the B2
   bucket in Canada East with its lifecycle rules, function secrets, the
   allow-list entry for `https://library.dutiva.ca/app`, and the legal
   review the ADR names before launch.

## Done

`supabase db reset`, RLS, function and end-to-end tests pass locally;
founder actions listed.
