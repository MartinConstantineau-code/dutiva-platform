#!/usr/bin/env python3
"""Independently verify exported Sentinel managed-audit hash chains.

The export supplies PostgreSQL's exact `jsonb::text` in `detail_text`; this
verifier intentionally uses Python's SHA-256 implementation rather than asking
PostgreSQL to check its own evidence. Verification proves only export integrity
and chain continuity, never dispatch, execution, connectivity or rollback.
"""

from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path
from typing import Any

DOMAIN = "DUTIVA-SENTINEL-MANAGED-AUDIT-V1"
ROW_KEYS = {
    "sequence",
    "id",
    "organization_id",
    "command_id",
    "action",
    "outcome",
    "actor_role",
    "detail",
    "detail_text",
    "created_at_epoch_microseconds",
    "previous_hash",
    "row_hash",
}
PAGE_KEYS = {
    "export_version",
    "hash_domain",
    "organization_id",
    "after_sequence",
    "limit",
    "next_after_sequence",
    "has_more",
    "rows",
}
HASH_RE = re.compile(r"^[0-9a-f]{64}$")
ACTOR_RE = re.compile(r"^[a-z0-9_]{1,64}$")
UUID_RE = re.compile(
    r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-"
    r"[0-9a-f]{4}-[0-9a-f]{12}$"
)


class AuditVerificationError(ValueError):
    pass


def _fail(message: str) -> None:
    raise AuditVerificationError(message)


def _integer(value: Any) -> bool:
    return type(value) is int


def _uuid(value: Any) -> bool:
    return isinstance(value, str) and UUID_RE.fullmatch(value) is not None


def _hash(value: Any) -> bool:
    return isinstance(value, str) and HASH_RE.fullmatch(value) is not None


def _reject_json_constant(value: str) -> None:
    raise ValueError(f"non-standard JSON constant {value}")


def canonical_row(row: dict[str, Any]) -> str:
    """The exact LF-delimited hash preimage exported for one audit row."""
    return "\n".join(
        [
            DOMAIN,
            row["organization_id"],
            row["command_id"] or "",
            row["action"],
            row["outcome"],
            row["actor_role"],
            row["detail_text"],
            str(row["created_at_epoch_microseconds"]),
            row["previous_hash"] or "",
        ]
    )


def row_digest(row: dict[str, Any]) -> str:
    return hashlib.sha256(canonical_row(row).encode("utf-8")).hexdigest()


def export_anchor(row: dict[str, Any], organization: str) -> tuple[int, str] | None:
    """Return the completeness-anchor identity carried by one verified row."""
    if (
        row["command_id"] is None
        and row["action"] == "anchor_export"
        and row["outcome"] == "anchored"
        and row["actor_role"] == "sentinel_audit_exporter"
        and row["detail"]
        == {"anchor_version": 1, "target_organization_id": organization}
    ):
        return row["sequence"], row["row_hash"]
    return None


def verify_page(page: dict[str, Any], label: str) -> list[dict[str, Any]]:
    if set(page) != PAGE_KEYS:
        _fail(f"{label}: page keys are not exactly the export contract")
    if page["export_version"] != 1:
        _fail(f"{label}: unsupported export version")
    if page["hash_domain"] != DOMAIN:
        _fail(f"{label}: wrong hash domain")
    if not _uuid(page["organization_id"]):
        _fail(f"{label}: bad organization id")
    if not _integer(page["after_sequence"]) or page["after_sequence"] < 0:
        _fail(f"{label}: bad export cursor")
    if not _integer(page["limit"]) or not 1 <= page["limit"] <= 100:
        _fail(f"{label}: bad export limit")
    if type(page["has_more"]) is not bool:
        _fail(f"{label}: has_more is not a boolean")
    rows = page["rows"]
    if not isinstance(rows, list) or len(rows) > page["limit"]:
        _fail(f"{label}: rows are not a list within the export limit")
    expected_next = page["after_sequence"]
    checked = []
    seen = set()
    for index, row in enumerate(rows):
        where = f"{label} row {index}"
        if not isinstance(row, dict) or set(row) != ROW_KEYS:
            _fail(f"{where}: row keys are not exactly the export contract")
        if not _integer(row["sequence"]) or row["sequence"] <= page["after_sequence"]:
            _fail(f"{where}: sequence does not advance the export cursor")
        if row["sequence"] in seen or row["sequence"] <= expected_next:
            _fail(f"{where}: rows are not strictly ordered by sequence")
        seen.add(row["sequence"])
        expected_next = row["sequence"]
        if not _uuid(row["id"]):
            _fail(f"{where}: bad row id")
        if row["organization_id"] != page["organization_id"]:
            _fail(f"{where}: row organization differs from its page")
        if row["command_id"] is not None and not _uuid(row["command_id"]):
            _fail(f"{where}: bad command id")
        for key in ("action", "outcome"):
            if not isinstance(row[key], str) or not row[key]:
                _fail(f"{where}: empty {key}")
        if not isinstance(row["actor_role"], str) or ACTOR_RE.fullmatch(row["actor_role"]) is None:
            _fail(f"{where}: bad actor role")
        if not isinstance(row["detail"], dict) or not isinstance(row["detail_text"], str):
            _fail(f"{where}: detail evidence is absent")
        try:
            detail_text = json.loads(row["detail_text"], parse_constant=_reject_json_constant)
        except (json.JSONDecodeError, ValueError) as error:
            _fail(f"{where}: detail_text is not JSON: {error}")
        if detail_text != row["detail"]:
            _fail(f"{where}: detail_text does not decode to detail")
        if not _integer(row["created_at_epoch_microseconds"]):
            _fail(f"{where}: creation timestamp is not integer microseconds")
        if row["previous_hash"] is not None and not _hash(row["previous_hash"]):
            _fail(f"{where}: bad previous hash")
        if not _hash(row["row_hash"]):
            _fail(f"{where}: bad row hash")
        if row_digest(row) != row["row_hash"]:
            _fail(f"{where}: row hash does not reproduce independently")
        checked.append(row)
    if page["next_after_sequence"] != expected_next:
        _fail(f"{label}: next cursor is not the exported sequence")
    return checked


def verify_pages(pages: list[dict[str, Any]], *, allow_middle: bool = False) -> tuple[str, int, str | None]:
    if not pages:
        _fail("no export pages supplied")
    organization = pages[0].get("organization_id")
    rows_seen = 0
    previous_hash = None
    have_link = False
    terminal_hash = None
    expected_cursor = None
    first_row = True
    for page_index, page in enumerate(pages):
        label = f"page {page_index + 1}"
        rows = verify_page(page, label)
        if page["organization_id"] != organization:
            _fail(f"{label}: organization changes between pages")
        if expected_cursor is not None and page["after_sequence"] != expected_cursor:
            _fail(f"{label}: export cursor is not continuous with the prior page")
        if page_index == 0:
            if not allow_middle and page["after_sequence"] != 0:
                _fail(
                    "page 1: verification is not from the chain genesis "
                    "(use --allow-middle for a partial export)"
                )
        for row in rows:
            if first_row:
                if not allow_middle and page["after_sequence"] == 0 and row["previous_hash"] is not None:
                    _fail(f"{label}: a genesis export starts with a non-null previous hash")
                first_row = False
            if have_link and row["previous_hash"] != previous_hash:
                _fail(f"{label}: hash chain link is broken at sequence {row['sequence']}")
            previous_hash = row["row_hash"]
            have_link = True
            rows_seen += 1
        terminal_hash = previous_hash
        expected_cursor = page["next_after_sequence"]
    return organization, rows_seen, terminal_hash


def load_json(path: Path) -> Any:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as error:
        _fail(f"{path}: cannot read export JSON: {error}")


def load_page(path: Path) -> dict[str, Any]:
    value = load_json(path)
    if not isinstance(value, dict):
        _fail(f"{path}: export is not a JSON object")
    return value


def load_product_export(path: Path) -> list[dict[str, Any]]:
    """Load the product's one-file export: a JSON array of exact pages."""
    value = load_json(path)
    if not isinstance(value, list) or not value:
        _fail(f"{path}: product export is not a non-empty page array")
    if not all(isinstance(page, dict) for page in value):
        _fail(f"{path}: product export contains a non-object page")
    return value


def main(argv: list[str]) -> int:
    args = argv[1:]
    allow_middle = False
    if args[:1] == ["--allow-middle"]:
        allow_middle = True
        args = args[1:]
    if not args:
        print(
            "usage: sentinel_audit_verify.py [--allow-middle] EXPORT_PAGE.json [NEXT_PAGE.json ...]",
            file=sys.stderr,
        )
        return 2
    try:
        if len(args) == 1:
            one = load_json(Path(args[0]))
            pages = load_product_export(Path(args[0])) if isinstance(one, list) else [load_page(Path(args[0]))]
        else:
            pages = [load_page(Path(arg)) for arg in args]
        organization, rows, terminal = verify_pages(pages, allow_middle=allow_middle)
    except AuditVerificationError as error:
        print(f"sentinel audit verification failed: {error}", file=sys.stderr)
        return 1
    completeness = "partial chain" if allow_middle else "genesis chain"
    print(
        "sentinel audit verification: "
        f"{rows} row(s) verified for {organization}; {completeness}; terminal hash {terminal or 'none'}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
