# Backend architecture

**Status:** active explanatory architecture index
**Authority:** explanatory architecture and design analysis. It is not operational truth until implemented and validated.

For what exists today, start with [the backend wiki](../../wiki/Backend.md).
This index leads to the intended server design and migration work.

## Contents

- [Backend target architecture](architecture.md) — one entry point for the accepted backend direction.
- [Library sync conformance](library-sync-conformance.md) — synchronization conformance design.
- [Supabase migration audit](supabase-migration-audit.md) — historical diagnosis, not an active worklist.
- [Supabase migration plan](../../plans/supabase-migration.md) and [Library pilot](../../plans/library-pilot.md) — active sequencing and remaining gates.
- [Backend wiki](../../wiki/Backend.md) — actual current backend and compatibility state.

## Boundaries

Executable migration work belongs in `../../plans/`; operator procedures belong in `../../operations/`; dated audits and inventories belong in `../../validation/`; current implementation truth belongs in `../../wiki/`.
