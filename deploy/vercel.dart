// vercel: writes the one project's routing (ADR-0027) — the `vercel.json`
// that `tool/deploy_web.sh` deploys with the assembled output.
//
//   dart run deploy/vercel.dart --site <dir> --out <file>
//       [--apps hr,careers,press,ops,sentinel,library,wellness,invest]
//       [--react <HR React repo>]
//       [--test-hosts]
//
// What each host gets:
//
// - dutiva.ca (and every *.vercel.app address): the static site
//   (`<site>/vercel.json`'s strict headers, no scripts at all), HR's React
//   build for the routes it keeps (with the React site's own policy, read
//   from `<HR React repo>/vercel.json` so its script hashes follow its
//   build), the site's redirects (`<site>/redirects.json`, if any), and the
//   moves: `/app` to hr.dutiva.ca/app, `/careers/portal` to
//   careers.dutiva.ca/app, each keeping the rest of the path.
// - <app>.dutiva.ca: `/app` and `/app/<anything without an extension>` are
//   the app's page; `/app/<file.ext>` is that file of its build, kept
//   under the private prefix `/_<app>/`; every other path redirects to the
//   product's page on dutiva.ca, except Careers' `/.well-known` app-link
//   files (the middleware serves those before routing).
// - invest. and wellness.dutiva.ca: every path from this deployment
//   (ADR-0027, amended 2026-11-28): `/app` from the app's build, the rest
//   from the product's React site, routed by `middleware.js` (it runs
//   before the filesystem, so none of the site's files can answer on
//   those hosts), with the headers each host had on its own project
//   (`deploy/hosted/<app>.json`). Invest's daily sweep is this project's
//   cron (`/api/cron/invest-sweep`). The middleware also redirects www,
//   and answers 404 for the private prefixes and directory indexes.
//
// Vercel applies `headers` and `redirects` before the filesystem and
// `rewrites` after it; when several header rules match, the later one
// wins for the same key.
//
// `--test-hosts` is for a preview only: each host condition becomes a
// request header (`x-dutiva-host: hr.dutiva.ca`), since a preview answers
// on its own address only. Never deploy it to production.

import 'dart:convert';
import 'dart:io';

/// The Flutter apps served from their own subdomain, and the page of the
/// site their bare host sends visitors to.
const apps = {
  'hr': 'https://dutiva.ca/hr',
  'careers': 'https://dutiva.ca/careers',
  'press': 'https://dutiva.ca/press',
  'ops': 'https://dutiva.ca/ops',
  'sentinel': 'https://dutiva.ca/sentinel',
  // No page on the site yet: Library has no fact sheet to govern one
  // (ADR-0028), so its bare host goes to the home page.
  'library': 'https://dutiva.ca',
};

/// The hosts answered whole by this deployment, routed by middleware.js:
/// the Flutter app at /app, the product's React site everywhere else.
/// Their headers: `deploy/hosted/<app>.json`.
const hosted = ['wellness', 'invest'];

/// Invest's daily sweep (its project's cron until 2026-11-28): 07:45 UTC.
const investSweep = {'path': '/api/cron/invest-sweep', 'schedule': '45 7 * * *'};

/// The shared model store's host (ADR-0030): models.dutiva.ca keeps one
/// copy of each pinned model file in a browser's private storage and
/// hands it to the apps' pages through a frame. Its files are copied to
/// `/_models` by tool/deploy_web.sh.
const modelHost = 'models';

/// Each server-backed app's Supabase project. HR and Careers share HR's
/// (ADR-0026, decision 2); Press, Ops and Sentinel stay separate
/// (ADR-0002). These are public project hosts, never keys.
const supabaseHosts = {
  'hr': 'khtwpxnvziiyplaflwru.supabase.co',
  'careers': 'khtwpxnvziiyplaflwru.supabase.co',
  'press': 'eaiznmniqpqajmxjipnm.supabase.co',
  'ops': 'gihgqwxcrpvnlabnhfdx.supabase.co',
  'sentinel': 'jtvclevrecfdfsszodyl.supabase.co',
};

/// Where an app's own model may come from (ADR-0021, ADR-0026): the
/// device's model files, from Hugging Face (its downloads redirect to
/// `*.hf.co`). Only the apps that carry `dutiva_device_ai` reach it
/// ([modelApps]). Every runtime the apps run is vendored and served from
/// the app's own origin, so no CDN is listed; a build that sets a
/// `GEMMA_MIRROR` adds that one host here.
const modelHosts = 'https://huggingface.co https://*.huggingface.co https://*.hf.co';

/// The apps that download a model of their own (their pubspec carries
/// `dutiva_device_ai`). Library does not.
const modelApps = {'hr', 'careers', 'press', 'ops', 'sentinel'};

/// The apps whose page runs the core in WebAssembly (tool/build_web_core.sh;
/// web/pkg/).
const coreApps = {'hr', 'careers', 'press', 'ops', 'sentinel', 'library'};

/// The routes HR's React build still answers on dutiva.ca, from its shell.
/// Its prerendered pages (contact, status, the jurisdiction tool, the job
/// board) are the site's own now (ADR-0027, Amended 2026-11-26).
const reactShellRoutes = [
  '/careers/:path+',
  '/fr/carrieres/:path+',
  '/sign/:path+',
  '/fr/sign/:path+',
  '/demo',
  '/demo/:path+',
  '/fr/demo',
  '/fr/demo/:path+',
  '/workspace/auth/confirm',
];

/// The React build's own files, at the root where its pages ask for them.
const reactFiles = [
  '/assets/:path*',
  '/brand/:path*',
  '/bootstrap-auth.js',
  '/bootstrap-theme.js',
  '/site.webmanifest',
  '/support@dutiva.ca',
  '/fr/support@dutiva.ca',
];

late bool testHosts;

String host(String name) => '$name.dutiva.ca';

/// A rule only for [name]'s host.
Map<String, Object> onHost(String name) => testHosts
    ? {
        'has': [
          {'type': 'header', 'key': 'x-dutiva-host', 'value': host(name)},
        ],
      }
    : {
        'has': [
          {'type': 'host', 'value': host(name)},
        ],
      };

/// A rule for dutiva.ca (and preview addresses): any host but the apps',
/// the proxied ones and the model store's.
List<Map<String, String>> notOnAppHosts() {
  final names = [...apps.keys, ...hosted, modelHost].join('|');
  return [
    {'type': 'host', 'value': '^(?:$names)\\.dutiva\\.ca\$'},
    if (testHosts) {'type': 'header', 'key': 'x-dutiva-host'},
  ];
}

Map<String, Object> onSite([Map<String, Object> rule = const {}]) => {
  ...rule,
  'missing': [...?(rule['missing'] as List?), ...notOnAppHosts()],
};

/// A browser asks for a service worker's script with this header; the
/// retired workers' scripts must answer, never redirect.
const serviceWorkerScript = {'type': 'header', 'key': 'service-worker', 'value': 'script'};

List<Map<String, String>> hdrs(Map<String, String> m) => [
  for (final e in m.entries) {'key': e.key, 'value': e.value},
];

/// The headers HR's web app has had at dutiva.ca/app, for any app.
Map<String, String> appHeaders(String app, {required bool page}) {
  final supabaseHost = supabaseHosts[app];
  final supabase = supabaseHost == null ? '' : ' https://$supabaseHost wss://$supabaseHost';
  // A file the person picks is read through its `blob:` address
  // (file_selector in the browser): HR's attachments, Careers' résumé,
  // Library's files. Library also plays and shows decrypted copies from
  // `blob:` addresses (ADR-0028, decision 6). A `blob:` address is made
  // by the page itself, so neither opens anything to another site.
  final readsFiles = const {'hr', 'careers', 'library'}.contains(app) ? ' blob:' : '';
  final plays = app == 'library' ? "media-src 'self' blob:; " : '';
  // The shared model store's frame (ADR-0030); Library's own `blob:`
  // frames come along (ADR-0028, decision 6).
  final frames = "frame-src https://$modelHost.dutiva.ca${app == 'library' ? ' blob:' : ''}; ";
  final models = modelApps.contains(app) ? ' $modelHosts' : '';
  // Library's `own` storage is the person's chosen HTTPS server, so no
  // fixed host list can name it (ADR-0028, decision 14). Script sources
  // stay first-party; this widens only where the already encrypted sealed
  // objects may be sent or fetched.
  final ownStorage = app == 'library' ? ' https:' : '';
  final eval = coreApps.contains(app) ? " 'unsafe-eval'" : '';
  return {
    'Content-Security-Policy':
        "default-src 'self'; base-uri 'self'; object-src 'none'; frame-ancestors 'none'; "
        // 'unsafe-eval' only where the core runs in the page ([coreApps]):
        // its browser glue needs it (checked 2026-11-26: without it the
        // vault never opens). A model worker under web/mind/ gets its own policy
        // ([workerHeaders]).
        "form-action 'self'; script-src 'self' 'wasm-unsafe-eval'$eval; "
        "worker-src 'self' blob:; manifest-src 'self'; style-src 'self' 'unsafe-inline'; "
        "font-src 'self' data:; img-src 'self' data: blob:; $frames$plays"
        "connect-src 'self'$readsFiles$supabase$models$ownStorage; upgrade-insecure-requests",
    'Cross-Origin-Opener-Policy': 'same-origin',
    'Cross-Origin-Embedder-Policy': 'require-corp',
    'Cross-Origin-Resource-Policy': 'same-origin',
    'Permissions-Policy':
        'accelerometer=(), autoplay=(), camera=(), display-capture=(), encrypted-media=(), '
        'fullscreen=(), geolocation=(), gyroscope=(), magnetometer=(), microphone=(), midi=(), '
        'payment=(), picture-in-picture=(), publickey-credentials-get=(self), '
        'publickey-credentials-create=(self), screen-wake-lock=(), sync-xhr=(self), usb=(), '
        'xr-spatial-tracking=(), browsing-topics=(), interest-cohort=()',
    'X-Frame-Options': 'DENY',
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'strict-origin-when-cross-origin',
    'Strict-Transport-Security': 'max-age=63072000; includeSubDomains',
    'Origin-Agent-Cluster': '?1',
    'X-Permitted-Cross-Domain-Policies': 'none',
    'X-DNS-Prefetch-Control': 'off',
    'X-Robots-Tag': 'noindex, nofollow',
    'Cache-Control': page ? 'no-store' : 'public, max-age=0, must-revalidate',
  };
}

/// The policy of an on-device model's worker (web/mind/, installed by
/// tool/fetch_web_gemma.sh): a dedicated worker runs under the policy its
/// own script is served with, not the page's. LiteRT-LM's Emscripten
/// runtime may build functions at run time, so 'unsafe-eval' lives here,
/// where only the vendored runtime and the model's bytes run, and the
/// page keeps none.
Map<String, String> workerHeaders() => {
  'Content-Security-Policy':
      "default-src 'none'; script-src 'self' 'wasm-unsafe-eval' 'unsafe-eval'; "
      "connect-src 'self' $modelHosts",
};

/// The model store's policy (ADR-0030): no page behaviour, no fetch out
/// (the files arrive from the apps themselves), and only dutiva.ca may
/// frame it. `same-site` and the frame's own `require-corp` answer the
/// apps' isolated embedding requirements.
Map<String, String> modelHeaders({required bool page}) {
  return {
    'Content-Security-Policy':
        "default-src 'none'; base-uri 'none'; form-action 'none'; "
        "script-src 'self'; style-src 'self' 'unsafe-inline'; "
        "frame-ancestors 'self' https://*.dutiva.ca https://dutiva.ca",
    'Cross-Origin-Resource-Policy': 'same-site',
    // A COEP-isolated app may embed this cross-origin frame only when the
    // frame's own response is isolated too; CORP alone is not enough.
    'Cross-Origin-Embedder-Policy': 'require-corp',
    'X-Content-Type-Options': 'nosniff',
    'Referrer-Policy': 'strict-origin-when-cross-origin',
    'Strict-Transport-Security': 'max-age=63072000; includeSubDomains',
    'Origin-Agent-Cluster': '?1',
    'X-Robots-Tag': 'noindex, nofollow',
    'Cache-Control': page ? 'no-store' : 'public, max-age=0, must-revalidate',
  };
}

Never fail(String why) {
  stderr.writeln('vercel.dart: $why');
  exit(1);
}

Object? readJson(String path) {
  final f = File(path);
  return f.existsSync() ? jsonDecode(f.readAsStringSync()) : null;
}

final bracketedIpv6Source = RegExp(r'(?:^|\s)[a-z][a-z0-9+.-]*://\[', caseSensitive: false);

/// CSP's host-source grammar cannot express an IPv6 literal; browsers
/// ignore that one source. Keep a copied hosted policy from carrying one
/// as if it were a working loopback grant.
void rejectInvalidCspSources(String app, List<Map<String, dynamic>> rules) {
  for (final rule in rules) {
    for (final header in (rule['headers'] as List).cast<Map<String, dynamic>>()) {
      if (header['key'] == 'Content-Security-Policy' &&
          bracketedIpv6Source.hasMatch(header['value'] as String? ?? '')) {
        fail(
          "$app's Content-Security-Policy uses a bracketed IPv6 source, which CSP cannot express",
        );
      }
    }
  }
}

/// Every app page may frame the shared model store (ADR-0030). The exact
/// and wildcard `/app` rules are page policies; `/app/mind/` is a worker
/// policy and deliberately is not matched here.
void validateModelFramePolicies(List<String> appNames, List<Map<String, Object>> rules) {
  const pageSources = {'/app', '/app/(.*)', '/app(.*)'};
  final needed = 'frame-src https://$modelHost.dutiva.ca';
  for (final app in appNames) {
    var policies = 0;
    for (final rule in rules) {
      final conditions = (rule['has'] as List?) ?? const [];
      final onThisHost = conditions.any((c) => c is Map && c['value'] == host(app));
      if (!onThisHost || !pageSources.contains(rule['source'])) continue;
      for (final header in (rule['headers'] as List?) ?? const []) {
        if (header is! Map || header['key'] != 'Content-Security-Policy') continue;
        policies += 1;
        if ((header['value'] as String?)?.contains(needed) != true) {
          fail("$app's /app Content-Security-Policy cannot frame the shared model store");
        }
      }
    }
    if (policies == 0) fail("$app has no /app Content-Security-Policy");
  }
}

/// The model store's own frame must be embeddable by the isolated app
/// pages: frame ancestors permit the product hosts, CORP marks it
/// same-site, and COEP isolates the frame itself.
void validateModelStorePolicy(List<Map<String, Object>> rules) {
  var policies = 0;
  for (final rule in rules) {
    final conditions = (rule['has'] as List?) ?? const [];
    final onStore = conditions.any((c) => c is Map && c['value'] == host(modelHost));
    if (!onStore || !const {'/', '/(.*)'}.contains(rule['source'])) continue;
    final byKey = <Object?, Object?>{
      for (final header in (rule['headers'] as List?) ?? const [])
        if (header is Map) header['key']: header['value'],
    };
    final csp = byKey['Content-Security-Policy'] as String? ?? '';
    policies += 1;
    if (!csp.contains('frame-ancestors') || !csp.contains('https://*.dutiva.ca')) {
      fail("the model store policy does not allow Dutiva's app frames");
    }
    if (byKey['Cross-Origin-Resource-Policy'] != 'same-site') {
      fail('the model store policy is not same-site embeddable');
    }
    if (byKey['Cross-Origin-Embedder-Policy'] != 'require-corp') {
      fail('the model store frame is not isolated for embedding apps');
    }
  }
  if (policies < 2) fail('the model store does not have both page and file policies');
}

void main(List<String> args) {
  String? opt(String name) {
    final i = args.indexOf('--$name');
    return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
  }

  final site = opt('site') ?? fail('--site <dir> is required');
  final out = opt('out') ?? fail('--out <file> is required');
  final react = opt('react');
  final asked = (opt('apps') ?? '').split(',').where((a) => a.isNotEmpty).toList();
  for (final a in asked) {
    if (!apps.containsKey(a) && !hosted.contains(a)) {
      fail('unknown app $a (${[...apps.keys, ...hosted].join(', ')})');
    }
  }
  // The apps on a subdomain of their own at /app, and the hosted ones.
  final present = asked.where(apps.containsKey).toList();
  final hostedPresent = asked.where(hosted.contains).toList();
  final hostedHeaders = {
    for (final a in hostedPresent)
      a:
          ((readJson('deploy/hosted/$a.json') as Map<String, dynamic>? ??
                      fail('no deploy/hosted/$a.json'))['headers']
                  as List)
              .cast<Map<String, dynamic>>(),
  };
  for (final entry in hostedHeaders.entries) {
    rejectInvalidCspSources(entry.key, entry.value);
  }
  testHosts = args.contains('--test-hosts');

  final siteConfig =
      readJson('$site/vercel.json') as Map<String, dynamic>? ?? fail('no $site/vercel.json');
  final siteRedirects = switch (readJson('$site/redirects.json')) {
    null => const <dynamic>[],
    final List<dynamic> l => l,
    final Map<String, dynamic> m => m['redirects'] as List<dynamic>? ?? const [],
    _ => fail('$site/redirects.json is neither a list nor {"redirects": [...]}'),
  };

  // The React site's policy: its `/(.*)` rule, minus what only a shared
  // origin needed.
  List<dynamic> reactHeaders = const [];
  if (react != null) {
    final cfg =
        readJson('$react/vercel.json') as Map<String, dynamic>? ?? fail('no $react/vercel.json');
    final all = (cfg['headers'] as List).cast<Map<String, dynamic>>();
    final base = all.firstWhere(
      (h) => h['source'] == '/(.*)' && h['has'] == null,
      orElse: () => fail('$react/vercel.json has no /(.*) header rule'),
    );
    reactHeaders = (base['headers'] as List)
        .where((h) => h['key'] != 'Access-Control-Allow-Origin')
        .toList();
    if (!reactHeaders.any((h) => h['key'] == 'Content-Security-Policy')) {
      fail('$react/vercel.json gives no Content-Security-Policy');
    }
  }

  final redirects = <Map<String, Object>>[
    // Each app's host: everything but /app goes to the product's page.
    // Careers' app-link files must not redirect before middleware can serve
    // them from the Flutter build.
    for (final a in present)
      {
        'source': a == 'careers'
            ? '/:path((?!app(?:/|\$)|\\.well-known(?:/|\$)).*)'
            : '/:path((?!app(?:/|\$)).*)',
        ...onHost(a),
        'destination': apps[a]!,
        'permanent': false,
      },
    // The old addresses, keeping the path (a board's Apply link names the
    // posting). A retired worker's script is answered, not redirected.
    for (final (from, to) in [
      ('/app', 'https://hr.dutiva.ca/app'),
      ('/careers/portal', 'https://careers.dutiva.ca/app'),
    ]) ...[
      onSite({
        'source': from,
        'destination': to,
        'permanent': true,
        'missing': [serviceWorkerScript],
      }),
      onSite({
        'source': '$from/:path+',
        'destination': '$to/:path+',
        'permanent': true,
        'missing': [serviceWorkerScript],
      }),
    ],
    onSite({'source': '/workspace', 'destination': 'https://hr.dutiva.ca/app', 'permanent': true}),
    onSite({
      'source': '/workspace/:path((?!auth/confirm\$).*)',
      'destination': 'https://hr.dutiva.ca/app',
      'permanent': true,
    }),
    for (final r in siteRedirects.cast<Map<String, dynamic>>())
      onSite({
        ...r.cast<String, Object>(),
        'missing': [...?(r['missing'] as List?)?.cast<Object>(), serviceWorkerScript],
      }),
  ];

  final headers = <Map<String, Object>>[
    // dutiva.ca: the site's policy everywhere, then the React routes'.
    for (final h in (siteConfig['headers'] as List? ?? const []).cast<Map<String, dynamic>>())
      onSite(h.cast<String, Object>()),
    if (react != null) ...[
      for (final s in [...reactShellRoutes, ...reactFiles])
        onSite({'source': s, 'headers': reactHeaders}),
      for (final s in [
        '/sign/:path*',
        '/fr/sign/:path*',
        '/workspace/:path*',
        '/support@dutiva.ca',
        '/fr/support@dutiva.ca',
      ])
        onSite({
          'source': s,
          'headers': hdrs({'X-Robots-Tag': 'noindex, nofollow'}),
        }),
      onSite({
        'source': '/assets/:path*',
        'headers': hdrs({'Cache-Control': 'public, max-age=31536000, immutable'}),
      }),
      onSite({
        'source': '/brand/:path*',
        'headers': hdrs({'Cache-Control': 'public, max-age=86400, must-revalidate'}),
      }),
    ],
    // The retired workers: always asked of the server.
    for (final s in ['/sw.js', '/app/sw.js', '/careers/portal/sw.js'])
      onSite({
        'source': s,
        'headers': hdrs({'Cache-Control': 'no-store', 'X-Robots-Tag': 'noindex, nofollow'}),
      }),
    // A preview address is never indexed.
    {
      'source': '/(.*)',
      'has': [
        {'type': 'host', 'value': '(?<host>.*\\.vercel\\.app)'},
      ],
      'headers': hdrs({'X-Robots-Tag': 'noindex, nofollow'}),
    },
    // Each app's host.
    for (final a in present) ...[
      {'source': '/app', ...onHost(a), 'headers': hdrs(appHeaders(a, page: true))},
      {'source': '/app/(.*)', ...onHost(a), 'headers': hdrs(appHeaders(a, page: false))},
      if (modelApps.contains(a))
        {'source': '/app/mind/(.*)', ...onHost(a), 'headers': hdrs(workerHeaders())},
      if (a == 'careers')
        {
          'source': '/.well-known/:path*',
          ...onHost(a),
          'headers': hdrs({
            'Content-Type': 'application/json',
            'Cache-Control': 'public, max-age=3600',
          }),
        },
      {
        'source': '/app/:path((?!.*\\.[A-Za-z0-9]+\$).*)',
        ...onHost(a),
        'headers': hdrs({'Cache-Control': 'no-store'}),
      },
    ],
    // The hosted apps: each host's own rules, in its old project's order.
    for (final a in hostedPresent)
      for (final h in hostedHeaders[a]!) {...h.cast<String, Object>(), ...onHost(a)},
    // Every app's offline worker may take the page itself (`/app`) as its
    // scope, not only its folder (`/app/`): the site drops trailing
    // slashes, so the page is `/app` (boot.js).
    for (final a in [...present, ...hostedPresent])
      {
        'source': '/app/sw.js',
        ...onHost(a),
        'headers': hdrs({'Service-Worker-Allowed': '/app'}),
      },
    // The model store's host (the page's rule last: it wins on "/").
    {'source': '/(.*)', ...onHost(modelHost), 'headers': hdrs(modelHeaders(page: false))},
    {'source': '/', ...onHost(modelHost), 'headers': hdrs(modelHeaders(page: true))},
  ];
  validateModelFramePolicies([...present, ...hostedPresent], headers);
  validateModelStorePolicy(headers);

  final rewrites = <Map<String, Object>>[
    // The model store's host: its files under the private prefix.
    {'source': '/', ...onHost(modelHost), 'destination': '/_models/index.html'},
    {'source': '/:path+', ...onHost(modelHost), 'destination': '/_models/:path+'},
    // Each app's host: a file of its build, else its page.
    for (final a in present) ...[
      {'source': '/app', ...onHost(a), 'destination': '/_$a'},
      {'source': '/app/:file(.*\\.[A-Za-z0-9]+)', ...onHost(a), 'destination': '/_$a/:file'},
      {'source': '/app/:path*', ...onHost(a), 'destination': '/_$a'},
    ],
    // The retired workers, at the addresses the old ones were registered.
    for (final s in ['/app/sw.js', '/careers/portal/sw.js'])
      onSite({
        'source': s,
        'has': [serviceWorkerScript],
        'destination': '/sw.js',
      }),
    if (react != null) ...[
      onSite({'source': '/support@dutiva.ca', 'destination': '/contact'}),
      onSite({'source': '/fr/support@dutiva.ca', 'destination': '/fr/contact'}),
      for (final s in reactShellRoutes) onSite({'source': s, 'destination': '/_web'}),
    ],
  ];

  final config = {
    r'$schema': 'https://openapi.vercel.sh/vercel.json',
    // Nothing is built on Vercel: the output is assembled before upload.
    'framework': null,
    'installCommand': '',
    'buildCommand': '',
    'outputDirectory': 'public',
    'cleanUrls': siteConfig['cleanUrls'] ?? true,
    'trailingSlash': siteConfig['trailingSlash'] ?? false,
    'redirects': redirects,
    'headers': headers,
    'rewrites': rewrites,
    if (hostedPresent.contains('invest')) 'crons': [investSweep],
  };
  for (final k in [redirects, rewrites]) {
    if (k.length > 2048) fail('more than 2048 rules');
  }
  File(out).writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(config)}\n');
  stdout.writeln(
    'vercel.dart: ${redirects.length} redirects, ${headers.length} header rules, '
    '${rewrites.length} rewrites (apps: ${asked.isEmpty ? 'none' : asked.join(', ')}'
    '${react == null ? '' : ', React routes'}${testHosts ? ', TEST HOSTS' : ''}) -> $out',
  );
}
