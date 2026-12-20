"""Disposable Sentinel enrollment-renewal service timing primitives.

The loop automates the deterministic scheduler step with caller-supplied
timing. It is still a laboratory primitive: no installable service, supervisor,
production timing policy, secure-time source, deployment transport or execution
authority is created here.
"""

import math
import random
import uuid

from sentinel_agent_lab import (
    DeviceKey,
    MAX_SAFE_INTEGER,
    timestamp_datetime,
    valid_timestamp_text,
)
from sentinel_enrollment_status_lab import (
    _run_enrollment_status_poll_locked,
    validate_enrollment_status_poll_inputs,
)
from sentinel_renewal_lab import (
    _run_renewal_scheduler_step_locked,
    renewal_scheduler_lock,
)

STATUS_SERVICE_TIMING_FIELDS = (
    'initial_seconds',
    'interval_seconds',
)
TIMING_FIELDS = (
    'idle_max_seconds',
    'retry_initial_seconds',
    'retry_max_seconds',
    'jitter_basis_points',
)
TERMINAL_SERVICE_STATES = frozenset(('unenrolled', 'expired', 'conflicting_state'))
RETRY_SERVICE_STATES = frozenset(('pending', 'invalid_acceptance'))
SETTLED_SERVICE_STATES = frozenset(('not_due', 'renewed'))


def _integer(value, name, minimum=1, maximum=MAX_SAFE_INTEGER):
    if type(value) is not int or not minimum <= value <= maximum:
        raise ValueError(f'invalid {name}')
    return value


def validate_renewal_service_timing(timing):
    """Return a copy of one exact caller-supplied service timing policy."""
    if (not isinstance(timing, dict) or len(timing) != len(TIMING_FIELDS)
            or any(field not in timing for field in TIMING_FIELDS)):
        raise ValueError('invalid renewal service timing')
    validated = {
        'idle_max_seconds': _integer(timing['idle_max_seconds'], 'idle maximum'),
        'retry_initial_seconds': _integer(
            timing['retry_initial_seconds'], 'initial retry delay'),
        'retry_max_seconds': _integer(timing['retry_max_seconds'], 'maximum retry delay'),
        'jitter_basis_points': _integer(
            timing['jitter_basis_points'], 'retry jitter', minimum=0, maximum=10_000),
    }
    if validated['retry_initial_seconds'] > validated['retry_max_seconds']:
        raise ValueError('renewal retry delay bounds are inverted')
    return validated


def validate_status_service_timing(timing):
    """Return a copy of the exact caller-supplied status polling cadence."""
    if (not isinstance(timing, dict) or len(timing) != len(STATUS_SERVICE_TIMING_FIELDS)
            or any(field not in timing for field in STATUS_SERVICE_TIMING_FIELDS)):
        raise ValueError('invalid enrollment status service timing')
    return {
        'initial_seconds': _integer(
            timing['initial_seconds'], 'initial status poll delay', minimum=0),
        'interval_seconds': _integer(timing['interval_seconds'], 'status poll interval'),
    }


def enrollment_status_blocks_renewal(outcome):
    """Return True when exact server control facts make renewal useless."""
    return (
        isinstance(outcome, dict)
        and outcome.get('status') == 'enrollment_status'
        and not (
            outcome.get('enrollment_state') == 'active'
            and outcome.get('organization_state') == 'active'
            and outcome.get('asset_state') == 'active'
        )
    )


def _random_fraction(value):
    if type(value) not in (int, float) or not 0 <= value < 1:
        raise ValueError('invalid renewal service random fraction')
    return float(value)


def renewal_service_wait_seconds(
    result,
    now,
    renew_before_seconds,
    timing,
    retry_streak=0,
    random_fraction=0,
):
    """Return the laboratory wake delay for one scheduler result, or None to stop.

    Jitter applies only to uncertain retry backoff. The first wake to a due
    schedule is exact rather than jittered: this laboratory does not invent a
    production fleet-timing policy or spend any part of the caller's lead time.
    """
    timing = validate_renewal_service_timing(timing)
    _integer(now, 'renewal service clock')
    _integer(renew_before_seconds, 'renewal lead time')
    _integer(retry_streak, 'renewal retry streak', minimum=0)
    fraction = _random_fraction(random_fraction)
    if not isinstance(result, dict) or not isinstance(result.get('status'), str):
        raise ValueError('invalid renewal service result')
    status = result['status']
    if status in TERMINAL_SERVICE_STATES:
        return None
    if status in SETTLED_SERVICE_STATES:
        if not valid_timestamp_text(result.get('renewed_through')):
            raise ValueError('invalid renewal service schedule evidence')
        through = timestamp_datetime(result['renewed_through']).timestamp()
        wake_at = through - renew_before_seconds
        return max(1, min(timing['idle_max_seconds'], math.ceil(wake_at - now)))
    if status not in RETRY_SERVICE_STATES:
        raise ValueError('unknown renewal service state')
    base = min(
        timing['retry_max_seconds'],
        timing['retry_initial_seconds'] * (2 ** min(max(0, retry_streak - 1), 62)),
    )
    jitter = int(base * timing['jitter_basis_points'] * fraction / 10_000)
    return max(1, min(timing['retry_max_seconds'], base + jitter))


def run_renewal_service(
    directory,
    submit,
    clock,
    sleep,
    renew_before_seconds,
    timing,
    proof_lifetime_seconds=240,
    random_fraction=None,
    should_stop=None,
    max_iterations=None,
    status_submit=None,
    status_timing=None,
    status_id_factory=None,
):
    """Run the disposable enrollment-renewal service loop.

    The injected `clock` and `sleep` keep timing tests deterministic. Terminal
    unenrolled, expired and conflicting states stop because automatic retry
    cannot repair them. `iteration_limit` is a laboratory test boundary, not a
    service failure. When exactly paired `status_submit` and `status_timing`
    are supplied, the same scheduler lock also runs fresh proof-bound status
    polls at the caller's exact cadence before renewal work. Fully active
    status facts can advance the local expiry; any non-active control fact
    stops automatic renewal truthfully without deleting or remediating local
    state. Status transport failure does not block renewal because it proves
    no server state. Production daemon/supervisor integration remains absent.
    """
    if not callable(submit):
        raise ValueError('invalid renewal transport')
    if not callable(clock):
        raise ValueError('invalid renewal service clock')
    if not callable(sleep):
        raise ValueError('invalid renewal service sleeper')
    timing = validate_renewal_service_timing(timing)
    _integer(renew_before_seconds, 'renewal lead time')
    _integer(proof_lifetime_seconds, 'renewal proof lifetime', maximum=300)
    status_enabled = status_submit is not None or status_timing is not None
    if (status_submit is None) != (status_timing is None):
        raise ValueError('enrollment status transport and timing must be paired')
    if status_enabled:
        if not callable(status_submit):
            raise ValueError('invalid enrollment status transport')
        status_timing = validate_status_service_timing(status_timing)
    elif status_id_factory is not None:
        raise ValueError('enrollment status identity factory requires status polling')
    if status_id_factory is not None and not callable(status_id_factory):
        raise ValueError('invalid enrollment status identity factory')
    if random_fraction is None:
        random_fraction = random.SystemRandom().random
    if not callable(random_fraction):
        raise ValueError('invalid renewal service randomness')
    if should_stop is not None and not callable(should_stop):
        raise ValueError('invalid renewal service stop predicate')
    if max_iterations is not None:
        _integer(max_iterations, 'renewal service iteration limit')

    iterations = 0
    slept_seconds = 0
    retry_streak = 0
    previous_now = None
    status_polls = 0
    last_enrollment_status = None
    next_status_poll_at = None

    def complete(result):
        if status_enabled:
            result['status_polls'] = status_polls
            if last_enrollment_status is not None:
                result['last_enrollment_status'] = last_enrollment_status
        return result

    while True:
        if should_stop is not None and should_stop():
            return complete({
                'status': 'stop_requested',
                'iterations': iterations,
                'slept_seconds': slept_seconds,
            })
        now = _integer(clock(), 'renewal service clock')
        if previous_now is not None and now < previous_now:
            raise RuntimeError('renewal service clock regressed')
        previous_now = now

        with renewal_scheduler_lock(directory):
            result = None
            pending_exact_retry = DeviceKey.pending_renewal_proof(directory) is not None
            if pending_exact_retry:
                # A durable renewal mutation must be reconciled even when newer
                # control facts will stop automatic renewal afterward. Exact
                # retry is evidence reconciliation, never a second renewal.
                result = _run_renewal_scheduler_step_locked(
                    directory,
                    submit,
                    now,
                    renew_before_seconds,
                    proof_lifetime_seconds,
                    uuid.uuid4,
                )
            renewal_terminal = (
                result is not None and result['status'] in TERMINAL_SERVICE_STATES)
            if status_enabled and not renewal_terminal:
                if next_status_poll_at is None:
                    next_status_poll_at = now + status_timing['initial_seconds']
                if now >= next_status_poll_at:
                    poll_identity_factory = validate_enrollment_status_poll_inputs(
                        status_submit, now, proof_lifetime_seconds, status_id_factory)
                    enrollment_status = _run_enrollment_status_poll_locked(
                        directory,
                        status_submit,
                        now,
                        proof_lifetime_seconds,
                        poll_identity_factory,
                    )
                    status_polls += 1
                    last_enrollment_status = enrollment_status
                    next_status_poll_at = now + status_timing['interval_seconds']
                    if enrollment_status_blocks_renewal(enrollment_status):
                        terminal = {
                            'status': 'terminal',
                            'reason': 'enrollment_status',
                            'iterations': iterations + (1 if result is not None else 0),
                            'slept_seconds': slept_seconds,
                        }
                        if result is not None:
                            terminal['last'] = result
                        return complete(terminal)

            if result is None:
                result = _run_renewal_scheduler_step_locked(
                    directory,
                    submit,
                    now,
                    renew_before_seconds,
                    proof_lifetime_seconds,
                    uuid.uuid4,
                )
        iterations += 1
        status = result['status']
        if status in TERMINAL_SERVICE_STATES:
            return complete({
                'status': 'terminal',
                'reason': status,
                'iterations': iterations,
                'slept_seconds': slept_seconds,
            })
        if status in RETRY_SERVICE_STATES:
            retry_streak += 1
        else:
            retry_streak = 0
        fraction = _random_fraction(random_fraction()) if status in RETRY_SERVICE_STATES else 0.0
        wait = renewal_service_wait_seconds(
            result,
            now,
            renew_before_seconds,
            timing,
            retry_streak=retry_streak,
            random_fraction=fraction,
        )
        if wait is None:
            raise RuntimeError('renewal service terminal state was not stopped')
        if status_enabled:
            wait = min(wait, max(1, next_status_poll_at - now))
        if max_iterations is not None and iterations >= max_iterations:
            return complete({
                'status': 'iteration_limit',
                'iterations': iterations,
                'slept_seconds': slept_seconds,
                'last': result,
                'next_wait_seconds': wait,
            })
        if should_stop is not None and should_stop():
            return complete({
                'status': 'stop_requested',
                'iterations': iterations,
                'slept_seconds': slept_seconds,
                'last': result,
            })
        sleep(wait)
        slept_seconds += wait
