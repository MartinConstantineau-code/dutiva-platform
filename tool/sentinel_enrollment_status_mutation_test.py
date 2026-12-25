"""Prove the enrollment-status polling regressions are not vacuous."""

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
        'sentinel_enrollment_status_lab_test.py',
    ):
        shutil.copy2(ROOT / name, directory / name)


def run_harness(directory):
    return subprocess.run(
        [sys.executable, 'sentinel_enrollment_status_lab_test.py'],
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
    with tempfile.TemporaryDirectory(prefix='enrollment-status-control-') as raw:
        directory = Path(raw)
        copy_harness(directory)
        result = run_harness(directory)
        if result.returncode != 0:
            raise RuntimeError(f'unmutated enrollment-status harness failed\n{result.stdout}')
        print('unmutated control: passed')


def run_case(name, needle, replacement, source_name='sentinel_enrollment_status_lab.py'):
    source = (ROOT / source_name).read_text(encoding='utf-8')
    with tempfile.TemporaryDirectory(prefix=f'enrollment-status-mutation-{name}-') as raw:
        directory = Path(raw)
        copy_harness(directory)
        directory.joinpath(source_name).write_text(
            mutate(source, needle, replacement), encoding='utf-8')
        result = run_harness(directory)
        if result.returncode == 0:
            raise RuntimeError(f'mutation {name} was not detected\n{result.stdout}')
        print(f'mutation {name}: detected')


def main():
    control()
    run_case(
        'fresh_identity_reused',
        '    status = str(status_id_factory())',
        "    status = '00000000-0000-0000-0000-000000000601'",
    )
    run_case(
        'wrong_status_identity_accepted',
        "        and outcome['status_id'] == status_id",
        '        True',
    )
    run_case(
        'unenrolled_invents_proof',
        "    if schedule is None:\n        return {'status': 'unenrolled'}",
        '    if False:',
    )
    run_case(
        'unknown_enrollment_state_accepted',
        "        and outcome['enrollment_state'] in ENROLLMENT_STATES",
        '        and True',
    )
    run_case(
        'active_status_not_reconciled',
        "    if (outcome['enrollment_state'] == 'active'\n            and outcome['organization_state'] == 'active'\n            and outcome['asset_state'] == 'active'):",
        '    if False:',
    )
    run_case(
        'canonical_domain_changed',
        "STATUS_DOMAIN = 'DUTIVA-SENTINEL-ENROLLMENT-STATUS-V1'",
        "STATUS_DOMAIN = 'DUTIVA-SENTINEL-ENROLLMENT-STATUS-V0'",
        source_name='sentinel_agent_lab.py',
    )
    print('SENTINEL ENROLLMENT STATUS MUTATIONS PASSED')


if __name__ == '__main__':
    main()
