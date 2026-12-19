import copy
import json
from pathlib import Path
import tempfile
import unittest

import sentinel_audit_verify as verify


ORG = "11111111-aaaa-bbbb-cccc-111111111111"
COMMAND = "22222222-2222-2222-2222-222222222222"
ROW_ID = "33333333-3333-3333-3333-333333333333"


def make_row(sequence, previous_hash=None, *, detail_text='{"purpose": "test"}', epoch=1_700_000_000_000_000):
    row = {
        "sequence": sequence,
        "id": ROW_ID,
        "organization_id": ORG,
        "command_id": COMMAND,
        "action": "recheck_execution",
        "outcome": "ready",
        "actor_role": "sentinel_dispatcher",
        "detail": {"purpose": "test"},
        "detail_text": detail_text,
        "created_at_epoch_microseconds": epoch,
        "previous_hash": previous_hash,
        "row_hash": "",
    }
    row["row_hash"] = verify.row_digest(row)
    return row


def make_page(rows, *, after=0, limit=100, has_more=False):
    return {
        "export_version": 1,
        "hash_domain": verify.DOMAIN,
        "organization_id": ORG,
        "after_sequence": after,
        "limit": limit,
        "next_after_sequence": rows[-1]["sequence"] if rows else after,
        "has_more": has_more,
        "rows": rows,
    }


def chain(count):
    rows = []
    previous = None
    for sequence in range(1, count + 1):
        row = make_row(sequence, previous, epoch=1_700_000_000_000_000 + sequence)
        rows.append(row)
        previous = row["row_hash"]
    return rows


class AuditVerifyTests(unittest.TestCase):
    def test_genesis_chain_verifies(self):
        rows = chain(3)
        organization, count, terminal = verify.verify_pages([make_page(rows)])
        self.assertEqual(organization, ORG)
        self.assertEqual(count, 3)
        self.assertEqual(terminal, rows[-1]["row_hash"])

    def test_continuous_pages_verify(self):
        rows = chain(3)
        first = make_page(rows[:2], after=0, limit=2, has_more=True)
        second = make_page(rows[2:], after=2, limit=2, has_more=False)
        self.assertEqual(verify.verify_pages([first, second])[1], 3)

    def assert_bad(self, pages, text, *, allow_middle=False):
        with self.assertRaises(verify.AuditVerificationError) as failure:
            verify.verify_pages(pages, allow_middle=allow_middle)
        self.assertIn(text, str(failure.exception))

    def test_tampered_hash_fails(self):
        rows = chain(1)
        rows[0]["row_hash"] = "0" * 64
        self.assert_bad([make_page(rows)], "does not reproduce")

    def test_tampered_detail_fails_even_if_detail_object_matches(self):
        rows = chain(1)
        rows[0]["detail_text"] = '{"purpose":  "test"}'
        self.assert_bad([make_page(rows)], "does not reproduce")

    def test_detail_text_must_decode_to_detail(self):
        rows = chain(1)
        rows[0]["detail"] = {"purpose": "other"}
        self.assert_bad([make_page(rows)], "does not decode")

    def test_broken_link_fails(self):
        rows = chain(2)
        rows[1]["previous_hash"] = "0" * 64
        rows[1]["row_hash"] = verify.row_digest(rows[1])
        self.assert_bad([make_page(rows)], "hash chain link is broken")

    def test_page_gap_fails(self):
        rows = chain(3)
        first = make_page(rows[:1], limit=1, has_more=True)
        second = make_page(rows[2:], after=2, limit=2)
        self.assert_bad([first, second], "cursor is not continuous")

    def test_middle_export_is_refused_by_default(self):
        rows = chain(2)
        page = make_page(rows[1:], after=1)
        self.assert_bad([page], "chain genesis")
        self.assertEqual(verify.verify_pages([page], allow_middle=True)[1], 1)

    def test_genesis_row_cannot_have_previous_hash(self):
        rows = chain(1)
        rows[0]["previous_hash"] = "0" * 64
        rows[0]["row_hash"] = verify.row_digest(rows[0])
        self.assert_bad([make_page(rows)], "genesis export")

    def test_wrong_domain_fails(self):
        page = make_page(chain(1))
        page["hash_domain"] = "OTHER"
        self.assert_bad([copy.deepcopy(page)], "wrong hash domain")

    def test_out_of_order_rows_fail(self):
        rows = chain(2)
        page = make_page([rows[1], rows[0]])
        self.assert_bad([page], "strictly ordered")

    def test_row_organization_must_match_page(self):
        rows = chain(1)
        rows[0]["organization_id"] = "44444444-4444-4444-4444-444444444444"
        rows[0]["row_hash"] = verify.row_digest(rows[0])
        self.assert_bad([make_page(rows)], "organization differs")

    def test_uppercase_uuid_is_not_silently_canonicalized(self):
        rows = chain(1)
        rows[0]["organization_id"] = ORG.upper()
        rows[0]["row_hash"] = verify.row_digest(rows[0])
        self.assert_bad([make_page(rows)], "organization differs")

    def test_exact_null_command_preimage(self):
        rows = chain(1)
        rows[0]["command_id"] = None
        rows[0]["row_hash"] = verify.row_digest(rows[0])
        self.assertEqual(verify.verify_pages([make_page(rows)])[1], 1)

    def test_empty_first_page_still_checks_the_first_row_as_genesis(self):
        rows = chain(1)
        empty = make_page([], after=0, has_more=True)
        page = make_page(rows, after=0)
        self.assertEqual(verify.verify_pages([empty, page])[1], 1)
        bad_rows = chain(1)
        bad_rows[0]["previous_hash"] = "0" * 64
        bad_rows[0]["row_hash"] = verify.row_digest(bad_rows[0])
        self.assert_bad([empty, make_page(bad_rows, after=0)], "genesis export")

    def test_product_export_loads_one_page_array(self):
        rows = chain(2)
        pages = [make_page(rows[:1], limit=1, has_more=True), make_page(rows[1:], after=1)]
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "audit.json"
            path.write_text(json.dumps(pages), encoding="utf-8")
            loaded = verify.load_product_export(path)
        self.assertEqual(loaded, pages)
        self.assertEqual(verify.verify_pages(loaded)[1], 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
