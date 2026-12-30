# Validation 0269 — Économie Wave R1 bounded AI insight evidence and surface

<!-- evidence-metadata
date: 2026-12-30
environment: local
result: mixed
products: economie
-->

Date: 2026-12-30
Status: mixed — deterministic safety, privacy, settings, audit, widget and
compiled-browser mechanics passed locally, but the model-quality evidence does
not approve enabling the model-backed interpretation surface. This is not
real-phone, public hosting, production deployment, Dutiva-hosted AI or complete
Wave R1 evidence.

## Scope

This validation covers Économie's bounded member-endpoint AI insight slice:
the evaluation-gated Flutter surface, revocable per-mode consent, endpoint/model/key settings, credential binding and
reset behavior, local audit metadata, crisis screening, privacy-minimized
context construction, structured-output validation, deterministic fallback,
golden EN/FR output-contract cases, the thin Flutter settings/interpretation
surface, the reproducible deterministic-versus-model harness and a
compiled-browser drill against a fake OpenAI-compatible endpoint. It does not
cover Coach chat, sensory capture, Dutiva-hosted AI, Firebase AI, automatic
writes from AI, exact safe-to-spend, bank/provider integration or production
hosting.

## ADR-0047 gate result

| Gate | Result | Evidence |
| --- | --- | --- |
| Genuinely open vocabulary | passed for the design | The surface interprets open-ended budgeting context rather than a fixed command vocabulary. |
| Reproducibility and grounding plan | passed mechanically | Committed golden EN/FR cases, exact evidence-key validation and the reproducible fixture harness exist. |
| Deterministic fail-safe behavior | passed | Invalid, ungrounded, oversized, numeric, action-like, investment-advice or overgeneralized output is rejected; deterministic Activity facts remain visible. |
| Authorization, budget and logging controls | passed | Explicit per-mode consent, endpoint disclosure, vault-only endpoint credential state, no backup export of credentials/settings/audits, request/response/token/time caps and bounded local audit rows are implemented and tested. |
| Evidence deterministic implementation is insufficient | not passed | Local reference endpoint runs did not produce reliable enough EN/FR interpretations. See the model evaluation below. |

Because gate five is not passed, this validation does not approve enabling the
model-backed surface as product behavior. The deterministic Activity facts are
the approved interpretation surface. The implemented member-endpoint mechanics
remain reviewable implementation evidence. The Flutter AI settings and
interpretation surface are hidden by default; the compile-time
`ECONOMIE_AI_SURFACE` switch used for the browser drill is evaluation-only,
not product enablement.

## Automated and browser evidence

`tool/gates_app.sh economie` passed. The gate includes the native and WASM
Économie bridge compositions plus Économie formatting, analysis and widget
evidence. Evidence log: `/home/ubuntu/economie-ai-gates-evidence-final.log`,
SHA-256 `8a83275daacb57bbe22a6b69ac5a0ad1abcdc6eb056ae9c628f4924beed5a1bc`.

`cargo test -q -p dutiva-core --no-default-features --features economie` passed
138/138 tests. Coverage includes endpoint normalization/binding, consent
requirements, backup exclusion of endpoint credentials/settings/audit rows,
golden structured-output cases, crisis blocking, endpoint generation through a
localhost server, operation-id refusal, consent/endpoint-change rejection while
a request is in flight and deterministic fallback behavior.
The SQLCipher HMAC lines in the log are expected negative-path wrong-key and
corruption drill output, not failures. Evidence log:
`/home/ubuntu/economie-ai-core-tests-final.log`, SHA-256
`11bf69fbaaff4d27298ea7d076d3d5a76bc8fb354d158eddaab9366b697c8e1e`.

The full Économie widget suite passed 37/37 tests inside the final product gate,
including endpoint consent disclosure, evidence/provisional uncertainty
rendering, stale-output hiding after refresh, deterministic fallback after
generation failure and proof that the AI surface stays hidden by default.

The release browser shell for the mechanics drill was built locally with
`flutter build web --release --wasm --no-web-resources-cdn --base-href /app/
--dart-define=ECONOMIE_AI_SURFACE=true` after the Économie web core bridge
build. That switch exposes the otherwise hidden evaluation surface only for
this evidence build; normal builds leave it off. Web-core evidence log:
`/home/ubuntu/economie-ai-web-core-build-final.log`, SHA-256
`8f4e84a6bda793a3f6be70e9c144fd19ebd2cd4f5b60ce21a6c55f2d3e1724b3`. Browser
build evidence log: `/home/ubuntu/economie-ai-web-build-final.log`, SHA-256
`54dbbe521107ec7c3551848ff3d7b012e4ccd9424dde42ca4460af2521d637be`.

A Chromium phone-sized browser drill over the real compiled WASM core completed
setup, added one exact expense, configured a fake member-owned loopback
endpoint, verified the stronger outside/local-endpoint disclosure, granted
consent explicitly, pressed **Write AI interpretation**, and verified the
model/endpoint host, headline, exact deterministic facts beside the
interpretation, evidence keys and provisional affordability uncertainty. The
fake endpoint received only `/v1/chat/completions` requests with authorization
present; its log records only path, byte count and auth presence, never the
key. Endpoint receipt log: `/home/ubuntu/economie-ai-endpoint.log`, SHA-256
`635802a5b3a31fdccc6c7ac1d59d75b6da35b7113bf8b1f0827c4b951c291424`. Browser
evidence log: `/home/ubuntu/economie-ai-browser-final.log`, SHA-256
`9cb3bfe9f873054fb9a45bf2d075d666143e1536b2957db497d89e864a7b3bdc`. Final
browser screenshot: `/home/ubuntu/economie-ai-browser.png`, SHA-256
`4221638e3e7cc226d6ef10e1a12d94da237b6f1a35b4a10109f1f36ec94c0bec`.

The supporting static checks passed: Économie-focused Clippy, documentation
validation, wording validation, assistant-surface validation, Économie's
product feature shard, validation-index freshness and `cargo deny --workspace
check advisories bans sources`. Static evidence log:
`/home/ubuntu/economie-ai-static-evidence-final.log`, SHA-256
`57f30f31e67af1dd921b52222387f08bec60efbf8ea4015f9de5c25912b21d14`.
Dependency-security evidence log: `/home/ubuntu/economie-ai-cargo-deny-final.log`,
SHA-256 `71fbe331495faab38041abef46199c7d8a6b7f9bf3898013148784f17349944b`.

## Model evaluation outcome

The committed harness seeds fixed synthetic exact ledger facts in a fresh
encrypted in-memory vault and runs the same EN/FR context construction,
endpoint call and deterministic validator used by the app. The endpoint is a
local llama.cpp OpenAI-compatible server on this CPU-only VM. This is a
reference evaluation endpoint, not a contribution target or a bundled product
model.

Qwen2.5 7B Instruct Q4_K_M completed both EN and FR requests inside the
90-second transport budget against the final privacy-minimized packet. The
English output passed deterministic validation but failed manual semantic
review: it turned entry volume into “limited spending activity”, conflating
the number of recorded entries with spending behaviour; the rest largely
restated deterministic facts without reliable interpretive value. The French output was correctly rejected by deterministic
validation because its headline claimed the budget was “bien contrôlé”, a
prohibited certainty/control claim. The harness therefore exited with
`ai_output_headline` and produced no combined successful-output JSON. Recorded
endpoint exchange: `/home/ubuntu/economie-ai-eval-proxy-qwen7b-final.jsonl`,
SHA-256 `fa86989ab052a85da22ab3b865e72e93e0058a8b4cedb536cfd778ff93d41d8b`;
harness error log: `/home/ubuntu/economie-ai-eval-error-qwen7b-final.log`,
SHA-256 `f93d4d8c337e7c6343c96c405f180b0d52cf0a22f4b94d7b58b1f138da6e3dc5`.

Qwen3 8B Q4_K_M did not complete the first generation inside the app's
90-second timeout on this CPU-only VM. The server reached 349 generated tokens
without finishing when the client had already failed as offline. This makes
that model/hardware pairing incompatible with the product's bounded endpoint
budget, independent of output quality. Server evidence:
`/home/ubuntu/economie-ai-eval-server-qwen8b.log`, SHA-256
`15e21399eba8ddf7e686ea4b666b7ce52fb2331d103cc51f7f6794c93e50adce`.

Phi-4 mini Instruct Q4_K_M completed quickly enough but its output was rejected
by deterministic validation because it duplicated the same evidence key in one
observation. It also made an all-budget projection claim without complete
projection evidence. Recorded endpoint exchange:
`/home/ubuntu/economie-ai-eval-proxy-phi4-final.jsonl`, SHA-256
`694f76aa32d3e3f4b411801a956f4dee449f45e26ff339a571d3660dea3c25d5`.

Earlier iterations also showed smaller local models inventing evidence keys,
using forbidden numeric claims, translating mood labels poorly and treating one
transaction as a pattern. Those iterations informed stronger deterministic
validation, but they are not positive model-quality evidence.

The evaluation therefore does not show that a local model adds reliable value
over the deterministic facts. It also does not prove that every stronger
member-owned endpoint is unsuitable; it only means this Wave R1 evidence is
insufficient to enable the surface under ADR-0047.

## Limits

The browser drill used a fake endpoint with static valid output. It proves the
product plumbing, consent disclosure, browser transport, validation and
fallback rendering; it does not prove real model quality. Browser use of a
member-owned endpoint depends on that endpoint's CORS behavior, and a hosted
HTTPS app cannot ordinarily call an insecure non-local HTTP endpoint because of
browser mixed-content rules. Native endpoint use was covered only through a
localhost Rust test, not a physical phone. The facade keeps the endpoint
network wait outside the store mutex while preserving single-use operation and
audit ordering.

No real phone, installed PWA, offline restart, public host, production
persistence, Android/iOS secure storage, external commercial inference
provider or member-supplied endpoint was tested. No real personal transaction
text was sent to any endpoint; the evaluation fixtures are synthetic. The
local CPU VM is not representative of every member-controlled inference
machine, but the product timeout is part of the tested contract.

No legacy KindBudget import, sync, bank connection, exact safe-to-spend,
automatic action, Coach chat or sensory capture is validated here.
