"""Prove the disposable dispatcher transport regressions are not vacuous."""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def mutated_copy(source, needle, replacement):
    text = source.read_text(encoding='utf-8')
    if needle not in text:
        raise RuntimeError('mutation target missing')
    return text.replace(needle, replacement, 1)


def run_case(name, needle, replacement):
    source = ROOT / 'sentinel_dispatch_lab.py'
    tests = ROOT / 'sentinel_dispatch_lab_test.py'
    with tempfile.TemporaryDirectory(prefix=f'dispatch-mutation-{name}-') as raw:
        directory = Path(raw)
        directory.joinpath('sentinel_dispatch_lab.py').write_text(
            mutated_copy(source, needle, replacement), encoding='utf-8')
        shutil.copy2(ROOT / 'sentinel_agent_lab.py', directory / 'sentinel_agent_lab.py')
        shutil.copy2(tests, directory / 'sentinel_dispatch_lab_test.py')
        result = subprocess.run(
            [sys.executable, 'sentinel_dispatch_lab_test.py'],
            cwd=directory,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=30,
        )
        if result.returncode == 0:
            raise RuntimeError(f'mutation {name} was not detected\n{result.stdout}')
        print(f'mutation {name}: detected')


def control():
    with tempfile.TemporaryDirectory(prefix='dispatch-mutation-control-') as raw:
        directory = Path(raw)
        shutil.copy2(ROOT / 'sentinel_dispatch_lab.py', directory / 'sentinel_dispatch_lab.py')
        shutil.copy2(ROOT / 'sentinel_agent_lab.py', directory / 'sentinel_agent_lab.py')
        shutil.copy2(ROOT / 'sentinel_dispatch_lab_test.py', directory / 'sentinel_dispatch_lab_test.py')
        result = subprocess.run(
            [sys.executable, 'sentinel_dispatch_lab_test.py'],
            cwd=directory,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=30,
        )
        if result.returncode != 0:
            raise RuntimeError(f'unmutated dispatch harness failed\n{result.stdout}')
        print('unmutated control: passed')


def main():
    control()
    run_case(
        'shape_validation_disabled',
        "if (not isinstance(response, dict) or len(response) != len(RESPONSE_FIELDS)\n            or any(field not in response for field in RESPONSE_FIELDS)):",
        'if False:',
    )
    run_case(
        'redirect_followed',
        '    def redirect_request(self, _req, _fp, _code, _msg, _headers, _newurl):\n        return None',
        '    def redirect_request(self, _req, _fp, _code, _msg, _headers, _newurl):\n        return super().redirect_request(_req, _fp, _code, _msg, _headers, _newurl)',
    )
    run_case(
        'envelope_shape_validation_disabled',
        "if (not isinstance(envelope, dict) or len(envelope) != len(COMMAND_FIELDS)\n            or any(field not in envelope for field in COMMAND_FIELDS)",
        'if (not isinstance(envelope, dict)',
    )
    run_case(
        'cross_tenant_accepted',
        "or envelope.get('tenant_id') != organization",
        'or False',
    )
    run_case(
        'oversize_accepted',
        'if len(raw) > MAX_DISPATCH_RESPONSE_BYTES:',
        'if False:',
    )
    run_case(
        'execution_shape_validation_disabled',
        "and len(response) == len(EXECUTION_RESPONSE_FIELDS)",
        'and True',
    )
    run_case(
        'execution_secret_header_confused',
        "'x-sentinel-execution-secret': secret,",
        "'x-sentinel-dispatch-secret': secret,",
    )
    run_case(
        'execution_status_accepted',
        "and response['status'] == 'ready_at_recheck'",
        'and True',
    )
    print('SENTINEL DISPATCH MUTATIONS PASSED')


if __name__ == '__main__':
    main()
