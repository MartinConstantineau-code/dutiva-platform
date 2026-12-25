import hashlib
import json
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import sentinel_audit_archive as archive
from sentinel_audit_verify import canonical_row, verify_pages


ORG = "00000000-0000-0000-0000-0000000000a1"
SECRET = "synthetic-internal-secret"


def make_row(sequence, previous_hash, *, detail_text=None):
    detail = {"ordinal": sequence}
    if detail_text is None:
        detail_text = json.dumps(detail, separators=(", ", ": "))
    row = {
        "sequence": sequence,
        "id": f"00000000-0000-0000-0000-{sequence:012d}",
        "organization_id": ORG,
        "command_id": None,
        "action": "recheck_execution",
        "outcome": "ready",
        "actor_role": "sentinel_dispatcher",
        "detail": detail,
        "detail_text": detail_text,
        "created_at_epoch_microseconds": 1_700_000_000_000_000 + sequence,
        "previous_hash": previous_hash,
        "row_hash": "",
    }
    row["row_hash"] = hashlib.sha256(canonical_row(row).encode("utf-8")).hexdigest()
    return row


def make_anchor_row(sequence, previous_hash):
    detail = {"anchor_version": 1, "target_organization_id": ORG}
    row = {
        "sequence": sequence,
        "id": f"00000000-0000-0000-0000-{sequence:012d}",
        "organization_id": ORG,
        "command_id": None,
        "action": "anchor_export",
        "outcome": "anchored",
        "actor_role": "sentinel_audit_exporter",
        "detail": detail,
        "detail_text": json.dumps(detail, separators=(", ", ": ")),
        "created_at_epoch_microseconds": 1_700_000_000_000_000 + sequence,
        "previous_hash": previous_hash,
        "row_hash": "",
    }
    row["row_hash"] = hashlib.sha256(canonical_row(row).encode("utf-8")).hexdigest()
    return row


def is_anchor(row):
    return row["action"] == "anchor_export"


def make_rows(count, *, bad_link=False):
    rows = []
    previous = None
    for sequence in range(1, count + 1):
        row = make_row(sequence, previous)
        if bad_link and sequence == 2:
            row["previous_hash"] = "0" * 64
            row["row_hash"] = hashlib.sha256(canonical_row(row).encode("utf-8")).hexdigest()
        rows.append(row)
        previous = row["row_hash"]
    return rows


def page_object(rows, after, limit):
    selected = [row for row in rows if row["sequence"] > after][:limit]
    next_cursor = selected[-1]["sequence"] if selected else after
    has_more = any(row["sequence"] > next_cursor for row in rows)
    return {
        "export_version": 1,
        "hash_domain": "DUTIVA-SENTINEL-MANAGED-AUDIT-V1",
        "organization_id": ORG,
        "after_sequence": after,
        "limit": limit,
        "next_after_sequence": next_cursor,
        "has_more": has_more,
        "rows": selected,
    }


def page_bytes(rows, after, limit):
    return json.dumps(page_object(rows, after, limit), separators=(",", ":")).encode()


class ExportHandler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("content-length", "0"))
        try:
            body = json.loads(self.rfile.read(length).decode())
        except Exception:
            body = {}
        self.server.requests.append(body)
        if getattr(self.server, "redirect", False):
            self.send_response(302)
            self.send_header("location", "https://example.com/export")
            self.end_headers()
            return
        if self.headers.get("x-sentinel-audit-export-secret") != SECRET:
            self.send_response(403)
            self.send_header("content-type", "application/json")
            self.end_headers()
            self.wfile.write(b'{"error":"forbidden"}')
            return
        if body.get("anchor") is True and getattr(self.server, "auto_anchor", True):
            rows = self.server.rows
            if not rows or not is_anchor(rows[-1]):
                rows.append(make_anchor_row(len(rows) + 1, rows[-1]["row_hash"] if rows else None))
        after = body.get("after_sequence", 0)
        limit = body.get("limit", 100)
        raw = page_bytes(self.server.rows, after, limit)
        if self.server.replace_first_page is not None and after == 0:
            raw = self.server.replace_first_page
        self.send_response(200)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)


class ExportServer:
    def __init__(self, rows, *, auto_anchor=True):
        self.rows = rows
        self.auto_anchor = auto_anchor
        self.requests = []
        self.replace_first_page = None
        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), ExportHandler)
        self.httpd.rows = self.rows
        self.httpd.auto_anchor = auto_anchor
        self.httpd.requests = self.requests
        self.httpd.replace_first_page = None
        self.thread = threading.Thread(target=self.httpd.serve_forever, daemon=True)
        self.thread.start()
        self.url = f"http://127.0.0.1:{self.httpd.server_port}/"

    def close(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        self.thread.join(timeout=5)


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)

    def run_archive(self, server, *, limit=100, max_pages=1000):
        return archive.archive_once(
            endpoint_url=server.url,
            secret=SECRET,
            root=self.root,
            organization=ORG,
            limit=limit,
            max_pages=max_pages,
        )

    def archived_page_bytes(self):
        pages = sorted((self.root / ORG / "pages").glob("*.json"))
        return [path.read_bytes() for path in pages]

    def test_archives_pages_atomically_and_resumes_later_rows(self):
        rows = make_rows(4)
        server = ExportServer(rows)
        self.addCleanup(server.close)
        first = self.run_archive(server, limit=2)
        self.assertEqual(first["next_after_sequence"], 5)
        self.assertEqual(first["pages_written"], 3)
        self.assertEqual(first["rows_written"], 5)
        self.assertTrue(first["server_reported_end"])
        self.assertTrue(first["completeness_anchored"])
        self.assertEqual(first["completeness_anchor_sequence"], 5)
        self.assertEqual(first["completeness_anchor_hash"], rows[-1]["row_hash"])
        self.assertEqual(len(self.archived_page_bytes()), 3)
        self.assertTrue(server.requests[0]["anchor"])
        self.assertFalse(server.requests[1]["anchor"])

        rows.append(make_row(len(rows) + 1, rows[-1]["row_hash"]))
        server.rows[:] = rows
        second = self.run_archive(server, limit=2)
        self.assertEqual(second["next_after_sequence"], 7)
        self.assertEqual(second["pages_written"], 1)
        self.assertEqual(second["rows_written"], 2)
        self.assertEqual(second["completeness_anchor_sequence"], 7)

        before = self.archived_page_bytes()
        third = self.run_archive(server, limit=2)
        self.assertEqual(third["next_after_sequence"], 7)
        self.assertEqual(third["pages_written"], 0)
        self.assertEqual(third["rows_written"], 0)
        self.assertEqual(self.archived_page_bytes(), before)

        pages = [json.loads(raw) for raw in self.archived_page_bytes()]
        organization, rows_verified, terminal = verify_pages(pages)
        self.assertEqual(organization, ORG)
        self.assertEqual(rows_verified, 7)
        self.assertEqual(terminal, rows[-1]["row_hash"])
        for path in (self.root / ORG / "pages").glob("*.json"):
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        self.assertEqual((self.root / ORG / "state.json").stat().st_mode & 0o777, 0o600)

    def test_adopts_a_verified_page_written_before_a_crash(self):
        rows = make_rows(2)
        raw = page_bytes(rows, 0, 2)
        page = json.loads(raw)
        self.assertTrue(archive.write_durable_page(self.root, ORG, page, raw))
        interrupted = self.root / ORG / "pages" / ".interrupted-write"
        interrupted.write_bytes(b'{"partial":')
        self.assertFalse((self.root / ORG / "state.json").exists())

        server = ExportServer(rows)
        self.addCleanup(server.close)
        result = self.run_archive(server, limit=2)
        self.assertEqual(result["pages_adopted"], 1)
        self.assertEqual(result["pages_written"], 1)
        self.assertEqual(result["next_after_sequence"], 3)
        self.assertEqual(result["completeness_anchor_sequence"], 3)
        self.assertFalse(interrupted.exists())
        state = json.loads((self.root / ORG / "state.json").read_text())
        self.assertEqual(state["terminal_hash"], rows[-1]["row_hash"])

    def test_independent_hash_tampering_fails_before_writing(self):
        rows = make_rows(1)
        row = dict(rows[0])
        row["detail_text"] = row["detail_text"].replace(": ", ":  ", 1)
        raw_page = page_bytes([row], 0, 10)
        server = ExportServer([])
        self.addCleanup(server.close)
        server.replace_first_page = raw_page
        server.httpd.replace_first_page = raw_page
        with self.assertRaisesRegex(archive.ArchiveError, "does not reproduce independently"):
            self.run_archive(server, limit=10)
        self.assertFalse((self.root / ORG / "state.json").exists())
        self.assertFalse((self.root / ORG / "pages").exists())

    def test_broken_middle_chain_fails_before_writing(self):
        rows = make_rows(1)
        server = ExportServer(rows)
        self.addCleanup(server.close)
        self.run_archive(server, limit=10)

        bad_rows = make_rows(2, bad_link=True)
        bad_rows[0] = rows[0]
        server.rows[:] = bad_rows
        before = self.archived_page_bytes()
        with self.assertRaisesRegex(archive.ArchiveError, "does not continue"):
            self.run_archive(server, limit=10)
        self.assertEqual(self.archived_page_bytes(), before)
        state = json.loads((self.root / ORG / "state.json").read_text())
        self.assertEqual(state["next_after_sequence"], 2)

    def test_refusals_and_transport_rules_fail_closed(self):
        with self.assertRaisesRegex(archive.ArchiveError, "HTTPS"):
            archive.validate_endpoint_url("http://example.com/export")
        with self.assertRaisesRegex(archive.ArchiveError, "credentials"):
            archive.validate_endpoint_url("https://user@example.com/export")
        with self.assertRaisesRegex(archive.ArchiveError, "HTTPS"):
            archive.validate_endpoint_url("https://:443/export")
        with self.assertRaisesRegex(archive.ArchiveError, "secret environment"):
            archive.archive_once(
                endpoint_url="https://example.com/export",
                secret="",
                root=self.root,
                organization=ORG,
            )

        server = ExportServer(make_rows(1))
        self.addCleanup(server.close)
        with self.assertRaisesRegex(archive.ArchiveError, "403"):
            archive.archive_once(
                endpoint_url=server.url,
                secret="wrong",
                root=self.root,
                organization=ORG,
            )
        self.assertFalse((self.root / ORG / "state.json").exists())

        server.httpd.redirect = True
        with self.assertRaisesRegex(archive.ArchiveError, "302"):
            archive.archive_once(
                endpoint_url=server.url,
                secret=SECRET,
                root=self.root,
                organization=ORG,
            )
        self.assertFalse((self.root / ORG / "state.json").exists())

    def test_page_budget_is_fail_closed_but_resumable(self):
        server = ExportServer(make_rows(3))
        self.addCleanup(server.close)
        with self.assertRaisesRegex(archive.ArchiveError, "maximum page count"):
            self.run_archive(server, limit=1, max_pages=1)
        state = json.loads((self.root / ORG / "state.json").read_text())
        self.assertEqual(state["next_after_sequence"], 1)
        result = self.run_archive(server, limit=1, max_pages=10)
        self.assertEqual(result["next_after_sequence"], 4)
        self.assertEqual(result["completeness_anchor_sequence"], 4)
        self.assertEqual(len(self.archived_page_bytes()), 4)

    def test_completion_without_a_verified_anchor_fails_closed(self):
        server = ExportServer(make_rows(1), auto_anchor=False)
        self.addCleanup(server.close)
        with self.assertRaisesRegex(archive.ArchiveError, "current verified completeness anchor"):
            self.run_archive(server, limit=10)
        state = json.loads((self.root / ORG / "state.json").read_text())
        self.assertEqual(state["next_after_sequence"], 1)
        self.assertIsNone(state["completeness_anchor_sequence"])

        server.httpd.auto_anchor = True
        recovered = self.run_archive(server, limit=10)
        self.assertEqual(recovered["next_after_sequence"], 2)
        self.assertEqual(recovered["completeness_anchor_sequence"], 2)
        self.assertTrue(recovered["completeness_anchored"])

    def test_stale_anchor_does_not_cover_new_tail_rows(self):
        rows = make_rows(1)
        server = ExportServer(rows)
        self.addCleanup(server.close)
        first = self.run_archive(server, limit=10)
        self.assertEqual(first["completeness_anchor_sequence"], 2)

        rows.append(make_row(len(rows) + 1, rows[-1]["row_hash"]))
        server.httpd.auto_anchor = False
        with self.assertRaisesRegex(archive.ArchiveError, "current verified completeness anchor"):
            self.run_archive(server, limit=10)
        state = json.loads((self.root / ORG / "state.json").read_text())
        self.assertEqual(state["next_after_sequence"], 3)
        self.assertEqual(state["completeness_anchor_sequence"], 2)

        server.httpd.auto_anchor = True
        recovered = self.run_archive(server, limit=10)
        self.assertEqual(recovered["next_after_sequence"], 4)
        self.assertEqual(recovered["completeness_anchor_sequence"], 4)
        self.assertEqual(recovered["terminal_hash"], rows[-1]["row_hash"])

    def test_version_one_state_recovers_anchor_metadata_from_durable_pages(self):
        server = ExportServer(make_rows(1))
        self.addCleanup(server.close)
        first = self.run_archive(server, limit=10)
        self.assertEqual(first["completeness_anchor_sequence"], 2)
        state_path = self.root / ORG / "state.json"
        state = json.loads(state_path.read_text())
        v1 = {
            "state_version": 1,
            "organization_id": state["organization_id"],
            "next_after_sequence": state["next_after_sequence"],
            "terminal_hash": state["terminal_hash"],
            "rows_archived": state["rows_archived"],
        }
        state_path.write_text(json.dumps(v1), encoding="utf-8")

        second = self.run_archive(server, limit=10)
        self.assertEqual(second["completeness_anchor_sequence"], 2)
        upgraded = json.loads(state_path.read_text())
        self.assertEqual(upgraded["state_version"], 2)
        self.assertEqual(upgraded["completeness_anchor_sequence"], 2)

    def test_overlapping_archiver_fails_closed(self):
        server = ExportServer(make_rows(1))
        self.addCleanup(server.close)
        with archive.archive_lock(self.root, ORG):
            with self.assertRaisesRegex(archive.ArchiveError, "already holds"):
                self.run_archive(server, limit=10)
        self.assertFalse((self.root / ORG / "state.json").exists())

    def test_partial_page_claiming_more_rows_fails_closed(self):
        rows = make_rows(1)
        page = page_object(rows, 0, 10)
        page["has_more"] = True
        raw_page = json.dumps(page, separators=(",", ":")).encode()
        server = ExportServer([])
        self.addCleanup(server.close)
        server.replace_first_page = raw_page
        server.httpd.replace_first_page = raw_page
        with self.assertRaisesRegex(archive.ArchiveError, "partial but claims more"):
            self.run_archive(server, limit=10)
        self.assertFalse((self.root / ORG / "state.json").exists())


if __name__ == "__main__":
    unittest.main()
