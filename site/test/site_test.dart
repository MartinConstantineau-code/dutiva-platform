// The site's guards: every page in both languages with its search tags,
// every link going somewhere real, money never a bare `$`, no emoji, the
// size budget, public/ matching the sources, and each product page holding
// to its fact sheet: the lines it must carry and the words it must not use.

import 'dart:convert';
import 'dart:io';

import 'package:dutiva_website/build.dart';
import 'package:dutiva_website/hr_pages.dart';
import 'package:dutiva_website/money.dart';
import 'package:dutiva_website/pages/coming.dart';
import 'package:dutiva_website/pages/hr.dart';
import 'package:dutiva_website/pages/invest.dart';
import 'package:dutiva_website/pages/wellness.dart';
import 'package:dutiva_website/products.dart';
import 'package:dutiva_website/site.dart';
import 'package:test/test.dart';

final site = buildSite();
final html = {
  for (final e in site.entries)
    if (e.key.endsWith('.html')) e.key: utf8.decode(e.value),
};

/// Every page path in both languages, with its built file.
final pagePaths = {
  for (final p in pages(const {}))
    for (final l in Lang.values) p.path.of(l): fileFor(p.path.of(l)),
};

String decode(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&amp;', '&');

/// The visible text of a page's <main>, tags removed.
String mainText(String file) {
  final h = html[file]!;
  final main = h.substring(h.indexOf('<main'), h.indexOf('</main>'));
  return decode(main.replaceAll(RegExp(r'<[^>]+>'), ' ')).replaceAll(_space, ' ');
}

/// ASCII whitespace only: a no-break space in a French amount must survive.
final _space = RegExp('[ \t\r\n]+');

/// All visible text, header and footer included.
String allText(String file) => decode(
  html[file]!
      .replaceAll(RegExp(r'<script[\s\S]*?</script>'), ' ')
      .replaceAll(RegExp(r'<head>[\s\S]*?</head>'), ' ')
      .replaceAll(RegExp(r'<[^>]+>'), ' '),
).replaceAll(_space, ' ');

Iterable<String> hrefs(String file) =>
    RegExp(r'<a [^>]*href="([^"]*)"').allMatches(html[file]!).map((m) => decode(m[1]!));

/// Where an outside link may point: each open product's own app at /app
/// (ADR-0027), Invest's invite request and legal pages, Wellness's privacy
/// notice, the public addresses, and the company profiles HR's About page
/// links. An early preview's testing build (press., ops., sentinel.,
/// library.dutiva.ca) only at /app, where it says what it keeps (the founder,
/// 2026-11-25, amending ADR-0027 decision 5 for the site).
final allowedExternal = [
  RegExp(r'^https://(hr|careers|invest|wellness)\.dutiva\.ca/app$'),
  RegExp(r'^https://(press|ops|sentinel|library)\.dutiva\.ca/app$'),
  RegExp(r'^https://invest\.dutiva\.ca/(legal/(privacy|terms|risk))?$'),
  RegExp(r'^https://wellness\.dutiva\.ca/(fr/)?(privacy|confidentialite)$'),
  RegExp(r'^mailto:(support|legal)@dutiva\.ca(\?subject=[^&]+)?$'),
  RegExp(r'^https://www\.linkedin\.com/(company/dutiva-canada|in/martinconstantineau/)$'),
  RegExp(r'^https://www\.facebook\.com/dutivacanada$'),
  RegExp(r'^https://www\.reddit\.com/user/Dutiva$'),
  RegExp(r'^https://www\.google\.com/maps/place/Dutiva\+Canada/'),
];

/// HR's pages that stay interactive on its React build, at these same paths
/// on dutiva.ca (ADR-0027, decision 2): a link may go there.
final interactive = {
  for (final m in hrInteractivePaths()) ...[m.en, m.fr],
};

/// The carried pages whose copy is documents (policies, help articles,
/// guides and blog posts): legal and editorial prose, held to HR's fact
/// sheet in the HR repo, not to this site's marketing word list.
final carriedProse = {
  for (final p in hrPages())
    if (p.id.contains('Doc:'))
      for (final l in Lang.values) fileFor(p.page.path.of(l)),
};

void main() {
  test('public/ is what the sources build', () {
    for (final e in site.entries) {
      final f = File('public/${e.key}');
      expect(f.existsSync(), isTrue, reason: 'public/${e.key} missing: run tool/build.dart');
      expect(f.readAsBytesSync(), e.value, reason: 'public/${e.key} out of date');
    }
  });

  test('every page exists in both languages, with its search tags', () {
    for (final p in pages(const {})) {
      for (final l in Lang.values) {
        final h = html[fileFor(p.path.of(l))]!;
        expect(h, contains('<html lang="${l.htmlLang}">'));
        expect(h, contains('<link rel="canonical" href="$origin${p.path.of(l)}">'));
        for (final x in Lang.values) {
          expect(h, contains('hreflang="${x.htmlLang}" href="$origin${p.path.of(x)}"'));
        }
        expect(h, contains('hreflang="x-default" href="$origin${p.path.en}"'));
        expect(h, contains('<meta name="description" content="'));
        expect(RegExp('<h1>').allMatches(h).length, 1, reason: '${p.path.of(l)}: one h1');
        // HR's carried titles stay as search engines know them (one is 93).
        expect(p.title.of(l).length, lessThanOrEqualTo(96), reason: 'title: ${p.title.of(l)}');
        expect(
          p.description.of(l).length,
          inInclusiveRange(50, 260),
          reason: 'description: ${p.path.of(l)}',
        );
      }
      expect(p.path.fr, anyOf('/fr', startsWith('/fr/')));
      expect(p.path.en, isNot(startsWith('/fr')));
    }
  });

  test('every link goes somewhere real', () {
    for (final file in html.keys) {
      for (final href in hrefs(file)) {
        if (href.startsWith('#')) {
          expect(html[file], contains('id="${href.substring(1)}"'), reason: '$file → $href');
        } else if (href.startsWith('/assets/')) {
          expect(site.containsKey(href.substring(1)), isTrue, reason: '$file → $href');
        } else if (href.startsWith('/')) {
          final path = href.split('?').first;
          expect(
            pagePaths.containsKey(path) || interactive.contains(path),
            isTrue,
            reason: '$file → $href',
          );
        } else {
          expect(
            allowedExternal.any((r) => r.hasMatch(href)),
            isTrue,
            reason: '$file → $href is not an allowed outside link',
          );
        }
      }
      for (final src in RegExp(r'src="([^"]*)"').allMatches(html[file]!).map((m) => m[1]!)) {
        expect(site.containsKey(src.substring(1)), isTrue, reason: '$file → $src');
      }
    }
  });

  test('money is never a bare \$, and French amounts use formatMoney', () {
    for (final file in html.keys) {
      final text = allText(file);
      final bare = RegExp('(?<!CA|US)\\\$(?! CA| US)').allMatches(text).map((m) {
        final s = (m.start - 20).clamp(0, text.length);
        return text.substring(s, (m.end + 20).clamp(0, text.length));
      });
      expect(bare, isEmpty, reason: '$file has a bare \$');
    }
    expect(mainText('fr/rh.html'), contains('24,00 \$ CA'));
    expect(mainText('hr.html'), contains('CA\$24.00'));
  });

  test('no emoji', () {
    final emoji = RegExp(
      r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}\u{1F000}-\u{1F2FF}\u{FE0F}]',
      unicode: true,
    );
    for (final file in html.keys) {
      expect(emoji.hasMatch(allText(file)), isFalse, reason: file);
    }
  });

  test('fast: small pages, one small stylesheet, one tiny script (the theme)', () {
    final script = RegExp(r'<script src="([^"]+)"');
    for (final e in site.entries) {
      if (e.key.endsWith('.html')) {
        expect(e.value.length, lessThan(40 * 1024), reason: e.key);
        final srcs = script.allMatches(utf8.decode(e.value)).map((m) => m[1]!).toList();
        expect(srcs.length, lessThanOrEqualTo(1), reason: e.key);
        for (final src in srcs) {
          expect(src, matches(RegExp(r'^/assets/theme\.[0-9a-f]+\.js$')), reason: e.key);
        }
      }
      if (e.key.endsWith('.css')) expect(e.value.length, lessThan(24 * 1024));
      if (e.key.endsWith('.js')) expect(e.value.length, lessThan(2 * 1024));
    }
  });

  group('each product page holds to its fact sheet', () {
    /// The text a page's rules are checked on: its main, both languages,
    /// with its standing disclaimer removed (a disclaimer may name what the
    /// product is not).
    String body(Product p, Lang l, [List<Msg> keep = const []]) {
      var t = mainText(fileFor(p.path.of(l)));
      for (final m in keep) {
        t = t.replaceAll(m.of(l), ' ');
      }
      return t;
    }

    void banned(String text, List<String> words, String where) {
      for (final w in words) {
        expect(
          RegExp('\\b$w\\b', caseSensitive: false, unicode: true).hasMatch(text),
          isFalse,
          reason: '$where says "$w"',
        );
      }
    }

    const everywhere = [
      'leverage', 'robust', 'seamless', 'empower', 'unlock', 'AI operating system', //
      'everything you need', 'revolutionary', 'cutting-edge',
    ];

    test('every page', () {
      for (final file in html.keys) {
        if (carriedProse.contains(file)) continue;
        banned(mainText(file), everywhere, file);
      }
    });

    test('HR: the standing disclaimer, never a compliance promise', () {
      for (final l in Lang.values) {
        expect(body(hr, l), contains(hrDisclaimer.of(l)));
      }
      banned(body(hr, Lang.en), [
        'legally compliant', 'guaranteed compliant', 'PIPEDA-compliant', 'will notify', //
        'everything your business needs', 'certified', 'Alberta', 'British Columbia',
      ], 'HR');
    });

    test('Invest: informational, invite-only, its own words', () {
      final en = body(invest, Lang.en);
      for (final l in Lang.values) {
        expect(body(invest, l), contains(investDisclaimer.of(l)));
      }
      for (final must in [
        'informational and educational', 'not investment advice', //
        'not a registered dealer or adviser', 'invite-only', 'Asking doesn’t guarantee a spot',
      ]) {
        expect(en.toLowerCase(), contains(must.toLowerCase()), reason: 'Invest must say "$must"');
      }
      banned(en, [
        'book', 'thesis', 'verdict', 'sweep', 'strategy', 'P&L', 'unrealized', 'cost basis', //
        'healthy', 'drifting', 'broken', 'guaranteed returns', 'risk-free', 'financial advice',
        'engine', 'pipeline',
      ], 'Invest');
      banned(body(invest, Lang.fr), [
        'livre', 'thèse', 'veille', 'stratégie', 'saine', 'brisée', 'dérive', //
      ], 'Invest (FR)');
    });

    test('Wellness: not clinical, not a crisis service, the crisis line', () {
      for (final l in Lang.values) {
        expect(body(wellness, l), contains(wellnessDisclaimer.of(l)));
        expect(body(wellness, l), contains('9-8-8'));
      }
      banned(body(wellness, Lang.en, [wellnessDisclaimer, wellnessCrisis]), [
        'therapist', 'therapy', 'counsellor', 'clinician', 'treatment', 'streaks?', //
        'listeners', 'dashboard', 'suite', 'detects?', 'screens? for', 'monitors?',
        'ADHD', 'autism', 'autistic', 'anxiety', 'depression', 'bipolar', 'neurodivergent',
        'members love', 'testimonial',
      ], 'Wellness');
    });

    test('Press: records, never publishes; no coverage promises', () {
      for (final l in Lang.values) {
        expect(body(press, l), contains(pressDisclaimer.of(l)));
      }
      banned(body(press, Lang.en, [pressDisclaimer]), [
        'get featured', 'guaranteed', 'placement', 'reach', 'impressions', 'audience', //
        'monitoring', 'recommended', 'newswire', 'distribution', 'will be published',
        'achieved', 'ChatGPT',
      ], 'Press');
    });

    test('Ops: record-keeping, not accounting', () {
      for (final l in Lang.values) {
        expect(body(ops, l), contains(opsDisclaimer.of(l)));
      }
      banned(body(ops, Lang.en, [opsDisclaimer]), [
        'accounting', 'bookkeeping', 'general ledger', 'compliant', 'certified', 'filed', //
        'sends? email', 'syncs?', 'automates?', 'AI-powered', 'unlimited', 'free', 'engine',
        'pipeline', 'structured output',
      ], 'Ops');
    });

    test('Sentinel: detects and reports, no false comfort', () {
      for (final l in Lang.values) {
        expect(body(sentinel, l), contains(sentinelDisclaimer.of(l)));
      }
      expect(
        body(sentinel, Lang.en),
        contains('A clean board means nothing detected within the checks that ran.'),
      );
      banned(body(sentinel, Lang.en, [sentinelDisclaimer]), [
        'you are safe', 'safe', 'secure', 'secured', 'protected', 'protects?', //
        'no vulnerabilities', 'compliant', 'certified', 'audit-ready', '24/7',
        'managed security', 'SOC(?! 2)', 'blocks?', 'fix(es)?', 'patch(es)?', 'remediates?',
        'breached', 'under attack', 'monitors?',
      ], 'Sentinel');
    });

    test('a testing build says what it keeps, wherever it is listed', () {
      final previews = [...products, careers, library].where((p) => p.access == Access.preview);
      expect(previews.map((p) => p.id), containsAll(['press', 'ops', 'sentinel', 'library']));
      for (final p in previews) {
        expect(p.previewNote, isNotNull, reason: p.id);
        for (final l in Lang.values) {
          expect(
            mainText(fileFor(p.side.path.of(l))),
            contains(p.previewNote!.of(l)),
            reason: p.id,
          );
          if (products.contains(p)) {
            expect(body(p, l), contains(p.previewNote!.of(l)), reason: p.id);
          }
        }
      }
    });

    test('every app is labelled an early preview', () {
      for (final l in Lang.values) {
        for (final side in Side.values) {
          final t = mainText(fileFor(side.path.of(l)));
          expect(
            earlyPreview.of(l).allMatches(t).length,
            greaterThanOrEqualTo(listedFor(side).length - (side == Side.organizations ? 1 : 0)),
            reason: side.name,
          );
        }
        for (final p in products) {
          expect(body(p, l), contains(earlyPreview.of(l)), reason: p.id);
        }
      }
    });

    test('products in development make no availability or price claim', () {
      for (final p in [press, ops, sentinel]) {
        final en = body(p, Lang.en);
        expect(en, contains('is not open yet'));
        banned(en, [
          'sign up now',
          'available now',
          'pricing',
          'per month',
          'launch(es|ing)? on',
        ], p.id);
        expect(en, isNot(contains('CA\$')), reason: '${p.id} states a price');
      }
    });
  });

  group('HR\'s carried pages (hr_pages.dart)', () {
    final carried = hrPages();
    int count(String section) => carried.where((p) => p.section == section).length;

    test('every page HR listed is here, in both languages', () {
      expect(count('legal'), 27, reason: 'the hub and its 26 policies');
      expect(carried.where((p) => p.id.startsWith('legalDoc:')).length, 26);
      for (final kind in ['guideDoc:', 'blogDoc:', 'helpDoc:']) {
        expect(carried.where((p) => p.id.startsWith(kind)), isNotEmpty, reason: kind);
      }
      for (final id in [
        'about', 'faq', 'pricing', 'templates', 'guides', 'templateUsage', 'blog', //
        'knownLimitations', 'legal', 'help', 'changelog', 'vsHrdownloads', 'vsSixfifty',
      ]) {
        expect(carried.any((p) => p.id == id), isTrue, reason: id);
      }
      for (final p in carried) {
        for (final l in Lang.values) {
          expect(html.containsKey(fileFor(p.page.path.of(l))), isTrue, reason: p.id);
        }
      }
    });

    test('the slugs HR published are kept', () {
      final paths = {
        for (final p in carried) ...[p.page.path.en, p.page.path.fr],
      };
      for (final path in [
        '/about', '/fr/a-propos', '/pricing', '/fr/tarifs', '/legal', '/fr/juridique', //
        '/legal/terms', '/fr/juridique/conditions-utilisation', '/help', '/fr/aide',
        '/guides/template-usage', '/fr/guides/utilisation-des-modeles', '/blog', '/fr/blogue',
        '/vs/hrdownloads', '/fr/vs/hrdownloads', '/known-limitations', '/fr/limites-connues',
        '/changelog', '/fr/journal-des-modifications', '/templates', '/fr/modeles',
      ]) {
        expect(paths, contains(path));
      }
    });

    test('the interactive pages are left to HR\'s React build', () {
      for (final path in interactive) {
        expect(pagePaths.containsKey(path), isFalse, reason: path);
      }
    });

    test('each article and help page keeps HR\'s disclaimer', () {
      const disclaimer = Msg(
        'does not provide legal advice',
        'ne fournit pas de conseils juridiques',
      );
      for (final p in carried.where((p) => p.id.startsWith(RegExp('(guide|blog|help)Doc:')))) {
        for (final l in Lang.values) {
          expect(
            mainText(fileFor(p.page.path.of(l))).toLowerCase(),
            contains(disclaimer.of(l)),
            reason: p.page.path.of(l),
          );
        }
      }
    });

    test('pricing quotes HR\'s plans with formatMoney and sends sign-ups to its app', () {
      for (final l in Lang.values) {
        final t = mainText(fileFor(const Msg('/pricing', '/fr/tarifs').of(l)));
        for (final amount in ['24', '49', '99']) {
          expect(t, contains(formatMoney(amount, 'CAD', french: l.french)));
        }
      }
      final links = hrefs('pricing.html').toList();
      expect(links, contains('https://hr.dutiva.ca/app'));
      expect(links, contains('/contact?topic=sales'));
    });

    test('no old app address, a testing build only at /app, no invite-only HR', () {
      for (final file in html.keys) {
        for (final href in hrefs(file)) {
          expect(href, isNot(matches(r'^https://dutiva\.ca/(app|careers/portal)')), reason: file);
          expect(
            href,
            isNot(matches(r'^https://(press|ops|sentinel|library)\.dutiva\.ca(?!/app$)')),
            reason: file,
          );
        }
      }
      for (final p in carried) {
        for (final l in Lang.values) {
          final t = mainText(fileFor(p.page.path.of(l)));
          expect(t, isNot(contains('currently invite-only')), reason: p.id);
          expect(t, isNot(contains('sur invitation seulement')), reason: p.id);
        }
      }
    });

    test('the old doors redirect; nothing is left to 404', () {
      final redirects = (jsonDecode(File('redirects.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
      final sources = redirects.map((r) => r['source']).toSet();
      for (final source in [
        '/investors', '/fr/investisseurs', '/wellbeing', '/fr/bien-etre', '/public-relations', //
        '/fr/relations-publiques', '/employer', '/fr/employeur', '/app', '/app/:path*',
        '/careers/portal', '/careers/portal/:path*',
      ]) {
        expect(sources, contains(source));
      }
      for (final r in redirects) {
        final from = r['source'] as String;
        final to = r['destination'] as String;
        expect(r['permanent'], isTrue, reason: from);
        expect(pagePaths.containsKey(from), isFalse, reason: '$from is a page');
        expect(
          pagePaths.containsKey(to) || allowedExternal.any((x) => x.hasMatch(to)),
          isTrue,
          reason: '$from → $to',
        );
      }
    });
  });
}
