#!/usr/bin/env python3
"""Executable backend project-isolation boundary (ADR-0002).

Product backends may invoke their own project's edge endpoints, but a concrete
hard-coded URL for another project, a foreign-data wrapper, dblink, or custom
replication object is not product-isolated backend behavior. This scans only
production backend inputs: migrations, generated schema snapshots and edge
function source. Tests and documentation may mention these mechanisms for
evidence without being deployment inputs.
"""

from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
PRODUCT_REFS = {
    "hr": "khtwpxnvziiyplaflwru",
    "invest": "agzqfnalvgzlyhclwllm",
    "wellness": "oxvlggxlovwcdrzfgmcm",
    "press": "eaiznmniqpqajmxjipnm",
    "ops": "gihgqwxcrpvnlabnhfdx",
    "sentinel": "jtvclevrecfdfsszodyl",
}
PRODUCTS = tuple(PRODUCT_REFS) + ("library",)
SOURCE_SUFFIXES = {".sql", ".ts", ".js", ".mjs", ".cjs"}
PROJECT_URL = re.compile(r"https://([a-z0-9]{20})\.supabase\.co", re.IGNORECASE)
REPLICATION = re.compile(
    r"\bpostgres_fdw\b"
    r"|\bdblink\s*\("
    r"|\bcreate\s+foreign\s+table\b"
    r"|\bcreate\s+server\b"
    r"|\bcreate\s+publication\b"
    r"|\bcreate\s+subscription\b"
    r"|\bforeign\s+data\s+wrapper\b",
    re.IGNORECASE,
)


def production_inputs(product: str) -> list[Path]:
    base = ROOT / "backends" / product / "supabase"
    if not base.is_dir():
        return []
    files = []
    for path in base.rglob("*"):
        if not path.is_file() or path.suffix not in SOURCE_SUFFIXES:
            continue
        if "node_modules" in path.parts:
            continue
        if path.name == "schema.sql" or "migrations" in path.parts or "functions" in path.parts:
            files.append(path)
    return sorted(files)


def line_number(text: str, offset: int) -> int:
    return text.count("\n", 0, offset) + 1


def check() -> list[str]:
    errors = []
    scanned = 0
    for product in PRODUCTS:
        own_ref = PRODUCT_REFS.get(product)
        for path in production_inputs(product):
            scanned += 1
            text = path.read_text(errors="ignore")
            relative = path.relative_to(ROOT)
            for match in PROJECT_URL.finditer(text):
                ref = match.group(1).lower()
                if ref != own_ref:
                    owner = next((name for name, value in PRODUCT_REFS.items() if value == ref), "unknown")
                    errors.append(
                        f"{relative}:{line_number(text, match.start())}: {product} references "
                        f"{owner} project ref {ref}"
                    )
            for match in REPLICATION.finditer(text):
                errors.append(
                    f"{relative}:{line_number(text, match.start())}: forbidden cross-project "
                    f"query/replication mechanism {match.group(0)!r}"
                )
    if scanned == 0:
        errors.append("no backend production inputs scanned")
    return errors


def main() -> int:
    errors = check()
    if errors:
        print("backend project isolation violations:", file=sys.stderr)
        for error in errors:
            print(f"  {error}", file=sys.stderr)
        return 1
    print(f"backend project isolation passed for {len(PRODUCTS)} product backends")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
