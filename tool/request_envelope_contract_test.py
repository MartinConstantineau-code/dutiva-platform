#!/usr/bin/env python3
"""Regression contract: edge endpoints must not read or parse request bodies without
an outer byte ceiling. Product helpers such as readJsonObjectAtMost and
readBody are the approved parsing boundary; this scan only forbids the raw
unbounded request-body readers that bypass them."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
DIRECT = re.compile(r"\b(?:req|request)\.(?:json|text|arrayBuffer|blob|formData)\s*\(")

violations: list[str] = []
for functions in sorted((ROOT / "backends").glob("*/supabase/functions")):
    for path in sorted(functions.rglob("*.ts")):
        if path.name.endswith(("_test.ts", ".test.ts")):
            continue
        text = path.read_text(encoding="utf-8")
        for number, line in enumerate(text.splitlines(), 1):
            if DIRECT.search(line):
                violations.append(f"{path.relative_to(ROOT)}:{number}: {line.strip()}")

if violations:
    print("unbounded edge request body parsing remains:")
    print("\n".join(violations))
    sys.exit(1)
print("request-envelope contract passed")
