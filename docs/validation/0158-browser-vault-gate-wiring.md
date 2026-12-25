# Validation 0158: browser-vault regression gate wiring and recovery proof

Date: 2026-12-21
Branch: `audit/dec-13-platform-remediation`

## Scope and defects

Validations 0034 and 0035 established real-browser browser-vault evidence:
Chromium WebAuthn/passkey migration, locking, takeover, reset and quota
regressions, plus Chromium/Firefox/WebKit vault-byte/key persistence and
erasure smoke. Those executable regressions cover the exact storage boundary in
issue #2: OPFS failure/quota behavior, tab close/reload, takeover handoff,
erasure and no resurrection. Two validation gaps remained:

1. those browser-vault suites were not part of non-quick `tool/gates.sh`, so a
   shared-store regression could pass the standard full local gates unless a
   person remembered separate manual commands; and
2. the browser matrix had no real-browser proof that an unreadable saved vault
   produces an accessible recovery explanation, that cancelling recovery
   preserves the unreadable bytes, or that only explicit confirmation erases
   and replaces them.

The pre-change tree reproduced the first gap through the new executable wiring
contract: `tool/gates.sh` contained no
`python3 apps/invest/test/browser_vault.py` invocation, and the new static
regression failed exactly in
`test_local_full_gates_execute_browser_vault_contracts`
(`/home/ubuntu/ci-static-browser-vault-repro-0158.log`).

The second gap was coverage, not a newly reproduced product defect. A probe of
the current implementation showed the intended behavior before regression
coverage was added; no source correction was needed for that behavior.

## Corrections and regression coverage

`tool/gates.sh` now runs both browser-vault suites in its non-quick browser
section:

- `env CHROME_BIN="$chrome" python3 apps/invest/test/browser_vault.py`
  uses the same discovered Chrome required by the existing browser-voice gate
  for its WebAuthn/Chromium regression harness;
- `python3 apps/invest/test/browser_vault_matrix.py` uses Playwright's
  Chromium, Firefox and WebKit binaries for the cross-browser storage matrix.

`AGENTS.md` lists both commands in the same before-committing contract, and
`tool/ci_static_contracts_test.py` requires them to remain in the non-quick
section.

`apps/library/test/browser_app_matrix.py` now also runs an unreadable-vault
recovery drill in each of Chromium, Firefox and WebKit:

1. open Library in a persistent browser profile and let its initial encrypted
   vault snapshot save;
2. overwrite only the synthetic OPFS `library.vault` bytes with invalid bytes;
3. close and reopen the browser context against the same profile;
4. require the exact persistent browser-copy recovery explanation in browser
   semantics;
5. in Chromium, require that explanation in the full accessibility tree;
6. open the destructive-action confirmation and require the exact erasure
   explanation in browser semantics and Chromium accessibility;
7. cancel once and require the unreadable bytes to remain byte-identical;
8. confirm explicitly and require Library to return to a usable fresh state;
   and
9. require the resulting saved copy to exist and differ from the unreadable
   bytes, proving the action neither silently kept them nor only claimed
   success.

This validates the shared recovery component through Library's real
production-shaped release-WASM browser shell. Per-app widget coverage already
checks that the shared action is reached from each product's browser-vault
failure state; this matrix does not duplicate every product shell in a real
browser.

## Evidence

Before wiring, the new static contract failed on the missing gate invocation as
quoted above.

The exact suites being wired passed locally before wiring
(`/home/ubuntu/browser-vault-local-0158-repro.log`,
`/home/ubuntu/browser-vault-matrix-local-0158-repro.log`):

```text
browser_vault.py: Ran 22 tests in 8.006s — OK
browser_vault_matrix.py: Ran 1 test in 4.119s — OK
```

After wiring, `python3 tool/ci_static_contracts_test.py` passed 15/15
(`/home/ubuntu/ci-static-browser-vault-fixed-0158.log`). The pre-change failure
is also the wiring mutation evidence: removing or omitting the first gate line
was exactly what the contract detected. The contract further requires both
commands to appear after `if ! $quick; then`, so they cannot silently move into
the quick path's absent section or outside non-quick full gates.

The strengthened production-shaped Library browser matrix passed in Chromium,
Firefox and WebKit (`/home/ubuntu/browser-matrix-recovery-0158.log`):

```text
Ran 4 tests in 95.099s
OK
```

That run includes the unreadable-vault recovery drill in all three browser
engines, including exact cancellation preservation and post-confirmation
replacement. Chromium accessibility-tree assertions passed for both the
persistent recovery explanation and the destructive confirmation body.

## Boundaries

This validation wires existing executable evidence and adds browser recovery
proof. It does not add passkey support to products beyond Invest, does not use
a physical authenticator, does not prove real eviction or physical-device power
loss, and does not exercise every product's complete application shell in a real
browser. Chromium quota evidence uses the browser quota override, not a
physically full disk. WebKit is browser-engine evidence, not physical Safari
evidence. The corrupted vault is synthetic. The conditional shared-runner
`browser-vault` job remains separate CI evidence; this validation concerns the
local/full-gates contract.

## Final tree checks

The exact final tree completed canonical non-quick `tool/gates.sh`
(`/home/ubuntu/gates-0158.log`), including the newly wired browser-vault gates
and the strengthened Library browser matrix:

```text
== env CHROME_BIN=/home/ubuntu/.local/bin/google-chrome python3 apps/invest/test/browser_vault.py
Ran 22 tests in 8.494s
OK

== python3 apps/invest/test/browser_vault_matrix.py
Ran 1 test in 4.556s
OK

== bash tool/library_browser_matrix.sh
Ran 4 tests in 96.578s
OK

== all gates passed
```

The Library matrix run rebuilt the current web-core artifact and production
application shape before executing; the Rust/application compile steps were
incremental because the exact same current-source artifacts had already been
built in the immediately preceding validation. The browser matrix itself ran
fully in all three engines.
