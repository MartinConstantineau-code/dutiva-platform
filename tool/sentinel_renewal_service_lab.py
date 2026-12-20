"""Disposable Sentinel enrollment-renewal service timing primitives.

The loop automates the deterministic scheduler step with caller-supplied
timing. It is still a laboratory primitive: no installable service, supervisor,
production timing policy, secure-time source, deployment transport or execution
authority is created here.
"""

import math
import random

from sentinel_agent_lab import MAX_SAFE_INTEGER, timestamp_datetime, valid_timestamp_text
from sentinel_renewal_lab import run_renewal_scheduler_step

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
):
    """Run the disposable enrollment-renewal service loop.

    The injected `clock` and `sleep` keep timing tests deterministic. Terminal
    unenrolled, expired and conflicting states stop because automatic retry
    cannot repair them. `iteration_limit` is a laboratory test boundary, not a
    service failure. Production daemon/supervisor integration remains absent.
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
    while True:
        if should_stop is not None and should_stop():
            return {
                'status': 'stop_requested',
                'iterations': iterations,
                'slept_seconds': slept_seconds,
            }
        now = _integer(clock(), 'renewal service clock')
        if previous_now is not None and now < previous_now:
            raise RuntimeError('renewal service clock regressed')
        previous_now = now
        result = run_renewal_scheduler_step(
            directory,
            submit,
            now,
            renew_before_seconds,
            proof_lifetime_seconds=proof_lifetime_seconds,
        )
        iterations += 1
        status = result['status']
        if status in TERMINAL_SERVICE_STATES:
            return {
                'status': 'terminal',
                'reason': status,
                'iterations': iterations,
                'slept_seconds': slept_seconds,
            }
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
        if max_iterations is not None and iterations >= max_iterations:
            return {
                'status': 'iteration_limit',
                'iterations': iterations,
                'slept_seconds': slept_seconds,
                'last': result,
                'next_wait_seconds': wait,
            }
        if should_stop is not None and should_stop():
            return {
                'status': 'stop_requested',
                'iterations': iterations,
                'slept_seconds': slept_seconds,
                'last': result,
            }
        sleep(wait)
        slept_seconds += wait
