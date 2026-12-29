# Devin session documentation

**Status:** transitional under [ADR-0057](../adr/0057-documentation-architecture.md); reusable agent guidance is directionally vendor-independent under a future engineering/ai-agents home, but no files have moved yet.

This directory separates reusable session rules from historical task briefs.

## Current reusable material

- [shared-rules.md](shared-rules.md) — a short orientation checklist for any
  Dutiva platform session. It deliberately points at the canonical rules
  instead of copying them.
- [supabase-conventions.md](supabase-conventions.md) — conventions for the
  current Supabase compatibility backends under `backends/`. Its scope is
  compatibility-backend work only, not the post-Supabase target direction
  accepted in ADR-0045.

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
