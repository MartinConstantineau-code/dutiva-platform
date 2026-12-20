"""Enrollment-renewal service timing laboratory tests."""
import os
import tempfile
import threading
import unittest
from datetime import datetime
from pathlib import Path

from sentinel_agent_lab import DeviceKey
from sentinel_enrollment_status_lab import run_enrollment_status_poll
from sentinel_renewal_service_lab import (
    enrollment_status_blocks_renewal,
    renewal_service_wait_seconds,
    run_renewal_service,
    validate_renewal_service_timing,
    validate_status_service_timing,
)

ORG = '00000000-0000-0000-0000-000000000001'
ASSET = '00000000-0000-0000-0000-000000000002'
ENROLLMENT = '00000000-0000-0000-0000-000000000003'
THROUGH = '2027-01-01T00:00:00Z'
RENEWED = '2027-01-30T00:00:00Z'
TIMING = {
    'idle_max_seconds': 30,
    'retry_initial_seconds': 5,
    'retry_max_seconds': 12,
    'jitter_basis_points': 0,
}


def epoch(text):
    return int(datetime.fromisoformat(text.replace('Z', '+00:00')).timestamp())


def outcome(proof):
    return {
        'status': 'renewed',
        'renewal_id': proof['envelope']['renewal_id'],
        'renewed_through': RENEWED,
    }


@unittest.skipUnless(os.name == 'posix', 'POSIX lab only')
class RenewalServiceTests(unittest.TestCase):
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

    def service(self, submit, start, timing=None, max_iterations=10, **kwargs):
        now = [start]
        sleeps = []

        def clock():
            return now[0]

        def sleep(seconds):
            sleeps.append(seconds)
            now[0] += seconds

        result = run_renewal_service(
            self.directory,
            submit,
            clock,
            sleep,
            3600,
            timing or TIMING,
            random_fraction=lambda: 0,
            max_iterations=max_iterations,
            **kwargs,
        )
        return result, sleeps, now[0]

    def test_timing_shape_and_bounds_are_exact(self):
        self.assertEqual(validate_renewal_service_timing(TIMING), TIMING)
        for replacement in (
            {**TIMING, 'extra': 1},
            {key: value for key, value in TIMING.items() if key != 'idle_max_seconds'},
            {**TIMING, 'retry_initial_seconds': 13},
            {**TIMING, 'jitter_basis_points': 10_001},
            {**TIMING, 'retry_initial_seconds': True},
        ):
            with self.assertRaises(ValueError):
                validate_renewal_service_timing(replacement)

    def test_settled_wake_is_exact_and_capped(self):
        end = epoch(THROUGH)
        result = {'status': 'not_due', 'renewed_through': THROUGH}
        patient = {**TIMING, 'idle_max_seconds': 150}
        self.assertEqual(renewal_service_wait_seconds(result, end - 3700, 3600, patient), 100)
        self.assertEqual(renewal_service_wait_seconds(result, end - 10_000, 3600, TIMING), 30)
        self.assertIsNone(renewal_service_wait_seconds(
            {'status': 'expired', 'renewed_through': THROUGH}, end, 3600, TIMING))
        with self.assertRaises(ValueError):
            renewal_service_wait_seconds({'status': 'not_due', 'renewed_through': 'bad'}, end, 3600, TIMING)

    def test_retry_backoff_is_exponential_capped_and_jittered(self):
        pending = {'status': 'pending', 'renewal_id': '00000000-0000-0000-0000-000000000004'}
        self.assertEqual(renewal_service_wait_seconds(
            pending, 1000, 3600, TIMING, retry_streak=1), 5)
        self.assertEqual(renewal_service_wait_seconds(
            pending, 1000, 3600, TIMING, retry_streak=2), 10)
        self.assertEqual(renewal_service_wait_seconds(
            pending, 1000, 3600, TIMING, retry_streak=3), 12)
        jittered = {**TIMING, 'retry_max_seconds': 200, 'jitter_basis_points': 1000}
        self.assertEqual(renewal_service_wait_seconds(
            pending, 1000, 3600, jittered, retry_streak=1, random_fraction=0.5), 5)
        self.assertEqual(renewal_service_wait_seconds(
            pending, 1000, 3600, jittered, retry_streak=3, random_fraction=0.5), 21)
        capped_jitter = {**TIMING, 'retry_max_seconds': 5, 'jitter_basis_points': 10_000}
        self.assertEqual(renewal_service_wait_seconds(
            pending, 1000, 3600, capped_jitter, retry_streak=1, random_fraction=1/2), 5)

    def test_terminal_unenrolled_and_expired_do_not_use_transport_or_sleep(self):
        result, sleeps, _now = self.service(lambda _proof: self.fail('transport used'), epoch(THROUGH))
        self.assertEqual(result['status'], 'terminal')
        self.assertEqual(result['reason'], 'unenrolled')
        self.assertEqual(sleeps, [])
        self.schedule()
        result, sleeps, _now = self.service(
            lambda _proof: self.fail('transport used'), epoch(THROUGH))
        self.assertEqual(result['reason'], 'expired')
        self.assertEqual(sleeps, [])

    def test_not_due_wake_reaches_due_and_submits_once(self):
        self.schedule()
        seen = []
        result, sleeps, _now = self.service(
            lambda proof: seen.append(proof) or outcome(proof),
            epoch(THROUGH) - 3700,
            timing={**TIMING, 'idle_max_seconds': 150},
            max_iterations=2,
        )
        self.assertEqual(result['status'], 'iteration_limit')
        self.assertEqual(result['last']['status'], 'renewed')
        self.assertEqual(result['next_wait_seconds'], 150)
        self.assertEqual(sleeps, [100])
        self.assertEqual(len(seen), 1)
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory)['renewed_through'], RENEWED)

    def test_lost_responses_back_off_and_retry_the_same_proof(self):
        self.schedule()
        seen = []

        def transport(proof):
            seen.append(proof)
            if len(seen) < 3:
                return None
            return outcome(proof)

        result, sleeps, _now = self.service(transport, epoch(THROUGH) - 1800, max_iterations=3)
        self.assertEqual(result['last']['status'], 'renewed')
        self.assertEqual(sleeps, [5, 10])
        self.assertEqual(len(seen), 3)
        self.assertEqual(seen[0], seen[1])
        self.assertEqual(seen[1], seen[2])

    def status_outcome(self, proof, enrollment_state='active', organization_state='active',
                       asset_state='active', enrolled_through=RENEWED):
        return {
            'status': 'enrollment_status',
            'status_id': proof['envelope']['status_id'],
            'enrollment_state': enrollment_state,
            'organization_state': organization_state,
            'asset_state': asset_state,
            'enrolled_through': enrolled_through,
        }

    def test_status_timing_shape_pairing_and_terminal_classifier(self):
        cadence = {'initial_seconds': 0, 'interval_seconds': 10}
        self.assertEqual(validate_status_service_timing(cadence), cadence)
        for replacement in (
            {'initial_seconds': 0},
            {**cadence, 'extra': 1},
            {'initial_seconds': -1, 'interval_seconds': 10},
            {'initial_seconds': 0, 'interval_seconds': 0},
            {'initial_seconds': True, 'interval_seconds': 10},
        ):
            with self.assertRaises(ValueError):
                validate_status_service_timing(replacement)
        self.assertTrue(enrollment_status_blocks_renewal({
            'status': 'enrollment_status',
            'enrollment_state': 'revoked',
            'organization_state': 'active',
            'asset_state': 'active',
        }))
        self.assertFalse(enrollment_status_blocks_renewal({
            'status': 'enrollment_status',
            'enrollment_state': 'active',
            'organization_state': 'active',
            'asset_state': 'active',
        }))
        self.assertFalse(enrollment_status_blocks_renewal({'status': 'transport_failed'}))
        with self.assertRaises(ValueError):
            self.service(lambda _proof: None, epoch(THROUGH), status_submit=lambda _proof: None)
        with self.assertRaises(ValueError):
            self.service(lambda _proof: None, epoch(THROUGH), status_timing=cadence)

    def test_active_status_advances_schedule_before_renewal(self):
        near = '2027-01-01T00:30:00Z'
        self.schedule(near)
        status_proofs = []

        def status_transport(proof):
            status_proofs.append(proof)
            return self.status_outcome(proof, enrolled_through=RENEWED)

        result, sleeps, _now = self.service(
            lambda _proof: self.fail('renewal transport used'),
            epoch(near) - 1800,
            max_iterations=1,
            status_submit=status_transport,
            status_timing={'initial_seconds': 0, 'interval_seconds': 60},
        )
        self.assertEqual(result['status'], 'iteration_limit')
        self.assertEqual(result['last']['status'], 'not_due')
        self.assertEqual(result['status_polls'], 1)
        self.assertEqual(len(status_proofs), 1)
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory)['renewed_through'], RENEWED)
        self.assertEqual(sleeps, [])

    def test_non_active_status_stops_before_renewal_without_local_remediation(self):
        self.schedule()
        original = DeviceKey.enrollment_schedule(self.directory)
        result, sleeps, _now = self.service(
            lambda _proof: self.fail('renewal transport used'),
            epoch(THROUGH) - 1800,
            max_iterations=1,
            status_submit=lambda proof: self.status_outcome(proof, enrollment_state='revoked'),
            status_timing={'initial_seconds': 0, 'interval_seconds': 60},
        )
        self.assertEqual(result['status'], 'terminal')
        self.assertEqual(result['reason'], 'enrollment_status')
        self.assertEqual(result['iterations'], 0)
        self.assertEqual(result['status_polls'], 1)
        self.assertEqual(result['last_enrollment_status']['enrollment_state'], 'revoked')
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory), original)
        self.assertEqual(sleeps, [])

    def test_terminal_status_does_not_skip_pending_exact_retry_reconciliation(self):
        self.schedule()
        renewal_proofs = []

        def renewal_transport(proof):
            renewal_proofs.append(proof)
            if len(renewal_proofs) == 1:
                return None
            return outcome(proof)

        def status_transport(proof):
            state = 'active' if len(renewal_proofs) < 2 else 'revoked'
            return self.status_outcome(
                proof, enrollment_state=state, enrolled_through=THROUGH)

        result, sleeps, _now = self.service(
            renewal_transport,
            epoch(THROUGH) - 1800,
            timing={**TIMING, 'retry_initial_seconds': 1, 'retry_max_seconds': 2},
            max_iterations=5,
            status_submit=status_transport,
            status_timing={'initial_seconds': 0, 'interval_seconds': 1},
        )
        self.assertEqual(result['status'], 'terminal')
        self.assertEqual(result['reason'], 'enrollment_status')
        self.assertEqual(result['iterations'], 2)
        self.assertEqual(result['status_polls'], 2)
        self.assertEqual(result['last']['status'], 'renewed')
        self.assertEqual(len(renewal_proofs), 2)
        self.assertEqual(renewal_proofs[0], renewal_proofs[1])
        self.assertEqual(DeviceKey.enrollment_schedule(self.directory)['renewed_through'], RENEWED)
        self.assertEqual(sleeps, [1])

    def test_status_transport_failure_does_not_block_renewal(self):
        self.schedule()
        result, sleeps, _now = self.service(
            outcome,
            epoch(THROUGH) - 1800,
            max_iterations=1,
            status_submit=lambda _proof: None,
            status_timing={'initial_seconds': 0, 'interval_seconds': 60},
        )
        self.assertEqual(result['last']['status'], 'renewed')
        self.assertEqual(result['last_enrollment_status']['status'], 'transport_failed')
        self.assertEqual(result['status_polls'], 1)
        self.assertEqual(sleeps, [])

    def test_status_cadence_caps_idle_wake_and_uses_fresh_identity(self):
        self.schedule()
        status_proofs = []

        def status_transport(proof):
            status_proofs.append(proof)
            return self.status_outcome(proof)

        result, sleeps, _now = self.service(
            lambda _proof: self.fail('renewal transport used'),
            epoch(THROUGH) - 10_000,
            timing={**TIMING, 'idle_max_seconds': 150},
            max_iterations=3,
            status_submit=status_transport,
            status_timing={'initial_seconds': 5, 'interval_seconds': 2},
        )
        self.assertEqual(result['status'], 'iteration_limit')
        self.assertEqual(result['status_polls'], 2)
        self.assertEqual(sleeps, [5, 2])
        self.assertEqual(result['next_wait_seconds'], 2)
        self.assertEqual(len(status_proofs), 2)
        self.assertNotEqual(
            status_proofs[0]['envelope']['status_id'],
            status_proofs[1]['envelope']['status_id'],
        )

    def test_status_and_renewal_share_the_scheduler_lock(self):
        self.schedule()
        started = threading.Event()
        acquired = threading.Event()
        errors = []

        def nested_submit(_proof):
            acquired.set()
            return None

        def worker():
            started.set()
            try:
                run_enrollment_status_poll(
                    self.directory, nested_submit, epoch(THROUGH) - 1800)
            except Exception as error:  # surfaced in the main thread
                errors.append(error)

        def status_transport(proof):
            thread = threading.Thread(target=worker)
            thread.start()
            self.assertTrue(started.wait(2))
            self._lock_probe_thread = thread
            return self.status_outcome(proof, enrolled_through=THROUGH)

        def renewal_transport(proof):
            self.assertFalse(acquired.is_set())
            return outcome(proof)

        result, _sleeps, _now = self.service(
            renewal_transport,
            epoch(THROUGH) - 1800,
            max_iterations=1,
            status_submit=status_transport,
            status_timing={'initial_seconds': 0, 'interval_seconds': 60},
        )
        self.assertEqual(result['last']['status'], 'renewed')
        self._lock_probe_thread.join(2)
        self.assertFalse(self._lock_probe_thread.is_alive())
        self.assertEqual(errors, [])
        self.assertTrue(acquired.is_set())

    def test_stop_predicate_stops_before_transport(self):
        result = run_renewal_service(
            self.directory,
            lambda _proof: self.fail('transport used'),
            lambda: epoch(THROUGH),
            lambda _seconds: self.fail('sleep used'),
            3600,
            TIMING,
            random_fraction=lambda: 0,
            should_stop=lambda: True,
            max_iterations=1,
        )
        self.assertEqual(result, {'status': 'stop_requested', 'iterations': 0, 'slept_seconds': 0})

    def test_clock_regression_fails_closed(self):
        self.schedule()
        times = iter((epoch(THROUGH) - 1800, epoch(THROUGH) - 1801))
        with self.assertRaisesRegex(RuntimeError, 'clock regressed'):
            run_renewal_service(
                self.directory,
                lambda _proof: None,
                lambda: next(times),
                lambda _seconds: None,
                3600,
                TIMING,
                random_fraction=lambda: 0,
                max_iterations=2,
            )

    def test_invalid_acceptance_uses_bounded_retry_backoff(self):
        self.schedule()
        bad = {'status': 'renewed', 'renewal_id': ENROLLMENT, 'renewed_through': RENEWED}
        result, sleeps, _now = self.service(lambda _proof: bad, epoch(THROUGH) - 1800, max_iterations=4)
        self.assertEqual(result['last']['status'], 'invalid_acceptance')
        self.assertEqual(sleeps, [5, 10, 12])


if __name__ == '__main__':
    unittest.main()
