"""Disposable Linux network-namespace lab. Never applies policy on a host.

Run with Python 3 on a Linux lab runner with unshare, ip and optionally nft.
No external addresses, privileges outside the child namespace, or real clients.
The nftables scenarios use real kernel state inside the disposable namespace;
they are adapter safety evidence only, not a production adapter or permission
to execute.
"""
import hashlib
import json
import os
import select
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest

TABLE = 'sentinel_lab'


def run(*args, data=None):
    return subprocess.run(args, input=data, text=True, capture_output=True,
                          check=True, timeout=10).stdout


def attempt(*args, data=None):
    return subprocess.run(args, input=data, text=True, capture_output=True,
                          check=False, timeout=10)


def isolated(parent):
    if os.readlink('/proc/self/ns/net') == parent:
        raise RuntimeError('refusing parent network namespace')
    links = json.loads(run('ip', '-j', 'link', 'show'))
    if [link['ifname'] for link in links] != ['lo']:
        raise RuntimeError('refusing namespace with non-loopback interfaces')


def reachable(port):
    try:
        with socket.create_connection(('127.0.0.1', port), timeout=0.5):
            return True
    except (TimeoutError, ConnectionRefusedError):
        return False


def listeners():
    service = socket.socket()
    management = socket.socket()
    for listener in (service, management):
        listener.bind(('127.0.0.1', 0))
        listener.listen(8)
    return service, management


def check_empty_ruleset():
    entries = json.loads(run('nft', '-j', 'list', 'ruleset'))['nftables']
    if any('metainfo' not in entry for entry in entries):
        raise RuntimeError('refusing nonempty ruleset')


def table_exists(name=TABLE):
    return attempt('nft', 'list', 'table', 'inet', name).returncode == 0


def table_entries(name=TABLE):
    result = attempt('nft', '-j', 'list', 'table', 'inet', name)
    if result.returncode:
        return []
    return json.loads(result.stdout)['nftables']


def service_drop_present(port, name=TABLE, interface='lo'):
    for entry in table_entries(name):
        rule = entry.get('rule')
        if not rule or rule.get('table') != name or rule.get('chain') != 'input':
            continue
        expr = rule.get('expr', [])
        interface_match = {'match': {'op': '==', 'left': {'meta': {'key': 'iifname'}}, 'right': interface}}
        dport = {'match': {'op': '==', 'left': {'payload': {'protocol': 'tcp', 'field': 'dport'}}, 'right': port}}
        if expr == [interface_match, dport, {'drop': None}]:
            return True
    return False


def exact_service_drop_state(port, name=TABLE, interface='lo'):
    entries = table_entries(name)
    tables = [entry['table'] for entry in entries if 'table' in entry]
    chains = [entry['chain'] for entry in entries if 'chain' in entry]
    rules = [entry for entry in entries if 'rule' in entry]
    chain_exact = (len(chains) == 1 and chains[0].get('table') == name
                   and chains[0].get('name') == 'input'
                   and chains[0].get('type') == 'filter'
                   and chains[0].get('hook') == 'input'
                   and chains[0].get('policy') == 'accept')
    only_known_entries = all(set(entry) <= {'metainfo', 'table', 'chain', 'rule'}
                             for entry in entries)
    return (only_known_entries and len(tables) == 1
            and tables[0].get('name') == name and chain_exact
            and len(rules) == 1 and service_drop_present(port, name, interface))


def delete_table(name=TABLE):
    attempt('nft', 'delete', 'table', 'inet', name)


def validated_apply(script):
    check = attempt('nft', '-c', '-f', '-', data=script)
    if check.returncode:
        raise RuntimeError('nft validation failed: ' + check.stderr.strip())
    run('nft', '-f', '-', data=script)


def managed_drop_script(service_port, management_port):
    # The lab's first native safety invariant is connectivity preservation.
    # Validate before touching kernel state; a rule that drops management or
    # does not target the intended service is never applied.
    ports = (service_port, management_port)
    if any(type(port) is not int or not 1 <= port <= 65535 for port in ports):
        raise ValueError('invalid laboratory port')
    if service_port == management_port:
        raise ValueError('management and service ports must differ')
    return ('add table inet sentinel_lab\n'
            'add chain inet sentinel_lab input { type filter hook input priority 0; policy accept; }\n'
            f'add rule inet sentinel_lab input iifname "lo" tcp dport {service_port} drop\n')


def digest(text):
    return hashlib.sha256(text.encode('utf-8')).hexdigest()


def partial_table_script():
    return ('add table inet sentinel_lab\n'
            'add chain inet sentinel_lab input { type filter hook input priority 0; policy accept; }\n')


EXTERNAL_OUTER = '10.240.0.1'
EXTERNAL_PEER = '10.240.0.2'
EXTERNAL_OUTER_INTERFACE = 'sentlab0'
EXTERNAL_PEER_INTERFACE = 'sentlab1'


def external_drop_script(service_port, management_port):
    """Cross-namespace laboratory rule, not the registered loopback policy format."""
    ports = (service_port, management_port)
    if any(type(port) is not int or not 1 <= port <= 65535 for port in ports):
        raise ValueError('invalid laboratory port')
    if service_port == management_port:
        raise ValueError('management and service ports must differ')
    return ('add table inet sentinel_lab\n'
            'add chain inet sentinel_lab input { type filter hook input priority 0; policy accept; }\n'
            f'add rule inet sentinel_lab input iifname "{EXTERNAL_OUTER_INTERFACE}" tcp dport {service_port} drop\n')


def external_peer_process():
    """Configure the peer half inside its own nested namespace and answer probes."""
    end = time.time() + 5
    while time.time() < end:
        if subprocess.run(['ip', 'link', 'show', EXTERNAL_PEER_INTERFACE],
                          capture_output=True, timeout=2).returncode == 0:
            break
        time.sleep(0.05)
    else:
        raise RuntimeError('external peer interface did not arrive')
    run('ip', 'link', 'set', 'lo', 'up')
    run('ip', 'addr', 'add', EXTERNAL_PEER + '/30', 'dev', EXTERNAL_PEER_INTERFACE)
    run('ip', 'link', 'set', EXTERNAL_PEER_INTERFACE, 'up')
    print('ready', flush=True)
    for line in sys.stdin:
        try:
            port = int(line.strip())
            connection = socket.create_connection((EXTERNAL_OUTER, port), timeout=0.5)
            connection.close()
            print('ok', flush=True)
        except (OSError, ValueError):
            print('fail', flush=True)


def peer_line(peer, timeout=5):
    ready, _, _ = select.select([peer.stdout], [], [], timeout)
    if not ready:
        raise RuntimeError('external peer did not answer')
    line = peer.stdout.readline().strip()
    if not line:
        raise RuntimeError('external peer exited: ' + peer.stderr.read())
    return line


def start_external_peer():
    run('ip', 'link', 'add', EXTERNAL_OUTER_INTERFACE, 'type', 'veth',
        'peer', 'name', EXTERNAL_PEER_INTERFACE)
    peer = subprocess.Popen(
        ['unshare', '-n', sys.executable, __file__, '--external-peer'],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        text=True)
    try:
        outer_net = os.readlink('/proc/self/ns/net')
        end = time.time() + 5
        while os.readlink(f'/proc/{peer.pid}/ns/net') == outer_net:
            if time.time() >= end or peer.poll() is not None:
                raise RuntimeError('external peer network namespace did not start')
            time.sleep(0.02)
        run('ip', 'link', 'set', EXTERNAL_PEER_INTERFACE, 'netns', str(peer.pid))
        run('ip', 'addr', 'add', EXTERNAL_OUTER + '/30', 'dev', EXTERNAL_OUTER_INTERFACE)
        run('ip', 'link', 'set', EXTERNAL_OUTER_INTERFACE, 'up')
        if peer_line(peer) != 'ready':
            raise RuntimeError('external peer did not become ready')
        return peer
    except Exception:
        peer.kill()
        peer.communicate(timeout=5)
        attempt('ip', 'link', 'delete', EXTERNAL_OUTER_INTERFACE)
        raise


def probe_external(peer, port):
    peer.stdin.write(str(port) + '\n')
    peer.stdin.flush()
    return peer_line(peer) == 'ok'


def probe_external_until(peer, port, timeout=3):
    end = time.monotonic() + timeout
    reachable = False
    while time.monotonic() < end:
        reachable = probe_external(peer, port)
        if reachable:
            return True
    return reachable


def external_listeners():
    service = socket.socket()
    management = socket.socket()
    service.bind((EXTERNAL_OUTER, 0))
    management.bind((EXTERNAL_OUTER, 0))
    for listener in (service, management):
        listener.listen(8)
    return service, management


def crashing_apply_child(directory, service_port, management_port, partial):
    """Apply kernel state, then terminate before recording its outcome."""
    from sentinel_agent_lab import Journal
    rule = managed_drop_script(service_port, management_port)
    journal = Journal(directory)
    if not journal.begin_fixture('firewall-lab', digest(rule)):
        raise RuntimeError('could not journal firewall intent')
    validated_apply(partial_table_script() if partial else rule)
    os._exit(91 if partial else 90)


def crashing_external_apply_child(directory, service_port, management_port):
    """Apply cross-namespace kernel state, then terminate before outcome recording."""
    from sentinel_agent_lab import Journal
    rule = external_drop_script(service_port, management_port)
    journal = Journal(directory)
    if not journal.begin_fixture('firewall-external-lab', digest(rule)):
        raise RuntimeError('could not journal external firewall intent')
    validated_apply(rule)
    os._exit(94)


def offboarding_digest():
    return digest('delete table inet sentinel_lab\n')


def crashing_offboarding_child(directory, operation_digest, partial):
    """Start durable offboarding, then terminate before recording its outcome."""
    from sentinel_agent_lab import Journal
    journal = Journal(directory)
    if not journal.begin_offboarding_fixture(operation_digest):
        raise RuntimeError('could not journal firewall offboarding intent')
    if not partial:
        delete_table()
    os._exit(93 if partial else 92)


def child(parent, scenario):
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    service, management = listeners()
    try:
        service_port = service.getsockname()[1]
        management_port = management.getsockname()[1]
        if not reachable(service_port) or not reachable(management_port):
            raise AssertionError('baseline connectivity failed')
        if scenario == 'loopback':
            return

        check_empty_ruleset()
        rule = managed_drop_script(service_port, management_port)
        if scenario == 'management_refusal':
            try:
                managed_drop_script(management_port, management_port)
            except ValueError:
                pass
            else:
                raise AssertionError('management-blocking rule was not refused')
            if table_exists():
                raise AssertionError('refused rule changed kernel state')
            return

        if scenario == 'invalid_batch':
            invalid = rule + 'this is not valid nftables syntax\n'
            try:
                validated_apply(invalid)
            except RuntimeError:
                pass
            else:
                raise AssertionError('invalid nftables batch was applied')
            if table_exists():
                raise AssertionError('invalid batch changed kernel state')
            return

        if scenario == 'restart_applied':
            from sentinel_agent_lab import Journal
            with tempfile.TemporaryDirectory() as directory:
                command_digest = digest(rule)
                crashed = subprocess.run([sys.executable, __file__, '--crash-child', directory,
                                          str(service_port), str(management_port), 'applied'],
                                         capture_output=True, text=True, timeout=20)
                if crashed.returncode != 90:
                    raise AssertionError('interrupted apply helper failed before its crash point: '
                                         + crashed.stderr.strip())
                if reachable(service_port) or not reachable(management_port):
                    raise AssertionError('initial policy evidence failed')
                # The helper process terminated after kernel mutation but before
                # outcome recording. A restarted journal cannot call the result
                # success; it first becomes unknown, then only actual rule
                # evidence closes it.
                restarted = Journal(directory)
                if restarted.recover_after_restart() != 1:
                    raise AssertionError('interrupted apply was not recovered')
                if restarted.state('firewall-lab') != 'unknown':
                    raise AssertionError('interrupted apply was falsely closed')
                actual_evidence = exact_service_drop_state(service_port)
                if not actual_evidence:
                    raise AssertionError('actual firewall evidence missing after restart')
                if not restarted.record_observation_fixture('firewall-lab', command_digest,
                                                            actual_evidence):
                    raise AssertionError('exact actual evidence did not reconcile restart')
                delete_table()
                if table_exists():
                    raise AssertionError('post-restart rollback left policy state')
                if not reachable(service_port) or not reachable(management_port):
                    raise AssertionError('post-restart rollback failed')
            return

        if scenario == 'restart_partial':
            from sentinel_agent_lab import Journal
            with tempfile.TemporaryDirectory() as directory:
                command_digest = digest(rule)
                crashed = subprocess.run([sys.executable, __file__, '--crash-child', directory,
                                          str(service_port), str(management_port), 'partial'],
                                         capture_output=True, text=True, timeout=20)
                if crashed.returncode != 91:
                    raise AssertionError('partial apply helper failed before its crash point: '
                                         + crashed.stderr.strip())
                restarted = Journal(directory)
                if restarted.recover_after_restart() != 1:
                    raise AssertionError('partial apply was not recovered')
                if service_drop_present(service_port):
                    raise AssertionError('partial fixture unexpectedly contains the managed rule')
                actual_evidence = exact_service_drop_state(service_port)
                if restarted.record_observation_fixture('firewall-lab', command_digest,
                                                        actual_evidence):
                    raise AssertionError('missing firewall evidence falsely closed recovery')
                if restarted.state('firewall-lab') != 'unknown':
                    raise AssertionError('partial firewall recovery was falsely closed')
                if restarted.begin_fixture('second-firewall-lab', command_digest):
                    raise AssertionError('unknown firewall outcome did not block retry')
                delete_table()
                if table_exists():
                    raise AssertionError('partial rollback left policy state')
                if not reachable(service_port) or not reachable(management_port):
                    raise AssertionError('partial rollback damaged connectivity')
            return

        if scenario == 'restart_management_loss':
            from sentinel_agent_lab import Journal
            with tempfile.TemporaryDirectory() as directory:
                command_digest = digest(rule)
                crashed = subprocess.run([sys.executable, __file__, '--crash-child', directory,
                                          str(service_port), str(management_port), 'applied'],
                                         capture_output=True, text=True, timeout=20)
                if crashed.returncode != 90:
                    raise AssertionError('management-loss helper failed before its crash point: '
                                         + crashed.stderr.strip())
                # Inject the fault the preflight exists to prevent: a second
                # rule removes the laboratory management path. Exact-state
                # reconciliation must reject the extra rule, keep the outcome
                # unknown and roll back far enough to restore connectivity.
                fault = (f'add rule inet sentinel_lab input iifname "lo" '
                         f'tcp dport {management_port} drop\n')
                run('nft', '-f', '-', data=fault)
                if reachable(service_port) or reachable(management_port):
                    raise AssertionError('management-loss fault injection failed')
                restarted = Journal(directory)
                if restarted.recover_after_restart() != 1:
                    raise AssertionError('management-loss interruption was not recovered')
                actual_evidence = exact_service_drop_state(service_port)
                if actual_evidence:
                    raise AssertionError('extra management-loss rule was treated as exact state')
                if restarted.record_observation_fixture('firewall-lab', command_digest,
                                                        actual_evidence):
                    raise AssertionError('management-loss state falsely closed recovery')
                if restarted.begin_fixture('second-firewall-lab', command_digest):
                    raise AssertionError('management-loss unknown outcome did not block retry')
                delete_table()
                if table_exists():
                    raise AssertionError('management-loss rollback left policy state')
                if not reachable(service_port) or not reachable(management_port):
                    raise AssertionError('management-loss rollback did not restore connectivity')
            return

        if scenario == 'restart_external_loss':
            from sentinel_agent_lab import Journal
            peer = None
            external_service = None
            external_management = None
            try:
                peer = start_external_peer()
                external_service, external_management = external_listeners()
                external_service_port = external_service.getsockname()[1]
                external_management_port = external_management.getsockname()[1]
                if not probe_external_until(peer, external_service_port):
                    raise AssertionError('baseline external service connectivity failed')
                if not probe_external_until(peer, external_management_port):
                    raise AssertionError('baseline external management connectivity failed')
                rule = external_drop_script(external_service_port, external_management_port)
                command_digest = digest(rule)
                with tempfile.TemporaryDirectory() as directory:
                    crashed = subprocess.run([sys.executable, __file__, '--external-crash-child',
                                              directory, str(external_service_port),
                                              str(external_management_port)],
                                             capture_output=True, text=True, timeout=20)
                    if crashed.returncode != 94:
                        raise AssertionError('external-loss helper failed before its crash point: '
                                             + crashed.stderr.strip())
                    if probe_external(peer, external_service_port):
                        raise AssertionError('external service was not isolated')
                    if not probe_external(peer, external_management_port):
                        raise AssertionError('correct external rule damaged management connectivity')

                    # Simulate losing the external management path after the
                    # kernel mutation but before outcome recording. Exact rule
                    # bytes alone are not enough evidence while the required
                    # management connectivity cannot be observed.
                    run('ip', 'link', 'set', EXTERNAL_OUTER_INTERFACE, 'down')
                    if probe_external(peer, external_management_port):
                        raise AssertionError('external network-loss injection failed')
                    restarted = Journal(directory)
                    if restarted.recover_after_restart() != 1:
                        raise AssertionError('external-loss interruption was not recovered')
                    if restarted.state('firewall-external-lab') != 'unknown':
                        raise AssertionError('external-loss interruption was falsely closed')
                    exact_rule = exact_service_drop_state(
                        external_service_port, interface=EXTERNAL_OUTER_INTERFACE)
                    management_evidence = probe_external(peer, external_management_port)
                    if exact_rule and management_evidence:
                        raise AssertionError('external loss was not observable')
                    if restarted.record_observation_fixture(
                            'firewall-external-lab', command_digest,
                            exact_rule and management_evidence):
                        raise AssertionError('external-loss state falsely closed recovery')
                    if restarted.begin_fixture('second-firewall-external-lab', command_digest):
                        raise AssertionError('external-loss unknown outcome did not block retry')

                    # When the external path returns, only then exact kernel
                    # state plus management-connectivity evidence may close the
                    # interrupted operation. Rollback still removes the policy.
                    run('ip', 'link', 'set', EXTERNAL_OUTER_INTERFACE, 'up')
                    exact_rule = exact_service_drop_state(
                        external_service_port, interface=EXTERNAL_OUTER_INTERFACE)
                    management_evidence = probe_external_until(peer, external_management_port)
                    if not management_evidence:
                        raise AssertionError('external management connectivity did not recover')
                    if not restarted.record_observation_fixture(
                            'firewall-external-lab', command_digest,
                            exact_rule and management_evidence):
                        raise AssertionError('restored external evidence did not reconcile recovery')
                    delete_table()
                    if table_exists():
                        raise AssertionError('external-loss rollback left policy state')
                    if not probe_external_until(peer, external_service_port):
                        raise AssertionError('external service connectivity did not recover')
                    if not probe_external_until(peer, external_management_port):
                        raise AssertionError('external management connectivity did not recover after rollback')
            finally:
                if external_service is not None:
                    external_service.close()
                if external_management is not None:
                    external_management.close()
                if peer is not None:
                    peer.kill()
                    peer.communicate(timeout=5)
                attempt('ip', 'link', 'delete', EXTERNAL_OUTER_INTERFACE)
            return

        if scenario in ('restart_offboarding_removed', 'restart_offboarding_partial'):
            from sentinel_agent_lab import Journal
            with tempfile.TemporaryDirectory() as directory:
                initial = Journal(directory)
                command_digest = digest(rule)
                if not initial.begin_fixture('firewall-lab', command_digest):
                    raise AssertionError('could not journal pre-offboarding apply intent')
                validated_apply(rule)
                if reachable(service_port) or not reachable(management_port):
                    raise AssertionError('pre-offboarding policy evidence failed')
                if not initial.record_observation_fixture('firewall-lab', command_digest,
                                                          exact_service_drop_state(service_port)):
                    raise AssertionError('exact pre-offboarding evidence did not close apply')
                operation_digest = offboarding_digest()
                partial = scenario == 'restart_offboarding_partial'
                crashed = subprocess.run([sys.executable, __file__, '--offboard-crash-child',
                                          directory, operation_digest,
                                          'partial' if partial else 'removed'],
                                         capture_output=True, text=True, timeout=20)
                expected = 93 if partial else 92
                if crashed.returncode != expected:
                    raise AssertionError('offboarding helper failed before its crash point: '
                                         + crashed.stderr.strip())
                restarted = Journal(directory)
                if restarted.recover_after_restart() != 1:
                    raise AssertionError('interrupted offboarding was not recovered')
                if restarted.offboarding_state() != 'unknown':
                    raise AssertionError('interrupted offboarding was falsely closed')
                removed_evidence = not table_exists()
                if partial:
                    if removed_evidence:
                        raise AssertionError('partial offboarding unexpectedly removed policy')
                    if restarted.record_offboarding_observation_fixture(operation_digest,
                                                                        removed_evidence):
                        raise AssertionError('remaining firewall evidence falsely closed offboarding')
                    if restarted.begin_fixture('after-offboarding', digest(rule)):
                        raise AssertionError('unknown offboarding did not block a new operation')
                    if not restarted.begin_offboarding_fixture(operation_digest):
                        raise AssertionError('exact offboarding retry was refused')
                    delete_table()
                    removed_evidence = not table_exists()
                if not removed_evidence:
                    raise AssertionError('firewall removal evidence missing after offboarding')
                if not restarted.record_offboarding_observation_fixture(operation_digest,
                                                                        removed_evidence):
                    raise AssertionError('exact removal evidence did not reconcile offboarding')
                if restarted.offboarding_state() != 'offboarded':
                    raise AssertionError('offboarding did not reach its terminal state')
                if restarted.begin_fixture('after-offboarding', digest(rule)):
                    raise AssertionError('terminal offboarding did not block a new operation')
                if not restarted.begin_offboarding_fixture(operation_digest):
                    raise AssertionError('terminal exact offboarding retry was not idempotent')
                if not reachable(service_port) or not reachable(management_port):
                    raise AssertionError('offboarding did not restore connectivity')
            return

        if scenario != 'apply_restore':
            raise RuntimeError('unknown firewall laboratory scenario')
        isolated(parent)
        validated_apply(rule)
        try:
            if reachable(service_port) or not reachable(management_port):
                raise AssertionError('policy isolation or management connectivity failed')
            snapshot = json.loads(run('nft', '-j', 'list', 'table', 'inet', 'sentinel_lab'))
            rules = [entry for entry in snapshot['nftables'] if 'rule' in entry]
            if len(rules) != 1 or not service_drop_present(service_port):
                raise AssertionError('missing or ambiguous exact rule evidence')
        finally:
            isolated(parent)
            delete_table()
        if table_exists():
            raise AssertionError('rollback left policy state')
        if not reachable(service_port) or not reachable(management_port):
            raise AssertionError('restored connectivity failed')
    finally:
        service.close()
        management.close()


class NativeLab(unittest.TestCase):
    def launch(self, scenario):
        if sys.platform != 'linux' or not all(shutil.which(p) for p in ('unshare', 'ip')):
            self.skipTest('Linux unshare/ip unavailable')
        if scenario != 'loopback' and not shutil.which('nft'):
            self.skipTest('nftables unavailable; no firewall mutation tested')
        probe = subprocess.run(['unshare', '-Urn', 'true'], capture_output=True, timeout=10)
        if probe.returncode:
            self.skipTest('isolated user/network namespaces unavailable')
        parent = os.readlink('/proc/self/ns/net')
        result = subprocess.run(['unshare', '-Urn', sys.executable, __file__,
                                 '--child', parent, scenario],
                                capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_parent_namespace_refusal(self):
        if sys.platform != 'linux':
            self.skipTest('Linux required')
        with self.assertRaisesRegex(RuntimeError, 'parent network namespace'):
            isolated(os.readlink('/proc/self/ns/net'))

    def test_isolated_loopback_connectivity(self):
        self.launch('loopback')

    def test_firewall_apply_and_restore(self):
        self.launch('apply_restore')

    def test_invalid_batch_leaves_no_policy(self):
        self.launch('invalid_batch')

    def test_management_block_is_refused_before_apply(self):
        self.launch('management_refusal')

    def test_interrupted_applied_policy_reconciles_actual_evidence(self):
        self.launch('restart_applied')

    def test_interrupted_partial_policy_stays_unknown_and_blocks_retry(self):
        self.launch('restart_partial')

    def test_interrupted_management_loss_rolls_back_and_blocks_retry(self):
        self.launch('restart_management_loss')

    def test_external_network_loss_stays_unknown_until_connectivity_evidence(self):
        self.launch('restart_external_loss')

    def test_interrupted_removed_offboarding_reconciles_actual_evidence(self):
        self.launch('restart_offboarding_removed')

    def test_interrupted_partial_offboarding_exact_retry_finishes(self):
        self.launch('restart_offboarding_partial')


if __name__ == '__main__':
    if len(sys.argv) == 4 and sys.argv[1] == '--child':
        child(sys.argv[2], sys.argv[3])
    elif len(sys.argv) == 6 and sys.argv[1] == '--crash-child':
        crashing_apply_child(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]),
                             sys.argv[5] == 'partial')
    elif len(sys.argv) == 5 and sys.argv[1] == '--external-crash-child':
        crashing_external_apply_child(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]))
    elif len(sys.argv) == 5 and sys.argv[1] == '--offboard-crash-child':
        crashing_offboarding_child(sys.argv[2], sys.argv[3], sys.argv[4] == 'partial')
    elif len(sys.argv) == 2 and sys.argv[1] == '--external-peer':
        external_peer_process()
    else:
        unittest.main(verbosity=2)
