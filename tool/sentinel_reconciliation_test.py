"""ADR-0037 test-only durable reconciliation model; no device execution."""
import sqlite3
from contextlib import closing
import tempfile
import unittest
from pathlib import Path

SCHEMA = """
CREATE TABLE policy(tenant TEXT, asset TEXT, enrollment TEXT, version INTEGER,
  desired TEXT, PRIMARY KEY(tenant,asset));
CREATE TABLE runs(tenant TEXT, command TEXT, asset TEXT, enrollment TEXT,
  version INTEGER, desired TEXT, started INTEGER, state TEXT,
  PRIMARY KEY(tenant,command));
CREATE UNIQUE INDEX unresolved_asset ON runs(tenant,asset)
  WHERE state IN ('applying','awaiting_evidence','unknown','recovery_required');
CREATE TABLE evidence(tenant TEXT, asset TEXT, enrollment TEXT, version INTEGER,
  sequence INTEGER, observed INTEGER, actual TEXT,
  PRIMARY KEY(tenant,asset,enrollment,version,sequence));
CREATE TABLE audit(id INTEGER PRIMARY KEY, tenant TEXT, command TEXT, state TEXT);
"""


def connect(path):
    return sqlite3.connect(path, timeout=10)


def start_fixture(path, command, now=100):
    # Represents an already admitted synthetic operation, not an admission API.
    with closing(connect(path)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        try:
            db.execute("""INSERT INTO runs SELECT tenant,?,asset,enrollment,
                version,desired,?,'applying' FROM policy WHERE tenant='t' AND asset='a'""",
                       (command, now))
        except sqlite3.IntegrityError:
            return False
        db.execute("INSERT INTO audit(tenant,command,state) VALUES('t',?,'applying')", (command,))
        return True


def record_receipt(path, tenant, command):
    # A receipt is a report, not independently observed protection.
    with closing(connect(path)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        changed = db.execute("""UPDATE runs SET state='awaiting_evidence'
            WHERE tenant=? AND command=? AND state='applying'""", (tenant, command)).rowcount
        if changed:
            db.execute('INSERT INTO audit(tenant,command,state) VALUES(?,?,?)',
                       (tenant, command, 'awaiting_evidence'))
        return bool(changed)


def reconcile_timeout(path, tenant, now, limit=30):
    with closing(connect(path)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        rows = db.execute("""SELECT command FROM runs WHERE tenant=?
            AND state IN ('applying','awaiting_evidence') AND started<=?""",
                          (tenant, now-limit)).fetchall()
        for (command,) in rows:
            db.execute("UPDATE runs SET state='unknown' WHERE tenant=? AND command=?", (tenant, command))
            db.execute('INSERT INTO audit(tenant,command,state) VALUES(?,?,?)', (tenant, command, 'unknown'))
        return len(rows)


def observe(path, tenant, asset, enrollment, version, sequence, observed, actual, now,
            *, independent_fixture=False):
    """Store a synthetic independent observation; refuse stale or misbound facts."""
    if not independent_fixture or not (0 < sequence and now-60 <= observed <= now):
        return 'refused'
    with closing(connect(path)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        policy = db.execute('SELECT enrollment,version,desired FROM policy WHERE tenant=? AND asset=?',
                            (tenant,asset)).fetchone()
        if not policy or policy[:2] != (enrollment,version):
            return 'refused'
        previous = db.execute('''SELECT sequence,observed FROM evidence WHERE tenant=? AND asset=?
            AND enrollment=? AND version=? ORDER BY sequence DESC LIMIT 1''',
                              (tenant,asset,enrollment,version)).fetchone()
        if previous and (sequence <= previous[0] or observed <= previous[1]):
            return 'refused'
        db.execute('INSERT INTO evidence VALUES(?,?,?,?,?,?,?)',
                   (tenant,asset,enrollment,version,sequence,observed,actual))
        # Evidence must postdate the start and match the exact target and policy.
        # An older unresolved run is deliberately not closed by a new policy.
        row = db.execute('''SELECT command,desired FROM runs WHERE tenant=? AND asset=?
            AND enrollment=? AND version=? AND started<?
            AND state IN ('awaiting_evidence','unknown')''',
                         (tenant,asset,enrollment,version,observed)).fetchone()
        if row:
            command, desired = row
            state = 'verified' if actual == desired == policy[2] else 'recovery_required'
            db.execute('UPDATE runs SET state=? WHERE tenant=? AND command=?', (state,tenant,command))
            db.execute('INSERT INTO audit(tenant,command,state) VALUES(?,?,?)', (tenant,command,state))
        return 'observed'


def posture(path, tenant, asset, now):
    with closing(connect(path)) as db, db:
        row = db.execute('''SELECT p.desired,e.actual,e.observed FROM policy p
            JOIN evidence e ON (p.tenant,p.asset,p.enrollment,p.version)=
            (e.tenant,e.asset,e.enrollment,e.version)
            WHERE p.tenant=? AND p.asset=? ORDER BY e.sequence DESC LIMIT 1''', (tenant,asset)).fetchone()
        if not row or not now-60 <= row[2] <= now:
            return 'unknown'
        return 'matches' if row[0] == row[1] else 'drift'


class ReconciliationTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name)/'fixture.sqlite'
        with closing(connect(self.path)) as db, db:
            db.executescript(SCHEMA)
            db.execute("INSERT INTO policy VALUES('t','a','d',1,'protected')")

    def state(self):
        with closing(connect(self.path)) as db, db:
            return db.execute("SELECT state FROM runs WHERE command='c'").fetchone()[0]

    def evidence(self, seq=1, at=110, actual='protected', **changes):
        args = dict(tenant='t',asset='a',enrollment='d',version=1,sequence=seq,
                    observed=at,actual=actual,now=at,independent_fixture=True)
        return observe(self.path, **(args | changes))

    def test_receipt_is_not_verification(self):
        self.assertTrue(start_fixture(self.path,'c'))
        self.assertTrue(record_receipt(self.path,'t','c'))
        self.assertEqual(self.state(),'awaiting_evidence')
        self.assertFalse(record_receipt(self.path,'t','c'))
        self.assertEqual(self.evidence(),'observed')
        self.assertEqual(self.state(),'verified')

    def test_restart_timeout_unknown_blocks_retry(self):
        self.assertTrue(start_fixture(self.path,'c'))
        self.assertEqual(reconcile_timeout(self.path,'t',130),1)
        self.assertEqual(self.state(),'unknown')
        self.assertFalse(start_fixture(self.path,'second',131))
        self.assertEqual(self.evidence(at=132),'observed')
        self.assertEqual(self.state(),'verified')
        self.assertTrue(start_fixture(self.path,'second',133))

    def test_mismatch_requires_recovery_not_reapplication(self):
        start_fixture(self.path,'c')
        record_receipt(self.path,'t','c')
        self.evidence(actual='unprotected')
        self.assertEqual(self.state(),'recovery_required')
        self.assertFalse(start_fixture(self.path,'second'))
        self.assertEqual(posture(self.path,'t','a',110),'drift')

    def test_scope_and_independent_source(self):
        start_fixture(self.path,'c')
        record_receipt(self.path,'t','c')
        for change in ({'tenant':'other'},{'asset':'other'},{'enrollment':'new'},
                       {'version':2},{'independent_fixture':False}):
            self.assertEqual(self.evidence(**change),'refused')
        self.assertEqual(self.state(),'awaiting_evidence')

    def test_stale_future_and_out_of_order_evidence(self):
        start_fixture(self.path,'c')
        record_receipt(self.path,'t','c')
        self.assertEqual(self.evidence(at=100),'observed')
        self.assertEqual(self.state(),'awaiting_evidence')
        self.assertEqual(self.evidence(seq=2,at=110,now=109),'refused')
        self.assertEqual(self.evidence(seq=2,at=110,now=171),'refused')
        self.assertEqual(self.evidence(seq=2,at=110),'observed')
        self.assertEqual(self.evidence(seq=1,at=111),'refused')
        self.assertEqual(self.evidence(seq=3,at=109),'refused')
        self.assertEqual(self.state(),'verified')

    def test_drift_and_stale_coverage(self):
        self.evidence()
        self.assertEqual(posture(self.path,'t','a',110),'matches')
        self.evidence(seq=2,at=120,actual='unprotected')
        self.assertEqual(posture(self.path,'t','a',120),'drift')
        self.assertEqual(posture(self.path,'t','a',181),'unknown')

    def test_new_policy_does_not_close_old_run(self):
        start_fixture(self.path,'c')
        reconcile_timeout(self.path,'t',130)
        with closing(connect(self.path)) as db, db:
            db.execute('UPDATE policy SET version=2')
        self.assertEqual(self.evidence(at=131),'refused')
        self.assertEqual(self.evidence(at=131,version=2),'observed')
        self.assertEqual(self.state(),'unknown')
        self.assertFalse(start_fixture(self.path,'second',132))

    def test_audit_failure_rolls_back_evidence_and_transition(self):
        start_fixture(self.path,'c')
        record_receipt(self.path,'t','c')
        with closing(connect(self.path)) as db, db:
            db.execute("CREATE TRIGGER fail_audit BEFORE INSERT ON audit BEGIN SELECT RAISE(ABORT,'fixture'); END")
        with self.assertRaises(sqlite3.IntegrityError):
            self.evidence()
        self.assertEqual(self.state(),'awaiting_evidence')
        self.assertEqual(posture(self.path,'t','a',110),'unknown')


if __name__ == '__main__':
    unittest.main(verbosity=2)
