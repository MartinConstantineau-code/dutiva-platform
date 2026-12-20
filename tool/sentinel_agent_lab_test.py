"""Agent lab tests. No privileged operations or live target."""
import hashlib
import multiprocessing
import os
import platform
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from concurrent.futures import ThreadPoolExecutor
from sentinel_agent_lab import DeviceKey, Journal, discover


def device_public_key(directory):
    """Multiprocessing worker: load one lab key and return only its public hex."""
    return DeviceKey.load_or_create(directory).public_key_hex


@unittest.skipUnless(os.name == 'posix', 'POSIX lab only')
class AgentTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        self.journal = Journal(self.directory)
        self.digest = 'a' * 64

    def test_actual_discovery_never_enables_execution(self):
        result = discover()
        self.assertEqual(result['system'], platform.system())
        self.assertEqual(result['architecture'], platform.machine())
        self.assertIs(result['execution_enabled'], False)
        self.assertTrue(all(type(v) is bool for v in result['tools_present'].values()))

    def test_discovery_missing_tool(self):
        with patch('sentinel_agent_lab.platform.system', return_value='Linux'), \
             patch('sentinel_agent_lab.shutil.which', return_value=None):
            self.assertEqual(discover()['tools_present'], {'nft': False, 'cryptsetup': False})

    def test_device_key_persists_owner_only_and_reopens_exactly(self):
        key = DeviceKey.load_or_create(self.directory)
        path = self.directory / 'device-ed25519.key'
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        self.assertEqual((self.directory / 'agent.lock').stat().st_mode & 0o777, 0o600)
        reopened = DeviceKey.load_or_create(self.directory)
        self.assertEqual(reopened.public_key_hex, key.public_key_hex)
        self.assertEqual(reopened.key_fingerprint, key.key_fingerprint)

    def test_device_key_creation_race_converges_on_one_key(self):
        with ThreadPoolExecutor(max_workers=4) as pool:
            keys = list(pool.map(lambda _: DeviceKey.load_or_create(self.directory), range(4)))
        self.assertEqual(len({key.public_key_hex for key in keys}), 1)
        process_directory = self.directory / 'process-race'
        process_directory.mkdir()
        process_directory.chmod(0o700)
        with multiprocessing.Pool(3) as pool:
            process_keys = pool.map(device_public_key, [process_directory] * 3)
        self.assertEqual(len(set(process_keys)), 1)

    def test_enrollment_proof_matches_fixed_cross_runtime_vector(self):
        seed = '0c' * 32
        public = '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d'
        path = self.directory / 'device-ed25519.key'
        path.write_bytes(DeviceKey._text(public, seed))
        path.chmod(0o600)
        key = DeviceKey.load_or_create(self.directory)
        proof = key.enrollment_proof(
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            'a' * 64,
        )
        self.assertEqual(proof, {
            'organization': '00000000-0000-0000-0000-000000000001',
            'asset': '00000000-0000-0000-0000-000000000002',
            'invitation': '00000000-0000-0000-0000-000000000003',
            'token': 'a' * 64,
            'publicKeyHex': public,
            'signatureHex': '053b9740b6129afa30a1d41191e21cbd5c6f477bdbf0cfc2be82c15b1eff3f56'
                             'ef771dce5eb3ee295047cec4dc29f3af7a1539b97b963104ca1f6f576dfee908',
        })

    def test_enrollment_proof_refuses_malformed_scope_and_token(self):
        key = DeviceKey.load_or_create(self.directory)
        valid = ['00000000-0000-0000-0000-000000000001'] * 3 + ['a' * 64]
        for index, bad in [
            (0, '00000000-0000-0000-0000-00000000000Z'),
            (1, 'A0000000-0000-0000-0000-000000000002'),
            (2, 'not-a-uuid'),
            (3, 'a' * 63),
        ]:
            facts = valid.copy()
            facts[index] = bad
            with self.assertRaises(ValueError):
                key.enrollment_proof(*facts)

    def test_enrollment_renewal_proof_matches_fixed_cross_runtime_vector(self):
        seed = '0c' * 32
        public = '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d'
        path = self.directory / 'device-ed25519.key'
        path.write_bytes(DeviceKey._text(public, seed))
        path.chmod(0o600)
        key = DeviceKey.load_or_create(self.directory)
        proof = key.enrollment_renewal_proof(
            '00000000-0000-0000-0000-000000000301',
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            '1000',
            '1300',
        )
        envelope = {
            'renewal_id': '00000000-0000-0000-0000-000000000301',
            'tenant_id': '00000000-0000-0000-0000-000000000001',
            'asset_id': '00000000-0000-0000-0000-000000000002',
            'enrollment_id': '00000000-0000-0000-0000-000000000003',
            'key_fingerprint': 'ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207',
            'issued_at': '1000',
            'expires_at': '1300',
        }
        self.assertEqual(proof, {
            'envelope': envelope,
            'public_key_hex': public,
            'signature_hex': '4102d54e323b840a88f6a8796f3ebfd2719db7ec3318f610c74215aa0c7f1e8dcda6'
                             'eb3d3063be9541eca47b234a09f835cb48d3059a3b9a004c203620e0210c',
        })
        canonical = (
            'DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V1\n'
            '00000000-0000-0000-0000-000000000301\n'
            '00000000-0000-0000-0000-000000000001\n'
            '00000000-0000-0000-0000-000000000002\n'
            '00000000-0000-0000-0000-000000000003\n'
            'ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207\n'
            '1000\n1300\n'
        ).encode('ascii')
        self.assertEqual(
            hashlib.sha256(canonical).hexdigest(),
            '8676b77030cebfc779732052dfd7d36aae0fad30304e78a1cc41531223ae356e',
        )

    def test_enrollment_renewal_proof_refuses_malformed_facts_and_windows(self):
        key = DeviceKey.load_or_create(self.directory)
        valid = [
            '00000000-0000-0000-0000-000000000301',
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            '1000',
            '1300',
        ]
        for index, bad in [
            (0, 'not-a-uuid'),
            (1, 'A0000000-0000-0000-0000-000000000001'),
            (2, '00000000-0000-0000-0000-00000000000Z'),
            (3, ''),
            (4, '01000'),
            (4, 1000),
            (5, '0'),
        ]:
            facts = valid.copy()
            facts[index] = bad
            with self.assertRaises(ValueError):
                key.enrollment_renewal_proof(*facts)
        for issued, expires in [('1000', '1000'), ('1000', '1301'), ('1300', '1000')]:
            facts = valid.copy()
            facts[4] = issued
            facts[5] = expires
            with self.assertRaises(ValueError):
                key.enrollment_renewal_proof(*facts)
        for issued, expires in [('1000', '1001'), ('1000', '1300')]:
            facts = valid.copy()
            facts[4] = issued
            facts[5] = expires
            self.assertEqual(
                key.enrollment_renewal_proof(*facts)['envelope']['key_fingerprint'],
                key.key_fingerprint,
            )

    def test_receipt_proof_matches_fixed_cross_runtime_vector(self):
        seed = '07' * 32
        public = 'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c'
        path = self.directory / 'device-ed25519.key'
        path.write_bytes(DeviceKey._text(public, seed))
        path.chmod(0o600)
        key = DeviceKey.load_or_create(self.directory)
        proof = key.receipt_proof(
            '00000000-0000-0000-0000-000000000201',
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000101',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            'b' * 64,
            'succeeded',
            '1100',
        )
        envelope = {
            'receipt_id': '00000000-0000-0000-0000-000000000201',
            'tenant_id': '00000000-0000-0000-0000-000000000001',
            'command_id': '00000000-0000-0000-0000-000000000101',
            'asset_id': '00000000-0000-0000-0000-000000000002',
            'enrollment_id': '00000000-0000-0000-0000-000000000003',
            'nonce': 'b' * 64,
            'outcome': 'succeeded',
            'receipted_at': '1100',
        }
        self.assertEqual(proof, {
            'envelope': envelope,
            'signature_hex': '064fb5dac93d4ff2fd4220c7b945b7ccf2f0150d38cdcb43b5baa5bbebf33afe'
                             '0035cdae2453a7be3a20ba73fe0665daa7ff9d58d028ad95cf60fd87c5fe1006',
        })
        canonical = (
            'DUTIVA-SENTINEL-RECEIPT-V1\n'
            '00000000-0000-0000-0000-000000000201\n'
            '00000000-0000-0000-0000-000000000001\n'
            '00000000-0000-0000-0000-000000000101\n'
            '00000000-0000-0000-0000-000000000002\n'
            '00000000-0000-0000-0000-000000000003\n'
            + 'b' * 64 + '\n'
            + 'succeeded\n1100\n'
        ).encode('ascii')
        self.assertEqual(
            hashlib.sha256(canonical).hexdigest(),
            '4ca1f0993f71733d2179cfb6a3d9e3563d75294ab674939e7ee5a86c239918ce',
        )

    def test_receipt_proof_refuses_malformed_facts_and_outcomes(self):
        key = DeviceKey.load_or_create(self.directory)
        valid = [
            '00000000-0000-0000-0000-000000000201',
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000101',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            'b' * 64,
            'succeeded',
            '1100',
        ]
        for index, bad in [
            (0, 'not-a-uuid'),
            (1, 'A0000000-0000-0000-0000-000000000001'),
            (2, ''),
            (3, '00000000-0000-0000-0000-00000000000Z'),
            (4, '00000000-0000-0000-0000-000000000003\n'),
            (5, 'B' * 64),
            (5, 'b' * 63),
            (6, 'verified'),
            (6, 'Succeeded'),
            (6, ''),
            (6, ['succeeded']),
            (7, '01100'),
            (7, 1100),
            (7, '0'),
            (7, '1' * 16),
        ]:
            facts = valid.copy()
            facts[index] = bad
            with self.assertRaises(ValueError):
                key.receipt_proof(*facts)
        for outcome in ('refused', 'succeeded', 'failed', 'partial', 'unknown'):
            facts = valid.copy()
            facts[6] = outcome
            self.assertEqual(key.receipt_proof(*facts)['envelope']['outcome'], outcome)
        for timestamp in ('1', '9' + '0' * 14):
            facts = valid.copy()
            facts[7] = timestamp
            self.assertEqual(key.receipt_proof(*facts)['envelope']['receipted_at'], timestamp)

    def test_device_key_refuses_inconsistent_or_malformed_file(self):
        seed = '0c' * 32
        public = '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d'
        path = self.directory / 'device-ed25519.key'
        original = DeviceKey._text(public, seed)
        for raw in [
            original.replace(seed[:2].encode('ascii'), b'00', 1),
            original.replace(public[:2].encode('ascii'), b'00', 1),
            original + b'x',
            original[:-1],
            original[:20] + b'\xff' + original[21:],
        ]:
            path.write_bytes(raw)
            path.chmod(0o600)
            with self.assertRaises(ValueError):
                DeviceKey.load_or_create(self.directory)

    def test_device_key_private_storage_and_symlink_refused(self):
        key = DeviceKey.load_or_create(self.directory)
        path = self.directory / 'device-ed25519.key'
        path.chmod(0o644)
        with self.assertRaises(PermissionError):
            DeviceKey.load_or_create(self.directory)
        path.chmod(0o600)
        self.assertEqual(DeviceKey.load_or_create(self.directory).public_key_hex, key.public_key_hex)
        with tempfile.TemporaryDirectory() as other:
            target = Path(other) / 'untouched'
            target.write_bytes(path.read_bytes())
            path.unlink()
            path.symlink_to(target)
            with self.assertRaises(OSError):
                DeviceKey.load_or_create(self.directory)

    def test_reopen_and_interruption(self):
        self.assertTrue(self.journal.begin_fixture('command', self.digest))
        restarted = Journal(self.directory)
        self.assertEqual(restarted.recover_after_restart(), 1)
        self.assertEqual(restarted.state('command'), 'unknown')
        self.assertEqual(restarted.recover_after_restart(), 0)
        self.assertFalse(restarted.begin_fixture('other', self.digest))
        self.assertTrue(restarted.record_observation_fixture('command', self.digest, True))
        self.assertTrue(restarted.begin_fixture('other', self.digest))

    def test_replay_and_exact_observation(self):
        self.assertTrue(self.journal.begin_fixture('command', self.digest))
        self.assertFalse(self.journal.begin_fixture('command', 'b' * 64))
        self.assertFalse(self.journal.record_observation_fixture('command', 'b' * 64, True))
        self.assertFalse(self.journal.record_observation_fixture('command', self.digest, False))
        self.assertEqual(self.journal.state('command'), 'applying')
        self.assertTrue(self.journal.record_observation_fixture('command', self.digest, True))
        self.assertFalse(self.journal.begin_fixture('command', self.digest))
        self.assertFalse(self.journal.record_observation_fixture('command', self.digest, True))

    def test_offboarding_persists_and_blocks_commands(self):
        offboarding_digest = 'c' * 64
        self.assertTrue(self.journal.begin_offboarding_fixture(offboarding_digest))
        self.assertEqual(self.journal.offboarding_state(), 'offboarding')
        self.assertFalse(self.journal.begin_fixture('command', self.digest))
        restarted = Journal(self.directory)
        self.assertEqual(restarted.offboarding_state(), 'offboarding')
        self.assertTrue(restarted.begin_offboarding_fixture(offboarding_digest))
        self.assertFalse(restarted.begin_offboarding_fixture('d' * 64))
        self.assertFalse(restarted.record_offboarding_observation_fixture(offboarding_digest, False))
        self.assertTrue(restarted.record_offboarding_observation_fixture(offboarding_digest, True))
        self.assertEqual(restarted.offboarding_state(), 'offboarded')
        self.assertFalse(restarted.begin_fixture('command', self.digest))
        self.assertTrue(restarted.begin_offboarding_fixture(offboarding_digest))
        self.assertTrue(restarted.record_offboarding_observation_fixture(offboarding_digest, True))
        self.assertFalse(restarted.begin_offboarding_fixture('d' * 64))

    def test_offboarding_recovers_unknown_and_exact_retry_finishes(self):
        offboarding_digest = 'c' * 64
        self.assertTrue(self.journal.begin_fixture('command', self.digest))
        self.assertFalse(self.journal.begin_offboarding_fixture(offboarding_digest))
        self.assertTrue(self.journal.record_observation_fixture('command', self.digest, True))
        self.assertTrue(self.journal.begin_offboarding_fixture(offboarding_digest))
        restarted = Journal(self.directory)
        self.assertEqual(restarted.recover_after_restart(), 1)
        self.assertEqual(restarted.offboarding_state(), 'unknown')
        self.assertFalse(restarted.begin_fixture('other', self.digest))
        self.assertTrue(restarted.begin_offboarding_fixture(offboarding_digest))
        self.assertFalse(restarted.record_offboarding_observation_fixture(offboarding_digest, False))
        self.assertEqual(restarted.offboarding_state(), 'unknown')
        self.assertTrue(restarted.record_offboarding_observation_fixture(offboarding_digest, True))
        self.assertEqual(restarted.offboarding_state(), 'offboarded')

    def test_invalid_offboarding_digest(self):
        for digest in ('bad', '', None):
            with self.assertRaises(ValueError):
                self.journal.begin_offboarding_fixture(digest)
            with self.assertRaises(ValueError):
                self.journal.record_offboarding_observation_fixture(digest, True)

    def test_private_storage(self):
        self.assertEqual(self.journal.path.stat().st_mode & 0o777, 0o600)
        self.directory.chmod(0o755)
        with self.assertRaises(PermissionError):
            Journal(self.directory)
        self.directory.chmod(0o700)
        self.journal.path.chmod(0o644)
        with self.assertRaises(PermissionError):
            Journal(self.directory)

    def test_symlink_refused(self):
        with tempfile.TemporaryDirectory() as other:
            target = Path(other) / 'untouched'
            target.write_text('sentinel')
            self.journal.path.unlink()
            self.journal.path.symlink_to(target)
            with self.assertRaises(OSError):
                Journal(self.directory)
            self.assertEqual(target.read_text(), 'sentinel')

    def test_invalid_identifier_and_digest(self):
        for command, digest in [('../escape', self.digest), ('ok', 'bad'), ('', self.digest)]:
            with self.assertRaises(ValueError):
                self.journal.begin_fixture(command, digest)


if __name__ == '__main__':
    unittest.main(verbosity=2)
