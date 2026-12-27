#!/usr/bin/env python3
"""Generate docs/validation/README.md from validation Markdown headings."""

from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
VALIDATION = ROOT / "docs" / "validation"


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


def title_and_date(path: Path) -> tuple[str, str]:
    text = path.read_text(errors="replace")
    title = path.stem
    for line in text.splitlines():
        if line.startswith("# "):
            title = line[2:].strip()
            break
    head = text[:1200]
    date = re.search(r"\b20\d{2}-\d{2}-\d{2}\b", head)
    return title.replace("|", "\\|"), date.group(0) if date else "undated"


def render(rows: list[tuple[str, str, str, str]]) -> str:
    out = [
        "# Validation evidence index",
        "",
        "**Status:** generated evidence index. Regenerate with",
        "`python3 tool/gen_validation_index.py` after adding, renaming or deleting",
        "validation files. The index is navigation, not proof; the linked record is",
        "the evidence.",
        "",
        "## How to read evidence",
        "",
        "- Evidence is scoped to its date, commit, environment and input data.",
        "- Local, disposable, synthetic or preview evidence is not production proof.",
        "- A passing historical record does not prove the current tree still passes.",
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
        "## All validation records",
        "",
        "| Record | Title | Kind | First date in record |",
        "|---|---|---|---|",
    ]
    for rel, title, kind, date in rows:
        out.append(f"| [{rel}]({rel}) | {title} | {kind} | {date} |")
    out.append("")
    return "\n".join(out)


def validation_rows() -> list[tuple[str, str, str, str]]:
    files = sorted(
        p for p in VALIDATION.rglob("*.md") if p.name != "README.md"
    )
    rows = []
    for path in files:
        rel = path.relative_to(VALIDATION).as_posix()
        title, date = title_and_date(path)
        rows.append((rel, title, kind_for(path), date))
    return rows


def main() -> None:
    import sys

    rows = validation_rows()
    output = render(rows)
    target = VALIDATION / "README.md"
    if len(sys.argv) == 2 and sys.argv[1] == "--check":
        if target.read_text(errors="replace") != output:
            print(
                "validation index: stale; run python3 tool/gen_validation_index.py",
                file=sys.stderr,
            )
            raise SystemExit(1)
        print(f"validation index: up to date ({len(rows)} records)")
        return
    if len(sys.argv) != 1:
        print("usage: python3 tool/gen_validation_index.py [--check]", file=sys.stderr)
        raise SystemExit(2)
    target.write_text(output)
    print(f"validation index: {len(rows)} records")


if __name__ == "__main__":
    main()
