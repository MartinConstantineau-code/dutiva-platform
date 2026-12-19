# Sentinel managed-enrollment service candidate (not deployed)

The inert SQL candidates formerly staged here have graduated into Sentinel's
backend migration chain as `backends/sentinel/supabase/migrations/0015` through
`0020`. Their final-state regression is
`backends/sentinel/supabase/tests/managed_protection_test.sql`, run by
`sentinel_test.sql`, and their multi-session enrollment/revocation race is
`backends/sentinel/supabase/tests/managed_race.sh`. The duplicate candidate
SQL copies were removed deliberately; do not reintroduce a second source of
truth.

`managed_enrollment_rotation_proof.mjs` is the independent Node fixture for
rotation: it verifies the canonical V1 envelope, invitation-token digest, both
public-key fingerprints and both Ed25519 signatures against the same fixed
cross-runtime vector as the Deno endpoint. It performs no authority decision.

Current database boundary, still inert:

- administrator-created ten-minute enrollment invitations persist only a
  SHA-256 token digest;
- consumption stores a device Ed25519 public key and its bound fingerprint,
  never private key material, binds the enrollment to its exact invitation and
  reconciles exact retries without making the invitation reusable;
- authenticated owners/admins issue and revoke individual grants;
- the grantee creates exact parameter-bearing digest-bound plans whose bytes
  are stored, hash-bound and validated against the immutable policy registry;
  its sole inert schema is the disposable host-firewall laboratory loopback
  service-drop format, while authenticated owners or admins approve and
  withdraw those plans;
- one review reservation is evidence for review only and never permission to
  execute;
- public RPCs are security-invoker wrappers over private implementations;
  the broad service role cannot directly insert or rewrite managed authority
  records or consume proof-bearing invitations;
- separate no-login command, receipt and enrollment verifier roles have only
  their own narrow RPCs; the receipt principal cannot admit commands or inspect
  signer trust anchors;
- the verifier endpoints combine instance-local prefilters with database-backed
  distributed fixed-minute defensive ceilings in separate enrollment, command
  and receipt buckets; the dispatcher preflight endpoint has its own isolated
  dispatcher bucket. None is a production rollout budget or WAF policy;
- proof-bound enrollment renewal now has immutable evidence, atomic lifetime
  extension and exact-retry reconciliation through the enrollment verifier;
- administrator-authorized enrollment-key rotation now has one-use digested
  invitations, dual old/new-key canonical proofs, immutable evidence, atomic
  key replacement and exact-retry reconciliation through the same verifier.
  Rotation preserves enrollment identity only; it is not recovery from
  compromise, cancellation, offboarding, dispatch or execution;
- owners/admins can explicitly cancel outstanding enrollment and rotation
  invitations. Cancellation is retry-safe, preserves first-withdrawal actor
  evidence, prevents later consumption/admission and is pseudonymized by
  verified account erasure.
- owners/admins can explicitly cancel nonterminal admitted commands.
  Cancellation is retry-safe final-state evidence for a future dispatcher,
  preserves the first cancellation actor/timestamp, refuses cancellation after
  a terminal outcome, does not claim device stop or rollback, and leaves
  truthful later terminal receipt evidence admissible.
- owners/admins can terminally offboard a managed host or device in the
  database. Offboarding is retry-safe, archives the asset, revokes its
  enrollments, withdraws outstanding enrollment/rotation invitations, writes
  membership-only protected audit evidence and prevents the archive marker
  from being cleared. It is not agent uninstall, compromise recovery, network
  delivery, device stop/rollback or execution.
- a separate no-login dispatcher principal can atomically record one
  first-dispatch claim after revalidating the current authority chain.
  `claimed`/`already_claimed` make lost-response retries exact, cancellation,
  pause, revocation, expiry, signer revocation or any receipt outcome refuses
  a new claim, and partial/unknown outcomes fail closed rather than being
  automatically retried. The claim is only a database reservation, not network
  dispatch or device execution.
- the dispatcher can also recheck a claimed command immediately before
  execution. `ready` is only a serialized database authority check at that
  instant; unclaimed, cancelled, paused, revoked, expired or receipt-bearing
  commands refuse. No execution is performed.
- for a currently authorized claimed command, the dispatcher can look up the
  exact signed work package without broad table access. The package carries the
  canonical envelope, signature, approved parameter bytes and public device /
  signer keys, but deliberately no asset network identifier. SQL does not
  verify the signature; the dispatcher must do so before any channel use.
- the non-deployed `sentinel-managed-dispatch` preflight endpoint demonstrates
  that ordering: internal-secret caller admission with one optional previous
  secret during a rotation overlap, distributed/local ceilings,
  first claim or exact `already_claimed` continuation, exact work-package shape
  and key-fingerprint validation, canonical signature/payload/freshness
  verification, then immediate preflight recheck. Its `verified_at_recheck`
  answer carries no work material and is not dispatch, execution or continuing
  authority.
- the shared verifier REST configuration now fails closed unless its base URL
  is well formed and uses HTTPS outside loopback. Plaintext HTTP is retained
  only for loopback disposable validation; URL credentials, queries, fragments
  and non-HTTP schemes are refused. This is source configuration validation,
  not production TLS termination or deployment evidence.
- dispatcher claim, recheck and work-lookup RPC outcomes are written to an
  append-only hash-chained audit table with the machine-boundary principal.
  Direct table/sequence and audit-writer access are revoked from the exposed
  roles, update/delete/truncate are refused, and audit failure aborts the
  dispatcher action. The rows are evidence only and never prove network
  dispatch, execution, device stop/rollback or data access.
- tenant owners/admins can export bounded audit pages only for their exact
  organization, and a separate no-login `sentinel_audit_exporter` principal can
  use a parallel read-only service RPC without membership. Neither receives
  table, sequence or audit-writer privileges. The export carries exact resume
  cursors and independent hash-verification fields;
  `tool/sentinel_audit_verify.py` independently reproduces every row hash and
  chain link with Python rather than asking PostgreSQL to check its own
  evidence. The verifier proves the supplied ordered pages. Migration 0058 adds
  retry-safe exporter-written completeness-anchor rows: because an anchor's
  previous-hash link commits the chain head when it is written, a verified
  export containing that anchor proves continuity through the anchor rather
  than relying only on the server's transient `has_more` answer. Evidence rows
  survive estate cascade deletion for service export; production archival
  credentials, scheduling, immutable transport and retention remain absent.
- the non-deployed `sentinel-managed-audit-export` endpoint admits only its
  internal caller secret or one optional previous rotation-overlap secret,
  uses the dedicated exporter JWT and isolated distributed `audit_export`
  fixed-minute ceiling, validates the exact bounded
  request/export-page shape, writes or reconciles the retry-safe completeness
  anchor only when the caller explicitly asks on a retrieval, and returns one
  page through the exporter database principal. It performs no independent
  hash verification and is not an archival schedule, immutable transport or
  retention policy.
- the disposable Linux firewall laboratory's durable journal now covers
  interrupted terminal policy-removal offboarding and a cross-namespace
  external-network-loss drill: unresolved or unknown ordinary work blocks
  offboarding, restart recovery never fabricates success, exact retry can
  finish removal, only exact removal evidence closes the terminal state,
  later ordinary operations remain blocked, and exact firewall rule bytes
  cannot close an interrupted external operation while management connectivity
  is absent. It is not production service uninstall/removal or
  production external-network evidence.
- `tool/sentinel_audit_archive.py` is a non-deployed local archival primitive:
  verified HTTPS outside loopback tests, a per-organization lock, independent
  page verification before writing, exact response bytes, atomic page/state
  writes, crash-resume adoption and no endpoint-secret persistence. It requests
  a completeness anchor on the first retrieval of each run, records the newest
  verified anchor sequence/hash in versioned cursor state, recovers that
  metadata when upgrading a version-one state file, and fails closed when a
  supposedly complete export contains no current verified anchor (newer than the
  run’s starting cursor, or the unchanged chain head was already that anchor).
  It is not a production scheduler, immutable object store or retention policy.

Disposable PostgreSQL 18 validation passed the complete migration chain, the
final managed-authority tests, and multi-session invitation, authority,
cancellation, first-dispatch claim and audit-anchor races. This is not production
integration evidence and does not authorize managed execution.

## Remaining production blockers

The JavaScript files in this directory remain reference fixtures, not the
endpoint implementation. `managed_enrollment_proof.mjs` verifies the V2
Ed25519 proof over the exact organization, asset, invitation, key fingerprint
and invitation-token digest. `managed_enrollment_service.mjs` binds that
verified proof to the consumption RPC arguments and returns generic refusal or
unavailable results without logging secrets. Their injected-RPC tests are
fixtures only. The actual non-deployed Deno endpoint is
`backends/sentinel/supabase/functions/sentinel-managed-enrollment` with exact
retry consumption in migration 0026 and the dedicated no-login
`sentinel_enrollment_verifier` role.

Before any deployed enrollment endpoint or dispatch path:

1. verify TLS termination/deployment configuration and the reviewed
   production edge/WAF/rate-budget policy. Source configuration now pins
   `verify_jwt = false` for every in-band proof/secret-authenticated function
   because its own secret/proof is the boundary; the endpoints have bounded
   parsing, instance-local prefilters and database-backed distributed
   fixed-minute defensive ceilings; and malformed or plaintext non-loopback
   verifier REST configuration fails closed. None of those facts is production
   TLS termination or deployment evidence;
2. provision production verifier JWTs/credentials and operate a reviewed
   credential-rotation procedure. The internal command, dispatcher-preflight
   and audit-export endpoints now accept the active shared secret plus one
   optional `*_SECRET_PREVIOUS` value for a zero-downtime overlap, but this is
   only a source-tree rotation primitive: production credential custody,
   provisioning, JWT rotation and retirement schedules remain absent. The
   broad service role already has no consumption grant;
3. complete device provisioning hardening, compromise recovery and production
   service uninstall/removal; proof-bound renewal, administrator-authorized
   rotation, invitation cancellation, command-cancellation evidence, terminal
   database offboarding and laboratory policy-removal offboarding are validated
   non-deployed prerequisites only;
4. define and evidence production per-capability policy schemas; migration
   0029's immutable registry and disposable laboratory format are inert
   prerequisites, not production firewall semantics or executable authority;
5. implement rollout budgets, production audit-archival credentials,
   scheduling, immutable transport and retention surfaces, execution-channel
   routing and explicit unknown-outcome reconciliation before any retry; the
   inert admission, receipt, cancellation-evidence, first-claim, recheck,
   work-lookup and preflight boundaries are prerequisites only;
6. provision production dispatcher credentials/service identity and operate
   the same reviewed rotation procedure, then make the real channel caller use
   the verified package plus immediate
   pre-execution recheck in a production-shaped transport; the non-deployed
   preflight endpoint demonstrates the ordering but neither dispatches nor
   executes;
7. pass the native firewall recovery/rollback laboratory and later release
   gates in `docs/validation/0037-sentinel-integration-handoff.md`.

No deployed endpoint, production key, device executor or live client
change exists. Keep managed execution flags off.

Local validation from the platform root:

`bash tool/sentinel_validate.sh local` (fixtures and optional lab),
`bash tool/sentinel_validate.sh rust` and
`bash tool/sentinel_validate.sh native` (strict: no skips).
The dedicated native CI job is enabled only after provisioning a disposable
runner tagged sentinel-disposable-lab and setting SENTINEL_NATIVE_LAB_RUNNER=1.
An absent runner or skipped job is not native release evidence.
