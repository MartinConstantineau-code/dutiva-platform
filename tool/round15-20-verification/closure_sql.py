"""Isolated SQL verification for rounds 16 and 18, not Rust integration.
Run from platform root, or pass the src directory containing migrations.
"""
import sqlite3
import sys
import unittest
from pathlib import Path
ROOT = Path(sys.argv.pop(1)) if len(sys.argv) > 1 else Path('core/dutiva-core/src')
MIG = ROOT / 'migrations'
UNRESOLVED = "SELECT EXISTS (SELECT 1 FROM memory_outbox WHERE memory_id = ?1 AND state IN ('pending', 'rejected') AND op = 'consent' AND json_type(payload, '$.allow') = 'false')"
RETRY = "UPDATE memory_outbox SET state = 'pending', error = NULL WHERE memory_id = ?1 AND state = 'rejected' AND op = 'consent' AND json_type(payload, '$.allow') = 'false'"
REVOKE_FILTER = "deleted_at IS NULL AND confirmed_at IS NOT NULL AND scope = 'synced' AND (assistant_consent_at IS NOT NULL OR EXISTS (SELECT 1 FROM memory_outbox WHERE memory_id = memories.id AND state = 'rejected' AND op = 'consent' AND json_type(payload, '$.allow') = 'false'))"

class Withdrawal(unittest.TestCase):
    def setUp(self):
        self.db=sqlite3.connect(':memory:')
        self.db.executescript((MIG/'0002_memory.sql').read_text())
        for mid,scope in [('a','synced'),('b','synced'),('c','device_only')]:
            self.db.execute("INSERT INTO memories(id,domain,kind,text,source,scope,confirmed_at,created_at) VALUES (?,'invest','fact','Synthetic','member_entered',?,'t1','t1')",(mid,scope))
        self.db.execute("INSERT INTO memory_outbox(memory_id,op,payload,created_at,state,error,attempts) VALUES ('a','consent','{\"allow\":false}','t2','rejected','fixture',2),('a','consent','{\"allow\":true}','t3','rejected','fixture',1),('b','consent','{\"allow\":false}','t4','rejected','fixture',1)")
        self.db.commit()
    def tearDown(self): self.db.close()
    def test_unresolved_withdrawal_detected_before_and_after_retry(self):
        self.assertEqual(self.db.execute(UNRESOLVED,('a',)).fetchone()[0],1)
        self.db.execute(RETRY,('a',))
        self.assertEqual(self.db.execute(UNRESOLVED,('a',)).fetchone()[0],1)
        self.db.execute("DELETE FROM memory_outbox WHERE seq=1")
        self.assertEqual(self.db.execute(UNRESOLVED,('a',)).fetchone()[0],0)
    def test_retry_preserves_order_attempts_and_other_operations(self):
        self.db.execute(RETRY,('a',))
        self.assertEqual(self.db.execute('SELECT seq,state,error,attempts FROM memory_outbox ORDER BY seq').fetchall(),[(1,'pending',None,2),(2,'rejected','fixture',1),(3,'rejected','fixture',1)])
    def test_global_local_retry_includes_already_off_rows_not_device_only(self):
        self.assertEqual(self.db.execute('SELECT id FROM memories WHERE '+REVOKE_FILTER+' ORDER BY id').fetchall(),[('a',),('b',)])
    def test_retry_failure_keeps_rejection(self):
        self.db.execute("CREATE TEMP TRIGGER fail_retry BEFORE UPDATE ON memory_outbox BEGIN SELECT RAISE(ABORT,'injected'); END")
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db: self.db.execute(RETRY,('a',))
        self.assertEqual(self.db.execute('SELECT state,error FROM memory_outbox WHERE seq=1').fetchone(),('rejected','fixture'))

class Organization(unittest.TestCase):
    def setUp(self):
        self.db=sqlite3.connect(':memory:')
        for name in ['0033_agent.sql','0034_agent_later.sql']:
            self.db.executescript((MIG/name).read_text())
        self.db.execute("INSERT INTO agent_proposals(id,kind,action,dedupe,state,created_at,expires_at) VALUES ('legacy','record','press.close','x','pending','t1','t2')")
        self.db.commit()
        self.db.executescript((MIG/'0041_agent_organization.sql').read_text())
    def tearDown(self): self.db.close()
    def test_old_proposal_not_rebound(self):
        self.assertEqual(self.db.execute("SELECT organization_id,state FROM agent_proposals WHERE id='legacy'").fetchone(),(None,'pending'))
    def test_new_proposal_has_explicit_scope(self):
        self.db.execute("INSERT INTO agent_proposals(id,kind,action,dedupe,state,created_at,expires_at,organization_id) VALUES ('new','record','press.close','y','pending','t1','t2','org-a')")
        self.assertEqual(self.db.execute("SELECT organization_id FROM agent_proposals WHERE id='new'").fetchone(),('org-a',))
    def test_personal_proposals_can_remain_unscoped(self):
        self.db.execute("INSERT INTO agent_proposals(id,kind,action,dedupe,state,created_at,expires_at) VALUES ('personal','draft','chat.keep_memory','z','pending','t1','t2')")
        self.assertIsNone(self.db.execute("SELECT organization_id FROM agent_proposals WHERE id='personal'").fetchone()[0])

if __name__=='__main__': unittest.main(verbosity=2)
