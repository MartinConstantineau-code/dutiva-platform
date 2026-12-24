# Press/Ops edge request-body limits — 2026-12-16

This is regression evidence for implemented edge-memory boundaries. It is
not hosted-provider activation, production-provider integration evidence or
production deployment evidence.

## Defects reproduced

`press-ai`, `press-desk`, `ops-ai` and `ops-sweep` parsed each request with
`req.json()` and had no outer byte ceiling. Their inner product caps did not
bound the JSON document itself: irrelevant padding could make the envelope
arbitrarily large while the useful fields remained small and valid.

Before the correction, a padded 34,603,092-byte `press-ai` `chat_threads`
envelope was accepted and returned normally:

```text
press-ai 200 {"threads":[]} bytes 34603092
```

A padded 1,048,624-byte `press-desk` `run-all` envelope carrying the
synthetic sweep secret was accepted and dispatched the sweep path:

```text
press-desk 200 {"kind":"feeds","orgs":0,…} bytes 1048624 locks 2
```

A padded 34,603,085-byte `ops-ai` `tools` envelope was accepted and returned
the member's ordinary tool list:

```text
ops-ai 200 {"role":"member","tier":"member","tools":[…] bytes 34603085
```

A padded 1,048,609-byte `ops-sweep` `run-all` envelope carrying the
synthetic sweep secret was accepted, acquired the lock and completed the
synthetic sweep:

```text
ops-sweep 200 {"run_id":"…","status":"ok",…} bytes 1048609 locks 1
```

The large inputs were therefore accepted as requests rather than refused at
the transport boundary. This is a memory/cost boundary defect independent
of attachment validation, file validation, authorization, sweep authorization
or model routing.

## Correction

Press and Ops each now have a product-local bounded streaming JSON reader in
their own `_shared/httpBody.ts`. The copies are deliberate: product backends
remain independently deployable and do not acquire cross-product backend
dependencies. Both declared numeric length and actual streamed byte count
are enforced; a false small length cannot stream past the ceiling.

`press-ai` and `ops-ai` read at most 32 MiB. That leaves room for the
largest legitimate assistant payload under existing product validation:
four image data URLs just under their existing 7,000,000-character caps,
plus bounded text/context/routing fields. One Press kit upload is smaller
than that. These are not new message-length, attachment or file policies.

`press-desk` and `ops-sweep` read at most 64 KiB. Legitimate bodies carry
only an action, organization/feed/prompt ids and small routing fields.
These are not new sweep input policies.

Over-limit input returns 413 `request_too_large` before authentication,
sweep-secret comparison, lock acquisition, member authorization, usage or
model/provider work. Malformed JSON, JSON null and JSON arrays stay on the
existing 400 `bad_json` validation path.

## Evidence

Focused Deno validation passed 16/16 tests:

- `press-ai` and `ops-ai`: declared over-limit refusal before
  authentication/work, exact-ceiling valid execution, false-small
  streamed-length refusal, and malformed/null/array bad-input validation.
- `press-desk` and `ops-sweep`: declared over-limit refusal before sweep
  dispatch, exact-ceiling valid execution, false-small streamed-length
  refusal, and malformed/null/array bad-input validation.

Canonical `tool/backend_checks_local.sh press-deno` validation passed
72/72 function tests (188 steps), type-checked every Press edge entrypoint,
and passed the separate Press newsroom validation 21/21. Canonical
`tool/backend_checks_local.sh ops-deno` validation passed 51/51 tests
(74 steps) and type-checked every Ops edge entrypoint. Full `tool/gates.sh`
evidence is recorded with the commit evidence.
