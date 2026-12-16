#!/usr/bin/env python3
"""Fetch and durably archive Sentinel audit-export pages.

This is a local evidence-preservation primitive only: it verifies every page
independently before writing it, makes crash recovery idempotent, and never
stores the endpoint secret. It is not a production scheduler, immutable object
store, retention/purge policy or proof that rows after the newest verified
completeness anchor can never exist. Production credentials, scheduling, immutable transport and
reviewed retention remain separate release work.
"""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import re
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request
from contextlib import contextmanager
from pathlib import Path
from typing import Any

from sentinel_audit_verify import AuditVerificationError, export_anchor, verify_page

MAX_RESPONSE_BYTES = 768 * 1024
UUID_RE = re.compile(
    r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-"
    r"[0-9a-f]{4}-[0-9a-f]{12}$"
)
PAGE_NAME_RE = re.compile(r"^(\d{20})-(\d{20})-([0-9a-f]{64})\.json$")
STATE_KEYS_V1 = {
    "state_version",
    "organization_id",
    "next_after_sequence",
    "terminal_hash",
    "rows_archived",
}
STATE_KEYS = STATE_KEYS_V1 | {
    "completeness_anchor_sequence",
    "completeness_anchor_hash",
}
HASH_RE = re.compile(r"^[0-9a-f]{64}$")


class ArchiveError(RuntimeError):
    pass


def _reject_json_constant(value: str) -> None:
    raise ValueError(f"non-standard JSON constant {value}")


def _integer(value: Any) -> bool:
    return type(value) is int


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):  # noqa: N802
        return None


_OPENER = urllib.request.build_opener(_NoRedirect)


def validate_endpoint_url(url: str) -> str:
    try:
        parsed = urllib.parse.urlsplit(url)
    except ValueError as error:
        raise ArchiveError("endpoint URL is malformed") from error
    try:
        parsed.port
    except ValueError as error:
        raise ArchiveError("endpoint URL port is malformed") from error
    host = parsed.hostname or ""
    loopback = host == "localhost" or host.endswith(".localhost") or host in {
        "127.0.0.1",
        "::1",
    }
    if parsed.username is not None or parsed.password is not None:
        raise ArchiveError("endpoint URL must not carry credentials")
    if parsed.query or parsed.fragment:
        raise ArchiveError("endpoint URL must not carry a query or fragment")
    if parsed.scheme == "https" and host:
        return url
    if parsed.scheme == "http" and loopback and host:
        return url
    raise ArchiveError("endpoint URL must use verified HTTPS (loopback HTTP is test-only)")


def parse_export_bytes(raw: bytes) -> dict[str, Any]:
    if len(raw) > MAX_RESPONSE_BYTES:
        raise ArchiveError("export page exceeds the bounded response size")
    try:
        page = json.loads(raw.decode("utf-8"), parse_constant=_reject_json_constant)
    except (UnicodeDecodeError, json.JSONDecodeError, ValueError) as error:
        raise ArchiveError("export page is not bounded strict JSON") from error
    if not isinstance(page, dict):
        raise ArchiveError("export page is not a JSON object")
    return page


def validate_page_continuity(
    page: dict[str, Any],
    *,
    organization: str,
    after: int,
    limit: int | None,
    terminal_hash: str | None,
) -> str | None:
    try:
        verify_page(page, "export page")
    except AuditVerificationError as error:
        raise ArchiveError(str(error)) from error
    if page["organization_id"] != organization:
        raise ArchiveError("export page organization differs from the request")
    if page["after_sequence"] != after or (limit is not None and page["limit"] != limit):
        raise ArchiveError("export page cursor or limit differs from the request")
    rows = page["rows"]
    if len(rows) < page["limit"] and page["has_more"]:
        raise ArchiveError("export page is partial but claims more rows")
    expected = terminal_hash
    for row in rows:
        if row["previous_hash"] != expected:
            raise ArchiveError(
                f"export page hash chain does not continue at sequence {row['sequence']}"
            )
        expected = row["row_hash"]
    return expected


def apply_export_anchor(
    state: dict[str, Any], rows: list[dict[str, Any]], organization: str
) -> dict[str, Any]:
    for row in rows:
        anchor = export_anchor(row, organization)
        if anchor is not None:
            state = {
                **state,
                "completeness_anchor_sequence": anchor[0],
                "completeness_anchor_hash": anchor[1],
            }
    return state


def _fsync_directory(path: Path) -> None:
    descriptor = os.open(path, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.fsync(descriptor)
    finally:
        os.close(descriptor)


@contextmanager
def archive_lock(root: Path, organization: str):
    directory = root / organization
    directory.mkdir(parents=True, exist_ok=True)
    os.chmod(directory, 0o700)
    descriptor = os.open(directory / "archive.lock", os.O_CREAT | os.O_RDWR, 0o600)
    try:
        try:
            fcntl.flock(descriptor, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise ArchiveError(
                "another audit archiver already holds this organization's lock"
            ) from error
        try:
            yield
        finally:
            fcntl.flock(descriptor, fcntl.LOCK_UN)
    finally:
        os.close(descriptor)


def _write_bytes_atomic(path: Path, data: bytes, *, replace: bool) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    os.chmod(path.parent, 0o700)
    if path.parent.name == "pages":
        os.chmod(path.parent.parent, 0o700)
    descriptor, temporary_name = tempfile.mkstemp(prefix=f".{path.name}-", dir=path.parent)
    temporary = Path(temporary_name)
    try:
        with os.fdopen(descriptor, "wb") as output:
            output.write(data)
            output.flush()
            os.fsync(output.fileno())
        os.chmod(temporary, 0o600)
        if replace:
            os.replace(temporary, path)
        else:
            os.link(temporary, path)
            temporary.unlink()
        _fsync_directory(path.parent)
    except Exception:
        try:
            temporary.unlink()
        except FileNotFoundError:
            pass
        raise


def _write_state(path: Path, state: dict[str, Any]) -> None:
    data = json.dumps(state, sort_keys=True, separators=(",", ":")).encode("utf-8")
    _write_bytes_atomic(path, data, replace=True)


def _state_path(root: Path, organization: str) -> Path:
    return root / organization / "state.json"


def _initial_state(organization: str) -> dict[str, Any]:
    return {
        "state_version": 2,
        "organization_id": organization,
        "next_after_sequence": 0,
        "terminal_hash": None,
        "rows_archived": 0,
        "completeness_anchor_sequence": None,
        "completeness_anchor_hash": None,
    }


def recover_durable_anchor(
    root: Path, organization: str, state: dict[str, Any]
) -> dict[str, Any]:
    """Recover anchor metadata from exact verified pages after a v1 state upgrade."""
    best_sequence = 0
    best_hash = None
    for versions in scan_durable_pages(root, organization).values():
        for next_cursor, _digest, path in versions:
            if next_cursor > state["next_after_sequence"]:
                continue
            page = parse_export_bytes(path.read_bytes())
            try:
                verify_page(page, f"archive page {path.name}")
            except AuditVerificationError as error:
                raise ArchiveError(str(error)) from error
            if page["organization_id"] != organization:
                raise ArchiveError("archive page organization differs from its directory")
            for row in page["rows"]:
                anchor = export_anchor(row, organization)
                if anchor is not None and anchor[0] > best_sequence:
                    best_sequence, best_hash = anchor
    if best_hash is not None:
        state = {
            **state,
            "completeness_anchor_sequence": best_sequence,
            "completeness_anchor_hash": best_hash,
        }
    return state


def load_state(root: Path, organization: str) -> dict[str, Any]:
    path = _state_path(root, organization)
    if not path.exists():
        return _initial_state(organization)
    try:
        state = json.loads(path.read_text(encoding="utf-8"), parse_constant=_reject_json_constant)
    except (OSError, UnicodeDecodeError, json.JSONDecodeError, ValueError) as error:
        raise ArchiveError("archiver state is unreadable") from error
    if not isinstance(state, dict) or set(state) not in (STATE_KEYS_V1, STATE_KEYS):
        raise ArchiveError("archiver state does not have the exact contract keys")
    if state["state_version"] not in (1, 2) or state["organization_id"] != organization:
        raise ArchiveError("archiver state version or organization is wrong")
    if set(state) == STATE_KEYS and state["state_version"] != 2:
        raise ArchiveError("archiver state version or organization is wrong")
    if set(state) == STATE_KEYS_V1:
        if state["state_version"] != 1:
            raise ArchiveError("archiver state version or organization is wrong")
        state = {
            **state,
            "state_version": 2,
            "completeness_anchor_sequence": None,
            "completeness_anchor_hash": None,
        }
        state = recover_durable_anchor(root, organization, state)
    if not _integer(state["next_after_sequence"]) or state["next_after_sequence"] < 0:
        raise ArchiveError("archiver state cursor is malformed")
    if not _integer(state["rows_archived"]) or state["rows_archived"] < 0:
        raise ArchiveError("archiver state row count is malformed")
    terminal = state["terminal_hash"]
    if terminal is not None and (not isinstance(terminal, str) or not HASH_RE.fullmatch(terminal)):
        raise ArchiveError("archiver state terminal hash is malformed")
    if state["next_after_sequence"] == 0 and terminal is not None:
        raise ArchiveError("archiver genesis state cannot carry a terminal hash")
    if state["next_after_sequence"] != 0 and terminal is None:
        raise ArchiveError("archiver advanced state is missing its terminal hash")
    anchor_sequence = state["completeness_anchor_sequence"]
    anchor_hash = state["completeness_anchor_hash"]
    if anchor_sequence is None or anchor_hash is None:
        if anchor_sequence is not None or anchor_hash is not None:
            raise ArchiveError("archiver completeness anchor is partial")
    elif (
        not _integer(anchor_sequence)
        or not 1 <= anchor_sequence <= state["next_after_sequence"]
        or not isinstance(anchor_hash, str)
        or not HASH_RE.fullmatch(anchor_hash)
    ):
        raise ArchiveError("archiver completeness anchor is malformed")
    return state


def _page_path(root: Path, organization: str, after: int, next_cursor: int, digest: str) -> Path:
    name = f"{after:020d}-{next_cursor:020d}-{digest}.json"
    return root / organization / "pages" / name


def scan_durable_pages(
    root: Path,
    organization: str,
) -> dict[int, list[tuple[int, str, Path]]]:
    directory = root / organization / "pages"
    if not directory.exists():
        return {}
    if not directory.is_dir():
        raise ArchiveError("archive page path is not a directory")
    candidates: dict[int, list[tuple[int, str, Path]]] = {}
    for path in sorted(directory.iterdir()):
        if path.name.startswith("."):
            path.unlink()
            continue
        if path.is_symlink() or not path.is_file():
            raise ArchiveError(f"archive page entry is not a regular file: {path.name}")
        match = PAGE_NAME_RE.fullmatch(path.name)
        if match is None:
            raise ArchiveError(f"archive page filename is malformed: {path.name}")
        digest = hashlib.sha256()
        size = 0
        with path.open("rb") as evidence:
            while chunk := evidence.read(1024 * 1024):
                size += len(chunk)
                if size > MAX_RESPONSE_BYTES:
                    raise ArchiveError(f"archive page exceeds the bounded size: {path.name}")
                digest.update(chunk)
        if digest.hexdigest() != match.group(3):
            raise ArchiveError(f"archive page digest does not match its filename: {path.name}")
        after = int(match.group(1))
        next_cursor = int(match.group(2))
        candidates.setdefault(after, []).append((next_cursor, digest.hexdigest(), path))
    for versions in candidates.values():
        versions.sort(key=lambda item: (item[0], item[1]))
    return candidates


def adopt_durable_pages(
    root: Path,
    organization: str,
    state: dict[str, Any],
) -> tuple[dict[str, Any], int]:
    candidates = scan_durable_pages(root, organization)
    adopted = 0
    changed = False
    while True:
        cursor = state["next_after_sequence"]
        versions = candidates.get(cursor, [])
        if not versions:
            break
        next_cursor, digest, path = versions[0]
        raw = path.read_bytes()
        if len(raw) > MAX_RESPONSE_BYTES or hashlib.sha256(raw).hexdigest() != digest:
            raise ArchiveError(f"archive page changed while it was being adopted: {path.name}")
        page = parse_export_bytes(raw)
        terminal = validate_page_continuity(
            page,
            organization=organization,
            after=cursor,
            limit=None,
            terminal_hash=state["terminal_hash"],
        )
        if not page["rows"]:
            raise ArchiveError(f"empty archive page was durably written: {path.name}")
        if page["next_after_sequence"] != next_cursor:
            raise ArchiveError(f"archive page cursor does not match its filename: {path.name}")
        state = apply_export_anchor(state, page["rows"], organization)
        state = {
            **state,
            "next_after_sequence": page["next_after_sequence"],
            "terminal_hash": terminal,
            "rows_archived": state["rows_archived"] + len(page["rows"]),
        }
        adopted += 1
        changed = True
    if changed:
        _write_state(_state_path(root, organization), state)
    return state, adopted


def write_durable_page(
    root: Path,
    organization: str,
    page: dict[str, Any],
    raw: bytes,
) -> bool:
    digest = hashlib.sha256(raw).hexdigest()
    path = _page_path(
        root,
        organization,
        page["after_sequence"],
        page["next_after_sequence"],
        digest,
    )
    if path.exists():
        if path.read_bytes() != raw:
            raise ArchiveError("archive page digest collision or content mismatch")
        return False
    _write_bytes_atomic(path, raw, replace=False)
    return True


def fetch_export_page(
    url: str,
    secret: str,
    organization: str,
    after: int,
    limit: int,
    anchor: bool,
) -> bytes:
    body = json.dumps(
        {
            "organization_id": organization,
            "after_sequence": after,
            "limit": limit,
            "anchor": anchor,
        },
        separators=(",", ":"),
    ).encode("utf-8")
    request = urllib.request.Request(
        url,
        data=body,
        method="POST",
        headers={
            "Content-Type": "application/json",
            "x-sentinel-audit-export-secret": secret,
        },
    )
    try:
        with _OPENER.open(request, timeout=10) as response:
            if response.status != 200:
                raise ArchiveError(f"audit export endpoint answered status {response.status}")
            raw = response.read(MAX_RESPONSE_BYTES + 1)
    except urllib.error.HTTPError as error:
        status = error.code
        error.close()
        raise ArchiveError(f"audit export endpoint answered status {status}") from error
    except (urllib.error.URLError, TimeoutError, OSError) as error:
        raise ArchiveError("audit export endpoint is unavailable") from error
    if len(raw) > MAX_RESPONSE_BYTES:
        raise ArchiveError("export page exceeds the bounded response size")
    return raw


def archive_once(
    *,
    endpoint_url: str,
    secret: str,
    root: Path,
    organization: str,
    limit: int = 100,
    max_pages: int = 1000,
) -> dict[str, Any]:
    if not secret:
        raise ArchiveError("the audit-export secret environment variable is empty")
    if not UUID_RE.fullmatch(organization):
        raise ArchiveError("organization id is not a lowercase UUID")
    if type(limit) is not int or not 1 <= limit <= 100:
        raise ArchiveError("page limit is outside the export contract")
    if type(max_pages) is not int or max_pages < 1:
        raise ArchiveError("maximum page count must be a positive integer")
    endpoint_url = validate_endpoint_url(endpoint_url)
    with archive_lock(root, organization):
        return _archive_once_unlocked(
            endpoint_url=endpoint_url,
            secret=secret,
            root=root,
            organization=organization,
            limit=limit,
            max_pages=max_pages,
        )


def _archive_once_unlocked(
    *,
    endpoint_url: str,
    secret: str,
    root: Path,
    organization: str,
    limit: int,
    max_pages: int,
) -> dict[str, Any]:
    state = load_state(root, organization)
    state, adopted = adopt_durable_pages(root, organization, state)
    state_path = _state_path(root, organization)
    state_existed = state_path.exists()
    try:
        durable_state = json.loads(state_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        durable_state = None
    if state_existed and durable_state != state:
        _write_state(state_path, state)
    pages_fetched = 0
    pages_written = 0
    rows_written = 0
    server_reported_end = False
    run_start_cursor = state["next_after_sequence"]
    request_anchor = True

    for _ in range(max_pages):
        cursor = state["next_after_sequence"]
        raw = fetch_export_page(
            endpoint_url, secret, organization, cursor, limit, request_anchor
        )
        request_anchor = False
        pages_fetched += 1
        page = parse_export_bytes(raw)
        terminal = validate_page_continuity(
            page,
            organization=organization,
            after=cursor,
            limit=limit,
            terminal_hash=state["terminal_hash"],
        )
        rows = page["rows"]
        if not rows:
            server_reported_end = not page["has_more"]
            break
        state = apply_export_anchor(state, rows, organization)
        if write_durable_page(root, organization, page, raw):
            pages_written += 1
            rows_written += len(rows)
        state = {
            **state,
            "next_after_sequence": page["next_after_sequence"],
            "terminal_hash": terminal,
            "rows_archived": state["rows_archived"] + len(rows),
        }
        _write_state(_state_path(root, organization), state)
        if not page["has_more"]:
            server_reported_end = True
            break
    else:
        raise ArchiveError("maximum page count reached before the server-reported end")

    anchor_sequence = state["completeness_anchor_sequence"]
    anchor_is_current = anchor_sequence is not None and (
        anchor_sequence > run_start_cursor
        or (
            anchor_sequence == run_start_cursor
            and state["next_after_sequence"] == run_start_cursor
        )
    )
    if server_reported_end and not anchor_is_current:
        raise ArchiveError("export completed without a current verified completeness anchor")

    return {
        "organization_id": organization,
        "next_after_sequence": state["next_after_sequence"],
        "terminal_hash": state["terminal_hash"],
        "completeness_anchor_sequence": state["completeness_anchor_sequence"],
        "completeness_anchor_hash": state["completeness_anchor_hash"],
        "completeness_anchored": state["completeness_anchor_sequence"] is not None,
        "rows_archived_total": state["rows_archived"],
        "rows_written": rows_written,
        "pages_fetched": pages_fetched,
        "pages_written": pages_written,
        "pages_adopted": adopted,
        "server_reported_end": server_reported_end,
    }


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("endpoint_url", help="HTTPS audit-export endpoint URL")
    parser.add_argument("archive_dir", type=Path, help="local archive directory")
    parser.add_argument("organization_id", help="lowercase organization UUID")
    parser.add_argument("--limit", type=int, default=100, help="rows per page, 1..100")
    parser.add_argument("--max-pages", type=int, default=1000, help="fail-closed page budget")
    parser.add_argument(
        "--secret-env",
        default="SENTINEL_AUDIT_EXPORT_SECRET",
        help="environment variable carrying the internal export secret",
    )
    args = parser.parse_args(argv[1:])
    secret = os.environ.get(args.secret_env, "")
    try:
        result = archive_once(
            endpoint_url=args.endpoint_url,
            secret=secret,
            root=args.archive_dir,
            organization=args.organization_id,
            limit=args.limit,
            max_pages=args.max_pages,
        )
    except ArchiveError as error:
        print(f"sentinel audit archive: {error}", file=sys.stderr)
        return 1
    print("sentinel audit archive: " + json.dumps(result, sort_keys=True, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
