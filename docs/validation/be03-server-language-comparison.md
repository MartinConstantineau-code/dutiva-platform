# BE-03 server-language evidence report

<!-- evidence-metadata
date: 2026-12-29
environment: disposable
result: see-record
products:
-->

**Date:** 2026-12-29 UTC
**Status:** narrow comparative spike; accepted as evidence for the BE-03 architecture direction, not yet an ADR amendment.
**Workspace:** `/home/ubuntu/be03-spike`

## Verdict

The narrow spike supports the recorded BE-03 direction: **Go is the default language for new small Dutiva control-plane services**. It produced the strongest operational profile in this comparison: low memory use, a single deployable binary, fast incremental builds, explicit error handling and straightforward PostgreSQL/background-worker implementation.

This is **not a universal language mandate**. Rust remains the right owner for the portable core and may still be appropriate for correctness-critical protocol components. TypeScript remains pragmatic for existing transitional backends and cases where ecosystem velocity matters more than operational efficiency. The Go default should still be validated on one real product migration slice before wide rollout.

## What was tested

Each implementation built the same service:

- `POST /commands` with role authorization and `Idempotency-Key`.
- JSON validation and stable RFC 9457-style errors.
- Payload-bound idempotency: same retry returns the original receipt; changed payload conflicts.
- PostgreSQL transaction committing command, idempotency record and outbox job atomically.
- Transactional background worker using `FOR UPDATE SKIP LOCKED`.
- `GET /commands/{id}` exposing completion state.

The integration harness checked authorization, validation, exact retry, payload conflict, worker completion, sequential latency and concurrent write behavior.

## Measured results

| Metric | TypeScript | Go | Rust |
|---|---:|---:|---:|
| Implementation lines, main service | 135 | 234 | 221 |
| Dependency surface measured | 18 npm packages | 14 Go modules | 145 crates in normal dependency graph after SQLx feature pruning |
| Integration correctness, first run | 8/8 passed | 8/8 passed | 8/8 passed |
| Integration correctness, second run | 8/8 passed | 8/8 passed | 8/8 passed |
| Build/check timing | 2.18 s clean TypeScript compile; 2.06 s repeated compile | 17.13 s cold compile with empty Go build cache; 0.18 s warm compile | initial optimized release build 59.56 s; feature-reduced rebuild 31.7 s; no-op `cargo check` 0.261 s |
| Deployable artifact | 10 KiB compiled JS plus Node runtime and dependencies | 14.6 MB single binary | 4.93 MB single binary |
| Observed memory while idle/lightly used | about 31.5 MiB in container | about 6.5 MiB in container | about 6.9 MiB process RSS |
| Sequential latency, run 1 mean/p50 | 7.75/6.79 ms | 8.00/4.74 ms | 9.79/10.06 ms |
| Sequential latency, run 2 mean/p50 | 17.30/15.91 ms | 10.70/11.13 ms | 6.36/4.93 ms |
| Concurrent throughput, run 1 | 503 requests/s | 383 requests/s | 330 requests/s |
| Concurrent throughput, run 2 | 172 requests/s | 432 requests/s | 386 requests/s |

## Interpretation

### Correctness

All three implementations passed the same correctness harness on repeated runs. This slice did not reveal a correctness winner by itself. The difference is how much help the language/toolchain gives while writing and maintaining the code:

- **TypeScript** was fastest to write and smallest in source size, but runtime JSON and database rows require discipline to keep typed boundaries honest.
- **Go** required more explicit code but made error paths obvious and easy to inspect.
- **Rust** produced the strongest compile-time guarantees, but the implementation exposed more upfront friction: UUID serialization, SQLx feature surface and async/transaction typing all required explicit attention.

### Performance and resource use

Latency and throughput overlapped heavily and varied between runs. The only defensible performance conclusion is that **all three are adequate for this class of small PostgreSQL-backed control-plane service at this scale**. The database, Docker/VM noise and harness effects dominated the measurement. This spike does not justify choosing a language for throughput.

Memory was more clearly separated: Go and Rust were both around 6–7 MiB in this narrow service, while the Node container was around 31.5 MiB. That difference is meaningful when many small services or replicas exist, although it is not large for a single service.

### Build and change feedback

TypeScript had the fastest simple compile, but TypeScript's type guarantees depend heavily on boundary validation discipline. Go's cold dependency compile was slower, but warm incremental builds were effectively instant. Rust's optimized release build was substantially slower; its fast `cargo check` loop helps development but CI/release builds remain expensive.

### Deployment and operations

Go produced the best operational balance for a solo developer: one statically deployable binary, low memory, quick startup and conventional concurrency. Rust produced the smallest binary and similarly low memory but with greater development/build complexity. TypeScript requires a Node runtime and dependency tree, which is acceptable but less clean operationally.

## Implementation-friction notes

- TypeScript: easiest initial implementation; least friction; weakest confidence that invalid runtime data is impossible without explicit validation types.
- Go: most verbose; easiest control flow to audit; few surprises; strong fit for small services and workers.
- Rust: strongest type enforcement; highest cognitive and compile cost; valuable where invariants are central, less attractive for routine CRUD/control-plane plumbing.

## Recommendation

Use **Go as the default for new small server-side control-plane services**, subject to validation on one real product migration slice before wide rollout. Keep these exceptions:

1. **Rust remains the core language** and may be selected for services whose primary purpose is exact protocol/sync correctness or reuse of core types/logic.
2. **TypeScript remains transitional** where existing backend code, edge deployment or ecosystem integration makes migration unjustified.
3. Do not rewrite working services merely to enforce language uniformity.

## Evidence gaps

- No production deployment, managed runtime, serverless cold start or multi-region measurement.
- No long-running soak test or queue saturation test.
- No large-team/library ecosystem comparison beyond this narrow slice.
- No product-specific migration evidence yet.
- Performance measurements are comparative local evidence only and are too noisy to choose a winner.

## Suggested next evidence gate

Implement one real product control-plane slice in Go with the approved architecture constraints: product-scoped authorization, PostgreSQL transactionality, durable jobs, exact idempotency, machine-checkable contract, redacted observability and rollback evidence. If that slice exposes unacceptable friction, revisit this recommendation before wider adoption.
