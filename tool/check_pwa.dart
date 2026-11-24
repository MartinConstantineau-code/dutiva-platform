// check_pwa: each app's web build stays an installable, offline progressive
// web app (ADR-0008, decision 2), from the source in its `web/`:
//
// - the manifest: its name, standalone display, scope and start, the
//   page's background from the design tokens, the icons a browser asks for
//   (192 and 512, plain and maskable, each a file there), and the share
//   target that receives a carried memory (ADR-0002), and none in HR,
//   which never receives one;
// - the page: the manifest linked, the browser's bar in each theme's
//   background, the base href left for `flutter build web`, the vault's
//   store, the install offer, the passkey lock and the boot scripts, and
//   nothing loaded from another origin;
// - the offline shell: `boot.js` registers `sw.js`, which is still the
//   unstamped source (`tool/web_shell.dart` stamps a build, never this),
//   keeps the app's own files, takes a share in a POST, and never touches
//   another origin;
// - a model on this device: `web/device_ai.js`, where an app has it, is
//   the dutiva_device_ai package's own (ADR-0018).
//
//   dart run tool/check_pwa.dart        # from the repo root; in the pre-commit gate

import 'dart:convert';
import 'dart:io';

/// Each web app and the token its page is painted with.
const _apps = {
  'wellness': 'bg',
  'invest': 'floor',
  'hr': 'floor',
  'press': 'floor',
  'ops': 'floor',
  'sentinel': 'floor',
};

/// Apps painted with another file's colours (Press, Ops and Sentinel wear the
/// shared base, ADR-0022, ADR-0023 and ADR-0024).
const _tokens = {'press': 'dutiva', 'ops': 'dutiva', 'sentinel': 'dutiva'};

/// Apps that take no carried memory (ADR-0002: Dutiva HR is never a
/// destination; Press, Ops and Sentinel keep no memory to carry, ADR-0022,
/// ADR-0023 and ADR-0024).
const _noCarry = {'hr', 'press', 'ops', 'sentinel'};

/// A product's colours: its own file over the shared base when it names
/// one (ADR-0017), its own file alone otherwise.
Map<String, dynamic> _colors(String app) {
  final own = jsonDecode(_read('packages/dutiva_design/tokens/$app.json')) as Map<String, dynamic>;
  final base = own['base'] == 'dutiva'
      ? jsonDecode(_read('packages/dutiva_design/tokens/dutiva.json')) as Map<String, dynamic>
      : const <String, dynamic>{};
  Map<String, dynamic> theme(String t) => {
    ...?((base['color'] as Map?)?[t] as Map<String, dynamic>?),
    ...?((own['color'] as Map?)?[t] as Map<String, dynamic>?),
  };
  return {'light': theme('light'), 'dark': theme('dark')};
}

final _problems = <String>[];

void _must(bool ok, String app, String what) {
  if (!ok) _problems.add('$app: $what');
}

String _read(String path) => File(path).readAsStringSync();

void main() {
  for (final MapEntry(key: app, value: token) in _apps.entries) {
    final web = 'apps/$app/web';
    if (!Directory(web).existsSync()) {
      _problems.add('$app: no $web (ADR-0008: every app is also a web app)');
      continue;
    }
    final colors = _colors(_tokens[app] ?? app);
    final light = ((colors['light'] as Map)[token] as String).toUpperCase();
    final dark = ((colors['dark'] as Map)[token] as String).toUpperCase();

    // The manifest.
    final m = jsonDecode(_read('$web/manifest.json')) as Map<String, dynamic>;
    _must(
      (m['name'] as String? ?? '').startsWith('Dutiva '),
      app,
      'manifest name is not "Dutiva …"',
    );
    _must((m['short_name'] as String? ?? '').isNotEmpty, app, 'manifest has no short_name');
    _must(m['display'] == 'standalone', app, 'manifest display is not standalone');
    _must(
      m['start_url'] == './' && m['scope'] == './',
      app,
      'manifest start_url and scope are not ./',
    );
    _must(m['id'] != null, app, 'manifest has no id');
    _must(m['prefer_related_applications'] == false, app, 'manifest prefers a store app');
    _must(
      (m['background_color'] as String?)?.toUpperCase() == light &&
          (m['theme_color'] as String?)?.toUpperCase() == light,
      app,
      'manifest colours are not the light theme\'s $token ($light)',
    );
    final icons = (m['icons'] as List? ?? []).cast<Map<String, dynamic>>();
    for (final size in ['192x192', '512x512']) {
      for (final maskable in [false, true]) {
        final icon = icons.where(
          (i) => i['sizes'] == size && (i['purpose'] == 'maskable') == maskable,
        );
        _must(icon.isNotEmpty, app, 'manifest has no ${maskable ? 'maskable ' : ''}$size icon');
        for (final i in icon) {
          _must(File('$web/${i['src']}').existsSync(), app, '${i['src']} is missing');
        }
      }
    }
    final share = m['share_target'] as Map<String, dynamic>?;
    if (_noCarry.contains(app)) {
      _must(
        share == null,
        app,
        'manifest has a share target (this app never receives one, ADR-0002)',
      );
    } else {
      _must(
        share != null && share['method'] == 'POST' && '${share['action']}'.contains('share-target'),
        app,
        'manifest has no POST share target (a carried memory, ADR-0002)',
      );
    }
    _must(File('$web/favicon.png').existsSync(), app, 'favicon.png is missing');

    // The page.
    final page = _read('$web/index.html');
    _must(
      page.contains('<link rel="manifest" href="manifest.json">'),
      app,
      'index.html links no manifest',
    );
    _must(
      page.contains(r'<base href="$FLUTTER_BASE_HREF">'),
      app,
      'index.html has no base href to fill',
    );
    _must(page.contains('<meta name="dutiva-build" content="dev">'), app, 'index.html was stamped');
    _must(
      RegExp(
        'theme-color" content="$light" media="\\(prefers-color-scheme: light\\)"',
        caseSensitive: false,
      ).hasMatch(page),
      app,
      'index.html light theme-color is not $light',
    );
    _must(
      RegExp(
        'theme-color" content="$dark" media="\\(prefers-color-scheme: dark\\)"',
        caseSensitive: false,
      ).hasMatch(page),
      app,
      'index.html dark theme-color is not $dark',
    );
    for (final script in [
      'vault_store.js',
      'passkey_lock.js',
      'install.js',
      'boot.js',
      'flutter_bootstrap.js',
    ]) {
      _must(page.contains('src="$script"'), app, 'index.html loads no $script');
      _must(File('$web/$script').existsSync(), app, '$script is missing');
    }
    _must(
      !RegExp(r'''(src|href)="(https?:)?//''').hasMatch(page),
      app,
      'index.html loads something from another origin',
    );

    // The offline shell.
    _must(_read('$web/boot.js').contains("register('sw.js')"), app, 'boot.js registers no sw.js');
    final sw = _read('$web/sw.js');
    _must(
      sw.contains("const VERSION = 'dev';"),
      app,
      'sw.js was stamped (tool/web_shell.dart stamps a build)',
    );
    _must(sw.contains("const CACHE = 'dutiva-$app-'"), app, 'sw.js cache is not named for $app');
    _must(sw.contains("addEventListener('fetch'"), app, 'sw.js serves nothing offline');
    _must(sw.contains("searchParams.has('share-target')"), app, 'sw.js takes no share');
    if (_noCarry.contains(app)) {
      _must(!sw.contains('formData'), app, 'sw.js reads a share (this app never receives one)');
    }
    _must(
      sw.contains('url.origin !== self.location.origin) return;'),
      app,
      'sw.js may touch another origin',
    );
    // A model on this device (ADR-0018): an app that carries the page's
    // side carries the package's own, unchanged.
    final deviceAi = File('$web/device_ai.js');
    if (deviceAi.existsSync()) {
      _must(
        deviceAi.readAsStringSync() == _read('packages/dutiva_device_ai/web/device_ai.js'),
        app,
        'web/device_ai.js differs from packages/dutiva_device_ai/web/device_ai.js (copy it)',
      );
    }
  }
  if (_problems.isNotEmpty) {
    stderr.writeln('check_pwa: ${_problems.length} problem(s)');
    for (final p in _problems) {
      stderr.writeln('  $p');
    }
    exit(1);
  }
  stdout.writeln('check_pwa: ${_apps.keys.join(', ')} are installable, offline web apps');
}
