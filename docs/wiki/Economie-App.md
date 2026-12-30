# Économie app

## Overview

**Dutiva Économie** is Dutiva's private budgeting product. Wave R1 implementation has begun: the app now has real product scaffolding and the four restored KindBudget destinations — Today, Activity, Goals and Coach — over the exact local ledger. It is not yet the full polished ledger experience: account setup, transaction entry, management, backup/restore screens, Activity intelligence and Coach are implementation slices that follow.

**Your information and choices.** Économie is accountless and local-first. It does not connect to a bank, use a Dutiva account or sync in Wave R1. The encrypted ledger is kept on the device; the browser adapter is wired to the shared product-scoped vault machinery, but compiled browser persistence is not yet evidenced for this product.

**Availability and limits.** Goals and Coach are explicit non-functional previews. They do not calculate, store, use AI or claim availability. The shell's Activity destination explains that transaction screens are still being built rather than hiding missing capability.

For deeper money rules, see [Core: Dutiva Économie](Core-Economie.md). For the governing implementation plan, see [Wave R1 polished ledger shell](../plans/economie-wave-r1-shell.md).

## More technical details

Back to [Home](Home.md).

`apps/economie` is the Flutter product app (`package:dutiva_economie`). Its shell restores KindBudget's exact four top-level destinations inside Dutiva's adaptive design system: bottom navigation on phones, Cupertino tab behavior on Apple platforms, a navigation rail on wide windows, per-destination navigation stacks, browser places, keyboard shortcuts and quick find. Today owns the quiet Settings and data entry point.

The app composition opens the real Rust `EconomieCore` through `package:dutiva_bridge/economie.dart`; screens use a narrow `EconomieCorePort` seam and widget tests use a fake core. No ledger rule is reimplemented in Flutter. The first shell reads accounts and the exact account summary only. It labels tracked cash as member-maintained manual ledger cash, never live bank truth or safe-to-spend.

Settings already has real device-local language, theme and shared accessibility controls, including explicit low-stimulation and reduce-motion switches. Backup, restore, export and erase are honestly marked as pending Wave R1 screens; they are not fake controls.

Android, iOS, Linux and browser scaffolding exist. Android uses `ca.dutiva.economie`; iOS uses `ca.dutiva.dutivaEconomie`; browser vault and service-worker namespaces use `economie`/`dutiva-economie` only. The product has no shared keychain, application group, Android shared user id or cross-product browser vault.

## Browser persistence seam

`apps/economie/lib/web_core.dart` uses the shared `openProductWebVault` pattern with the product-scoped name `economie`. Supporting facade and bridge methods now expose encrypted at-rest snapshots, change counts and never-overwrite snapshot restoration. This is wiring and native/static evidence only in the current tree: the local machine lacks the `clang` required by `sqlite-wasm-rs`, so the wasm/browser compile and real browser recovery drill are not yet product evidence.

## Tests

The first shell has widget evidence for:

- the four restored destinations and manual tracked-cash wording;
- phone navigation and wide-window rail behavior;
- honest non-functional Coach preview wording;
- French catalogue rendering;
- quiet Settings entry and real low-stimulation/reduce-motion controls.

These are shell tests, not device, browser-persistence or complete Wave R1 evidence.
