"""Runs the device draft (device.sql) after the core's migration 1 and checks
each invariant constraint accepts what it should and refuses what it should.

    python docs/specs/memory/check_device.py

SQLite only: the store's SQLCipher is SQLite with encryption, so the schema
behaves the same. Exits non-zero on the first wrong answer.
"""

import pathlib
import re
import sqlite3
import sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[2]

# Migration 1, read from the core so this check follows it.
store = (ROOT / "core" / "dutiva-core" / "src" / "store.rs").read_text(encoding="utf-8")
migration_1 = re.search(r'const MIGRATIONS: &\[&str\] = &\[\s*// 1[^\n]*\n\s*"(.*?)",', store, re.S).group(1)
migration_2 = (HERE / "device.sql").read_text(encoding="utf-8")

db = sqlite3.connect(":memory:")
db.executescript(migration_1)
db.executescript(migration_2)

T = "2026-11-10T12:00:00Z"
BASE = dict(
    id="m1", domain="invest", kind="fact", subject_kind=None, subject_ref=None,
    text="Prefers dividend payers", source="member_entered", provenance="[]",
    scope="synced", assistant_consent_at=T, confirmed_at=T, review_at=None,
    expires_at=None, created_at=T, updated_at=T, deleted_at=None,
    embedding=None, embedding_model=None,
)
n = 0


def insert(**changes):
    global n
    n += 1
    row = {**BASE, **changes, "id": f"m{n}"}
    cols = ", ".join(row)
    db.execute(f"INSERT INTO memories ({cols}) VALUES ({', '.join('?' * len(row))})", list(row.values()))


def expect(ok, why, **changes):
    try:
        insert(**changes)
        accepted = True
    except sqlite3.IntegrityError:
        accepted = False
    if accepted != ok:
        print(f"FAIL: {why}: {'accepted' if accepted else 'refused'} {changes}")
        sys.exit(1)
    print(f"ok    {why}")


expect(True, "a member's memory, confirmed and consented")
expect(True, "a confirmed Tally memory", source="model_proposed")
expect(True, "a model draft: unconfirmed, no consent", source="model_proposed", confirmed_at=None, assistant_consent_at=None)
expect(True, "a device-only memory with no server clock", scope="device_only", updated_at=None)
expect(True, "a tombstone: no text, no kind", text=None, kind=None, deleted_at=T, confirmed_at=None, assistant_consent_at=None)
expect(True, "about one symbol", subject_kind="symbol", subject_ref="AAPL")

expect(False, "1: a live memory without text", text=None)
expect(False, "1: a tombstone that keeps its text", deleted_at=T)
expect(False, "1: blank text", text="   ")
expect(False, "1: text over 4,000 characters", text="x" * 4001)
expect(False, "a live memory without a kind", kind=None)
expect(False, "2: a member's memory that is not confirmed", confirmed_at=None, assistant_consent_at=None)
expect(False, "3/4: a draft the assistant may read", source="model_proposed", confirmed_at=None)
expect(False, "a subject kind without a reference", subject_kind="symbol")
expect(False, "a device-only memory with a server clock", scope="device_only")
expect(False, "an unknown kind", kind="secret")
expect(False, "an unknown source", source="member_confirmed")
expect(False, "an unknown scope", scope="shared_with_assistant")
expect(False, "provenance that is not an array", provenance='{"table": "x"}')
expect(False, "a tombstone that keeps an embedding",
       text=None, kind=None, deleted_at=T, confirmed_at=None, assistant_consent_at=None, embedding=b"\x00")

# The outbox.
db.execute("INSERT INTO memory_outbox (memory_id, op, payload, created_at) VALUES ('m1', 'patch', '{\"text\": \"x\"}', ?)", [T])
try:
    db.execute("INSERT INTO memory_outbox (memory_id, op, created_at) VALUES ('m1', 'rename', ?)", [T])
    print("FAIL: the outbox accepted an unknown op")
    sys.exit(1)
except sqlite3.IntegrityError:
    print("ok    the outbox refuses an unknown op")

# The context query uses its index.
plan = " ".join(r[3] for r in db.execute(
    "EXPLAIN QUERY PLAN SELECT id FROM memories WHERE deleted_at IS NULL AND confirmed_at IS NOT NULL "
    "AND assistant_consent_at IS NOT NULL ORDER BY updated_at DESC LIMIT 15"))
if "memories_context" not in plan:
    print(f"FAIL: the context query does not use memories_context: {plan}")
    sys.exit(1)
print("ok    the context query uses its index")
print(f"device.sql: all checks pass (SQLite {sqlite3.sqlite_version})")
