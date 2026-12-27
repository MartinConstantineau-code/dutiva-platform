# Validation: personal app source import

**Status:** historical local validation evidence (2026-12-27)
**Scope:** snapshot transfer of KindBudget, Nova and standalone GenAI source into `apps/`
**Environment:** Devin Linux VM, Git working trees, no production service or user data

## Result

The three source `main` trees were transferred into the platform as exact
tracked-file snapshots:

| Source | Source commit | Target | Files | Bytes |
|---|---|---|---:|---:|
| `MartinConstantineau-code/KindBudget` | `3455069fb679a9c36bc8aca6f224cc9d7abd63d1` | `apps/kindbudget/` | 259 | 74,847,826 |
| `MartinConstantineau-code/genai-assistant` | `4a2d4c499b96bb37d34572c22422fe9b37def7a1` | `apps/nova/` | 113 | 57,182,497 |
| `MartinConstantineau-code/GenAI` | `44e882ceefb9ca2e01b367babee45884ef9609a4` | `apps/genai/` | 63 | 54,565,717 |

A byte/mode parity script compared every extracted file's working-tree
bytes and executable bit with the source tree. Final parity result: zero
mismatches across 435 files. The only representation difference is inside
Git storage: KindBudget's `gradlew.bat` follows the platform's normal
`*.bat text eol=crlf` attribute, so its repository object is LF-normalized
while checkout remains CRLF like the source file.

The same source `main` trees were scanned for common secret shapes:
Google API keys, OpenAI-style keys, private-key blocks, literal Supabase
service-role assignments, literal Firebase API-key assignments and generic
literal `apiKey` assignments. Result: zero matches. This is not a full
historical secret scan because branch/tag history was not imported.

## Boundary

This evidence proves only source transfer fidelity at the recorded commits.
It does not prove the imported apps build in the platform toolchain, do not
merge their open draft pull requests, and does not validate production auth,
sync, backup, provider or backend behavior.
