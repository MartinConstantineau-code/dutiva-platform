"""Enrollment-status polling laboratory tests. No live target."""
import hashlib
import json
import tempfile
import unittest
from pathlib import Path

from sentinel_agent_lab import DeviceKey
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
        seed = '0c' * 32
        public = '0b513ad9b4924015ca0902ed079044d3ac5dbec2306f06948c10da8eb6e39f2d'
        path = self.directory / 'device-ed25519.key'
        path.write_bytes(DeviceKey._text(public, seed))
        path.chmod(0o600)
        key = DeviceKey.load_or_create(self.directory)
        proof = key.enrollment_status_proof(STATUS, ORG, ASSET, ENROLLMENT, '1000', '1300')
        self.assertEqual(
            proof['signature_hex'],
            'e67b8604e58336b6ce158a26e08f02b4da2a54c0bd609327b2a7ac0edda2b3d6'
            'aec05a320bd3ac11fa99b0896d2c0757182eb2545c917b62754fc27d556fae03',
        )
        canonical = (
            'DUTIVA-SENTINEL-ENROLLMENT-STATUS-V1\n'
            f'{STATUS}\n{ORG}\n{ASSET}\n{ENROLLMENT}\n'
            'ed23d853125a3acff2782dddf84e018ebc85942ebf328ff1287202a479964207\n'
            '1000\n1300\n'
        ).encode('ascii')
        self.assertEqual(
            hashlib.sha256(canonical).hexdigest(),
            '87bb789e02bf7c32579c78d781448b1e22bb9bdf01a035c4703f018db6394b83',
        )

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
