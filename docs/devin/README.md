# Devin session documentation

The reusable guidance has been consolidated into the root contributor contract and backend reference. The directory name is retained for stable links and historical prompts; the provider-specific blueprint is separate from platform rules.

**Status:** active compatibility index under [ADR-0057](../adr/0057-documentation-architecture.md); reusable guidance has been consolidated without moving files. The future engineering/ai-agents taxonomy remains directional.

This is now a compatibility index, not a required reading layer. Start with [AGENTS.md](../../AGENTS.md#session-orientation-and-finish-report) and [backend conventions](../../backends/README.md#supabase-compatibility-backend-conventions).

## Current reusable material

These links preserve the older entry points; the maintained content is in the root and backend references.

- [shared-rules.md](shared-rules.md) — compatibility links to the root contributor contract.
- [supabase-conventions.md](supabase-conventions.md) — compatibility links to the maintained backend conventions, scoped to existing Supabase work.

## Historical briefs

[archive/](archive) contains the point-in-time task prompts written before
the backend-source consolidation. They are evidence of how the work was
decomposed, not current operational instructions. Do not paste them into a
new session without checking every repository, backend, deployment and
implementation assumption against the current wiki and code.

## Rules for new session briefs

1. Treat every brief as dated. Write the date, scope, repository state and
   expiry or completion condition at the top.
2. Do not repeat rules already canonical in `AGENTS.md`, the wiki or
   `backends/README.md`; link them instead.
3. When the task is finished or the brief becomes stale, move it to
   `archive/` or mark it superseded in the same change that makes it stale.
4. A brief never overrides an ADR, the wiki, or the code. Conflicts are
   documentation defects to correct, not permission to follow the stale brief.
