#!/usr/bin/env python3
"""Canonicalizes the shared data types HR' generated surface still uses.

flutter_rust_bridge generates one `core.dart` for the records the product
surface uses. During the product migration the assistant types must keep the
monolithic Dart type identity, so this script removes only those duplicate
definitions and re-exports them from the monolith; product-owned records stay
in this file. Library's mirrored shelf types are already generated in
`library.dart`; no product copy of the shared types is kept.
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
MONOLITH = ROOT / "packages/dutiva_bridge/lib/src/rust/api/core.dart"
PRODUCT_DIR = ROOT / "packages/dutiva_bridge/lib/src/rust_hr/api"
GENERATED = PRODUCT_DIR / "core.dart"
PRODUCT_TYPES = PRODUCT_DIR / "hr_types.dart"

def type_names(text):
    found = set()
    for pattern in (
        r"(?m)^(?:abstract\s+)?class\s+(\w+)",
        r"(?m)^enum\s+(\w+)",
        r"(?m)^typedef\s+(\w+)",
    ):
        found.update(re.findall(pattern, text))
    return found

def definition_spans(lines, names):
    spans = []
    pattern = re.compile(
        r"^(?:(?:abstract|sealed|base|final)\s+)*class\s+(\w+)|^enum\s+(\w+)|^typedef\s+(\w+)"
    )
    for i, line in enumerate(lines):
        match = pattern.match(line)
        if not match:
            continue
        name = next(group for group in match.groups() if group)
        if name not in names:
            continue
        start = i
        while start > 0 and lines[start - 1].startswith("///"):
            start -= 1
        if line.rstrip().endswith("}") or line.lstrip().startswith("typedef "):
            end = i + 1
        else:
            end = i + 1
            while end < len(lines) and lines[end].rstrip() != "}":
                end += 1
            if end == len(lines):
                raise RuntimeError(f"unclosed generated Dart type {name}")
            end += 1
        spans.append((start, end, name))
    return spans


def main():
    monolith = type_names(MONOLITH.read_text())
    generated = GENERATED.read_text()
    product = type_names(generated)
    shared = sorted(monolith & product)
    if not shared:
        print("frb_hr_types: no shared generated types found", file=sys.stderr)
        return 1
    PRODUCT_TYPES.unlink(missing_ok=True)

    lines = generated.splitlines(keepends=True)
    for start, end, _name in sorted(definition_spans(lines, set(shared)), reverse=True):
        del lines[start:end]

    shown = ", ".join(shared)
    export = f"export '../../rust/api/core.dart' show {shown};\n"
    insert_at = 0
    for i, line in enumerate(lines):
        if line.startswith("import "):
            insert_at = i + 1
    lines.insert(insert_at, export)
    GENERATED.write_text("".join(lines))
    print(f"frb_hr_types: {len(shared)} shared types canonicalized")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
