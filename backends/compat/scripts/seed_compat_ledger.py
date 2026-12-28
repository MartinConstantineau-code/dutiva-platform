#!/usr/bin/env python3
"""Build SQL that seeds dutiva_compat.migration_ledger from hosted migration evidence."""
from __future__ import annotations

import argparse
import csv
import hashlib
import sys
from pathlib import Path


def sql_literal(value: str) -> str:
    return "'" + value.replace("'", "''") + "'"


def local_migrations(root: Path) -> dict[str, tuple[str, str]]:
    result = {}
    for path in sorted(root.glob("*.sql"), key=lambda p: p.name):
        stem = path.stem
        cli_version = stem.split("_", 1)[0]
        result[stem] = (cli_version, hashlib.sha256(path.read_bytes()).hexdigest())
    return result


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--migrations", required=True)
    parser.add_argument("--ledger", required=True, help="CSV with version,name exported from supabase_migrations.schema_migrations")
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    migrations = local_migrations(Path(args.migrations))
    rows = []
    with open(args.ledger, newline="", encoding="utf-8") as fh:
        for row in csv.DictReader(fh):
            version = (row.get("version") or "").strip()
            if version:
                rows.append(version)
    if not rows:
        raise RuntimeError("hosted migration ledger is empty or unreadable")

    matched: list[tuple[str, str]] = []
    unmatched_remote = set(rows)
    for stem, (cli_version, digest) in migrations.items():
        if stem in unmatched_remote or cli_version in unmatched_remote:
            matched.append((stem, digest))
            unmatched_remote.discard(stem)
            unmatched_remote.discard(cli_version)
    if not matched:
        raise RuntimeError("no local migration filename matches the hosted ledger; refusing to invent migration state")

    lines = [
        "-- Generated from hosted migration evidence. Review before applying.",
        "create schema if not exists dutiva_compat;",
        "create table if not exists dutiva_compat.migration_ledger (version text primary key, sha256 text not null, applied_at timestamptz not null default now());",
    ]
    for stem, digest in matched:
        lines.append(
            "insert into dutiva_compat.migration_ledger(version, sha256) values "
            f"({sql_literal(stem)}, {sql_literal(digest)}) on conflict (version) do nothing;"
        )
    Path(args.out).write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
    print({"matched": len(matched), "unmatched_remote": sorted(unmatched_remote), "out": args.out})
    return 0 if not unmatched_remote else 2


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception as exc:
        print("seed-compat-ledger: " + str(exc), file=sys.stderr)
        sys.exit(1)
