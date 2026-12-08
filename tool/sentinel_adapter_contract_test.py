"""Synthetic native observation fixtures; no OS calls or real customer data."""
import json
import unittest
from sentinel_adapter_contract import (
    MAX_BYTES, linux_nft_input_defaults, windows_profile_defaults,
    macos_application_firewall,
)


def raw(value):
    return json.dumps(value).encode()


def chain(family='inet', policy='drop', name='input'):
    return {'chain': {'family': family, 'table': 'filter', 'name': name,
                      'type': 'filter', 'hook': 'input', 'policy': policy}}


def nft(*entries):
    return raw({'nftables': list(entries)})


def profiles():
    return [{'name': name, 'enabled': True, 'default_inbound': 'Block'}
            for name in ('Domain', 'Private', 'Public')]


class AdapterTests(unittest.TestCase):
    def test_linux_dual_stack_defaults(self):
        for snapshot in (nft(chain()), nft(chain('ip'), chain('ip6'))):
            self.assertEqual(linux_nft_input_defaults(snapshot).state, 'matches')

    def test_linux_missing_family_is_unknown(self):
        for snapshot in (nft(), nft(chain('ip')), nft(chain('ip6'))):
            self.assertEqual(linux_nft_input_defaults(snapshot).state, 'unknown')

    def test_linux_mixed_defaults_differ(self):
        self.assertEqual(linux_nft_input_defaults(nft(chain(), chain('ip', 'accept'))).state, 'differs')

    def test_linux_duplicate_or_malformed_chain(self):
        for snapshot in (nft(chain(), chain()), nft({'chain': None}), nft(chain(policy='unknown'))):
            self.assertEqual(linux_nft_input_defaults(snapshot).state, 'unknown')

    def test_linux_rules_do_not_imply_effective_protection(self):
        observation = linux_nft_input_defaults(nft(chain(), {'rule': {'expr': [{'accept': None}]}}))
        self.assertEqual(observation.state, 'matches')
        self.assertIn('defaults', observation.reason)

    def test_windows_three_profile_defaults(self):
        self.assertEqual(windows_profile_defaults(raw(profiles())).state, 'matches')
        changed = profiles()
        changed[0]['enabled'] = False
        self.assertEqual(windows_profile_defaults(raw(changed)).state, 'differs')
        changed = profiles()
        changed[2]['default_inbound'] = 'Allow'
        self.assertEqual(windows_profile_defaults(raw(changed)).state, 'differs')

    def test_windows_unknown_and_duplicate_profiles(self):
        for snapshot in (profiles()[:2], profiles()+[profiles()[0]]):
            self.assertEqual(windows_profile_defaults(raw(snapshot)).state, 'unknown')
        for value in ('True', 1, None):
            changed = profiles()
            changed[0]['enabled'] = value
            self.assertEqual(windows_profile_defaults(raw(changed)).state, 'unknown')
        changed = profiles()
        changed[0]['default_inbound'] = 'NotConfigured'
        self.assertEqual(windows_profile_defaults(raw(changed)).state, 'unknown')

    def test_macos_application_firewall_not_packet_filter(self):
        for enabled, result in ((True, 'matches'), (False, 'differs')):
            observation = macos_application_firewall(raw({'enabled': enabled}))
            self.assertEqual(observation.state, result)
            self.assertEqual(observation.source, 'macos-application-firewall')
        self.assertEqual(macos_application_firewall(raw({'enabled': 1})).state, 'unknown')

    def test_untrusted_json_fails_closed(self):
        for adapter in (linux_nft_input_defaults, windows_profile_defaults, macos_application_firewall):
            for snapshot in (b'bad', b'\xff', b'null', b'{"enabled":true,"enabled":false}', b' '*(MAX_BYTES+1)):
                self.assertEqual(adapter(snapshot).state, 'unknown')


if __name__ == '__main__':
    unittest.main(verbosity=2)
