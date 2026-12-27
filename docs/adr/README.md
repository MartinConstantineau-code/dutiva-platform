# Architecture decision records

**Status:** current decision index (2026-12-27). This table indexes decision truth only; implementation and production evidence are tracked separately in `docs/validation/` and the wiki.

The authoritative text is always the linked ADR. When the table and an ADR disagree, the ADR wins and the table is a documentation defect.

| ADR | Decision | Status | Decision/status date |
|---|---|---|---|
| [ADR-0001](0001-native-platform.md) | Native-first Dutiva platform — shared Rust core, Flutter clients, and governed inference | Accepted | 2026-12-06 |
| [ADR-0002](0002-identity-and-cross-domain-memory.md) | Separate identities per product; memory crosses only when the member carries it | Accepted | 2026-11-10 |
| [ADR-0003](0003-voice-processing.md) | Where a member's voice is processed | Accepted | 2026-11-11 |
| [ADR-0004](0004-voice-sources.md) | Where Mira's voice comes from: one contract for every source | Proposed; some individual decisions approved | 2026-11-12 |
| [ADR-0005](0005-local-first.md) | Local-first — offline is whole, and Mira thinks on the device first | Proposed | 2026-11-14 |
| [ADR-0006](0006-who-pays.md) | Who pays — free on the device, paid for heavy server use, safety never | Proposed | 2026-11-14 |
| [ADR-0007](0007-wellness-social-first.md) | Wellness is one therapeutic social product | Accepted | 2026-11-17 |
| [ADR-0008](0008-web-apps.md) | Each app is also a web app, built from the same code | Accepted | 2026-11-17 |
| [ADR-0009](0009-wellness-feels-social.md) | Wellness looks and feels like a social network | Proposed | 2026-11-18 |
| [ADR-0010](0010-wellness-home-grove.md) | Home is redrawn around the grove | Accepted in part | 2026-11-19 |
| [ADR-0011](0011-wellness-open-signup-ai-invite.md) | Wellness sign-up is open; its cloud AI stays invite-only | Accepted | 2026-11-19 |
| [ADR-0012](0012-wellness-own-model-own-storage.md) | Mira on the member's own model; their words where they choose | Accepted | 2026-11-19 |
| [ADR-0013](0013-invest-steadying.md) | Invest steadies hard days | Proposed | 2026-11-20 |
| [ADR-0014](0014-wellness-own-voice.md) | Mira's voice and ears on the member's own provider | Accepted | 2026-11-21 |
| [ADR-0015](0015-invest-tally-own-and-device-models.md) | Tally on the device and on the holder's own model | Accepted | 2026-11-21 |
| [ADR-0016](0016-wellness-mind-on-the-phone.md) | Mira's mind on the member's phone | Accepted | 2026-11-21 |
| [ADR-0017](0017-one-shared-look.md) | One shared look across the Dutiva apps | Accepted | 2026-11-22 |
| [ADR-0018](0018-one-ai-pattern.md) | One AI pattern across the Dutiva apps | Accepted | 2026-11-22 |
| [ADR-0019](0019-hr-press-ops-sentinel-native.md) | HR, Press, Ops and Sentinel on the native platform, one product per repo | Accepted | 2026-11-22 |
| [ADR-0020](0020-hr-native-workspace.md) | HR's whole workspace, native, and the React app retired | Accepted | 2026-11-22 |
| [ADR-0021](0021-hr-advisor-ai.md) | HR's Ellis on the one AI pattern | Accepted | 2026-11-22 |
| [ADR-0022](0022-press-native.md) | Dutiva Press, native and self-serve, with Paige | Accepted | 2026-11-23 |
| [ADR-0023](0023-ops-native.md) | Dutiva Ops, native and self-serve, with Helm | Accepted | 2026-11-23 |
| [ADR-0024](0024-sentinel-native.md) | Dutiva Sentinel, native and self-serve, with Vigil | Accepted | 2026-11-23 |
| [ADR-0025](0025-one-marketing-site.md) | One marketing site for every product | Accepted | 2026-11-23 |
| [ADR-0026](0026-careers-native-app.md) | Dutiva Careers, the candidate portal as its own native app | Accepted | 2026-11-23 |
| [ADR-0027](0027-one-project-app-subdomains.md) | One Vercel project, each app on its own subdomain, the site in this repo | Accepted | 2026-11-24 |
| [ADR-0028](0028-library-native-app.md) | Dutiva Library, a private vault for a person's own files | Accepted | 2026-11-24 |
| [ADR-0029](0029-shelf-compression-dedup.md) | shelf@2, a Library that keeps more in the same space | Accepted | 2026-11-24 |
| [ADR-0030](0030-shared-model-store.md) | One copy of each model on a device, shared by every Dutiva app | Accepted | 2026-11-25 |
| [ADR-0031](0031-per-product-cores.md) | Each app builds only its own product's core | Accepted | 2026-12-03 |
| [ADR-0032](0032-web-vault-key-on-the-passkey.md) | In the browser, the vault's key opens only with the passkey | Proposed | 2026-11-26 |
| [ADR-0033](0033-pricing.md) | Pricing — one shape for every app, prices shown one app at a time | Accepted for HR; all plans preview-only | 2026-11-26 |
| [ADR-0034](0034-assistant-autonomy.md) | How much each assistant may do, chosen by the person | Accepted | 2026-12-03 |
| [ADR-0035](0035-sign-in-and-consolidation.md) | One opt-in Dutiva sign-in; product data does not consolidate | Proposed | 2026-11-28 |
| [ADR-0036](0036-invest-calls.md) | Invest makes calls on the holder's own book | Accepted | 2026-12-01 |
| [ADR-0037](0037-sentinel-managed-protection.md) | Sentinel as an authorized security control plane | Accepted long-term direction; implementation evidence pending | 2026-12-08 |
| [ADR-0038](0038-cognitive-accessibility.md) | Cognitive accessibility as shared platform behavior | Accepted | 2026-12-11 |
| [ADR-0039](0039-post-quantum-cryptography.md) | Post-quantum cryptography as hybrid migration, never solo substitution | Accepted | 2026-12-24 |
| [ADR-0040](0040-local-first-bring-your-own-cloud.md) | Local-first backends and bring-your-own-cloud | Accepted | 2026-12-26 |
| [ADR-0041](0041-personal-data-storage.md) | Encrypted SQLite as the personal-data store; user-owned sync as a protocol | Accepted | 2026-12-25 |
| [ADR-0042](0042-economie-intelligence.md) | Dutiva Économie and Dutiva Intelligence join the personal product family; Nova and GenAI are one assistant product | Accepted | 2026-12-27 |

## Reading rules

- `Proposed` material is not implementation authority.
- `Accepted` means the decision is binding; it does not prove implementation, deployment or release.
- `Accepted in part` and product-scoped acceptance bind only the parts named in the ADR.
- Implementation claims inside older ADR status paragraphs are historical unless linked validation evidence verifies them.
- ADR-0040 is the accepted target direction, but acceptance is not implementation or production migration authorization. Until implemented and verified, current backend truth remains the deployed compatibility architecture documented in the wiki and `backends/`.
- ADR-0041 binds the personal storage/sync contract independently of that backend migration: encrypted SQLite locally, no live database-file synchronization, user-owned cloud as encrypted object storage, and backup/recovery before interactive sync.
