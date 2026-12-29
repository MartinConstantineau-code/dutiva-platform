# Hosted-Supabase decommission runbook

**Status:** active operational procedure; **no product is currently deletion-ready**
**Package:** [Backend architecture index](../architecture/backend/README.md)
**Machine-readable matrix:** [supabase-decommission-matrix.json](supabase-decommission-matrix.json)
**Runtime scaffold:** [backends/compat/README.md](../../backends/compat/README.md)
**Decision frame:** [ADR-0045](../adr/0045-local-first-storage-backend.md) (successor to archived ADR-0040) and the [migration plan](../plans/supabase-migration.md)

This runbook governs deletion of hosted Supabase projects for every product
except HR, plus HR's theoretical path. It exists because the founder intends
to delete the hosted projects. The matrix is the machine-checkable truth; this
document is the human procedure around it. Where they disagree, the matrix
wins and this document is corrected in the same change.

## 0. Read this first

### 0.1 The two deletion paths (founder sequencing decision, 2026-12-28)

This runbook's full four-phase procedure below is the **full-preservation
path**: it treats hosted data and production behavior as things that must
survive deletion intact. On 2026-12-28 the founder established the facts that
select a different, narrower path for every non-HR product:

1. **Nothing is launched.** No real users depend on any non-HR product;
   deletion harms no members.
2. **No valuable hosted data.** The founder confirmed there is no personal or
   test content in the hosted projects worth exporting. The export phases of
   the full-preservation path are therefore optional insurance, not a gate.
3. **Cost is a configuration choice, never an architectural requirement
   (refined 2026-12-28, same conversation).** Every product must always
   have a complete, working zero-cost configuration — no paid always-on
   server, no paid managed database *is required for anything to function*.
   Paid services are legitimate convenience substitutions along documented
   seams, adopted over time at the founder's discretion, and both modes may
   coexist simultaneously (example: the marketing site may stay on a paid
   hosting plan for convenience while the personal products run local-first
   at zero cost). The test is architectural: removing every paid service
   must degrade convenience, never existence. Under this rule the
   self-hosted compatibility runtime in `backends/compat/` remains a
   fallback insurance artifact rather than the critical path.
4. **Deletion timing is per-product, after local-first works.** A product's
   hosted project may be deleted once that product demonstrably runs
   local-first with no account and no hosted dependency. Local-only operation
   for a transition period is explicitly acceptable; sync between devices
   returns later through free-tier or member-owned storage.
5. **Personal products move toward accountless local-first operation**,
   endorsed by the founder subject to being designed well — the design work
   is part of the Library pilot, not an afterthought.

Under this decision, the live prerequisites before deleting a pre-launch
hosted project shrink to: **retire active dependencies that would keep
calling the dead project** (schedulers, crons, webhooks, deployed clients —
the invest Vercel cron is the known example) and **confirm nothing
public-facing depends on it**. The matrix's seven base blockers remain the
correct criteria *if full behavior preservation is ever required* — for
example if a product launches before its project is deleted, or if the
founder's facts above stop being true. They are not gates on pre-launch
deletion. `deletion_ready` in the matrix deliberately stays `false`: it means
"full behavior preservation is proven," and the tooling does not confuse that
with "safe to delete a pre-launch project."

### 0.2 The full-preservation baseline

Every non-HR product except Library is in state
`compatibility-scaffolded-cutover-blocked`: the self-hosted compatibility
runtime exists as a validated scaffold, but no live export, restore
rehearsal, Docker bring-up, or client cutover has ever been proven. Library
is `no-hosted-project-pilot-not-launched` — there is nothing to delete. HR
is `theoretical-path-only-do-not-delete` and must not be touched.
`deletion_ready` is `false` for every product in the matrix, and the tooling
is deliberately unable to produce `true` statically: readiness can only be
established by closing each blocker with dated operational evidence.

The blockers are not paperwork. Each one names a way the deletion destroys
member data or product behavior:

| Blocker | What deletion would lose without it |
|---|---|
| `live_export_restore_unproven` | Everything. No proof the export captures the project or that a restore boots. |
| `client_endpoint_redeploy_required` | Every signed-in client keeps pointing at a dead URL; the product is down. |
| `edge_secret_transfer_unverified` | AI/provider keys, VAPID keys, webhook secrets — functions boot but fail closed. |
| `smtp_auth_redirect_unverified` | Sign-in email delivery and magic-link redirects. |
| `storage_object_migration_unverified` | Object bytes (invest-chat, press-assets, community-media). |
| `cron_vault_configuration_unverified` | Sweeps never fire: verdicts, feeds, moderation, notifications silently stop. |
| `production_runtime_evidence_missing` | No proof the compose stack even boots — Docker evidence does not exist yet. |
| product-specific | Invest: the Vercel cron `deploy/api/cron/invest-sweep.js` must be retired or it double-fires. Wellness: realtime socket smoke plus push/AI keys. Press/Ops/Sentinel: organization workflow smoke. |

## 1. The machine-checkable surface

```sh
py -3 tool/backend_compat.py check     # static validation, exit 1 on error
py -3 tool/backend_compat.py matrix    # print the matrix
py -3 tool/backend_compat.py inventory --product <name>
```

- `docs/operations/supabase-decommission-matrix.json` is committed and compared
  byte-for-byte by `check` and by `tool/backend_compat_test.py` in CI. Any
  migration, function config, cron schedule, bucket, vault-secret admission or
  blocker-set change is a reviewable diff.
- Rendered runtimes are regenerable: `py -3 tool/backend_compat.py render`.
  Staleness of any rendered file (compose, policy, import map, scripts,
  vendored upstream files) is a `check` error.
- SQL-proven already (disposable PostgreSQL, recorded in
  `docs/validation/0260-supabase-compat-scaffold.md`): the full migration
  chains apply; the portable sweep/cron endpoint-admission matrices refuse
  plaintext widening, query strings, whitespace secrets and arbitrary hosts.

## 2. Per-product cutover procedure

Run this per product, one at a time, in an order the founder chooses. Library
is the natural first rehearsal because losing it costs the least; it is also
the ADR-0045 pilot. Do not parallelize first cutovers.

### Phase A — build the runtime evidence (no live data yet)

1. On a machine **with Docker** (this scaffold's authoring machine does not
   have it — `production_runtime_evidence_missing` exists precisely because no
   compose bring-up has ever been run):
   `py -3 tool/backend_compat.py render <product>`
2. `py -3 tool/backend_compat.py init-env backends/compat/rendered/<product> --public-url http://127.0.0.1:<port>`
   (loopback HTTP is allowed only for local rehearsal; production requires HTTPS).
3. `docker compose up -d` in the rendered directory; wait for healthy.
4. `python3 scripts/smoke.py --url http://127.0.0.1:<port> --env .env --manifest runtime-manifest.json` —
   boundary smoke only. Record the output.
5. Exercise the product's deep workflows against the scratch stack with
   synthetic data: sign-in, sync write/read, verdict-producing edge paths,
   one sweep tick, one realtime subscription where applicable
   (`realtime_community_requires_socket_smoke` for wellness). Record evidence
   in `docs/validation/`.

### Phase B — export/restore rehearsal (live data, scratch target)

1. Export the hosted project (environment carries secrets; nothing secret is
   written to the artifact set):
   `SUPABASE_DB_URL=postgres://... scripts/export_hosted.sh --product=<p> --out=<archive>`
   This captures: full database archive, product-schema data, auth/storage
   schema data, product-object access-control entries (grants/revocations,
   while ownership is normalized), product-owned database role attributes and
   memberships (never role passwords), runtime bindings on internal tables
   (policies on `auth.users`/`storage.objects`/`realtime.messages`, triggers,
   realtime publication members), cron jobs, the migration ledger, and the
   storage object inventory. Storage bytes are exported separately with
   `export_storage.py`.
2. Restore into the scratch runtime:
   `DUTIVA_RESTORE_SCRATCH_CONFIRM=YES scripts/restore_bootstrap.sh --archive=<archive> --migrations=backends/<p>/supabase/migrations --compose-dir=backends/compat/rendered/<p>`
   The restore seeds the compatibility ledger from the hosted migration
   history, refuses archives exported before access-control and product-role
   preservation, restores product-owned roles before the privilege-bearing
   product archive, applies only migrations the hosted project never had (the
   portable compat migrations), restores runtime bindings, and imports storage
   bytes to their versioned file-backend paths.
3. Verify: row counts per table against the export evidence, one real sign-in,
   one real sync round-trip, cron job inventory matches the matrix
   `cron_literal_names`, sweep fires and reaches the edge function (vault
   admission green in the database logs).
4. Only now close `live_export_restore_unproven` **for this product**, with a
   dated validation record.

### Phase C — cutover

1. Deploy the runtime to its production host with HTTPS `PUBLIC_URL` and real
   SMTP; close `smtp_auth_redirect_unverified` with an actual sign-in email.
2. Transfer edge secrets into `functions.env` (never committed); close
   `edge_secret_transfer_unverified` by exercising each secret-dependent path.
3. Retire the old scheduler surface first. For invest specifically: disable
   the Vercel cron **before** enabling any replacement sweep, or the sweep
   double-fires — the live wiring, evidence and exact steps are in
   [invest-cron-retirement.md](invest-cron-retirement.md). Verify no other automation
   (Vercel crons, GitHub/GitLab schedules, webhooks) targets the hosted
   project.
4. Redeploy clients pointing at the compatibility endpoint; close
   `client_endpoint_redeploy_required`. Old clients pointing at the hosted URL
   must fail closed with a migration-required state, never silently degrade.
5. Run both in parallel for an observation window. The hosted project is now
   read-only evidence; the compat runtime is write-authoritative.

### Phase D — deletion

1. Confirm every matrix blocker for the product is closed with dated evidence.
2. Take a final export and store it outside both systems.
3. Delete the hosted project. Record the deletion in `docs/validation/` with
   the export archive hash.
4. Update the matrix: the product leaves `compatibility-scaffolded-cutover-blocked`
   and the hosted-project rows become historical.

## 3. HR's theoretical path (do not execute)

HR stays hosted. Its matrix state is `theoretical-path-only-do-not-delete`,
and two additional blockers make even planning premature:

- `hr_legacy_residue_prerequisite` — HR's project carries the legacy monorepo
  residue (299 migrations including invest/wellness-era cron names and tables
  from products that no longer live there). Separating what HR actually needs
  from that residue is a prerequisite audit, not a detail.
- `hr_hardcoded_cron_urls` — 25 hardcoded hosted URLs in migrations with no
  portable-endpoint migration yet. The invest/wellness/library pattern
  (vault-secret-first, settings-derived, admission-tested) would have to be
  replicated across HR's scheduler surface before anything else.

If HR ever migrates, the same four phases apply, plus: the legacy residue
audit must produce a per-object keep/drop ledger, and the theoretical render
must be generated only after that audit exists. HR also has 40 functions —
the largest edge surface in the platform.

**Ledger first increment exists (2026-12-28).**
[hr-legacy-ledger.json](hr-legacy-ledger.json) is the machine-readable
keep/drop classification across all 299 migrations, generated by
`tool/hr_legacy_ledger.py` and drift-checked in the HR migration contract
tests. Its calibrated findings:

- 214 migrations are HR-native, 28 are residue-origin (they create the
  invest*/health*/pr* portal state), 22 are legacy-maintenance (they only
  alter, constrain or policy legacy tables — residue upkeep, never part of
  a clean-room HR chain), 5 are genuinely mixed, 28 are
  permission-hardening migrations with no object-level operations, and two
  are residue removal: `0263_retire_legacy_portal_jobs` unschedules the
  legacy jobs and `0278_retired_portal_boundary` removes the member-facing
  auth triggers/API path while deliberately retaining rows.
- **The residue was never dropped.** Migration 0263 unscheduled the eight
  legacy cron jobs and 0278 closed member access; the 44 prefixed legacy
  tables, their helper functions, the unprefixed notification-preference
  table and notification log, and their data remain in the live HR schema
  today by design ("left as they are; nothing calls the helpers now"). A
  theoretical clean-room HR schema is therefore not a subtraction exercise
  on paper — it is a real separation audit of 56 classified legacy objects
  versus 340 HR objects.
- **Mixed-migration review completed (2026-12-29).** The five genuinely
  mixed migrations are `0198_agent_suggestions`, `0210_portal_chat_threads`,
  `0214_chat_reasoning`, `0215_chat_sources` and `0227_health_data_and_reminders`.
  All five are one archetype — parallel-product scaffolding written when the
  products shared one project: the migration builds or maintains an HR
  surface (`agent_suggestions` policies, `candidate_chat_*`) and a legacy
  surface in the same file. None is entangled: a clean-room chain keeps
  exactly the HR operations and drops the legacy ones mechanically. The
  review also corrected the ledger twice more: `notification_log` joined
  the residue inventory (its kind constraint only ever permits the legacy
  kinds `pr_coverage`/`pr_coverage_alert`/`health_streak_risk`/
  `health_checkin_reminder` — 0196/0198/0227 — and no HR edge function or
  client references it), which moved `0196` to pure residue-origin and
  `0198` into the mixed set; and the policy extractor learned quoted
  policy names, lifting extraction from 53 to 470 create-policy operations
  and reclassifying nine migrations that had only invisible policy
  operations out of `no-extracted-objects`.
- Known limits of the increment: grants/revokes and index operations are
  not extracted (they attach to already-classified objects); object creates
  inside `do` blocks are invisible to the blanked-code scan. The ledger
  classifies by inversion — documented residue inventory first — so review
  starts from the mixed and residue-origin rows, not from zero. Verdict
  honesty note (2026-12-28, review-driven): `legacy-maintenance` was added
  after review caught alter-only legacy migrations falling through to
  `hr-native`; 18 mislabeled migrations reclassified. A later review caught
  `0229_local_days_and_tz` still reading as mixed because
  `portal_notification_prefs` was absent from the residue inventory even
  though its surface constraint serves only the legacy PR and Health
  portals; it is now classified as legacy maintenance.
- **Cron portability design exists (2026-12-29).**
  [hr-cron-portability.md](../drafts/hr-cron-portability.md) is the theoretical
  answer to the 25 hardcoded cron URLs across 21 migrations: inventory (6
  legacy-retired, 13 HR-active functions), the restore-fires-at-production
  hazard analysis (a vault-seeded restore rehearsal would mutate production
  through production edge functions — today avoidable only by operator
  vigilance), and a generic-dispatcher design following the
  invest/wellness-proven pattern: registry table, one shared secret,
  enabled-default-false inertness contract, admission matrix in SQL. It is
  theoretical only — HR stays hosted; nothing is implemented.

## 4. Library's special case

Library has no hosted project (`no-hosted-project-pilot-not-launched`). Its
matrix row is informational: 3 functions, 22 migrations, no buckets, no cron
literals. Nothing is deleted for Library; its relevance is as the ADR-0045
pilot and as the smallest rehearsal target for the Phase A/B evidence.

## 5. Rollback

At every phase before deletion, rollback is: keep the hosted project live and
revert the client endpoint. After deletion there is no rollback — only
restore-from-export, which is exactly why Phase B evidence is the gate. The
final pre-deletion export is the only copy of the hosted project's exact
final state; its archive hash belongs in the deletion record.

## 6. What this runbook never does

- It never treats static validation as production evidence.
- It never widens plaintext: the endpoint-admission contract (HTTPS except
  the exact internal gateway derivation) is load-bearing, and weakening it to
  make a deployment easier is a security regression, not an operations fix.
- It never deletes HR.
- It never claims a blocker is closed without a dated validation record.
