"""Disposable SQLite reference implementation, NOT a product migration.
Only synthetic IDs/authorization state; caller identity is trusted by fixture.
Run: python3 tool/round8-prototypes/consent_sqlite_test.py
"""
import concurrent.futures
import hashlib
import json
import sqlite3
import tempfile
import threading
import unittest
from pathlib import Path

SCHEMA = """
CREATE TABLE account(owner TEXT PRIMARY KEY, epoch INTEGER NOT NULL DEFAULT 0);
CREATE TABLE memory(owner TEXT NOT NULL, id TEXT NOT NULL,
  revision INTEGER NOT NULL DEFAULT 0, confirmed INTEGER NOT NULL,
  consent INTEGER NOT NULL, deleted INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY(owner,id), FOREIGN KEY(owner) REFERENCES account(owner),
  CHECK(consent IN (0,1) AND confirmed IN (0,1) AND deleted IN (0,1)),
  CHECK(consent=0 OR (confirmed=1 AND deleted=0)));
CREATE TABLE receipt(owner TEXT NOT NULL, op_id TEXT NOT NULL,
  digest TEXT NOT NULL, result TEXT NOT NULL, PRIMARY KEY(owner,op_id),
  FOREIGN KEY(owner) REFERENCES account(owner));
"""


def connect(path):
    db = sqlite3.connect(path, timeout=5, isolation_level=None)
    db.row_factory = sqlite3.Row
    db.execute('PRAGMA foreign_keys=ON')
    return db


def current(db, owner, mid):
    epoch = db.execute('SELECT epoch FROM account WHERE owner=?', (owner,)).fetchone()[0]
    row = db.execute('SELECT revision,confirmed,consent,deleted FROM memory '
                     'WHERE owner=? AND id=?', (owner, mid)).fetchone()
    return {'epoch': epoch, 'row': dict(row) if row else None}


def apply(path, owner, op_id, kind, mid=None, epoch=None, revision=None, allow=None):
    """Serialize state and receipt. Return historical result AND current state."""
    if kind not in {'create','confirm','grant','withdraw','revoke_all','delete'}:
        raise ValueError('unknown action')
    if not owner or not op_id or (kind != 'revoke_all' and not mid):
        raise ValueError('missing identity')
    if kind in {'create','confirm'} and type(allow) is not bool:
        raise ValueError('explicit consent required')
    digest = hashlib.sha256(json.dumps([kind,mid,epoch,revision,allow],
                                       separators=(',', ':')).encode()).hexdigest()
    db = connect(path)
    try:
        db.execute('BEGIN IMMEDIATE')
        db.execute('INSERT OR IGNORE INTO account(owner) VALUES (?)', (owner,))
        before = current(db, owner, mid)
        old = db.execute('SELECT digest,result FROM receipt WHERE owner=? AND op_id=?',
                         (owner,op_id)).fetchone()
        if old:
            result = old['result'] if old['digest'] == digest else 'key_conflict'
        else:
            row = before['row']
            if kind == 'revoke_all':
                db.execute('UPDATE account SET epoch=epoch+1 WHERE owner=?', (owner,))
                db.execute('UPDATE memory SET consent=0,revision=revision+1 '
                           'WHERE owner=? AND deleted=0', (owner,))
                result = 'ok'
            elif kind == 'create':
                if row is not None:
                    result = 'already_exists'
                elif epoch != before['epoch']:
                    result = 'stale'
                else:
                    db.execute('INSERT INTO memory(owner,id,confirmed,consent) VALUES (?,?,1,?)',
                               (owner,mid,int(allow)))
                    result = 'ok'
            elif row is None or row['deleted']:
                result = 'not_found'
            elif kind in {'withdraw','delete'}:
                db.execute('UPDATE memory SET consent=0,revision=revision+1, '
                           'deleted=? WHERE owner=? AND id=?', (int(kind=='delete'),owner,mid))
                result = 'ok'
            elif kind == 'confirm' and row['confirmed']:
                result = 'already_confirmed'
            elif epoch != before['epoch'] or revision != row['revision']:
                result = 'stale'
            elif kind == 'confirm' or (kind == 'grant' and row['confirmed']):
                db.execute('UPDATE memory SET confirmed=1,consent=?,revision=revision+1 '
                           'WHERE owner=? AND id=?', (int(allow if kind=='confirm' else True),owner,mid))
                result = 'ok'
            else:
                result = 'denied'
            db.execute('INSERT INTO receipt VALUES (?,?,?,?)', (owner,op_id,digest,result))
        after = current(db, owner, mid)
        db.execute('COMMIT')
        return {'result': result, **after}
    except BaseException:
        if db.in_transaction:
            db.execute('ROLLBACK')
        raise
    finally:
        db.close()


class ConsentTransactions(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = Path(self.tmp.name) / 'synthetic.sqlite'
        db = connect(self.path)
        db.executescript(SCHEMA)
        db.execute("INSERT INTO account(owner) VALUES ('a'),('b')")
        db.execute("INSERT INTO memory(owner,id,confirmed,consent) VALUES ('a','m',1,0),('a','draft',0,0)")
        db.close()

    def tearDown(self):
        self.tmp.cleanup()

    def call(self, key, kind, mid='m', **kw):
        return apply(self.path,'a',key,kind,mid,**kw)

    def test_old_grant_receipt_reports_current_revocation(self):
        self.call('g','grant',epoch=0,revision=0)
        self.call('w','withdraw')
        replay = self.call('g','grant',epoch=0,revision=0)
        self.assertEqual(replay['result'],'ok')
        self.assertEqual(replay['row']['consent'],0)
        self.assertEqual(replay['row']['revision'],2)
        self.assertEqual(self.call('stale','grant',epoch=0,revision=0)['result'],'stale')

    def test_stale_create_cannot_bypass_global_revocation(self):
        self.call('all','revoke_all',None)
        self.assertEqual(self.call('c','create','new',epoch=0,allow=True)['result'],'stale')
        self.assertIsNone(self.call('c','create','new',epoch=0,allow=True)['row'])
        fresh = self.call('c2','create','new',epoch=1,allow=False)
        self.assertEqual(fresh['row']['consent'],0)

    def test_old_create_receipt_cannot_restore_consent(self):
        self.call('c','create','new',epoch=0,allow=True)
        self.call('w','withdraw','new')
        self.assertEqual(self.call('c','create','new',epoch=0,allow=True)['row']['consent'],0)
        self.assertEqual(self.call('c2','create','new',epoch=0,allow=True)['result'],'already_exists')

    def test_closed_pattern_and_stale_initial_confirmation(self):
        self.call('all','revoke_all',None)
        self.assertEqual(self.call('c','confirm','draft',epoch=0,revision=0,allow=True)['result'],'stale')
        fresh = self.call('c2','confirm','draft',epoch=1,revision=1,allow=False)
        self.assertEqual((fresh['row']['confirmed'],fresh['row']['consent']),(1,0))

    def test_duplicate_withdrawal_does_not_cancel_new_grant(self):
        self.call('w','withdraw')
        self.call('g','grant',epoch=0,revision=1)
        self.assertEqual(self.call('w','withdraw')['row']['consent'],1)
        self.assertEqual(self.call('w','delete')['result'],'key_conflict')

    def test_two_connections_competing_grants(self):
        barrier = threading.Barrier(2)
        def run(key):
            barrier.wait(timeout=5)
            return self.call(key,'grant',epoch=0,revision=0)['result']
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(run,['g1','g2'])),['ok','stale'])

    def test_concurrent_grant_and_revoke_all(self):
        barrier = threading.Barrier(2)
        def run(kind):
            barrier.wait(timeout=5)
            return (self.call('g','grant',epoch=0,revision=0) if kind=='grant'
                    else self.call('all','revoke_all',None))
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(run,['grant','revoke_all']))
        db = connect(self.path)
        try:
            self.assertEqual(current(db,'a','m')['row']['consent'],0)
            self.assertEqual(current(db,'a','m')['epoch'],1)
        finally:
            db.close()

    def test_receipt_failure_rolls_back_authorization(self):
        db = connect(self.path)
        db.execute("CREATE TRIGGER fail_receipt BEFORE INSERT ON receipt BEGIN SELECT RAISE(ABORT,'injected'); END")
        db.close()
        with self.assertRaises(sqlite3.IntegrityError):
            self.call('g','grant',epoch=0,revision=0)
        db = connect(self.path)
        try:
            self.assertEqual(current(db,'a','m')['row']['consent'],0)
            self.assertEqual(current(db,'a','m')['row']['revision'],0)
            self.assertEqual(db.execute('SELECT count(*) FROM receipt').fetchone()[0],0)
            db.execute('DROP TRIGGER fail_receipt')
        finally:
            db.close()
        self.assertEqual(self.call('g','grant',epoch=0,revision=0)['result'],'ok')

    def test_account_isolation_and_final_deletion(self):
        self.assertEqual(apply(self.path,'b','g','grant','m',0,0)['result'],'not_found')
        self.call('d','delete')
        self.assertEqual(self.call('c','create',epoch=0,allow=True)['result'],'already_exists')
        self.assertEqual(self.call('g','grant',epoch=0,revision=1)['result'],'not_found')

    def test_revoke_all_receipt_and_other_device_row(self):
        self.call('c','create','other',epoch=0,allow=True)
        self.call('all','revoke_all',None)
        db = connect(self.path)
        try:
            self.assertEqual(current(db,'a','other')['row']['consent'],0)
        finally:
            db.close()
        self.call('g','grant','other',epoch=1,revision=1)
        self.call('all','revoke_all',None)
        db = connect(self.path)
        try:
            self.assertEqual(current(db,'a','other')['row']['consent'],1)
            self.assertEqual(current(db,'a','other')['epoch'],1)
        finally:
            db.close()


if __name__ == '__main__':
    unittest.main(verbosity=2)
