"""Real Flutter/Wasm bridge checks for browser member-owned endpoint transport.

Builds a disposable Flutter harness against the real Wellness bridge and core,
then exercises loopback-only synthetic model and speech endpoints in Chromium.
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
      await for (final _ in core.assistantOwnSend(text: 'synthetic hello', lang: 'en')) {
        events += 1;
      }
      results['chat'] = 'ok:$events';
    } catch (e) {
      results['chat'] = 'err:${e.runtimeType}';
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
        self.send_header('Access-Control-Allow-Headers', 'authorization,content-type')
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
        if self.path == '/v1/chat/completions':
            self.server.chat = record
            self.write(200, b'{"choices":[{"message":{"content":"synthetic reply"}}]}')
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
    subprocess.run(command, cwd=cwd, check=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)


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
            page = browser.new_page()
            page.goto(url)
            page.wait_for_function(
                "document.body && document.body.hasAttribute('data-transport-result')",
                timeout=65000,
            )
            encoded = page.eval_on_selector('body', "b => b.getAttribute('data-transport-result')")
            isolated = page.evaluate('window.crossOriginIsolated')
            browser.close()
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
    if not str(result.get('chat', '')).startswith('ok:'):
        failures.append('own-chat')
    parts = result.get('speech', '').split(':')
    if len(parts) != 3 or parts[0] != 'ok' or parts[1] != '1' or int(parts[2]) < 100:
        failures.append('own-speech')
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
            'speechAuthorized': bool(fixture.speech and fixture.speech.get('authorization') == 'Bearer fixture-voice-key'),
            'transcriptionAuthorized': bool(fixture.transcription and fixture.transcription.get('authorization') == 'Bearer fixture-voice-key'),
            'failures': failures,
        }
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
