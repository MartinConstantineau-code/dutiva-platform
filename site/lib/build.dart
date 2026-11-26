// Builds the whole site in memory: every page in both languages, the assets
// under content-hashed names, the 404 page, the sitemap and robots.txt.
// tool/build.dart writes it to public/; the tests read it from here.

import 'dart:convert';
import 'dart:io';

import 'hr_pages.dart';
import 'pages/coming.dart';
import 'pages/sides.dart';
import 'pages/home.dart';
import 'pages/hr.dart';
import 'pages/invest.dart';
import 'pages/pricing.dart';
import 'pages/security.dart';
import 'pages/support.dart';
import 'pages/wellness.dart';
import 'products.dart';
import 'site.dart';

/// The site's pages, home first, then HR's carried pages (hr_pages.dart).
List<Page> pages(Map<String, String> assets, {String root = '.'}) => [
  homePage(assets),
  youPage,
  organizationsPage,
  hrPage,
  investPage,
  wellnessPage,
  pressPage,
  opsPage,
  sentinelPage,
  privacyPage,
  securityPage,
  contactPage,
  statusPage,
  jurisdictionPage,
  careersPage,
  plansPage,
  pricingPage,
  for (final p in hrPages(root: root)) p.page,
];

/// The footer's columns: each side's apps, then HR's resources, the
/// company and the legal hub (HR's footer words, src/i18n/messages/landing/).
List<FooterGroup> get footerGroups => [
  for (final side in Side.values)
    FooterGroup(side.label, [
      for (final p in listedFor(side))
        if (side == Side.you || !p.offeredByOrganizations) NavLink(navLabel(p), p.path),
    ]),
  ..._companyGroups,
];

const _companyGroups = [
  FooterGroup(Msg('HR resources', 'Ressources RH'), [
    // [FR self-authored]
    NavLink(Msg('Pricing', 'Tarifs'), pricingPath),
    NavLink(Msg('Templates', 'Modèles'), Msg('/templates', '/fr/modeles')), // [FR self-authored]
    NavLink(Msg('Guides', 'Guides'), Msg('/guides', '/fr/guides')),
    NavLink(Msg('Blog', 'Blogue'), Msg('/blog', '/fr/blogue')),
    NavLink(
      Msg('Jurisdiction check', 'Vérification de la juridiction'),
      Msg('/tools/jurisdiction-check', '/fr/outils/verification-juridiction'),
    ),
    NavLink(
      Msg('Dutiva vs Citation Canada', 'Dutiva face à Citation Canada'),
      Msg('/vs/hrdownloads', '/fr/vs/hrdownloads'),
    ),
    NavLink(
      Msg('Dutiva vs SixFifty', 'Dutiva face à SixFifty'),
      Msg('/vs/sixfifty', '/fr/vs/sixfifty'),
    ),
  ]),
  FooterGroup(Msg('Help and company', 'Aide et entreprise'), mail: true, [
    // [FR self-authored]
    NavLink(Msg('Help Centre', 'Centre d’aide'), Msg('/help', '/fr/aide')),
    NavLink(Msg('FAQ', 'FAQ'), Msg('/faq', '/fr/faq')),
    NavLink(Msg('Contact', 'Contact'), Msg('/contact', '/fr/contact')),
    NavLink(Msg('Service status', 'État des services'), Msg('/status', '/fr/etat')),
    NavLink(
      Msg('Changelog', 'Journal des modifications'),
      Msg('/changelog', '/fr/journal-des-modifications'),
    ),
    NavLink(
      Msg('Known limitations', 'Limites connues'),
      Msg('/known-limitations', '/fr/limites-connues'),
    ),
    NavLink(
      Msg('Plans for every app', 'Forfaits de chaque application'),
      plansPath,
    ), // [FR self-authored]
    NavLink(Chrome.security, Chrome.securityPath),
    NavLink(Msg('About Us', 'À propos'), Msg('/about', '/fr/a-propos')),
  ]),
  FooterGroup(Msg('Legal', 'Mentions légales'), [
    NavLink(
      Msg('Privacy Policy', 'Politique de confidentialité'),
      Msg('/legal/privacy', '/fr/juridique/politique-de-confidentialite'),
    ),
    NavLink(
      Msg('Terms of Service', 'Conditions d’utilisation'),
      Msg('/legal/terms', '/fr/juridique/conditions-utilisation'),
    ),
    NavLink(
      Msg('Cookie Policy', 'Politique de témoins'),
      Msg('/legal/cookies', '/fr/juridique/politique-de-temoins'),
    ),
    NavLink(
      Msg('Disclaimer', 'Avis de non-responsabilité'),
      Msg('/legal/disclaimer', '/fr/juridique/avis-juridique'),
    ),
    NavLink(
      Msg('Accessibility', 'Accessibilité'),
      Msg('/legal/accessibility', '/fr/juridique/declaration-accessibilite'),
    ),
    NavLink(Msg('View all policies', 'Voir toutes les politiques'), Msg('/legal', '/fr/juridique')),
  ]),
];

/// The asset files, from assets/, published under /assets/ with a content
/// hash in the name so they can be cached forever.
const assetSources = [
  'fonts/Lora.woff2',
  'marks/dutiva.webp',
  'marks/invest.webp',
  'marks/wellness.webp',
  'marks/sentinel.webp',
  'marks/library.webp',
  'marks/careers.webp',
  'marks/ops.webp',
  'marks/press.webp',
  'favicon.png',
  'apple-touch-icon.png',
  'people/martin-constantineau.jpg',
  'theme.js',
];

/// The stylesheet as served: comments, indentation and blank lines
/// dropped, one declaration a line, so it stays inside the size budget
/// (site_test.dart) while the source keeps its notes.
String minifyCss(String css) =>
    '${css.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '').split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).join('\n')}\n';

/// 64-bit FNV-1a, as 16 hex digits: enough to bust a cache, no dependency.
String contentHash(List<int> bytes) {
  var h = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final b in bytes) {
    h = ((h ^ BigInt.from(b)) * prime) & mask;
  }
  return h.toRadixString(16).padLeft(16, '0').substring(0, 10);
}

String _hashed(String name, List<int> bytes) {
  final dot = name.lastIndexOf('.');
  return '/assets/${name.substring(0, dot)}.${contentHash(bytes)}${name.substring(dot)}';
}

/// The file a page path is written to: `/` → index.html, `/fr` →
/// fr/index.html, `/hr` → hr.html (served at /hr, Vercel's clean URLs).
String fileFor(String path) {
  if (path == '/') return 'index.html';
  if (path == '/fr') return 'fr/index.html';
  return '${path.substring(1)}.html';
}

/// The built site: a published file path (relative to public/) → its bytes.
Map<String, List<int>> buildSite({String root = '.'}) {
  final out = <String, List<int>>{};
  final assets = <String, String>{};

  for (final name in assetSources) {
    final bytes = File('$root/assets/$name').readAsBytesSync();
    final published = _hashed(name, bytes);
    assets[name] = published;
    out[published.substring(1)] = bytes;
  }

  final css = utf8.encode(
    minifyCss(
      File('$root/assets/tokens.css').readAsStringSync() +
          File('$root/assets/site.css')
              .readAsStringSync()
              .replaceAll('__LORA__', assets['fonts/Lora.woff2']!),
    ),
  );
  assets['site.css'] = _hashed('site.css', css);
  out[assets['site.css']!.substring(1)] = css;

  final all = pages(assets, root: root);
  for (final page in all) {
    for (final l in Lang.values) {
      final html = renderPage(
        page,
        l,
        footer: footerGroups,
        assets: assets,
      ).replaceAllMapped(_assetRef, (m) => assets[m[1]]!);
      out[fileFor(page.path.of(l))] = utf8.encode(html);
    }
  }

  out['404.html'] = utf8.encode(_notFound(assets));
  out['sitemap.xml'] = utf8.encode(_sitemap(all));
  out['.well-known/security.txt'] = utf8.encode(securityTxt);
  out['robots.txt'] = utf8.encode('User-agent: *\nAllow: /\n\nSitemap: $origin/sitemap.xml\n');
  return out;
}

/// Where to report a security problem (RFC 9116), served at
/// /.well-known/security.txt. `Expires` is at most a year ahead: renew it
/// before then (site_test.dart fails a month before it lapses).
const securityTxt =
    '''Contact: mailto:security@dutiva.ca
Expires: 2027-11-26T00:00:00.000Z
Preferred-Languages: en, fr
Canonical: $origin/.well-known/security.txt
Policy: $origin/security
''';

/// `{asset:people/x.jpg}` in a carried page: an asset's published path.
final _assetRef = RegExp(r'\{asset:([^}]+)\}');

String _sitemap(List<Page> all) {
  final urls = StringBuffer();
  for (final page in all) {
    for (final l in Lang.values) {
      urls.writeln('<url><loc>$origin${page.path.of(l)}</loc>');
      for (final x in Lang.values) {
        urls.writeln(
          '<xhtml:link rel="alternate" hreflang="${x.htmlLang}" href="$origin${page.path.of(x)}"/>',
        );
      }
      urls.writeln('</url>');
    }
  }
  return '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" '
      'xmlns:xhtml="http://www.w3.org/1999/xhtml">\n$urls</urlset>\n';
}

/// One page in both languages: a 404 cannot know which the visitor reads.
String _notFound(Map<String, String> assets) =>
    '''<!doctype html>
<html lang="en-CA">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Page not found — Dutiva</title>
<meta name="robots" content="noindex">
<link rel="icon" href="${assets['favicon.png']}" type="image/png">
<link rel="stylesheet" href="${assets['site.css']}">
<script src="${assets['theme.js']}"></script>
</head>
<body>
<main id="main" class="not-found">
<section class="hero"><div class="wrap">
<img class="hero-mark" src="${assets['marks/dutiva.webp']}" alt="" width="64" height="64">
<h1>Page not found</h1>
<p class="lead">This page doesn’t exist. Try the home page.</p>
<div class="actions"><a class="btn primary" href="/">Dutiva home</a></div>
<div class="other-lang" lang="fr-CA">
<h2>Page introuvable</h2>
<p class="lead">Cette page n’existe pas. Essayez la page d’accueil.</p>
<div class="actions"><a class="btn" href="/fr">Accueil Dutiva</a></div>
</div>
</div></section>
</main>
</body>
</html>
''';
