"""ADR-0037 synthetic encryption observation and readiness; no native writes."""
import json
import unittest
from sentinel_adapter_contract import Observation, _decode


FIELDS = {
    'bitlocker': {'conversion', 'protection'},
    'filevault': {'state'},
    'luks': {'mapping', 'type', 'coverage'},
}


def classify(technology, facts):
    if technology not in FIELDS or not isinstance(facts, dict) or set(facts) != FIELDS[technology]:
        return 'unknown'
    if technology == 'bitlocker':
        conversion, protection = facts['conversion'], facts['protection']
        if conversion not in ('full', 'none', 'in_progress', 'paused') or protection not in ('on', 'off'):
            return 'unknown'
        if conversion in ('in_progress', 'paused'):
            return 'transition'
        return 'matches' if conversion == 'full' and protection == 'on' else 'differs'
    if technology == 'filevault':
        return {'on': 'matches', 'off': 'differs', 'pending': 'transition',
                'in_progress': 'transition'}.get(facts['state'], 'unknown')
    if facts['mapping'] not in ('active', 'inactive') or facts['type'] not in ('luks1', 'luks2'):
        return 'unknown'
    if facts['coverage'] not in ('complete', 'incomplete'):
        return 'unknown'
    if facts['coverage'] == 'incomplete' or facts['mapping'] == 'inactive':
        return 'unknown'
    return 'matches'


def observe(technology, expected_ids, raw):
    """Match only the declared volume inventory; never claim whole-host safety."""
    source = 'normalized-' + technology
    try:
        if not expected_ids or any(not isinstance(v, str) or not v for v in expected_ids):
            raise ValueError('invalid inventory')
        if len(set(expected_ids)) != len(expected_ids):
            raise ValueError('duplicate inventory')
        rows = _decode(raw)
        if not isinstance(rows, list):
            raise ValueError('invalid snapshot')
        states = {}
        for row in rows:
            if not isinstance(row, dict) or set(row) != {'id', 'facts'}:
                raise ValueError('invalid record')
            volume = row['id']
            if not isinstance(volume, str) or volume not in expected_ids or volume in states:
                raise ValueError('unexpected volume')
            states[volume] = classify(technology, row['facts'])
        if set(states) != set(expected_ids) or 'unknown' in states.values():
            return Observation(source, 'unknown', 'incomplete or unresolved volume evidence')
        if 'differs' in states.values():
            return Observation(source, 'differs', 'declared volume protection differs')
        if 'transition' in states.values():
            return Observation(source, 'transition', 'declared volume conversion not settled')
        return Observation(source, 'matches', 'declared volume observation matches only')
    except (ValueError, TypeError, RecursionError):
        return Observation(source, 'unknown', 'invalid or unsupported snapshot')


def readiness(expected, evidence, now):
    """Synthetic prerequisite matcher, not approval or a recovery-key verifier."""
    fields = {'tenant', 'asset', 'enrollment', 'volume', 'policy', 'technology'}
    gates = {'customer_recovery_verified', 'restore_tested', 'power_ready',
             'platform_supported', 'ownership_confirmed'}
    if not isinstance(expected, dict) or set(expected) != fields:
        return False
    if any(not isinstance(v, str) or not v for v in expected.values()):
        return False
    if expected['technology'] not in FIELDS or not isinstance(evidence, dict):
        return False
    if set(evidence) != fields | gates | {'observed_at'}:
        return False
    if any(evidence[k] != expected[k] for k in fields):
        return False
    at = evidence['observed_at']
    return (type(now) is int and type(at) is int and 0 <= at <= now <= at + 300
            and all(evidence[k] is True for k in gates))


class EncryptionTests(unittest.TestCase):
    def state(self, tech, facts):
        return observe(tech, ['v'], json.dumps([{'id': 'v', 'facts': facts}]).encode()).state

    def test_bitlocker_distinguishes_conversion_and_protection(self):
        for conversion, protection, state in [('full','on','matches'), ('full','off','differs'),
                ('none','off','differs'), ('in_progress','on','transition'),
                ('paused','off','transition'), ('full','unresolved','unknown')]:
            self.assertEqual(self.state('bitlocker', dict(conversion=conversion, protection=protection)), state)

    def test_filevault_deferred_is_not_enabled(self):
        for value, state in [('on','matches'), ('off','differs'), ('pending','transition'),
                             ('in_progress','transition'), ('unknown','unknown')]:
            self.assertEqual(self.state('filevault', {'state': value}), state)

    def test_luks_mapping_alone_is_insufficient(self):
        for mapping, coverage, state in [('active','complete','matches'),
                ('active','incomplete','unknown'), ('inactive','complete','unknown')]:
            self.assertEqual(self.state('luks', dict(mapping=mapping, type='luks2', coverage=coverage)), state)
        self.assertEqual(self.state('luks', dict(mapping='active', type='plain', coverage='complete')), 'unknown')

    def test_inventory_must_match(self):
        row = {'id': 'v', 'facts': {'state': 'on'}}
        for ids, rows in [(['v','w'],[row]), (['v'],[row,row]), (['v','v'],[row]),
                          (['other'],[row]), ([],[])]:
            self.assertEqual(observe('filevault', ids, json.dumps(rows).encode()).state, 'unknown')

    def test_no_secrets_or_malformed_facts(self):
        for facts in [{'state': 'on', 'recovery_key': 'synthetic'}, {'state': []}, {'state': True}]:
            self.assertEqual(self.state('filevault', facts), 'unknown')
        self.assertEqual(observe('filevault', ['v'], b'bad').state, 'unknown')

    def test_readiness_exact_scope_and_all_prerequisites(self):
        target = dict(tenant='t', asset='a', enrollment='d', volume='v', policy='1', technology='bitlocker')
        evidence = dict(target, customer_recovery_verified=True, restore_tested=True,
                        power_ready=True, platform_supported=True, ownership_confirmed=True, observed_at=100)
        self.assertTrue(readiness(target, evidence, 400))
        for key in target:
            self.assertFalse(readiness(target, evidence | {key: 'other'}, 100))
        for key in set(evidence) - set(target) - {'observed_at'}:
            self.assertFalse(readiness(target, evidence | {key: False}, 100))
            self.assertFalse(readiness(target, evidence | {key: 1}, 100))
        self.assertFalse(readiness(target, evidence, 401))
        self.assertFalse(readiness(target, evidence, 99))
        self.assertFalse(readiness(target, evidence | {'recovery_key': 'synthetic'}, 100))


if __name__ == '__main__':
    unittest.main(verbosity=2)
