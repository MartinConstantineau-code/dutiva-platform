# Validation 0078: dependency-security gate

Date: 2026-12-18. This record covers the Rust dependency-security merge gate.
It is not a dependency audit of npm, Dart/Flutter, Gradle, Docker images or
operating-system packages.

## Reproduced defect

The full gate run for validation 0077 printed both:

- `skipped: cargo deny (cargo install --locked cargo-deny)`
- `== all gates passed`

A required dependency-security check could therefore be absent while the gate
still reported success. The root cause was an explicit conditional skip in
`tool/gates.sh`, not a cargo-deny failure.

## Implemented correction

`tool/gates.sh` now fails closed when `cargo-deny` is missing. The
dependency-scan invocation itself is unchanged:
`cargo deny --workspace check advisories bans sources`. `AGENTS.md`'s gate
list now names that required scan, and `README.md` tells Linux/iOS gate hosts
to install it. A static regression in
`tool/ci_static_contracts_test.py` forbids reintroducing the skip.

`cargo-deny` 0.22.3 was installed locally with the documented command
`cargo install --locked cargo-deny`.

## Dependency evidence

The first scan on 2026-12-18 reached `advisories ok, bans ok, sources ok`, but
reported three yanked Serde 1.0.229 packages (`serde`, `serde_core` and
`serde_derive`). The direct minimum versions were raised to 1.0.230 and the
lockfile now uses 1.0.230 for all three. The final scan again reached
`advisories ok, bans ok, sources ok` with no yanked-crate warnings.

The final scan still reports 23 duplicate-version warnings. `deny.toml`
deliberately configures duplicates as warnings because they come from upstream
release cadence; they are reviewed output, not passed-off as absent and not a
cargo-deny failure.

## Regression evidence

Commands run locally on 2026-12-18:

- Pre-correction `python3 tool/ci_static_contracts_test.py`: failed because
  `skipped: cargo deny` was present in the gate script.
- Post-correction `python3 tool/ci_static_contracts_test.py`: 10/10 passed.
- Final `cargo deny --workspace check advisories bans sources`: exit 0;
  `advisories ok, bans ok, sources ok`; no yanked-crate warnings.
- Full `tool/gates.sh`: passed on the final tree, ending with
  `== all gates passed`. The same run printed
  `== cargo deny --workspace check advisories bans sources` and
  `advisories ok, bans ok, sources ok`; no `skipped: cargo deny` line was
  present.

No skipped test was counted as passed.

## Boundaries

- The duplicate warnings remain visible until upstream dependency chains
  converge or the reviewed policy changes.
- This does not prove the GitLab runner host has cargo-deny installed; an
  uninstalled host now fails honestly instead of silently passing.
- No production deployment or merge exists.
