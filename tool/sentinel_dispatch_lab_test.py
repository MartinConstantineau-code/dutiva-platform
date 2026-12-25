import json
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import sentinel_dispatch_lab


ORG = '00000000-0000-0000-0000-000000000001'
COMMAND = '00000000-0000-0000-0000-000000000101'
ENVELOPE = {
    'key_id': 'test-signer',
    'command_id': COMMAND,
    'tenant_id': ORG,
    'asset_id': '00000000-0000-0000-0000-000000000002',
    'enrollment_id': '00000000-0000-0000-0000-000000000003',
    'actor_id': '00000000-0000-0000-0000-000000000004',
    'grant_id': '00000000-0000-0000-0000-000000000005',
    'approval_id': '00000000-0000-0000-0000-000000000006',
    'capability': 'host_firewall',
    'policy_version': '2',
    'parameters_sha256': '0' * 64,
    'issued_at': '1',
    'expires_at': '2',
}
WORK = {
    'envelope': ENVELOPE,
    'signature_hex': '0' * 128,
    'parameters_hex': '00',
    'device_public_key_hex': '0' * 64,
    'device_key_fingerprint': '0' * 64,
    'signer_public_key_hex': '0' * 64,
    'signer_key_fingerprint': '0' * 64,
}


class DispatchServer(BaseHTTPRequestHandler):
    response_status = 200
    response_object = None
    redirect = False
    seen_secret = None
    seen_execution_secret = None
    seen_body = None

    def do_POST(self):
        type(self).seen_secret = self.headers.get('x-sentinel-dispatch-secret')
        type(self).seen_execution_secret = self.headers.get('x-sentinel-execution-secret')
        length = int(self.headers.get('content-length') or '0')
        type(self).seen_body = self.rfile.read(length)
        if type(self).redirect and self.path != '/final':
            port = self.server.server_address[1]
            self.send_response(302)
            self.send_header('location', f'http://127.0.0.1:{port}/final')
            self.end_headers()
            return
        payload = json.dumps(type(self).response_object).encode()
        self.send_response(type(self).response_status)
        self.send_header('content-type', 'application/json')
        self.send_header('content-length', str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        self.do_POST()

    def log_message(self, *_args):
        return


class DispatchHTTPServer(ThreadingHTTPServer):
    daemon_threads = True


class DispatchLabTests(unittest.TestCase):
    def server(self, response_object, status=200, redirect=False):
        DispatchServer.response_object = response_object
        DispatchServer.response_status = status
        DispatchServer.redirect = redirect
        server = DispatchHTTPServer(('127.0.0.1', 0), DispatchServer)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(server.shutdown)
        self.addCleanup(server.server_close)
        return f'http://127.0.0.1:{server.server_address[1]}/'

    def good_response(self):
        return {'status': 'verified_at_recheck', 'command_id': COMMAND, 'work': WORK}

    def fetch(self, url, secret='internal-secret'):
        return sentinel_dispatch_lab.fetch_verified_work(url, secret, ORG, COMMAND)

    def execution_response(self):
        return {'status': 'ready_at_recheck', 'command_id': COMMAND}

    def recheck(self, url, secret='execution-secret'):
        return sentinel_dispatch_lab.recheck_execution_authorization(url, secret, ORG, COMMAND)

    def test_exact_verified_response_returns_work_once(self):
        url = self.server(self.good_response())
        self.assertEqual(self.fetch(url), WORK)
        self.assertEqual(DispatchServer.seen_secret, 'internal-secret')
        self.assertEqual(
            json.loads(DispatchServer.seen_body.decode()),
            {'organization_id': ORG, 'command_id': COMMAND})

    def test_missing_or_tampered_response_shape_is_not_work(self):
        good = self.good_response()
        cases = [
            {'status': 'verified_at_recheck', 'command_id': COMMAND},
            {**good, 'extra': True},
            {**good, 'status': 'ready'},
            {**good, 'command_id': '00000000-0000-0000-0000-000000000102'},
            {**good, 'work': {**WORK, 'extra': True}},
            {**good, 'work': {**WORK, 'envelope': {**ENVELOPE, 'extra': True}}},
            {**good, 'work': {**WORK, 'envelope': {**WORK['envelope'], 'tenant_id': '00000000-0000-0000-0000-000000000099'}}},
            {**good, 'work': {**WORK, 'envelope': {**WORK['envelope'], 'command_id': '00000000-0000-0000-0000-000000000102'}}},
        ]
        for response in cases:
            with self.subTest(response=response):
                self.assertIsNone(self.fetch(self.server(response)))

    def test_refusal_redirect_and_oversize_are_not_work(self):
        self.assertIsNone(self.fetch(self.server(self.good_response(), status=422)))
        self.assertIsNone(self.fetch(self.server(self.good_response(), redirect=True)))
        oversized_work = {**WORK, 'parameters_hex': '00' * sentinel_dispatch_lab.MAX_DISPATCH_RESPONSE_BYTES}
        oversized = {'status': 'verified_at_recheck', 'command_id': COMMAND,
                     'work': oversized_work}
        self.assertIsNone(sentinel_dispatch_lab.parse_dispatch_response(
            json.dumps(oversized).encode(), ORG, COMMAND))

    def test_exact_execution_recheck_returns_true(self):
        url = self.server(self.execution_response())
        self.assertTrue(self.recheck(url))
        self.assertEqual(DispatchServer.seen_execution_secret, 'execution-secret')
        self.assertEqual(
            json.loads(DispatchServer.seen_body.decode()),
            {'organization_id': ORG, 'command_id': COMMAND})

    def test_missing_or_tampered_execution_response_is_not_ready(self):
        good = self.execution_response()
        cases = [
            {'status': 'ready_at_recheck'},
            {**good, 'extra': True},
            {**good, 'status': 'ready'},
            {**good, 'command_id': '00000000-0000-0000-0000-000000000102'},
            {'status': 'ready_at_recheck', 'other': COMMAND},
        ]
        for response in cases:
            with self.subTest(response=response):
                self.assertFalse(self.recheck(self.server(response)))

    def test_execution_refusal_redirect_and_oversize_are_not_ready(self):
        self.assertFalse(self.recheck(self.server(self.execution_response(), status=422)))
        self.assertFalse(self.recheck(self.server(self.execution_response(), redirect=True)))
        oversized = {'status': 'ready_at_recheck', 'command_id': COMMAND, 'padding': '0' * 2048}
        self.assertFalse(sentinel_dispatch_lab.parse_execution_recheck_response(
            json.dumps(oversized).encode(), COMMAND))


if __name__ == '__main__':
    unittest.main()
