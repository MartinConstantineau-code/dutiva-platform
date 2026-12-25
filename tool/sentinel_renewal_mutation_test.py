"""Prove the enrollment-renewal scheduler regressions are not vacuous."""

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
        'sentinel_renewal_lab_test.py',
    ):
        shutil.copy2(ROOT / name, directory / name)


def run_harness(directory):
    return subprocess.run(
        [sys.executable, 'sentinel_renewal_lab_test.py'],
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
    with tempfile.TemporaryDirectory(prefix='renewal-mutation-control-') as raw:
        directory = Path(raw)
        copy_harness(directory)
        result = run_harness(directory)
        if result.returncode != 0:
            raise RuntimeError(f'unmutated renewal harness failed\n{result.stdout}')
        print('unmutated control: passed')


def run_case(name, needle, replacement):
    source = (ROOT / 'sentinel_renewal_lab.py').read_text(encoding='utf-8')
    with tempfile.TemporaryDirectory(prefix=f'renewal-mutation-{name}-') as raw:
        directory = Path(raw)
        copy_harness(directory)
        directory.joinpath('sentinel_renewal_lab.py').write_text(
            mutate(source, needle, replacement), encoding='utf-8')
        result = run_harness(directory)
        if result.returncode == 0:
            raise RuntimeError(f'mutation {name} was not detected\n{result.stdout}')
        print(f'mutation {name}: detected')


def run_agent_case(name, needle, replacement):
    source = (ROOT / 'sentinel_agent_lab.py').read_text(encoding='utf-8')
    with tempfile.TemporaryDirectory(prefix=f'renewal-agent-mutation-{name}-') as raw:
        directory = Path(raw)
        copy_harness(directory)
        directory.joinpath('sentinel_agent_lab.py').write_text(
            mutate(source, needle, replacement), encoding='utf-8')
        result = run_harness(directory)
        if result.returncode == 0:
            raise RuntimeError(f'mutation {name} was not detected\n{result.stdout}')
        print(f'mutation {name}: detected')


def main():
    control()
    run_agent_case(
        'stale_schedule_recheck_disabled',
        'if current_schedule != expected_schedule:',
        'if False:',
    )
    run_case(
        'transport_failure_clears_pending',
        "    if outcome is None:\n        return {'status': 'pending', 'renewal_id': renewal}",
        "    if outcome is None:\n        DeviceKey.abort_renewal(directory, renewal)\n        return {'status': 'pending', 'renewal_id': renewal}",
    )
    run_case(
        'expired_enrollment_invents_proof',
        "        if due != 'due':",
        "        if due == 'not_due':",
    )
    run_case(
        'response_identity_accepted',
        "            or response['renewal_id'] != renewal",
        '            or False',
    )
    run_case(
        'remote_plain_http_accepted',
        "    if parsed.scheme == 'http' and loopback and host:",
        "    if parsed.scheme == 'http' and host:",
    )
    print('SENTINEL RENEWAL MUTATIONS PASSED')


if __name__ == '__main__':
    main()
