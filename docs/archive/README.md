# Documentation archive

**Status:** historical archive index
**Authority:** provenance, superseded decisions, completed plans, obsolete drafts and review inputs retained for audit. Archive material is not current controlling truth where active documentation overlaps.

## Areas

- [ADR archive](adr/README.md) — superseded ADR-0001 through ADR-0042 with active-successor mapping.
- [Decision inputs](decision-inputs/) — frozen founder-review inputs used to create the consolidated decision system.
- [Backend package](backend/README.md) — former mixed backend documentation index, retained after its contents were split by truth type.
- [Archived drafts](drafts/) — obsolete or superseded draft inputs.
- [Archived plans](plans/) — completed or historical implementation plans.
- [Archived review material](review/) — duplicate/source review material superseded by validation evidence.

## Rules

- Do not delete archived history merely because it is superseded.
- Do not upgrade archived proposals, open questions or implementation claims into current truth.
- Mechanical hyperlink repair is allowed for navigation; dates, evidence language, visible frozen source paths, excerpts, outcomes and substantive claims must not be rewritten.
- New archival moves need a successor/context note here or in the relevant subdirectory index.

## Historical acceptance source references

The [frozen acceptance matrix](../validation/adr-final-acceptance.md) retains its original logical paths and line numbers. Its [source-line map](../validation/adr-acceptance-source-map.json) resolves 99 moved excerpts to exact lines in the archive, and identifies one changed clause (ADR-0020-L97). The baseline was checked against GitLab commit `ec231fb30244698f57fa871fa454877360ba1bac`. The [recovered ADR-0020 baseline](adr/0020-acceptance-baseline.txt) preserves the exact historical file, including its original links as text; its SHA-256 was verified against repository file metadata. It says 51 authored templates; the archived clause says 50. Neither is a claim about today's template catalogue.

Run `python3 tool/check_acceptance_index.py` to check the frozen identities, mapped archive excerpts and recovered source. A passing traceability check establishes excerpt identity only, not equivalence of entire decisions or product compliance. Do not change frozen rows to accommodate later edits.
