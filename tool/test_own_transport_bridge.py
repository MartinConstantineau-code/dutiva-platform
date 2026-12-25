"""Real Flutter/Wasm bridge checks for browser endpoint streaming transport.

Builds a disposable Flutter harness against the real Wellness bridge and core,
then exercises loopback-only synthetic model, speech and product-streaming
endpoints in Chromium or WebKit.
No member content, real provider or network outside loopback is used. The
fixture records only synthetic requests and never prints request payloads.

Prerequisite: `tool/build_web_core.sh wellness --dev` has produced
`apps/wellness/web/pkg` (the script can build it with `--build-core`).
"""

import argparse
import functools
import json
import pathlib
import shutil
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import quote

from playwright.sync_api import sync_playwright

ROOT = pathlib.Path(__file__).resolve().parents[1]
CHROME = pathlib.Path('/home/ubuntu/.local/bin/google-chrome')

MAIN_DART = r'''
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';

import 'package:dutiva_bridge/wellness.dart';
import 'package:flutter/material.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final base = Uri.base.queryParameters['base'] ?? 'http://127.0.0.1:9';
  final cases = (Uri.base.queryParameters['cases'] ?? 'v1').split(',');
  final results = <String, String>{};
  try {
    await RustLibWellness.init();
    final core = await WellnessCore.wellnessPreview();
    ownModelAddress(url: 'https://example.com/v1');
    try {
      await core.ownModelProbe(url: 'ftp://bad', key: 'fixture-only');
      results['invalid'] = 'unexpected-success';
    } catch (e) {
      results['invalid'] = 'refused';
    }
    var ticks = 0;
    final ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      ticks += 1;
    });
    for (final path in cases) {
      try {
        final models = await core.ownModelProbe(
          url: '$base/$path',
          key: 'fixture-only',
        );
        results[path] = 'ok:${models.join('|')}';
      } catch (e) {
        results[path] = 'err:${e.runtimeType}';
      }
    }
    try {
      await core.setOwnModel(url: '$base/v1', model: 'synthetic-model', key: 'fixture-chat-key');
      await core.setAssistantBrain(brain: 'own');
      var events = 0;
      var pieces = 0;
      await for (final event in core.assistantOwnSend(text: 'stream me', lang: 'en')) {
        events += 1;
        if (event.kind == 'piece') pieces += 1;
      }
      results['chat'] = 'ok:$events:$pieces';
      await core.setOwnModel(url: '$base/alt/v1', model: 'synthetic-model', key: 'fixture-chat-key-two');
      var secondPieces = 0;
      await for (final event in core.assistantOwnSend(text: 'stream again', lang: 'en')) {
        if (event.kind == 'piece') secondPieces += 1;
      }
      results['chat2'] = 'ok:$secondPieces';
      var cancelledPieces = 0;
      await for (final event in core.assistantOwnSend(text: 'cancel me', lang: 'en')) {
        if (event.kind == 'piece') {
          cancelledPieces += 1;
          break;
        }
      }
      results['cancel'] = 'ok:$cancelledPieces';
      await Future<void>.delayed(const Duration(milliseconds: 900));
    } catch (e) {
      results['chat'] = 'err:${e.runtimeType}';
    }
    try {
      final product = await WellnessCore.openWellness(
        dbPath: 'product-transport.db',
        key: List<int>.filled(32, 7),
        supabaseUrl: base,
        anonKey: 'anon-fixture-only',
      );
      await product.requestCode(email: 'voice-transport@example.test');
      await product.verifyCode(email: 'voice-transport@example.test', code: '123456');
      // A second independent core matches separate products/browser contexts
      // sharing the same-origin cancellation channel.
      final siblingCore = await WellnessCore.openWellness(
        dbPath: 'product-transport-sibling.db',
        key: List<int>.filled(32, 7),
        supabaseUrl: base,
        anonKey: 'anon-fixture-only',
      );
      await siblingCore.requestCode(email: 'voice-transport@example.test');
      await siblingCore.verifyCode(email: 'voice-transport@example.test', code: '123456');
      final permit = await product.voicePermit(
        trustedTextId: '99999999-8888-4777-8666-555555555555',
        route: 'parts',
        lang: 'en',
      );
      final watch = Stopwatch()..start();
      final chunkTimes = <int>[];
      var wireBytes = 0;
      await for (final chunk in product.synthesizeWithPermitStream(
        text: 'Synthetic exact reply.',
        lang: 'en',
        permit: permit,
      )) {
        chunkTimes.add(watch.elapsedMilliseconds);
        wireBytes += chunk.length;
      }
      results['productSpeech'] = 'ok:${chunkTimes.join(',')}:$wireBytes';
      // The cancellation check is not a cold-worker-start measurement: let
      // the just-finished blocking task post completion back to the pool.
      // WebKit otherwise sometimes starts a fresh core worker here and spends
      // seconds instantiating it before the cancellation itself can run.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      try {
        // Keep one long own-model stream active while several local calls
        // enter the pool, then cancel it. The extra workers are warm before
        // the concurrent streaming cancellation measurement.
        final firstWarmPiece = Completer<void>();
        final warmSub = core.assistantOwnSend(text: 'cancel me', lang: 'en').listen((event) {
          if (event.kind == 'piece' && !firstWarmPiece.isCompleted) firstWarmPiece.complete();
        }, onError: (Object e) {
          if (!firstWarmPiece.isCompleted) firstWarmPiece.completeError(e);
        });
        await firstWarmPiece.future.timeout(const Duration(seconds: 5));
        try {
          await Future.wait([
            product.sharedWithMiraCount(),
            product.sharedWithMiraCount(),
            product.sharedWithMiraCount(),
          ]);
        } finally {
          await warmSub.cancel();
        }
        // Request the two permits together so both independent cores are
        // ready before the concurrent streaming cancellation measurement.
        final permits = await Future.wait([
          product.voicePermit(
            trustedTextId: '99999999-8888-4777-8666-555555555556',
            route: 'parts',
            lang: 'en',
          ),
          siblingCore.voicePermit(
            trustedTextId: '99999999-8888-4777-8666-555555555557',
            route: 'parts',
            lang: 'en',
          ),
        ]);
        final cancelPermit = permits[0];
        final siblingPermit = permits[1];
        final cancelWatch = Stopwatch()..start();
        final firstCancelChunk = Completer<void>();
        final firstSiblingChunk = Completer<void>();
        final siblingDone = Completer<int>();
        var cancelChunks = 0;
        var siblingBytes = 0;
        late StreamSubscription<Uint8List> cancelSub;
        late StreamSubscription<Uint8List> siblingSub;
        siblingSub = siblingCore
            .synthesizeWithPermitStream(
              text: 'Synthetic sibling exact reply.',
              lang: 'en',
              permit: siblingPermit,
            )
            .listen((chunk) {
              siblingBytes += chunk.length;
              if (!firstSiblingChunk.isCompleted) firstSiblingChunk.complete();
            }, onError: siblingDone.completeError, onDone: () {
              if (!siblingDone.isCompleted) siblingDone.complete(siblingBytes);
            });
        cancelSub = product
            .synthesizeWithPermitStream(
              text: 'Synthetic long exact reply.',
              lang: 'en',
              permit: cancelPermit,
            )
            .listen((chunk) {
              cancelChunks += chunk.length;
              if (!firstCancelChunk.isCompleted) firstCancelChunk.complete();
            }, onError: (Object e) {
              if (!firstCancelChunk.isCompleted) firstCancelChunk.completeError(e);
            });
        await Future.wait([
          firstCancelChunk.future.timeout(const Duration(seconds: 5)),
          firstSiblingChunk.future.timeout(const Duration(seconds: 5)),
        ]);
        await cancelSub.cancel();
        final siblingTotal = await siblingDone.future.timeout(const Duration(seconds: 6));
        results['productSpeechCancel'] = 'ok:$cancelChunks:${cancelWatch.elapsedMilliseconds}:$siblingTotal';
      } catch (e) {
        results['productSpeechCancel'] = 'err:${e.runtimeType}';
      }
    } catch (e) {
      results['productSpeech'] = 'err:${e.runtimeType}';
    }
    try {
      await core.setOwnVoice(
        url: '$base/v1',
        key: 'fixture-voice-key',
        ttsModel: 'synthetic-tts',
        voice: 'synthetic-voice',
        sttModel: 'synthetic-stt',
      );
      await core.setOwnVoiceUse(speak: true, listen: false);
      final parts = await core.ownSpeech(text: 'Synthetic sentence.', lang: 'en');
      results['speech'] = 'ok:${parts.length}:${parts.isEmpty ? 0 : parts.first.wav.length}';
      await core.setOwnVoiceUse(speak: true, listen: true);
      final transcript = await core.transcribe(
        pcm: List<int>.filled(1600, 0),
        sampleRate: 16000,
        lang: 'en',
      );
      results['transcribe'] = 'ok:$transcript';
    } catch (e) {
      results['speech'] = 'err:${e.runtimeType}';
    }
    ticker.cancel();
    results['uiTicks'] = ticks.toString();
  } catch (e) {
    results['harness'] = 'err:${e.runtimeType}';
  }
  final encoded = jsonEncode(results);
  html.document.body?.setAttribute('data-transport-result', encoded);
  runApp(const Directionality(
    textDirection: TextDirection.ltr,
    child: Text('transport harness complete'),
  ));
}
'''


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def cors(self):
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Headers', 'authorization,content-type,apikey')
        self.send_header('Access-Control-Allow-Methods', 'GET,POST,OPTIONS')
        self.send_header('Cross-Origin-Resource-Policy', 'cross-origin')

    def do_OPTIONS(self):
        self.send_response(200)
        self.cors()
        self.send_header('Content-Length', '0')
        self.end_headers()

    def write(self, code, body, content_type='application/json'):
        self.send_response(code)
        self.cors()
        self.send_header('Content-Type', content_type)
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        length = int(self.headers.get('Content-Length', '0') or 0)
        body = self.rfile.read(length)
        record = {
            'authorization': self.headers.get('Authorization'),
            'cookie': self.headers.get('Cookie'),
            'referer': self.headers.get('Referer'),
            'body': body.decode(errors='replace'),
        }
        if self.path == '/auth/v1/otp':
            self.server.auth_otp = record
            self.write(200, b'{}')
        elif self.path == '/auth/v1/verify':
            self.server.auth_verify = record
            self.write(200, json.dumps({
                'access_token': 'fixture-access-token',
                'refresh_token': 'fixture-refresh-token',
                'expires_in': 3600,
                'user': {
                    'id': '00000000-0000-4000-8000-000000000c01',
                    'email': 'voice-transport@example.test',
                },
            }).encode())
        elif self.path == '/functions/v1/mira-chat':
            self.server.permit_request = record
            self.server.permit_count = getattr(self.server, 'permit_count', 0) + 1
            permit_id = f'11111111-2222-4333-8444-{self.server.permit_count:012d}'
            self.write(200, json.dumps({
                'permitId': permit_id,
                'route': 'parts',
                'voice': 'june@1',
                'lang': 'en',
                'expiresInSeconds': 60,
            }).encode())
        elif self.path.startswith('/functions/v1/portal-voice'):
            record['apikey'] = self.headers.get('apikey')
            self.server.product_speech = record
            cancel = 'Synthetic long exact reply.' in record['body']
            sibling = 'Synthetic sibling exact reply.' in record['body']
            if cancel:
                self.server.product_cancel = record
            if sibling:
                self.server.product_sibling = record
            self.send_response(200)
            self.cors()
            self.send_header('Content-Type', 'application/x-ndjson')
            self.send_header('Cache-Control', 'no-cache')
            self.end_headers()
            long_stream = cancel or sibling
            count = 14 if long_stream else 3
            delay = 0.12 if long_stream else 0.3
            aborted = False
            for index in range(count):
                line = json.dumps({'type': 'part', 'index': index, 'synthetic': True}) + '\n'
                try:
                    self.wfile.write(line.encode())
                    self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError):
                    aborted = True
                    break
                time.sleep(delay)
            if cancel:
                if aborted:
                    self.server.product_cancel_aborted = True
                else:
                    self.server.product_cancel_completed = True
            if sibling:
                if aborted:
                    self.server.product_sibling_aborted = True
                else:
                    self.server.product_sibling_completed = True
        elif self.path in ('/v1/chat/completions', '/alt/v1/chat/completions'):
            if self.path.startswith('/alt/'):
                self.server.chat_second = record
            else:
                self.server.chat = record
            cancel = 'cancel me' in record['body']
            pieces = ['streaming ', 'reply ', 'complete']
            delay = 0.04
            if cancel:
                pieces = [('cancel-piece-%03d-' % n) + ('x' * 16384) for n in range(900)]
                delay = 0.005
            self.send_response(200)
            self.cors()
            self.send_header('Content-Type', 'text/event-stream')
            self.send_header('Cache-Control', 'no-cache')
            self.end_headers()
            aborted = False
            for piece in pieces:
                event = json.dumps({'choices': [{'delta': {'content': piece}}]}, separators=(',', ':'))
                try:
                    self.wfile.write(('data: ' + event + '\n\n').encode())
                    self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError):
                    aborted = True
                    break
                time.sleep(delay)
            if cancel:
                if aborted:
                    self.server.cancel_aborted = True
                else:
                    self.server.cancel_completed = True
            if not aborted:
                try:
                    self.wfile.write(b'data: [DONE]\n\n')
                    self.wfile.flush()
                except (BrokenPipeError, ConnectionResetError):
                    if cancel:
                        self.server.cancel_aborted = True
                        self.server.cancel_completed = False
        elif self.path == '/v1/audio/speech':
            self.server.speech = record
            self.write(200, bytes([0, 1, 2, 3]) * 64, 'application/octet-stream')
        elif self.path == '/v1/audio/transcriptions':
            record['contentType'] = self.headers.get('Content-Type')
            record['bodyBytes'] = len(body)
            self.server.transcription = record
            self.write(200, b'{"text":"synthetic transcript"}')
        else:
            self.write(404, b'{}')

    def do_GET(self):
        if self.path in ('/v1/models', '/slow/v1/models'):
            if self.path.startswith('/slow'):
                time.sleep(0.8)
            self.write(200, b'{"data":[{"id":"synthetic-model"}]}')
        elif self.path.startswith('/r') and self.path.endswith('/v1/models'):
            code = int(self.path.split('/')[1][1:])
            self.send_response(code)
            self.cors()
            self.send_header('Location', '/target')
            self.send_header('Content-Length', '0')
            self.end_headers()
        elif self.path == '/target':
            self.server.target_contacts += 1
            self.server.target_headers.append(dict(self.headers))
            self.write(200, b'{"data":[{"id":"wrong-destination"}]}')
        else:
            self.write(404, b'{}')


class App(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def end_headers(self):
        self.send_header('Cross-Origin-Opener-Policy', 'same-origin')
        self.send_header('Cross-Origin-Embedder-Policy', 'require-corp')
        self.send_header('Cross-Origin-Resource-Policy', 'same-origin')
        self.send_header(
            'Content-Security-Policy',
            "default-src 'self'; script-src 'self' 'wasm-unsafe-eval' 'unsafe-eval'; "
            "style-src 'self' 'unsafe-inline'; img-src 'self' data: blob: https:; "
            "media-src 'self' blob:; font-src 'self' data:; "
            "connect-src 'self' http://localhost:* http://127.0.0.1:* http://[::1]:* https: wss:; "
            "worker-src 'self' blob:; manifest-src 'self'; object-src 'none'; "
            "base-uri 'self'; form-action 'self'; frame-ancestors 'none'",
        )
        super().end_headers()


def run_checked(command, cwd=None):
    done = subprocess.run(command, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if done.returncode:
        print(done.stdout[-8000:])
        raise subprocess.CalledProcessError(done.returncode, command)


def make_harness(base):
    harness = base / 'harness'
    run_checked(['flutter', 'create', '--platforms', 'web', '--project-name', 'dutiva_transport_harness', str(harness)])
    bridge = base / 'bridge'
    shutil.copytree(
        ROOT / 'packages/dutiva_bridge',
        bridge,
        ignore=shutil.ignore_patterns('.dart_tool', 'build', 'ephemeral'),
    )
    pubspec = bridge / 'pubspec.yaml'
    pubspec.write_text(pubspec.read_text().replace('resolution: workspace\n\n', ''))
    app_pubspec = harness / 'pubspec.yaml'
    text = app_pubspec.read_text()
    needle = 'dependencies:\n  flutter:\n    sdk: flutter\n'
    if needle not in text:
        raise RuntimeError('flutter template pubspec did not have the expected dependency block')
    app_pubspec.write_text(text.replace(needle, needle + f'  dutiva_bridge:\n    path: {bridge}\n', 1))
    (harness / 'lib/main.dart').write_text(MAIN_DART)
    shutil.copytree(ROOT / 'apps/wellness/web/pkg', harness / 'web/pkg')
    run_checked(['flutter', 'build', 'web', '--debug', '--no-web-resources-cdn'], cwd=harness)
    return harness / 'build/web'


def evaluate_harness(app_dir, browser_name):
    fixture = ThreadingHTTPServer(('127.0.0.1', 0), Fixture)
    fixture.target_contacts = 0
    fixture.target_headers = []
    fixture.chat = None
    fixture.speech = None
    fixture.transcription = None
    fixture.chat_second = None
    fixture.cancel_aborted = False
    fixture.cancel_completed = False
    fixture.auth_otp = None
    fixture.auth_verify = None
    fixture.permit_request = None
    fixture.product_speech = None
    fixture.product_cancel = None
    fixture.product_cancel_aborted = False
    fixture.product_cancel_completed = False
    fixture.product_sibling = None
    fixture.product_sibling_aborted = False
    fixture.product_sibling_completed = False
    app = ThreadingHTTPServer(('127.0.0.1', 0), functools.partial(App, directory=str(app_dir)))
    for server in (fixture, app):
        threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        codes = [301, 302, 303, 307, 308]
        cases = ['v1', 'slow/v1'] + [f'r{code}/v1' for code in codes]
        base = quote(f'http://127.0.0.1:{fixture.server_port}', safe='')
        url = f'http://127.0.0.1:{app.server_port}/?base={base}&cases=' + ','.join(cases)
        with sync_playwright() as p:
            kwargs = {'headless': True}
            if browser_name == 'chromium':
                kwargs['args'] = ['--no-sandbox']
                if CHROME.exists():
                    kwargs['executable_path'] = str(CHROME)
            browser = getattr(p, browser_name).launch(**kwargs)
            messages = []
            page = browser.new_page()
            page.on('console', lambda message: messages.append(f'console:{message.type}:{message.text}'))
            page.on('pageerror', lambda error: messages.append(f'pageerror:{getattr(error, "stack", None) or error}'))
            page.add_init_script("window.cancelHeard=[]; new BroadcastChannel('dutiva-own-transport-cancel').onmessage=(event)=>window.cancelHeard.push(String(event.data));")
            page.goto(url)
            try:
                page.wait_for_function(
                    "document.body && document.body.hasAttribute('data-transport-result')",
                    timeout=65000,
                )
            except Exception:
                print(json.dumps({'browserMessages': messages[-30:]}))
                raise
            encoded = page.eval_on_selector('body', "b => b.getAttribute('data-transport-result')")
            isolated = page.evaluate('window.crossOriginIsolated')
            fixture.cancel_heard = page.evaluate('window.cancelHeard || []')
            deadline = time.time() + 5
            while time.time() < deadline and not fixture.cancel_aborted and not fixture.cancel_completed:
                time.sleep(0.05)
            product_deadline = time.time() + 5
            while time.time() < product_deadline and not fixture.product_cancel_aborted and not fixture.product_cancel_completed:
                time.sleep(0.05)
            browser.close()
        fixture.browser_messages = messages
        return json.loads(encoded), isolated, fixture
    finally:
        fixture.shutdown()
        app.shutdown()
        fixture.server_close()
        app.server_close()


def check(result, isolated, fixture):
    failures = []
    if not isolated:
        failures.append('not-cross-origin-isolated')
    if result.get('invalid') != 'refused':
        failures.append('invalid-endpoint-not-refused')
    for path in ('v1', 'slow/v1'):
        if result.get(path) != 'ok:synthetic-model':
            failures.append(f'{path}-probe')
    for code in (301, 302, 303, 307, 308):
        if result.get(f'r{code}/v1') != 'err:Failure':
            failures.append(f'{code}-redirect-not-refused')
    chat_parts = str(result.get('chat', '')).split(':')
    if len(chat_parts) != 3 or chat_parts[0] != 'ok' or int(chat_parts[2]) < 3:
        failures.append('own-chat-streaming')
    if result.get('chat2') != 'ok:3':
        failures.append('own-chat-key-address-change')
    if result.get('cancel') != 'ok:1' or not fixture.cancel_aborted:
        failures.append('own-chat-cancellation')
    if not fixture.chat_second or fixture.chat_second.get('authorization') != 'Bearer fixture-chat-key-two':
        failures.append('changed-chat-credential')
    parts = result.get('speech', '').split(':')
    if len(parts) != 3 or parts[0] != 'ok' or parts[1] != '1' or int(parts[2]) < 100:
        failures.append('own-speech')
    product_parts = str(result.get('productSpeech', '')).split(':')
    if len(product_parts) != 3 or product_parts[0] != 'ok':
        failures.append('product-speech-stream')
    else:
        times = [int(x) for x in product_parts[1].split(',') if x]
        if len(times) < 2 or int(product_parts[2]) < 100:
            failures.append('product-speech-stream-chunks')
        elif times[0] >= 250 or times[-1] >= 800:
            failures.append('product-speech-not-incremental')
    cancel_parts = str(result.get('productSpeechCancel', '')).split(':')
    if cancel_parts[0] != 'ok' or len(cancel_parts) != 4 or not cancel_parts[3].isdigit() or int(cancel_parts[3]) < 100:
        failures.append('product-speech-cancellation')
    if not fixture.product_cancel_aborted:
        failures.append('product-speech-cancel-network')
    if fixture.product_sibling_aborted or not fixture.product_sibling_completed:
        failures.append('product-speech-cancel-collateral')
    heard = getattr(fixture, 'cancel_heard', [])
    if not any(item.startswith('cancel:t') for item in heard):
        failures.append('product-speech-cancel-not-signalled')
    if any(item in ('chat', 'request', 'speech') for item in heard):
        failures.append('product-speech-cancel-kind-broadcast')
    if not fixture.permit_request or fixture.permit_request.get('authorization') != 'Bearer fixture-access-token':
        failures.append('product-permit-credential')
    if not fixture.product_speech or fixture.product_speech.get('apikey') != 'anon-fixture-only':
        failures.append('product-speech-apikey')
    if not fixture.product_speech or fixture.product_speech.get('authorization') != 'Bearer fixture-access-token':
        failures.append('product-speech-credential')
    if fixture.product_speech and (fixture.product_speech.get('cookie') or fixture.product_speech.get('referer')):
        failures.append('product-speech-browser-credential-leak')
    if int(result.get('uiTicks', '0')) < 3:
        failures.append('ui-unresponsive')
    if fixture.target_contacts:
        failures.append('redirect-target-contact')
    if not fixture.chat or fixture.chat.get('authorization') != 'Bearer fixture-chat-key':
        failures.append('chat-credential')
    if result.get('transcribe') != 'ok:synthetic transcript':
        failures.append('own-transcription')
    if not fixture.speech or fixture.speech.get('authorization') != 'Bearer fixture-voice-key':
        failures.append('speech-credential')
    if not fixture.transcription or fixture.transcription.get('authorization') != 'Bearer fixture-voice-key':
        failures.append('transcription-credential')
    elif not str(fixture.transcription.get('contentType', '')).startswith('multipart/form-data;') or fixture.transcription.get('bodyBytes', 0) < 1000:
        failures.append('transcription-multipart')
    for name, record in (('chat', fixture.chat), ('speech', fixture.speech), ('transcription', fixture.transcription)):
        if record and (record.get('cookie') or record.get('referer')):
            failures.append(f'{name}-browser-credential-leak')
    return failures


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--browser', choices=['chromium', 'webkit'], default='chromium')
    parser.add_argument('--build-core', action='store_true', help='rebuild apps/wellness/web/pkg first')
    parser.add_argument('--keep', action='store_true', help='keep the disposable harness directory and print it')
    args = parser.parse_args()
    if args.build_core:
        run_checked([str(ROOT / 'tool/build_web_core.sh'), 'wellness', '--dev'], cwd=ROOT)
    with tempfile.TemporaryDirectory(prefix='dutiva-transport-bridge-') as tmp:
        temp = pathlib.Path(tmp)
        app_dir = make_harness(temp)
        result, isolated, fixture = evaluate_harness(app_dir, args.browser)
        failures = check(result, isolated, fixture)
        output = {
            'result': result,
            'browser': args.browser,
            'crossOriginIsolated': isolated,
            'targetContacts': fixture.target_contacts,
            'chatAuthorized': bool(fixture.chat and fixture.chat.get('authorization') == 'Bearer fixture-chat-key'),
            'changedChatAuthorized': bool(fixture.chat_second and fixture.chat_second.get('authorization') == 'Bearer fixture-chat-key-two'),
            'cancelAborted': fixture.cancel_aborted,
            'cancelCompleted': fixture.cancel_completed,
            'cancelHeard': getattr(fixture, 'cancel_heard', []),
            'speechAuthorized': bool(fixture.speech and fixture.speech.get('authorization') == 'Bearer fixture-voice-key'),
            'productSpeechAuthorized': bool(fixture.product_speech and fixture.product_speech.get('authorization') == 'Bearer fixture-access-token'),
            'productSpeechApikey': bool(fixture.product_speech and fixture.product_speech.get('apikey') == 'anon-fixture-only'),
            'productCancelSeen': bool(fixture.product_cancel),
            'productCancelAborted': fixture.product_cancel_aborted,
            'productCancelCompleted': fixture.product_cancel_completed,
            'productSiblingAborted': fixture.product_sibling_aborted,
            'productSiblingCompleted': fixture.product_sibling_completed,
            'transcriptionAuthorized': bool(fixture.transcription and fixture.transcription.get('authorization') == 'Bearer fixture-voice-key'),
            'failures': failures,
        }
        if failures:
            output['browserMessages'] = getattr(fixture, 'browser_messages', [])[-30:]
        print(json.dumps(output, sort_keys=True))
        if args.keep:
            keep = pathlib.Path('/tmp/dutiva-transport-bridge-kept')
            if keep.exists():
                shutil.rmtree(keep)
            shutil.copytree(temp, keep)
            print(f'kept harness: {keep}')
        return not failures


if __name__ == '__main__':
    raise SystemExit(0 if main() else 1)
