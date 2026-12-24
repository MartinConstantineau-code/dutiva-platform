# Sentinel edge request-body limits — 2026-12-16

This is regression evidence for implemented edge-memory boundaries. It is
not managed-device execution evidence, production deployment evidence or
production cron/secret evidence.

## Defect reproduced

`sentinel-ai` and `sentinel-bot` parsed each request with `req.json()` and
had no outer byte ceiling. Their inner product caps did not bound the JSON
document itself: irrelevant padding could make the envelope arbitrarily
large while the useful fields remained small and valid.

Before the correction, a padded 1,048,609-byte `sentinel-bot` `run-all`
envelope carrying the synthetic sweep secret was parsed and dispatched the
sweep:

```text
bot 200 {"organizations":1,"warnings":3} bytes 1048609 rpcs sentinel_acquire_lock,sentinel_purge_deleted_orgs,sentinel_release_lock
```

Before the correction, a padded 34,603,108-byte `sentinel-ai` chat envelope
was parsed and reached the synthetic model route once:

```text
ai 200 {"thread_id":"…","reply":"ok","sources":[],"suggestion_id":null,"crisis":false} bytes 34603108 modelCalls 1
```

The large inputs were therefore accepted as requests rather than refused at
the transport boundary. This is a memory/cost boundary defect independent
of attachment validation, report validation, authorization or model routing.

## Correction

Sentinel now has a product-local bounded streaming JSON reader under
`backends/sentinel/supabase/functions/_shared/httpBody.ts`. Both declared
numeric length and actual streamed byte count are enforced; a false small
length cannot stream past the ceiling.

`sentinel-ai` reads at most 32 MiB. That leaves room for the largest
legitimate payload under existing product validation: four image data URLs
just under their existing 7,000,000-character caps, plus bounded
text/context/routing fields. It is not a new message-length or attachment
policy.

`sentinel-bot` reads at most 16 MiB. That leaves room for the worst UTF-8
encoding of an nmap report at the existing five-million-UTF-16-code-unit
cap, plus ids and small routing fields. It is not a new report-size policy.

Over-limit input returns 413 `request_too_large` before authentication,
sweep-secret comparison, lock acquisition, member authorization, usage or
model/provider work. Malformed JSON, JSON null and JSON arrays now stay on
the endpoints' existing 400 `bad_json` validation path instead of risking
property access on a non-object.

## Evidence

Focused Deno validation passed 9/9 tests:

- `sentinel-bot`: declared over-limit refusal before sweep dispatch;
  exact-ceiling valid execution; false-small streamed-length refusal;
  malformed/null/array bad-input validation; ordinary small unauthorized
  input still reaches sweep-secret validation.
- `sentinel-ai`: declared over-limit refusal before authentication or a
  model call; exact-ceiling valid execution on the fixed crisis path;
  false-small streamed-length refusal; malformed/null/array bad-input
  validation.

Canonical `tool/backend_checks_local.sh sentinel-deno` validation passed
67/67 test files (96 steps) and type-checked every Sentinel edge
entrypoint. Full `tool/gates.sh` evidence is recorded with the commit
evidence.
