"""Synthetic rollout tests, including contention on the admission budget."""
import concurrent.futures
import tempfile
import threading
import unittest
from pathlib import Path
from sentinel_rollout_contract import Rollout


class RolloutTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / 'rollout.sqlite'
        self.policy = dict(tenant='t',version=1,start=100,end=200,limit=2,
                           failure_limit=1,targets=['a','b','c','d'])
        self.rollout = Rollout(self.path, **self.policy)

    def admit(self, target='a', now=100):
        return self.rollout.admit_fixture(target,now,fresh_grant=True)

    def test_window_and_fresh_grant(self):
        for now in (99,200,201,True):
            self.assertFalse(self.admit(now=now))
        self.assertFalse(self.rollout.admit_fixture('a',100))
        self.assertTrue(self.admit(now=199))

    def test_exact_enrollment_and_no_repeat(self):
        self.assertFalse(self.admit('replacement'))
        self.assertTrue(self.admit())
        self.assertFalse(self.admit())
        self.assertTrue(self.rollout.outcome_fixture('a','verified'))
        self.assertFalse(self.admit())

    def test_concurrent_budget(self):
        barrier = threading.Barrier(4)
        def attempt(target):
            barrier.wait(timeout=5)
            return self.admit(target)
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            results = list(pool.map(attempt,self.policy['targets']))
        self.assertEqual(sum(results),2)
        self.assertEqual(list(self.rollout.status().values()).count('running'),2)

    def test_verified_outcome_releases_budget(self):
        self.assertTrue(self.admit('a'))
        self.assertTrue(self.admit('b'))
        self.assertFalse(self.admit('c'))
        self.assertFalse(self.rollout.outcome_fixture('a','reported_success'))
        self.assertTrue(self.rollout.outcome_fixture('a','verified'))
        self.assertTrue(self.admit('c'))

    def test_unknown_outcome_persists_pause_across_reopen(self):
        self.assertTrue(self.admit())
        self.assertTrue(self.rollout.outcome_fixture('a','unknown'))
        reopened = Rollout(self.path,**self.policy)
        self.assertFalse(reopened.admit_fixture('b',100,fresh_grant=True))
        self.assertFalse(reopened.outcome_fixture('a','verified'))
        self.assertEqual(reopened.status()['a'],'unknown')

    def test_emergency_pause_does_not_falsely_cancel_inflight(self):
        self.assertTrue(self.admit())
        self.rollout.pause()
        self.assertFalse(self.admit('b'))
        self.assertEqual(self.rollout.status()['a'],'running')
        self.assertTrue(self.rollout.outcome_fixture('a','verified'))
        self.assertFalse(self.admit('b'))

    def test_immutable_policy_and_tenant_scope(self):
        for change in ({'limit':3},{'targets':['a']},{'end':300}):
            with self.assertRaises(ValueError):
                Rollout(self.path,**(self.policy | change))
        other = Rollout(self.path,**(self.policy | {'tenant':'other'}))
        self.rollout.pause()
        self.assertTrue(other.admit_fixture('a',100,fresh_grant=True))
        self.assertEqual(self.rollout.status()['a'],'pending')

    def test_unknown_retains_budget_even_below_threshold(self):
        r = Rollout(self.path, **(self.policy | {'version':2,'failure_limit':3,'limit':1}))
        self.assertTrue(r.admit_fixture('a',100,fresh_grant=True))
        self.assertTrue(r.outcome_fixture('a','unknown'))
        self.assertFalse(r.admit_fixture('b',100,fresh_grant=True))
        self.assertFalse(self.admit('a'))
        self.assertTrue(self.admit('b'))

    def test_failed_outcome_stops_next_wave(self):
        self.assertTrue(self.admit())
        self.assertTrue(self.rollout.outcome_fixture('a','failed'))
        self.assertFalse(self.admit('b'))


if __name__ == '__main__':
    unittest.main(verbosity=2)
