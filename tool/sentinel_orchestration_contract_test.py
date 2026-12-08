"""Synthetic dependency and conflict tests for the ADR-0037 planner."""
import unittest
from dataclasses import replace
from sentinel_orchestration_contract import Asset, Evidence, Step, plan


class OrchestrationTests(unittest.TestCase):
    def setUp(self):
        self.backup = Step('backup','t','a','d',1,'backup_protection','rev1')
        self.encryption = Step('encrypt','t','a','d',1,'disk_encryption','rev2',('backup',))
        self.firewall = Step('firewall','t','b','e',1,'host_firewall','rev3')
        self.assets = [Asset('t','a','d',1,frozenset({'backup_protection','disk_encryption'})),
                       Asset('t','b','e',1,frozenset({'host_firewall'}))]
        self.steps = [self.backup,self.encryption,self.firewall]

    def wave(self, steps=None, assets=None, evidence=(), now=100, **options):
        return plan('t',self.steps if steps is None else steps,
                    self.assets if assets is None else assets,evidence,now,**options)

    def test_dependency_and_independent_devices(self):
        self.assertEqual(self.wave(),('backup','firewall'))
        self.assertEqual(self.wave(evidence=[Evidence(self.backup,95,True)]),('encrypt','firewall'))

    def test_stale_or_unverified_evidence_does_not_unlock(self):
        for observation in (Evidence(self.backup,39,True),Evidence(self.backup,95,False)):
            self.assertEqual(self.wave(evidence=[observation]),('backup','firewall'))

    def test_wrong_revision_and_duplicate_observation_rejected(self):
        for evidence in ([Evidence(replace(self.backup,revision='other'),95,True)],
                         [Evidence(self.backup,95,True)]*2,
                         [Evidence(self.backup,101,True)]):
            with self.assertRaises(ValueError):
                self.wave(evidence=evidence)

    def test_replacement_or_policy_change_invalidates_prerequisite(self):
        for change in ({'enrollment':'new'},{'version':2},{'busy':True}):
            assets=[replace(self.assets[0],**change),self.assets[1]]
            self.assertEqual(self.wave(assets=assets,evidence=[Evidence(self.backup,95,True)]),('firewall',))

    def test_cycles_unknown_dependencies_and_duplicate_steps(self):
        for steps in ([replace(self.backup,depends_on=('encrypt',)),self.encryption],
                      [replace(self.backup,depends_on=('missing',))], [self.backup]*2):
            with self.assertRaises(ValueError):
                self.wave(steps=steps)

    def test_conflicting_revisions_and_foreign_tenants(self):
        for steps in ([self.backup,replace(self.backup,id='second',revision='different')],
                      [replace(self.backup,tenant='foreign')]):
            with self.assertRaises(ValueError):
                self.wave(steps=steps)
        with self.assertRaises(ValueError):
            self.wave(assets=[replace(self.assets[0],tenant='foreign')])

    def test_one_candidate_per_asset_and_stable_order(self):
        steps=[self.backup,replace(self.encryption,depends_on=()),self.firewall]
        self.assertEqual(self.wave(steps=steps),('backup','firewall'))
        self.assertEqual(self.wave(steps=steps[::-1]),('backup','firewall'))

    def test_unsupported_controls_and_pause(self):
        self.assertEqual(self.wave(assets=[replace(self.assets[0],supported=frozenset()),self.assets[1]]),('firewall',))
        self.assertEqual(self.wave(paused=True),())
        with self.assertRaises(ValueError):
            self.wave(steps=[replace(self.backup,capability='arbitrary_shell')])

    def test_cross_asset_dependency_blocks_if_source_unknown(self):
        firewall=replace(self.firewall,depends_on=('backup',))
        self.assertEqual(self.wave(steps=[self.backup,firewall]),('backup',))
        self.assertEqual(self.wave(steps=[self.backup,firewall],evidence=[Evidence(self.backup,95,True)]),('firewall',))

    def test_transitive_prerequisite_must_remain_fresh(self):
        firewall=replace(self.firewall,depends_on=('encrypt',))
        steps=[self.backup,self.encryption,firewall]
        evidence=[Evidence(self.backup,39,True),Evidence(self.encryption,95,True)]
        self.assertEqual(self.wave(steps=steps,evidence=evidence),('backup',))
        evidence[0]=Evidence(self.backup,95,True)
        self.assertEqual(self.wave(steps=steps,evidence=evidence),('firewall',))


if __name__ == '__main__':
    unittest.main(verbosity=2)
