# Engineering continuation — 2026-12-08

This is bounded engineering evidence, not full acceptance or production
certification. Platform baseline for this round is d9553c438882e8d86102de3059b290bb5c183048.

- Own-transport message validation: see [transport evidence](0008-browser-own-transport.md).
  Commit 25920806b78d7e2e55f459f44749445eda565625 adds independent buffer and
  request limits, byte-array checks, duplicate active identity refusal,
  and malformed control-message handling. Ten Node network subtests
  pass twice; committed source and tests match the locally tested hashes.
- Acceptance index guard: the old matrix-only checker accepted removal of
  ADR-0001-L37 when the two corresponding summary counts were reduced.
  The new tool compares exact anchor IDs and source paths against the
  three independent index files. It checks the expected ADR ranges,
  duplicate identities, schema and declared counts. Against the actual
  matrix and a local projection of IDs/paths/lines retrieved from the
  GitLab index files: 359/359 matched. Eleven unit tests passed; the
  removed-row variant now fails. Full checkout and current-source
  excerpt checks were not rerun this round. Run
  `python3 tool/check_acceptance_index.py --matrix-only` and
  `python3 tool/test_acceptance_index.py`. The local Dart gate now runs
  these snapshot checks without freezing current ADR line numbers.
  The checker does not establish atomic semantic completeness or prevent
  coordinated modification of the underlying indexes and matrix.
- HR authority candidate: source at HR main
  87bc7b527c1849454025eaf08d99faa5c82db8de4ae46de10bd806bea2494e59,
  SHA-256 c1d27d4eb49857ddfd2bf969c2f4a68ec8af065f06b8c84c22cdd62d3f0e327d.
  Original helper accepts malformed expiry/ceiling fixtures; candidate
  denies them, retains legitimate null expiry and omitted-kind defaults.
  94 comparative/helper tests passed, including 64 valid combinations,
  malformed data, simulated scoped reads, revision and proposal-digest
  binding. These are mocked reads, not DB authority or concurrency proof.
  Previous 39 HR payload and 141 Ops candidate tests reran successfully.
  Product candidates remain outside the public platform repo and uncommitted
  in their own repos pending mandatory checks. Database schema constraints
  already protect normal data; no production bypass is asserted.
- PostgreSQL, Rust, Flutter/Dart and Deno runtimes remain unavailable here.
  CI branch pipeline 3168582739 failed all eight jobs on quota. No deploy
  or production setting changed. MR !144 remains draft; full gates not
  run, no acceptance status promoted. The separate atomic claim-time
  expiry/authority problem is not solved by helper hardening.
