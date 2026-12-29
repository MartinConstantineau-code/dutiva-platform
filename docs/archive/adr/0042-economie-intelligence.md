# ADR-0042: Dutiva Économie and Dutiva Intelligence join the personal product family [superseded]

**Status:** superseded — retained for history; superseded 2026-12-29; active successor(s): [ADR-0056](../../adr/0056-product-consolidation.md).
**Date:** 2026-12-27
**Deciders:** Martin Constantineau (founder)
**Applies to:** product naming, the marketing site, and consolidation of the
transitional implementations in `apps/kindbudget/`, `apps/nova/` and
`apps/genai/`.
**Builds on:** [ADR-0001](0001-native-platform.md) (the core is the product),
[ADR-0002](0002-identity-and-cross-domain-memory.md) (product isolation),
[ADR-0018](0018-one-ai-pattern.md) (one AI pattern),
[ADR-0025](0025-one-marketing-site.md) (one marketing site),
[ADR-0033](0033-pricing.md) (pricing shape), and
[ADR-0041](0041-personal-data-storage.md) (personal-data storage).

## Context

KindBudget, Nova and standalone GenAI were imported as exact transitional
snapshots so their consolidation could continue in this repository. The founder
directed on 2026-12-27 that Budget join the public product family as **Dutiva
Économie**, that GenAI join it as **Dutiva Intelligence**, and that Nova and
GenAI be merged because both belong to the same assistant product.

The older working note that Nova should absorb useful GenAI behavior while the
standalone GenAI snapshot remained only reference material described the means,
not a separate product decision. It must not be read as authorization to keep
two user-facing assistant products.

## Decision

1. **Dutiva Économie is the canonical public name of the personal budgeting
   product** consolidated from KindBudget. `apps/kindbudget/` remains a
   transitional implementation input until its behavior is rebuilt on the
   platform architecture.
2. **Dutiva Intelligence is the canonical public name of the personal
   assistant product.** Nova and standalone GenAI are one product, not two.
   Consolidation proceeds in the Nova implementation because it is the broader
   user-facing assistant shell; applicable standalone GenAI capabilities are
   ported into it rather than maintained as a separate product.
3. **Standalone GenAI is not a separate shipping product.** `apps/genai/`
   remains transitional reference and comparison source. New assistant product
   work belongs in the merged Dutiva Intelligence implementation, presently
   `apps/nova/`, and ultimately in the core-native platform architecture.
4. **The first merge increment preserves local-first multimodal assistance.**
   Nova's LiteRT-LM/Qwen2-VL path must accept images in the active prompt and
   recent conversation history, so photo understanding is no longer a
   cloud-only capability. Image bytes needed by the runtime are transient
   runtime inputs, not a new plaintext personal-data store.
5. **The architecture boundaries do not weaken.** Neither Économie nor
   Intelligence may expand Firebase, Supabase or other managed-backend
   dependence. Personal records follow ADR-0041: encrypted local SQLite or an
   equivalent reviewed encrypted store, explicit backup/restore, no live
   database-file synchronization and no cross-product data consolidation.
6. **The marketing site may present both products in development.** Its copy
   and prices remain governed by the site rules and ADR-0033: future or
   qualified wording, no launch date, no purchasable plan, and no claim that a
   public app exists before one does.

## Consequences

- `docs/brand/product-names.md` and the site catalogue name both products in
  both languages.
- The Nova/GenAI consolidation direction is settled at the product level:
  one assistant product, one implementation path, no standalone GenAI user
  product. This reverses only the older working note's Nova-first reference
  framing, not the transitional-snapshot or managed-backend boundaries.
- Importing a capability from standalone GenAI is consolidation work in this
  repository. It does not authorize copying its temporary architecture into
  core-native apps or expanding managed-cloud dependencies.
- Dedicated core-native product architecture for Économie and Intelligence is
  still future work. Until implemented and validated, the site must describe
  the products as in development and the transitional apps must not be
  represented as core-native releases.
