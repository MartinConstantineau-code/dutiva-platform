# Économie app

## Overview

**Dutiva Économie** is Dutiva's private budgeting product. Wave R1 implementation has begun: the app now has real product scaffolding, the four restored KindBudget destinations — Today, Activity, Goals and Coach — a short first-run setup and ledger essentials over the exact local ledger. It is not yet the full polished ledger experience: stable history paging, backup/restore screens, Activity intelligence and Coach are implementation slices that follow.

**Your information and choices.** Économie is accountless and local-first. It does not connect to a bank, use a Dutiva account or sync in Wave R1. The encrypted ledger is kept on the device; the browser adapter is wired to the shared product-scoped vault machinery, but compiled browser persistence is not yet evidenced for this product.

**Availability and limits.** Goals and Coach are explicit non-functional previews. They do not calculate, store, use AI or claim availability. Activity currently uses the core's bounded recent-entry compatibility list; stable paging, search and intelligence are later Wave R1 slices, not hidden capability.

For deeper money rules, see [Core: Dutiva Économie](Core-Economie.md). For the governing implementation plan, see [Wave R1 polished ledger shell](../plans/economie-wave-r1-shell.md).

## More technical details

Back to [Home](Home.md).

`apps/economie` is the Flutter product app (`package:dutiva_economie`). Its shell restores KindBudget's exact four top-level destinations inside Dutiva's adaptive design system: bottom navigation on phones, Cupertino tab behavior on Apple platforms, a navigation rail on wide windows, per-destination navigation stacks, browser places, keyboard shortcuts and quick find. Today owns the quiet Settings and data entry point.

The app composition opens the real Rust `EconomieCore` through `package:dutiva_bridge/economie.dart`; screens use a narrow `EconomieCorePort` seam and widget tests use a fake core. No ledger rule is reimplemented in Flutter. The shell reads accounts, buckets, current-month budget rows, recurring rules/review items, bounded recent entries and the exact account summary. It labels tracked cash as member-maintained manual ledger cash, never live bank truth or safe-to-spend.

First-run setup is short and reviewable: it explains local-first operation; offers language, theme, one of four controlled calm accent palettes and low-stimulation/reduce-motion choices; creates one real account with an exact signed opening position; offers KindBudget's five starter buckets as visible editable choices with monthly limits; and can create one optional monthly income rule. It never creates fake accounts, balances or hidden categories, can be skipped without creating money state and does not prompt for backup creation. Skipping leaves a real Open setup path in Today. During one wizard session, unchanged retries use deterministic operation identifiers so the core's receipts can prevent duplicate partial writes; changed input intentionally becomes a new operation. Dated writes use the device IANA timezone exposed by the core, and current month/first monthly due dates come from core calendar helpers rather than Flutter reimplementing financial calendar rules. If the platform cannot identify a timezone, setup refuses rather than inventing calendar context.

Settings has the same real device-local language, theme, palette and shared accessibility controls, including explicit low-stimulation and reduce-motion switches. Backup, restore, export and erase are honestly marked as pending Wave R1 screens; they are not fake controls.

Ledger essentials are real core-backed screens. Today has the quick-entry action plus contextual account management: accounts can be created, renamed, credit-limit edited, archived and restored. Activity lists bounded recent entries and contextual bucket management: buckets can be created, renamed, icon/color edited, archived and restored. Quick entry is a bottom sheet for expense, refund, income and transfer records. It uses exact amount expressions and helper factors through the core; when arithmetic does not fit Canadian cents exactly, the member sees the exact rational consequence and must explicitly accept the proposed half-up rounded amount. Mood stays visible for expenses, while notes, exact time and tax-review metadata sit behind More details. Transfers collect source and destination accounts, but the core's exact liability matrix owns the balance deltas. New same-day entries capture the real current exact timestamp by default because an account's opening position is a same-day reconciliation cutoff; backdating switches to date-only unless the member explicitly chooses an exact time, so the app does not invent time precision for older entries. Editing keeps account, entry type and transfer direction fixed, applies only exact corrections through the core, preserves an existing exact timestamp unless the member explicitly changes it, and preserves pre-tax/tax-review metadata. Deletion requires confirmation and uses the core's audited reversal/tombstone behavior.

Planning operations are also thin core-backed surfaces. Bucket rows show the current exact monthly position, including the difference between no allocation row, an explicit no-limit row and explicit zero. A bucket's monthly-limit sheet writes effective-dated allocation rows without rewriting earlier months, and the move-room sheet uses the core's atomic transfer contract between two explicitly limited buckets. Recurring items support expense, refund and income rules with weekly, biweekly, semimonthly or monthly cadence, optional account linkage, required bucket linkage where the core requires it and an automation switch. Automatic exact occurrences are processed when the workspace reloads; manual or dependency-blocked occurrences appear in a prominent Due now review card with log/skip actions. Review-required occurrences remain visible even after automation advances the rule's next due date, and same-day reconciliation ordering explains why a date-only occurrence cannot be logged without inventing time.

Account management includes the friendly Check this account flow. The member enters the presently observed balance; the core records an append-only exact reconciliation from that instant and the sheet reports whether the ledger matched or what signed difference was applied. Account sheets also expose bounded exact check history. There are no constant stale warnings.

Android, iOS, Linux and browser scaffolding exist. Android uses `ca.dutiva.economie`; iOS uses `ca.dutiva.dutivaEconomie`; browser vault and service-worker namespaces use `economie`/`dutiva-economie` only. The product has no shared keychain, application group, Android shared user id or cross-product browser vault.

## Browser persistence seam

`apps/economie/lib/web_core.dart` uses the shared `openProductWebVault` pattern with the product-scoped name `economie`. Supporting facade and bridge methods expose encrypted at-rest snapshots, change counts and never-overwrite snapshot restoration. The product bridge compiles for `wasm32-unknown-unknown`, the web core build completes and the release browser shell compiles locally. [Validation 0264](../validation/0264-economie-wave-r1-setup-browser.md) records local compiled-browser setup completion and the 3-browser recovery/unsupported/save-retry shard. That evidence is still not a real-phone install, public hosting or production proof.

## Tests

The first shell has widget evidence for:

- the four restored destinations and manual tracked-cash wording;
- phone navigation and wide-window rail behavior;
- honest non-functional Coach preview wording;
- French catalogue rendering;
- quiet Settings entry, real language/theme/palette controls and real low-stimulation/reduce-motion controls;
- first-run setup presentation and creation of the reviewed account, five starter buckets, five monthly allocations and optional monthly income rule through the core port;
- quick expense creation with exact amount parsing, mood selection, bucket/account linkage and live Activity refresh through the core port;
- explicit confirmation before a fractional-cent helper result is rounded;
- contextual account and bucket edit, archive and restore behavior;
- transfer source/destination capture through the core contract;
- transaction correction preserving tax-review metadata and confirmed deletion through the core port.

These are shell tests, not device, browser-persistence or complete Wave R1 evidence.
