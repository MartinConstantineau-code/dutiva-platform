# Imported personal app implementations

**Status:** implemented_in_part source snapshot transfer (2026-12-27)
**Applies to:** `apps/kindbudget/`, `apps/nova/`, `apps/genai/`
**Machine-readable manifest:** [`apps/imported-personal-sources.json`](../../apps/imported-personal-sources.json)
**Evidence:** [Personal app source import validation](../validation/personal-app-source-import.md)

[Lire le survol en français (à réviser)](../fr/Imported-personal-apps.md)

## Overview

[Dutiva Économie and Dutiva Intelligence](../adr/0056-product-consolidation.md) are the approved product directions. KindBudget, Nova and GenAI are existing app implementations brought into this repository for consolidation. They are not three additional integrated Dutiva products. KindBudget is a standalone Android app input; Nova is the user-facing assistant input; standalone GenAI is a reference and extraction input, not a separate future assistant product. The details below distinguish transferred source from completed integration.

[Understanding Dutiva](../README.md)

## More technical details

## What is here

Three GitHub-hosted personal app repositories were transferred into this
repository as exact tracked-file snapshots of their `main` branches:

| Target | Source repository | Source commit | Product status |
|---|---|---|---|
| `apps/kindbudget/` | [`MartinConstantineau-code/KindBudget`](https://github.com/MartinConstantineau-code/KindBudget) | `3455069fb679a9c36bc8aca6f224cc9d7abd63d1` | Transitional standalone KindBudget Android implementation |
| `apps/nova/` | [`MartinConstantineau-code/genai-assistant`](https://github.com/MartinConstantineau-code/genai-assistant) | `4a2d4c499b96bb37d34572c22422fe9b37def7a1` | Transitional Nova web/PWA and Android assistant implementation |
| `apps/genai/` | [`MartinConstantineau-code/GenAI`](https://github.com/MartinConstantineau-code/GenAI) | `44e882ceefb9ca2e01b367babee45884ef9609a4` | Standalone GenAI reference/prototype for the merged Dutiva Intelligence product, not a separate user-facing product |

The initial transfer was a snapshot, not a Git-history import. Source
branch/tag history and draft pull-request branches were not imported; do not rely on their availability. The manifest records the exact source commits, file counts,
byte counts and the draft pull-request heads known at transfer time.

Current content is one step newer for two inputs: `apps/kindbudget/` now
includes the consolidated KindBudget sync stack through source head
`2ee879292647e9e00dad3500eb54d614493f9ddb`, and `apps/genai/` now includes
the consolidated SQLCipher/backup stack through source head
`2e5e2ced00ad412c595944d32eaaada1ede49867`. Those are preservation ports in
this repository. The original source-repository pull requests were merged on
2026-12-29 (KindBudget #21 through #29 and GenAI #3 through #4), but the
ported snapshots are still not revalidated production behavior. Nova had no
open unmerged draft pull-request heads at transfer time.

## Operating boundary

These directories are consolidation and migration inputs. They are **not**
core-native Dutiva product apps: they do not use `dutiva-core`, the shared
Flutter shell, the shared design/l10n packages, or the platform's per-product
backend layout. Their presence does not amend the consolidated platform, isolation or
per-product-core records ([ADR-0043](../adr/0043-platform-public-surface.md),
[ADR-0046](../adr/0046-identity-privacy-security.md)) or the product
consolidation record ([ADR-0056](../adr/0056-product-consolidation.md)), and it
does not authorize expanding Firebase, Supabase or other managed-database
dependence.

New consolidation work belongs only in `dutiva-platform`. The imported commits record provenance; the old repositories are retired and must not be required for new work or builds.

Nova is the implementation path for the merged user-facing assistant product,
Dutiva Intelligence. Standalone GenAI is not a separate shipping product; it
remains reference/prototype code whose applicable capabilities are ported into
the Nova implementation. The first merge increment added local LiteRT-LM image
inputs for the active prompt and recent image-bearing turns, plus image
attachments in requests to a configured local Ollama/OpenAI-compatible server,
removing the photo-understanding cloud-only restriction while leaving web
search as the capability that still requires cloud inference. Image files
passed to the LiteRT-LM runtime are temporary cache inputs deleted after local
inference, including cancellation; they are not a plaintext personal-data
store. [ADR-0056](../adr/0056-product-consolidation.md)
records the founder's product-level consolidation decision.

KindBudget is the transitional implementation input for Dutiva Économie. Both
new personal products remain in development and must follow ADR-0045's
encrypted-local-storage and backup/sync boundaries as consolidation continues.

## Import-specific cautions

- `apps/nova/apps/android/local.properties` is part of the source snapshot
  and contains only a machine-local SDK path. It is not a secret, but it is
  not portable configuration either; remove or replace it when the Android
  build is integrated into the platform toolchain.
- Large media, WASM and Android runtime artifacts were copied because they
  are tracked source inputs in the original repositories. Their presence is
  preservation, not a decision that the same binary distribution method is
  correct for the platform.
- KindBudget's sync stack and standalone GenAI's encryption/backup
  stack have been ported here as consolidated preservation snapshots.
  Their original source-repository pull requests are merged, but the ported
  snapshots must still not be treated as revalidated production behavior.
