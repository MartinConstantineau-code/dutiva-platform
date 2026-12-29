// The site's guards: every page in both languages with its search tags,
// every link going somewhere real, money never a bare `$`, no emoji, the
// size budget, public/ matching the sources, and each product page holding
// to its fact sheet: the lines it must carry and the words it must not use.

import 'dart:convert';
import 'dart:io';

import 'package:dutiva_website/build.dart';
import 'package:dutiva_website/hr_pages.dart';
import 'package:dutiva_website/hr_templates.dart';
import 'package:dutiva_website/icons.dart';
import 'package:dutiva_website/money.dart';
import 'package:dutiva_website/pricing.dart';
import 'package:dutiva_website/pages/assistants.dart';
import 'package:dutiva_website/pages/changes.dart';
import 'package:dutiva_website/pages/coming.dart';
import 'package:dutiva_website/pages/hr.dart';
import 'package:dutiva_website/pages/invest.dart';
import 'package:dutiva_website/pages/library.dart';
import 'package:dutiva_website/pages/plan_tables.dart';
import 'package:dutiva_website/pages/pricing.dart';
import 'package:dutiva_website/pages/security.dart';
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
  RegExp(r'^https://invest\.dutiva\.ca/(legal/(privacy|terms|risk))?(\?lang=fr)?$'),
  RegExp(r'^https://wellness\.dutiva\.ca/(fr/)?(privacy|confidentialite)$'),
  RegExp(
    r'^mailto:(support|legal|privacy|security|accessibility|sales)@dutiva\.ca(\?subject=[^&]+)?$',
  ),
  RegExp(r'^https://www\.linkedin\.com/(company/dutiva-canada|in/martinconstantineau/)$'),
  RegExp(r'^https://www\.facebook\.com/dutivacanada$'),
  RegExp(r'^https://www\.reddit\.com/user/Dutiva$'),
  RegExp(r'^https://www\.google\.com/maps/place/Dutiva\+Canada/'),
  // The company's public record at Corporations Canada (pages/about.dart).
  RegExp(r'^https://ised-isde\.canada\.ca/cc/lgcy/fdrlCrpDtls\.html\?corpId=17806795$'),
  // The statutes the jurisdiction tool names (pages/support.dart): the
  // Canada Labour Code, Ontario's Employment Standards Act, Québec's Act
  // respecting labour standards, at their official publishers.
  RegExp(r'^https://laws-lois\.justice\.gc\.ca/(eng/acts|fra/lois)/L-2/index\.html$'),
  RegExp(r'^https://www\.ontario\.ca/(laws/statute|fr/lois/loi)/00e41$'),
  RegExp(r'^https://www\.legisquebec\.gouv\.qc\.ca/(en/document/cs|fr/document/lc)/N-1\.1$'),
];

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

  test('the platform home lists every product by audience and includes Personal', () {
    for (final l in Lang.values) {
      final h = html[fileFor(l.french ? '/fr' : '/')]!;
      expect(h, contains('id="products"'));
      expect(h, contains('id="personal"'));
      expect(h, contains('id="platform-faq"'));
      expect(h, contains('class="platform-store"'));
      expect(h, contains('foot-grid'));
      expect(h, isNot(contains('featured-preview')));
      expect(h, isNot(contains('data-product="hr"')));
      final views = h.split('id="products"').last.split('</section>').first;
      expect(RegExp('<li class="portfolio-row"').allMatches(views).length, 10);
      expect(views, contains(const Msg('The Dutiva suite', 'La suite Dutiva').of(l)));
      for (final p in [...products, careers, library]) {
        expect(views, contains('href="${p.path.of(l)}"'), reason: p.id);
      }
      // Novera and Library remain findable from Personal and the footer.
      for (final p in [...products, careers, library]) {
        expect(h, contains('href="${p.path.of(l)}"'), reason: p.id);
      }
      expect(h, contains('href="${Side.you.path.of(l)}"'));
      expect(h, contains('<a href="${Chrome.privacyPath.of(l)}">'));
      expect(h, contains(Chrome.copyright.of(l)));
      expect(
        mainText(fileFor(l.french ? '/fr' : '/')),
        contains(
          const Msg(
            'Product accounts and records remain separate.',
            'Les comptes et les dossiers restent propres à chaque produit.',
          ).of(l),
        ),
      );
      expect(
        mainText(fileFor(l.french ? '/fr' : '/')),
        contains(
          const Msg(
            'The direction: separate sign-ins, connected only by choice.',
            'La direction : des connexions distinctes, reliées seulement si vous le choisissez.',
          ).of(l),
        ),
      );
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
          final parts = href.split('#');
          final path = parts.first.split('?').first;
          expect(pagePaths.containsKey(path), isTrue, reason: '$file → $href');
          if (parts.length > 1) {
            expect(html[pagePaths[path]], contains('id="${parts[1]}"'), reason: '$file → $href');
          }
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

  test('the header keeps desktop links and a no-script mobile menu', () {
    for (final file in html.keys) {
      if (file == '404.html') continue;
      final h = html[file]!;
      expect(RegExp('<nav class="nav nav-inline"').allMatches(h).length, 1, reason: file);
      expect(RegExp('<details class="menu">').allMatches(h).length, 1, reason: file);
      expect(RegExp('<summary aria-label="(?:Menu)">').allMatches(h).length, 1, reason: file);
      expect(RegExp('<nav class="nav nav-drawer"').allMatches(h).length, 1, reason: file);
    }
    final css = utf8.decode(site.entries.firstWhere((e) => e.key.endsWith('.css')).value);
    expect(css, contains('.nav-inline{display:none}'));
    expect(css, contains('.menu{display:block}'));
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
        // The plans pages carry every app's folded comparison, and they and
        // HR's pricing page complete feature explanations and differences (under 36 KB and
        // 16 KB compressed respectively); every other page keeps the 40 KB budget.
        const budgets = {
          'plans.html': 244 * 1024,
          'fr/forfaits.html': 244 * 1024,
          'hr/pricing.html': 80 * 1024,
          'fr/rh/tarifs.html': 80 * 1024,
        };
        final budget = budgets[e.key] ?? 40 * 1024;
        expect(e.value.length, lessThan(budget), reason: e.key);
        if (e.key == 'plans.html' || e.key == 'fr/forfaits.html') {
          expect(gzip.encode(e.value).length, lessThan(36 * 1024), reason: 'compressed ${e.key}');
        }
        final srcs = script.allMatches(utf8.decode(e.value)).map((m) => m[1]!).toList();
        expect(srcs.length, lessThanOrEqualTo(1), reason: e.key);
        for (final src in srcs) {
          expect(src, matches(RegExp(r'^/assets/theme\.[0-9a-f]+\.js$')), reason: e.key);
        }
      }
      // One cached stylesheet, with the editorial portfolio and ten
      // distinct, responsive HTML preview scenes (December 2026 redesign).
      if (e.key.endsWith('.css')) expect(e.value.length, lessThan(58 * 1024));
      if (e.key.endsWith('.js')) expect(e.value.length, lessThan(2 * 1024));
    }
  });

  group('each product page holds to its fact sheet', () {
    /// The text a page's rules are checked on: its main, both languages,
    /// before the cross-product links at the end, with its standing disclaimer
    /// removed (a disclaimer may name what the product is not). Another app's
    /// card must not make this page claim that app's features.
    String body(Product p, Lang l, [List<Msg> keep = const []]) {
      var t = mainText(fileFor(p.path.of(l)));
      final more = t.indexOf(l.french ? 'Plus de Dutiva' : 'More from Dutiva');
      if (more >= 0) t = t.substring(0, more);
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
      'leverage',
      'robust',
      'seamless',
      'empower',
      'unlock',
      'AI operating system', //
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
        'legally compliant',
        'guaranteed compliant',
        'PIPEDA-compliant',
        'will notify', //
        'everything your business needs',
        'certified',
        'Alberta',
        'British Columbia',
      ], 'HR');
    });

    test('Invest: informational, invite-only, its own words', () {
      final en = body(invest, Lang.en);
      for (final l in Lang.values) {
        expect(body(invest, l), contains(investDisclaimer.of(l)));
      }
      for (final must in [
        'informational and educational', 'not investment advice', //
        'not a registered dealer or adviser',
        'invite-only',
        'Asking doesn’t guarantee a spot',
      ]) {
        expect(en.toLowerCase(), contains(must.toLowerCase()), reason: 'Invest must say "$must"');
      }
      banned(en, [
        'book',
        'thesis',
        'verdict',
        'sweep',
        'strategy',
        'P&L',
        'unrealized',
        'cost basis', //
        'healthy',
        'drifting',
        'broken',
        'guaranteed returns',
        'risk-free',
        'financial advice',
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
        'therapist',
        'therapy',
        'counsellor',
        'clinician',
        'treatment',
        'streaks?', //
        'listeners',
        'dashboard',
        'suite',
        'detects?',
        'screens? for',
        'monitors?',
        'ADHD',
        'autism',
        'autistic',
        'anxiety',
        'depression',
        'bipolar',
        'neurodivergent',
        'members love', 'testimonial',
      ], 'Wellness');
    });

    test('Press: records, never publishes; no coverage promises', () {
      for (final l in Lang.values) {
        expect(body(press, l), contains(pressDisclaimer.of(l)));
      }
      banned(body(press, Lang.en, [pressDisclaimer]), [
        'get featured',
        'guaranteed',
        'placement',
        'reach',
        'impressions',
        'audience', //
        'monitoring',
        'recommended',
        'newswire',
        'distribution',
        'will be published',
        'achieved', 'ChatGPT',
      ], 'Press');
    });

    test('Ops: record-keeping, not accounting', () {
      for (final l in Lang.values) {
        expect(body(ops, l), contains(opsDisclaimer.of(l)));
      }
      banned(body(ops, Lang.en, [opsDisclaimer]), [
        'accounting',
        'bookkeeping',
        'general ledger',
        'compliant',
        'certified',
        'filed', //
        'sends? email',
        'syncs?',
        'automates?',
        'AI-powered',
        'unlimited',
        'free',
        'engine',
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
        'you are safe',
        'safe',
        'secure',
        'secured',
        'protected',
        'protects?', //
        'no vulnerabilities', 'compliant', 'certified', 'audit-ready', '24/7',
        'managed security',
        'SOC(?! 2)',
        'blocks?',
        'fix(es)?',
        'patch(es)?',
        'remediates?',
        'breached', 'under attack', 'monitors?',
      ], 'Sentinel');
    });

    test('Library: says what encryption costs; claims nothing not built', () {
      for (final l in Lang.values) {
        expect(body(library, l), contains(libraryKeyNotice.of(l)));
        expect(body(library, l), contains(library.previewNote!.of(l)));
      }
      banned(body(library, Lang.en, [libraryKeyNotice]), [
        'back(ed)? ?ups?',
        'sync(s|ed|ing)?',
        'recover(y|ed)?',
        'unbreakable',
        'military-grade',
        'App Store',
        'Google Play',
        'iPhone',
        'Android',
        'assistant',
      ], 'Library');
    });

    test('an app that says what it keeps says it wherever it is listed', () {
      final previews = [...products, careers, library].where((p) => p.previewNote != null);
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

    test('every app in development is labelled so, once a page, never repeated per item', () {
      final dev = Stage.development.label!;
      for (final l in Lang.values) {
        for (final side in Side.values) {
          final t = mainText(fileFor(side.path.of(l)));
          if (allInDevelopment) {
            // Uniform: the stage line says it once for everything shown on
            // the page, and no card or row repeats the chip (the founder,
            // 2026-12-23: better than repeating it a million times).
            final line = stageLine(const [...products, careers, library])!;
            expect(t, contains(line.of(l)), reason: side.name);
            expect(t, isNot(contains(dev.of(l))), reason: '${side.name} repeats the stage');
          } else {
            // Mixed: the per-item chips return, and the line names them.
            final inDev = listedFor(side).where((p) => p.stage == Stage.development);
            expect(
              dev.of(l).allMatches(t).length,
              greaterThanOrEqualTo(inDev.length - (side == Side.organizations ? 1 : 0)),
              reason: side.name,
            );
          }
        }
        // A product's own page always says it once, in its eyebrow — a
        // reader can land there directly.
        for (final p in products.where((p) => p.stage == Stage.development)) {
          expect(body(p, l), contains(dev.of(l)), reason: p.id);
        }
      }
    });

    test('a product\'s status comes only from its switches', () {
      for (final p in [...products, careers, library]) {
        expect(sideAndStatus(p).en, contains(p.access.label.en), reason: p.id);
        if (p.stage == Stage.live) {
          expect(sideAndStatus(p).en, isNot(contains('In development')), reason: p.id);
        }
      }
    });

    test('products in development make no availability or price claim', () {
      for (final p in [press, ops, sentinel]) {
        final en = body(p, Lang.en);
        expect(en, contains('isn’t finished'));
        banned(en, [
          'sign up now',
          'available now',
          'pricing',
          'per month',
          'launch(es|ing)? on',
        ], p.id);
        // Its prices are on the plans page as an early preview, never here.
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
        'faq', 'templates', 'guides', 'templateUsage', 'blog', //
        'knownLimitations',
        'legal',
        'help',
        'changelog',
        'vsHrdownloads',
        'vsSixfifty',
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
        '/legal', '/fr/juridique', //
        '/legal/terms',
        '/fr/juridique/conditions-utilisation',
        '/help',
        '/fr/aide',
        '/guides/template-usage',
        '/fr/guides/utilisation-des-modeles',
        '/blog',
        '/fr/blogue',
        '/vs/hrdownloads',
        '/fr/vs/hrdownloads',
        '/known-limitations',
        '/fr/limites-connues',
        '/changelog',
        '/fr/journal-des-modifications',
        '/templates',
        '/fr/modeles',
      ]) {
        expect(paths, contains(path));
      }
    });

    test('the pages HR\'s React build served are built here (ADR-0027, Amended)', () {
      for (final path in [
        '/contact',
        '/fr/contact',
        '/status',
        '/fr/etat',
        '/careers',
        '/fr/carrieres', //
        '/tools/jurisdiction-check', '/fr/outils/verification-juridiction',
      ]) {
        expect(pagePaths.containsKey(path), isTrue, reason: path);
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
        final t = mainText(fileFor(pricingPath.of(l)));
        for (final amount in ['0', '24', '49', '99', '199', '240', '490', '990', '1990']) {
          expect(t, contains(formatMoney(amount, 'CAD', french: l.french)), reason: amount);
        }
      }
      final links = hrefs('hr/pricing.html').toList();
      expect(links, contains('https://hr.dutiva.ca/app'));
      expect(links, contains('/contact?topic=sales'));
      expect(links, contains('/plans'));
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
        '/invest',
        '/fr/invest',
        '/investors',
        '/fr/investisseurs',
        '/wellbeing',
        '/fr/bien-etre',
        '/public-relations', //
        '/fr/relations-publiques',
        '/employer',
        '/fr/employeur',
        '/app',
        '/app/:path*',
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

  group('security and trust (pages/security.dart)', () {
    test('says what is not done, and promises nothing it cannot keep', () {
      for (final l in Lang.values) {
        final t = mainText(fileFor(securityPage.path.of(l)));
        expect(t, contains(securityHonesty.of(l)));
        // Something still in progress is labelled so, and no outside audit
        // is claimed before there is one.
        expect(t, contains(l.french ? 'En cours' : 'In progress'));
        expect(t, contains(l.french ? 'Aucune firme externe' : 'No outside firm'));
      }
      final en = mainText(fileFor(securityPage.path.en)).replaceAll(securityHonesty.en, ' ');
      for (final w in [
        'guarantee[sd]?',
        'bank-grade',
        'military-grade',
        'unhackable',
        'unbreakable', //
        '100%', 'fully secure', 'completely secure', 'impossible to', 'SOC 2',
        'ISO 27001', 'compliant',
      ]) {
        expect(
          RegExp('\\b$w', caseSensitive: false).hasMatch(en),
          isFalse,
          reason: 'the security page says "$w"',
        );
      }
      final fr = mainText(fileFor(securityPage.path.fr)).replaceAll(securityHonesty.fr, ' ');
      for (final w in ['garanti', 'inviolable', 'infaillible', '100 %', 'conforme']) {
        expect(fr.toLowerCase().contains(w), isFalse, reason: 'la page de sécurité dit « $w »');
      }
    });

    test('every full-footer page links to security', () {
      for (final p in pages(const {}).where((p) => !p.minimalFooter)) {
        for (final l in Lang.values) {
          expect(
            html[fileFor(p.path.of(l))],
            contains('href="${Chrome.securityPath.of(l)}"'),
            reason: p.path.of(l),
          );
        }
      }
    });

    test('security.txt names the contact and has not lapsed', () {
      final txt = utf8.decode(site['.well-known/security.txt']!);
      expect(txt, contains('Contact: mailto:security@dutiva.ca'));
      expect(txt, contains('Policy: $origin${securityPage.path.en}'));
      final expires = DateTime.parse(
        RegExp(r'^Expires: (.+)$', multiLine: true).firstMatch(txt)![1]!,
      );
      // RFC 9116: at most a year ahead. Renewed a month before it lapses.
      expect(
        expires.isAfter(DateTime.now().add(const Duration(days: 30))),
        isTrue,
        reason: 'renew Expires in lib/build.dart (securityTxt)',
      );
    });
  });
  group('pricing (lib/pricing.dart, ADR-0033)', () {
    /// One app's block on the plans page: its heading to the next one.
    String block(String file, Product p, Lang l) {
      final h = html[file]!;
      final start = h.indexOf('<h3 class="group">${esc(navLabel(p).of(l))} ');
      expect(start, greaterThan(0), reason: '${p.id} has no block on $file');
      final next = h.indexOf('<h3 class="group">', start + 1);
      final end = h.indexOf('</section>', start);
      return h.substring(start, next > 0 && next < end ? next : end);
    }

    test('the old and new pricing addresses are built', () {
      for (final path in [
        '/plans',
        '/fr/forfaits',
        for (final ladder in ladders) ...[
          ladder.product.pricingPath.en,
          ladder.product.pricingPath.fr,
        ],
      ]) {
        expect(pagePaths.containsKey(path), isTrue, reason: path);
      }
      expect(hrPages().any((p) => p.id == 'pricing'), isFalse, reason: 'built here now');
      final redirects = (jsonDecode(File('redirects.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
      expect(
        redirects.any((r) => r['source'] == '/pricing' && r['destination'] == pricingPath.en),
        isTrue,
      );
      expect(
        redirects.any((r) => r['source'] == '/fr/tarifs' && r['destination'] == pricingPath.fr),
        isTrue,
      );
    });

    test('only switched-on apps show a price, anywhere', () {
      for (final ladder in ladders) {
        final p = ladder.product;
        for (final l in Lang.values) {
          final b = block(fileFor(plansPath.of(l)), p, l);
          final priced = b.contains(l.french ? '\$\u00a0CA' : 'CA\$');
          expect(priced, priceShown(p), reason: '${p.id} on the plans page (${l.name})');
        }
        if (!priceShown(p) && pagePaths.containsKey(p.path.en)) {
          expect(mainText(fileFor(p.path.en)), isNot(contains('CA\$')), reason: p.id);
        }
      }
      expect(pricesLive, {
        for (final x in ladders) x.product.id,
      }, reason: 'switch a product on here and in ADR-0033 together');
    });

    test('every plan and bundle shown says Early preview, and no bundle can be bought', () {
      for (final l in Lang.values) {
        final h = html[fileFor(plansPath.of(l))]!;
        // Each group's prices are marked once, beside the app's name — the
        // same pattern as the bundles heading — never repeated per card
        // (the founder, 2026-12-24). A group carries it exactly when its
        // prices show.
        final groups = RegExp(r'<h3 class="group">([\s\S]*?)</h3>').allMatches(h).toList();
        expect(groups, isNotEmpty);
        final priced = ladders.where((x) => priceShown(x.product)).length;
        final marked = groups.where((g) => g[1]!.contains(earlyPreview.of(l))).length;
        expect(marked, priced, reason: 'one Early preview per priced group');
        final cards = RegExp(
          r'<li class="card plan[^"]*">[\s\S]*?</li>\n?(?=<li class="card plan|\s*</ul>)',
        ).allMatches(h).map((m) => m[0]!).toList();
        expect(cards, isNotEmpty);
        for (final c in cards) {
          expect(c, isNot(contains(earlyPreview.of(l))), reason: c.substring(0, 80));
        }
        // The bundles' early preview is said once, in the section's heading
        // (the founder, 2026-12-23), never repeated on every row.
        expect(
          h,
          contains('<span class="chip early">${earlyPreview.of(l)}</span></h2>'),
          reason: 'the Bundles heading carries the chip',
        );
        final rows = RegExp(r'<tr class="bundle-row"><th scope="row">([\s\S]*?)</th>')
            .allMatches(h)
            .toList();
        expect(rows.length, shownBundles.length);
        for (final r in rows) {
          expect(r[1], isNot(contains(earlyPreview.of(l))));
        }
      }
      expect(mainText('plans.html'), contains('you can’t buy one yet'));
      // Said once for every app, at the top (the 2026-11-30 audit), and
      // never as a "Not available yet" line on a card.
      expect(
        'you can’t buy or switch to any of them just yet'.allMatches(mainText('plans.html')).length,
        1,
      );
      for (final file in [
        'plans.html',
        'hr/pricing.html',
        'fr/forfaits.html',
        'fr/rh/tarifs.html',
      ]) {
        expect(mainText(file), isNot(contains('Not available yet')), reason: file);
        expect(mainText(file), isNot(contains('Pas encore offert')), reason: file);
      }
      // Nothing to buy or switch to: no plan card holds a link, on any page.
      for (final file in [
        'plans.html',
        'hr/pricing.html',
        'hr.html',
        'fr/forfaits.html',
        'fr/rh/tarifs.html',
      ]) {
        final h = html[file]!;
        for (final m in RegExp(r'<li class="card plan[\s\S]*?</li>').allMatches(h)) {
          expect(m[0], isNot(contains('<a ')), reason: '$file: ${m[0]!.substring(0, 60)}');
        }
      }
      expect(
        mainText('hr/pricing.html'),
        contains('you can’t buy or switch to any of them just yet'),
      );
    });

    test('HR is open: no waitlist and no time limit on its plans or answers', () {
      for (final file in [
        'hr/pricing.html',
        'hr.html',
        'faq.html',
        'about.html',
        'vs/hrdownloads.html',
      ]) {
        final t = mainText(file);
        expect(t, isNot(contains('waitlist of 5')), reason: file);
        expect(t, isNot(contains('Free is a waitlist')), reason: file);
        expect(t, isNot(contains('Join the waitlist')), reason: file);
        expect(t, isNot(contains('Free access lasts 3 months')), reason: file);
        expect(t, isNot(contains('annual billing is coming soon')), reason: file);
      }
      for (final file in ['fr/rh/tarifs.html', 'fr/rh.html', 'fr/faq.html']) {
        expect(mainText(file), isNot(contains('liste d’attente')), reason: file);
      }
    });

    test('every non-HR product has a detailed comparison table in both languages', () {
      for (final ladder in ladders.where((x) => x.product.id != 'hr')) {
        final groups = comparisonGroups(ladder.product.id);
        expect(groups, isNotNull, reason: ladder.product.id);
        final rowCount = groups!.fold<int>(0, (n, g) => n + g.rows.length);
        expect(rowCount, greaterThanOrEqualTo(9), reason: ladder.product.id);
        for (final l in Lang.values) {
          final b = block(fileFor(plansPath.of(l)), ladder.product, l);
          expect(
            b,
            contains(const Msg('What each plan includes', 'Ce que comprend chaque forfait').of(l)),
            reason: '${ladder.product.id} heading (${l.name})',
          );
          expect(
            RegExp(r'<tr><th scope="row">').allMatches(b).length,
            rowCount,
            reason: '${ladder.product.id} rows (${l.name})',
          );
          // A quick view: a card over the page, the whole table under See
          // all details, closed until the reader opens it.
          final id = 'plans-${ladder.product.id}';
          expect(b, contains('popovertarget="$id"'), reason: '${ladder.product.id} opener');
          expect(
            b,
            contains('id="$id" popover class="quick"'),
            reason: '${ladder.product.id} card',
          );
          expect(
            b,
            contains(ladder.product.oneLine.of(l)),
            reason: '${ladder.product.id} in short',
          );
          expect(
            RegExp(r'<details class="quick-all"><summary>').hasMatch(b),
            isTrue,
            reason: '${ladder.product.id} see all (${l.name})',
          );
          expect(b, isNot(contains('<details class="quick-all" open')));
        }
      }
    });

    test('every product has the same comparison controls and dedicated pricing page', () {
      for (final ladder in ladders) {
        final p = ladder.product;
        for (final l in Lang.values) {
          final catalogue = block(fileFor(plansPath.of(l)), p, l);
          final dedicated = html[fileFor(p.pricingPath.of(l))]!;
          expect(catalogue, contains('popovertarget="plans-${p.id}"'));
          expect(catalogue, contains('href="${p.pricingPath.of(l)}"'));
          expect(dedicated, contains('class="compare plan-differences'));
          expect(dedicated, contains(esc(previewNote.of(l))));
          List<String> semanticRows(String source) => RegExp(r'<tr><th scope="row">[\s\S]*?</tr>')
              .allMatches(source)
              .map(
                (r) => r[0]!
                    .replaceAll(RegExp('<button class="about-btn"[\\s\\S]*?</button>'), '')
                    .replaceAll(RegExp('<div id="about-[\\s\\S]*?</div>'), ''),
              )
              .toList();
          final oldRows = semanticRows(catalogue);
          final newRows = semanticRows(dedicated);
          expect(newRows, oldRows, reason: p.id);
          final changes = RegExp(r'<tr class="difference-row">[\s\S]*?</tr>')
              .allMatches(dedicated)
              .map((r) => r[0]!)
              .toList();
          expect(changes, isNotEmpty, reason: p.id);
          final groups = comparisonGroups(p.id);
          if (groups != null) {
            final expected = groups.expand((g) => g.rows).where(variesByPlan).toList();
            expect(changes.length, expected.length, reason: p.id);
            for (final row in expected) {
              expect(
                changes.any((r) => r.contains(esc(row.label.of(l)))),
                isTrue,
                reason: row.label.en,
              );
            }
          }
        }
      }
    });

    test('a comparison table never states a limit its plan card does not', () {
      // Every figure in a table cell must appear in that plan's own card
      // (name, who it's for, features), or in the plan its card says it has
      // everything of, so the table and the cards can't drift apart.
      String text(Plan p) => [p.name.en, p.forWhom.en, ...p.features.map((m) => m.en)].join(' · ');
      final number = RegExp(r'\d+');
      for (final ladder in ladders.where((x) => x.product.id != 'hr')) {
        String card(int i) {
          final own = text(ladder.plans[i]);
          final inherits = RegExp(r'Everything in (\w+)').firstMatch(own)?[1];
          final parent = ladder.plans.where((p) => p.name.en == inherits);
          return [own, ...parent.map(text)].join(' · ');
        }

        for (final g in comparisonGroups(ladder.product.id)!) {
          for (final r in g.rows) {
            for (var i = 0; i < r.cells.length; i++) {
              final c = r.cells[i];
              if (c is! Msg) continue;
              for (final n in number.allMatches(c.en).map((m) => m[0]!)) {
                if (n == '9' || n == '8') continue; // the 9-8-8 card's name
                expect(
                  RegExp('(^|[^0-9])$n([^0-9]|\$)').hasMatch(card(i)),
                  isTrue,
                  reason:
                      '${ladder.product.id}: “${r.label.en}” says $n on '
                      '${ladder.plans[i].name.en}, and its card does not',
                );
              }
            }
          }
        }
      }
    });

    test('every feature in a plan comparison explains itself', () {
      // Each row's ⓘ opens one box, by the browser's own popover: no script.
      for (final l in Lang.values) {
        for (final file in [fileFor(plansPath.of(l)), fileFor(pricingPath.of(l))]) {
          final h = html[file]!;
          final rows = RegExp(r'<tr><th scope="row">([\s\S]*?)</th>').allMatches(h).toList();
          expect(rows, isNotEmpty, reason: file);
          final popoverTarget = RegExp(r'popovertarget="([^"]+)" aria-label');
          for (final r in rows) {
            expect(r[1], contains('class="about-btn"'), reason: '$file: ${r[1]!.split('<').first}');
            final id = popoverTarget.firstMatch(r[1]!)![1]!;
            final popover = RegExp('id="$id" popover[\\s\\S]*?</div>').firstMatch(h)![0]!;
            expect(
              popover,
              contains(const Msg('What it is.', 'Ce que c’est.').of(l)),
              reason: '$file: $id',
            );
          }
          final targets = popoverTarget.allMatches(h).map((m) => m[1]!).toList();
          expect(targets.length, rows.length, reason: file);
          for (final id in targets.toSet()) {
            expect(RegExp('id="$id" popover').allMatches(h).length, 1, reason: '$file: $id');
          }
        }
      }
    });

    test('every quick-view chip stands for a real comparison row', () {
      for (final ladder in ladders.where((x) => x.product.id != 'hr')) {
        final hs = highlights(ladder.product.id);
        expect(hs, isNotEmpty, reason: ladder.product.id);
        for (final h in hs) {
          expect(
            highlightRow(ladder.product.id, h),
            isNotNull,
            reason: '${ladder.product.id}: ${h.row}',
          );
        }
      }
    });

    test('French comparison cells use French units', () {
      for (final ladder in ladders.where((x) => x.product.id != 'hr')) {
        for (final g in comparisonGroups(ladder.product.id)!) {
          for (final r in g.rows) {
            for (final c in r.cells.whereType<Msg>()) {
              expect(c.fr, isNot(matches(RegExp(r'\d\s*[GT]B\b'))), reason: c.fr);
            }
          }
        }
      }
    });

    test('yearly is ten times monthly, exactly', () {
      expect(times10('7.99'), '79.90');
      expect(times10('24'), '240.00');
      expect(times10('15.99'), '159.90');
      for (final ladder in ladders) {
        for (final plan in ladder.plans) {
          expect(_cents(plan.yearly), _cents(plan.monthly) * 10, reason: plan.name.en);
        }
      }
    });

    test('with every price switched on, the menu is whole and still small', () {
      showAllPrices = true;
      try {
        for (final l in Lang.values) {
          final body = plansPage.body(l);
          for (final ladder in ladders) {
            for (final plan in ladder.plans.where((x) => !x.free)) {
              expect(
                body,
                contains(formatMoney(plan.monthly, 'CAD', french: l.french)),
                reason: '${ladder.product.id} ${plan.name.en}',
              );
            }
          }
          for (final b in bundles.where((b) => b.yearly != null)) {
            expect(
              body,
              contains(formatMoney(b.yearly!, 'CAD', french: l.french)),
              reason: b.name.en,
            );
          }
          expect(utf8.encode(body).length, lessThan(240 * 1024), reason: 'plans page (${l.name})');
        }
      } finally {
        showAllPrices = false;
      }
    });
  });

  group('HR templates by plan (the founder, 2026-11-30)', () {
    test('every template has one plan, and each plan includes the ones below it', () {
      expect(hrTemplates.length, 50);
      expect(hrTemplates.map((t) => t.name.en).toSet().length, 50);
      expect(hrTemplates.map((t) => t.name.fr).toSet().length, 50);
      expect([for (final t in TemplateTier.values) templatesUpTo(t)], [10, 24, 40, 47, 50]);
    });

    test('the tiers hold to the template library the app ships', () {
      // The platform core's library (exported from the HR repo): every one
      // of its templates is tiered under its own names, Free holds only
      // those it marks core, and a template it calls required from a
      // headcount comes with the plan that first reaches that headcount.
      final library =
          (jsonDecode(File('../core/dutiva-core/src/data/hr_templates.json').readAsStringSync())
                  as Map<String, dynamic>)['templates']
              as List;
      final byName = {for (final t in hrTemplates) t.name.en: t};
      for (final raw in library.cast<Map<String, dynamic>>()) {
        final name = raw['name'] as Map<String, dynamic>;
        final t = byName[name['en']];
        expect(t, isNotNull, reason: '${raw['tid']} ${name['en']} has no tier');
        expect(t!.name.fr, name['fr'], reason: '${raw['tid']} French name');
        if (t.tier == TemplateTier.free) {
          expect(raw['core'], isTrue, reason: '${raw['tid']} on Free');
        }
      }
      // The core's one size trigger (T15, required from 50): Growth's limit.
      expect(
        tierOf('Group termination notice')!.index,
        lessThanOrEqualTo(TemplateTier.growth.index),
      );
      expect(library.length, hrTemplates.length);
    });

    test('every template on the templates page says which plans include it', () {
      for (final l in Lang.values) {
        final h = html[fileFor(l.french ? '/fr/modeles' : '/templates')]!;
        expect(RegExp('<span class="chip preview">').allMatches(h).length, 50, reason: l.name);
      }
    });

    test('the plans say how many templates they include, as the tiers count them', () {
      String words(Plan p) => p.features.map((m) => m.en).join(' | ');
      expect(words(hrFree), contains('${templatesUpTo(TemplateTier.free)} core templates'));
      expect(words(hrStarter), contains('${templatesUpTo(TemplateTier.starter)} templates'));
      expect(words(hrGrowth), contains('${templatesUpTo(TemplateTier.growth)} templates'));
      expect(
        words(hrProfessional),
        contains('${templatesUpTo(TemplateTier.professional)} templates'),
      );
      expect(words(hrScale), contains('All 50 templates'));
      expect(words(hrPartner), contains('All 50 templates'));
      for (final l in Lang.values) {
        final t = mainText(fileFor(pricingPath.of(l)));
        for (final x in hrTemplates) {
          expect(t, contains(x.name.of(l)), reason: x.name.en);
        }
      }
    });
  });

  group('About (the company, 2026-11-29)', () {
    test('About speaks as the company: no founder letter, photo or personal link', () {
      for (final l in Lang.values) {
        final h = html[fileFor(Chrome.aboutPath.of(l))]!;
        expect(h, contains('Dutiva Canada Inc.'));
        expect(h, contains('1780679-5'));
        for (final gone in ['Martin', 'martin-constantineau', 'I’m ', 'Je suis ']) {
          expect(h, isNot(contains(gone)), reason: gone);
        }
      }
    });

    test('the site speaks as the company everywhere, not only on About', () {
      for (final e in html.entries) {
        for (final gone in [
          'Martin Constantineau',
          'founder-led',
          'mené par le fondateur',
          'Dutiva’s founder',
          'fondateur de Dutiva',
        ]) {
          expect(e.value, isNot(contains(gone)), reason: '${e.key}: $gone');
        }
      }
      expect(site.keys.where((k) => k.contains('martin')), isEmpty);
    });

    test('a one-sentence page title has no closing period (the 2026-11-30 audit)', () {
      final h1 = RegExp(r'<h1>([^<]*)</h1>');
      for (final e in html.entries) {
        for (final m in h1.allMatches(e.value)) {
          expect(headline(decode(m[1]!)), decode(m[1]!), reason: e.key);
        }
      }
    });

    test('the corporate home keeps the company a click away', () {
      for (final l in Lang.values) {
        final h = html[fileFor(l.french ? '/fr' : '/')]!;
        for (final to in [
          Chrome.aboutPath,
          Chrome.securityPath,
          const Msg('/contact', '/fr/contact'),
        ]) {
          expect(h, contains('href="${to.of(l)}"'), reason: to.of(l));
        }
        expect(h, contains('class="platform-hero"'));
        expect(h, isNot(contains('home-door featured')));
      }
    });

    test('no page names a testing build; every app is opened the same way', () {
      for (final file in html.keys) {
        final h = html[file]!;
        for (final gone in ['Try the testing build', 'Open the testing build', 'version d’essai']) {
          expect(h, isNot(contains(gone)), reason: '$file: $gone');
        }
      }
    });

    test('a product page states its standing notice once', () {
      for (final m in [
        investDisclaimer,
        libraryKeyNotice,
        pressDisclaimer,
        opsDisclaimer,
        sentinelDisclaimer,
      ]) {
        for (final l in Lang.values) {
          final count = html.values
              .map((h) => esc(m.of(l)).allMatches(h).length)
              .fold(0, (a, b) => a > b ? a : b);
          expect(count, 1, reason: m.en);
        }
      }
    });

    test('no page promises a coming province or offers a plan for sale', () {
      for (final e in html.entries) {
        for (final stale in ['are coming soon', 'suivront bientôt', 'pick a paid plan']) {
          expect(e.value, isNot(contains(stale)), reason: '${e.key}: $stale');
        }
      }
    });

    test('every product page except Careers folds its full tour under one line', () {
      for (final p in [...products, library]) {
        for (final l in Lang.values) {
          final h = html[fileFor(p.path.of(l))]!;
          expect(RegExp('<details class="everything">').allMatches(h).length, 1, reason: p.id);
        }
      }
    });
  });

  group('What’s new and trust (2026-11-29)', () {
    test('What’s new is dated, newest first, in both languages, and linked from every page', () {
      final dates = changes.map((c) => DateTime.parse(c.date)).toList();
      for (var i = 1; i < dates.length; i++) {
        expect(dates[i].isAfter(dates[i - 1]), isFalse, reason: changes[i].date);
      }
      for (final c in changes) {
        expect(c.title.en, isNot(c.title.fr));
        expect(c.body.en, isNot(c.body.fr));
      }
      for (final l in Lang.values) {
        final path = l.french ? '/fr/nouveautes' : '/whats-new';
        expect(html[fileFor(path)], contains('<ol class="timeline">'));
        expect(
          html[fileFor(l.french ? '/fr' : '/for-you')]!,
          anyOf(contains('href="$path"'), isNot(contains('foot-grid'))),
        );
      }
    });

    test('every app band points to security and trust', () {
      for (final p in [...products, careers, library]) {
        final h = html[fileFor(p.path.en)];
        if (h == null || !h.contains('class="app-band"')) continue;
        final band = h.substring(h.indexOf('class="app-band"'));
        expect(band, contains('href="${Chrome.securityPath.en}"'), reason: p.id);
      }
    });
  });

  group('editorial product previews (2026-12-23)', () {
    test('every app has a unique bilingual preview and a pricing link', () {
      for (final p in [...products, careers, library]) {
        for (final l in Lang.values) {
          final h = html[fileFor(p.path.of(l))]!;
          expect(RegExp('data-product="${p.id}"').allMatches(h).length, 1, reason: p.id);
          expect(h, contains('<figure class="product-preview preview-${p.id}"'));
          if (p.id == 'hr') {
            expect(h, contains(l.french ? '3 semaines' : '3 weeks'));
            expect(h, contains(l.french ? '/fr/lois/loi/00e41' : '/laws/statute/00e41'));
            expect(h, contains('href="${p.pricingPath.of(l)}"'));
          } else {
            expect(h, contains(l.french ? 'données fictives' : 'fictional data'));
            expect(h, contains('href="${p.pricingPath.of(l)}"'));
          }
        }
      }
    });
  });

  group('line drawings (2026-11-29)', () {
    test('every key card on an app page has its drawing, and every drawing is used', () {
      final used = <String>{};
      for (final p in [...products, careers, library]) {
        final h = html[fileFor(p.path.en)];
        if (h == null) continue;
        for (final m in RegExp(
          r'<li class="card">(<svg class="ic"[^>]*>.*?</svg>)?<h3>([^<]*)</h3>',
        ).allMatches(h)) {
          final title = m[2]!.replaceAll('&amp;', '&');
          if (cardIcons.containsKey(title)) {
            expect(m[1], isNotNull, reason: '${p.id}: $title');
            used.add(title);
          }
        }
      }
      expect(cardIcons.keys.toSet().difference(used), isEmpty);
    });
  });

  group('sharing, phones and readers (the 2026-11-28 audit)', () {
    test('every page has a sharing picture that exists, with its alt text', () {
      for (final p in pages(const {})) {
        for (final l in Lang.values) {
          final h = html[fileFor(p.path.of(l))]!;
          final m = RegExp(r'<meta property="og:image" content="https://dutiva\.ca/([^"]+)">')
              .firstMatch(h);
          expect(m, isNotNull, reason: p.path.of(l));
          expect(site.containsKey(m![1]), isTrue, reason: m[1]);
          expect(h, contains('<meta property="og:image:alt" content="'));
          expect(h, contains('<meta name="twitter:card" content="summary_large_image">'));
        }
      }
    });

    test('on a phone, home exposes its language switch and other pages retain the menu', () {
      for (final l in Lang.values) {
        final h = html[fileFor(l.french ? '/fr' : '/')]!;
        final drawer = h.substring(h.indexOf('nav-drawer'), h.indexOf('</details>'));
        expect(drawer, contains('class="drawer-lang"'));
        expect(drawer, contains('hreflang="${l.other.htmlLang}"'));
      }
    });

    test('llms.txt names every product in both languages', () {
      final txt = utf8.decode(site['llms.txt']!);
      expect(txt, startsWith('# Dutiva\n'));
      for (final side in Side.values) {
        for (final p in listedFor(side)) {
          expect(txt, contains('${p.name.en} (${p.name.fr})'));
        }
      }
    });

    test('the 404 title is in both languages', () {
      expect(
        utf8.decode(site['404.html']!),
        contains('<title>Page not found · Page introuvable | Dutiva</title>'),
      );
    });

    test('the assistants page names every assistant, each with its portrait or interim mark', () {
      final named = {
        for (final p in products)
          if (p.assistant.isNotEmpty) p.assistant,
        'Claire',
      };
      expect(assistants.map((a) => a.name).toSet(), named);
      for (final l in Lang.values) {
        final h = html[fileFor(assistantsPath.of(l))]!;
        for (final a in assistants) {
          expect(h, contains('<h3>${a.name}</h3>'), reason: a.name);
          expect(h, contains('href="${a.product.path.of(l)}"'), reason: a.name);
        }
        expect(
          RegExp('<img class="portrait" src="/assets/(assistants|marks)/').allMatches(h).length,
          assistants.length,
        );
        expect(h, isNot(contains('docs/design/assistants')));
        for (final a in assistants) {
          expect(File('assets/${portraitAsset(a)}').existsSync(), isTrue, reason: a.name);
        }
        expect(html[fileFor(Chrome.aboutPath.of(l))], contains('href="${assistantsPath.of(l)}"'));
      }
    });
  });
}

int _cents(String amount) {
  final parts = amount.split('.');
  return int.parse(parts[0]) * 100 +
      (parts.length > 1 ? int.parse(parts[1].padRight(2, '0').substring(0, 2)) : 0);
}
