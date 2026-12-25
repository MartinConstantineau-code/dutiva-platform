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
from cryptography.hazmat.primitives.asymmetric.mldsa import MLDSA65PrivateKey
from sentinel_agent_lab import (
    DeviceKey, HYBRID_SIGNATURE_HEX, Journal, discover, hybrid_signature_valid,
    valid_status_proof, verified_command_digest,
)

def hybrid_public_hex(ed_seed_hex, ml_seed_hex):
    """Composite hybrid public key hex for deterministic test seeds."""
    ed = Ed25519PrivateKey.from_private_bytes(bytes.fromhex(ed_seed_hex))
    ml = MLDSA65PrivateKey.from_seed_bytes(bytes.fromhex(ml_seed_hex))
    return (ed.public_key().public_bytes_raw() + ml.public_key().public_bytes_raw()).hex()


def write_device_key_file(path, ed_seed_hex, ml_seed_hex):
    """Write one exact hybrid device-key custody file for tests."""
    path.write_bytes(DeviceKey._text(hybrid_public_hex(ed_seed_hex, ml_seed_hex), ed_seed_hex, ml_seed_hex))
    path.chmod(0o600)




def device_public_key(directory):
    """Multiprocessing worker: load one lab key and return only its public hex."""
    return DeviceKey.load_or_create(directory).public_key_hex


COMMAND_ORDER = (
    'key_id', 'command_id', 'tenant_id', 'asset_id', 'enrollment_id', 'actor_id',
    'grant_id', 'approval_id', 'capability', 'policy_version', 'parameters_sha256',
    'issued_at', 'expires_at',
)



def hybrid_signer_public(seed):
    """One composite Ed25519 + ML-DSA-65 public key hex for trust-pin fixtures."""
    ed_public = Ed25519PrivateKey.from_private_bytes(bytes([seed]) * 32).public_key().public_bytes_raw()
    ml_public = MLDSA65PrivateKey.generate().public_key().public_bytes_raw()
    return (ed_public + ml_public).hex()


def fixture_ml_signer():
    """One process-stable ML-DSA-65 signer for the shared command fixture."""
    if fixture_ml_signer.key is None:
        fixture_ml_signer.key = MLDSA65PrivateKey.generate()
    return fixture_ml_signer.key


fixture_ml_signer.key = None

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
    ed_private = Ed25519PrivateKey.from_private_bytes(bytes(range(32)))
    ml_private = fixture_ml_signer()
    canonical = (
        'DUTIVA-SENTINEL-COMMAND-V2\n'
        + '\n'.join(envelope[field] for field in COMMAND_ORDER) + '\n'
    ).encode('ascii')
    signature = ed_private.sign(canonical) + ml_private.sign(canonical)
    public_key = (
        ed_private.public_key().public_bytes_raw()
        + ml_private.public_key().public_bytes_raw()
    )
    return (
        envelope,
        payload.hex(),
        signature.hex(),
        public_key.hex(),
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
        write_device_key_file(self.directory / 'device-ed25519.key', '0c' * 32, '0c' * 32)
        public = hybrid_public_hex('0c' * 32, '0c' * 32)
        key = DeviceKey.load_or_create(self.directory)
        proof = key.enrollment_proof(
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            'a' * 64,
        )
        signature = proof.pop('signatureHex')
        self.assertEqual(proof, {
            'organization': '00000000-0000-0000-0000-000000000001',
            'asset': '00000000-0000-0000-0000-000000000002',
            'invitation': '00000000-0000-0000-0000-000000000003',
            'token': 'a' * 64,
            'publicKeyHex': public,
        })
        self.assertTrue(HYBRID_SIGNATURE_HEX.fullmatch(signature))
        token_digest = hashlib.sha256(('a' * 64).encode('ascii')).hexdigest()
        canonical = (
            'DUTIVA-SENTINEL-ENROLLMENT-V3\n'
            '00000000-0000-0000-0000-000000000001\n'
            '00000000-0000-0000-0000-000000000002\n'
            '00000000-0000-0000-0000-000000000003\n'
            + key.key_fingerprint + '\n' + token_digest + '\n'
        ).encode('ascii')
        self.assertEqual(
            hashlib.sha256(canonical).hexdigest(),
            '0653031511f02a6221a10f3eadf1eb083186ace9efc7091bb919b55fd573a04e',
        )
        self.assertTrue(hybrid_signature_valid(signature, public, canonical))

    def test_hybrid_verification_fails_closed_on_either_half(self):
        key = DeviceKey.load_or_create(self.directory)
        proof = key.enrollment_proof(
            '00000000-0000-0000-0000-000000000001',
            '00000000-0000-0000-0000-000000000002',
            '00000000-0000-0000-0000-000000000003',
            'a' * 64,
        )
        signature = proof.pop('signatureHex')
        public = key.public_key_hex
        token_digest = hashlib.sha256(('a' * 64).encode('ascii')).hexdigest()
        canonical = (
            'DUTIVA-SENTINEL-ENROLLMENT-V3\n'
            '00000000-0000-0000-0000-000000000001\n'
            '00000000-0000-0000-0000-000000000002\n'
            '00000000-0000-0000-0000-000000000003\n'
            + key.key_fingerprint + '\n' + token_digest + '\n'
        ).encode('ascii')
        self.assertTrue(hybrid_signature_valid(signature, public, canonical))
        raw = bytearray.fromhex(signature)
        # ADR-0039: corrupting either primitive half must fail closed. These
        # cases keep both mutation directions detectable.
        ed_corrupt = bytearray(raw)
        ed_corrupt[0] ^= 1
        self.assertFalse(hybrid_signature_valid(ed_corrupt.hex(), public, canonical))
        ml_corrupt = bytearray(raw)
        ml_corrupt[64] ^= 1
        self.assertFalse(hybrid_signature_valid(ml_corrupt.hex(), public, canonical))
        ml_tail_corrupt = bytearray(raw)
        ml_tail_corrupt[-1] ^= 1
        self.assertFalse(hybrid_signature_valid(ml_tail_corrupt.hex(), public, canonical))
        # Classical-length material is malformed, never a downgrade path.
        self.assertFalse(hybrid_signature_valid(signature[:128], public, canonical))
        self.assertFalse(hybrid_signature_valid(signature, public[:64], canonical))
        self.assertFalse(hybrid_signature_valid(signature[:-2], public, canonical))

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
        public = hybrid_public_hex('0c' * 32, '0c' * 32)
        path = self.directory / 'device-ed25519.key'
        write_device_key_file(path, '0c' * 32, '0c' * 32)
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
            'key_fingerprint': '9de5f0cb9b7088b0b0c7f8059c2bba1497825205da1f17ca751ae334036888ec',
            'issued_at': '1000',
            'expires_at': '1300',
        }
        signature = proof.pop('signature_hex')
        self.assertEqual(proof, {
            'envelope': envelope,
            'public_key_hex': public,
        })
        self.assertTrue(HYBRID_SIGNATURE_HEX.fullmatch(signature))
        canonical = (
            'DUTIVA-SENTINEL-ENROLLMENT-RENEWAL-V2\n'
            '00000000-0000-0000-0000-000000000301\n'
            '00000000-0000-0000-0000-000000000001\n'
            '00000000-0000-0000-0000-000000000002\n'
            '00000000-0000-0000-0000-000000000003\n'
            + key.key_fingerprint + '\n'
            '1000\n1300\n'
        ).encode('ascii')
        self.assertEqual(
            hashlib.sha256(canonical).hexdigest(),
            '880a1a6b59557c14a99f0eda5a43097297fad802f0ef67eb0fd0f016c73fc7dd',
        )
        self.assertTrue(hybrid_signature_valid(signature, public, canonical))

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
        public = hybrid_public_hex('0c' * 32, '0c' * 32)
        path = self.directory / 'device-ed25519.key'
        write_device_key_file(path, '0c' * 32, '0c' * 32)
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
            'key_fingerprint': '9de5f0cb9b7088b0b0c7f8059c2bba1497825205da1f17ca751ae334036888ec',
            'issued_at': '1000',
            'expires_at': '1300',
        }
        signature = proof.pop('signature_hex')
        self.assertEqual(proof, {
            'envelope': envelope,
            'public_key_hex': public,
        })
        self.assertTrue(HYBRID_SIGNATURE_HEX.fullmatch(signature))
        proof['signature_hex'] = signature
        self.assertTrue(valid_status_proof(proof))
        canonical = (
            'DUTIVA-SENTINEL-ENROLLMENT-STATUS-V2\n'
            '00000000-0000-0000-0000-000000000601\n'
            '00000000-0000-0000-0000-000000000001\n'
            '00000000-0000-0000-0000-000000000002\n'
            '00000000-0000-0000-0000-000000000003\n'
            '9de5f0cb9b7088b0b0c7f8059c2bba1497825205da1f17ca751ae334036888ec\n'
            '1000\n1300\n'
        ).encode('ascii')
        self.assertEqual(
            hashlib.sha256(canonical).hexdigest(),
            'e8ae35a1b48be25a14f4b3c9f5dd1d68630ff547b9519546abc5af1a2607b909',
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
        old_key = DeviceKey(Ed25519PrivateKey.from_private_bytes(bytes([12]) * 32), MLDSA65PrivateKey.from_seed_bytes(bytes([12]) * 32))
        new_key = DeviceKey(Ed25519PrivateKey.from_private_bytes(bytes([13]) * 32), MLDSA65PrivateKey.from_seed_bytes(bytes([13]) * 32))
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
            'old_key_fingerprint': '9de5f0cb9b7088b0b0c7f8059c2bba1497825205da1f17ca751ae334036888ec',
            'new_key_fingerprint': 'f511ccdfe49bfa6be336a39cefad843780b6516e45ef12c123cf2b1e8f468392',
            'token_digest': 'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb',
            'issued_at': '1000',
            'expires_at': '1300',
        }
        old_signature = proof.pop('old_signature_hex')
        new_signature = proof.pop('new_signature_hex')
        self.assertEqual(proof, {
            'envelope': envelope,
            'token': 'a' * 64,
            'old_public_key_hex': old_key.public_key_hex,
            'new_public_key_hex': new_key.public_key_hex,
        })
        self.assertTrue(HYBRID_SIGNATURE_HEX.fullmatch(old_signature))
        self.assertTrue(HYBRID_SIGNATURE_HEX.fullmatch(new_signature))
        canonical = (
            'DUTIVA-SENTINEL-ENROLLMENT-ROTATION-V2\n'
            '00000000-0000-0000-0000-000000000501\n'
            '00000000-0000-0000-0000-000000000001\n'
            '00000000-0000-0000-0000-000000000002\n'
            '00000000-0000-0000-0000-000000000003\n'
            '00000000-0000-0000-0000-000000000004\n'
            '9de5f0cb9b7088b0b0c7f8059c2bba1497825205da1f17ca751ae334036888ec\n'
            'f511ccdfe49bfa6be336a39cefad843780b6516e45ef12c123cf2b1e8f468392\n'
            'ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb\n'
            '1000\n1300\n'
        ).encode('ascii')
        self.assertEqual(
            hashlib.sha256(canonical).hexdigest(),
            'f1aa3c3ebbc74772dda40185ac03ea2f0abd7d538ee0ae719615cc53c9ecbdae',
        )
        self.assertTrue(hybrid_signature_valid(old_signature, old_key.public_key_hex, canonical))
        self.assertTrue(hybrid_signature_valid(new_signature, new_key.public_key_hex, canonical))

    def test_enrollment_rotation_proof_refuses_malformed_facts_and_same_key(self):
        old_key = DeviceKey.load_or_create(self.directory)
        new_key = DeviceKey(Ed25519PrivateKey.from_private_bytes(bytes([13]) * 32), MLDSA65PrivateKey.from_seed_bytes(bytes([13]) * 32))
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
        public = hybrid_public_hex('0f' * 32, '0f' * 32)
        key_path = self.directory / 'device-ed25519.key'
        write_device_key_file(key_path, '0f' * 32, '0f' * 32)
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
        first_public = hybrid_signer_public(21)
        second_public = hybrid_signer_public(22)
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

        evil_ed = Ed25519PrivateKey.from_private_bytes(bytes([9]) * 32)
        evil_ml = MLDSA65PrivateKey.generate()
        evil_public = (
            evil_ed.public_key().public_bytes_raw()
            + evil_ml.public_key().public_bytes_raw()
        ).hex()
        canonical = (
            'DUTIVA-SENTINEL-COMMAND-V2\n'
            + '\n'.join(envelope[field] for field in COMMAND_ORDER) + '\n'
        ).encode('ascii')
        substituted = dict(work)
        substituted['envelope'] = dict(envelope)
        substituted['signature_hex'] = (evil_ed.sign(canonical) + evil_ml.sign(canonical)).hex()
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

        other_public = hybrid_signer_public(23)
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
        signer_ed = Ed25519PrivateKey.from_private_bytes(bytes(range(32)))
        signer_ml = fixture_ml_signer()
        for field in ('tenant_id', 'asset_id', 'enrollment_id'):
            changed = json.loads(json.dumps(work))
            changed['envelope'][field] = '00000000-0000-0000-0000-000000000099'
            canonical = (
                'DUTIVA-SENTINEL-COMMAND-V2\n'
                + '\n'.join(changed['envelope'][name] for name in COMMAND_ORDER) + '\n'
            ).encode('ascii')
            changed['signature_hex'] = (signer_ed.sign(canonical) + signer_ml.sign(canonical)).hex()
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
        public = hybrid_public_hex('0f' * 32, '0f' * 32)
        key_path = self.directory / 'device-ed25519.key'
        write_device_key_file(key_path, '0f' * 32, '0f' * 32)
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
        public = hybrid_public_hex('10' * 32, '10' * 32)
        key_path = self.directory / 'device-ed25519.key'
        write_device_key_file(key_path, '10' * 32, '10' * 32)
        self.assertEqual(DeviceKey.recover_receipt(self.directory), 'pending')
        self.assertEqual(DeviceKey.pending_receipt_proof(self.directory), proof)
        self.assertEqual(DeviceKey.prepare_receipt(self.directory, *facts), proof)

    def test_receipt_proof_matches_fixed_cross_runtime_vector(self):
        public = hybrid_public_hex('07' * 32, '07' * 32)
        path = self.directory / 'device-ed25519.key'
        write_device_key_file(path, '07' * 32, '07' * 32)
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
        signature = proof.pop('signature_hex')
        self.assertEqual(proof, {
            'envelope': envelope,
        })
        self.assertTrue(HYBRID_SIGNATURE_HEX.fullmatch(signature))
        canonical = (
            'DUTIVA-SENTINEL-RECEIPT-V2\n'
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
            '2ccdaa3b4554dfbed40766af428dda4ff5471dfc1aacdace1a31d7206b9a99ac',
        )
        self.assertTrue(hybrid_signature_valid(signature, public, canonical))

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
            '50b0f3ed84159fda9cffcaa085df07741964b40456215f9bab37b0f67add564e3e9f748096d4aa6227ad21eae6187481b5afac408ddf34493f824ac4caa8c50bd73bb4c1437fd75177f36f39f2e3d1d09c8029b6dff04fae5d7ed10fb00f280ba87888ce585ccc1c315a391cc74e1bc4110748d07815ed891da0d8b679a8aa72d90beb5b4144640a888fba142e0d3a63390895f8c2d65b01d7afb89e43b4df5baf41851ce73b2b5e4fd406d84c08b4d1dfa15a472e09294f02f02e9b30f534683d9d704ab6df4b86ba6265ea2875b93d70146919971575a07705e0b20611d50a2e018e57b0027040f14ffca1be6534930f25886c001e25ab05cae820c260c624a9cf5fdf207aaff6a681fb41389ea73f3947ea8490661b1e8c2cc9a5c2116b77a1f8b21cc06f443d583b9132a005cfb7aad63ad8887f02e587be7df229e1078076fa09a4181adec2249eeebb8d2ca6b59243bfceb8ae56dac28b90cbe8b3c6d2d5e8d8e2a8a45d3e88ac0bda543816951832fab54424901002ac12557120411127c201a53e3992da384a96238491193defa86049a2187f31f78c4fbb53037c4636bd66e3403f50638b3b4e47ede9d55d6d66b5d2ea66973d37344ef395b12c4de20aac0e2d3bf1eae93a28b0803290694e7644a5937c140a3033cf3a3da888f028f571f9c0edc48b747a1957f5d33bd56aefc3833911bee9233c0a67c23c10fafe9c9319b8e46986efb6b54acfd2b21d4d5bda90ca98899d2aff09bd7ad5e37aaebc3ceb10b8fd33b4cdd63cd884e9e914383ad017796b0f3dbf8029b2fe5c4bfeef6f3deb82313c019311efa06bef913d135ae045f0ecda9a827b737b6c20e30e483db9e2fcc6fbdde1705e70c1fee5385a7da74a43f5f9203d9df024c25ee581d16f63f659548e6cd8ee12122026ea6c4f630070453e93b0cab8e2c777ba94ae14f38c00ee7a76fda07ebf6f5868683437e64898d63b0090af852a12347bbce354bb3ab645bbebef0f0b1ea7c95d8061685020e0fec082651761539ada2432f58f28789f66d481c813772b891ddaa0e122cac2d2d8ced05e760170fa39928e71535f0630fd7bc0101ad2bc2e1d785cfa22173b0f9a23afdff393de873c72c7eacdf4a6541c27add49806730d60cb5c7af1d55a6495aab90904f330d8a32067d97d5bf67434305af41485b5a9b62ffceb6a747aff49b1eb45f9d60ef8ced67fb3dfd762a83e729b0551ca7765584e834a1c6d4e5ecfc1022e8b366f39e2a2857042d0ac13106604fccc1083b0306e20503cf5dc70566e5b28c74c02f129dca20701b810ab9fa455038883f389c282c243cc17c6397a64165f06600cd1f0909de4560db4d4e58c3d74a245f7a80d8488d5da9f2c9b407299bbadf2a9e3f4e1578b835d301cca93f6b1f17c5d83a97a4eb8c30aee11df22c03dc05b38d33f87865fb84d3de0a9033d490271dfdc4ee30646087d223950fddc18b0ca457946a111cef87f20d4cce6fa6a853a03e9bd55a8edfa33d379c345a8e0093c6700225e6092e7d25431f0a182f38b63becd1cba8c71104cd01cf86b8dd80f1fe1a68ad527c3fc8f847b25868523cbb35d0fc3d16ede12c1d64047bd5977e8962675e905d3baa2c402ee6625b3f43c0dd9098379485fabe6152f2347c1877a4336cc4feda632cf45fcd69b8658793ab921f077d75abc223ddb6d07399ad0fd01bd285e3521bc4bb31e0347c8ea0c46f152a129097a4fd4cc24ded20d9578f28244988720f11a9737add89abf7c077f2e8414063ea40088ed1c610b97c504ebc242f170862d355a0c70afecd3f59a5596646449deaba7835e3fb5cb2a5b941c9c950f823aa6ea851c00ec404bcd4793736a193d3cde20a064114313768e37d842a20f7d7dafdbea2c3ecbf8c0a8e97623de3f48ad64ae031e9e62f1182f75999913228f4c3e29944129b6fa580499a16c461c8e887ba9078ae44dc69656a514a236fd8ce2985e283f03fabfdf817aaa64b19d1fa37bbba821d9af0bc0443e16609b34201a0dbd6855083a236e7f7e215d67e0440b1bb1283b0df8c63c9f6c42f5fa59f72b79d730b763ee80afa7c181a9888864d0b771c61a2898edc79008b3355fd4c5b4fd82772ad9fc3e48a4ef641dbafa2ced6fa2b883f6ad6249f2defe5016117ddacc1e306cf6bc97a38fa2dee58be0ddefc0ccae29149414c887160aa42f9fb8cb8f6e13dda495989056699b337715b60418a544c651b2fd81d27e07dbf7475a624e889b1d4b490b954fc536021376965ea604456be06cdb1f063aede53518d7a6cbeddc45bad19506f44e22d276442e6e0553854ad9b8f8b3cbab742da7a9311926679a7b8bf76a26fddf0645b90a9a65d27857119b1ff8c5d2353d30e2460b34ad2dfb2d6d2a9e334e376b6e1c6c6a861a818c312bc67ebdab1896e7e97a5a2f49ddd19a79c5c8b9bbca7df0104fad335a01c4a95d907d3de15342daa12c2a8444595874a9d139acb2da9232b42b3a8bbeac2dc67650e95d88f599772eeb3078137c0c8622c4435e9d03329ceabc2c028d5b55d2b295752b95ad609d17365ce4bc0d10c27526951db9031b16d48fc6cbbd0722ca8171504fd320de312311e8813435aa3ee03fe9643497a3b667013044c4454e138f1ea4faadc01fc8401daa0adae09f64f8f0be2ca1aba6e9f52dc2529483e18dff4d4e141ee502efa9a65390e7c27cf4aab946a9a84fe685a746b6452090bb661b251be9932da8be4a0b134e0d851a4e47e19ddae419bfa4ceb1245a826a83d8d2c30f786d284220c1e946830146b85f9e9b4f51c944f114105a50820944722f9c7cab01df852394e494edaa7549b1222f6e63031ccc0ad7793aa841331fa29248997a0de6af22c6f88cb553a83b9cf74fdde9168a0190354da312e9b9d2cb8d03ef6deb6ae993d04c487ddda370c65b983a2602c3e5e2dcb91d9470ae02b463c30ea4c763a2b6814b02f27904f1b601c2aee9dfe912cc28817c9e1d741b914d5c0bac0e7f1fbbdc112e1e21bae8c6e0d52266e81c44b8a967d5d6fd33876cf5c28600bbe654ef12bbc895f0e3515a7888b01a745deb69b92c549a1ec99f7e71bbe9229eea9d585b59555c6a194a57b97f00161d85fc660ee2e8a7491ca1c6be7a3673e26e1e14a8a1ce14875a536d42f4278436673925286a7fbbc294dafe202be797c07b16e07280a4ca17abd65eff4e380aa739e8480e3ed41c8f03cb2d407a9b34bda6f45d94bf30fc98a4fdaa755f24f01337642f5123cb9bbb5f9c482cbfc1f6b5261d9c6b0205d487cb5b2007a9b254a54995237e141215a980622ee039b4fef29d893679daca6acacb88d921e3ffaf5a04279d8f0e7b085c5b9d5147c207a1a0a20c015f2a9e72257c9c8184c0d11fd3f33657c4076b7b921d8b58708b6f60126ab282bca3d5d0bfe40d30d27c5bc0d834d6305a87fe79a9aae5945aa2d29fb8565e98fcdcbac3c037dd18fc0da2af5e68c5892367544c0f8fb4abd1936bff11da99a4504a2798466165065eb583fcd618d6fef6f5897430c16f409edc5bb4611ef314d41c231cb1f9b82e6cc629a2408970c2aa2697238598bd437a449769e1d4736f89b295961e858fb4cd2896bb2604a71882162a4c70ec56a1d8c318d7fe4781506265d90b54744a6a77e90d8f06d01074184535f71ec8c7a8109d18326bc1a73eb9d87cc77303df12403f4e108ad9431ff56196502ba550c2ae4dc3d6305fd9cedc5aed89f5f1dceb2ca0179a9232e0385f29957ac9ba285f1298ebf57a10bcbfaff5568a58cf7272421f6bd91df534d2c99bf0a1ba9ea1a9f6f29c186e5813f75c911045be0fc8a91884977ac17d3abdb55665f1373141c16ff3b3c4104953f403b46e5c655014e5a0448593c4491da678db9adb53cf613f50dc105c4a0738f3ddb917fa1284f8a58297794a4eea156447f6b4420962d79f1da5b9e5ea9e7f96877d651f1e3c95dfcf0dfec0566a3fb3d40e459b8b98c73f9570c24a3910b5f472e19c55bd7ceab7d9c0e86c4e25c5779f6e799116abdcaf2f769c9a0f547498fadfd6aadaae373a1b0d806b34059cf0e276788b28b7b08e584dec61705582521e28bd40418cfec0df6d974ce924870065b105fd98a9565784c38ff43a1bcb2e33c60e8d6ee21108ed03c37e9a06e705476db7995656cec8ab030f1bdbb806abe75beba54381a6f8c373e8cf43116b952cb91818829ce1e41ee89d20f4b9cf6dc7dad091c4548b379f6c7aa35f9cf1b8c790108c8f4e9fdd3adc8d39386327899f600ebe488c227e48b027e40356dbf25d8cffacf0bbb923e39c59a955beda5326a6f44f0e0d0211480bc059cf25b8d2c1328052ae2e0ba4f61c06819ac50a2b67c3b2c3f5b31cc7378606562762ca47efc46f86625314981012fce900e58384bad42ccff9883b0279d9cb28b8ee71d15cd537cf063e0915c38e90c5e55d807b5ca7c77732645caa3849646f8cd18318af333e2ef11fef5409124e41843b00042302ff7cefdca4e2a2f0936c784a0fde359b41aa6cfabc31b83fc58c9bcf1142bf4f279fc7128d05fc245dbe4fdbbf81d31cd348afb26d595df86fc7d3e630f5d525167e2969efdb1c859aad883432558a4d18c62b2fb59956c8f97a6966134afe953ecbaf1c501cbd53c38ce63a9d787ef7882c74632db5d7e922243a4446495055ee276b88abacba1970a5fb1a1f286491a7c3d749508692b0b5e7f600000000000000000000000000000000040d13171f27',
            'ed4928c628d1c2c6eae90338905995612959273a5c63f93636c14614ac8737d1553cf52b482de59d66010ef924e8a5cb3fb988e0576dae45d1122797a1df17ce870a3e468e59f38024213bcaf7ef8bbcee260440c32852c748b35b60d3c4e20725309e897679c32cc6468f4cb0fcbcff137f5a2fd43fa40ce3b09381608827d6c5b6d65bd458c141166b75438b585668aa99550d9cf17f67770973ce7da1aba90bda4d1ab98d3c86aa250910d79a3a1a7557d10578386bf1a37879a4ad476928c9002240972328f1a978c587e754fa9225c27ad96752f1129c04c59cd12c650263b29b2541678eab1701ce43bd06b4786f4799ec9867f75ba426bbad5635efd00157113937b0c697bd08dd61920a2fcbf6b4f5b28ff8eef5f37068d70a8c2959c6634765129f81cb8cd64c550e5efdce8a1bbdee30163fd6cd6942a831f6e7121f9cddebc90099829fca8d1e08fb575461f6c9c0bd3791a0755317e0dba5e4e6cbaf3fb14883438ede6a93a979778ec5c2d25a1de8e5c253e61c0355a7fd71e7b815482d3e90af69b93f00895e7e3350b710d8cef9bb4a949a4bee60f49d1ed07dfddacf38941c277eee35cdb54ac1e8a5bbc16ff1373f20f35abe1b992040c55d5088685004b03efa6d4f3191256b003a3c87a535c22ffa24101a7ac67f310c39b6751013840dd3a11d436e0447df027281c2dc8d448cca588bfbe013c9c72b154dc75b91021a75621d4b5d0e6e3383bd12cfe05588fa59be2686189ad1f38f5bdaa56957152d050e6e6b588f346598210ef8b7795a98c223e2fbd584ccaad177bc6b68584f1375650f23fa6e57df1d84d75022fae53aa545f31cad1e9e9e91e9135935e2a2c3047e2e9ea1a7b82f3ef63fd7e5f73b53ee01a8f249a426f28f8a8300a45adb74b66bdec601a6bd855160b2bb39132492a13156144fab6b994c732ae3786225eb0842308d678a28e04957936d9d126d7aedb2e8da386aed64da6c83a6637800b424bf64b12a00ec50c2fcd11e9117ccb92eb40a222fb53c7eebe0091d818089906bd4a5ef77c3e2cb9b313d2ec6dff833405e68d86460e9e9dd22fcc9b69d0acc028e2d2b7d35c3c3c1a386e38b1b306f885df2ffaa1626bf17a03effe445331f1efdc86fc1479d0ba9ac82a5ef570d92fbb8b609178cce96447689b46f770a3eaf970392968d8fbe0eabd1b1519862c7761413a27ef22e8e8b62371278ba3692c8f50a70383c9fc9d7935c9f5741155d9c10b2c99e05aa2a49cf044c6f95ec4763be0a47a2a8a5c73301184c8cc6001609c3dc769c55854801b1d0dd9d82db49a18b15cdf60c639e6854de7136e6814c89946042c533c991e55012fe769eb2ce44c2421302dd2427d2fbfc54f6084314b7be697778b4588f74442051cd5222924b0fefcdc68592d479b3dc82990824edaa15d3e8fc4523a24dc92bfcb6e5491ef1a24f8d11ca2e3daf8169cf8659552745172f0cf7260ae2a8e2973ed5941b57252adee91eb1037beb811ecea6c76e3d14f265590aec9b66f4b7e0e23f5fe70dbbb56a6b4b0a32c2e3a5d73bd0d9b9e11d86a3f55d7f96f1ee994d27f7dac4ae0cb818e03160c342357b580d94f26bcdacedf863076ee5b4d5b1ac6c070c3d79b4e8e551a66b23463c8816d46de045a73de38fd4c74e10308b16e8208749a6e9af4e76b7d13c853eacc39d61a3fd58ee65fa9a839bbb645805f71def0a2e4f141701ba6a7b47f4125a0e23306e35a5b6e04327ec5676a0595a9c5ba659701f65877151c5571bc0d32ff487fc4ed8cbfc8e06d6951224d4b754582a370af862dc3cb53239819c703696f66f64e8ae449c385b54c6bb51775ebb8f2b63933d66c071cc688417989aa58067cde96fdd6f7440d02730f5e935492f6f55588eebcf33d37b93f15dd38ec558c557bf2ca60d610e4d8d89be04e01e85c2d2ba070d44713cdd87a6eefec5fd94b2ec0eb935b9bc1bd54090af147570e86de86fa739c585edc2ff470ff371bbcdd6897e037d33abadb4e85ef17079c0a920bd925e7375713afd0bddb8aabca985c7da565e7ab1c9841a59f0c6830f4a42fbc9108b75ea020fbb68a28fa5c77ea3e4d54df9274db988f0be05fdbc3a630617212c5eff124b72e6dd5fe5a4cca86ef46fd517ab353ca770a063eb5b8d02422d34793b2cdd357aed90b05b3db271ae8aa2b65e2101fb944e93aa8342fa7f919f626c0cc5a98889cf314741530295a550544203aaa8e54aec176d7413b425d770d1f399e8bfda13cd6cdc57c83c005a92fb9756ede91477373ed56ba6ac5b0e6a9cf2024d8fc38dc64d4cbb2271b46abb2e7d509a9e8e5d88addcfcfa97d343a6eaea0b6156b628bbeddb43cc4c1858f06ff80932a41fe3b5af3794ccfb2c4dcb686ed32677c0e955dfa2561b88169e80cf57cd4def3860d3b3785e3c3ff3ad7af23d7f91f1a29e32fde1d670bca31d781a8c0f508ad94e8ee20307b13019986f9490bfa36cec808668f08a31b3ca58e6d940ef3d0c63cba9ee5abd935e14cfc12676f4b06f4298bdc3b366cb7e873499625f59cf7ea332a218f374a578c7403a44e3b36eee97ecfdb9d28c1a8b4d378fd229bb5f023efc86a68942df4f8ef32a55056faf99ae7f326f2b5fab77f745efaf5fe8cd4718c81d5e0791c1238899073b6b849a9697d3e3b7032a026376003a1761fe8d845be836e3eac126b558cd99a12d2d74807defc331499bc925d0d13050937b8bbf10e3985306078389e4079a48135542b8f11a3a85fda399e181b6d8e606381f72f91476f5e3abb09ef531',
            1100,
        )
        self.assertEqual(
            digest,
            '7ac29873d9295c81f63cacceb4bd60e4aa2b53547e7ab75d35340cb302dc697d',
        )
        canonical = (
            'DUTIVA-SENTINEL-COMMAND-V2\n'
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
        signature = '50b0f3ed84159fda9cffcaa085df07741964b40456215f9bab37b0f67add564e3e9f748096d4aa6227ad21eae6187481b5afac408ddf34493f824ac4caa8c50bd73bb4c1437fd75177f36f39f2e3d1d09c8029b6dff04fae5d7ed10fb00f280ba87888ce585ccc1c315a391cc74e1bc4110748d07815ed891da0d8b679a8aa72d90beb5b4144640a888fba142e0d3a63390895f8c2d65b01d7afb89e43b4df5baf41851ce73b2b5e4fd406d84c08b4d1dfa15a472e09294f02f02e9b30f534683d9d704ab6df4b86ba6265ea2875b93d70146919971575a07705e0b20611d50a2e018e57b0027040f14ffca1be6534930f25886c001e25ab05cae820c260c624a9cf5fdf207aaff6a681fb41389ea73f3947ea8490661b1e8c2cc9a5c2116b77a1f8b21cc06f443d583b9132a005cfb7aad63ad8887f02e587be7df229e1078076fa09a4181adec2249eeebb8d2ca6b59243bfceb8ae56dac28b90cbe8b3c6d2d5e8d8e2a8a45d3e88ac0bda543816951832fab54424901002ac12557120411127c201a53e3992da384a96238491193defa86049a2187f31f78c4fbb53037c4636bd66e3403f50638b3b4e47ede9d55d6d66b5d2ea66973d37344ef395b12c4de20aac0e2d3bf1eae93a28b0803290694e7644a5937c140a3033cf3a3da888f028f571f9c0edc48b747a1957f5d33bd56aefc3833911bee9233c0a67c23c10fafe9c9319b8e46986efb6b54acfd2b21d4d5bda90ca98899d2aff09bd7ad5e37aaebc3ceb10b8fd33b4cdd63cd884e9e914383ad017796b0f3dbf8029b2fe5c4bfeef6f3deb82313c019311efa06bef913d135ae045f0ecda9a827b737b6c20e30e483db9e2fcc6fbdde1705e70c1fee5385a7da74a43f5f9203d9df024c25ee581d16f63f659548e6cd8ee12122026ea6c4f630070453e93b0cab8e2c777ba94ae14f38c00ee7a76fda07ebf6f5868683437e64898d63b0090af852a12347bbce354bb3ab645bbebef0f0b1ea7c95d8061685020e0fec082651761539ada2432f58f28789f66d481c813772b891ddaa0e122cac2d2d8ced05e760170fa39928e71535f0630fd7bc0101ad2bc2e1d785cfa22173b0f9a23afdff393de873c72c7eacdf4a6541c27add49806730d60cb5c7af1d55a6495aab90904f330d8a32067d97d5bf67434305af41485b5a9b62ffceb6a747aff49b1eb45f9d60ef8ced67fb3dfd762a83e729b0551ca7765584e834a1c6d4e5ecfc1022e8b366f39e2a2857042d0ac13106604fccc1083b0306e20503cf5dc70566e5b28c74c02f129dca20701b810ab9fa455038883f389c282c243cc17c6397a64165f06600cd1f0909de4560db4d4e58c3d74a245f7a80d8488d5da9f2c9b407299bbadf2a9e3f4e1578b835d301cca93f6b1f17c5d83a97a4eb8c30aee11df22c03dc05b38d33f87865fb84d3de0a9033d490271dfdc4ee30646087d223950fddc18b0ca457946a111cef87f20d4cce6fa6a853a03e9bd55a8edfa33d379c345a8e0093c6700225e6092e7d25431f0a182f38b63becd1cba8c71104cd01cf86b8dd80f1fe1a68ad527c3fc8f847b25868523cbb35d0fc3d16ede12c1d64047bd5977e8962675e905d3baa2c402ee6625b3f43c0dd9098379485fabe6152f2347c1877a4336cc4feda632cf45fcd69b8658793ab921f077d75abc223ddb6d07399ad0fd01bd285e3521bc4bb31e0347c8ea0c46f152a129097a4fd4cc24ded20d9578f28244988720f11a9737add89abf7c077f2e8414063ea40088ed1c610b97c504ebc242f170862d355a0c70afecd3f59a5596646449deaba7835e3fb5cb2a5b941c9c950f823aa6ea851c00ec404bcd4793736a193d3cde20a064114313768e37d842a20f7d7dafdbea2c3ecbf8c0a8e97623de3f48ad64ae031e9e62f1182f75999913228f4c3e29944129b6fa580499a16c461c8e887ba9078ae44dc69656a514a236fd8ce2985e283f03fabfdf817aaa64b19d1fa37bbba821d9af0bc0443e16609b34201a0dbd6855083a236e7f7e215d67e0440b1bb1283b0df8c63c9f6c42f5fa59f72b79d730b763ee80afa7c181a9888864d0b771c61a2898edc79008b3355fd4c5b4fd82772ad9fc3e48a4ef641dbafa2ced6fa2b883f6ad6249f2defe5016117ddacc1e306cf6bc97a38fa2dee58be0ddefc0ccae29149414c887160aa42f9fb8cb8f6e13dda495989056699b337715b60418a544c651b2fd81d27e07dbf7475a624e889b1d4b490b954fc536021376965ea604456be06cdb1f063aede53518d7a6cbeddc45bad19506f44e22d276442e6e0553854ad9b8f8b3cbab742da7a9311926679a7b8bf76a26fddf0645b90a9a65d27857119b1ff8c5d2353d30e2460b34ad2dfb2d6d2a9e334e376b6e1c6c6a861a818c312bc67ebdab1896e7e97a5a2f49ddd19a79c5c8b9bbca7df0104fad335a01c4a95d907d3de15342daa12c2a8444595874a9d139acb2da9232b42b3a8bbeac2dc67650e95d88f599772eeb3078137c0c8622c4435e9d03329ceabc2c028d5b55d2b295752b95ad609d17365ce4bc0d10c27526951db9031b16d48fc6cbbd0722ca8171504fd320de312311e8813435aa3ee03fe9643497a3b667013044c4454e138f1ea4faadc01fc8401daa0adae09f64f8f0be2ca1aba6e9f52dc2529483e18dff4d4e141ee502efa9a65390e7c27cf4aab946a9a84fe685a746b6452090bb661b251be9932da8be4a0b134e0d851a4e47e19ddae419bfa4ceb1245a826a83d8d2c30f786d284220c1e946830146b85f9e9b4f51c944f114105a50820944722f9c7cab01df852394e494edaa7549b1222f6e63031ccc0ad7793aa841331fa29248997a0de6af22c6f88cb553a83b9cf74fdde9168a0190354da312e9b9d2cb8d03ef6deb6ae993d04c487ddda370c65b983a2602c3e5e2dcb91d9470ae02b463c30ea4c763a2b6814b02f27904f1b601c2aee9dfe912cc28817c9e1d741b914d5c0bac0e7f1fbbdc112e1e21bae8c6e0d52266e81c44b8a967d5d6fd33876cf5c28600bbe654ef12bbc895f0e3515a7888b01a745deb69b92c549a1ec99f7e71bbe9229eea9d585b59555c6a194a57b97f00161d85fc660ee2e8a7491ca1c6be7a3673e26e1e14a8a1ce14875a536d42f4278436673925286a7fbbc294dafe202be797c07b16e07280a4ca17abd65eff4e380aa739e8480e3ed41c8f03cb2d407a9b34bda6f45d94bf30fc98a4fdaa755f24f01337642f5123cb9bbb5f9c482cbfc1f6b5261d9c6b0205d487cb5b2007a9b254a54995237e141215a980622ee039b4fef29d893679daca6acacb88d921e3ffaf5a04279d8f0e7b085c5b9d5147c207a1a0a20c015f2a9e72257c9c8184c0d11fd3f33657c4076b7b921d8b58708b6f60126ab282bca3d5d0bfe40d30d27c5bc0d834d6305a87fe79a9aae5945aa2d29fb8565e98fcdcbac3c037dd18fc0da2af5e68c5892367544c0f8fb4abd1936bff11da99a4504a2798466165065eb583fcd618d6fef6f5897430c16f409edc5bb4611ef314d41c231cb1f9b82e6cc629a2408970c2aa2697238598bd437a449769e1d4736f89b295961e858fb4cd2896bb2604a71882162a4c70ec56a1d8c318d7fe4781506265d90b54744a6a77e90d8f06d01074184535f71ec8c7a8109d18326bc1a73eb9d87cc77303df12403f4e108ad9431ff56196502ba550c2ae4dc3d6305fd9cedc5aed89f5f1dceb2ca0179a9232e0385f29957ac9ba285f1298ebf57a10bcbfaff5568a58cf7272421f6bd91df534d2c99bf0a1ba9ea1a9f6f29c186e5813f75c911045be0fc8a91884977ac17d3abdb55665f1373141c16ff3b3c4104953f403b46e5c655014e5a0448593c4491da678db9adb53cf613f50dc105c4a0738f3ddb917fa1284f8a58297794a4eea156447f6b4420962d79f1da5b9e5ea9e7f96877d651f1e3c95dfcf0dfec0566a3fb3d40e459b8b98c73f9570c24a3910b5f472e19c55bd7ceab7d9c0e86c4e25c5779f6e799116abdcaf2f769c9a0f547498fadfd6aadaae373a1b0d806b34059cf0e276788b28b7b08e584dec61705582521e28bd40418cfec0df6d974ce924870065b105fd98a9565784c38ff43a1bcb2e33c60e8d6ee21108ed03c37e9a06e705476db7995656cec8ab030f1bdbb806abe75beba54381a6f8c373e8cf43116b952cb91818829ce1e41ee89d20f4b9cf6dc7dad091c4548b379f6c7aa35f9cf1b8c790108c8f4e9fdd3adc8d39386327899f600ebe488c227e48b027e40356dbf25d8cffacf0bbb923e39c59a955beda5326a6f44f0e0d0211480bc059cf25b8d2c1328052ae2e0ba4f61c06819ac50a2b67c3b2c3f5b31cc7378606562762ca47efc46f86625314981012fce900e58384bad42ccff9883b0279d9cb28b8ee71d15cd537cf063e0915c38e90c5e55d807b5ca7c77732645caa3849646f8cd18318af333e2ef11fef5409124e41843b00042302ff7cefdca4e2a2f0936c784a0fde359b41aa6cfabc31b83fc58c9bcf1142bf4f279fc7128d05fc245dbe4fdbbf81d31cd348afb26d595df86fc7d3e630f5d525167e2969efdb1c859aad883432558a4d18c62b2fb59956c8f97a6966134afe953ecbaf1c501cbd53c38ce63a9d787ef7882c74632db5d7e922243a4446495055ee276b88abacba1970a5fb1a1f286491a7c3d749508692b0b5e7f600000000000000000000000000000000040d13171f27'
        public = 'ed4928c628d1c2c6eae90338905995612959273a5c63f93636c14614ac8737d1553cf52b482de59d66010ef924e8a5cb3fb988e0576dae45d1122797a1df17ce870a3e468e59f38024213bcaf7ef8bbcee260440c32852c748b35b60d3c4e20725309e897679c32cc6468f4cb0fcbcff137f5a2fd43fa40ce3b09381608827d6c5b6d65bd458c141166b75438b585668aa99550d9cf17f67770973ce7da1aba90bda4d1ab98d3c86aa250910d79a3a1a7557d10578386bf1a37879a4ad476928c9002240972328f1a978c587e754fa9225c27ad96752f1129c04c59cd12c650263b29b2541678eab1701ce43bd06b4786f4799ec9867f75ba426bbad5635efd00157113937b0c697bd08dd61920a2fcbf6b4f5b28ff8eef5f37068d70a8c2959c6634765129f81cb8cd64c550e5efdce8a1bbdee30163fd6cd6942a831f6e7121f9cddebc90099829fca8d1e08fb575461f6c9c0bd3791a0755317e0dba5e4e6cbaf3fb14883438ede6a93a979778ec5c2d25a1de8e5c253e61c0355a7fd71e7b815482d3e90af69b93f00895e7e3350b710d8cef9bb4a949a4bee60f49d1ed07dfddacf38941c277eee35cdb54ac1e8a5bbc16ff1373f20f35abe1b992040c55d5088685004b03efa6d4f3191256b003a3c87a535c22ffa24101a7ac67f310c39b6751013840dd3a11d436e0447df027281c2dc8d448cca588bfbe013c9c72b154dc75b91021a75621d4b5d0e6e3383bd12cfe05588fa59be2686189ad1f38f5bdaa56957152d050e6e6b588f346598210ef8b7795a98c223e2fbd584ccaad177bc6b68584f1375650f23fa6e57df1d84d75022fae53aa545f31cad1e9e9e91e9135935e2a2c3047e2e9ea1a7b82f3ef63fd7e5f73b53ee01a8f249a426f28f8a8300a45adb74b66bdec601a6bd855160b2bb39132492a13156144fab6b994c732ae3786225eb0842308d678a28e04957936d9d126d7aedb2e8da386aed64da6c83a6637800b424bf64b12a00ec50c2fcd11e9117ccb92eb40a222fb53c7eebe0091d818089906bd4a5ef77c3e2cb9b313d2ec6dff833405e68d86460e9e9dd22fcc9b69d0acc028e2d2b7d35c3c3c1a386e38b1b306f885df2ffaa1626bf17a03effe445331f1efdc86fc1479d0ba9ac82a5ef570d92fbb8b609178cce96447689b46f770a3eaf970392968d8fbe0eabd1b1519862c7761413a27ef22e8e8b62371278ba3692c8f50a70383c9fc9d7935c9f5741155d9c10b2c99e05aa2a49cf044c6f95ec4763be0a47a2a8a5c73301184c8cc6001609c3dc769c55854801b1d0dd9d82db49a18b15cdf60c639e6854de7136e6814c89946042c533c991e55012fe769eb2ce44c2421302dd2427d2fbfc54f6084314b7be697778b4588f74442051cd5222924b0fefcdc68592d479b3dc82990824edaa15d3e8fc4523a24dc92bfcb6e5491ef1a24f8d11ca2e3daf8169cf8659552745172f0cf7260ae2a8e2973ed5941b57252adee91eb1037beb811ecea6c76e3d14f265590aec9b66f4b7e0e23f5fe70dbbb56a6b4b0a32c2e3a5d73bd0d9b9e11d86a3f55d7f96f1ee994d27f7dac4ae0cb818e03160c342357b580d94f26bcdacedf863076ee5b4d5b1ac6c070c3d79b4e8e551a66b23463c8816d46de045a73de38fd4c74e10308b16e8208749a6e9af4e76b7d13c853eacc39d61a3fd58ee65fa9a839bbb645805f71def0a2e4f141701ba6a7b47f4125a0e23306e35a5b6e04327ec5676a0595a9c5ba659701f65877151c5571bc0d32ff487fc4ed8cbfc8e06d6951224d4b754582a370af862dc3cb53239819c703696f66f64e8ae449c385b54c6bb51775ebb8f2b63933d66c071cc688417989aa58067cde96fdd6f7440d02730f5e935492f6f55588eebcf33d37b93f15dd38ec558c557bf2ca60d610e4d8d89be04e01e85c2d2ba070d44713cdd87a6eefec5fd94b2ec0eb935b9bc1bd54090af147570e86de86fa739c585edc2ff470ff371bbcdd6897e037d33abadb4e85ef17079c0a920bd925e7375713afd0bddb8aabca985c7da565e7ab1c9841a59f0c6830f4a42fbc9108b75ea020fbb68a28fa5c77ea3e4d54df9274db988f0be05fdbc3a630617212c5eff124b72e6dd5fe5a4cca86ef46fd517ab353ca770a063eb5b8d02422d34793b2cdd357aed90b05b3db271ae8aa2b65e2101fb944e93aa8342fa7f919f626c0cc5a98889cf314741530295a550544203aaa8e54aec176d7413b425d770d1f399e8bfda13cd6cdc57c83c005a92fb9756ede91477373ed56ba6ac5b0e6a9cf2024d8fc38dc64d4cbb2271b46abb2e7d509a9e8e5d88addcfcfa97d343a6eaea0b6156b628bbeddb43cc4c1858f06ff80932a41fe3b5af3794ccfb2c4dcb686ed32677c0e955dfa2561b88169e80cf57cd4def3860d3b3785e3c3ff3ad7af23d7f91f1a29e32fde1d670bca31d781a8c0f508ad94e8ee20307b13019986f9490bfa36cec808668f08a31b3ca58e6d940ef3d0c63cba9ee5abd935e14cfc12676f4b06f4298bdc3b366cb7e873499625f59cf7ea332a218f374a578c7403a44e3b36eee97ecfdb9d28c1a8b4d378fd229bb5f023efc86a68942df4f8ef32a55056faf99ae7f326f2b5fab77f745efaf5fe8cd4718c81d5e0791c1238899073b6b849a9697d3e3b7032a026376003a1761fe8d845be836e3eac126b558cd99a12d2d74807defc331499bc925d0d13050937b8bbf10e3985306078389e4079a48135542b8f11a3a85fda399e181b6d8e606381f72f91476f5e3abb09ef531'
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
        wrong_public = '0' + public[1:] if public[0] != '0' else '1' + public[1:]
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
        ed_private = Ed25519PrivateKey.from_private_bytes(bytes(range(32)))
        ml_private = MLDSA65PrivateKey.generate()
        public = (
            ed_private.public_key().public_bytes_raw()
            + ml_private.public_key().public_bytes_raw()
        ).hex()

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
                'DUTIVA-SENTINEL-COMMAND-V2\n'
                + '\n'.join(envelope[field] for field in fields) + '\n'
            ).encode('ascii')
            signature = ed_private.sign(canonical) + ml_private.sign(canonical)
            return envelope, payload.hex(), signature.hex()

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
        public = hybrid_public_hex('0c' * 32, '0c' * 32)
        path = self.directory / 'device-ed25519.key'
        original = DeviceKey._text(public, seed, seed)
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
