# Architecture decision records

**Status:** current active decision index (2026-12-29). This table indexes active decision truth only; implementation and production evidence are tracked separately in `docs/validation/` and the wiki.

The authoritative text is always the linked ADR. When the table and an ADR disagree, the ADR wins and the table is a documentation defect. ADR-0001 through ADR-0042 are superseded and physically archived in [the ADR archive](../archive/adr/README.md); they are historical evidence, not current controlling decision truth where overlap exists.

| ADR | Decision | Status | Decision/status date |
|---|---|---|---|
| [ADR-0043](0043-platform-public-surface.md) | Platform architecture, client/core boundaries and public web surface | Accepted | 2026-12-29 |
| [ADR-0044](0044-experience-accessibility.md) | Experience, design system, accessibility and bilingual behavior | Accepted | 2026-12-29 |
| [ADR-0045](0045-local-first-storage-backend.md) | Local-first storage, synchronization and backend capabilities | Accepted | 2026-12-29 |
| [ADR-0046](0046-identity-privacy-security.md) | Identity, privacy, security, cryptography and device trust | Accepted | 2026-12-29 |
| [ADR-0047](0047-ai-speech-autonomy.md) | AI execution, speech, models, autonomy and action authority | Accepted | 2026-12-29 |
| [ADR-0048](0048-pricing-cost.md) | Pricing, entitlements and cost boundaries | Accepted | 2026-12-29 |
| [ADR-0049](0049-wellness.md) | Wellness product direction | Accepted | 2026-12-29 |
| [ADR-0050](0050-invest.md) | Invest product direction | Accepted | 2026-12-29 |
| [ADR-0051](0051-hr-careers.md) | HR and Careers product direction | Accepted | 2026-12-29 |
| [ADR-0052](0052-press.md) | Press product direction | Accepted | 2026-12-29 |
| [ADR-0053](0053-ops.md) | Ops product direction | Accepted | 2026-12-29 |
| [ADR-0054](0054-sentinel.md) | Sentinel product direction | Accepted | 2026-12-29 |
| [ADR-0055](0055-library.md) | Library product direction | Accepted | 2026-12-29 |
| [ADR-0056](0056-product-consolidation.md) | Product consolidation and transitional apps | Accepted | 2026-12-29 |
| [ADR-0057](0057-documentation-architecture.md) | Documentation architecture, authority planes and lifecycle | Accepted | 2026-12-29 |

## Reading rules

- `Accepted` means the decision is binding; it does not prove implementation, deployment or release.
- Implementation claims inside archived ADRs are historical unless linked validation evidence verifies them.
- Current implementation truth belongs in `docs/wiki/`; target explanation belongs in `docs/architecture/`; dated proof belongs in `docs/validation/`.
- Archived ADRs remain readable for provenance and evidence interpretation, but active successors control current decision truth where overlap exists.
