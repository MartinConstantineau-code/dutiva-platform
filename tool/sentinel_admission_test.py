"""ADR-0037 synthetic SQLite admission model; never a production executor."""
import concurrent.futures
import sqlite3
from contextlib import closing
import tempfile
import threading
import unittest
from pathlib import Path

SCHEMA = """
CREATE TABLE authority (
  tenant TEXT, actor TEXT, active INTEGER, PRIMARY KEY(tenant, actor));
CREATE TABLE enrollment (
  tenant TEXT, asset TEXT, device TEXT, key_id TEXT, active INTEGER,
  PRIMARY KEY(tenant, asset));
CREATE TABLE grants (
  tenant TEXT, id TEXT, actor TEXT, asset TEXT, device TEXT,
  capability TEXT, version INTEGER, expires INTEGER, active INTEGER,
  PRIMARY KEY(tenant, id));
CREATE TABLE approvals (
  tenant TEXT, id TEXT, command TEXT, grant_id TEXT, actor TEXT,
  asset TEXT, device TEXT, key_id TEXT, capability TEXT, version INTEGER,
  digest TEXT, expires INTEGER, active INTEGER, PRIMARY KEY(tenant, id));
CREATE TABLE admission (
  tenant TEXT, command TEXT, approval TEXT, asset TEXT, device TEXT,
  PRIMARY KEY(tenant, command), UNIQUE(tenant, approval));
CREATE TABLE audit (
  sequence INTEGER PRIMARY KEY, tenant TEXT, command TEXT, outcome TEXT);
"""

# Fixture fields stand for already verified identity and exact signed bytes.
# The model does NOT verify signatures or authenticate callers.
FIELDS = ('tenant', 'command', 'approval', 'grant_id', 'actor', 'asset',
          'device', 'key_id', 'capability', 'version', 'digest')
FIXTURE = dict(zip(FIELDS, ('t', 'c', 'p', 'g', 'a', 'host', 'd', 'k',
                            'host_firewall', 1, 'a' * 64), strict=True))


def admit(path, c, now, *, verified_fixture=False):
    """Serialize synthetic admission and record both match and refusal."""
    with closing(sqlite3.connect(path, timeout=10)) as db, db:
        db.execute('BEGIN IMMEDIATE')
        args = tuple(c[k] for k in FIELDS)
        matched = verified_fixture and db.execute('''
            SELECT 1 FROM approvals p
            JOIN grants g ON g.tenant=p.tenant AND g.id=p.grant_id
            JOIN authority a ON a.tenant=p.tenant AND a.actor=p.actor
            JOIN enrollment e ON e.tenant=p.tenant AND e.asset=p.asset
            WHERE (p.tenant,p.command,p.id,p.grant_id,p.actor,p.asset,
                   p.device,p.key_id,p.capability,p.version,p.digest)
                  = (?,?,?,?,?,?,?,?,?,?,?)
              AND p.active=1 AND p.expires>?
              AND g.active=1 AND g.expires>?
              AND (g.actor,g.asset,g.device,g.capability,g.version)
                  = (p.actor,p.asset,p.device,p.capability,p.version)
              AND a.active=1 AND e.active=1
              AND (e.device,e.key_id)=(p.device,p.key_id)
        ''', (*args, now, now)).fetchone() is not None
        outcome = 'refused'
        if matched:
            cursor = db.execute('''INSERT INTO admission VALUES(?,?,?,?,?)
                ON CONFLICT DO NOTHING''',
                (c['tenant'], c['command'], c['approval'], c['asset'], c['device']))
            outcome = 'fixture_admitted' if cursor.rowcount == 1 else 'replay'
        db.execute('INSERT INTO audit(tenant,command,outcome) VALUES(?,?,?)',
                   (c['tenant'], c['command'], outcome))
        return outcome


class AdmissionTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.path = Path(self.directory.name) / 'fixture.sqlite'
        with closing(sqlite3.connect(self.path)) as db, db:
            db.executescript(SCHEMA)
            db.execute("INSERT INTO authority VALUES('t','a',1)")
            db.execute("INSERT INTO enrollment VALUES('t','host','d','k',1)")
            db.execute("INSERT INTO grants VALUES('t','g','a','host','d','host_firewall',1,200,1)")
            db.execute('INSERT INTO approvals VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)',
                       ('t','p','c','g','a','host','d','k','host_firewall',1,'a'*64,200,1))

    def run_admit(self, changes=None, now=100):
        return admit(self.path, {**FIXTURE, **(changes or {})}, now,
                     verified_fixture=True)

    def sql(self, statement):
        with closing(sqlite3.connect(self.path)) as db, db:
            return db.execute(statement).fetchall()

    def test_replay_after_reopening(self):
        self.assertEqual(self.run_admit(), 'fixture_admitted')
        self.assertEqual(self.run_admit(), 'replay')
        self.assertEqual(self.sql('SELECT count(*) FROM admission'), [(1,)])

    def test_concurrent_admission(self):
        barrier = threading.Barrier(8)
        def attempt(_):
            barrier.wait(timeout=10)
            return self.run_admit()
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            outcomes = list(pool.map(attempt, range(8)))
        self.assertEqual(outcomes.count('fixture_admitted'), 1)
        self.assertEqual(outcomes.count('replay'), 7)
        self.assertEqual(self.sql('SELECT count(*) FROM audit'), [(8,)])

    def test_exact_binding(self):
        for field in FIELDS:
            with self.subTest(field=field):
                self.assertEqual(self.run_admit({field: 2 if field == 'version' else 'changed'}), 'refused')
        self.assertEqual(self.sql('SELECT count(*) FROM admission'), [(0,)])

    def test_revocation_and_key_rotation(self):
        for table in ('authority', 'enrollment', 'grants', 'approvals'):
            self.sql(f'UPDATE {table} SET active=0')
            self.assertEqual(self.run_admit(), 'refused')
            self.sql(f'UPDATE {table} SET active=1')
        self.sql("UPDATE enrollment SET key_id='new-key'")
        self.assertEqual(self.run_admit(), 'refused')
        self.sql("UPDATE enrollment SET key_id='k',device='replacement'")
        self.assertEqual(self.run_admit(), 'refused')

    def test_expiry_and_unverified_input(self):
        self.assertEqual(self.run_admit(now=200), 'refused')
        self.assertEqual(admit(self.path, FIXTURE, 100), 'refused')
        self.assertEqual(self.sql('SELECT count(*) FROM admission'), [(0,)])

    def test_atomic_audit_failure(self):
        self.sql("CREATE TRIGGER fail_audit BEFORE INSERT ON audit BEGIN SELECT RAISE(ABORT,'fixture failure'); END")
        with self.assertRaises(sqlite3.IntegrityError):
            self.run_admit()
        self.assertEqual(self.sql('SELECT count(*) FROM admission'), [(0,)])
        self.sql('DROP TRIGGER fail_audit')
        self.assertEqual(self.run_admit(), 'fixture_admitted')


if __name__ == '__main__':
    unittest.main(verbosity=2)
