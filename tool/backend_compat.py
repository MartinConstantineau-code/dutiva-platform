#!/usr/bin/env python3
"""Command-line interface for Dutiva backend compatibility evidence."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from backend_compat_inventory import (
    COMPAT,
    NON_HR,
    PRODUCT_ORDER,
    SCRIPTS,
    UPSTREAM,
    backend_dir,
    inventory_all,
    inventory_product,
    readiness,
    require_product,
)
from backend_compat_render import (
    compose_yaml,
    env_template,
    functions_env_placeholder,
    init_env,
    magic_link_template,
    placeholder_values,
    render_product,
    rendered_readme,
)

MATRIX_PATH = Path(__file__).resolve().parents[1] / "docs" / "operations" / "supabase-decommission-matrix.json"

SCRIPT_NAMES = [
    "migrate.sh", "configure_runtime.sh", "realtime-entrypoint.sh", "smoke.py",
    "export_hosted.sh", "export_runtime_bindings.py", "export_storage.py",
    "import_storage.py", "seed_compat_ledger.py", "restore_bootstrap.sh",
]
DB_NAMES = ["realtime.sql", "webhooks.sql", "roles.sql", "jwt.sql", "logs.sql", "pooler.sql", "privileges.sql", "_supabase.sql", "compat.sql"]


def validate_inventory(inv: dict) -> list[dict]:
    errors = []
    for product, item in inv["products"].items():
        names = [f["name"] for f in item["functions"]]
        if len(names) != len(set(names)):
            errors.append({"severity": "error", "product": product, "id": "duplicate_function_name"})
        for fn in item["functions"]:
            if fn["config_error"]:
                errors.append({"severity": "error", "product": product, "id": "invalid_function_config", "detail": f"{fn['name']}: {fn['config_error']}"})
            if not fn["entry"]:
                errors.append({"severity": "error", "product": product, "id": "missing_function_entry", "detail": fn["name"]})
        if item["migration_inventory"]["count"] == 0:
            errors.append({"severity": "error", "product": product, "id": "no_migrations"})
        if item["readiness"]["deletion_ready"]:
            errors.append({"severity": "error", "product": product, "id": "false_deletion_ready_claim"})
    return errors


def matrix_payload(inv: dict) -> dict:
    """Deterministic machine-checkable decommission matrix.

    Volatile fields (timestamps, absolute paths) are deliberately excluded so the
    committed matrix can be regenerated and compared byte-for-byte. Any change in
    product surface, blocker set or readiness state is a reviewable diff.
    """
    products = {}
    for product in PRODUCT_ORDER:
        item = inv["products"][product]
        mig = item["migration_inventory"]
        products[product] = {
            "state": item["readiness"]["state"],
            "deletion_ready": False,
            "hosted_project_ref": item.get("hosted_project_ref"),
            "runtime_support_claim": item["readiness"]["runtime_support_claim"],
            "function_count": len(item["functions"]),
            "functions_verify_jwt": {f["name"]: f["verify_jwt"] for f in item["functions"]},
            "migration_count": mig["count"],
            "storage_buckets": mig["storage_buckets"],
            "cron_literal_names": mig["cron_literal_names"],
            "private_schemas": mig["private_schemas"],
            "runtime_bindings": mig["runtime_bindings"],
            "hardcoded_supabase_url_count": len(mig["hardcoded_supabase_urls"]),
            "runtime_env_refs": item["runtime_env_refs"],
            "blockers": item["readiness"]["blockers"],
        }
    return {
        "schema_version": 1,
        "purpose": "hosted-Supabase decommission readiness matrix; deletion_ready is never true here",
        "deletion_ready": False,
        "products": products,
    }


def canonical_matrix_text(inv: dict) -> str:
    return json.dumps(matrix_payload(inv), indent=2, sort_keys=True) + "\n"


def expected_rendered_files(product: str, out: Path) -> dict[str, bytes]:
    """Recompute every deterministic rendered file for staleness comparison."""
    inv = inventory_product(product)
    files: dict[str, bytes] = {}
    files["docker-compose.yml"] = compose_yaml(product, inv, out).encode()
    placeholders = placeholder_values(product)
    files[".env.example"] = env_template(product, placeholders).encode()
    files["functions.env.example"] = functions_env_placeholder(product, inv).encode()
    policy = {f["name"]: f["verify_jwt"] for f in inv["functions"]}
    files["function-policy.json"] = (json.dumps(policy, indent=2, sort_keys=True) + "\n").encode()
    files["templates/magic_link.html"] = magic_link_template(product).encode()
    files["Caddyfile"] = b":80 {\n  root * /srv\n  file_server\n}\n"
    files["README.md"] = rendered_readme(product).encode()
    deno_src = backend_dir(product) / "functions" / "deno.jsonc"
    if not deno_src.exists():
        deno_src = backend_dir(product) / "functions" / "deno.json"
    files["deno.jsonc"] = deno_src.read_bytes() if deno_src.exists() else b'{"imports":{}}\n'
    for name in SCRIPT_NAMES:
        files[f"scripts/{name}"] = (SCRIPTS / name).read_bytes()
    for name in DB_NAMES:
        files[f"volumes/db/{name}"] = (UPSTREAM / "db" / name).read_bytes()
    files["volumes/db/init/data.sql"] = (UPSTREAM / "db" / "init" / "data.sql").read_bytes()
    for tree, prefix in [(UPSTREAM / "api", "volumes/api"), (UPSTREAM / "functions", "volumes/functions")]:
        for src in sorted(tree.rglob("*")):
            if src.is_file():
                files[f"{prefix}/{src.relative_to(tree).as_posix()}"] = src.read_bytes()
    return files


def validate_rendered_product(product: str) -> list[dict]:
    require_product(product)
    problems = []
    out = COMPAT / "rendered" / product
    if not (out / "runtime-manifest.json").exists():
        return [{"severity": "warning", "product": product, "id": "not_rendered", "detail": "run tool/backend_compat.py render"}]

    inv = inventory_product(product)
    inv["readiness"] = readiness(product, inv)
    try:
        manifest = json.loads((out / "runtime-manifest.json").read_text(encoding="utf-8"))
    except Exception as exc:
        return [{"severity": "error", "product": product, "id": "invalid_rendered_manifest", "detail": str(exc)}]
    if manifest.get("inventory") != inv:
        problems.append({
            "severity": "error", "product": product, "id": "stale_rendered_inventory",
            "detail": "runtime-manifest.json inventory no longer matches the checked-in backend; re-run render",
        })

    for rel, expected in sorted(expected_rendered_files(product, out).items()):
        target = out / rel
        if not target.exists():
            problems.append({"severity": "error", "product": product, "id": "missing_rendered_file", "detail": rel})
        elif target.read_bytes() != expected:
            problems.append({"severity": "error", "product": product, "id": "stale_rendered_file", "detail": rel})
    return problems


def validate_matrix(inv: dict) -> list[dict]:
    if not MATRIX_PATH.exists():
        return [{"severity": "warning", "product": None, "id": "matrix_missing", "detail": "run tool/backend_compat.py matrix --write"}]
    actual = MATRIX_PATH.read_text(encoding="utf-8")
    if actual != canonical_matrix_text(inv):
        return [{"severity": "error", "product": None, "id": "stale_matrix", "detail": "docs/operations/supabase-decommission-matrix.json no longer matches the inventory; re-run matrix --write and review the diff"}]
    return []


def command_inventory(args: argparse.Namespace) -> int:
    inv = inventory_all()
    payload = inv if args.product is None else inv["products"][args.product]
    text = json.dumps(payload, indent=2, sort_keys=True)
    if args.output:
        Path(args.output).write_text(text + "\n", encoding="utf-8", newline="\n")
    else:
        print(text)
    return 0


def command_matrix(args: argparse.Namespace) -> int:
    inv = inventory_all()
    text = canonical_matrix_text(inv)
    if args.write:
        MATRIX_PATH.parent.mkdir(parents=True, exist_ok=True)
        MATRIX_PATH.write_text(text, encoding="utf-8", newline="\n")
        print(json.dumps({"written": str(MATRIX_PATH)}, indent=2, sort_keys=True))
    elif args.output:
        Path(args.output).write_text(text, encoding="utf-8", newline="\n")
    else:
        print(text, end="")
    return 0


def command_render(args: argparse.Namespace) -> int:
    if args.product and args.product not in NON_HR:
        print(f"render: {args.product} is excluded from the compat program (theoretical path only)", file=sys.stderr)
        return 2
    products = [args.product] if args.product else NON_HR
    results = []
    for product in products:
        custom = Path(args.output).resolve() if args.output and args.product else None
        results.append(render_product(product, custom))
    print(json.dumps({"rendered": results}, indent=2, sort_keys=True))
    return 0


def command_init_env(args: argparse.Namespace) -> int:
    result = init_env(Path(args.rendered).resolve(), args.public_url, args.site_url, args.force)
    print(json.dumps(result, indent=2, sort_keys=True))
    return 0


def command_check(args: argparse.Namespace) -> int:
    inv = inventory_all()
    problems = validate_inventory(inv)
    for product in NON_HR:
        problems.extend(validate_rendered_product(product))
    problems.extend(validate_matrix(inv))
    payload = {"ok": not any(p["severity"] == "error" for p in problems), "problems": problems, "inventory": inv}
    text = json.dumps(payload, indent=2, sort_keys=True)
    if args.output:
        Path(args.output).write_text(text + "\n", encoding="utf-8", newline="\n")
    else:
        print(text)
    return 0 if payload["ok"] else 1


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    p = sub.add_parser("inventory", help="emit the machine-readable dependency inventory")
    p.add_argument("--product", choices=PRODUCT_ORDER)
    p.add_argument("--output")
    p.set_defaults(func=command_inventory)
    p = sub.add_parser("matrix", help="emit or write the machine-checkable decommission matrix")
    p.add_argument("--write", action="store_true", help="write docs/operations/supabase-decommission-matrix.json")
    p.add_argument("--output")
    p.set_defaults(func=command_matrix)
    p = sub.add_parser("render", help="render one or all non-HR compatibility runtimes")
    # HR is excluded from the compat program entirely (theoretical-path-only):
    # rendering it would write a runnable bundle whose migration runner applies
    # HR's SQL before any configuration step can refuse.
    p.add_argument("product", nargs="?", choices=NON_HR)
    p.add_argument("--output", help="output directory; valid only with one product")
    p.set_defaults(func=command_render)
    p = sub.add_parser("init-env", help="generate local secrets and JWT keys for a rendered runtime")
    p.add_argument("rendered")
    p.add_argument("--public-url", required=True)
    p.add_argument("--site-url")
    p.add_argument("--force", action="store_true")
    p.set_defaults(func=command_init_env)
    p = sub.add_parser("check", help="validate static compatibility evidence")
    p.add_argument("--output")
    p.set_defaults(func=command_check)
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    return int(args.func(args))


if __name__ == "__main__":
    sys.exit(main())
