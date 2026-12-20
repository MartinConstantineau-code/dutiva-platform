"""Enrollment-renewal scheduler/transport laboratory tests."""
import json
import os
import tempfile
import threading
import unittest
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
from pathlib import Path

from sentinel_agent_lab import DeviceKey
from sentinel_renewal_lab import (
    parse_renewal_response,
    renewal_due_state,
    run_renewal_scheduler_step,
    validate_renewal_endpoint_url,
)

ORG = '00000000-0000-0000-0000-000000000001'
ASSET = '00000000-0000-0000-0000-000000000002'
ENROLLMENT = '00000000-0000-0000-0000-000000000003'
RENEWAL = '00000000-0000-0000-0000-000000000004'
THROUGH = '2027-01-01T00:00:00Z'
RENEWED = '2027-01-30T00:00:00Z'


def epoch(text):
    return int(datetime.fromisoformat(text.replace('Z', '+00:00')).timestamp())


@unittest.skipUnless(os.name == 'posix', 'POSIX lab only')
class RenewalSchedulerTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        self.directory.chmod(0o700)
        DeviceKey.load_or_create(self.directory)

    def schedule(self, through=THROUGH):
        return DeviceKey.record_enrollment_schedule(self.directory, ORG, ASSET, {
            'status': 'enrolled',
            'enrollment_id': ENROLLMENT,
            'enrolled_through': through,
        })

    def outcome(self, renewal=RENEWAL, through=RENEWED):
        return {'status': 'renewed', 'renewal_id': renewal, 'renewed_through': through}

    def run_step(self, submit, now=None, lead=3600, factory=None):
        return run_renewal_scheduler_step(
            self.directory,
            submit,
            epoch(THROUGH) - 1800 if now is None else now,
            lead,
            proof_lifetime_seconds=240,
            renewal_id_factory=factory or (lambda: RENEWAL),
        )

    def test_due_state_boundaries_are_exact(self):
        schedule = {
            'version': 'DUTIVA-SENTINEL-ENROLLMENT-SCHEDULE-V1',
            'tenant_id': ORG,
            'asset_id': ASSET,
            'enrollment_id': ENROLLMENT,
            'renewed_through': THROUGH,
        }
        end = epoch(THROUGH)
        self.assertEqual(renewal_due_state(schedule, end - 101, 100), 'not_due')
        self.assertEqual(renewal_due_state(schedule, end - 100, 100), 'due')
        self.assertEqual(renewal_due_state(schedule, end, 100), 'expired')

    def test_unenrolled_and_not_due_do_not_use_transport(self):
        self.assertEqual(run_renewal_scheduler_step(
            self.directory, lambda _proof: self.fail('transport used'), epoch(THROUGH) - 7200, 3600,
        ), {'status': 'unenrolled'})
        self.schedule()
        self.assertEqual(self.run_step(lambda _proof: self.fail('transport used'), lead=60), {
            'status': 'not_due',
            'renewed_through': THROUGH,
        })

    def test_expired_without_pending_proof_does_not_invent_a_proof(self):
        self.schedule()
        result = self.run_step(
            lambda _proof: self.fail('transport used'), now=epoch(THROUGH), lead=3600)
        self.assertEqual(result, {'status': 'expired', 'renewed_through': THROUGH})
        self.assertIsNone(DeviceKey.pending_renewal_proof(self.directory))

    def test_due_prepares_durable_proof_before_transport_failure(self):
        self.schedule()
        seen = []
        result = self.run_step(lambda proof: seen.append(proof) or None)
        self.assertEqual(result, {'status': 'pending', 'renewal_id': RENEWAL})
        self.assertEqual(len(seen), 1)
        self.assertEqual(DeviceKey.pending_renewal_proof(self.directory), seen[0])
        envelope = seen[0]['envelope']
        self.assertEqual(envelope['renewal_id'], RENEWAL)
        self.assertEqual(envelope['tenant_id'], ORG)
        self.assertEqual(int(envelope['expires_at']) - int(envelope['issued_at']), 240)

    def test_lost_response_exact_retry_reuses_one_proof_and_commits(self):
        self.schedule()
        seen = []

        def drop(proof):
            seen.append(proof)
            return None

        first = self.run_step(drop)
        self.assertEqual(first['status'], 'pending')

        def accept(proof):
            seen.append(proof)
            return self.outcome(renewal=proof['envelope']['renewal_id'])

        second = self.run_step(accept)
        self.assertEqual(second, {
            'status': 'renewed',
            'renewal_id': RENEWAL,
            'renewed_through': RENEWED,
        })
        self.assertEqual(len(seen), 2)
        self.assertEqual(seen[0], seen[1])
        self.assertIsNone(DeviceKey.pending_renewal_proof(self.directory))
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory)['renewed_through'], RENEWED)
        self.assertEqual(self.run_step(lambda _proof: self.fail('transport used'), lead=60), {
            'status': 'not_due',
            'renewed_through': RENEWED,
        })

    def test_invalid_acceptance_preserves_pending_exact_retry(self):
        self.schedule()
        result = self.run_step(lambda _proof: self.outcome(renewal=ENROLLMENT))
        self.assertEqual(result, {'status': 'invalid_acceptance', 'renewal_id': RENEWAL})
        self.assertIsNotNone(DeviceKey.pending_renewal_proof(self.directory))
        repaired = self.run_step(lambda proof: self.outcome(renewal=proof['envelope']['renewal_id']))
        self.assertEqual(repaired['status'], 'renewed')

    def test_conflicting_pending_scope_stops_before_transport(self):
        self.schedule()
        DeviceKey.prepare_renewal(
            self.directory,
            RENEWAL,
            ORG,
            '00000000-0000-0000-0000-000000000099',
            ENROLLMENT,
            '1000',
            '1100',
        )
        result = self.run_step(lambda _proof: self.fail('transport used'))
        self.assertEqual(result, {'status': 'conflicting_state', 'renewal_id': RENEWAL})

    def test_scheduled_prepare_returns_same_scope_pending_before_new_facts(self):
        first = DeviceKey.prepare_scheduled_renewal(
            self.directory, RENEWAL, ORG, ASSET, ENROLLMENT, '1000', '1100')
        second = DeviceKey.prepare_scheduled_renewal(
            self.directory,
            '00000000-0000-0000-0000-000000000099',
            ORG,
            ASSET,
            ENROLLMENT,
            '2000',
            '2100',
        )
        self.assertEqual(second, first)
        with self.assertRaises(RuntimeError):
            DeviceKey.prepare_scheduled_renewal(
                self.directory,
                '00000000-0000-0000-0000-000000000099',
                ORG,
                '00000000-0000-0000-0000-000000000098',
                ENROLLMENT,
                '2000',
                '2100',
            )

    def test_stale_due_decision_cannot_create_a_second_renewal_identity(self):
        stale_schedule = self.schedule()
        first = self.run_step(lambda proof: self.outcome(renewal=proof['envelope']['renewal_id']))
        self.assertEqual(first['status'], 'renewed')
        self.assertIsNone(DeviceKey.pending_renewal_proof(self.directory))
        with self.assertRaisesRegex(RuntimeError, 'stale enrollment schedule'):
            DeviceKey.prepare_scheduled_renewal(
                self.directory,
                '00000000-0000-0000-0000-000000000099',
                ORG,
                ASSET,
                ENROLLMENT,
                '2000',
                '2100',
                expected_schedule=stale_schedule,
            )
        self.assertIsNone(DeviceKey.pending_renewal_proof(self.directory))

    def test_concurrent_first_scheduler_steps_converge_on_one_proof(self):
        self.schedule()
        seen = []
        lock = threading.Lock()

        def transport(proof):
            with lock:
                seen.append(proof)
            return None

        with ThreadPoolExecutor(max_workers=4) as pool:
            results = list(pool.map(
                lambda _i: run_renewal_scheduler_step(
                    self.directory,
                    transport,
                    epoch(THROUGH) - 1800,
                    3600,
                    proof_lifetime_seconds=240,
                ),
                range(4),
            ))
        self.assertEqual([result['status'] for result in results], ['pending'] * 4)
        self.assertEqual(len({json.dumps(proof, sort_keys=True) for proof in seen}), 1)
        self.assertEqual(DeviceKey.pending_renewal_proof(self.directory), seen[0])

    def test_concurrent_successful_steps_are_serialized_to_one_submission(self):
        self.schedule()
        seen = []
        lock = threading.Lock()

        def transport(proof):
            with lock:
                seen.append(proof)
            return self.outcome(renewal=proof['envelope']['renewal_id'])

        with ThreadPoolExecutor(max_workers=4) as pool:
            results = list(pool.map(
                lambda _i: run_renewal_scheduler_step(
                    self.directory,
                    transport,
                    epoch(THROUGH) - 1800,
                    3600,
                    proof_lifetime_seconds=240,
                ),
                range(4),
            ))
        self.assertEqual(len(seen), 1)
        self.assertEqual([result['status'] for result in results].count('renewed'), 1)
        self.assertEqual([result['status'] for result in results].count('not_due'), 3)
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory)['renewed_through'], RENEWED)

    def test_response_parser_requires_exact_acceptance_shape(self):
        raw = json.dumps(self.outcome()).encode()
        self.assertEqual(parse_renewal_response(raw, RENEWAL), self.outcome())
        self.assertIsNone(parse_renewal_response(json.dumps({
            **self.outcome(), 'extra': True,
        }).encode(), RENEWAL))
        self.assertIsNone(parse_renewal_response(json.dumps(
            self.outcome(renewal=ENROLLMENT),
        ).encode(), RENEWAL))
        self.assertIsNone(parse_renewal_response(json.dumps(
            self.outcome(through='not-a-time'),
        ).encode(), RENEWAL))
        self.assertIsNone(parse_renewal_response(b'{}' + b' ' * 3000, RENEWAL))

    def test_endpoint_url_boundary(self):
        self.assertEqual(
            validate_renewal_endpoint_url('http://127.0.0.1:1234/'),
            'http://127.0.0.1:1234/',
        )
        self.assertEqual(
            validate_renewal_endpoint_url('https://sentinel.example.test/functions/v1/renew'),
            'https://sentinel.example.test/functions/v1/renew',
        )
        for url in (
            'http://example.test/',
            'https://user@example.test/',
            'https://example.test/?x=1',
            'not a url',
        ):
            with self.assertRaises(ValueError, msg=url):
                validate_renewal_endpoint_url(url)


if __name__ == '__main__':
    unittest.main()
