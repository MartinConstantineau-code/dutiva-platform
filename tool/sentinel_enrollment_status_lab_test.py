"""Enrollment-status polling laboratory tests. No live target."""
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.asymmetric.mldsa import MLDSA65PrivateKey
from sentinel_agent_lab import DeviceKey, HYBRID_SIGNATURE_HEX, hybrid_signature_valid
from sentinel_enrollment_status_lab import (
    MAX_STATUS_RESPONSE_BYTES,
    parse_status_response,
    run_enrollment_status_poll,
    submit_enrollment_status_proof,
    valid_status_outcome,
)

ORG = '00000000-0000-0000-0000-000000000001'
ASSET = '00000000-0000-0000-0000-000000000002'
ENROLLMENT = '00000000-0000-0000-0000-000000000003'
STATUS = '00000000-0000-0000-0000-000000000601'
THROUGH = '2027-01-19T17:23:46.019752Z'
INITIAL_THROUGH = '2027-01-01T00:00:00Z'


def outcome(status_id=STATUS, enrollment_state='active', organization_state='active', asset_state='active'):
    return {
        'status': 'enrollment_status',
        'status_id': status_id,
        'enrollment_state': enrollment_state,
        'organization_state': organization_state,
        'asset_state': asset_state,
        'enrolled_through': THROUGH,
    }


class EnrollmentStatusTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)

    def enroll(self):
        key = DeviceKey.load_or_create(self.directory)
        DeviceKey.record_enrollment_schedule(self.directory, ORG, ASSET, {
            'status': 'enrolled',
            'enrollment_id': ENROLLMENT,
            'enrolled_through': INITIAL_THROUGH,
        })
        return key

    def test_response_shape_and_state_boundaries_are_exact(self):
        for enrollment_state in ('active', 'expired', 'revoked'):
            for organization_state in ('active', 'deletion_requested'):
                for asset_state in ('active', 'archived', 'unsupported'):
                    value = outcome(
                        enrollment_state=enrollment_state,
                        organization_state=organization_state,
                        asset_state=asset_state,
                    )
                    self.assertTrue(valid_status_outcome(value, STATUS))
                    raw = json.dumps(value).encode('utf-8')
                    self.assertEqual(parse_status_response(raw, STATUS), value)
        bad_shapes = [
            None,
            {},
            dict(outcome(), status='renewed'),
            dict(outcome(), status_id='00000000-0000-0000-0000-000000000602'),
            dict(outcome(), enrollment_state='missing'),
            dict(outcome(), organization_state='missing'),
            dict(outcome(), asset_state='missing'),
            dict(outcome(), enrolled_through='not-a-time'),
            {**outcome(), 'extra': True},
        ]
        for value in bad_shapes:
            self.assertFalse(valid_status_outcome(value, STATUS), value)
        self.assertIsNone(parse_status_response(b'{', STATUS))
        self.assertIsNone(parse_status_response(
            json.dumps(outcome()).encode('utf-8') + b' ' * MAX_STATUS_RESPONSE_BYTES,
            STATUS,
        ))

    def test_fixed_cross_runtime_proof_vector(self):
        key = self.enroll()
        ed_seed = '0c' * 32
        path = self.directory / 'device-ed25519.key'
        ed = Ed25519PrivateKey.from_private_bytes(bytes.fromhex(ed_seed))
        ml = MLDSA65PrivateKey.from_seed_bytes(bytes.fromhex(ed_seed))
        public = (ed.public_key().public_bytes_raw() + ml.public_key().public_bytes_raw()).hex()
        path.write_bytes(DeviceKey._text(public, ed_seed, ed_seed))
        path.chmod(0o600)
        key = DeviceKey.load_or_create(self.directory)
        proof = key.enrollment_status_proof(STATUS, ORG, ASSET, ENROLLMENT, '1000', '1300')
        signature = proof['signature_hex']
        self.assertIsNotNone(HYBRID_SIGNATURE_HEX.fullmatch(signature))
        canonical = (
            'DUTIVA-SENTINEL-ENROLLMENT-STATUS-V2\n'
            f'{STATUS}\n{ORG}\n{ASSET}\n{ENROLLMENT}\n'
            '9de5f0cb9b7088b0b0c7f8059c2bba1497825205da1f17ca751ae334036888ec\n'
            '1000\n1300\n'
        ).encode('ascii')
        self.assertEqual(
            hashlib.sha256(canonical).hexdigest(),
            'e8ae35a1b48be25a14f4b3c9f5dd1d68630ff547b9519546abc5af1a2607b909',
        )
        self.assertTrue(hybrid_signature_valid(signature, public, canonical))

    def test_unenrolled_poll_uses_no_transport(self):
        result = run_enrollment_status_poll(
            self.directory,
            lambda _proof: self.fail('transport used'),
            1000,
            status_id_factory=lambda: STATUS,
        )
        self.assertEqual(result, {'status': 'unenrolled'})

    def test_successful_poll_signs_fresh_exact_proof_and_returns_exact_status(self):
        self.enroll()
        proofs = []

        def submit(proof):
            proofs.append(proof)
            return outcome(status_id=proof['envelope']['status_id'], enrollment_state='revoked')

        result = run_enrollment_status_poll(
            self.directory,
            submit,
            1000,
            status_id_factory=lambda: STATUS,
        )
        self.assertEqual(len(proofs), 1)
        envelope = proofs[0]['envelope']
        self.assertEqual(envelope['status_id'], STATUS)
        self.assertEqual(envelope['tenant_id'], ORG)
        self.assertEqual(envelope['asset_id'], ASSET)
        self.assertEqual(envelope['enrollment_id'], ENROLLMENT)
        self.assertEqual(envelope['issued_at'], '1000')
        self.assertEqual(envelope['expires_at'], '1240')
        self.assertEqual(result['status'], 'enrollment_status')
        self.assertEqual(result['enrollment_state'], 'revoked')
        self.assertEqual(result['enrolled_through'], THROUGH)
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory)['renewed_through'], INITIAL_THROUGH)

    def test_active_poll_advances_but_never_regresses_local_schedule(self):
        self.enroll()
        result = run_enrollment_status_poll(
            self.directory,
            lambda proof: outcome(status_id=proof['envelope']['status_id']),
            1000,
            status_id_factory=lambda: STATUS,
        )
        self.assertEqual(result['status'], 'enrollment_status')
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory)['renewed_through'], THROUGH)
        older = dict(outcome(status_id=STATUS), enrolled_through=INITIAL_THROUGH)
        result = run_enrollment_status_poll(
            self.directory,
            lambda _proof: older,
            1000,
            status_id_factory=lambda: STATUS,
        )
        self.assertEqual(result['status'], 'enrollment_status')
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory)['renewed_through'], THROUGH)

    def test_transport_failure_and_invalid_returned_status_are_distinct(self):
        self.enroll()
        failed = run_enrollment_status_poll(
            self.directory,
            lambda _proof: None,
            1000,
            status_id_factory=lambda: STATUS,
        )
        self.assertEqual(failed, {'status': 'transport_failed', 'status_id': STATUS})
        invalid = run_enrollment_status_poll(
            self.directory,
            lambda _proof: outcome(status_id='00000000-0000-0000-0000-000000000602'),
            1000,
            status_id_factory=lambda: STATUS,
        )
        self.assertEqual(invalid, {'status': 'invalid_status', 'status_id': STATUS})

    def test_each_poll_uses_a_fresh_identity(self):
        self.enroll()
        proofs = []
        identities = iter((
            '00000000-0000-0000-0000-000000000601',
            '00000000-0000-0000-0000-000000000602',
        ))
        for _ in range(2):
            run_enrollment_status_poll(
                self.directory,
                proofs.append,
                1000,
                status_id_factory=lambda: next(identities),
            )
        self.assertNotEqual(proofs[0]['envelope']['status_id'], proofs[1]['envelope']['status_id'])
        self.assertNotEqual(proofs[0]['signature_hex'], proofs[1]['signature_hex'])

    def test_clock_identity_and_lifetime_are_validated(self):
        self.enroll()
        for now, lifetime, identity in [
            (0, 240, STATUS),
            (1000, 0, STATUS),
            (1000, 301, STATUS),
            (1000, 240, 'not-a-uuid'),
        ]:
            with self.assertRaises(ValueError):
                run_enrollment_status_poll(
                    self.directory,
                    lambda _proof: None,
                    now,
                    proof_lifetime_seconds=lifetime,
                    status_id_factory=lambda: identity,
                )

    def test_transport_requires_the_shared_endpoint_url_boundary(self):
        key = self.enroll()
        proof = key.enrollment_status_proof(STATUS, ORG, ASSET, ENROLLMENT, '1000', '1240')
        with self.assertRaises(ValueError):
            submit_enrollment_status_proof('http://example.com/', proof)


if __name__ == '__main__':
    unittest.main()
