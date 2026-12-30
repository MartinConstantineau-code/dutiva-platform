#!/usr/bin/env python3
"""Generate the validation evidence index and machine-readable register.

`docs/validation/README.md` is reviewer-facing navigation. `register.json`
is the machine-readable form of the same metadata. Explicit metadata blocks
win; inferred fields are marked as inferred and are navigation signals, not
new evidence.
"""

from pathlib import Path
import json
import re

ROOT = Path(__file__).resolve().parent.parent
VALIDATION = ROOT / "docs" / "validation"
REGISTER = VALIDATION / "register.json"

PRODUCTS = [
    "hr",
    "careers",
    "invest",
    "wellness",
    "press",
    "ops",
    "sentinel",
    "library",
    "economie",
]
ENVIRONMENTS = {
    "production",
    "preview",
    "local",
    "disposable",
    "synthetic",
    "mixed",
    "unspecified",
}
RESULTS = {"passed", "failed", "mixed", "informational", "superseded", "see-record"}
META_KEYS = {"date", "environment", "result", "products", "commit", "supersedes", "superseded_by"}


def kind_for(path: Path) -> str:
    name = path.name
    if name.startswith("adr-"):
        return "ADR acceptance/history"
    if name.startswith("backend-"):
        return "backend consolidation"
    if name.startswith("site-"):
        return "deployment evidence"
    if name == "implementation-log.md":
        return "implementation history"
    if re.match(r"^\d{4}-", name):
        return "focused validation"
    return "review/history"


def title_for(path: Path, text: str) -> str:
    for line in text.splitlines():
        if line.startswith("# "):
            return line[2:].strip().replace("|", "\\|")
    return path.stem.replace("|", "\\|")


def explicit_metadata(text: str) -> dict[str, str]:
    match = re.search(r"<!--\s*evidence-metadata\s*\n(.*?)-->", text[:2500], re.S)
    if not match:
        return {}
    data: dict[str, str] = {}
    for raw in match.group(1).splitlines():
        if ":" not in raw:
            continue
        key, value = raw.split(":", 1)
        key = key.strip()
        if key not in META_KEYS:
            raise ValueError(f"unknown evidence metadata key {key}")
        data[key] = value.strip()
    return data


def first_date(text: str) -> str | None:
    head = text[:1600]
    explicit_line = re.search(r"(?im)^Date:\s*[^\n]*?\b(20\d{2}-\d{2}-\d{2})\b", head)
    if explicit_line:
        return explicit_line.group(1)
    found = re.search(r"\b20\d{2}-\d{2}-\d{2}\b", head)
    return found.group(0) if found else None


def infer_products(text: str, filename: str) -> list[str]:
    haystack = f"{filename}\n{text[:1400]}".lower()
    found = []
    for product in PRODUCTS:
        if product == "hr":
            pattern = r"\bhr\b|human resources"
        else:
            pattern = rf"\b{re.escape(product)}\b"
        if re.search(pattern, haystack):
            found.append(product)
    return found


def infer_environment(text: str) -> str:
    head = text[:1800].lower()
    # Negative scope statements often say what a record is *not*. Treat clear
    # local/disposable wording first, then production/preview positive wording.
    if re.search(r"local disposable|disposable (backend|database|cluster|postgresql|object store)", head):
        return "disposable"
    if re.search(r"\bin-memory\b|\bsynthetic\b", head):
        return "synthetic"
    if re.search(r"\blocal\b[^.\n]{0,80}(only|evidence|slice|stack|harness)", head):
        return "local"
    # Production is claimed only for strong positive operational wording. Bare
    # occurrences of "production deployment evidence" are often negative scope
    # statements, so they are deliberately not enough.
    positive_production = re.search(
        r"live in production|production cutover[^.\n]*(executed|complete)|"
        r"production smoke (returned|passed)|deployed as\b",
        head,
    )
    if positive_production:
        return "production"
    if re.search(r"preview deployment|preview evidence|vercel\.app", head):
        return "preview"
    return "unspecified"


def infer_result(text: str) -> str:
    head = text[:1200]
    status = re.search(r"(?im)^\**\s*Status:\**\s*([^\n]+)", head)
    if status:
        value = status.group(1).lower()
        if "passed" in value or "live in production" in value:
            return "passed"
        if "failed" in value:
            return "failed"
        if "mixed" in value:
            return "mixed"
        if "historical" in value or "snapshot" in value:
            return "informational"
        if "superseded" in value:
            return "superseded"
    if re.search(r"\bpassed\b", head, re.I) and not re.search(r"\bnot passed\b", head, re.I):
        return "passed"
    return "see-record"


def metadata_for(path: Path) -> dict:
    text = path.read_text(encoding="utf-8", errors="replace")
    meta = explicit_metadata(text)
    inferred: dict[str, object] = {
        "date": first_date(text),
        "environment": infer_environment(text),
        "result": infer_result(text),
        "products": infer_products(text, path.name),
    }
    products = inferred["products"]
    if "products" in meta:
        products = [p.strip() for p in meta["products"].split(",") if p.strip()]
    unknown_products = sorted(set(products) - set(PRODUCTS))
    if unknown_products:
        raise ValueError(f"{path.name}: unknown products in metadata: {', '.join(unknown_products)}")
    environment = meta.get("environment", inferred["environment"])
    result = meta.get("result", inferred["result"])
    if environment not in ENVIRONMENTS:
        raise ValueError(f"{path.name}: unknown evidence environment {environment}")
    if result not in RESULTS:
        raise ValueError(f"{path.name}: unknown evidence result {result}")
    date = meta.get("date", inferred["date"])
    if date is not None and not re.fullmatch(r"20\d{2}-\d{2}-\d{2}", str(date)):
        raise ValueError(f"{path.name}: evidence metadata date is not ISO YYYY-MM-DD")
    explicit_keys = set(meta)
    return {
        "path": path.relative_to(VALIDATION).as_posix(),
        "title": title_for(path, text),
        "kind": kind_for(path),
        "date": date,
        "environment": environment,
        "result": result,
        "products": products,
        "commit": meta.get("commit"),
        "supersedes": meta.get("supersedes"),
        "superseded_by": meta.get("superseded_by"),
        "metadata_source": "explicit" if meta else "inferred",
        "explicit_fields": sorted(explicit_keys),
    }


def esc(value: object) -> str:
    if value is None or value == "":
        return "—"
    if isinstance(value, list):
        return ", ".join(value) if value else "—"
    return str(value).replace("|", "\\|")


def render(rows: list[dict]) -> str:
    explicit_count = sum(1 for row in rows if row["metadata_source"] == "explicit")
    out = [
        "# Validation evidence index",
        "",
        "**Status:** generated evidence index. Regenerate with",
        "`python3 tool/gen_validation_index.py` after adding, renaming or deleting",
        "validation files. The index is navigation, not proof; the linked record is",
        "the evidence. [`register.json`](register.json) is the machine-readable form",
        "of the same metadata.",
        "",
        "## How to read evidence",
        "",
        "- Evidence is scoped to its date, commit, environment and input data.",
        "- Local, disposable, synthetic or preview evidence is not production proof.",
        "- A passing historical record does not prove the current tree still passes.",
        "- Metadata marked `inferred` in `register.json` is a navigation signal",
        "  extracted from the record's opening text, not independently verified",
        "  evidence. An explicit `evidence-metadata` block in the record overrides it.",
        "- `adr-final-acceptance.md` is a dated ADR-0001–0036 acceptance snapshot,",
        "  not a live index of every later ADR.",
        "- Production deployment records are operational evidence for the deployment",
        "  they name, not standing permission to repeat the operation.",
        "",
        "## Canonical entry points",
        "",
        "- [ADR final acceptance snapshot](adr-final-acceptance.md) — ADR-0001–0036 acceptance matrix, frozen to its stated evidence.",
        "- [Backend cutover verification](backend-cutover-verification.md) — production backend/web cutover and rollback evidence.",
        "- [Backend no-CI verification](backend-no-ci-verification.md) — local runner-independent backend gate evidence.",
        "- [Surgical site deployment](site-deploy-2026-12-23.md) — 2026-12-23 production deployment record.",
        "",
        "## Metadata coverage",
        "",
        f"- {explicit_count} of {len(rows)} records carry explicit `evidence-metadata` blocks.",
        "- Older records remain indexed with inferred date/product/environment signals so",
        "  they are machine-discoverable without pretending the inference is proof.",
        "",
        "## All validation records",
        "",
        "| Record | Title | Kind | Date | Environment | Result | Products |",
        "|---|---|---|---|---|---|---|",
    ]
    for row in rows:
        out.append(
            "| [{path}]({path}) | {title} | {kind} | {date} | {environment} | {result} | {products} |".format(
                path=row["path"],
                title=esc(row["title"]),
                kind=row["kind"],
                date=esc(row["date"]),
                environment=esc(row["environment"]),
                result=esc(row["result"]),
                products=esc(row["products"]),
            )
        )
    out.append("")
    return "\n".join(out)


def validation_rows() -> list[dict]:
    files = sorted(p for p in VALIDATION.rglob("*.md") if p.name != "README.md")
    return [metadata_for(path) for path in files]


def render_register(rows: list[dict]) -> str:
    payload = {
        "schema": "dutiva-validation-register@1",
        "generated_by": "python3 tool/gen_validation_index.py",
        "record_count": len(rows),
        "controlled_vocabulary": {
            "environment": sorted(ENVIRONMENTS),
            "result": sorted(RESULTS),
            "products": PRODUCTS,
        },
        "records": rows,
    }
    return json.dumps(payload, indent=2, sort_keys=True) + "\n"


def main() -> None:
    import sys

    rows = validation_rows()
    output = render(rows)
    register = render_register(rows)
    target = VALIDATION / "README.md"
    if len(sys.argv) == 2 and sys.argv[1] == "--check":
        stale = []
        if target.read_text(encoding="utf-8", errors="replace") != output:
            stale.append("README.md")
        if not REGISTER.exists() or REGISTER.read_text(encoding="utf-8", errors="replace") != register:
            stale.append("register.json")
        if stale:
            print(
                "validation index: stale ({}); run python3 tool/gen_validation_index.py".format(
                    ", ".join(stale)
                ),
                file=sys.stderr,
            )
            raise SystemExit(1)
        print(f"validation index: up to date ({len(rows)} records)")
        return
    if len(sys.argv) != 1:
        print("usage: python3 tool/gen_validation_index.py [--check]", file=sys.stderr)
        raise SystemExit(2)
    target.write_text(output, encoding="utf-8", newline="\n")
    REGISTER.write_text(register, encoding="utf-8", newline="\n")
    print(f"validation index: {len(rows)} records")


if __name__ == "__main__":
    main()
