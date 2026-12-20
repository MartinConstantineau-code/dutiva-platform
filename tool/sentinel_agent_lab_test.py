"""Agent lab tests. No privileged operations or live target."""
import hashlib
import json
import multiprocessing
import os
import platform
import sqlite3
import threading
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from concurrent.futures import ThreadPoolExecutor
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from sentinel_agent_lab import (
    DeviceKey, Journal, discover, valid_status_proof, verified_command_digest,
)


def device_public_key(directory):
    """Multiprocessing worker: load one lab key and return only its public hex."""
    return DeviceKey.load_or_create(directory).public_key_hex


COMMAND_ORDER = (
    'key_id', 'command_id', 'tenant_id', 'asset_id', 'enrollment_id', 'actor_id',
    'grant_id', 'approval_id', 'capability', 'policy_version', 'parameters_sha256',
    'issued_at', 'expires_at',
)


def signed_command(payload, command='00000000-0000-0000-0000-000000000101'):
    """Independently sign one small command fixture with the cross-runtime key."""
    envelope = {
        'key_id': 'fixture-key',
        'command_id': command,
        'tenant_id': '00000000-0000-0000-0000-000000000001',
        'asset_id': '00000000-0000-0000-0000-000000000002',
        'enrollment_id': '00000000-0000-0000-0000-000000000003',
        'actor_id': '00000000-0000-0000-0000-000000000004',
        'grant_id': '00000000-0000-0000-0000-000000000005',
        'approval_id': '00000000-0000-0000-0000-000000000006',
        'capability': 'host_firewall',
        'policy_version': '1',
        'parameters_sha256': hashlib.sha256(payload).hexdigest(),
        'issued_at': '1000',
        'expires_at': '1300',
    }
    private = Ed25519PrivateKey.from_private_bytes(bytes(range(32)))
    canonical = (
        'DUTIVA-SENTINEL-COMMAND-V1\n'
        + '\n'.join(envelope[field] for field in COMMAND_ORDER) + '\n'
    ).encode('ascii')
    return (
        envelope,
        payload.hex(),
        private.sign(canonical).hex(),
        private.public_key().public_bytes_raw().hex(),
    )


def begin_verified_command_worker(arguments):
    """Multiprocessing worker: begin one verified command in a fresh journal."""
    directory, facts = arguments
    return Journal(directory).begin_verified_command(*facts, 1100)



def prepare_rotation_worker(arguments):
    """Multiprocessing worker: prepare one rotation in a fresh lab view."""
    directory, facts = arguments
    return DeviceKey.prepare_rotation(directory, *facts)



def prepare_renewal_worker(arguments):
    """Multiprocessing worker: prepare one renewal in a fresh lab view."""
    directory, facts = arguments
    return DeviceKey.prepare_renewal(directory, *facts)


def prepare_receipt_worker(arguments):
    """Multiprocessing worker: prepare one receipt in a fresh lab view."""
    directory, facts = arguments
    return DeviceKey.prepare_receipt(directory, *facts)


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

    def test_enrollment_status_proof_matches_fixed_cross_runtime_vector(self):
        seed = '0c' * 32
        public = '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d'
        path = self.directory / 'device-ed25519.key'
        path.write_bytes(DeviceKey._text(public, seed))
        path.chmod(0o600)
        key = DeviceKey.load_or_create(self.directory)
        proof = key.enrollment_status_proof(
            '00000000-0000-0000-0000-000000000601',
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            '1000',
            '1300',
        )
        envelope = {
            'status_id': '00000000-0000-0000-0000-000000000601',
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
            'signature_hex': 'e67b8604e58336b6ce158a26e08f02b4da2a54c0bd609327b2a7ac0edda2b3d6'
                             'aec05a320bd3ac11fa99b0896d2c0757182eb2545c917b62754fc27d556fae03',
        })
        self.assertTrue(valid_status_proof(proof))
        canonical = (
            'DUTIVA-SENTINEL-ENROLLMENT-STATUS-V1\n'
            '00000000-0000-0000-0000-000000000601\n'
            '00000000-0000-0000-0000-000000000001\n'
            '00000000-0000-0000-0000-000000000002\n'
            '00000000-0000-0000-0000-000000000003\n'
            'ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207\n'
            '1000\n1300\n'
        ).encode('ascii')
        self.assertEqual(
            hashlib.sha256(canonical).hexdigest(),
            '87bb789e02bf7c32579c78d781448b1e22bb9bdf01a035c4703f018db6394b83',
        )
        tampered = dict(proof, envelope=dict(envelope, tenant_id=envelope['asset_id']))
        self.assertFalse(valid_status_proof(tampered))

    def test_enrollment_status_proof_refuses_malformed_facts_and_windows(self):
        key = DeviceKey.load_or_create(self.directory)
        valid = [
            '00000000-0000-0000-0000-000000000601',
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
                key.enrollment_status_proof(*facts)
        for issued, expires in [('1000', '1000'), ('1000', '1301'), ('1300', '1000')]:
            facts = valid.copy()
            facts[4] = issued
            facts[5] = expires
            with self.assertRaises(ValueError):
                key.enrollment_status_proof(*facts)

    def test_enrollment_rotation_proof_matches_fixed_cross_runtime_vector(self):
        old_key = DeviceKey(Ed25519PrivateKey.from_private_bytes(bytes([12]) * 32))
        new_key = DeviceKey(Ed25519PrivateKey.from_private_bytes(bytes([13]) * 32))
        proof = old_key.enrollment_rotation_proof(
            new_key,
            '00000000-0000-0000-0000-000000000501',
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            '00000000-0000-0000-0000-000000000004',
            'a' * 64,
            '1000',
            '1300',
        )
        envelope = {
            'rotation_id': '00000000-0000-0000-0000-000000000501',
            'tenant_id': '00000000-0000-0000-0000-000000000001',
            'asset_id': '00000000-0000-0000-0000-000000000002',
            'enrollment_id': '00000000-0000-0000-0000-000000000003',
            'invitation_id': '00000000-0000-0000-0000-000000000004',
            'old_key_fingerprint': 'ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207',
            'new_key_fingerprint': 'defe6330f78fcc11efd0fb28614f0d29d7b60d6e66c25c1c5b0f98fe505fc8bb',
            'token_digest': 'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb',
            'issued_at': '1000',
            'expires_at': '1300',
        }
        self.assertEqual(proof, {
            'envelope': envelope,
            'token': 'a' * 64,
            'old_public_key_hex': '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d',
            'old_signature_hex': '16e2722b8e54338c9fb94ff4d851ea393f903094a2393dd7380573afa73fc3bb'
                                 'a31395901c1635b0085623cf357e06ac8a5ace6cc67e89584f2d86ebb7b1c907',
            'new_public_key_hex': '91a28a0b74381593a4d9469579208926afc8ad82c8839b7644359b9eba9a4b3a',
            'new_signature_hex': '847e81c6d819f9b92398009b5d320fe962a31380137b9e593b7c3356c575ec18'
                                 '877bd01e0c2438506a84d38252f2c98de552e0cb90ae7d3102bede03c943f30d',
        })
        canonical = (
            'DUTIVA-SENTINEL-ENROLLMENT-ROTATION-V1\n'
            '00000000-0000-0000-0000-000000000501\n'
            '00000000-0000-0000-0000-000000000001\n'
            '00000000-0000-0000-0000-000000000002\n'
            '00000000-0000-0000-0000-000000000003\n'
            '00000000-0000-0000-0000-000000000004\n'
            'ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207\n'
            'defe6330f78fcc11efd0fb28614f0d29d7b60d6e66c25c1c5b0f98fe505fc8bb\n'
            'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb\n'
            '1000\n1300\n'
        ).encode('ascii')
        self.assertEqual(
            hashlib.sha256(canonical).hexdigest(),
            '003bbc9f9b720b16f569e9958cbdb478d68dbdf37f8ac273e83bb58eebc52b23',
        )

    def test_enrollment_rotation_proof_refuses_malformed_facts_and_same_key(self):
        old_key = DeviceKey.load_or_create(self.directory)
        new_key = DeviceKey(Ed25519PrivateKey.from_private_bytes(bytes([13]) * 32))
        valid = [
            new_key,
            '00000000-0000-0000-0000-000000000501',
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            '00000000-0000-0000-0000-000000000004',
            'a' * 64,
            '1000',
            '1300',
        ]
        for index, bad in [
            (0, old_key),
            (0, object()),
            (1, 'not-a-uuid'),
            (2, 'A0000000-0000-0000-0000-000000000001'),
            (3, ''),
            (4, '00000000-0000-0000-0000-00000000000Z'),
            (5, '00000000-0000-0000-0000-000000000004\n'),
            (6, 'a' * 63),
            (6, 'A' * 64),
            (6, 1),
            (7, '01000'),
            (7, 1000),
            (8, '0'),
        ]:
            facts = valid.copy()
            facts[index] = bad
            with self.assertRaises(ValueError):
                old_key.enrollment_rotation_proof(*facts)
        for issued, expires in [('1000', '1000'), ('1000', '1301'), ('1300', '1000')]:
            facts = valid.copy()
            facts[7] = issued
            facts[8] = expires
            with self.assertRaises(ValueError):
                old_key.enrollment_rotation_proof(*facts)
        for issued, expires in [('1000', '1001'), ('1000', '1300')]:
            facts = valid.copy()
            facts[7] = issued
            facts[8] = expires
            proof = old_key.enrollment_rotation_proof(*facts)
            self.assertEqual(proof['envelope']['new_key_fingerprint'], new_key.key_fingerprint)

    def rotation_facts(self, token='a' * 64):
        return [
            '00000000-0000-0000-0000-000000000501',
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            '00000000-0000-0000-0000-000000000004',
            token,
            '1000',
            '1300',
        ]

    def test_rotation_prepare_is_exact_retry_and_converges(self):
        current = DeviceKey.load_or_create(self.directory)
        facts = self.rotation_facts()
        proof = DeviceKey.prepare_rotation(self.directory, *facts)
        state = self.directory / 'device-ed25519.rotation'
        self.assertEqual(state.stat().st_mode & 0o777, 0o600)
        self.assertEqual(proof['envelope']['old_key_fingerprint'], current.key_fingerprint)
        self.assertNotEqual(proof['envelope']['new_key_fingerprint'], current.key_fingerprint)
        self.assertEqual(DeviceKey.prepare_rotation(self.directory, *facts), proof)
        self.assertEqual(DeviceKey.pending_rotation_proof(self.directory), proof)
        conflicting = facts.copy()
        conflicting[5] = 'b' * 64
        with self.assertRaises(RuntimeError):
            DeviceKey.prepare_rotation(self.directory, *conflicting)

    def test_rotation_prepare_race_converges_across_processes(self):
        facts = self.rotation_facts()
        process_directory = self.directory / 'process-race'
        process_directory.mkdir()
        process_directory.chmod(0o700)
        DeviceKey.load_or_create(process_directory)
        with multiprocessing.Pool(3) as pool:
            proofs = pool.map(prepare_rotation_worker, [(process_directory, facts)] * 3)
        self.assertEqual(len({json.dumps(proof, sort_keys=True) for proof in proofs}), 1)
        self.assertEqual(len({proof['envelope']['new_key_fingerprint'] for proof in proofs}), 1)

    def test_rotation_commit_replaces_key_only_for_exact_acceptance(self):
        current = DeviceKey.load_or_create(self.directory)
        facts = self.rotation_facts()
        proof = DeviceKey.prepare_rotation(self.directory, *facts)
        outcome = {
            'status': 'rotated',
            'rotation_id': facts[0],
            'new_key_fingerprint': proof['envelope']['new_key_fingerprint'],
            'rotated_at': '2026-12-20T00:00:00.000Z',
        }
        wrong = dict(outcome, rotation_id='00000000-0000-0000-0000-000000000502')
        with self.assertRaises(ValueError):
            DeviceKey.commit_rotation(self.directory, wrong)
        with self.assertRaises(ValueError):
            DeviceKey.commit_rotation(self.directory, dict(outcome, rotated_at='not-a-time'))
        self.assertTrue((self.directory / 'device-ed25519.rotation').exists())
        self.assertEqual(DeviceKey.load_or_create(self.directory).key_fingerprint, current.key_fingerprint)
        committed = DeviceKey.commit_rotation(self.directory, outcome)
        self.assertEqual(committed.key_fingerprint, proof['envelope']['new_key_fingerprint'])
        self.assertFalse((self.directory / 'device-ed25519.rotation').exists())
        self.assertEqual((self.directory / 'device-ed25519.key').stat().st_mode & 0o777, 0o600)
        self.assertEqual(DeviceKey.load_or_create(self.directory).key_fingerprint, committed.key_fingerprint)
        self.assertEqual(DeviceKey.commit_rotation(self.directory, outcome).key_fingerprint, committed.key_fingerprint)
        with self.assertRaises(ValueError):
            DeviceKey.commit_rotation(self.directory, dict(outcome, status='unknown'))

    def test_rotation_abort_discards_only_the_matching_pending_replacement(self):
        current = DeviceKey.load_or_create(self.directory)
        facts = self.rotation_facts()
        DeviceKey.prepare_rotation(self.directory, *facts)
        with self.assertRaises(ValueError):
            DeviceKey.abort_rotation(self.directory, '00000000-0000-0000-0000-000000000502')
        self.assertTrue((self.directory / 'device-ed25519.rotation').exists())
        self.assertTrue(DeviceKey.abort_rotation(self.directory, facts[0]))
        self.assertFalse((self.directory / 'device-ed25519.rotation').exists())
        self.assertEqual(DeviceKey.load_or_create(self.directory).key_fingerprint, current.key_fingerprint)
        self.assertFalse(DeviceKey.abort_rotation(self.directory, facts[0]))

    def test_rotation_recovery_reports_pending_committed_and_inconsistent_states(self):
        self.assertEqual(DeviceKey.recover_rotation(self.directory), 'none')
        DeviceKey.load_or_create(self.directory)
        facts = self.rotation_facts()
        proof = DeviceKey.prepare_rotation(self.directory, *facts)
        state = self.directory / 'device-ed25519.rotation'
        self.assertEqual(DeviceKey.recover_rotation(self.directory), 'pending')
        outcome = {
            'status': 'rotated',
            'rotation_id': facts[0],
            'new_key_fingerprint': proof['envelope']['new_key_fingerprint'],
            'rotated_at': '2026-12-20T00:00:00.000Z',
        }
        interrupted = state.read_bytes()
        committed = DeviceKey.commit_rotation(self.directory, outcome)
        self.assertFalse(state.exists())
        state.write_bytes(interrupted)
        state.chmod(0o600)
        self.assertEqual(DeviceKey.recover_rotation(self.directory), 'committed')
        self.assertFalse(state.exists())
        self.assertEqual(DeviceKey.load_or_create(self.directory).key_fingerprint, committed.key_fingerprint)

    def test_rotation_refuses_malformed_or_inconsistent_pending_state(self):
        DeviceKey.load_or_create(self.directory)
        facts = self.rotation_facts()
        DeviceKey.prepare_rotation(self.directory, *facts)
        state = self.directory / 'device-ed25519.rotation'
        state.write_text('{not json', encoding='utf-8')
        state.chmod(0o600)
        self.assertEqual(DeviceKey.recover_rotation(self.directory), 'inconsistent')
        with self.assertRaises(RuntimeError):
            DeviceKey.pending_rotation_proof(self.directory)
        with self.assertRaises(RuntimeError):
            DeviceKey.prepare_rotation(self.directory, *facts)

    def test_rotation_recovery_removes_orphaned_owner_only_temp_files(self):
        DeviceKey.load_or_create(self.directory)
        orphan = self.directory / '.device-ed25519.rotation.orphaned'
        orphan.write_text('replacement seed material', encoding='utf-8')
        orphan.chmod(0o600)
        self.assertEqual(DeviceKey.recover_rotation(self.directory), 'none')
        self.assertFalse(orphan.exists())

    def test_rotation_refuses_pending_state_for_a_different_active_key(self):
        DeviceKey.load_or_create(self.directory)
        facts = self.rotation_facts()
        proof = DeviceKey.prepare_rotation(self.directory, *facts)
        replacement = Ed25519PrivateKey.from_private_bytes(bytes([15]) * 32)
        public = replacement.public_key().public_bytes_raw().hex()
        key_path = self.directory / 'device-ed25519.key'
        key_path.write_bytes(DeviceKey._text(public, '0f' * 32))
        key_path.chmod(0o600)
        outcome = {
            'status': 'rotated',
            'rotation_id': facts[0],
            'new_key_fingerprint': proof['envelope']['new_key_fingerprint'],
            'rotated_at': '2026-12-20T00:00:00.000Z',
        }
        self.assertEqual(DeviceKey.recover_rotation(self.directory), 'inconsistent')
        for operation in (
            lambda: DeviceKey.pending_rotation_proof(self.directory),
            lambda: DeviceKey.prepare_rotation(self.directory, *facts),
            lambda: DeviceKey.commit_rotation(self.directory, outcome),
            lambda: DeviceKey.abort_rotation(self.directory, facts[0]),
        ):
            with self.assertRaises(RuntimeError):
                operation()
        self.assertTrue((self.directory / 'device-ed25519.rotation').exists())
        self.assertEqual(DeviceKey.load_or_create(self.directory).public_key_hex, public)

    def test_rotation_refuses_tampered_or_loose_pending_state(self):
        DeviceKey.load_or_create(self.directory)
        facts = self.rotation_facts()
        DeviceKey.prepare_rotation(self.directory, *facts)
        state = self.directory / 'device-ed25519.rotation'
        parsed = json.loads(state.read_text(encoding='utf-8'))
        signature = parsed['proof']['new_signature_hex']
        parsed['proof']['new_signature_hex'] = ('0' if signature[0] != '0' else '1') + signature[1:]
        state.write_text(json.dumps(parsed, sort_keys=True, separators=(',', ':')) + '\n', encoding='utf-8')
        state.chmod(0o600)
        self.assertEqual(DeviceKey.recover_rotation(self.directory), 'inconsistent')
        with self.assertRaises(RuntimeError):
            DeviceKey.pending_rotation_proof(self.directory)
        state.unlink()
        facts[0] = '00000000-0000-0000-0000-000000000502'
        DeviceKey.prepare_rotation(self.directory, *facts)
        state.chmod(0o640)
        self.assertEqual(DeviceKey.recover_rotation(self.directory), 'inconsistent')
        with self.assertRaises(RuntimeError):
            DeviceKey.pending_rotation_proof(self.directory)

    def renewal_facts(self):
        return [
            '00000000-0000-0000-0000-000000000401',
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            '1000',
            '1300',
        ]

    def renewal_outcome(self, facts, through='2026-12-21T00:00:00.000Z'):
        return {'status': 'renewed', 'renewal_id': facts[0], 'renewed_through': through}

    def test_renewal_prepare_is_exact_retry_and_converges(self):
        current = DeviceKey.load_or_create(self.directory)
        facts = self.renewal_facts()
        proof = DeviceKey.prepare_renewal(self.directory, *facts)
        state = self.directory / 'device-ed25519.renewal'
        self.assertEqual(state.stat().st_mode & 0o777, 0o600)
        self.assertEqual(proof['envelope']['key_fingerprint'], current.key_fingerprint)
        self.assertEqual(DeviceKey.prepare_renewal(self.directory, *facts), proof)
        self.assertEqual(DeviceKey.pending_renewal_proof(self.directory), proof)
        conflicting = facts.copy()
        conflicting[0] = '00000000-0000-0000-0000-000000000402'
        with self.assertRaises(RuntimeError):
            DeviceKey.prepare_renewal(self.directory, *conflicting)

    def test_renewal_prepare_race_converges_across_processes(self):
        facts = self.renewal_facts()
        process_directory = self.directory / 'renewal-process-race'
        process_directory.mkdir()
        process_directory.chmod(0o700)
        DeviceKey.load_or_create(process_directory)
        with multiprocessing.Pool(3) as pool:
            proofs = pool.map(prepare_renewal_worker, [(process_directory, facts)] * 3)
        self.assertEqual(len({json.dumps(proof, sort_keys=True) for proof in proofs}), 1)

    def test_renewal_commit_removes_state_only_for_exact_acceptance(self):
        DeviceKey.load_or_create(self.directory)
        facts = self.renewal_facts()
        DeviceKey.prepare_renewal(self.directory, *facts)
        outcome = self.renewal_outcome(facts)
        wrong = dict(outcome, renewal_id='00000000-0000-0000-0000-000000000402')
        with self.assertRaises(ValueError):
            DeviceKey.commit_renewal(self.directory, wrong)
        with self.assertRaises(ValueError):
            DeviceKey.commit_renewal(self.directory, dict(outcome, renewed_through='not-a-time'))
        self.assertTrue((self.directory / 'device-ed25519.renewal').exists())
        self.assertEqual(DeviceKey.commit_renewal(self.directory, outcome), outcome['renewed_through'])
        self.assertFalse((self.directory / 'device-ed25519.renewal').exists())
        self.assertEqual(DeviceKey.commit_renewal(self.directory, outcome), outcome['renewed_through'])
        with self.assertRaises(ValueError):
            DeviceKey.commit_renewal(self.directory, dict(outcome, status='unknown'))

    def test_enrollment_schedule_records_server_expiry_and_exact_retry(self):
        organization = '00000000-0000-0000-0000-000000000001'
        asset = '00000000-0000-0000-0000-000000000002'
        enrollment = '00000000-0000-0000-0000-000000000003'
        outcome = {
            'status': 'enrolled',
            'enrollment_id': enrollment,
            'enrolled_through': '2026-01-31T00:00:00Z',
        }
        schedule = DeviceKey.record_enrollment_schedule(
            self.directory, organization, asset, outcome)
        self.assertEqual(schedule, {
            'version': 'DUTIVA-SENTINEL-ENROLLMENT-SCHEDULE-V1',
            'tenant_id': organization,
            'asset_id': asset,
            'enrollment_id': enrollment,
            'renewed_through': '2026-01-31T00:00:00Z',
        })
        self.assertEqual(
            DeviceKey.record_enrollment_schedule(self.directory, organization, asset, outcome),
            schedule)
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory), schedule)
        self.assertEqual((self.directory / 'device-ed25519.enrollment').stat().st_mode & 0o777, 0o600)

    def test_enrollment_schedule_is_monotonic_and_scope_bound(self):
        organization = '00000000-0000-0000-0000-000000000001'
        asset = '00000000-0000-0000-0000-000000000002'
        enrollment = '00000000-0000-0000-0000-000000000003'
        initial = {
            'status': 'enrolled',
            'enrollment_id': enrollment,
            'enrolled_through': '2026-01-31T00:00:00Z',
        }
        first = DeviceKey.record_enrollment_schedule(self.directory, organization, asset, initial)
        older = dict(initial, enrolled_through='2026-01-01T00:00:00Z')
        self.assertEqual(
            DeviceKey.record_enrollment_schedule(self.directory, organization, asset, older), first)
        newer = dict(initial, enrolled_through='2026-02-15T00:00:00Z')
        updated = DeviceKey.record_enrollment_schedule(self.directory, organization, asset, newer)
        self.assertEqual(updated['renewed_through'], '2026-02-15T00:00:00Z')
        for changed in (
            dict(initial, enrollment_id='00000000-0000-0000-0000-000000000099'),
            dict(initial, status='renewed'),
            dict(initial, enrolled_through='not-a-time'),
        ):
            with self.assertRaises((RuntimeError, ValueError)):
                DeviceKey.record_enrollment_schedule(self.directory, organization, asset, changed)
        other_asset = '00000000-0000-0000-0000-000000000009'
        with self.assertRaises(RuntimeError):
            DeviceKey.record_enrollment_schedule(self.directory, organization, other_asset, initial)

    def test_renewal_commit_updates_schedule_before_retry_state_is_cleared(self):
        organization = '00000000-0000-0000-0000-000000000001'
        asset = '00000000-0000-0000-0000-000000000002'
        enrollment = '00000000-0000-0000-0000-000000000003'
        renewal = '00000000-0000-0000-0000-000000000004'
        DeviceKey.load_or_create(self.directory)
        DeviceKey.prepare_renewal(
            self.directory, renewal, organization, asset, enrollment, '1000', '1100')
        outcome = {
            'status': 'renewed',
            'renewal_id': renewal,
            'renewed_through': '2026-02-15T00:00:00Z',
        }
        self.assertEqual(DeviceKey.commit_renewal(self.directory, outcome), outcome['renewed_through'])
        schedule = DeviceKey.enrollment_schedule(self.directory)
        self.assertEqual(schedule['tenant_id'], organization)
        self.assertEqual(schedule['asset_id'], asset)
        self.assertEqual(schedule['enrollment_id'], enrollment)
        self.assertEqual(schedule['renewed_through'], outcome['renewed_through'])
        self.assertFalse((self.directory / 'device-ed25519.renewal').exists())
        self.assertEqual(DeviceKey.commit_renewal(self.directory, outcome), outcome['renewed_through'])
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory), schedule)

    def test_enrollment_schedule_and_renewal_commit_converge_under_threads(self):
        organization = '00000000-0000-0000-0000-000000000001'
        asset = '00000000-0000-0000-0000-000000000002'
        enrollment = '00000000-0000-0000-0000-000000000003'
        renewal = '00000000-0000-0000-0000-000000000004'
        enrolled = {
            'status': 'enrolled',
            'enrollment_id': enrollment,
            'enrolled_through': '2026-01-31T00:00:00Z',
        }
        with ThreadPoolExecutor(max_workers=4) as pool:
            recorded = list(pool.map(
                lambda _: DeviceKey.record_enrollment_schedule(
                    self.directory, organization, asset, enrolled),
                range(4)))
        self.assertTrue(all(item == recorded[0] for item in recorded))
        DeviceKey.load_or_create(self.directory)
        DeviceKey.prepare_renewal(
            self.directory, renewal, organization, asset, enrollment, '1000', '1100')
        outcome = {
            'status': 'renewed',
            'renewal_id': renewal,
            'renewed_through': '2026-02-15T00:00:00Z',
        }
        with ThreadPoolExecutor(max_workers=4) as pool:
            committed = list(pool.map(
                lambda _: DeviceKey.commit_renewal(self.directory, outcome), range(4)))
        self.assertEqual(committed, [outcome['renewed_through']] * 4)
        self.assertFalse((self.directory / 'device-ed25519.renewal').exists())
        self.assertEqual(
            DeviceKey.enrollment_schedule(self.directory)['renewed_through'],
            outcome['renewed_through'])

    def test_enrollment_schedule_fails_closed_and_cleans_orphans(self):
        organization = '00000000-0000-0000-0000-000000000001'
        asset = '00000000-0000-0000-0000-000000000002'
        enrollment = '00000000-0000-0000-0000-000000000003'
        path = self.directory / 'device-ed25519.enrollment'
        orphan = self.directory / '.device-ed25519.enrollment.orphaned'
        orphan.write_text('partial')
        orphan.chmod(0o600)
        self.assertIsNone(DeviceKey.enrollment_schedule(self.directory))
        self.assertFalse(orphan.exists())
        outcome = {
            'status': 'enrolled',
            'enrollment_id': enrollment,
            'enrolled_through': '2026-01-31T00:00:00Z',
        }
        DeviceKey.record_enrollment_schedule(self.directory, organization, asset, outcome)
        path.write_text('{')
        with self.assertRaises(RuntimeError):
            DeviceKey.enrollment_schedule(self.directory)
        path.unlink()
        DeviceKey.record_enrollment_schedule(self.directory, organization, asset, outcome)
        path.chmod(0o644)
        with self.assertRaises(RuntimeError):
            DeviceKey.record_enrollment_schedule(self.directory, organization, asset, outcome)

    def test_renewal_commit_refuses_conflicting_schedule_before_mutation(self):
        organization = '00000000-0000-0000-0000-000000000001'
        asset = '00000000-0000-0000-0000-000000000002'
        enrollment = '00000000-0000-0000-0000-000000000003'
        other_enrollment = '00000000-0000-0000-0000-000000000099'
        renewal = '00000000-0000-0000-0000-000000000004'
        DeviceKey.load_or_create(self.directory)
        enrolled = {
            'status': 'enrolled',
            'enrollment_id': other_enrollment,
            'enrolled_through': '2026-01-31T00:00:00Z',
        }
        initial = DeviceKey.record_enrollment_schedule(
            self.directory, organization, asset, enrolled)
        DeviceKey.prepare_renewal(
            self.directory, renewal, organization, asset, enrollment, '1000', '1100')
        outcome = {
            'status': 'renewed',
            'renewal_id': renewal,
            'renewed_through': '2026-02-15T00:00:00Z',
        }
        with self.assertRaises(RuntimeError):
            DeviceKey.commit_renewal(self.directory, outcome)
        self.assertTrue((self.directory / 'device-ed25519.renewal').exists())
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory), initial)

    def command_work_fixture(self):
        envelope, payload_hex, signature_hex, signer_public = signed_command(
            b'DUTIVA-SENTINEL-HOST-FIREWALL-V1\nfixture\n')
        key = DeviceKey.load_or_create(self.directory)
        signer_fingerprint = hashlib.sha256(bytes.fromhex(signer_public)).hexdigest()
        DeviceKey.record_signer_trust(
            self.directory, envelope['tenant_id'], envelope['key_id'],
            signer_public, signer_fingerprint)
        return envelope, {
            'envelope': envelope,
            'signature_hex': signature_hex,
            'parameters_hex': payload_hex,
            'device_public_key_hex': key.public_key_hex,
            'device_key_fingerprint': key.key_fingerprint,
            'signer_public_key_hex': signer_public,
            'signer_key_fingerprint': signer_fingerprint,
        }

    def record_command_schedule(self, envelope):
        outcome = {
            'status': 'enrolled',
            'enrollment_id': envelope['enrollment_id'],
            'enrolled_through': '2026-01-31T00:00:00Z',
        }
        DeviceKey.record_enrollment_schedule(
            self.directory, envelope['tenant_id'], envelope['asset_id'], outcome)

    def test_loopback_firewall_parameters_require_the_exact_policy_format(self):
        import sentinel_agent_lab
        valid = (
            'DUTIVA-SENTINEL-HOST-FIREWALL-V1\n'
            'loopback_service_drop\n'
            'service_port=41001\n'
            'management_port=41002\n'
        ).encode('utf-8').hex()
        self.assertEqual(
            sentinel_agent_lab.parse_loopback_firewall_parameters(
                'host_firewall', '1', valid),
            {'operation': 'loopback_service_drop', 'service_port': 41001,
             'management_port': 41002})
        malformed = [
            valid[:-2],
            ('DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\n'
             'management_port=41002\nservice_port=41001\n').encode().hex(),
            ('DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\n'
             'service_port=41001\nmanagement_port=41001\n').encode().hex(),
            ('DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\n'
             'service_port=041001\nmanagement_port=41002\n').encode().hex(),
            ('DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\n'
             'service_port=65536\nmanagement_port=41002\n').encode().hex(),
            ('DUTIVA-SENTINEL-HOST-FIREWALL-V1\nloopback_service_drop\n'
             'service_port=41001\nmanagement_port=41002\nextra=true\n').encode().hex(),
            b'\xff'.hex(),
            '0',
        ]
        for parameters_hex in malformed:
            self.assertIsNone(
                sentinel_agent_lab.parse_loopback_firewall_parameters(
                    'host_firewall', '1', parameters_hex), parameters_hex)
        rollback = (
            'DUTIVA-SENTINEL-HOST-FIREWALL-V1\n'
            'loopback_service_drop_rollback\n'
            'service_port=41001\n'
            'management_port=41002\n'
        ).encode('utf-8').hex()
        self.assertEqual(
            sentinel_agent_lab.parse_loopback_firewall_parameters(
                'host_firewall', '2', rollback),
            {'operation': 'loopback_service_drop_rollback', 'service_port': 41001,
             'management_port': 41002})
        self.assertIsNone(
            sentinel_agent_lab.parse_loopback_firewall_parameters(
                'host_firewall', '1', rollback))
        self.assertIsNone(
            sentinel_agent_lab.parse_loopback_firewall_parameters(
                'host_firewall', '2', valid))
        self.assertIsNone(
            sentinel_agent_lab.parse_loopback_firewall_parameters('disk_encryption', '1', valid))
        self.assertIsNone(
            sentinel_agent_lab.parse_loopback_firewall_parameters('host_firewall', '3', valid))

    def test_signer_trust_state_is_exact_durable_and_refuses_conflicts(self):
        first_private = Ed25519PrivateKey.from_private_bytes(bytes([21]) * 32)
        second_private = Ed25519PrivateKey.from_private_bytes(bytes([22]) * 32)
        first_public = first_private.public_key().public_bytes_raw().hex()
        second_public = second_private.public_key().public_bytes_raw().hex()
        first_fp = hashlib.sha256(bytes.fromhex(first_public)).hexdigest()
        second_fp = hashlib.sha256(bytes.fromhex(second_public)).hexdigest()
        tenant = '00000000-0000-0000-0000-000000000001'
        state = DeviceKey.record_signer_trust(
            self.directory, tenant, 'primary-signer', first_public, first_fp)
        self.assertEqual(DeviceKey.record_signer_trust(
            self.directory, tenant, 'primary-signer', first_public, first_fp), state)
        self.assertEqual(DeviceKey.signer_trust(self.directory), state)
        path = self.directory / 'sentinel-managed-signer-trust'
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        with self.assertRaises(RuntimeError):
            DeviceKey.record_signer_trust(
                self.directory, tenant, 'primary-signer', second_public, second_fp)
        with self.assertRaises(RuntimeError):
            DeviceKey.record_signer_trust(
                self.directory, tenant, 'rebound-signer', first_public, first_fp)
        with self.assertRaises(RuntimeError):
            DeviceKey.record_signer_trust(
                self.directory, '00000000-0000-0000-0000-000000000099',
                'other-signer', second_public, second_fp)
        for arguments in (
            (tenant, 'primary-signer', first_public, '0' * 64),
            ('not-a-uuid', 'other-signer', second_public, second_fp),
            (tenant, 'bad key', second_public, second_fp),
            (tenant, 'other-signer', second_public[:-2], second_fp),
        ):
            with self.assertRaises(ValueError):
                DeviceKey.record_signer_trust(self.directory, *arguments)
        expanded = DeviceKey.record_signer_trust(
            self.directory, tenant, 'secondary-signer', second_public, second_fp)
        self.assertEqual(len(expanded['signers']), 2)
        self.assertEqual(DeviceKey.signer_trust(self.directory), expanded)

        original = path.read_bytes()
        parsed = json.loads(original.decode('utf-8'))
        parsed['signers'][0]['key_fingerprint'] = '0' * 64
        path.write_text(json.dumps(parsed, sort_keys=True, separators=(',', ':')) + '\n', encoding='utf-8')
        path.chmod(0o600)
        with self.assertRaises(RuntimeError):
            DeviceKey.signer_trust(self.directory)
        path.write_bytes(original)
        path.chmod(0o640)
        with self.assertRaises(RuntimeError):
            DeviceKey.signer_trust(self.directory)
        path.chmod(0o600)
        self.assertEqual(DeviceKey.signer_trust(self.directory), expanded)

    def test_command_work_refuses_substituted_or_unpinned_signer(self):
        envelope, work = self.command_work_fixture()
        self.record_command_schedule(envelope)
        trust_path = self.directory / 'sentinel-managed-signer-trust'
        pinned = trust_path.read_bytes()
        trust_path.unlink()
        self.assertIsNone(DeviceKey.accept_command_work(self.directory, work, 1100))
        trust_path.write_bytes(pinned)
        trust_path.chmod(0o600)

        evil_private = Ed25519PrivateKey.from_private_bytes(bytes([9]) * 32)
        evil_public = evil_private.public_key().public_bytes_raw().hex()
        canonical = (
            'DUTIVA-SENTINEL-COMMAND-V1\n'
            + '\n'.join(envelope[field] for field in COMMAND_ORDER) + '\n'
        ).encode('ascii')
        substituted = dict(work)
        substituted['envelope'] = dict(envelope)
        substituted['signature_hex'] = evil_private.sign(canonical).hex()
        substituted['signer_public_key_hex'] = evil_public
        substituted['signer_key_fingerprint'] = hashlib.sha256(bytes.fromhex(evil_public)).hexdigest()
        self.assertIsNone(DeviceKey.accept_command_work(self.directory, substituted, 1100))
        self.assertIsNone(Journal(self.directory).state(envelope['command_id']))

        trust_state = json.loads(trust_path.read_text(encoding='utf-8'))
        trust_state['tenant_id'] = '00000000-0000-0000-0000-000000000099'
        original_trust = trust_path.read_bytes()
        trust_path.write_text(json.dumps(trust_state, sort_keys=True, separators=(',', ':')) + '\n', encoding='utf-8')
        trust_path.chmod(0o600)
        self.assertIsNone(DeviceKey.accept_command_work(self.directory, work, 1100))
        trust_path.write_bytes(original_trust)
        trust_path.chmod(0o600)
        begun = DeviceKey.accept_command_work(self.directory, work, 1100)
        self.assertEqual(begun['status'], 'begun')

    def test_signer_revocation_is_exact_monotonic_and_blocks_new_work(self):
        envelope, work = self.command_work_fixture()
        self.record_command_schedule(envelope)
        begun = DeviceKey.accept_command_work(self.directory, work, 1100)
        self.assertEqual(begun['status'], 'begun')
        self.assertTrue(self.journal.record_executor_outcome(
            envelope['command_id'], begun['command_digest'], 'failed'))

        key_id = envelope['key_id']
        signer_public = work['signer_public_key_hex']
        signer_fp = work['signer_key_fingerprint']
        tenant = envelope['tenant_id']
        revoked = DeviceKey.record_signer_revocation(
            self.directory, tenant, key_id, signer_public, signer_fp)
        self.assertIsNotNone(revoked)
        self.assertEqual(len(revoked['signers']), 1)
        self.assertTrue(revoked['signers'][0]['revoked'])
        self.assertEqual(DeviceKey.record_signer_revocation(
            self.directory, tenant, key_id, signer_public, signer_fp), revoked)
        self.assertEqual(DeviceKey.record_signer_trust(
            self.directory, tenant, key_id, signer_public, signer_fp), revoked)
        self.assertTrue(DeviceKey.signer_trust(self.directory)['signers'][0]['revoked'])
        self.assertIsNone(DeviceKey.record_signer_revocation(
            self.directory, tenant, 'unknown-signer', signer_public, signer_fp))

        other_public = Ed25519PrivateKey.from_private_bytes(bytes([23]) * 32).public_key().public_bytes_raw().hex()
        other_fp = hashlib.sha256(bytes.fromhex(other_public)).hexdigest()
        with self.assertRaises(RuntimeError):
            DeviceKey.record_signer_revocation(
                self.directory, tenant, key_id, other_public, other_fp)

        second_envelope, second_payload, second_signature, second_public = signed_command(
            b'second-command', command='00000000-0000-0000-0000-000000000110')
        second_work = {
            'envelope': second_envelope,
            'signature_hex': second_signature,
            'parameters_hex': second_payload,
            'device_public_key_hex': work['device_public_key_hex'],
            'device_key_fingerprint': work['device_key_fingerprint'],
            'signer_public_key_hex': second_public,
            'signer_key_fingerprint': hashlib.sha256(bytes.fromhex(second_public)).hexdigest(),
        }
        self.assertEqual(second_public, signer_public)
        self.assertIsNone(DeviceKey.accept_command_work(self.directory, second_work, 1100))
        self.assertIsNone(Journal(self.directory).state(second_envelope['command_id']))
        exact_retry = DeviceKey.accept_command_work(self.directory, work, 1100)
        self.assertEqual(exact_retry['status'], 'exact_retry')
        self.assertEqual(exact_retry['state'], 'failed')
        self.assertEqual(exact_retry['command_digest'], begun['command_digest'])

    def test_legacy_signer_pin_upgrades_and_then_revokes(self):
        envelope, work = self.command_work_fixture()
        self.record_command_schedule(envelope)
        trust_path = self.directory / 'sentinel-managed-signer-trust'
        current = json.loads(trust_path.read_text(encoding='utf-8'))
        legacy = {
            'version': 'DUTIVA-SENTINEL-SIGNER-TRUST-V1',
            'tenant_id': current['tenant_id'],
            'signers': [{
                'key_id': current['signers'][0]['key_id'],
                'public_key_hex': current['signers'][0]['public_key_hex'],
                'key_fingerprint': current['signers'][0]['key_fingerprint'],
            }],
        }
        trust_path.write_text(json.dumps(legacy, sort_keys=True, separators=(',', ':')) + '\n', encoding='utf-8')
        trust_path.chmod(0o600)
        upgraded = DeviceKey.signer_trust(self.directory)
        self.assertEqual(upgraded['version'], 'DUTIVA-SENTINEL-SIGNER-TRUST-V2')
        self.assertFalse(upgraded['signers'][0]['revoked'])
        revoked = DeviceKey.record_signer_revocation(
            self.directory, envelope['tenant_id'], envelope['key_id'],
            work['signer_public_key_hex'], work['signer_key_fingerprint'])
        self.assertTrue(revoked['signers'][0]['revoked'])
        persisted = json.loads(trust_path.read_text(encoding='utf-8'))
        self.assertEqual(persisted['version'], 'DUTIVA-SENTINEL-SIGNER-TRUST-V2')
        self.assertTrue(persisted['signers'][0]['revoked'])

    def test_command_work_binds_enrollment_device_and_replay_state(self):
        envelope, work = self.command_work_fixture()
        self.record_command_schedule(envelope)
        begun = DeviceKey.accept_command_work(self.directory, work, 1100)
        self.assertEqual(begun['status'], 'begun')
        self.assertEqual(begun['command_id'], envelope['command_id'])
        retry = DeviceKey.accept_command_work(self.directory, work, 1100)
        self.assertEqual(retry['status'], 'exact_retry')
        self.assertEqual(retry['command_digest'], begun['command_digest'])
        self.assertEqual(Journal(self.directory).state(envelope['command_id']), 'applying')

    def test_command_work_refuses_wrong_device_scope_or_key_material(self):
        envelope, work = self.command_work_fixture()
        self.record_command_schedule(envelope)
        DeviceKey.load_or_create(self.directory)
        wrong_key = Ed25519PrivateKey.generate().public_key().public_bytes_raw().hex()
        wrong_fp = hashlib.sha256(bytes.fromhex(wrong_key)).hexdigest()
        refusals = [
            dict(work, device_public_key_hex=wrong_key, device_key_fingerprint=wrong_fp),
            dict(work, device_public_key_hex=wrong_key),
            dict(work, signer_public_key_hex=work['device_public_key_hex']),
            dict(work, signer_key_fingerprint='0' * 64),
            dict(work, device_key_fingerprint='0' * 64),
            dict(work, extra=True),
        ]
        signer_private = Ed25519PrivateKey.from_private_bytes(bytes(range(32)))
        for field in ('tenant_id', 'asset_id', 'enrollment_id'):
            changed = json.loads(json.dumps(work))
            changed['envelope'][field] = '00000000-0000-0000-0000-000000000099'
            canonical = (
                'DUTIVA-SENTINEL-COMMAND-V1\n'
                + '\n'.join(changed['envelope'][name] for name in COMMAND_ORDER) + '\n'
            ).encode('ascii')
            changed['signature_hex'] = signer_private.sign(canonical).hex()
            refusals.append(changed)
        for changed in refusals:
            self.assertIsNone(DeviceKey.accept_command_work(self.directory, changed, 1100), changed)
        self.assertIsNone(Journal(self.directory).state(envelope['command_id']))

    def test_command_work_refuses_bad_signature_payload_expiry_and_missing_schedule(self):
        envelope, work = self.command_work_fixture()
        self.assertIsNone(DeviceKey.accept_command_work(self.directory, work, 1100))
        self.record_command_schedule(envelope)
        bad_payload = dict(work, parameters_hex='00' + work['parameters_hex'][2:])
        bad_signature = dict(work, signature_hex='00' + work['signature_hex'][2:])
        missing_envelope_field = json.loads(json.dumps(work))
        del missing_envelope_field['envelope']['grant_id']
        for changed, moment in (
            (bad_payload, 1100),
            (bad_signature, 1100),
            (missing_envelope_field, 1100),
            (work, 1300),
        ):
            self.assertIsNone(DeviceKey.accept_command_work(self.directory, changed, moment), changed)
        self.assertIsNone(Journal(self.directory).state(envelope['command_id']))

    def test_command_work_exact_retry_converges_under_threads(self):
        envelope, work = self.command_work_fixture()
        self.record_command_schedule(envelope)
        with ThreadPoolExecutor(max_workers=4) as pool:
            results = list(pool.map(
                lambda _: DeviceKey.accept_command_work(self.directory, work, 1100), range(4)))
        self.assertTrue(all(item is not None for item in results), results)
        self.assertEqual({item['command_digest'] for item in results}, {results[0]['command_digest']})
        self.assertEqual({item['status'] for item in results}, {'begun', 'exact_retry'})
        self.assertEqual([item['status'] for item in results].count('begun'), 1)

    def test_renewal_abort_discards_only_the_matching_pending_proof(self):
        DeviceKey.load_or_create(self.directory)
        facts = self.renewal_facts()
        DeviceKey.prepare_renewal(self.directory, *facts)
        with self.assertRaises(ValueError):
            DeviceKey.abort_renewal(self.directory, '00000000-0000-0000-0000-000000000402')
        self.assertTrue((self.directory / 'device-ed25519.renewal').exists())
        self.assertTrue(DeviceKey.abort_renewal(self.directory, facts[0]))
        self.assertFalse((self.directory / 'device-ed25519.renewal').exists())
        self.assertFalse(DeviceKey.abort_renewal(self.directory, facts[0]))

    def test_renewal_recovery_and_orphaned_temp_cleanup(self):
        DeviceKey.load_or_create(self.directory)
        self.assertEqual(DeviceKey.recover_renewal(self.directory), 'none')
        orphan = self.directory / '.device-ed25519.renewal.orphaned'
        orphan.write_text('interrupted renewal write', encoding='utf-8')
        orphan.chmod(0o600)
        self.assertEqual(DeviceKey.recover_renewal(self.directory), 'none')
        self.assertFalse(orphan.exists())
        facts = self.renewal_facts()
        DeviceKey.prepare_renewal(self.directory, *facts)
        self.assertEqual(DeviceKey.recover_renewal(self.directory), 'pending')

    def test_renewal_state_survives_key_rotation_and_refuses_tampering(self):
        key = DeviceKey.load_or_create(self.directory)
        facts = self.renewal_facts()
        DeviceKey.prepare_renewal(self.directory, *facts)
        state = self.directory / 'device-ed25519.renewal'
        original = state.read_bytes()
        parsed = json.loads(original.decode('utf-8'))
        signature = parsed['proof']['signature_hex']
        parsed['proof']['signature_hex'] = ('0' if signature[0] != '0' else '1') + signature[1:]
        state.write_text(json.dumps(parsed, sort_keys=True, separators=(',', ':')) + '\n', encoding='utf-8')
        state.chmod(0o600)
        self.assertEqual(DeviceKey.recover_renewal(self.directory), 'inconsistent')
        with self.assertRaises(RuntimeError):
            DeviceKey.pending_renewal_proof(self.directory)
        state.write_bytes(original)
        state.chmod(0o640)
        self.assertEqual(DeviceKey.recover_renewal(self.directory), 'inconsistent')
        state.chmod(0o600)
        replacement = Ed25519PrivateKey.from_private_bytes(bytes([15]) * 32)
        public = replacement.public_key().public_bytes_raw().hex()
        key_path = self.directory / 'device-ed25519.key'
        key_path.write_bytes(DeviceKey._text(public, '0f' * 32))
        key_path.chmod(0o600)
        self.assertEqual(DeviceKey.recover_renewal(self.directory), 'pending')
        proof = DeviceKey.pending_renewal_proof(self.directory)
        self.assertEqual(DeviceKey.prepare_renewal(self.directory, *facts), proof)
        self.assertEqual(
            DeviceKey.commit_renewal(self.directory, self.renewal_outcome(facts)),
            '2026-12-21T00:00:00.000Z',
        )
        self.assertFalse(state.exists())
        self.assertNotEqual(DeviceKey.load_or_create(self.directory).key_fingerprint, key.key_fingerprint)

    def receipt_command_fixture(self):
        envelope, work = self.command_work_fixture()
        self.record_command_schedule(envelope)
        begun = DeviceKey.accept_command_work(self.directory, work, 1100)
        self.assertEqual(begun['status'], 'begun')
        return envelope, begun

    def receipt_facts(self, envelope, begun):
        return [
            '00000000-0000-0000-0000-000000000201',
            envelope['tenant_id'],
            envelope['command_id'],
            envelope['asset_id'],
            envelope['enrollment_id'],
            '1100',
        ]

    def test_executor_outcome_recording_is_exact_and_truthful(self):
        command = '00000000-0000-0000-0000-000000000101'
        other = '00000000-0000-0000-0000-000000000102'
        digest = 'd' * 64
        self.assertTrue(self.journal.begin_fixture(command, digest))
        self.assertFalse(self.journal.record_executor_outcome(command, 'e' * 64, 'refused'))
        self.assertFalse(self.journal.record_executor_outcome(command, digest, 'succeeded'))
        self.assertTrue(self.journal.record_executor_outcome(command, digest, 'refused'))
        self.assertTrue(self.journal.record_executor_outcome(command, digest, 'refused'))
        self.assertFalse(self.journal.record_executor_outcome(command, digest, 'failed'))
        self.assertFalse(self.journal.record_independent_observation(command, digest, True))
        self.assertTrue(self.journal.begin_fixture(other, digest))
        self.assertTrue(self.journal.record_executor_outcome(other, digest, 'partial'))
        self.assertFalse(self.journal.record_executor_outcome(other, digest, 'refused'))
        self.assertTrue(self.journal.record_independent_observation(other, digest, True))
        self.assertEqual(self.journal.state(other), 'observed')
        interrupted = '00000000-0000-0000-0000-000000000103'
        self.assertTrue(self.journal.begin_fixture(interrupted, digest))
        self.assertEqual(self.journal.recover_after_restart(), 1)
        self.assertEqual(self.journal.state(interrupted), 'unknown')
        self.assertFalse(self.journal.record_executor_outcome(interrupted, digest, 'refused'))
        self.assertTrue(self.journal.record_executor_outcome(interrupted, digest, 'failed'))

    def test_mutation_marker_is_exact_durable_and_not_terminal_permission(self):
        command = '00000000-0000-0000-0000-000000000104'
        digest = 'e' * 64
        self.assertFalse(self.journal.mark_mutation_started(command, digest))
        self.assertTrue(self.journal.begin_fixture(command, digest))
        self.assertFalse(self.journal.mutation_started(command, digest))
        self.assertTrue(self.journal.mark_mutation_started(command, digest))
        self.assertTrue(self.journal.mark_mutation_started(command, digest))
        self.assertFalse(self.journal.mark_mutation_started(command, 'f' * 64))
        self.assertTrue(Journal(self.directory).mutation_started(command, digest))
        self.assertFalse(Journal(self.directory).mutation_started(command, 'f' * 64))
        self.assertTrue(self.journal.record_executor_outcome(command, digest, 'failed'))
        self.assertFalse(self.journal.mark_mutation_started(command, digest))
        self.assertTrue(self.journal.mutation_started(command, digest))

    def test_executor_outcome_exact_recording_converges_across_threads(self):
        command = '00000000-0000-0000-0000-000000000101'
        digest = 'd' * 64
        for index in range(12):
            directory = self.directory / f'outcome-race-{index}'
            directory.mkdir()
            directory.chmod(0o700)
            journal = Journal(directory)
            self.assertTrue(journal.begin_fixture(command, digest))
            outcomes = []
            threads = [
                threading.Thread(
                    target=lambda: outcomes.append(
                        Journal(directory).record_executor_outcome(command, digest, 'failed')))
                for _ in range(2)
            ]
            for thread in threads:
                thread.start()
            for thread in threads:
                thread.join()
            self.assertEqual(outcomes, [True, True])
            self.assertEqual(Journal(directory).state(command), 'failed')

    def test_receipt_prepare_binds_journal_success_and_exact_retry(self):
        envelope, begun = self.receipt_command_fixture()
        facts = self.receipt_facts(envelope, begun)
        self.assertIsNone(DeviceKey.prepare_receipt(self.directory, *facts))
        self.assertTrue(self.journal.record_independent_observation(
            envelope['command_id'], begun['command_digest'], True))
        proof = DeviceKey.prepare_receipt(self.directory, *facts)
        self.assertEqual(proof['envelope']['outcome'], 'succeeded')
        state = self.directory / 'device-ed25519.receipt'
        self.assertEqual(state.stat().st_mode & 0o777, 0o600)
        self.assertEqual(DeviceKey.prepare_receipt(self.directory, *facts), proof)
        self.assertEqual(DeviceKey.pending_receipt_proof(self.directory), proof)
        conflicting = facts.copy()
        conflicting[0] = '00000000-0000-0000-0000-000000000202'
        with self.assertRaises(RuntimeError):
            DeviceKey.prepare_receipt(self.directory, *conflicting)

    def test_receipt_prepare_uses_journal_outcome_without_caller_control(self):
        cases = (
            ('refused', 'refused'),
            ('failed', 'failed'),
            ('partial', 'partial'),
            ('unknown', 'unknown'),
        )
        for index, (recorded, expected) in enumerate(cases):
            with self.subTest(recorded=recorded):
                directory = self.directory / f'receipt-{index}'
                directory.mkdir()
                directory.chmod(0o700)
                DeviceKey.load_or_create(directory)
                journal = Journal(directory)
                command = f'00000000-0000-0000-0000-0000000003{index:02d}'
                digest = hashlib.sha256(bytes([index])).hexdigest()
                self.assertTrue(journal.begin_fixture(command, digest))
                if recorded == 'unknown':
                    self.assertEqual(Journal(directory).recover_after_restart(), 1)
                else:
                    self.assertTrue(journal.record_executor_outcome(command, digest, recorded))
                outcome = {
                    'status': 'enrolled',
                    'enrollment_id': '00000000-0000-0000-0000-000000000003',
                    'enrolled_through': '2026-01-31T00:00:00Z',
                }
                DeviceKey.record_enrollment_schedule(
                    directory,
                    '00000000-0000-0000-0000-000000000001',
                    '00000000-0000-0000-0000-000000000002',
                    outcome,
                )
                proof = DeviceKey.prepare_receipt(
                    directory,
                    '00000000-0000-0000-0000-000000000201',
                    '00000000-0000-0000-0000-000000000001',
                    command,
                    '00000000-0000-0000-0000-000000000002',
                    '00000000-0000-0000-0000-000000000003',
                    '1100',
                )
                self.assertEqual(proof['envelope']['outcome'], expected)

    def test_nonterminal_receipt_does_not_consume_terminal_outcome_reporting(self):
        envelope, begun = self.receipt_command_fixture()
        first_facts = self.receipt_facts(envelope, begun)
        self.assertTrue(self.journal.record_executor_outcome(
            envelope['command_id'], begun['command_digest'], 'partial'))
        first = DeviceKey.prepare_receipt(self.directory, *first_facts)
        self.assertEqual(first['envelope']['outcome'], 'partial')
        self.assertRegex(first['envelope']['nonce'], r'^[0-9a-f]{64}$')
        self.assertNotEqual(first['envelope']['nonce'], begun['command_digest'])
        DeviceKey.commit_receipt(self.directory, {
            'status': 'recorded', 'receipt_id': first['envelope']['receipt_id'],
        })
        self.assertTrue(self.journal.record_independent_observation(
            envelope['command_id'], begun['command_digest'], True))
        second_facts = first_facts.copy()
        second_facts[0] = '00000000-0000-0000-0000-000000000202'
        second_facts[-1] = '1101'
        second = DeviceKey.prepare_receipt(self.directory, *second_facts)
        self.assertEqual(second['envelope']['outcome'], 'succeeded')
        self.assertNotEqual(second['envelope']['nonce'], first['envelope']['nonce'])

    def test_receipt_prepare_race_converges_across_processes(self):
        envelope, begun = self.receipt_command_fixture()
        self.assertTrue(self.journal.record_independent_observation(
            envelope['command_id'], begun['command_digest'], True))
        facts = self.receipt_facts(envelope, begun)
        process_directory = self.directory / 'receipt-process-race'
        process_directory.mkdir()
        process_directory.chmod(0o700)
        DeviceKey.load_or_create(process_directory)
        source_key = self.directory / 'device-ed25519.key'
        (process_directory / 'device-ed25519.key').write_bytes(source_key.read_bytes())
        (process_directory / 'device-ed25519.key').chmod(0o600)
        outcome = {
            'status': 'enrolled',
            'enrollment_id': envelope['enrollment_id'],
            'enrolled_through': '2026-01-31T00:00:00Z',
        }
        DeviceKey.record_enrollment_schedule(
            process_directory, envelope['tenant_id'], envelope['asset_id'], outcome)
        process_journal = Journal(process_directory)
        self.assertTrue(process_journal.begin_fixture(
            envelope['command_id'], begun['command_digest']))
        self.assertTrue(process_journal.record_independent_observation(
            envelope['command_id'], begun['command_digest'], True))
        with multiprocessing.Pool(3) as pool:
            proofs = pool.map(prepare_receipt_worker, [(process_directory, facts)] * 3)
        self.assertEqual(len({json.dumps(proof, sort_keys=True) for proof in proofs}), 1)
        self.assertEqual(proofs[0]['envelope']['outcome'], 'succeeded')

    def test_receipt_commit_requires_exact_recorded_acceptance(self):
        envelope, begun = self.receipt_command_fixture()
        facts = self.receipt_facts(envelope, begun)
        self.assertTrue(self.journal.record_independent_observation(
            envelope['command_id'], begun['command_digest'], True))
        proof = DeviceKey.prepare_receipt(self.directory, *facts)
        outcome = {'status': 'recorded', 'receipt_id': facts[0]}
        wrong = dict(outcome, receipt_id='00000000-0000-0000-0000-000000000202')
        with self.assertRaises(ValueError):
            DeviceKey.commit_receipt(self.directory, wrong)
        self.assertTrue((self.directory / 'device-ed25519.receipt').exists())
        self.assertEqual(DeviceKey.commit_receipt(self.directory, outcome), facts[0])
        self.assertFalse((self.directory / 'device-ed25519.receipt').exists())
        self.assertIsNone(DeviceKey.pending_receipt_proof(self.directory))
        self.assertEqual(DeviceKey.commit_receipt(self.directory, outcome), facts[0])
        self.assertEqual(proof['envelope']['receipt_id'], facts[0])

    def test_receipt_state_survives_rotation_and_refuses_tampering(self):
        envelope, begun = self.receipt_command_fixture()
        facts = self.receipt_facts(envelope, begun)
        self.assertTrue(self.journal.record_independent_observation(
            envelope['command_id'], begun['command_digest'], True))
        proof = DeviceKey.prepare_receipt(self.directory, *facts)
        state = self.directory / 'device-ed25519.receipt'
        original = state.read_bytes()
        parsed = json.loads(original.decode('utf-8'))
        signature = parsed['proof']['signature_hex']
        parsed['proof']['signature_hex'] = ('0' if signature[0] != '0' else '1') + signature[1:]
        state.write_text(json.dumps(parsed, sort_keys=True, separators=(',', ':')) + '\n', encoding='utf-8')
        state.chmod(0o600)
        self.assertEqual(DeviceKey.recover_receipt(self.directory), 'inconsistent')
        with self.assertRaises(RuntimeError):
            DeviceKey.pending_receipt_proof(self.directory)
        state.write_bytes(original)
        state.chmod(0o640)
        self.assertEqual(DeviceKey.recover_receipt(self.directory), 'inconsistent')
        state.chmod(0o600)
        replacement = Ed25519PrivateKey.from_private_bytes(bytes([16]) * 32)
        public = replacement.public_key().public_bytes_raw().hex()
        key_path = self.directory / 'device-ed25519.key'
        key_path.write_bytes(DeviceKey._text(public, '10' * 32))
        key_path.chmod(0o600)
        self.assertEqual(DeviceKey.recover_receipt(self.directory), 'pending')
        self.assertEqual(DeviceKey.pending_receipt_proof(self.directory), proof)
        self.assertEqual(DeviceKey.prepare_receipt(self.directory, *facts), proof)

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

    def test_command_verification_matches_fixed_cross_runtime_vector(self):
        envelope = {
            'key_id': 'fixture-key',
            'command_id': '00000000-0000-0000-0000-000000000101',
            'tenant_id': '00000000-0000-0000-0000-000000000001',
            'asset_id': '00000000-0000-0000-0000-000000000002',
            'enrollment_id': '00000000-0000-0000-0000-000000000003',
            'actor_id': '00000000-0000-0000-0000-000000000004',
            'grant_id': '00000000-0000-0000-0000-000000000005',
            'approval_id': '00000000-0000-0000-0000-000000000006',
            'capability': 'host_firewall',
            'policy_version': '1',
            'parameters_sha256': '50f3ca301706596f8f08af76f2b5b50ce8a44550fe60afdb1c07d1ca50010371',
            'issued_at': '1000',
            'expires_at': '1300',
        }
        payload = b'{"fixture":"firewall-policy-A"}'
        digest = verified_command_digest(
            envelope,
            payload.hex(),
            'e9734129e30b8f88580013bf29f2bfa93518914ec5eeb4cab2f6c032a3434a46'
            '2324c30e042d087ff454828d830ff23a310dd04a19ea9ea5fccafc57afc0670c',
            '03a107bff3ce10be1d70dd18e74bc09967e4d6309ba50d5f1ddc8664125531b8',
            1100,
        )
        self.assertEqual(
            digest,
            '7ee39a2104ebd36efff8e7ddc83cf88a4fce9a6b570cdffc52cea7748c53fe43',
        )
        canonical = (
            'DUTIVA-SENTINEL-COMMAND-V1\n'
            'fixture-key\n'
            '00000000-0000-0000-0000-000000000101\n'
            '00000000-0000-0000-0000-000000000001\n'
            '00000000-0000-0000-0000-000000000002\n'
            '00000000-0000-0000-0000-000000000003\n'
            '00000000-0000-0000-0000-000000000004\n'
            '00000000-0000-0000-0000-000000000005\n'
            '00000000-0000-0000-0000-000000000006\n'
            'host_firewall\n1\n'
            '50f3ca301706596f8f08af76f2b5b50ce8a44550fe60afdb1c07d1ca50010371\n'
            '1000\n1300\n'
        ).encode('ascii')
        self.assertEqual(hashlib.sha256(canonical).hexdigest(), digest)
        self.assertEqual(hashlib.sha256(payload).hexdigest(), envelope['parameters_sha256'])

    def test_command_verification_refuses_tampering_malformation_and_staleness(self):
        envelope = {
            'key_id': 'fixture-key',
            'command_id': '00000000-0000-0000-0000-000000000101',
            'tenant_id': '00000000-0000-0000-0000-000000000001',
            'asset_id': '00000000-0000-0000-0000-000000000002',
            'enrollment_id': '00000000-0000-0000-0000-000000000003',
            'actor_id': '00000000-0000-0000-0000-000000000004',
            'grant_id': '00000000-0000-0000-0000-000000000005',
            'approval_id': '00000000-0000-0000-0000-000000000006',
            'capability': 'host_firewall',
            'policy_version': '1',
            'parameters_sha256': '50f3ca301706596f8f08af76f2b5b50ce8a44550fe60afdb1c07d1ca50010371',
            'issued_at': '1000',
            'expires_at': '1300',
        }
        payload_hex = b'{"fixture":"firewall-policy-A"}'.hex()
        signature = (
            'e9734129e30b8f88580013bf29f2bfa93518914ec5eeb4cab2f6c032a3434a46'
            '2324c30e042d087ff454828d830ff23a310dd04a19ea9ea5fccafc57afc0670c'
        )
        public = '03a107bff3ce10be1d70dd18e74bc09967e4d6309ba50d5f1ddc8664125531b8'
        for change in [
            {'key_id': 'bad\nkey'},
            {'command_id': 'not-a-uuid'},
            {'tenant_id': 'A0000000-0000-0000-0000-000000000001'},
            {'asset_id': ''},
            {'enrollment_id': '00000000-0000-0000-0000-000000000003\n'},
            {'actor_id': '00000000-0000-0000-0000-00000000000Z'},
            {'grant_id': 5},
            {'approval_id': None},
            {'capability': 'verified'},
            {'capability': 'HOST_FIREWALL'},
            {'policy_version': '01'},
            {'parameters_sha256': 'F' * 64},
            {'issued_at': '01000'},
            {'expires_at': '0'},
            {'issued_at': '1000', 'expires_at': '1000'},
            {'issued_at': '1000', 'expires_at': '1301'},
            {'issued_at': '1300', 'expires_at': '1000'},
        ]:
            altered = dict(envelope)
            altered.update(change)
            self.assertIsNone(verified_command_digest(altered, payload_hex, signature, public, 1100), change)
        for malformed in [
            {key: value for key, value in envelope.items() if key != 'command_id'},
            dict(envelope, extra='field'),
            None,
            [],
        ]:
            self.assertIsNone(verified_command_digest(malformed, payload_hex, signature, public, 1100))
        for bad_payload in [
            '00' + payload_hex[2:],
            'A' + payload_hex[1:],
            payload_hex[:-1],
            '0' * (32 * 1024 * 2 + 2),
            None,
        ]:
            self.assertIsNone(verified_command_digest(envelope, bad_payload, signature, public, 1100))
        for bad_signature in [
            '1' + signature[1:],
            'A' + signature[1:],
            signature[:-2],
            None,
        ]:
            self.assertIsNone(verified_command_digest(envelope, payload_hex, bad_signature, public, 1100))
        wrong_public = 'ea4a6c63e29c520abef5507b132ec5f9954776aebebe7b92421eea691446d22c'
        for bad_public in [wrong_public, 'A' + public[1:], public[:-2], None]:
            self.assertIsNone(verified_command_digest(envelope, payload_hex, signature, bad_public, 1100))
        for now in (999, 1300, 1100.0, True, None, 2**53):
            self.assertIsNone(verified_command_digest(envelope, payload_hex, signature, public, now))
        for now in (1000, 1100, 1299):
            self.assertIsNotNone(verified_command_digest(envelope, payload_hex, signature, public, now))

    def test_command_verification_parameter_size_boundary_with_valid_signatures(self):
        fields = [
            'key_id', 'command_id', 'tenant_id', 'asset_id', 'enrollment_id', 'actor_id',
            'grant_id', 'approval_id', 'capability', 'policy_version', 'parameters_sha256',
            'issued_at', 'expires_at',
        ]
        private = Ed25519PrivateKey.from_private_bytes(bytes(range(32)))
        public = private.public_key().public_bytes_raw().hex()

        def signed(payload):
            envelope = {
                'key_id': 'fixture-key',
                'command_id': '00000000-0000-0000-0000-000000000101',
                'tenant_id': '00000000-0000-0000-0000-000000000001',
                'asset_id': '00000000-0000-0000-0000-000000000002',
                'enrollment_id': '00000000-0000-0000-0000-000000000003',
                'actor_id': '00000000-0000-0000-0000-000000000004',
                'grant_id': '00000000-0000-0000-0000-000000000005',
                'approval_id': '00000000-0000-0000-0000-000000000006',
                'capability': 'host_firewall',
                'policy_version': '1',
                'parameters_sha256': hashlib.sha256(payload).hexdigest(),
                'issued_at': '1000',
                'expires_at': '1300',
            }
            canonical = (
                'DUTIVA-SENTINEL-COMMAND-V1\n'
                + '\n'.join(envelope[field] for field in fields) + '\n'
            ).encode('ascii')
            return envelope, payload.hex(), private.sign(canonical).hex()

        for payload, expected in [
            (b'', True),
            (bytes(32 * 1024), True),
            (bytes(32 * 1024 + 1), False),
        ]:
            envelope, payload_hex, signature = signed(payload)
            digest = verified_command_digest(envelope, payload_hex, signature, public, 1100)
            self.assertEqual(digest is not None, expected, len(payload))

    def test_begin_verified_command_persists_exact_replay_and_refuses_altered_reuse(self):
        facts = signed_command(b'first-command-parameters')
        first = self.journal.begin_verified_command(*facts, 1100)
        self.assertEqual(first['status'], 'begun')
        self.assertEqual(first['state'], 'applying')
        digest = first['command_digest']

        restarted = Journal(self.directory)
        retry = restarted.begin_verified_command(*facts, 1100)
        self.assertEqual(retry, {
            'status': 'exact_retry',
            'state': 'applying',
            'command_id': facts[0]['command_id'],
            'command_digest': digest,
        })

        altered = signed_command(b'altered-command-parameters')
        self.assertIsNone(restarted.begin_verified_command(*altered, 1100))
        self.assertEqual(restarted.state(facts[0]['command_id']), 'applying')
        with sqlite3.connect(self.journal.path) as db:
            rows = list(db.execute('SELECT command, digest, state FROM runs'))
        self.assertEqual(rows, [(facts[0]['command_id'], digest, 'applying')])

    def test_expired_exact_retry_reconciles_without_new_execution_authority(self):
        facts = signed_command(b'expired-exact-retry')
        first = self.journal.begin_verified_command(*facts, 1100)
        self.assertEqual(first['status'], 'begun')
        retry = self.journal.begin_verified_command(*facts, 1300)
        self.assertEqual(retry, {
            'status': 'exact_retry',
            'state': 'applying',
            'command_id': facts[0]['command_id'],
            'command_digest': first['command_digest'],
        })
        self.assertTrue(self.journal.record_executor_outcome(
            facts[0]['command_id'], first['command_digest'], 'failed'))
        other = signed_command(
            b'expired-new-command', command='00000000-0000-0000-0000-000000000109')
        self.assertIsNone(self.journal.begin_verified_command(*other, 1300))
        self.assertIsNone(self.journal.state(other[0]['command_id']))

    def test_begin_verified_command_converges_and_serializes_unresolved_work(self):
        facts = signed_command(b'concurrent-command-parameters')
        with ThreadPoolExecutor(max_workers=4) as pool:
            threaded = list(pool.map(lambda _: self.journal.begin_verified_command(*facts, 1100), range(4)))
        self.assertEqual([result['status'] for result in threaded].count('begun'), 1)
        self.assertEqual([result['status'] for result in threaded].count('exact_retry'), 3)
        self.assertEqual(len({result['command_digest'] for result in threaded}), 1)

        process_directory = self.directory / 'process-replay'
        process_directory.mkdir()
        process_directory.chmod(0o700)
        with multiprocessing.Pool(3) as pool:
            processes = pool.map(begin_verified_command_worker, [(process_directory, facts)] * 3)
        self.assertEqual([result['status'] for result in processes].count('begun'), 1)
        self.assertEqual([result['status'] for result in processes].count('exact_retry'), 2)

        other = signed_command(
            b'other-command-parameters',
            command='00000000-0000-0000-0000-000000000102',
        )
        self.assertIsNone(self.journal.begin_verified_command(*other, 1100))
        digest = threaded[0]['command_digest']
        self.assertTrue(self.journal.record_observation_fixture(
            facts[0]['command_id'], digest, True))
        retry = self.journal.begin_verified_command(*facts, 1100)
        self.assertEqual(retry['status'], 'exact_retry')
        self.assertEqual(retry['state'], 'observed')
        begun = self.journal.begin_verified_command(*other, 1100)
        self.assertEqual(begun['status'], 'begun')

    def test_begin_verified_command_refuses_unverified_or_lifecycle_blocked_input(self):
        facts = signed_command(b'command-parameters')
        bad_signature = '1' + facts[2][1:]
        self.assertIsNone(self.journal.begin_verified_command(
            facts[0], facts[1], bad_signature, facts[3], 1100))
        self.assertIsNone(self.journal.state(facts[0]['command_id']))
        self.assertIsNone(self.journal.begin_verified_command(*facts, 1300))
        self.assertIsNone(self.journal.state(facts[0]['command_id']))
        self.assertTrue(self.journal.begin_offboarding_fixture('c' * 64))
        self.assertIsNone(self.journal.begin_verified_command(*facts, 1100))
        self.assertIsNone(self.journal.state(facts[0]['command_id']))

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
