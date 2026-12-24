# Validation 0166: browser-vault write interruption

Date: 2026-12-21
Branch: `audit/dec-13-platform-remediation`

## Scope

Issue #2 requires durable browser-vault persistence evidence, including
interruption behavior. Validations 0034 and 0035 already cover quota refusal,
ordinary reload, targeted erasure and key replacement. Validation 0100 covers
native snapshot restore interruption on disposable loop devices. The remaining
gap in the browser matrix was abrupt loss of the browser process while an OPFS
replacement write was still open.

This validation adds a real Chromium/Firefox/WebKit persistent-profile drill:
the prior encrypted vault bytes and wrapped key must survive a killed browser
write whole, with no partial replacement visible. The bytes are synthetic and
the harness is local. This is browser-process crash evidence, not physical
power-loss evidence.

## Reproduction and root cause

Before implementation the browser vault matrix had no crash-interruption
drill:

```text
browser crash interruption drill: MISSING
missing markers: test_interrupted_write_leaves_prior_vault_whole, SIGKILL, __chunksWritten
```

(`/home/ubuntu/repro-0166-missing-crash-drill.log`)

The root cause was a verification gap, not a newly reproduced product defect:
the matrix could prove ordinary reload/erasure behavior without proving the
atomic-write assumption in `vault_store.js` (`the write lands whole, on close`)
under abrupt process loss.

## Implemented correction

`apps/invest/test/browser_vault_matrix.py` now runs
`test_interrupted_write_leaves_prior_vault_whole` in Chromium, Firefox and
WebKit persistent profiles. For each browser the test:

1. writes a small synthetic vault generation and records the wrapped key;
2. starts an eight-megabyte replacement through the real `dutivaVault(...).save`
   path;
3. uses page-local instrumentation around
   `FileSystemWritableFileStream.prototype.write` only to control write
   granularity and timing. Every chunk still goes through the browser's real
   `write` implementation. The instrumentation copies chunks with `slice`: a
   rehearsal showed WebKit can otherwise write a view's whole backing buffer
   rather than only the requested subrange;
4. waits until at least two real chunks have been accepted, so the browser is
   genuinely part-way through the replacement write;
5. identifies the disposable browser process or processes belonging only to
   that temporary profile through `/proc` and kills them with `SIGKILL`;
6. reopens the same persistent profile and requires the original vault bytes
   and wrapped key to be exact, with no partial replacement visible; and
7. writes a small later generation and requires those exact new bytes, proving
   the profile remains writable and the probe can distinguish a committed
   replacement from preserved old bytes.

The matrix was already wired into non-quick full gates, so the new drill is
part of the executable regression gate rather than a manual note.

`docs/wiki/Store-and-Encryption.md` now records the crash-interruption rule
and the instrumentation boundary.

## Regression evidence

Python compilation passed:

```text
python3 -m py_compile apps/invest/test/browser_vault_matrix.py
```

The complete matrix passed locally on the implemented tree:

```text
python3 apps/invest/test/browser_vault_matrix.py
..
----------------------------------------------------------------------
Ran 2 tests in 11.673s

OK
```

(`/home/ubuntu/browser-vault-matrix-0166-second.log`)

The two tests are the pre-existing reload/erasure/key-replacement matrix and
the new interruption matrix; each loops Chromium, Firefox and WebKit in
`subTest`s. The interruption test's internal assertions require at least two
accepted replacement chunks before `SIGKILL`, the writable still open before the kill, exact prior bytes
after reopen, the exact original wrapped key, and exact later replacement
bytes after a normal write.

## Architectural assessment

No product code changed. The correction belongs in browser storage validation:
`vault_store.js` already relies on OPFS writable close atomicity, and the test
now exercises the browser implementation of that boundary under abrupt process
loss. The wiki is synchronized with the executable rule.

## Boundaries

- This proves browser-process crash behavior in Playwright-controlled Chromium,
  Firefox and WebKit persistent profiles. It does not prove operating-system
  power loss, disk failure, physical Safari, physical assistive technology or
  production deployment behavior.
- The write splitting is instrumentation for timing and observability. It is
  not a mock of OPFS: each chunk is written with the browser's real writable
  stream, and the writable is never closed before the process is killed.
- The test uses Linux `/proc` to identify disposable browser processes. If a
  future browser launcher stops putting the profile in its process command
  line, the test fails closed rather than skipping the crash evidence.
- Synthetic bytes are used. No member data, production endpoint, production
  database, deployment or merge was involved.

## Final tree checks

Canonical full gates completed successfully on the final tree
(`/home/ubuntu/check-0166-gates-final.log`, exit 0). The run included the
updated browser-vault matrix:

```text
== python3 apps/invest/test/browser_vault_matrix.py
..
----------------------------------------------------------------------
Ran 2 tests in 12.231s

OK
```

and ended:

```text
== all gates passed
```

`dart run tool/check_docs.dart` passed before this final section was added
over 331 Markdown files; it is rerun after this edit and recorded in the
commit evidence. `git diff --check` also passed on the final tree.
