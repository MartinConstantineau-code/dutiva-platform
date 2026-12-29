#!/usr/bin/env python3
"""HR theoretical-path legacy-residue ledger.

HR keeps its hosted Supabase project; nothing here touches it. This generator
produces the machine-readable keep/drop analysis the theoretical path needs:
which objects in HR's 299-migration chain are HR-native, which are legacy
monorepo residue (invest_*, health_*, pr_* state retired around migration
0263), and which are shared infrastructure. The ledger is the input any
future clean-room HR schema discussion uses instead of re-deriving history
by hand.

    py -3 tool/hr_legacy_ledger.py --write   # regenerate the ledger
    py -3 tool/hr_legacy_ledger.py --check   # fail on drift

Classification is deliberately conservative inversion: objects matching the
documented residue inventory or legacy scheduling markers are `legacy`;
objects in non-public platform schemas are `infrastructure`; everything else
is `hr` unless it references legacy tables, in which case it is flagged
`hr-touching-legacy` for human review rather than silently absolved. Data
mutations and drops are tracked per migration so residue origin and residue
removal are both visible.
"""

import argparse
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
MIGRATIONS = ROOT / "backends/hr/supabase/migrations"
LEDGER = ROOT / "docs/operations/hr-legacy-ledger.json"

sys.path.insert(0, str(ROOT / "backends/hr/scripts"))
from check_legacy_boundary import (  # noqa: E402
    KNOWN,
    LEGACY_ENDPOINTS,
    LEGACY_JOBS,
    LEGACY_TRIGGER_HELPERS,
)

sys.path.insert(0, str(ROOT / "tool"))
from migration_contract import sql_code_only  # noqa: E402

LEGACY_TABLES = set(KNOWN)
LEGACY_PREFIX = re.compile(r"^_?(?:invest|health|pr)_", re.IGNORECASE)
LEGACY_MARKERS = LEGACY_JOBS | LEGACY_TRIGGER_HELPERS | LEGACY_ENDPOINTS

CREATE_TABLE = re.compile(
    r"create\s+table\s+(?:if\s+not\s+exists\s+)?(?:(\w+)\.)?(\w+)", re.IGNORECASE
)
DROP_TABLE = re.compile(
    r"drop\s+table\s+(?:if\s+exists\s+)?(?:(\w+)\.)?(\w+)", re.IGNORECASE
)
CREATE_FUNCTION = re.compile(
    r"create\s+(?:or\s+replace\s+)?function\s+(?:(\w+)\.)?(\w+)", re.IGNORECASE
)
ALTER_TABLE = re.compile(r"alter\s+table\s+(?:if\s+exists\s+)?(?:(\w+)\.)?(\w+)", re.IGNORECASE)
CRON_SCHEDULE = re.compile(r"cron\.schedule\s*\(\s*'([^']+)'", re.IGNORECASE)
CRON_UNSCHEDULE = re.compile(r"cron\.unschedule\s*\(\s*'([^']+)'", re.IGNORECASE)
INSERT_INTO = re.compile(r"insert\s+into\s+(?:(\w+)\.)?(\w+)", re.IGNORECASE)
CREATE_POLICY = re.compile(
    r"create\s+policy\s+(?:(\w+)|\"([^\"]+)\")\s+on\s+(?:(\w+)\.)?(\w+)", re.IGNORECASE
)
DROP_FUNCTION = re.compile(
    r"drop\s+function\s+(?:if\s+exists\s+)?(?:(\w+)\.)?(\w+)", re.IGNORECASE
)
UPDATE_TABLE = re.compile(r"update\s+(?:only\s+)?(?:(\w+)\.)?(\w+)\s+set\s", re.IGNORECASE)
CREATE_TRIGGER = re.compile(
    r"create\s+(?:or\s+replace\s+)?trigger\s+(\w+)\s+[^;]*?on\s+(?:(\w+)\.)?(\w+)",
    re.IGNORECASE,
)
DROP_TRIGGER = re.compile(
    r"drop\s+trigger\s+(?:if\s+exists\s+)?(\w+)\s+on\s+(?:(\w+)\.)?(\w+)", re.IGNORECASE
)
CRON_UNSCHEDULE_ANY = re.compile(r"cron\.unschedule", re.IGNORECASE)

INFRA_SCHEMAS = {"auth", "storage", "cron", "extensions", "net", "realtime", "pgmq", "vault"}
RETIREMENT_MIGRATION = 263


def migration_number(path):
    try:
        return int(path.name.split("_", 1)[0])
    except (IndexError, ValueError):
        return None


def classify_table(name, schema):
    lowered = name.lower()
    if schema and schema.lower() in INFRA_SCHEMAS:
        return "infrastructure"
    if lowered in LEGACY_TABLES or LEGACY_PREFIX.match(lowered):
        return "legacy"
    return "hr"


def classify_function(name, schema):
    lowered = name.lower()
    if schema and schema.lower() in INFRA_SCHEMAS:
        return "infrastructure"
    if lowered in LEGACY_TRIGGER_HELPERS or lowered in LEGACY_ENDPOINTS:
        return "legacy"
    if LEGACY_PREFIX.match(lowered):
        return "legacy"
    return "hr"


def scan_migration(path):
    """Extract classified object operations from one migration file."""
    raw = path.read_text(encoding="utf-8", errors="ignore")
    code = sql_code_only(raw)
    operations = []
    data_mutations = set()

    for match in CREATE_TABLE.finditer(code):
        schema, name = match.group(1), match.group(2)
        operations.append({
            "kind": "create-table",
            "object": f"{schema or 'public'}.{name}",
            "class": classify_table(name, schema),
        })
    for match in DROP_TABLE.finditer(code):
        schema, name = match.group(1), match.group(2)
        target_class = classify_table(name, schema)
        operations.append({
            "kind": "drop-table",
            "object": f"{schema or 'public'}.{name}",
            "class": target_class,
        })
    for match in CREATE_FUNCTION.finditer(code):
        schema, name = match.group(1), match.group(2)
        operations.append({
            "kind": "create-function",
            "object": f"{schema or 'public'}.{name}",
            "class": classify_function(name, schema),
        })
    for match in ALTER_TABLE.finditer(code):
        schema, name = match.group(1), match.group(2)
        operations.append({
            "kind": "alter-table",
            "object": f"{schema or 'public'}.{name}",
            "class": classify_table(name, schema),
        })
    for match in CRON_SCHEDULE.finditer(raw):
        job = match.group(1)
        operations.append({
            "kind": "cron-schedule",
            "object": job,
            "class": "legacy" if job in LEGACY_JOBS else "hr",
        })
    for match in CRON_UNSCHEDULE.finditer(raw):
        job = match.group(1)
        operations.append({
            "kind": "cron-unschedule",
            "object": job,
            "class": "legacy" if job in LEGACY_JOBS else "hr",
        })
    for match in CREATE_TRIGGER.finditer(code):
        trigger, schema, table = match.group(1), match.group(2), match.group(3)
        operations.append({
            "kind": "create-trigger",
            "object": f"{schema or 'public'}.{table}.{trigger}",
            "class": classify_function(trigger, schema) if LEGACY_PREFIX.match(trigger)
            else classify_table(table, schema),
        })
    for match in DROP_TRIGGER.finditer(code):
        trigger, schema, table = match.group(1), match.group(2), match.group(3)
        operations.append({
            "kind": "drop-trigger",
            "object": f"{schema or 'public'}.{table}.{trigger}",
            "class": classify_function(trigger, schema) if LEGACY_PREFIX.match(trigger)
            else classify_table(table, schema),
        })
    for match in CREATE_POLICY.finditer(code):
        policy = match.group(1) or match.group(2)
        schema, table = match.group(3), match.group(4)
        operations.append({
            "kind": "create-policy",
            "object": f"{schema or 'public'}.{table}.{policy}",
            "class": classify_table(table, schema),
        })
    for match in DROP_FUNCTION.finditer(code):
        schema, name = match.group(1), match.group(2)
        operations.append({
            "kind": "drop-function",
            "object": f"{schema or 'public'}.{name}",
            "class": classify_function(name, schema),
        })
    for match in UPDATE_TABLE.finditer(code):
        schema, name = match.group(1), match.group(2)
        data_mutations.add((f"{schema or 'public'}.{name}", classify_table(name, schema)))
    legacy_cron_unscheduled = (
        bool(CRON_UNSCHEDULE_ANY.search(raw))
        and any(job in raw for job in LEGACY_JOBS)
        and not CRON_SCHEDULE.search(raw)
    )
    if legacy_cron_unscheduled:
        operations.append({
            "kind": "cron-unschedule-legacy-batch",
            "object": "legacy portal jobs",
            "class": "legacy",
        })
    for match in INSERT_INTO.finditer(code):
        schema, name = match.group(1), match.group(2)
        data_mutations.add((f"{schema or 'public'}.{name}", classify_table(name, schema)))
    legacy_markers = sorted(marker for marker in LEGACY_MARKERS if marker in raw)
    return operations, sorted(data_mutations), legacy_markers


def verdict(operations, data_mutations):
    classes = [op["class"] for op in operations]
    mutation_classes = [cls for _, cls in data_mutations]
    creates_legacy = any(
        op["class"] == "legacy" and op["kind"] in ("create-table", "create-function", "cron-schedule")
        for op in operations
    )
    drops_legacy = any(
        op["class"] == "legacy" and op["kind"] in ("drop-table", "drop-function", "drop-trigger", "cron-unschedule", "cron-unschedule-legacy-batch")
        for op in operations
    )
    hr_side = "hr" in classes or "hr" in mutation_classes
    # Any legacy-class operation counts as touching the residue, not only
    # creates or data mutations: a migration that merely alters a legacy
    # table (constraint, policy, trigger) is residue maintenance and must
    # never read as hr-native in a keep/drop ledger.
    legacy_touched = (
        any(op["class"] == "legacy" for op in operations)
        or "legacy" in mutation_classes
    )

    if not operations and not data_mutations:
        return "no-extracted-objects"
    if creates_legacy and not hr_side:
        return "residue-origin"
    if drops_legacy and not creates_legacy and not hr_side:
        return "residue-removal"
    if drops_legacy and not creates_legacy:
        return "residue-removal-mixed"
    if creates_legacy and hr_side:
        return "mixed"
    if legacy_touched and hr_side:
        return "mixed"
    if legacy_touched:
        return "legacy-maintenance"
    if hr_side:
        return "hr-native"
    if all(cls == "infrastructure" for cls in classes) and not mutation_classes:
        return "infrastructure"
    return "hr-native"


def generate():
    migrations = []
    totals = {
        "migrations": 0,
        "residue-origin": 0,
        "residue-removal": 0,
        "residue-removal-mixed": 0,
        "mixed": 0,
        "legacy-maintenance": 0,
        "hr-native": 0,
        "infrastructure": 0,
        "no-extracted-objects": 0,
    }
    legacy_objects = {}
    hr_objects = {}

    for path in sorted(MIGRATIONS.glob("*.sql")):
        operations, data_mutations, legacy_markers = scan_migration(path)
        number = migration_number(path)
        entry = {
            "migration": path.name,
            "number": number,
            "verdict": verdict(operations, data_mutations),
            "operations": operations,
            "dataMutations": [
                {"object": obj, "class": cls} for obj, cls in data_mutations
            ],
        }
        if legacy_markers and (number or 0) > RETIREMENT_MIGRATION:
            # check_legacy_boundary already fails on this; the ledger records it
            entry["postRetirementLegacyMarkers"] = legacy_markers
        migrations.append(entry)
        totals["migrations"] += 1
        totals[entry["verdict"]] = totals.get(entry["verdict"], 0) + 1

        for op in operations:
            if op["kind"] in ("create-table", "create-function"):
                target = legacy_objects if op["class"] == "legacy" else (
                    hr_objects if op["class"] == "hr" else None
                )
                if target is not None:
                    target.setdefault(op["object"], []).append(path.name)

    legacy_creation = {obj: files for obj, files in sorted(legacy_objects.items())}
    hr_creation = {obj: files for obj, files in sorted(hr_objects.items())}
    unknown_legacy = sorted(set(legacy_objects) - {
        f"public.{name}" for name in LEGACY_TABLES
    } - {f"public.{name}" for name in LEGACY_TRIGGER_HELPERS})
    return {
        "schema": 1,
        "theoreticalPathOnly": True,
        "retirementMigration": RETIREMENT_MIGRATION,
        "classificationRule": (
            "legacy = documented invest_*/health_*/pr_* residue inventory or legacy scheduling "
            "markers; infrastructure = non-public platform schemas; everything else hr"
        ),
        "totals": totals,
        "legacyObjectCount": len(legacy_creation),
        "hrObjectCount": len(hr_creation),
        "legacyObjectsBeyondKnownInventory": unknown_legacy,
        "migrations": migrations,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()

    ledger = generate()
    rendered = json.dumps(ledger, indent=2, sort_keys=True) + "\n"

    if args.write:
        LEDGER.write_text(rendered, encoding="utf-8", newline="\n")
        totals = ledger["totals"]
        print(
            f"hr-legacy-ledger: {totals['migrations']} migrations — "
            f"{totals.get('hr-native', 0)} hr-native, {totals.get('residue-origin', 0)} residue-origin, "
            f"{totals.get('residue-removal', 0) + totals.get('residue-removal-mixed', 0)} residue-removal, "
            f"{totals.get('mixed', 0)} mixed, {totals.get('legacy-maintenance', 0)} legacy-maintenance; "
            f"{ledger['legacyObjectCount']} legacy objects, "
            f"{ledger['hrObjectCount']} hr objects"
        )
        return 0
    if args.check:
        existing = LEDGER.read_text(encoding="utf-8") if LEDGER.exists() else ""
        if existing != rendered:
            print("hr_legacy_ledger: ledger is stale — run --write", file=sys.stderr)
            return 1
        print("hr_legacy_ledger: up to date")
        return 0
    parser.print_help()
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
