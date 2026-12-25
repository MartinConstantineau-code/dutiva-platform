# HR public upstream response limits

Date: 2026-12-16
Branch: `audit/dec-13-platform-remediation`

## Defects and reproduction

Several HR public-upstream paths buffered provider-controlled input without
an outer memory ceiling:

- law-monitor HTML/XML pages used unbounded `Response.text()`;
- the Québec zip Range fallback used unbounded `Response.arrayBuffer()` when
  a host ignored Range;
- zip entry inflation accumulated unlimited decompressed output;
- Greenhouse/Lever board postings and Greenhouse application forms used
  unbounded `Response.json()`.

Direct pre-fix reproductions:

- `fetchWithTimeout` accepted a 3,145,728-byte synthetic legislation HTML
  body as a successful page (`accepted 3145728`).
- `readZipEntry` accepted a synthetic deflate entry inflating to 8,388,609
  bytes (`accepted 8388609`).

The job-board defect was the same unbounded-response shape in the pre-fix
implementation. These were synthetic memory/cost exposures, not evidence of
a production-provider attack.

## Correction

The upstream readers now fail closed at streamed/declared byte ceilings:

- legislation HTML: 2 MiB;
- Justice XML fallback bodies: 8 MiB;
- Québec zip whole-file fallback bodies: 64 MiB, while a 206 answer is
  bounded to its exact requested window;
- zip central directories: 4 MiB;
- compressed zip entries: 4 MiB;
- inflated zip entry output: 8 MiB, enforced while streaming so lying
  central-directory metadata cannot hide a decompression bomb;
- board posting feeds: 8 MiB;
- one Greenhouse application form: 256 KiB.

These are edge memory/cost ceilings, not legislation, zip, job-discovery or
application policy. Over-limit public input follows the existing
unavailable/no-postings/no-form path; no extraction, redirect, statute,
posting, submission or truthful-answer rule changed. The board network
readers now live in `boardFetch.ts` so they are directly regression-testable
without importing the edge entrypoint.

## Regression evidence

Post-fix direct reproductions:

- the same 3 MiB legislation body is refused as an unsuccessful fetch;
- the same 8 MiB+1 inflated zip entry is refused with
  `zipRange: inflated entry exceeded its byte ceiling`.

Focused regression coverage passed 15/15:

- exact-ceiling acceptance and one-byte-over refusal for HTML and XML;
- exact requested-window acceptance and one-byte-over refusal for a 206 zip
  Range answer;
- declared over-ceiling whole-file fallback refusal before reading;
- compressed/inflated metadata refusal;
- inflated-output refusal when central-directory metadata lies;
- over-ceiling central-directory refusal before fetching it;
- exact-ceiling acceptance and one-byte-over refusal for board postings and
  a Greenhouse application form.

Canonical validation: `tool/backend_checks_local.sh hr-vitest` passed
53/53 files and 633/633 tests; `tool/backend_checks_local.sh hr-deno`
passed its focused suites (18/18) and edge-entrypoint typechecks. Full-gate
evidence is recorded with the commit evidence note.

## Remaining boundary

This slice does not size fixed cloud API responses for Stripe, captcha,
email, push notification, scanning, Google Calendar or similar providers.
Those remain separate evidence units. No hosted AI activation, provider
credential use, production deployment, production migration or merge
occurred.
