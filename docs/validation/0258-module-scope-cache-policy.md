# Validation 0258 — Ops member module-scope cache policy

Date: 2026-12-25
Status: implemented; focused core regressions passing

## Product decision

A member-specific authorization reduction is revocation evidence even when the member remains valid in the organization. It is therefore different from Press/Sentinel's reversible organization lifecycle window (validation 0257): recoverability does not retain data the member is no longer authorized to reach or mutate.

For Ops:

- Rows governed only by modules the member no longer reaches are physically erased from the device during membership replacement. Clean rows and queued writes are both erased.
- A cross-module kind remains cached while at least one governing module remains reachable. For example, an entity/party reached through both Finance and Governance remains when Finance is removed but Governance remains.
- A queued mutation whose kind the member can no longer write or delete, but whose module the member can still read, is retained locally and held out of sync. This is recoverable without a confidentiality loss because the row remains readable; integrity is protected because the mutation is not admitted while write or delete power is reduced. If power is restored, the same queued mutation can finish.
- A held plan-step deletion also holds sibling step writes, plan ordering and activation for that plan. The hidden step still exists on the server until the delete is admitted; compressing or activating only the visible steps would make the server derive a different plan from the one the member sees.
- Server Helm transcript cache follows the server-written provenance boundary during membership replacement: a thread whose creation provenance is no longer reachable leaves whole, while inside a visible thread only the turns whose message provenance remains reachable stay. Missing or null provenance is legacy unknown evidence and stays only while the member reaches every Ops module. This local filtering is necessary because server-side redaction cannot erase copies already written to the device. Assistant proposals and undo records are dropped only when their action is not known to belong to a still-reachable module; current Ops Work actions survive a Finance/Governance narrowing while Work remains granted, and unknown Ops actions fail closed. The server remains authoritative and can provide server-owned evidence again if access is widened. Device/own Helm conversations remain the member's own local conversations.
- The Ops audit trail is owner/admin evidence rather than module data. A demotion out of team management physically erases its cached rows even when the organization's module scope does not narrow. It can be read again from the server if the role returns.

This is fail-closed cache hygiene. It does not decide whether an organization owner can temporarily narrow and restore access as a product workflow; it only defines what this device may retain while the narrower evidence is current.

## Implemented behavior

`ops_replace_memberships` now enforces the newly read membership in the same replacement transaction:

1. rows whose kinds have no remaining reachable module are deleted;
2. cached audit-trail rows are deleted whenever the current member no longer manages the team;
3. cached server Helm threads and messages are filtered by their server-written module provenance, and organization-scoped assistant proposals are deleted when the scope narrowed or is already partial unless their action is known to belong to a still-reachable module;
4. all of the above happens atomically with membership replacement.

Separately, `sync_ops` skips a queued mutation while the member's current membership does not write or delete that kind as required. This hold is deliberate rather than an error: the row remains readable, and the mutation can resume if power returns. While any step deletion in a plan remains unresolved, sibling step writes and the ordering RPC are held with it so the ordering evidence is not consumed out from under the hidden server row; activation likewise waits for any pending or refused step mutation. A marked activation-preview task survives task-cache replacement while its plan activation remains pending or refused, then leaves when the server-derived activation task arrives or the plan no longer activates. Previews are read-only evidence: the app marks them and hides save, status, delete, approval and document-link acts, link and approval pickers do not offer them, the core still refuses client task writes or references to them, and Helm does not offer them as overdue-task suggestions, while unmarked server-derived tasks continue to refresh normally.

The row erasure and transcript filtering are unconditional for current reach/write/team-management state, so a device upgrading after narrower evidence was already cached self-corrects on the next membership replacement rather than depending on having observed the exact transition.

## Focused evidence

Command run from `core/dutiva-core`:

```bash
cargo test --no-default-features --features hr,ops,press,sentinel \
  module_scope_reduction_erases_unreachable_rows_queued_writes_and_assistant_cache
cargo test --no-default-features --features hr,ops,press,sentinel \
  write_permission_reduction_holds_queued_mutations_until_write_power_returns
cargo test --no-default-features --features hr,ops,press,sentinel \
  demotion_from_team_management_erases_the_cached_audit_trail
cargo test --no-default-features --features hr,ops,press,sentinel \
  module_scope_reduction_keeps_undo_for_still_reachable_work
cargo test --no-default-features --features hr,ops,press,sentinel \
  write_permission_reduction_holds_plan_ordering_until_write_power_returns
cargo test --no-default-features --features hr,ops,press,sentinel \
  delete_permission_reduction_holds_queued_deletes_until_power_returns
cargo test --no-default-features --features hr,ops,press,sentinel \
  a_held_step_delete_holds_activation_until_the_step_set_is_server_exact
cargo test --no-default-features --features hr,ops,press,sentinel \
  a_held_step_delete_holds_sibling_step_writes_and_ordering
cargo test --no-default-features --features hr,ops,press,sentinel \
  already_narrow_scope_redacts_stale_transcript_evidence
```

All targeted regressions pass.

The audit regression verifies that owner/admin-only evidence is physically erased on demotion. The module regression verifies that narrowing an owner to a governance-only consultant physically removes relationships/work rows, retains an entity still reached through governance, drops organization-scoped assistant evidence and unknown-provenance Helm cache, and never admits writes queued before the narrowing. The transcript regression verifies that a device which first observes the already-narrow scope drops unknown provenance while retaining a clean visible thread's reachable turns only. The second verifies that demotion to viewer holds a queued company edit locally without admitting it, then lets the same mutation finish after owner write power returns.

## Boundaries

This validation uses in-memory stores and fake server transports. It does not test a production Supabase deployment, RLS, browser/app UI rendering, physical SQLCipher behavior, or a malicious local database modification outside the core.

The policy enforced here is client cache hygiene, not a substitute for server authorization. The server must still refuse unauthorized writes independently.

This validation labels only the Ops assistant actions that currently exist. Unknown Ops actions fail closed until they receive an exact module mapping. Device/own Helm conversations remain local by design because they do not receive record content under the current Ops assistant boundary.

Server Helm transcript provenance and reversible server-side redaction are implemented in validation 0259. The local cache mirrors that boundary because server row security cannot erase copies already written to the device; together they make the confidentiality boundary cover both the server copy and the local copy.

Organization removal, closing and expiry remain governed by validation 0256; reversible Press/Sentinel organization lifecycle states remain governed by validation 0257.
