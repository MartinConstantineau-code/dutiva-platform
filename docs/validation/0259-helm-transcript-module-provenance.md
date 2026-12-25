# Validation 0259 — Helm transcript module provenance and redaction

Date: 2026-12-25
Status: implemented; PostgreSQL, Deno and core regressions passing

## Product decision

A server Helm answer is shaped by every module whose standing summary was placed in the model prompt, not only by the rows the final answer happens to cite. Provenance is therefore conservative: when `ops-ai` persists a server turn, both the user and assistant messages carry the member's whole reachable module set for that turn. A thread opened by that server turn carries the same initial provenance.

`source_modules` has three meanings:

- `null`: legacy or otherwise unknown provenance. It may quote any module, so it is visible only while the member reaches every Ops module.
- an empty array: clean provenance for the shell of a manually opened thread; later turns carry their own message-row provenance;
- a non-empty array: every named module must still be reachable for the row to be visible.

Redaction is reversible. Widening the member's grants makes a redacted row visible again; narrowing them hides it again. This matches membership-scope reduction as authorization evidence rather than physical server-history deletion.

The provenance is server-derived. An authenticated member cannot mint it on insert or rewrite it afterward; only the service path may write it after the member's own session has already authenticated the turn.

## Implemented behavior

Migration `0019_helm_transcript_module_provenance.sql`:

- adds nullable `source_modules` to `helm_threads` and `helm_messages`, constrained to the five Ops modules;
- adds `ops_private.ops_helm_source_visible`, which fails closed for unknown modules, null array elements and unreachable modules;
- replaces the member read policies so server rows are visible only while their provenance remains reachable;
- keeps the delete policies member-scoped and adds server-verified `ops_helm_clear_thread`, because PostgreSQL applies read visibility before a direct member `DELETE`; the operation treats a hidden thread as unknown before deleting any rows;
- guards authenticated inserts/updates against forged or rewritten provenance.

`ops-ai`'s chat path now copies `loadContext`'s exact reachable module set into the server-created thread and into both persisted messages of the turn. Continuing a thread writes provenance on the new messages for that turn; thread provenance remains the thread's original conservative creation evidence, while message rows carry the turn-by-turn confidentiality boundary. Reads that use the member's database session (`chat_history`, regeneration context and recent-turn crisis checks) are filtered by row security without trusting a client-supplied scope. `chat_clear` instead uses the server-verified `ops_helm_clear_thread` operation after ownership validation, because PostgreSQL's direct member `DELETE` sees only currently visible rows. The operation itself applies the same thread-visibility test before deleting, so a direct RPC cannot erase a hidden conversation, while clearing a visible thread removes its redacted rows too rather than letting them return if access widens.

The thread list, chat response and history response now return that server-written provenance. The core copies it into the encrypted `helm_thread` cache when a turn is kept, a thread list is refreshed or history is read again, and preserves it across feedback/undo edits instead of round-tripping messages through the typed app model. Membership replacement mirrors the row-security boundary inside that cached copy: a thread the server would hide leaves whole, while a visible thread keeps only the messages whose provenance remains reachable.

Regeneration is exact rather than positional. Because row security may make the server's latest visible pair different from the trailing pair still present in a stale device cache, `chat_regenerate` returns the server-visible question and the exact user/assistant row ids it replaced. The core removes exactly those cached rows, writes the fresh user row from the server-returned question and provenance, and treats missing replacement evidence as `bad_response` rather than borrowing the trailing cached question. A restricted stale turn therefore keeps its own provenance and remains subject to later erasure instead of being relabelled as still-reachable evidence.

The test migration chain now also includes the previously omitted `0018_membership_agent_ceiling.sql`; without it the membership assertions did not exercise the committed ceiling surface.

## Focused evidence

Fresh disposable PostgreSQL 18 container with the repository mounted read-only:

```bash
psql -X -v ON_ERROR_STOP=1 -d postgres \
  -f /repo/backends/ops/supabase/tests/ops_test.sql
```

Result: `OPS PASSED`.

The SQL regression proves that:

- a manually opened thread receives clean empty provenance and its owner can still rename it;
- a member cannot insert forged provenance and cannot rewrite the column directly;
- an unknown module violates the row check;
- a consultant narrowed to Relationships cannot read a full-scope or unknown-provenance thread, nor messages with full/unknown provenance, while clean and Relationships-only turns remain visible;
- widening the grant makes those rows visible again;
- narrowing it again redacts the same rows again;
- clearing the visible thread removes redacted rows as well, while a hidden thread is unknown to the operation and another member cannot clear it.

From `backends/ops/supabase/functions`:

```bash
deno task check
deno task test
```

Results: type check passed; `66 passed (77 steps) | 0 failed`.

The Deno regression proves that a full-scope member's turn writes all five modules onto the new thread and both messages, while a consultant granted Relationships and Governance writes exactly `['relationships', 'governance']` in canonical module order. It also proves the chat and history responses carry the same thread/message provenance to the client, including when an existing thread continues, that clearing delegates whole-thread deletion to the server operation, and that regeneration returns the exact replaced row ids with the server-visible question.

From `core/dutiva-core`:

```bash
cargo test --no-default-features --features hr,ops,press,sentinel
```

Result: `467 passed; 0 failed; 7 ignored`. The Helm regressions prove that cached turns, history refreshes, thread-list refreshes and feedback/undo edits preserve provenance, and that regeneration replaces the exact server-named pair without relabelling a stale restricted trailing question; the membership regression proves that a device observing an already-narrow scope drops unknown provenance and keeps only still-reachable turns in a visible thread.

`python3 tool/ci_static_contracts_test.py` also passes: 93 tests.

## Boundaries

This validation uses a disposable local PostgreSQL database and the in-memory Deno fake. It does not prove deployment to a production Supabase project, a live edge-function rollout, PostgREST's exact HTTP response shape, or app rendering.

The backend boundary redacts server-side reads, and validation 0258's local filter mirrors it for copies already written into a device's encrypted cache. It does not redesign Helm memories, proposals, attachments or model-provider logs. In particular, confirmed memories still shape Helm prompts without module provenance, so this validation does not claim that memory-influenced answers are confined to the module boundary. Those surfaces need their own evidence and design before any broader confidentiality claim is made.
