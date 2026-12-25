# Validation 0094: Sentinel firewall external-network-loss recovery

Date: 2026-12-19
Status: disposable Linux namespace validation; no production adapter, host mutation, deployment or merge

## Scope and evidence gap

ADR-0037 Gate D requires external network-loss drills before any production
firewall-adapter claim. The existing laboratory already covered loopback
management loss, interrupted applied/partial state and offboarding recovery,
but its network fixture had only loopback interfaces. This slice adds a real
cross-namespace network path and proves that exact kernel rule bytes alone do
not close an interrupted operation while management connectivity is absent.
No registered production policy schema is added or expanded.

## Implemented verification

`tool/sentinel_linux_firewall_lab.py` now creates a veth pair between two
disposable nested network namespaces. The outer namespace listens only on the
laboratory private `/30`; the peer namespace probes service and management
connectivity. There is no external route, host interface, production client
or real network identifier.

The `restart_external_loss` scenario:

1. verifies baseline cross-namespace service and management connectivity;
2. validates and applies one laboratory-only drop rule for the service port;
3. terminates the helper after kernel mutation but before outcome recording;
4. verifies the service is isolated and management still answers;
5. brings the outer laboratory interface down, proving injected external
   management loss;
6. restarts the durable journal and requires the operation to become
   `unknown`, never success;
7. proves exact nftables rule bytes without management-connectivity evidence
   cannot reconcile the operation and cannot permit a second operation;
8. restores the interface, then reconciles only with both exact kernel state
   and management-connectivity evidence;
9. rolls back the policy and verifies service and management connectivity
   return.

The cross-namespace rule is explicitly laboratory-only. The immutable policy
registry's sole inert schema remains the existing loopback service-drop
format; this drill does not make it a production schema.

## Harness correction and sensitivity

The first implementation raced namespace creation: moving the peer interface
by process id could occur before `unshare` had entered the new network
namespace, leaving the interface in the outer namespace and making the peer
never become ready. The harness now waits until the peer process's network
namespace differs before moving the interface. The corrected drill passes.

Mutation sensitivity was checked by changing the first recovery observation
to accept exact rule bytes without management connectivity. The mutant failed
exactly at:

```text
AssertionError: external-loss state falsely closed recovery
```

## Evidence

- `python3 tool/sentinel_linux_firewall_lab.py` passed 11/11 tests.
- `bash tool/sentinel_validate.sh native` passed all 11 strict native tests
  with zero skips; the strict gate count was updated from ten to eleven.
- `python3 -m py_compile tool/sentinel_linux_firewall_lab.py` passed.
- Canonical `bash tool/sentinel_validate.sh local` passed with the explicit
  Node/Deno/nft PATH: 97/97 Python contract tests, 64/64 Node contract tests,
  and 11/11 native firewall tests with zero skips.
## Full-tree verification

The final tree passed the complete `tool/gates.sh` sequence, ending `== all
gates passed`. Relevant evidence inside that run:

- workspace Rust: 1097/1097 counted tests, 6 pre-existing ignored;
- Invest Flutter: 181/181;
- documentation validation: clean across 259 Markdown files;
- browser speech in real Chrome: 5/5;
- dependency security (`cargo deny advisories bans sources`), feature
  composition, workspace Clippy, WASM Clippy, generated catalogues, backend
  static contracts and the remaining configured application/backend gates all
  passed before the final success line.

This is validation-harness evidence only. It does not weaken or bypass the
existing product/runtime tests.

## Boundaries

This is synthetic namespace evidence on one Linux host. It does not prove a
physical external network outage, kernel/power interruption, production-agent
crash recovery, production service uninstall/removal, independent remote
observation, package provenance/compatibility, production-shaped privilege
separation, production adapter behavior, deployment or merge readiness. It
does not authorize managed execution.
