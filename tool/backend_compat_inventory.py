#!/usr/bin/env python3
"""Inventory, render, and initialize Dutiva's self-hosted backend compatibility runtime.

The command deliberately separates three claims:
  inventory: what the checked-in backend requires;
  render:    a deterministic compatibility artifact exists;
  init-env:  local secrets for one deployment were generated.
It never claims deletion readiness. `check` reports the unresolved evidence gates.
"""
from __future__ import annotations

import datetime as dt
import json
import os
import re
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
COMPAT = ROOT / "backends" / "compat"
UPSTREAM = COMPAT / "upstream"
SCRIPTS = COMPAT / "scripts"

PRODUCT_REFS = {
    "invest": "agzqfnalvgzlyhclwllm",
    "wellness": "oxvlggxlovwcdrzfgmcm",
    "press": "eaiznmniqpqajmxjipnm",
    "ops": "gihgqwxcrpvnlabnhfdx",
    "sentinel": "jtvclevrecfdfsszodyl",
    "hr": "khtwpxnvziiyplaflwru",
}
PRODUCT_ORDER = ["invest", "wellness", "press", "ops", "sentinel", "library", "hr"]
NON_HR = ["invest", "wellness", "press", "ops", "sentinel", "library"]
APP_PORTS = {"hr": 8800, "invest": 8810, "wellness": 8820, "press": 8830, "ops": 8840, "sentinel": 8850, "library": 8860}
PRODUCT_BRAND = {
    "invest": ("Dutiva Invest", "Dutiva Placements"),
    "wellness": ("Dutiva Wellness", "Dutiva Mieux-être"),
    "press": ("Dutiva Press", "Dutiva Presse"),
    "ops": ("Dutiva Ops", "Dutiva Opérations"),
    "sentinel": ("Dutiva Sentinel", "Dutiva Sentinel"),
    "library": ("Dutiva Library", "Bibliothèque Dutiva"),
    "hr": ("Dutiva", "Dutiva"),
}
LOCAL_SHARED_SECRETS = {
    "invest": ["INVEST_SWEEP_SECRET"],
    "wellness": ["NOTIFY_CRON_KEY", "COMMUNITY_CRON_KEY"],
    "press": ["PRESS_SWEEP_SECRET"],
    "ops": ["OPS_SWEEP_SECRET"],
    "sentinel": ["SENTINEL_SWEEP_SECRET", "SENTINEL_COMMAND_SECRET", "SENTINEL_DISPATCH_SECRET"],
    "library": ["LIBRARY_SWEEP_SECRET"],
    "hr": [],
}
BASE_FUNCTION_ENV = {
    "SUPABASE_URL", "SUPABASE_ANON_KEY", "SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_DB_URL",
    "VERIFY_JWT", "JWT_SECRET", "DENO_DIR", "EDGE_RUNTIME_PORT", "CORS_ORIGINS", "HOME",
    "PATH", "HOSTNAME", "TZ", "DENO_TLS_CA_STORE", "DENO_NO_PACKAGE_JSON", "DENO_AUTH_TOKENS",
}
LIVE_ONLY_ENV_MARKERS = ("EVAL_", "TEST_", "LIVE_", "SMOKE_")

URL_RE = re.compile(r"https://[a-z0-9]{20}\.supabase\.co(?:[^\s'\"\\)]*)?")
CRON_LITERAL_RE = re.compile(r"cron\.(?:schedule|schedule_in_database)\s*\(\s*'([^']+)'", re.I)
# Jobs scheduled in a loop over a `values ('name', 'cron schedule', 'select ...')` list,
# where cron.schedule is called with j.name rather than a string literal.
CRON_VALUES_RE = re.compile(r"\(\s*'([a-z0-9][a-z0-9_-]*)'\s*,\s*'[0-9*,/ -]+'\s*,\s*'select\s", re.I)
SCHEMA_RE = re.compile(r"create\s+schema\s+(?:if\s+not\s+exists\s+)?([a-z_][a-z0-9_]*)", re.I)
BUCKET_RE = re.compile(r"insert\s+into\s+storage\.buckets[\s\S]{0,1600}?values\s*\(\s*'([^']+)'", re.I)
ENV_RE = re.compile(r"(?:Deno\.env\.get|deps\.env)\s*\(\s*['\"]([A-Z][A-Z0-9_]*)['\"]")
ENV_ARRAY_RE = re.compile(r"['\"]([A-Z][A-Z0-9_]{2,})['\"]")
MIGRATION_ENV_RE = re.compile(r"'([A-Z][A-Z0-9_]{5,})'")
INTERNAL_POLICY_RE = re.compile(r"create\s+policy\s+[^;]*?\bon\s+(auth|storage|realtime)\.([a-z_][a-z0-9_]*)", re.I)
INTERNAL_TRIGGER_RE = re.compile(r"create\s+trigger\s+[^;]*?\bon\s+(auth|storage|realtime)\.([a-z_][a-z0-9_]*)", re.I)
REALTIME_PUBLICATION_RE = re.compile(r"alter\s+publication\s+supabase_realtime\s+add\s+table\s+([a-z_][a-z0-9_]*)\.([a-z_][a-z0-9_]*)", re.I)


def backend_dir(product: str) -> Path:
    return ROOT / "backends" / product / "supabase"


def require_product(product: str) -> None:
    if product not in PRODUCT_ORDER:
        raise SystemExit(f"unknown product {product!r}; expected one of {', '.join(PRODUCT_ORDER)}")


def read_function_config(fn_dir: Path) -> dict:
    cfg = fn_dir / "config.jsonc"
    if not cfg.exists():
        return {}
    try:
        return json.loads(cfg.read_text(encoding="utf-8"))
    except Exception as exc:
        return {"_parse_error": str(exc)}


def read_project_function_config(root: Path) -> dict:
    """Read the Supabase CLI deployment policy from config.toml.

    config.toml is the production deployment source in these backends. The large
    config.jsonc files are local CLI scaffolds with placeholder project ids and
    are not valid JSON once their comments are included.
    """
    path = root / "config.toml"
    if not path.exists():
        return {"functions": {}, "project_id": None, "error": "missing config.toml"}
    try:
        data = tomllib.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:
        return {"functions": {}, "project_id": None, "error": str(exc)}
    raw_functions = data.get("functions") if isinstance(data.get("functions"), dict) else {}
    functions = {}
    for name, section in raw_functions.items():
        if isinstance(section, dict) and isinstance(section.get("verify_jwt"), bool):
            functions[name] = {"verify_jwt": section["verify_jwt"]}
    return {"functions": functions, "project_id": data.get("project_id"), "error": None}


def production_ts_files(root: Path) -> list[Path]:
    result = []
    for path in sorted(root.rglob("*.ts")):
        name = path.name.lower()
        parts = {part.lower() for part in path.parts}
        if name.endswith((".test.ts", "_test.ts")) or name.startswith("live_") or "eval" in parts or "evals" in parts:
            continue
        result.append(path)
    return result


def scan_env(fn_dir: Path) -> list[str]:
    found: set[str] = set()
    for path in production_ts_files(fn_dir):
        text = path.read_text(encoding="utf-8", errors="ignore")
        found.update(ENV_RE.findall(text))
        if path.name in {"config.ts", "validate.ts"}:
            found.update(x for x in ENV_ARRAY_RE.findall(text) if not x.startswith("DENO_"))
    for extra_dir in [fn_dir.parent / "_shared", fn_dir.parent / "_providers"]:
        if extra_dir.exists():
            for path in production_ts_files(extra_dir):
                text = path.read_text(encoding="utf-8", errors="ignore")
                found.update(ENV_RE.findall(text))
    return sorted(x for x in found if x not in BASE_FUNCTION_ENV and not x.startswith(LIVE_ONLY_ENV_MARKERS))


def expand_dynamic_env_refs(refs: set[str]) -> set[str]:
    expanded = set(refs)
    for ref in refs:
        if ref.startswith("BEDROCK") and not ref.endswith(("_ACCESS_KEY_ID", "_SECRET_ACCESS_KEY", "_SESSION_TOKEN")):
            expanded.add(ref + "_ACCESS_KEY_ID")
            expanded.add(ref + "_SECRET_ACCESS_KEY")
    return expanded


def migration_files(product: str) -> list[Path]:
    return sorted((backend_dir(product) / "migrations").glob("*.sql"), key=lambda p: p.name)


def scan_migration_inventory(product: str) -> dict:
    schemas: set[str] = set()
    buckets: set[str] = set()
    cron_literals: set[str] = set()
    hardcoded: list[dict] = []
    internal_policies: set[str] = set()
    internal_triggers: set[str] = set()
    realtime_publication_tables: set[str] = set()
    total_bytes = 0
    migration_env_refs: set[str] = set()
    files = migration_files(product)
    for path in files:
        text = path.read_text(encoding="utf-8", errors="ignore")
        total_bytes += path.stat().st_size
        for candidate in MIGRATION_ENV_RE.findall(text):
            if candidate.endswith(("_KEY", "_SECRET", "_TOKEN", "_ACCESS_KEY_ID", "_CF_ID")) or candidate == "BEDROCK_CA":
                migration_env_refs.add(candidate)
        schemas.update(x for x in SCHEMA_RE.findall(text) if x not in {"extensions", "public", "auth", "storage"})
        buckets.update(BUCKET_RE.findall(text))
        cron_literals.update(CRON_LITERAL_RE.findall(text))
        cron_literals.update(CRON_VALUES_RE.findall(text))
        internal_policies.update(f"{schema}.{table}" for schema, table in INTERNAL_POLICY_RE.findall(text))
        internal_triggers.update(f"{schema}.{table}" for schema, table in INTERNAL_TRIGGER_RE.findall(text))
        realtime_publication_tables.update(f"{schema}.{table}" for schema, table in REALTIME_PUBLICATION_RE.findall(text))
        for match in URL_RE.finditer(text):
            hardcoded.append({"file": path.name, "line": text.count("\n", 0, match.start()) + 1, "url": match.group(0)})
    return {
        "count": len(files),
        "bytes": total_bytes,
        "private_schemas": sorted(schemas),
        "storage_buckets": sorted(buckets),
        "cron_literal_names": sorted(cron_literals),
        "env_refs": sorted(migration_env_refs),
        "hardcoded_supabase_urls": hardcoded,
        "runtime_bindings": {
            "internal_policy_tables": sorted(internal_policies),
            "internal_trigger_tables": sorted(internal_triggers),
            "realtime_publication_tables": sorted(realtime_publication_tables),
        },
    }


def inventory_product(product: str) -> dict:
    require_product(product)
    root = backend_dir(product)
    functions_root = root / "functions"
    project_config = read_project_function_config(root)
    configured = project_config["functions"]
    functions = []
    for fn_dir in sorted((p for p in functions_root.iterdir() if p.is_dir() and not p.name.startswith("_")), key=lambda p: p.name):
        local_config = read_function_config(fn_dir)
        cli_section = configured.get(fn_dir.name, {})
        verify = bool(cli_section.get("verify_jwt", local_config.get("verify_jwt", True)))
        entry = "index.ts" if (fn_dir / "index.ts").exists() else ("handler.ts" if (fn_dir / "handler.ts").exists() else None)
        source = "config.toml" if "verify_jwt" in cli_section else ("config" if "verify_jwt" in local_config else "default-true")
        functions.append({
            "name": fn_dir.name,
            "verify_jwt": verify,
            "verify_jwt_source": source,
            "entry": entry,
            "env_refs": scan_env(fn_dir),
            "config_error": local_config.get("_parse_error") or project_config.get("error"),
        })
    mig = scan_migration_inventory(product)
    hosted_ref = PRODUCT_REFS.get(product)
    hardcoded = mig["hardcoded_supabase_urls"]
    for ext in ("*.ts", "*.js", "*.json", "*.jsonc"):
        for path in sorted((root / "functions").rglob(ext)):
            if "eval" in path.parts or ".test." in path.name:
                continue
            text = path.read_text(encoding="utf-8", errors="ignore")
            for match in URL_RE.finditer(text):
                rel = str(path.relative_to(root)).replace(os.sep, "/")
                hardcoded.append({"file": rel, "line": text.count("\n", 0, match.start()) + 1, "url": match.group(0)})
    return {
        "product": product,
        "hosted_project_ref": hosted_ref,
        "config_project_id": project_config.get("project_id"),
        "hosted_project_url": f"https://{hosted_ref}.supabase.co" if hosted_ref else None,
        "migration_inventory": mig,
        "functions": functions,
        "unknown_configured_functions": sorted(set(configured) - {f["name"] for f in functions}),
        "function_count": len(functions),
        "verify_jwt_true_count": sum(1 for f in functions if f["verify_jwt"]),
        "verify_jwt_false_count": sum(1 for f in functions if not f["verify_jwt"]),
        "runtime_env_refs": sorted(expand_dynamic_env_refs(set().union(*(set(f["env_refs"]) for f in functions), set()) | set(mig["env_refs"]))),
    }


def blockers_for(product: str, inv: dict) -> list[dict]:
    if product == "library":
        return [{
            "id": "no_hosted_library_project",
            "severity": "informational",
            "summary": "Library has no hosted Supabase project to delete; its gate is first launch of the new backend, not hosted decommissioning.",
        }]
    blockers = [
        {"id": "live_export_restore_unproven", "severity": "blocker", "summary": "No production export has been restored into a scratch compatibility runtime and verified row/object/hash-for-hash."},
        {"id": "client_endpoint_redeploy_required", "severity": "blocker", "summary": "Installed apps and deployed web shells still target the hosted project until rebuilt/redeployed with the replacement URL and anon key."},
        {"id": "edge_secret_transfer_unverified", "severity": "blocker", "summary": "Hosted edge-function secrets are not enumerable in source; every required secret must be inventoried manually and proven by a real function smoke."},
        {"id": "smtp_auth_redirect_unverified", "severity": "blocker", "summary": "SMTP, Site URL, redirect allow-list, and email template behavior must be proven with a real sign-in before deletion."},
        {"id": "storage_object_migration_unverified", "severity": "blocker", "summary": "Object bytes and storage metadata require an export/restore rehearsal; a Postgres dump alone does not carry object bytes."},
        {"id": "cron_vault_configuration_unverified", "severity": "blocker", "summary": "pg_cron jobs depend on deployment-local Vault URL/secret entries that must be recreated and observed through one successful sweep."},
        {"id": "production_runtime_evidence_missing", "severity": "blocker", "summary": "No production-shaped Docker evidence exists in this checkout/session; Docker is unavailable on the authoring machine."},
    ]
    if product == "invest":
        blockers.append({"id": "vercel_cron_invest_sweep_must_be_retired", "severity": "blocker", "summary": "Invest sweep scheduling currently also lives in deploy/api/cron/invest-sweep.js on Vercel; the replacement scheduler must be live before the hosted cron path is removed."})
    if product == "wellness":
        blockers.extend([
            {"id": "realtime_community_requires_socket_smoke", "severity": "blocker", "summary": "Community realtime depends on the self-hosted Realtime service, tenant publication, RLS, and browser websocket smoke evidence."},
            {"id": "push_and_ai_provider_keys_required", "severity": "blocker", "summary": "VAPID, AI, voice/embed and related provider keys are deployment secrets; absence must remain a clear unavailable state rather than silent feature loss."},
        ])
    if product in {"press", "ops", "sentinel"}:
        blockers.append({"id": "organization_workflow_smoke_required", "severity": "blocker", "summary": "Invitation, sync, assistant, sweep and member/organization workflows need one real end-to-end smoke on the replacement before deletion."})
    if product == "hr":
        blockers.insert(0, {"id": "hr_theoretical_path_only", "severity": "theoretical", "summary": "HR is intentionally excluded from near-term deletion. This is a design/inventory path, not authorization to delete its project."})
        blockers.extend([
            {"id": "hr_hardcoded_cron_urls", "severity": "blocker", "summary": "Many HR cron trigger bodies hardcode the hosted project URL and would need the same portable-endpoint correction as Wellness."},
            {"id": "hr_legacy_residue_prerequisite", "severity": "blocker", "summary": "Accepted migration docs require removing live pre-split product residue before any HR decommissioning can even be reasoned about."},
        ])
    migration_names = set()
    try:
        migration_names = {p.name for p in migration_files(product)}
    except Exception:
        pass
    wellness_cron_portable = product == "wellness" and "20261227000000_portable_cron_endpoints.sql" in migration_names
    if inv["migration_inventory"]["hardcoded_supabase_urls"] and product != "hr" and not wellness_cron_portable:
        blockers.append({"id": "hardcoded_hosted_urls_present", "severity": "blocker", "summary": "Checked-in SQL still contains hosted project URLs; inspect and replace/override before fresh self-hosted scheduling can be trusted."})
    return blockers


def readiness(product: str, inv: dict) -> dict:
    blockers = blockers_for(product, inv)
    if product == "library":
        state = "no-hosted-project-pilot-not-launched"
    elif product == "hr":
        state = "theoretical-path-only-do-not-delete"
    else:
        state = "compatibility-scaffolded-cutover-blocked"
    return {
        "state": state,
        "deletion_ready": False,
        "blockers": blockers,
        "runtime_support_claim": {
            "postgres_schema_migrations": "portable-runner-implemented",
            "postgrest": "selfhost-compatible",
            "auth": "selfhost-compatible-with-external-smtp-required",
            "storage_api": "selfhost-compatible-local-volume",
            "edge_functions": "selfhost-compatible-main-router-explicit-policy",
            "realtime": "selfhost-compatible-tenant-per-product",
            "pg_cron_pg_net": "container-image-support-present-vault-config-required",
        },
    }


def inventory_all() -> dict:
    products = {}
    for product in PRODUCT_ORDER:
        inv = inventory_product(product)
        inv["readiness"] = readiness(product, inv)
        products[product] = inv
    return {
        "schema_version": 1,
        "generated_at": dt.datetime.now(dt.timezone.utc).isoformat(),
        "deletion_ready": False,
        "products": products,
    }



