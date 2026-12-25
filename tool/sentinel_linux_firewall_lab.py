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


def fixture_hybrid_signer():
    """One process-stable ADR-0039 composite fixture signer for lab work packages."""
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    from cryptography.hazmat.primitives.asymmetric.mldsa import MLDSA65PrivateKey
    if fixture_hybrid_signer.ml is None:
        fixture_hybrid_signer.ml = MLDSA65PrivateKey.generate()
    ed = Ed25519PrivateKey.from_private_bytes(bytes(range(32)))
    return ed, fixture_hybrid_signer.ml


fixture_hybrid_signer.ml = None


def write_signed_loopback_work_fixture(directory, command_id, service_port, management_port, now,
                                       operation='loopback_service_drop', policy_version='1',
                                       work_name='command-work.json'):
    """Write one enrolled-device signed loopback command fixture for the lab."""
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat
    from sentinel_agent_lab import DeviceKey, write_private_atomic

    seed = bytes([7]) * 32
    from cryptography.hazmat.primitives.asymmetric.mldsa import MLDSA65PrivateKey
    device_ed = Ed25519PrivateKey.from_private_bytes(seed)
    device_ml = MLDSA65PrivateKey.from_seed_bytes(seed)
    device_public = (
        device_ed.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
        + device_ml.public_key().public_bytes_raw()
    ).hex()
    device_fingerprint = hashlib.sha256(bytes.fromhex(device_public)).hexdigest()
    key_path = directory / 'device-ed25519.key'
    write_private_atomic(key_path, DeviceKey._text(device_public, seed.hex(), seed.hex()))
    organization = '00000000-0000-0000-0000-000000000101'
    asset = '00000000-0000-0000-0000-000000000102'
    enrollment = '00000000-0000-0000-0000-000000000103'
    enrollment_outcome = {
        'status': 'enrolled',
        'enrollment_id': enrollment,
        'enrolled_through': '2099-01-01T00:00:00Z',
    }
    DeviceKey.record_enrollment_schedule(directory, organization, asset, enrollment_outcome)
    payload = (
        'DUTIVA-SENTINEL-HOST-FIREWALL-V1\n'
        f'{operation}\n'
        f'service_port={service_port}\n'
        f'management_port={management_port}\n'
    ).encode('utf-8')
    envelope = {
        'key_id': 'fixture-signer',
        'command_id': command_id,
        'tenant_id': organization,
        'asset_id': asset,
        'enrollment_id': enrollment,
        'actor_id': '00000000-0000-0000-0000-000000000105',
        'grant_id': '00000000-0000-0000-0000-000000000106',
        'approval_id': '00000000-0000-0000-0000-000000000107',
        'capability': 'host_firewall',
        'policy_version': policy_version,
        'parameters_sha256': hashlib.sha256(payload).hexdigest(),
        'issued_at': str(now),
        'expires_at': str(now + 240),
    }
    order = (
        'key_id', 'command_id', 'tenant_id', 'asset_id', 'enrollment_id',
        'actor_id', 'grant_id', 'approval_id', 'capability', 'policy_version',
        'parameters_sha256', 'issued_at', 'expires_at',
    )
    canonical = (
        'DUTIVA-SENTINEL-COMMAND-V2\n'
        + '\n'.join(envelope[field] for field in order) + '\n'
    ).encode('ascii')
    ed_signer, ml_signer = fixture_hybrid_signer()
    signer_public = (
        ed_signer.public_key().public_bytes(Encoding.Raw, PublicFormat.Raw)
        + ml_signer.public_key().public_bytes_raw()
    ).hex()
    work = {
        'envelope': envelope,
        'signature_hex': (ed_signer.sign(canonical) + ml_signer.sign(canonical)).hex(),
        'parameters_hex': payload.hex(),
        'device_public_key_hex': device_public,
        'device_key_fingerprint': device_fingerprint,
        'signer_public_key_hex': signer_public,
        'signer_key_fingerprint': hashlib.sha256(bytes.fromhex(signer_public)).hexdigest(),
    }
    DeviceKey.record_signer_trust(
        directory, organization, envelope['key_id'], signer_public,
        hashlib.sha256(bytes.fromhex(signer_public)).hexdigest())
    work_path = directory / work_name
    work_path.write_text(json.dumps(work), encoding='utf-8')
    return work, canonical, work_path


def execute_accepted_loopback_drop(directory, work, now, parent_namespace, crash_after=None):
    """Execute one first-begin signed loopback-drop work package in this namespace.

    This is disposable laboratory execution only. Exact-retry state is never
    treated as permission to execute again: only the first `begun` result may
    enter the adapter. Kernel evidence plus preserved management connectivity
    is required before the exact journal operation closes as observed. Clean
    pre-mutation failure is recorded as failed, registered-policy refusal as
    refused, applied but incomplete evidence as partial, and interruption or
    uncertain kernel evidence remains unresolved for recovery rather than
    fabricating success.
    """
    isolated(parent_namespace)
    from sentinel_agent_lab import (
        DeviceKey, Journal, parse_loopback_firewall_parameters,
    )
    begun = DeviceKey.accept_command_work(directory, work, now)
    if begun is None:
        raise RuntimeError('signed command work was refused')
    if begun['status'] != 'begun':
        raise RuntimeError('exact retry is not execution permission')
    if crash_after == 'after_begin':
        os._exit(95)
    envelope = work['envelope']
    journal = Journal(directory)
    operation = parse_loopback_firewall_parameters(
        envelope['capability'], envelope['policy_version'], work['parameters_hex'])
    if operation is None:
        if not journal.record_executor_outcome(
                envelope['command_id'], begun['command_digest'], 'refused'):
            raise RuntimeError('registered-policy refusal was not durably recorded')
        raise RuntimeError('command parameters do not match the registered policy')
    service = socket.socket()
    management = socket.socket()
    mutation_started = False
    try:
        try:
            service.bind(('127.0.0.1', operation['service_port']))
            management.bind(('127.0.0.1', operation['management_port']))
            service.listen(8)
            management.listen(8)
            if (not reachable(operation['service_port'])
                    or not reachable(operation['management_port'])):
                raise AssertionError('baseline connectivity failed')
        except Exception:
            if not journal.record_executor_outcome(
                    envelope['command_id'], begun['command_digest'], 'failed'):
                raise RuntimeError('pre-mutation failure was not durably recorded')
            raise
        if not journal.mark_mutation_started(
                envelope['command_id'], begun['command_digest']):
            raise RuntimeError('mutation start was not durably recorded')
        mutation_started = True
        script = managed_drop_script(
            operation['service_port'], operation['management_port'])
        if crash_after == 'partial_apply':
            partial = ''.join(script.splitlines(keepends=True)[:2])
            validated_apply(partial)
            os._exit(97)
        validated_apply(script)
        if crash_after == 'after_apply':
            os._exit(96)
        exact_drop = exact_service_drop_state(operation['service_port'])
        service_isolated = not reachable(operation['service_port'])
        management_preserved = reachable(operation['management_port'])
        evidence = exact_drop and service_isolated and management_preserved
        if evidence:
            if not journal.record_independent_observation(
                    envelope['command_id'], begun['command_digest'], True):
                raise AssertionError('exact firewall evidence did not close execution intent')
            return begun
        outcome = 'partial' if exact_drop else 'failed'
        if not journal.record_executor_outcome(
                envelope['command_id'], begun['command_digest'], outcome):
            raise RuntimeError('firewall executor outcome was not durably recorded')
        raise AssertionError('exact firewall evidence did not close execution intent')
    except Exception:
        if mutation_started:
            record = journal.run_record(envelope['command_id'])
            if record is not None and record['state'] in ('applying', 'unknown'):
                try:
                    if not table_exists():
                        journal.record_executor_outcome(
                            envelope['command_id'], begun['command_digest'], 'failed')
                except Exception:
                    pass
        raise
    finally:
        service.close()
        management.close()


def managed_rollback_script():
    """Return the single atomic laboratory rollback mutation."""
    return 'delete table inet sentinel_lab\n'


def loopback_drop_state(service_port):
    """Classify only the exact approved drop, its absence, or out-of-scope state."""
    if not table_exists():
        return 'absent'
    if exact_service_drop_state(service_port):
        return 'exact_drop'
    return 'other'


def execute_accepted_loopback_rollback(directory, work, now, parent_namespace, crash_after=None):
    """Execute one first-begin signed exact loopback rollback in this namespace.

    The approved mutation is deliberately narrower than generic table deletion:
    the pre-existing table must be exactly the approved loopback service-drop
    state. Unknown or extra rules inside the laboratory table are refused rather
    than deleted outside the approved parameters. Exact retry is never execution permission, and
    positive closure requires both absence of the table and restored service
    plus management connectivity.
    """
    isolated(parent_namespace)
    from sentinel_agent_lab import (
        DeviceKey, Journal, parse_loopback_firewall_parameters,
    )
    begun = DeviceKey.accept_command_work(directory, work, now)
    if begun is None:
        raise RuntimeError('signed command work was refused')
    if begun['status'] != 'begun':
        raise RuntimeError('exact retry is not execution permission')
    if crash_after == 'after_begin':
        os._exit(95)
    envelope = work['envelope']
    journal = Journal(directory)
    operation = parse_loopback_firewall_parameters(
        envelope['capability'], envelope['policy_version'], work['parameters_hex'])
    if operation is None or operation['operation'] != 'loopback_service_drop_rollback':
        if not journal.record_executor_outcome(
                envelope['command_id'], begun['command_digest'], 'refused'):
            raise RuntimeError('registered-policy refusal was not durably recorded')
        raise RuntimeError('command parameters do not match the registered rollback policy')

    service = socket.socket()
    management = socket.socket()
    try:
        service.bind(('127.0.0.1', operation['service_port']))
        management.bind(('127.0.0.1', operation['management_port']))
        service.listen(8)
        management.listen(8)
        state = loopback_drop_state(operation['service_port'])
        if state == 'other':
            if not journal.record_executor_outcome(
                    envelope['command_id'], begun['command_digest'], 'refused'):
                raise RuntimeError('out-of-scope rollback refusal was not durably recorded')
            raise RuntimeError('rollback target is not the exact approved policy state')
        if state == 'absent':
            if (reachable(operation['service_port'])
                    and reachable(operation['management_port'])):
                if not journal.record_executor_outcome(
                        envelope['command_id'], begun['command_digest'], 'failed'):
                    raise RuntimeError('pre-mutation rollback failure was not durably recorded')
                raise RuntimeError('approved rollback target was already absent')
            raise RuntimeError('rollback target evidence is uncertain')

        if not journal.mark_mutation_started(
                envelope['command_id'], begun['command_digest']):
            raise RuntimeError('mutation start was not durably recorded')
        if crash_after == 'after_mark':
            os._exit(98)
        script = managed_rollback_script()
        check = attempt('nft', '-c', '-f', '-', data=script)
        if check.returncode:
            raise RuntimeError('nft rollback validation failed: ' + check.stderr.strip())
        if crash_after == 'after_validate':
            os._exit(97)
        run('nft', '-f', '-', data=script)
        if crash_after == 'after_delete':
            os._exit(96)

        absent = not table_exists()
        service_restored = reachable(operation['service_port'])
        management_preserved = reachable(operation['management_port'])
        if absent and service_restored and management_preserved:
            if not journal.record_independent_observation(
                    envelope['command_id'], begun['command_digest'], True):
                raise AssertionError('exact rollback evidence did not close execution intent')
            return begun
        if absent:
            outcome = 'partial'
        elif exact_service_drop_state(operation['service_port']):
            outcome = 'failed'
        else:
            outcome = 'partial'
        if not journal.record_executor_outcome(
                envelope['command_id'], begun['command_digest'], outcome):
            raise RuntimeError('rollback execution outcome was not durably recorded')
        raise RuntimeError('rollback did not reach independently verified final state')
    finally:
        service.close()
        management.close()


def execute_signed_loopback_work(directory, work, now, parent_namespace, crash_after=None):
    """Dispatch only to a validated typed adapter; the envelope itself is rechecked."""
    if work['envelope'].get('policy_version') == '2':
        return execute_accepted_loopback_rollback(
            directory, work, now, parent_namespace, crash_after=crash_after)
    return execute_accepted_loopback_drop(
        directory, work, now, parent_namespace, crash_after=crash_after)


def recover_signed_loopback_rollback(directory, work, now, parent_namespace):
    """Reconcile interrupted signed rollback without deleting anything again.

    Absence of the exact policy table plus restored service and management
    connectivity is positive end-state evidence. If the exact drop is still
    present with its expected connectivity effects, the operation truthfully
    closes as failed because the rollback mutation did not reach its final
    state. Unknown or unverifiable host state remains in its current
    nonterminal unknown/partial state; recovery never retries the deletion.
    """
    isolated(parent_namespace)
    from sentinel_agent_lab import (
        DeviceKey, Journal, parse_loopback_firewall_parameters,
    )

    journal = Journal(directory)
    journal.recover_after_restart()
    retry = DeviceKey.accept_command_work(directory, work, now)
    if retry is None or retry['status'] != 'exact_retry':
        raise RuntimeError('signed interrupted rollback did not reconcile exactly')
    envelope = work['envelope']
    command = envelope['command_id']
    if retry['state'] not in ('unknown', 'partial'):
        return retry['state']
    nonterminal = retry['state']
    operation = parse_loopback_firewall_parameters(
        envelope['capability'], envelope['policy_version'], work['parameters_hex'])
    if operation is None or operation['operation'] != 'loopback_service_drop_rollback':
        return nonterminal

    service = socket.socket()
    management = socket.socket()
    try:
        service.bind(('127.0.0.1', operation['service_port']))
        management.bind(('127.0.0.1', operation['management_port']))
        service.listen(8)
        management.listen(8)
        state = loopback_drop_state(operation['service_port'])
        if state == 'absent':
            if (reachable(operation['service_port'])
                    and reachable(operation['management_port'])
                    and journal.record_independent_observation(
                        command, retry['command_digest'], True)):
                return 'observed'
            return nonterminal
        if state == 'exact_drop':
            if (not reachable(operation['service_port'])
                    and reachable(operation['management_port'])
                    and journal.record_executor_outcome(
                        command, retry['command_digest'], 'failed')):
                return 'failed'
            return nonterminal
        return nonterminal
    finally:
        service.close()
        management.close()


def recover_signed_loopback_drop(directory, work, now, parent_namespace):
    """Reconcile one interrupted signed loopback execution without re-executing it.

    This recovery routine is part of the disposable laboratory. It never treats
    exact retry as permission to execute again. Positive closure requires the
    exact kernel rule, service isolation and management connectivity. Missing
    or rolled-back laboratory policy state can close as failed only after
    service and management connectivity are both positively verified;
    otherwise the operation remains in its current nonterminal unknown/partial
    state.
    """
    isolated(parent_namespace)
    from sentinel_agent_lab import (
        DeviceKey, Journal, parse_loopback_firewall_parameters,
    )

    journal = Journal(directory)
    journal.recover_after_restart()
    retry = DeviceKey.accept_command_work(directory, work, now)
    if retry is None or retry['status'] != 'exact_retry':
        raise RuntimeError('signed interrupted work did not reconcile exactly')
    envelope = work['envelope']
    command = envelope['command_id']
    if retry['state'] not in ('unknown', 'partial'):
        return retry['state']
    nonterminal = retry['state']
    operation = parse_loopback_firewall_parameters(
        envelope['capability'], envelope['policy_version'], work['parameters_hex'])
    if operation is None:
        return nonterminal

    service = socket.socket()
    management = socket.socket()
    try:
        service.bind(('127.0.0.1', operation['service_port']))
        management.bind(('127.0.0.1', operation['management_port']))
        service.listen(8)
        management.listen(8)
        mutation_marked = journal.mutation_started(command, retry['command_digest'])
        exact_drop = exact_service_drop_state(operation['service_port'])
        if (exact_drop and not reachable(operation['service_port'])
                and reachable(operation['management_port'])):
            if not journal.record_independent_observation(
                    command, retry['command_digest'], True):
                raise RuntimeError('exact interrupted evidence was not durably recorded')
            return 'observed'

        had_policy_state = table_exists()
        if had_policy_state and mutation_marked:
            delete_table()
        recovered = (not table_exists()
                     and reachable(operation['service_port'])
                     and reachable(operation['management_port']))
        if not recovered:
            return nonterminal
        if not mutation_marked and not had_policy_state:
            # The durable marker is written before the first nft mutation. Its
            # absence plus verified baseline connectivity proves this operation
            # cannot have applied laboratory policy state in this namespace.
            if journal.record_executor_outcome(command, retry['command_digest'], 'failed'):
                return 'failed'
        elif mutation_marked and (had_policy_state or nonterminal == 'partial'):
            # Residual policy state proves mutation occurred without the exact
            # successful end state. A durable partial outcome also proves exact
            # mutation already occurred, so once recovery rollback is complete
            # and connectivity is positive its absence is truthful failure
            # evidence rather than a reason to strand the operation forever.
            if journal.record_executor_outcome(command, retry['command_digest'], 'failed'):
                return 'failed'
        return nonterminal
    finally:
        service.close()
        management.close()


def signed_work_crash_child(parent, directory, work_path, now, mode):
    """Terminate at one instrumented signed-work point inside the namespace."""
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    with open(work_path, encoding='utf-8') as file:
        work = json.load(file)
    execute_signed_loopback_work(directory, work, int(now), parent, crash_after=mode)


def signed_progression_child(parent, directory, work_path, now, stage_dir):
    """Crash after a real apply, wait for outside receipt evidence, then recover.

    The wait is laboratory orchestration only: the network namespace has no
    server route, so the live harness submits the nonterminal receipt outside
    and releases this child to reconcile the already journaled mutation.
    """
    from pathlib import Path
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    stage = Path(stage_dir)
    crashed = subprocess.run([
        sys.executable, __file__, '--signed-work-crash-helper', parent, directory,
        work_path, now, 'after_apply',
    ], capture_output=True, text=True, timeout=30)
    if crashed.returncode != 96:
        raise AssertionError('signed progression crash helper failed before its crash point: '
                             + crashed.stderr.strip())
    from sentinel_agent_lab import Journal
    if Journal(directory).recover_after_restart() != 1:
        raise AssertionError('signed progression interruption was not recovered')
    (stage / 'progression-ready').write_text('ready', encoding='ascii')
    deadline = time.time() + 15
    while not (stage / 'progression-release').exists():
        if time.time() > deadline:
            raise AssertionError('signed progression receipt release timed out')
        time.sleep(0.05)
    with open(work_path, encoding='utf-8') as file:
        work = json.load(file)
    print(recover_signed_loopback_drop(directory, work, int(now) + 241, parent))


def signed_interruption_child(parent, directory, work_path, now, scenario):
    """Run one signed-work crash and recovery drill in one persistent namespace."""
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    mode = {
        'after_begin': 'after_begin',
        'after_apply': 'after_apply',
        'partial_apply': 'partial_apply',
        'power_loss': 'after_apply',
    }[scenario]
    crashed = subprocess.run([
        sys.executable, __file__, '--signed-work-crash-helper', parent, directory,
        work_path, now, mode,
    ], capture_output=True, text=True, timeout=30)
    expected = {'after_begin': 95, 'after_apply': 96, 'partial_apply': 97}[mode]
    if crashed.returncode != expected:
        raise AssertionError('signed crash helper failed before its crash point: '
                             + crashed.stderr.strip())
    if scenario == 'power_loss':
        # Model the reboot-cleared nftables state of a power interruption. The
        # durable journal survives while kernel state is absent; this is not a
        # claim about host persistence or production power-loss behavior.
        delete_table()
    with open(work_path, encoding='utf-8') as file:
        work = json.load(file)
    # Reconcile after the command's five-minute execution admission window.
    # Expiry blocks new execution authority, not evidence recovery for work
    # already accepted and journaled before the interruption.
    print(recover_signed_loopback_drop(directory, work, int(now) + 241, parent))


def signed_work_child(parent, directory, work_path, now):
    """Run one signed-work firewall laboratory execution inside a new namespace."""
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    with open(work_path, encoding='utf-8') as file:
        work = json.load(file)
    result = execute_signed_loopback_work(directory, work, int(now), parent)
    print(result['command_digest'])


def signed_rollback_prepared_child(parent, directory, work_path, now):
    """Prepare exact laboratory drop state directly, then execute signed rollback."""
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    with open(work_path, encoding='utf-8') as file:
        work = json.load(file)
    from sentinel_agent_lab import parse_loopback_firewall_parameters
    operation = parse_loopback_firewall_parameters(
        work['envelope']['capability'], work['envelope']['policy_version'],
        work['parameters_hex'])
    if operation is None or operation['operation'] != 'loopback_service_drop_rollback':
        raise RuntimeError('prepared rollback fixture did not parse')
    validated_apply(managed_drop_script(operation['service_port'], operation['management_port']))
    result = execute_signed_loopback_work(directory, work, int(now), parent)
    print(result['command_digest'])


def signed_rollback_chain_child(parent, directory, drop_work_path, rollback_work_path, now):
    """Apply then roll back exact signed policy in one persistent laboratory namespace."""
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    with open(drop_work_path, encoding='utf-8') as file:
        drop_work = json.load(file)
    with open(rollback_work_path, encoding='utf-8') as file:
        rollback_work = json.load(file)
    execute_signed_loopback_work(directory, drop_work, int(now), parent)
    result = execute_signed_loopback_work(directory, rollback_work, int(now), parent)
    try:
        execute_signed_loopback_work(directory, rollback_work, int(now), parent)
    except RuntimeError as error:
        if 'exact retry is not execution permission' not in str(error):
            raise
    else:
        raise AssertionError('exact rollback retry executed again')
    print(result['command_digest'])


def signed_rollback_interruption_child(parent, directory, work_path, now, scenario):
    """Run one signed rollback crash/recovery drill in one persistent namespace."""
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    with open(work_path, encoding='utf-8') as file:
        work = json.load(file)
    from sentinel_agent_lab import parse_loopback_firewall_parameters
    operation = parse_loopback_firewall_parameters(
        work['envelope']['capability'], work['envelope']['policy_version'],
        work['parameters_hex'])
    if operation is None:
        raise RuntimeError('rollback fixture did not parse')
    validated_apply(managed_drop_script(operation['service_port'], operation['management_port']))
    mode = {
        'after_begin': 'after_begin',
        'after_mark': 'after_mark',
        'after_validate': 'after_validate',
        'after_delete': 'after_delete',
    }[scenario]
    crashed = subprocess.run([
        sys.executable, __file__, '--signed-work-crash-helper', parent, directory,
        work_path, now, mode,
    ], capture_output=True, text=True, timeout=30)
    expected = {'after_begin': 95, 'after_delete': 96, 'after_validate': 97,
                'after_mark': 98}[mode]
    if crashed.returncode != expected:
        raise AssertionError('signed rollback crash helper failed before its crash point: '
                             + crashed.stderr.strip())
    print(recover_signed_loopback_rollback(directory, work, int(now) + 241, parent))


def signed_drop_partial_recovery_child(parent, directory, work_path, now):
    """Lose management evidence after a real apply, then reconcile without reexecution."""
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    with open(work_path, encoding='utf-8') as file:
        work = json.load(file)
    from sentinel_agent_lab import Journal, parse_loopback_firewall_parameters
    operation = parse_loopback_firewall_parameters(
        work['envelope']['capability'], work['envelope']['policy_version'],
        work['parameters_hex'])
    if operation is None:
        raise RuntimeError('drop fixture did not parse')
    original_apply = validated_apply
    original_reachable = reachable

    def apply_then_lose_management_evidence(script):
        original_apply(script)

        def incomplete_reachable(port):
            if port == operation['management_port']:
                return False
            return original_reachable(port)

        globals()['reachable'] = incomplete_reachable

    globals()['validated_apply'] = apply_then_lose_management_evidence
    try:
        try:
            execute_signed_loopback_work(directory, work, int(now), parent)
        except AssertionError as error:
            if 'exact firewall evidence did not close execution intent' not in str(error):
                raise
        else:
            raise AssertionError('degraded evidence unexpectedly closed as observed')
    finally:
        globals()['validated_apply'] = original_apply
        globals()['reachable'] = original_reachable
    if Journal(directory).state(work['envelope']['command_id']) != 'partial':
        raise AssertionError('degraded apply evidence was not durable as partial')
    print(recover_signed_loopback_drop(directory, work, int(now) + 241, parent))


def signed_drop_partial_rollback_recovery_child(parent, directory, work_path, now):
    """Keep evidence degraded through recovery rollback, then reconcile that failure."""
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    with open(work_path, encoding='utf-8') as file:
        work = json.load(file)
    from sentinel_agent_lab import Journal, parse_loopback_firewall_parameters
    operation = parse_loopback_firewall_parameters(
        work['envelope']['capability'], work['envelope']['policy_version'],
        work['parameters_hex'])
    if operation is None:
        raise RuntimeError('drop fixture did not parse')
    original_apply = validated_apply
    original_reachable = reachable
    degraded = {'active': False}

    def conditional_reachable(port):
        if degraded['active'] and port == operation['management_port']:
            return False
        return original_reachable(port)

    def apply_then_lose_management_evidence(script):
        original_apply(script)
        degraded['active'] = True
        globals()['reachable'] = conditional_reachable

    globals()['validated_apply'] = apply_then_lose_management_evidence
    try:
        try:
            execute_signed_loopback_work(directory, work, int(now), parent)
        except AssertionError as error:
            if 'exact firewall evidence did not close execution intent' not in str(error):
                raise
        else:
            raise AssertionError('degraded evidence unexpectedly closed as observed')
        first = recover_signed_loopback_drop(directory, work, int(now) + 120, parent)
        if first != 'partial':
            raise AssertionError('degraded recovery did not remain partial: ' + first)
        if table_exists():
            raise AssertionError('degraded recovery did not roll back the partial policy')
        degraded['active'] = False
        second = recover_signed_loopback_drop(directory, work, int(now) + 241, parent)
    finally:
        globals()['validated_apply'] = original_apply
        globals()['reachable'] = original_reachable
    if Journal(directory).state(work['envelope']['command_id']) == 'observed':
        raise AssertionError('rolled-back partial policy falsely closed as observed')
    print(second)


def signed_rollback_partial_recovery_child(parent, directory, work_path, now):
    """Lose service evidence after a real rollback delete, then reconcile truthfully."""
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    with open(work_path, encoding='utf-8') as file:
        work = json.load(file)
    from sentinel_agent_lab import Journal, parse_loopback_firewall_parameters
    operation = parse_loopback_firewall_parameters(
        work['envelope']['capability'], work['envelope']['policy_version'],
        work['parameters_hex'])
    if operation is None:
        raise RuntimeError('rollback fixture did not parse')
    validated_apply(managed_drop_script(operation['service_port'], operation['management_port']))
    original_run = run
    original_reachable = reachable

    def run_then_lose_service_evidence(*args, **kwargs):
        result = original_run(*args, **kwargs)
        if args[:2] == ('nft', '-f'):
            def incomplete_reachable(port):
                if port == operation['service_port']:
                    return False
                return original_reachable(port)

            globals()['reachable'] = incomplete_reachable
        return result

    globals()['run'] = run_then_lose_service_evidence
    try:
        try:
            execute_signed_loopback_work(directory, work, int(now), parent)
        except RuntimeError as error:
            if 'rollback did not reach independently verified final state' not in str(error):
                raise
        else:
            raise AssertionError('degraded rollback evidence unexpectedly closed as observed')
    finally:
        globals()['run'] = original_run
        globals()['reachable'] = original_reachable
    if Journal(directory).state(work['envelope']['command_id']) != 'partial':
        raise AssertionError('degraded rollback evidence was not durable as partial')
    print(recover_signed_loopback_rollback(directory, work, int(now) + 241, parent))


def signed_rollback_unknown_state_child(parent, directory, work_path, now):
    """Refuse rollback when the laboratory table contains anything beyond exact authority."""
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    with open(work_path, encoding='utf-8') as file:
        work = json.load(file)
    from sentinel_agent_lab import parse_loopback_firewall_parameters
    operation = parse_loopback_firewall_parameters(
        work['envelope']['capability'], work['envelope']['policy_version'],
        work['parameters_hex'])
    if operation is None:
        raise RuntimeError('rollback fixture did not parse')
    validated_apply(managed_drop_script(operation['service_port'], operation['management_port']))
    validated_apply('add rule inet sentinel_lab input iifname "lo" tcp dport 9 accept\n')
    execute_signed_loopback_work(directory, work, int(now), parent)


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

    def test_signed_command_work_executes_loopback_drop_only_in_namespace(self):
        if sys.platform != 'linux' or not all(shutil.which(p) for p in ('unshare', 'ip', 'nft')):
            self.skipTest('Linux unshare/ip/nft unavailable')
        probe = subprocess.run(['unshare', '-Urn', 'true'], capture_output=True, timeout=10)
        if probe.returncode:
            self.skipTest('isolated user/network namespaces unavailable')
        from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
        from sentinel_agent_lab import COMMAND_FIELDS, DeviceKey, Journal
        with tempfile.TemporaryDirectory() as temporary:
            from pathlib import Path
            directory = Path(temporary)
            directory.chmod(0o700)
            now = int(time.time()) - 1
            work, canonical, work_path = write_signed_loopback_work_fixture(
                directory, '00000000-0000-0000-0000-000000000104', 41001, 41002, now)
            envelope = work['envelope']
            parent = os.readlink('/proc/self/ns/net')
            result = subprocess.run([
                'unshare', '-Urn', sys.executable, __file__, '--signed-work-child',
                parent, str(directory), str(work_path), str(now + 1),
            ], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), hashlib.sha256(canonical).hexdigest())
            self.assertEqual(Journal(directory).state(envelope['command_id']), 'observed')
            retry = subprocess.run([
                'unshare', '-Urn', sys.executable, __file__, '--signed-work-child',
                parent, str(directory), str(work_path), str(now + 1),
            ], capture_output=True, text=True, timeout=30)
            self.assertNotEqual(retry.returncode, 0, retry.stdout + retry.stderr)
            self.assertIn('exact retry is not execution permission', retry.stderr)
            self.assertEqual(Journal(directory).state(envelope['command_id']), 'observed')

            malformed_payload = (
                'DUTIVA-SENTINEL-HOST-FIREWALL-V1\n'
                'loopback_service_drop\n'
                'service_port=41003\n'
                'management_port=41003\n'
            ).encode('utf-8')
            malformed_envelope = dict(envelope)
            malformed_envelope['command_id'] = '00000000-0000-0000-0000-000000000108'
            malformed_envelope['parameters_sha256'] = hashlib.sha256(malformed_payload).hexdigest()
            malformed_canonical = (
                'DUTIVA-SENTINEL-COMMAND-V2\n'
                + '\n'.join(malformed_envelope[field] for field in COMMAND_FIELDS) + '\n'
            ).encode('ascii')
            ed_signer, ml_signer = fixture_hybrid_signer()
            malformed_work = dict(work)
            malformed_work['envelope'] = malformed_envelope
            malformed_work['signature_hex'] = (
                ed_signer.sign(malformed_canonical) + ml_signer.sign(malformed_canonical)).hex()
            malformed_work['parameters_hex'] = malformed_payload.hex()
            malformed_path = directory / 'malformed-command-work.json'
            malformed_path.write_text(json.dumps(malformed_work), encoding='utf-8')
            refused = subprocess.run([
                'unshare', '-Urn', sys.executable, __file__, '--signed-work-child',
                parent, str(directory), str(malformed_path), str(now + 1),
            ], capture_output=True, text=True, timeout=30)
            self.assertNotEqual(refused.returncode, 0, refused.stdout + refused.stderr)
            self.assertIn('command parameters do not match the registered policy', refused.stderr)
            self.assertEqual(
                Journal(directory).state(malformed_envelope['command_id']), 'refused')
            reconciled = DeviceKey.accept_command_work(
                directory, malformed_work, now + 1)
            self.assertEqual(reconciled['status'], 'exact_retry')
            self.assertEqual(reconciled['state'], 'refused')

    def test_signed_rollback_restores_exact_loopback_drop_without_reexecution(self):
        if sys.platform != 'linux' or not all(shutil.which(p) for p in ('unshare', 'ip', 'nft')):
            self.skipTest('Linux unshare/ip/nft unavailable')
        probe = subprocess.run(['unshare', '-Urn', 'true'], capture_output=True, timeout=10)
        if probe.returncode:
            self.skipTest('isolated user/network namespaces unavailable')
        from pathlib import Path
        from sentinel_agent_lab import DeviceKey, Journal
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            directory.chmod(0o700)
            now = int(time.time()) - 1
            drop_work, _drop_canonical, drop_path = write_signed_loopback_work_fixture(
                directory, '00000000-0000-0000-0000-000000000401', 41201, 41202, now,
                work_name='drop-command-work.json')
            rollback_work, rollback_canonical, rollback_path = write_signed_loopback_work_fixture(
                directory, '00000000-0000-0000-0000-000000000402', 41201, 41202, now,
                operation='loopback_service_drop_rollback', policy_version='2',
                work_name='rollback-command-work.json')
            parent = os.readlink('/proc/self/ns/net')
            result = subprocess.run([
                'unshare', '-Urn', sys.executable, __file__, '--signed-rollback-chain-child',
                parent, str(directory), str(drop_path), str(rollback_path), str(now + 1),
            ], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), hashlib.sha256(rollback_canonical).hexdigest())
            self.assertEqual(
                Journal(directory).state(drop_work['envelope']['command_id']), 'observed')
            self.assertEqual(
                Journal(directory).state(rollback_work['envelope']['command_id']), 'observed')
            retry = subprocess.run([
                'unshare', '-Urn', sys.executable, __file__, '--signed-work-child',
                parent, str(directory), str(rollback_path), str(now + 1),
            ], capture_output=True, text=True, timeout=30)
            self.assertNotEqual(retry.returncode, 0, retry.stdout + retry.stderr)
            self.assertIn('exact retry is not execution permission', retry.stderr)
            self.assertEqual(
                Journal(directory).state(rollback_work['envelope']['command_id']), 'observed')
            reconciled = DeviceKey.accept_command_work(directory, rollback_work, now + 241)
            self.assertEqual(reconciled['status'], 'exact_retry')
            self.assertEqual(reconciled['state'], 'observed')

    def test_signed_rollback_refuses_unknown_or_already_absent_policy_state(self):
        if sys.platform != 'linux' or not all(shutil.which(p) for p in ('unshare', 'ip', 'nft')):
            self.skipTest('Linux unshare/ip/nft unavailable')
        probe = subprocess.run(['unshare', '-Urn', 'true'], capture_output=True, timeout=10)
        if probe.returncode:
            self.skipTest('isolated user/network namespaces unavailable')
        from pathlib import Path
        from sentinel_agent_lab import Journal
        parent = os.readlink('/proc/self/ns/net')
        for scenario in ('unknown', 'absent'):
            with self.subTest(scenario=scenario), tempfile.TemporaryDirectory() as temporary:
                directory = Path(temporary)
                directory.chmod(0o700)
                now = int(time.time()) - 1
                suffix = '411' if scenario == 'unknown' else '412'
                work, _canonical, work_path = write_signed_loopback_work_fixture(
                    directory, f'00000000-0000-0000-0000-000000000{suffix}',
                    41211, 41212, now,
                    operation='loopback_service_drop_rollback', policy_version='2')
                if scenario == 'unknown':
                    command = '--signed-rollback-unknown-state-child'
                    expected_error = 'rollback target is not the exact approved policy state'
                    expected_state = 'refused'
                else:
                    command = '--signed-work-child'
                    expected_error = 'approved rollback target was already absent'
                    expected_state = 'failed'
                result = subprocess.run([
                    'unshare', '-Urn', sys.executable, __file__, command,
                    parent, str(directory), str(work_path), str(now + 1),
                ], capture_output=True, text=True, timeout=30)
                self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn(expected_error, result.stderr)
                self.assertEqual(
                    Journal(directory).state(work['envelope']['command_id']), expected_state)

    def test_signed_partial_outcomes_reconcile_later_without_reexecution(self):
        if sys.platform != 'linux' or not all(shutil.which(p) for p in ('unshare', 'ip', 'nft')):
            self.skipTest('Linux unshare/ip/nft unavailable')
        probe = subprocess.run(['unshare', '-Urn', 'true'], capture_output=True, timeout=10)
        if probe.returncode:
            self.skipTest('isolated user/network namespaces unavailable')
        from pathlib import Path
        from sentinel_agent_lab import DeviceKey, Journal
        cases = (
            ('drop', 'loopback_service_drop', '1', '--signed-drop-partial-recovery-child',
             '00000000-0000-0000-0000-000000000413', 41401, 41402),
            ('rollback', 'loopback_service_drop_rollback', '2',
             '--signed-rollback-partial-recovery-child',
             '00000000-0000-0000-0000-000000000414', 41411, 41412),
        )
        for name, operation, version, helper, command_id, service_port, management_port in cases:
            with self.subTest(operation=name), tempfile.TemporaryDirectory() as temporary:
                directory = Path(temporary)
                directory.chmod(0o700)
                now = int(time.time()) - 1
                work, _canonical, work_path = write_signed_loopback_work_fixture(
                    directory, command_id, service_port, management_port, now,
                    operation=operation, policy_version=version)
                parent = os.readlink('/proc/self/ns/net')
                result = subprocess.run([
                    'unshare', '-Urn', sys.executable, __file__, helper,
                    parent, str(directory), str(work_path), str(now + 1),
                ], capture_output=True, text=True, timeout=30)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.strip(), 'observed')
                self.assertEqual(Journal(directory).state(command_id), 'observed')
                retry = DeviceKey.accept_command_work(directory, work, now + 241)
                self.assertEqual(retry['status'], 'exact_retry')
                self.assertEqual(retry['state'], 'observed')

    def test_signed_partial_drop_rollback_recovery_eventually_closes_failed(self):
        if sys.platform != 'linux' or not all(shutil.which(p) for p in ('unshare', 'ip', 'nft')):
            self.skipTest('Linux unshare/ip/nft unavailable')
        probe = subprocess.run(['unshare', '-Urn', 'true'], capture_output=True, timeout=10)
        if probe.returncode:
            self.skipTest('isolated user/network namespaces unavailable')
        from pathlib import Path
        from sentinel_agent_lab import DeviceKey, Journal
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            directory.chmod(0o700)
            now = int(time.time()) - 1
            command_id = '00000000-0000-0000-0000-000000000415'
            work, _canonical, work_path = write_signed_loopback_work_fixture(
                directory, command_id, 41421, 41422, now)
            parent = os.readlink('/proc/self/ns/net')
            result = subprocess.run([
                'unshare', '-Urn', sys.executable, __file__,
                '--signed-drop-partial-rollback-recovery-child',
                parent, str(directory), str(work_path), str(now + 1),
            ], capture_output=True, text=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stdout.strip(), 'failed')
            self.assertEqual(Journal(directory).state(command_id), 'failed')
            retry = DeviceKey.accept_command_work(directory, work, now + 241)
            self.assertEqual(retry['status'], 'exact_retry')
            self.assertEqual(retry['state'], 'failed')

    def test_signed_rollback_interruption_recovers_without_reexecution(self):
        if sys.platform != 'linux' or not all(shutil.which(p) for p in ('unshare', 'ip', 'nft')):
            self.skipTest('Linux unshare/ip/nft unavailable')
        probe = subprocess.run(['unshare', '-Urn', 'true'], capture_output=True, timeout=10)
        if probe.returncode:
            self.skipTest('isolated user/network namespaces unavailable')
        from pathlib import Path
        from sentinel_agent_lab import DeviceKey, Journal, valid_receipt_proof
        scenarios = (
            ('after_begin', 'failed'),
            ('after_mark', 'failed'),
            ('after_validate', 'failed'),
            ('after_delete', 'observed'),
        )
        for index, (scenario, expected) in enumerate(scenarios):
            with self.subTest(scenario=scenario), tempfile.TemporaryDirectory() as temporary:
                directory = Path(temporary)
                directory.chmod(0o700)
                now = int(time.time()) - 1
                command_id = f'00000000-0000-0000-0000-0000000005{index:02d}'
                work, _canonical, work_path = write_signed_loopback_work_fixture(
                    directory, command_id, 41301, 41302, now,
                    operation='loopback_service_drop_rollback', policy_version='2')
                parent = os.readlink('/proc/self/ns/net')
                result = subprocess.run([
                    'unshare', '-Urn', sys.executable, __file__,
                    '--signed-rollback-interruption-child', parent, str(directory),
                    str(work_path), str(now + 1), scenario,
                ], capture_output=True, text=True, timeout=30)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.strip(), expected)
                self.assertEqual(Journal(directory).state(command_id), expected)
                retry = DeviceKey.accept_command_work(directory, work, now + 241)
                self.assertEqual(retry['status'], 'exact_retry')
                self.assertEqual(retry['state'], expected)
                receipt = f'00000000-0000-0000-0000-0000000006{index:02d}'
                proof = DeviceKey.prepare_receipt(
                    directory, receipt, work['envelope']['tenant_id'], command_id,
                    work['envelope']['asset_id'], work['envelope']['enrollment_id'],
                    str(now + 2))
                self.assertIsNotNone(proof)
                self.assertTrue(valid_receipt_proof(proof, work['device_public_key_hex']))
                self.assertEqual(proof['envelope']['outcome'],
                                 'succeeded' if expected == 'observed' else expected)
                duplicate = subprocess.run([
                    'unshare', '-Urn', sys.executable, __file__, '--signed-work-child',
                    parent, str(directory), str(work_path), str(now + 241),
                ], capture_output=True, text=True, timeout=30)
                self.assertNotEqual(duplicate.returncode, 0, duplicate.stdout + duplicate.stderr)
                self.assertIn('exact retry is not execution permission', duplicate.stderr)

    def test_signed_command_interruption_recovers_without_reexecution(self):
        if sys.platform != 'linux' or not all(shutil.which(p) for p in ('unshare', 'ip', 'nft')):
            self.skipTest('Linux unshare/ip/nft unavailable')
        probe = subprocess.run(['unshare', '-Urn', 'true'], capture_output=True, timeout=10)
        if probe.returncode:
            self.skipTest('isolated user/network namespaces unavailable')
        from pathlib import Path
        from sentinel_agent_lab import DeviceKey, Journal, valid_receipt_proof

        scenarios = (
            ('after_begin', 'failed'),
            ('after_apply', 'observed'),
            ('partial_apply', 'failed'),
            ('power_loss', 'unknown'),
        )
        for index, (scenario, expected) in enumerate(scenarios):
            with self.subTest(scenario=scenario), tempfile.TemporaryDirectory() as temporary:
                directory = Path(temporary)
                directory.chmod(0o700)
                now = int(time.time()) - 1
                command_id = f'00000000-0000-0000-0000-0000000002{index:02d}'
                work, _canonical, work_path = write_signed_loopback_work_fixture(
                    directory, command_id, 41101, 41102, now)
                parent = os.readlink('/proc/self/ns/net')
                result = subprocess.run([
                    'unshare', '-Urn', sys.executable, __file__, '--signed-interruption-child',
                    parent, str(directory), str(work_path), str(now + 1), scenario,
                ], capture_output=True, text=True, timeout=30)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.strip(), expected)
                self.assertEqual(Journal(directory).state(command_id), expected)
                retry = DeviceKey.accept_command_work(directory, work, now + 241)
                self.assertEqual(retry['status'], 'exact_retry')
                self.assertEqual(retry['state'], expected)
                receipt = f'00000000-0000-0000-0000-0000000003{index:02d}'
                proof = DeviceKey.prepare_receipt(
                    directory, receipt, work['envelope']['tenant_id'], command_id,
                    work['envelope']['asset_id'], work['envelope']['enrollment_id'],
                    str(now + 2))
                self.assertIsNotNone(proof)
                self.assertEqual(proof, DeviceKey.prepare_receipt(
                    directory, receipt, work['envelope']['tenant_id'], command_id,
                    work['envelope']['asset_id'], work['envelope']['enrollment_id'],
                    str(now + 2)))
                self.assertTrue(valid_receipt_proof(proof, work['device_public_key_hex']))
                expected_receipt_outcome = {
                    'observed': 'succeeded', 'failed': 'failed', 'unknown': 'unknown',
                }[expected]
                self.assertEqual(proof['envelope']['outcome'], expected_receipt_outcome)
                duplicate = subprocess.run([
                    'unshare', '-Urn', sys.executable, __file__, '--signed-work-child',
                    parent, str(directory), str(work_path), str(now + 241),
                ], capture_output=True, text=True, timeout=30)
                self.assertNotEqual(duplicate.returncode, 0, duplicate.stdout + duplicate.stderr)
                self.assertIn('exact retry is not execution permission', duplicate.stderr)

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
    elif len(sys.argv) == 6 and sys.argv[1] == '--signed-work-child':
        signed_work_child(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5])
    elif len(sys.argv) == 7 and sys.argv[1] == '--signed-work-crash-helper':
        signed_work_crash_child(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5],
                                sys.argv[6])
    elif len(sys.argv) == 7 and sys.argv[1] == '--signed-progression-child':
        signed_progression_child(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5],
                                 sys.argv[6])
    elif len(sys.argv) == 7 and sys.argv[1] == '--signed-interruption-child':
        signed_interruption_child(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5],
                                  sys.argv[6])
    elif len(sys.argv) == 6 and sys.argv[1] == '--signed-rollback-prepared-child':
        signed_rollback_prepared_child(sys.argv[2], sys.argv[3], sys.argv[4],
                                       sys.argv[5])
    elif len(sys.argv) == 7 and sys.argv[1] == '--signed-rollback-chain-child':
        signed_rollback_chain_child(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5],
                                    sys.argv[6])
    elif len(sys.argv) == 7 and sys.argv[1] == '--signed-rollback-interruption-child':
        signed_rollback_interruption_child(sys.argv[2], sys.argv[3], sys.argv[4],
                                           sys.argv[5], sys.argv[6])
    elif len(sys.argv) == 6 and sys.argv[1] == '--signed-drop-partial-recovery-child':
        signed_drop_partial_recovery_child(sys.argv[2], sys.argv[3], sys.argv[4],
                                           sys.argv[5])
    elif len(sys.argv) == 6 and sys.argv[1] == '--signed-drop-partial-rollback-recovery-child':
        signed_drop_partial_rollback_recovery_child(sys.argv[2], sys.argv[3], sys.argv[4],
                                                    sys.argv[5])
    elif len(sys.argv) == 6 and sys.argv[1] == '--signed-rollback-partial-recovery-child':
        signed_rollback_partial_recovery_child(sys.argv[2], sys.argv[3], sys.argv[4],
                                               sys.argv[5])
    elif len(sys.argv) == 6 and sys.argv[1] == '--signed-rollback-unknown-state-child':
        signed_rollback_unknown_state_child(sys.argv[2], sys.argv[3], sys.argv[4],
                                            sys.argv[5])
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
