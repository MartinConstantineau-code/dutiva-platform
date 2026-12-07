"""Exercise the candidate SQL on the actual memory migration; not a Rust test.
Run from platform root: python3 tool/round14-prototypes/rejected_privacy_sql.py
Optional argument: path to the core/dutiva-core/src directory.
"""
import json
import re
import sqlite3
import sys
import unittest
from pathlib import Path

ROOT = Path(sys.argv.pop(1)) if len(sys.argv) > 1 else Path('core/dutiva-core/src')
SCHEMA = (ROOT / 'migrations/0002_memory.sql').read_text()
RUST = (ROOT / 'memory.rs').read_text()

def statement(function, start):
    body = RUST.split(f'fn {function}(', 1)[1].split('\n}', 1)[0]
    match = re.search(r'"(' + re.escape(start) + r'[^"\n]*(?:\\\n[^"\n]*)*)"', body)
    if not match:
        raise ValueError(f'missing SQL statement: {function} {start}')
    return re.sub(r'\\\n\s*', '', match.group(1))

DELETE_AT = statement('reapply_rejected_privacy', 'SELECT created_at')
WITHDRAW = statement('reapply_rejected_privacy', 'UPDATE memories SET assistant_consent_at')
TOMBSTONE = statement('tombstone', 'UPDATE memories SET deleted_at')

class Privacy(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.db.executescript(SCHEMA)
        for mid in ('a', 'b'):
            self.db.execute("""INSERT INTO memories(id,domain,kind,text,source,scope,
                confirmed_at,assistant_consent_at,created_at,updated_at,embedding,embedding_model)
                VALUES (?,'invest','fact','Synthetic','member_entered','synced','t1','t1','t1','t2',X'01','fixture')""", (mid,))
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def queue(self, op, payload, state='rejected', mid='a', at='t3'):
        self.db.execute('INSERT INTO memory_outbox(memory_id,op,payload,created_at,state) VALUES (?,?,?,?,?)',
                        (mid,op,json.dumps(payload),at,state))
        self.db.commit()

    def overlay(self, mid='a'):
        with self.db:
            row = self.db.execute(DELETE_AT, (mid,)).fetchone()
            if row:
                self.db.execute(TOMBSTONE, (mid,row[0]))
            else:
                self.db.execute(WITHDRAW, (mid,))

    def read(self, mid='a'):
        return self.db.execute('SELECT assistant_consent_at,text,deleted_at,embedding FROM memories WHERE id=?',(mid,)).fetchone()

    def test_old_pending_only_filter_misses_rejected_withdrawal(self):
        self.queue('consent',{'allow':False})
        self.assertEqual(self.db.execute("SELECT op FROM memory_outbox WHERE memory_id='a' AND state='pending'").fetchall(),[])
        self.assertEqual(self.read()[0],'t1')

    def test_rejected_withdrawal_suppresses_without_resend(self):
        self.queue('consent',{'allow':False}); self.overlay()
        self.assertIsNone(self.read()[0]); self.assertEqual(self.read()[1],'Synthetic')
        self.assertEqual(self.db.execute('SELECT state FROM memory_outbox').fetchone()[0],'rejected')
        self.assertEqual(self.read('b')[0],'t1')

    def test_rejected_delete_clears_content_and_embedding(self):
        self.queue('delete',{}); self.overlay()
        self.assertEqual(self.read(),(None,None,'t3',None))
        self.assertEqual(self.read('b')[1],'Synthetic')

    def test_delete_wins_over_rejected_withdrawal(self):
        self.queue('delete',{}); self.queue('consent',{'allow':False},at='t4'); self.overlay()
        self.assertEqual(self.read(),(None,None,'t3',None))

    def test_rejected_positive_grant_does_not_change_pulled_state(self):
        self.db.execute("UPDATE memories SET assistant_consent_at=NULL WHERE id='a'"); self.db.commit()
        self.queue('consent',{'allow':True}); self.overlay()
        self.assertIsNone(self.read()[0]); self.assertEqual(self.read()[1],'Synthetic')

    def test_other_row_and_nonprivacy_ops_untouched(self):
        self.queue('consent',{'allow':False},mid='b'); self.queue('patch',{'text':'not applied'}); self.overlay()
        self.assertEqual(self.read()[0:2],('t1','Synthetic'))

    def test_pending_operations_left_to_existing_overlay(self):
        self.queue('delete',{},state='pending'); self.overlay()
        self.assertEqual(self.read()[0:3],('t1','Synthetic',None))

    def test_failure_rolls_back_transaction(self):
        self.queue('delete',{})
        self.db.execute("CREATE TEMP TRIGGER fail_overlay BEFORE UPDATE ON memories BEGIN SELECT RAISE(ABORT,'injected'); END")
        with self.assertRaises(sqlite3.IntegrityError): self.overlay()
        self.assertEqual(self.read()[0:3],('t1','Synthetic',None))
        self.assertEqual(self.db.execute('SELECT state FROM memory_outbox').fetchone()[0],'rejected')

if __name__ == '__main__':
    unittest.main(verbosity=2)
