"""Mutation checks for the disposable signed rollback adapter.

Each case must make its focused native test fail. A passing mutant means the
test is not sensitive to the safety boundary being mutated.
"""

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def mutate_block(source, start_marker, end_marker, old, new):
    start = source.index(start_marker)
    end = source.index(end_marker, start)
    block = source[start:end]
    if old not in block:
        raise RuntimeError('mutation target absent: ' + old)
    return source[:start] + block.replace(old, new, 1) + source[end:]


def main():
    cases = [
        (
            'exact_retry_executes',
            "if begun['status'] != 'begun':",
            'if False:',
            'NativeLab.test_signed_rollback_restores_exact_loopback_drop_without_reexecution',
        ),
        (
            'unknown_policy_state_deleted',
            "if state == 'other':",
            'if False:',
            'NativeLab.test_signed_rollback_refuses_unknown_or_already_absent_policy_state',
        ),
        (
            'rollback_delete_skipped',
            "run('nft', '-f', '-', data=script)",
            'pass',
            'NativeLab.test_signed_rollback_restores_exact_loopback_drop_without_reexecution',
        ),
        (
            'partial_recovery_stuck',
            "if retry['state'] not in ('unknown', 'partial'):",
            "if retry['state'] != 'unknown':",
            'NativeLab.test_signed_partial_outcomes_reconcile_later_without_reexecution',
        ),
        (
            'partial_rollback_failure_stuck',
            "mutation_marked and (had_policy_state or nonterminal == 'partial')",
            'mutation_marked and had_policy_state',
            'NativeLab.test_signed_partial_drop_rollback_recovery_eventually_closes_failed',
        ),
    ]
    failures = []
    for name, old, new, test in cases:
        with tempfile.TemporaryDirectory() as temporary:
            temp = Path(temporary)
            source = (ROOT / 'sentinel_linux_firewall_lab.py').read_text(encoding='utf-8')
            if name == 'partial_recovery_stuck':
                mutated = mutate_block(
                    source,
                    'def recover_signed_loopback_rollback(',
                    '\ndef recover_signed_loopback_drop(',
                    old,
                    new,
                )
            elif name == 'partial_rollback_failure_stuck':
                mutated = mutate_block(
                    source,
                    'def recover_signed_loopback_drop(',
                    '\ndef signed_work_crash_child(',
                    old,
                    new,
                )
            else:
                mutated = mutate_block(
                    source,
                    'def execute_accepted_loopback_rollback(',
                    '\ndef execute_signed_loopback_work(',
                    old,
                    new,
                )
            (temp / 'sentinel_linux_firewall_lab.py').write_text(mutated, encoding='utf-8')
            shutil.copy2(ROOT / 'sentinel_agent_lab.py', temp / 'sentinel_agent_lab.py')
            result = subprocess.run(
                [sys.executable, str(temp / 'sentinel_linux_firewall_lab.py'), test],
                capture_output=True,
                text=True,
                timeout=30,
            )
        if result.returncode == 0:
            failures.append(name)
            print(f'mutation {name}: UNDETECTED')
        else:
            print(f'mutation {name}: detected')
    if failures:
        raise RuntimeError('undetected rollback mutations: ' + ','.join(failures))
    print('SENTINEL ROLLBACK MUTATIONS PASSED')


if __name__ == '__main__':
    main()
