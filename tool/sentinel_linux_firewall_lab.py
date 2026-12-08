"""Disposable Linux network-namespace lab. Never applies policy on a host.

Run with Python 3 on a Linux lab runner with unshare, ip and optionally nft.
No external addresses, privileges outside the child namespace, or real clients.
"""
import json
import os
import shutil
import socket
import subprocess
import sys
import unittest


def run(*args, data=None):
    return subprocess.run(args, input=data, text=True, capture_output=True,
                          check=True, timeout=10).stdout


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


def child(parent, firewall):
    isolated(parent)
    run('ip', 'link', 'set', 'lo', 'up')
    with socket.socket() as service, socket.socket() as management:
        for listener in (service, management):
            listener.bind(('127.0.0.1', 0))
            listener.listen(8)
        service_port = service.getsockname()[1]
        management_port = management.getsockname()[1]
        if not reachable(service_port) or not reachable(management_port):
            raise AssertionError('baseline connectivity failed')
        if not firewall:
            return
        # Namespace must be empty; never overwrite or flush existing policy.
        if json.loads(run('nft', '-j', 'list', 'ruleset'))['nftables']:
            entries = json.loads(run('nft', '-j', 'list', 'ruleset'))['nftables']
            if any('metainfo' not in entry for entry in entries):
                raise RuntimeError('refusing nonempty ruleset')
        rule = ('add table inet sentinel_lab\n'
                'add chain inet sentinel_lab input { type filter hook input priority 0; policy accept; }\n'
                f'add rule inet sentinel_lab input iifname "lo" tcp dport {service_port} drop\n')
        isolated(parent)
        run('nft', '-c', '-f', '-', data=rule)
        run('nft', '-f', '-', data=rule)
        try:
            if reachable(service_port) or not reachable(management_port):
                raise AssertionError('policy isolation or management connectivity failed')
            snapshot = json.loads(run('nft', '-j', 'list', 'table', 'inet', 'sentinel_lab'))
            if not any('rule' in entry for entry in snapshot['nftables']):
                raise AssertionError('missing rule evidence')
        finally:
            isolated(parent)
            run('nft', 'delete', 'table', 'inet', 'sentinel_lab')
        if not reachable(service_port) or not reachable(management_port):
            raise AssertionError('restored connectivity failed')


class NativeLab(unittest.TestCase):
    def launch(self, firewall):
        if sys.platform != 'linux' or not all(shutil.which(p) for p in ('unshare', 'ip')):
            self.skipTest('Linux unshare/ip unavailable')
        if firewall and not shutil.which('nft'):
            self.skipTest('nftables unavailable; no firewall mutation tested')
        probe = subprocess.run(['unshare', '-Urn', 'true'], capture_output=True, timeout=10)
        if probe.returncode:
            self.skipTest('isolated user/network namespaces unavailable')
        parent = os.readlink('/proc/self/ns/net')
        result = subprocess.run(['unshare', '-Urn', sys.executable, __file__,
                                 '--child', parent, str(int(firewall))],
                                capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_parent_namespace_refusal(self):
        if sys.platform != 'linux':
            self.skipTest('Linux required')
        with self.assertRaisesRegex(RuntimeError, 'parent network namespace'):
            isolated(os.readlink('/proc/self/ns/net'))

    def test_isolated_loopback_connectivity(self):
        self.launch(False)

    def test_firewall_apply_and_restore(self):
        self.launch(True)


if __name__ == '__main__':
    if len(sys.argv) == 4 and sys.argv[1] == '--child':
        child(sys.argv[2], sys.argv[3] == '1')
    else:
        unittest.main(verbosity=2)
