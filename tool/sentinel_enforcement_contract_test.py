"""Synthetic standing-grant policy cases; no endpoint actions."""
import sqlite3
import tempfile
import unittest
from contextlib import closing
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from sentinel_enforcement_contract import SCHEMA, propose, settle_fixture


class EnforcementTests(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.path = Path(d.name)/'fixture.sqlite'
        with closing(sqlite3.connect(self.path)) as db, db:
            db.executescript(SCHEMA)
            db.execute("INSERT INTO tenants VALUES('t',0)")
            db.execute("INSERT INTO assets VALUES('t','a','d',0,1)")
            db.execute("INSERT INTO grants VALUES('t','g','a','d',1,'desired',10000,1)")
        self.evidence('e',100)

    def sql(self, statement, params=()):
        with closing(sqlite3.connect(self.path)) as db, db:
            db.execute(statement,params)

    def evidence(self, id, at, **changes):
        row = dict(tenant='t',id=id,asset='a',enrollment='d',version=1,desired='desired',observed=at,drift=1) | changes
        self.sql('INSERT INTO evidence VALUES(?,?,?,?,?,?,?,?)',tuple(row.values()))

    def propose(self, evidence='e', now=100, operation='restore_managed_firewall_rule', tenant='t'):
        return propose(self.path,tenant,'g',evidence,now,operation)

    def test_matching_facts_only_propose(self):
        self.assertEqual(self.propose(),'proposal_only')
        self.assertEqual(self.propose(),'replay')

    def test_high_impact_operations_need_approval(self):
        for operation in ('disk_encryption','endpoint_containment','replace_firewall'):
            self.assertEqual(self.propose(operation=operation),'individual_approval_required')
        self.assertEqual(self.propose(operation='arbitrary_shell'),'unsupported')

    def test_revoked_expired_and_paused(self):
        self.sql('UPDATE grants SET active=0')
        self.assertEqual(self.propose(),'refused')
        self.sql('UPDATE grants SET active=1,expires=100')
        self.assertEqual(self.propose(),'refused')
        self.sql('UPDATE grants SET expires=10000')
        self.sql('UPDATE tenants SET paused=1')
        self.assertEqual(self.propose(),'refused')

    def test_critical_and_replacement_assets(self):
        self.sql('UPDATE assets SET critical=1')
        self.assertEqual(self.propose(),'refused')
        self.sql("UPDATE assets SET critical=0,enrollment='replacement'")
        self.assertEqual(self.propose(),'refused')

    def test_scope_and_freshness(self):
        self.assertEqual(self.propose(tenant='other'),'refused')
        self.assertEqual(self.propose(now=99),'refused')
        self.assertEqual(self.propose(now=161),'refused')
        for i, change in enumerate(({'version':2},{'desired':'other'},{'drift':0},{'asset':'other'},{'enrollment':'other'})):
            self.evidence(str(i),100,**change)
            self.assertEqual(self.propose(str(i)),'refused')

    def test_newer_evidence_and_policy_supersede_drift(self):
        self.evidence('new',101,drift=0)
        self.assertEqual(self.propose(now=101),'refused')
        self.sql('UPDATE assets SET version=2')
        self.evidence('old_policy',102)
        self.assertEqual(self.propose('old_policy',102),'refused')

    def test_cooldown_and_rolling_budget(self):
        self.assertEqual(self.propose(),'proposal_only')
        self.assertTrue(settle_fixture(self.path,'t','e',True))
        self.evidence('e2',399)
        self.assertEqual(self.propose('e2',399),'rate_limited')
        self.assertEqual(self.propose('e2',400),'proposal_only')
        self.assertTrue(settle_fixture(self.path,'t','e2',True))
        self.evidence('e3',700)
        self.assertEqual(self.propose('e3',700),'rate_limited')
        self.evidence('e4',3700)
        self.assertEqual(self.propose('e4',3700),'proposal_only')

    def test_failure_escalates_and_blocks_retry(self):
        self.assertEqual(self.propose(),'proposal_only')
        self.assertTrue(settle_fixture(self.path,'t','e',False))
        self.assertFalse(settle_fixture(self.path,'t','e',True))
        self.evidence('e2',500)
        self.assertEqual(self.propose('e2',500),'unresolved')

    def test_concurrent_requests_create_one_proposal(self):
        for i in range(4):
            self.evidence(str(i),100)
        with ThreadPoolExecutor(max_workers=4) as pool:
            outcomes = list(pool.map(self.propose,map(str,range(4))))
        self.assertEqual(outcomes.count('proposal_only'),1)
        self.assertEqual(outcomes.count('unresolved'),3)


if __name__ == '__main__':
    unittest.main(verbosity=2)
