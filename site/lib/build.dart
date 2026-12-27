// Builds the whole site in memory: every page in both languages, the assets
// under content-hashed names, the 404 page, the sitemap and robots.txt.
// tool/build.dart writes it to public/; the tests read it from here.

import 'dart:convert';
import 'dart:io';

import 'hr_pages.dart';
import 'icons.dart';
import 'pages/about.dart';
import 'pages/assistants.dart';
import 'pages/changes.dart';
import 'pages/bands.dart';
import 'pages/coming.dart';
import 'pages/economie.dart';
import 'pages/intelligence.dart';
import 'pages/sides.dart';
import 'pages/home.dart';
import 'pages/hr.dart';
import 'pages/invest.dart';
import 'pages/library.dart';
import 'pages/pricing.dart';
import 'pages/security.dart';
import 'pages/support.dart';
import 'pages/wellness.dart';
import 'products.dart';
import 'pricing.dart' show ladders;
import 'site.dart';

/// The site's pages, home first, then HR's carried pages (hr_pages.dart).
List<Page> pages(Map<String, String> assets, {String root = '.'}) => [
  homePage(assets),
  youPage,
  organizationsPage,
  aboutPage,
  assistantsPage,
  changesPage,
  hrPage,
  investPage,
  wellnessPage,
  economiePage,
  intelligencePage,
  pressPage,
  opsPage,
  sentinelPage,
  libraryPage,
  privacyPage,
  securityPage,
  contactPage,
  helpHubPage,
  statusPage,
  jurisdictionPage,
  careersPage,
  plansPage,
  for (final ladder in ladders) productPricingPage(ladder),
  for (final p in hrPages(root: root)) p.page,
];

/// The footer: the company's, not any one app's. Every app by its short
/// name under its side, the company's own pages, and where each app's
/// privacy and policies live. What belongs to one app (HR's help, guides
/// and status; Invest's terms; a testing build's note) is in that app's
/// band above the footer, on its pages (pages/bands.dart).
List<FooterGroup> get footerGroups => [
  for (final side in Side.values)
    FooterGroup(side.label, [
      for (final p in listedFor(side))
        if (side == Side.you || !p.offeredByOrganizations)
          NavLink(footerName(p), p.path, mark: p.mark),
    ]),
  ..._companyGroups,
];

/// A product's name in the footer, without the company's name its column
/// already carries: "Personnel", "Santé", "Archive".
Msg footerName(Product p) {
  String short(String n) => n.replaceFirst(RegExp(r'^Dutiva '), '').replaceFirst(' Dutiva', '');
  return Msg(short(p.name.en), short(p.name.fr));
}

final _companyGroups = [
  FooterGroup(Chrome.company, [
    NavLink(Msg('About', 'À propos'), Msg('/about', '/fr/a-propos'), icon: footerIcons.about),
    NavLink(
      Msg('The assistants', 'Les assistants'),
      Msg('/assistants', '/fr/assistants'),
      icon: footerIcons.assistants,
    ),
    NavLink(
      Msg('Plans and pricing', 'Forfaits et tarifs'),
      plansPath,
      icon: footerIcons.pricing,
    ), // [FR self-authored]
    NavLink(
      Msg('What’s new', 'Nouveautés'),
      Msg('/whats-new', '/fr/nouveautes'),
      icon: footerIcons.whatsNew,
    ),
    NavLink(Chrome.security, Chrome.securityPath, icon: footerIcons.security),
    NavLink(Msg('Contact', 'Contact'), Msg('/contact', '/fr/contact'), icon: footerIcons.contact),
  ]),
  // Each app keeps its own policies (ADR-0002: one account per product);
  // the testing builds keep nothing, so have none yet.
  FooterGroup(Msg('Privacy and policies', 'Confidentialité et politiques'), [
    // [FR self-authored]
    NavLink(
      Msg('Personnel policies', 'Politiques de Personnel'),
      Msg('/legal', '/fr/juridique'),
      mark: 'marks/dutiva.webp',
    ),
    NavLink(
      Msg('Investissement privacy', 'Confidentialité, Investissement'),
      Msg(
        'https://invest.dutiva.ca/legal/privacy',
        'https://invest.dutiva.ca/legal/privacy?lang=fr',
      ),
      mark: 'marks/invest.webp',
    ),
    NavLink(
      Msg('Santé privacy', 'Confidentialité, Santé'),
      Msg('https://wellness.dutiva.ca/privacy', 'https://wellness.dutiva.ca/fr/confidentialite'),
      mark: 'marks/wellness.webp',
    ),
    NavLink(
      Msg('This site’s privacy', 'Confidentialité du site'),
      Chrome.privacyPath,
      icon: footerIcons.privacy,
    ),
  ]),
];

/// The asset files, from assets/, published under /assets/ with a content
/// hash in the name so they can be cached forever.
const assetSources = [
  'fonts/Lora.woff2',
  'fonts/Manrope-400.woff',
  'fonts/Manrope-700.woff',
  'marks/dutiva.webp',
  'marks/invest.webp',
  'marks/wellness.webp',
  'marks/economie.webp',
  'marks/intelligence.webp',
  'marks/sentinel.webp',
  'marks/library.webp',
  'marks/careers.webp',
  'marks/ops.webp',
  'marks/press.webp',
  'favicon.png',
  'apple-touch-icon.png',
  'assistants/ellis.webp',
  'assistants/claire.webp',
  'assistants/mira.webp',
  'assistants/tally.webp',
  'assistants/paige.webp',
  'assistants/helm.webp',
  'assistants/vigil.webp',
  'theme.js',
  'social.png',
];

/// The stylesheet as served, on one line: its comments, indentation and
/// line breaks dropped, a declaration's colon and a block's brace without their space
/// (the sources keep them all for reading). Nothing else is touched: no
/// value in the sources holds ": " or " {".
String minifyCss(String css) {
  final lines = css
      .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '')
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .map((l) => l.replaceAll(': ', ':').replaceAll(' {', '{'));
  // One line: a break goes only where nothing may run together (after ; {
  // } , or an opening parenthesis); anywhere else it becomes a space.
  final out = StringBuffer();
  for (final l in lines) {
    if (out.isNotEmpty) {
      final prev = out.toString()[out.length - 1];
      if (!';{},('.contains(prev)) out.write(' ');
    }
    out.write(l);
  }
  return '${out.toString().replaceAll(';}', '}')}\n';
}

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
              .replaceAll('__LORA__', assets['fonts/Lora.woff2']!)
              .replaceAll('__MANROPE_400__', assets['fonts/Manrope-400.woff']!)
              .replaceAll('__MANROPE_700__', assets['fonts/Manrope-700.woff']!),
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
        band: (app, l) => app == null ? '' : '${appBand(app, l)}\n',
      ).replaceAllMapped(_assetRef, (m) => assets[m[1]]!);
      out[fileFor(page.path.of(l))] = utf8.encode(html);
    }
  }

  out['404.html'] = utf8.encode(_notFound(assets));
  out['sitemap.xml'] = utf8.encode(_sitemap(all));
  out['.well-known/security.txt'] = utf8.encode(securityTxt);
  out['llms.txt'] = utf8.encode(llmsTxt(all));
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
<title>Page not found · Page introuvable | Dutiva</title>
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

/// /llms.txt (llmstxt.org): a short plain guide to the site for AI assistants
/// and other readers that prefer Markdown. Built from the products and pages,
/// so it never drifts from the site.
String llmsTxt(List<Page> all) {
  final out = StringBuffer()
    ..writeln('# Dutiva')
    ..writeln()
    ..writeln(
      '> Dutiva Canada Inc. (Ottawa) makes bilingual apps, in English and French, for '
      'Canadian organizations and for people. Every page has a French version under /fr.',
    )
    ..writeln()
    ..writeln(
      'Each product is listed by its English name, then its French one. Each app has '
      'its own account and its own privacy notice.',
    )
    ..writeln();
  for (final side in Side.values) {
    out
      ..writeln('## ${side.label.en}')
      ..writeln();
    for (final p in listedFor(side)) {
      if (side == Side.organizations && p.offeredByOrganizations) continue;
      out.writeln('- [${p.name.en} (${p.name.fr})]($origin${p.path.en}): ${p.oneLine.en}');
    }
    out.writeln();
  }
  out
    ..writeln('## Company')
    ..writeln();
  for (final g in _companyGroups) {
    for (final link in g.links) {
      final to = link.path.en.startsWith('http') ? link.path.en : '$origin${link.path.en}';
      out.writeln('- [${g.title.en}: ${link.label.en}]($to)');
    }
  }
  out
    ..writeln('- [Help with every app]($origin${Chrome.helpPath.en})')
    ..writeln()
    ..writeln('## Optional')
    ..writeln()
    ..writeln('- [Sitemap, every page in both languages]($origin/sitemap.xml)');
  return out.toString();
}
