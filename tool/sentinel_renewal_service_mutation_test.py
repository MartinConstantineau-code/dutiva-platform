"""Prove the enrollment-renewal service timing regressions are not vacuous."""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def copy_harness(directory):
    for name in (
        'sentinel_agent_lab.py',
        'sentinel_renewal_lab.py',
        'sentinel_enrollment_status_lab.py',
        'sentinel_renewal_service_lab.py',
        'sentinel_renewal_service_lab_test.py',
    ):
        shutil.copy2(ROOT / name, directory / name)


def run_harness(directory):
    return subprocess.run(
        [sys.executable, 'sentinel_renewal_service_lab_test.py'],
        cwd=directory,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        timeout=30,
    )


def mutate(source, needle, replacement):
    if needle not in source:
        raise RuntimeError('mutation target missing')
    return source.replace(needle, replacement, 1)


def control():
    with tempfile.TemporaryDirectory(prefix='renewal-service-control-') as raw:
        directory = Path(raw)
        copy_harness(directory)
        result = run_harness(directory)
        if result.returncode != 0:
            raise RuntimeError(f'unmutated renewal service harness failed\n{result.stdout}')
        print('unmutated control: passed')


def run_case(name, needle, replacement):
    source = (ROOT / 'sentinel_renewal_service_lab.py').read_text(encoding='utf-8')
    with tempfile.TemporaryDirectory(prefix=f'renewal-service-mutation-{name}-') as raw:
        directory = Path(raw)
        copy_harness(directory)
        directory.joinpath('sentinel_renewal_service_lab.py').write_text(
            mutate(source, needle, replacement), encoding='utf-8')
        result = run_harness(directory)
        if result.returncode == 0:
            raise RuntimeError(f'mutation {name} was not detected\n{result.stdout}')
        print(f'mutation {name}: detected')


def main():
    control()
    run_case(
        'retry_backoff_cap_disabled',
        "return max(1, min(timing['retry_max_seconds'], base + jitter))",
        'return max(1, base + jitter)',
    )
    run_case(
        'retry_backoff_not_exponential',
        '2 ** min(max(0, retry_streak - 1), 62)',
        '2 ** 0',
    )
    run_case(
        'terminal_state_retried',
        '    if status in TERMINAL_SERVICE_STATES:\n        return None',
        '    if False:\n        return None',
    )
    run_case(
        'idle_cap_disabled',
        "min(timing['idle_max_seconds'], math.ceil(wake_at - now))",
        'math.ceil(wake_at - now)',
    )
    run_case(
        'clock_regression_allowed',
        'if previous_now is not None and now < previous_now:',
        'if False:',
    )
    run_case(
        'pending_exact_retry_skipped_before_terminal_status',
        '            if pending_exact_retry:',
        '            if False:',
    )
    run_case(
        'terminal_status_still_renews',
        '                    if enrollment_status_blocks_renewal(enrollment_status):',
        '                    if False:',
    )
    run_case(
        'status_cadence_not_capping_wake',
        'wait = min(wait, max(1, next_status_poll_at - now))',
        'wait = wait',
    )
    run_case(
        'scheduler_lock_removed',
        '        with renewal_scheduler_lock(directory):',
        '        if True:',
    )
    print('SENTINEL RENEWAL SERVICE MUTATIONS PASSED')


if __name__ == '__main__':
    main()
