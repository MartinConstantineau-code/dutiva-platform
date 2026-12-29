#!/usr/bin/env python3
"""Conservative changed-file scope resolver for product gates.

Exit 0 means the requested gate is in scope. Exit 1 means every changed file is
known not to affect it. Unknown or unresolvable revision input fails open (the
gate runs); a wrong skip is worse than extra validation.
"""

from __future__ import annotations

import os
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
PRODUCTS = ("invest", "wellness", "hr", "careers", "press", "ops", "sentinel", "library")
# Économie is a Rust/Flutter product feature shard before its app shell exists.
# It is deliberately not a browser, Linux-app or backend product gate yet.
RUST_PRODUCTS = PRODUCTS + ("economie",)
ZEROES = "0000000000000000000000000000000000000000"


def git(*args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args],
        cwd=ROOT,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )


def workspace_members() -> list[str]:
    return [
        line.strip()[2:]
        for line in (ROOT / "pubspec.yaml").read_text(encoding="utf-8").splitlines()
        if line.startswith("  - ")
    ]


def member_dependencies(member: str, members: list[str]) -> set[str]:
    pubspec = ROOT / member / "pubspec.yaml"
    if not pubspec.is_file():
        return set()
    member_set = set(members)
    found = set()
    for match in re.finditer(r"(?m)^\s+path:\s*([^\s#]+)\s*$", pubspec.read_text(encoding="utf-8")):
        resolved = (ROOT / member / match.group(1)).resolve()
        try:
            rel = resolved.relative_to(ROOT).as_posix()
        except ValueError:
            continue
        if rel in member_set:
            found.add(rel)
    return found


def reverse_dependency_closure(members: list[str]) -> dict[str, set[str]]:
    direct = {member: member_dependencies(member, members) for member in members}
    reverse: dict[str, set[str]] = {member: set() for member in members}
    for member, dependencies in direct.items():
        for dependency in dependencies:
            reverse.setdefault(dependency, set()).add(member)
    closure = {member: set() for member in members}

    def visit(start: str, member: str) -> None:
        for dependent in reverse.get(member, ()):
            if dependent in closure[start]:
                continue
            closure[start].add(dependent)
            visit(start, dependent)

    for member in members:
        visit(member, member)
    return closure


def diff_base() -> str | None:
    explicit = os.environ.get("DUTIVA_GATE_BASE")
    if explicit:
        return explicit
    for name in ("CI_MERGE_REQUEST_DIFF_BASE_SHA", "CI_COMMIT_BEFORE_SHA"):
        value = os.environ.get(name, "")
        if value and value != ZEROES:
            return value
    for candidate in ("origin/main", "main"):
        result = git("merge-base", "HEAD", candidate)
        if result.returncode == 0 and result.stdout.strip():
            return result.stdout.strip()
    return None


def changed_files() -> list[str] | None:
    override_file = os.environ.get("DUTIVA_GATE_SCOPE_FILES_FILE")
    if override_file is not None:
        try:
            return [line.strip() for line in Path(override_file).read_text(encoding="utf-8").splitlines() if line.strip()]
        except OSError:
            return None
    override = os.environ.get("DUTIVA_GATE_SCOPE_FILES")
    if override is not None:
        return [line.strip() for line in re.split(r"[\n,]", override) if line.strip()]

    # Tags are release evidence, not incremental review feedback: with no
    # trustworthy before revision they must run the full conservative surface.
    if os.environ.get("CI_COMMIT_TAG"):
        return None
    # Only pushes and merge requests carry trustworthy incremental revision
    # input. Manual, scheduled, API/trigger and parent pipelines are full
    # validation runs, not a diff against the checkout's own merge base.
    source = os.environ.get("CI_PIPELINE_SOURCE")
    if source and source not in {"push", "merge_request_event"}:
        return None

    base = diff_base()
    if not base:
        return None
    result = git("diff", "--name-only", f"{base}...HEAD")
    if result.returncode != 0:
        result = git("diff", "--name-only", base, "HEAD")
    if result.returncode != 0:
        return None
    files = set(filter(None, (line.strip() for line in result.stdout.splitlines())))

    # Local use should see the worktree too. CI's checkout is normally clean;
    # these extra commands are cheap and simply return empty there.
    if not os.environ.get("CI"):
        for args in (("diff", "--name-only"), ("diff", "--name-only", "--cached")):
            worktree = git(*args)
            if worktree.returncode == 0:
                files.update(filter(None, (line.strip() for line in worktree.stdout.splitlines())))
        untracked = git("ls-files", "--others", "--exclude-standard")
        if untracked.returncode == 0:
            files.update(filter(None, (line.strip() for line in untracked.stdout.splitlines())))
    return sorted(files)


def member_owner(path: str) -> str | None:
    parts = path.split("/")
    if len(parts) >= 2 and parts[0] in {"apps", "packages"}:
        return "/".join(parts[:2])
    if parts[0] == "site":
        return "site"
    return None


def affects_member(target: str, files: list[str]) -> tuple[bool, str]:
    members = workspace_members()
    reverse = reverse_dependency_closure(members)
    for path in files:
        if path in {"pubspec.yaml", "pubspec.lock", "analysis_options.yaml", ".gitlab-ci.yml", "tool/gates_member.sh", "tool/gate_scope.py", "tool/run_scoped.sh", "tool/pre_push_scoped.sh"}:
            return True, f"{path} is workspace build configuration"
        owner = member_owner(path)
        if owner == target:
            return True, f"{path} belongs to {target}"
        if owner in members and target in reverse.get(owner, set()):
            return True, f"{target} depends on {owner}"
    return False, "no changed workspace member or reverse dependency affects it"


def bridge_product_path(path: str, product: str) -> bool:
    filename = path.rsplit("/", 1)[-1]
    return (
        f"rust_{product}" in path
        or f"frb_generated_{product}.rs" in path
        or filename == f"{product}.dart"
        or filename.startswith(f"{product}_") and filename.endswith(".dart")
        or filename == f"{product}.rs"
        or filename.startswith(f"{product}_") and filename.endswith(".rs")
        or path.endswith(f"gen_{product}_bridge.sh")
    )


def affects_browser(product: str, files: list[str]) -> tuple[bool, str]:
    product_specific_tools = {
        f"tool/gen_{product}_bridge.sh",
        f"tool/{product}_browser_preview_matrix.sh",
        f"tool/{product}_browser_matrix.sh",
    }
    shared_shape_tools = {
        "tool/browser_test_support.py",
        "tool/build_web_core.sh",
        "tool/cross_product_browser_recovery_matrix.sh",
        "tool/test_cross_product_browser_recovery.py",
        "pubspec.yaml",
        "pubspec.lock",
        "Cargo.toml",
        "Cargo.lock",
        ".cargo/config.toml",
        ".gitlab-ci.yml",
        "tool/gate_scope.py",
        "tool/run_scoped.sh",
        "tool/pre_push_scoped.sh",
    }
    for path in files:
        if path.startswith(f"apps/{product}/"):
            return True, f"{path} belongs to {product}"
        if path in product_specific_tools or bridge_product_path(path, product):
            return True, f"{path} is {product}'s product bridge/build surface"
        if path in shared_shape_tools:
            return True, f"{path} shapes every browser build or matrix"
        if path.startswith(("core/", "bindings/")) or path == "packages/dutiva_bridge/rust/src/frb_generated.rs":
            return True, f"{path} is shared core/binding input"
        if path.startswith("packages/dutiva_bridge/"):
            other_product = next(
                (candidate for candidate in RUST_PRODUCTS if candidate != product and bridge_product_path(path, candidate)),
                None,
            )
            if not other_product:
                return True, f"{path} is shared bridge input"
        elif path.startswith("packages/"):
            owner = member_owner(path)
            members = workspace_members()
            reverse = reverse_dependency_closure(members)
            app = f"apps/{product}"
            if owner in members and app in reverse.get(owner, set()):
                return True, f"{app} depends on {owner}"
            if owner not in members:
                return True, f"{path} is an unmapped Flutter package input"
    return False, "no changed browser shell, dependency, core or bridge input affects it"


def affects_linux(product: str, files: list[str]) -> tuple[bool, str]:
    shared_shape_tools = {
        "pubspec.yaml",
        "pubspec.lock",
        "Cargo.toml",
        "Cargo.lock",
        ".cargo/config.toml",
        ".gitlab-ci.yml",
        "tool/gate_scope.py",
        "tool/run_scoped.sh",
        "tool/linux_native_runtime.py",
        "tool/linux_native_runtime.sh",
        "tool/pre_push_scoped.sh",
    }
    members = workspace_members()
    reverse = reverse_dependency_closure(members)
    app = f"apps/{product}"
    for path in files:
        if path.startswith(f"apps/{product}/"):
            return True, f"{path} belongs to {product}"
        if bridge_product_path(path, product):
            return True, f"{path} is {product}'s product bridge/build surface"
        if path in shared_shape_tools:
            return True, f"{path} shapes the native Linux runtime gate"
        if path.startswith(("core/", "bindings/")) or path == "packages/dutiva_bridge/rust/src/frb_generated.rs":
            return True, f"{path} is shared core/binding input"
        if path.startswith("packages/dutiva_bridge/"):
            other_product = next(
                (candidate for candidate in RUST_PRODUCTS if candidate != product and bridge_product_path(path, candidate)),
                None,
            )
            if not other_product:
                return True, f"{path} is shared bridge input"
        elif path.startswith("packages/"):
            owner = member_owner(path)
            if owner in members and app in reverse.get(owner, set()):
                return True, f"{app} depends on {owner}"
            if owner not in members:
                return True, f"{path} is an unmapped Flutter package input"
    return False, "no changed Linux app, dependency, core or bridge input affects it"


def is_rust_workspace_input(path: str) -> bool:
    exact = {
        ".cargo/config.toml",
        ".gitlab-ci.yml",
        "Cargo.lock",
        "Cargo.toml",
        "deny.toml",
        "rust-toolchain",
        "rust-toolchain.toml",
        "tool/check_product_features.sh",
        "tool/fetch_libjxl.sh",
        "tool/gate_scope.py",
        "tool/gates.sh",
        "tool/gen_crisis.dart",
        "tool/pre_push_scoped.sh",
        "tool/run_scoped.sh",
        "tool/vault_snapshot_blockdevice_test.py",
    }
    return (
        path in exact
        or any(path == f"tool/gen_{product}_bridge.sh" for product in RUST_PRODUCTS)
        or path.startswith((
            ".cargo/",
            "core/",
            "bindings/",
            "packages/dutiva_bridge/rust/",
        ))
    )


def affects_rust(files: list[str]) -> tuple[bool, str]:
    for path in files:
        if is_rust_workspace_input(path):
            if path in {"Cargo.lock", "Cargo.toml", ".gitlab-ci.yml", "deny.toml", "rust-toolchain", "rust-toolchain.toml"} or path.startswith("tool/"):
                return True, f"{path} is Rust workspace build/validation input"
            return True, f"{path} is Rust workspace input"
    return False, "no changed Rust workspace input affects it"


def rust_product_path(path: str, product: str) -> bool:
    if product == "invest" and path.startswith("bindings/uniffi/kotlin-invest/"):
        return True
    return bridge_product_path(path, product) and (
        path.startswith("packages/dutiva_bridge/rust/")
        or path.endswith(f"gen_{product}_bridge.sh")
    )


def affects_rust_product(shard: str, files: list[str]) -> tuple[bool, str]:
    affected, reason = affects_rust(files)
    if not affected:
        return False, reason
    if shard == "shared":
        return True, "shared foundation, preview and aggregate composition follows every Rust input"

    saw_product_input = False
    for path in files:
        if not is_rust_workspace_input(path):
            continue
        if rust_product_path(path, shard):
            saw_product_input = True
            continue
        other_product = next(
            (candidate for candidate in RUST_PRODUCTS if candidate != shard and rust_product_path(path, candidate)),
            None,
        )
        if other_product:
            continue
        return True, f"{path} is shared Rust input and can affect every product composition"
    if saw_product_input:
        return True, f"changed Rust input is specific to {shard}"
    return False, "changed Rust product input belongs to another product"


def affects_backend(product: str, files: list[str]) -> tuple[bool, str]:
    backend_product = "hr" if product == "careers" else product
    generic_shared = (
        "tool/check_backend_project_isolation.py",
        "tool/backend_project_isolation_test.py",
        "tool/migration_contract_scanner_test.py",
        "tool/request_envelope_contract_test.py",
        "tool/backend-deno-imports.json",
        ".gitlab-ci.yml",
        "tool/gate_scope.py",
        "tool/run_scoped.sh",
        "tool/pre_push_scoped.sh",
    )
    for path in files:
        if path.startswith(f"backends/{backend_product}/"):
            return True, f"{path} belongs to the {backend_product} backend"
        if path == f"tool/backend-deno-{backend_product}.lock":
            return True, f"{path} is the {backend_product} backend lockfile"
        if product != "careers" and path == f"tool/{backend_product}_migration_contract_test.py":
            return True, f"{path} is the {backend_product} migration contract"
        if product in {"hr", "careers"} and path == "tool/hr_migration_contract_test.py":
            return True, f"{path} is the HR/Careers migration contract"
        if product in {"press", "ops"} and path == "tool/press_ops_migration_contract_test.py":
            return True, f"{path} is the Press/Ops migration contract"
        if product in {"hr", "careers", "invest"} and path.startswith("tool/hr-vitest/"):
            return True, f"{path} is the {product} backend Vitest harness"
        if path.startswith("backends/"):
            continue
        if path in generic_shared or path.startswith("tool/backend_") or path == "tool/gates_backend.sh":
            return True, f"{path} is shared backend validation input"
    return False, "no changed backend source or shared backend validation input affects it"


def main() -> int:
    if len(sys.argv) != 3 or sys.argv[1] not in {"member", "browser", "linux", "backend", "rust", "rust-product"}:
        print("usage: tool/gate_scope.py <member|browser|linux|backend|rust|rust-product> <name>", file=sys.stderr)
        return 64
    kind, name = sys.argv[1:]
    files = changed_files()
    if files is None:
        print(f"scope: cannot resolve changed files; running {kind}/{name} fail-open")
        return 0
    if not files:
        print(f"scope: no changed files; skipping {kind}/{name}")
        return 1
    if kind == "member":
        affected, reason = affects_member(name, files)
    elif kind == "rust":
        affected, reason = affects_rust(files)
    elif kind == "rust-product":
        if name != "shared" and name not in RUST_PRODUCTS:
            print(f"scope: unknown Rust feature shard {name}", file=sys.stderr)
            return 64
        affected, reason = affects_rust_product(name, files)
    elif kind == "browser":
        if name not in PRODUCTS:
            print(f"scope: unknown browser product {name}", file=sys.stderr)
            return 64
        affected, reason = affects_browser(name, files)
    elif kind == "linux":
        if name not in {"invest", "wellness"}:
            print(f"scope: unknown Linux product {name}", file=sys.stderr)
            return 64
        affected, reason = affects_linux(name, files)
    else:
        if name not in PRODUCTS:
            print(f"scope: unknown backend product {name}", file=sys.stderr)
            return 64
        affected, reason = affects_backend(name, files)
    state = "running" if affected else "skipping"
    print(f"scope: {state} {kind}/{name}: {reason}")
    return 0 if affected else 1


if __name__ == "__main__":
    raise SystemExit(main())
