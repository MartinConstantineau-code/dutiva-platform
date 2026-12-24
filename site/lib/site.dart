// The site's building blocks: the two languages, a bilingual string, a page,
// the layout every page shares and the components the pages are made of.
// Pages hold only words and structure; every look comes from site.css over
// the generated tokens (ADR-0017).

import 'icons.dart';

/// The site's two languages. English has no prefix; French lives under /fr.
enum Lang {
  en,
  fr;

  bool get french => this == fr;
  Lang get other => french ? en : fr;
  String get htmlLang => french ? 'fr-CA' : 'en-CA';
}

/// One user-facing string, English and French together, as the platform's
/// `Msg`. Where the French had no source, the entry says `[FR self-authored]`
/// in a comment beside it.
class Msg {
  const Msg(this.en, this.fr);

  /// A string that reads the same in both languages (a name).
  const Msg.same(String s) : en = s, fr = s;

  final String en;
  final String fr;

  String of(Lang l) => l.french ? fr : en;
}

/// The site's public origin.
const origin = 'https://dutiva.ca';

/// Escapes text for HTML content and attribute values.
String esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// A page: its path in each language, its title and description for search
/// and sharing, and its body.
class Page {
  const Page({
    required this.path,
    required this.title,
    required this.description,
    required this.body,
    this.serifTitles = false,
    this.minimalFooter = false,
    this.fillViewport = false,
    this.jsonLd,
    this.side,
    this.app,
  });

  /// `/hr` and `/fr/rh`; the home page is `/` and `/fr`.
  final Msg path;
  final Msg title;
  final Msg description;
  final String Function(Lang) body;

  /// Lora for titles: the calm, person-facing products (ADR-0017, Amended,
  /// point 3). Invest and Sentinel keep the system font.
  final bool serifTitles;

  /// Only the legal lines at the foot of the page (the home page); every
  /// other page keeps the company's full footer.
  final bool minimalFooter;

  /// The page fills the viewport when its content is short enough (the
  /// home portal); taller content still scrolls rather than clipping.
  final bool fillViewport;

  /// Structured data for search engines, as a JSON string.
  final String Function(Lang)? jsonLd;

  /// The side of the site the page belongs to, marked in the header.
  final Side? side;

  /// The app the page belongs to (a product's id): its band shows above
  /// the footer (pages/bands.dart). The site's own pages have none.
  final String? app;
}

/// The site's two sides, as a bank has personal and business: the apps for
/// people, and the apps for organizations. Wellness belongs to people, and
/// an organization can offer it.
enum Side {
  you,
  organizations;

  Msg get label => switch (this) {
    Side.you => const Msg('For you', 'Pour vous'),
    Side.organizations => const Msg('For organizations', 'Pour les organisations'),
  }; // [FR self-authored]

  Msg get path => switch (this) {
    Side.you => const Msg('/for-you', '/fr/pour-vous'),
    Side.organizations => const Msg('/for-organizations', '/fr/pour-les-organisations'),
  };
}

// ---------------------------------------------------------------- layout --

/// Shared chrome words.
class Chrome {
  static const skip = Msg('Skip to content', 'Passer au contenu');
  static const home = Msg('Dutiva home', 'Accueil Dutiva');
  static const switchTo = Msg('Français', 'English');
  static const darkTheme = Msg('Dark theme', 'Thème sombre'); // [FR self-authored]
  static const help = Msg('Help', 'Aide');

  /// The site's Help: every app's help (pages/support.dart). HR's own
  /// Help Centre keeps /help.
  static const helpPath = Msg('/support', '/fr/soutien');
  static const about = Msg('About', 'À propos');
  static const aboutPath = Msg('/about', '/fr/a-propos');
  static const products = Msg('Products', 'Produits');
  static const company = Msg('Company', 'Entreprise');
  static const questions = Msg('Questions?', 'Des questions ?'); // [FR self-authored]
  static const readIn = Msg('Lire en français', 'Read in English'); // [FR self-authored]
  static const contact = Msg('Contact', 'Contact');
  static const privacy = Msg('Privacy on this site', 'Confidentialité de ce site');
  static const privacyPath = Msg('/privacy', '/fr/confidentialite');
  static const security = Msg('Security and trust', 'Sécurité et confiance'); // [FR self-authored]
  static const securityPath = Msg('/security', '/fr/securite');
  static const primaryNav = Msg('Main', 'Principal');

  /// What the sharing picture (assets/social.png) shows, for its alt text.
  static const socialAlt = Msg(
    'Dutiva — Clarity for the decisions that matter. For organizations and individuals.',
    'Dutiva — La clarté pour les décisions qui comptent. Pour les organisations et les particuliers.',
  ); // [FR self-authored]
  static const menu = Msg('Menu', 'Menu');
  static const copyright = Msg(
    '© 2026 Dutiva Canada Inc. All rights reserved.',
    '© 2026 Dutiva Canada Inc. Tous droits réservés.',
  );
  static const built = Msg(
    'Canadian software, made in Ottawa.',
    // [FR self-authored]
    'Des logiciels canadiens, conçus à Ottawa.',
  );
  static const siteNote = Msg(
    'This site sets no cookies and runs no trackers.',
    'Ce site ne dépose aucun témoin et n’utilise aucun traceur.', // [FR self-authored]
  );
}

/// The links in the header and footer, filled in by the site (build.dart)
/// so this file does not depend on the pages. [path] is a page's path in
/// each language, or an address.
class NavLink {
  const NavLink(this.label, this.path, {this.mark, this.icon});
  final Msg label;
  final Msg path;

  /// The footer's picture beside the link: an app's mark (an asset key),
  /// or one of the site's line drawings (icons.dart).
  final String? mark;
  final String? icon;
}

/// A titled column of the footer.
class FooterGroup {
  const FooterGroup(this.title, this.links, {this.mail = false});
  final Msg title;
  final List<NavLink> links;

  /// Opens with the support address.
  final bool mail;
}

/// Renders a whole document. [assets] maps a source asset name to its
/// published, content-hashed path.
String renderPage(
  Page page,
  Lang l, {
  required List<FooterGroup> footer,
  required Map<String, String> assets,
  String Function(String? app, Lang l)? band,
}) {
  final path = page.path.of(l);
  final otherPath = page.path.of(l.other);
  final homePath = l.french ? '/fr' : '/';
  final title = page.title.of(l);
  final description = page.description.of(l);
  final css = assets['site.css']!;
  final font = assets['fonts/Lora.woff2']!;
  final ld = page.jsonLd?.call(l);

  String alt(Lang x) =>
      '<link rel="alternate" hreflang="${x.htmlLang}" href="$origin${page.path.of(x)}">';

  // One platform navigation; the individual side is a first-class direct
  // destination, labelled as the side itself is ("For you"): "Personnel"
  // would collide with Dutiva Personnel, the HR product (2026-12-24).
  String navItem(Msg label, Msg to, bool current) =>
      '<li><a href="${to.of(l)}"${current ? ' aria-current="page"' : ''}>${esc(label.of(l))}</a></li>';
  final nav = [
    navItem(const Msg('Products', 'Produits'), const Msg('/#products', '/fr#products'), false),
    navItem(const Msg('For you', 'Pour vous'), Side.you.path, page.side == Side.you),
    navItem(
      const Msg('Pricing', 'Tarifs'),
      const Msg('/plans', '/fr/forfaits'),
      path == (l.french ? '/fr/forfaits' : '/plans'),
    ),
    navItem(const Msg('FAQ', 'FAQ'), const Msg('/#platform-faq', '/fr#platform-faq'), false),
    navItem(Chrome.help, Chrome.helpPath, path == Chrome.helpPath.of(l)),
  ].join();
  final theme = assets['theme.js']!;
  final footerTop = page.minimalFooter
      ? ''
      : '''<div class="wrap foot-grid">
<div class="foot-intro">
<p class="foot-brand"><img class="tile" src="${assets['marks/dutiva.webp']}" alt="" width="24" height="24"> Dutiva Canada Inc.</p>
<p>${esc(Chrome.built.of(l))}</p>
<p class="foot-mail">${esc(Chrome.questions.of(l))} <a href="mailto:support@dutiva.ca">support@dutiva.ca</a></p>
</div>
${footer.map((g) => _footerGroup(g, l, assets)).join('\n')}
</div>''';
  // The home portal keeps one screen, but not a dead end: the company's
  // links in one short row above the legal lines (the 2026-11-30 audit).
  final footerRow = !page.minimalFooter
      ? ''
      : '<nav class="wrap foot-row" aria-label="${esc(Chrome.company.of(l))}"><ul>'
            '${footer.where((g) => g.title == Chrome.company).expand((g) => g.links).map((x) => '<li><a href="${esc(x.path.of(l))}">${esc(x.label.of(l))}</a></li>').join()}'
            '</ul></nav>';
  final footerLanguage = page.minimalFooter
      ? ''
      : '<p class="copy foot-lang"><a href="$otherPath" hreflang="${l.other.htmlLang}" lang="${l.other.htmlLang}">${esc(Chrome.readIn.of(l))}</a></p>';
  final bodyClasses = [
    if (path == homePath) 'platform-home',
    if (page.serifTitles) 'serif',
    if (page.fillViewport) 'page-fill',
  ].join(' ');

  return '''<!doctype html>
<html lang="${l.htmlLang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)}</title>
<meta name="description" content="${esc(description)}">
<link rel="canonical" href="$origin$path">
${alt(Lang.en)}
${alt(Lang.fr)}
<link rel="alternate" hreflang="x-default" href="$origin${page.path.en}">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Dutiva">
<meta property="og:title" content="${esc(title)}">
<meta property="og:description" content="${esc(description)}">
<meta property="og:url" content="$origin$path">
<meta property="og:locale" content="${l.french ? 'fr_CA' : 'en_CA'}">
<meta property="og:locale:alternate" content="${l.french ? 'en_CA' : 'fr_CA'}">
<meta property="og:image" content="$origin${assets['social.png']}">
<meta property="og:image:width" content="1200">
<meta property="og:image:height" content="630">
<meta property="og:image:alt" content="${esc(Chrome.socialAlt.of(l))}">
<meta name="twitter:card" content="summary_large_image">
<meta name="theme-color" content="#FDF8EC" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#0F1B14" media="(prefers-color-scheme: dark)">
<link rel="icon" href="${assets['favicon.png']}" type="image/png">
<link rel="apple-touch-icon" href="${assets['apple-touch-icon.png']}">
${page.serifTitles ? '<link rel="preload" href="$font" as="font" type="font/woff2" crossorigin>\n' : ''}<link rel="stylesheet" href="$css">
<script src="$theme"></script>
${ld == null ? '' : '<script type="application/ld+json">$ld</script>\n'}</head>
<body${bodyClasses.isEmpty ? '' : ' class="$bodyClasses"'}>
<a class="skip" href="#main">${esc(Chrome.skip.of(l))}</a>
<header class="top">
<div class="wrap top-row">
<a class="brand" href="$homePath" aria-label="${esc(Chrome.home.of(l))}"><img class="tile" src="${assets['marks/dutiva.webp']}" alt="" width="32" height="32"><span>Dutiva</span></a>
<nav class="nav nav-inline" aria-label="${esc(Chrome.primaryNav.of(l))}"><ul>$nav</ul></nav>
<div class="tools">
${themeToggle(l)}
<a class="lang" href="$otherPath" hreflang="${l.other.htmlLang}" lang="${l.other.htmlLang}">${esc(Chrome.switchTo.of(l))}</a>
<details class="menu">
<summary aria-label="${esc(Chrome.menu.of(l))}"><span class="menu-lines" aria-hidden="true"><span></span><span></span><span></span></span></summary>
<nav class="nav nav-drawer" aria-label="${esc(Chrome.primaryNav.of(l))}"><ul>$nav<li class="drawer-lang"><a href="$otherPath" hreflang="${l.other.htmlLang}" lang="${l.other.htmlLang}">${esc(Chrome.switchTo.of(l))}</a></li></ul></nav>
</details>
</div>
</div>
</header>
<main id="main">
${page.body(l)}
</main>
${band?.call(page.app, l) ?? ''}<footer class="foot${page.minimalFooter ? ' foot-minimal' : ''}">
$footerTop$footerRow
<div class="wrap foot-base">
<p class="copy">${esc(Chrome.copyright.of(l))}</p>
<p class="copy">${esc(Chrome.siteNote.of(l))}${page.minimalFooter ? ' <a href="${Chrome.privacyPath.of(l)}">${esc(Chrome.privacy.of(l))}</a>' : ''}</p>
$footerLanguage
</div>
</footer>
</body>
</html>
''';
}

String _footerGroup(FooterGroup g, Lang l, Map<String, String> assets) {
  String pic(NavLink link) {
    if (link.mark case final m?) {
      final tile = m == 'marks/dutiva.webp' ? ' tile' : '';
      return '<img class="fi$tile" src="${assets[m]}" alt="" width="20" height="20">';
    }
    if (link.icon case final i?) {
      return '<svg class="fi" viewBox="0 0 24 24" aria-hidden="true">$i</svg>';
    }
    return '';
  }

  final items = [
    if (g.mail) '<li><a href="mailto:support@dutiva.ca">support@dutiva.ca</a></li>',
    for (final link in g.links)
      '<li><a href="${esc(link.path.of(l))}">${pic(link)}${esc(link.label.of(l))}</a></li>',
  ].join('\n');
  return '<div>\n<h2>${esc(g.title.of(l))}</h2>\n<ul>\n$items\n</ul>\n</div>';
}

// ------------------------------------------------------------ components --

/// The light and dark switch. It shows only when assets/theme.js runs;
/// without it, the site follows the device. Pressed means dark.
String themeToggle(Lang l) =>
    '<button class="theme-toggle" type="button" aria-pressed="false" '
    'aria-label="${esc(Chrome.darkTheme.of(l))}" title="${esc(Chrome.darkTheme.of(l))}">'
    '<svg class="i-moon" viewBox="0 0 24 24" width="20" height="20" aria-hidden="true">'
    '<path d="M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z"/></svg>'
    '<svg class="i-sun" viewBox="0 0 24 24" width="20" height="20" aria-hidden="true">'
    '<circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4'
    'M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg></button>';

/// A button-styled link. [primary] fills it with the shared signal green.
String button(String href, String label, {bool primary = false}) {
  final external = href.startsWith('http');
  return '<a class="btn${primary ? ' primary' : ''}" href="${esc(href)}"'
      '${external ? ' rel="noopener"' : ''}>${esc(label)}</a>';
}

/// A page's title reads as a line, not a sentence: one that is a single
/// sentence drops its closing period; a title of two sentences ("Know why
/// you own it. Know when that stops being true.") keeps its stops. One rule
/// for the site's own pages and HR's carried ones (the 2026-11-30 audit).
String headline(String s) {
  if (!s.endsWith('.') || s.endsWith('..')) return s;
  final body = s.substring(0, s.length - 1);
  return RegExp(r'[.!?](\s|$)').hasMatch(body) ? s : body;
}

/// The opening of a page: a small line above, the title, the lead and the
/// actions.
String hero({
  required Lang l,
  Msg? eyebrow,
  required Msg title,
  required List<Msg> lead,
  String actions = '',
  String? mark,
  Msg? markAlt,
  String aside = '',
}) {
  final img = mark == null
      ? ''
      : '<img class="hero-mark" src="$mark" alt="${esc(markAlt?.of(l) ?? '')}" width="64" height="64">';
  final text =
      '''$img${eyebrow == null ? '' : '<p class="eyebrow">${esc(eyebrow.of(l))}</p>'}
<h1>${esc(headline(title.of(l)))}</h1>
${lead.map((p) => '<p class="lead">${esc(p.of(l))}</p>').join('\n')}
${actions.isEmpty ? '' : '<div class="actions">$actions</div>'}''';
  // With an aside, the text and the aside sit side by side on wide windows.
  final inner = aside.isEmpty
      ? text
      : '<div class="hero-grid">\n<div class="hero-text">\n$text\n</div>\n$aside\n</div>';
  return '''<section class="hero${aside.isEmpty ? '' : ' hero-split'}">
<div class="wrap">
$inner
</div>
</section>''';
}

/// A titled section of the page. [titleSuffix] is trusted HTML placed
/// inside the heading after the title — a section-wide chip, for instance,
/// said once here instead of repeated on every row below.
String section(
  Lang l,
  Msg title,
  String inner, {
  Msg? intro,
  String? id,
  bool tint = false,
  String? titleSuffix,
}) =>
    '''<section class="band${tint ? ' tint' : ''}"${id == null ? '' : ' id="$id"'}>
<div class="wrap">
<h2>${esc(title.of(l))}${titleSuffix ?? ''}</h2>
${intro == null ? '' : '<p class="intro">${esc(intro.of(l))}</p>'}
$inner
</div>
</section>''';

/// A card: a title and a body.
class Card {
  const Card(this.title, this.body);
  final Msg title;
  final Msg body;
}

/// A card's line drawing (icons.dart), if its title has one.
String _icon(String title) {
  final paths = cardIcons[title];
  return paths == null ? '' : '<svg class="ic" viewBox="0 0 24 24" aria-hidden="true">$paths</svg>';
}

/// A grid of cards; [numbered] shows them as steps.
String cards(Lang l, List<Card> items, {bool numbered = false}) {
  final tag = numbered ? 'ol' : 'ul';
  final li = items
      .map(
        (c) =>
            '<li class="card">${_icon(c.title.en)}<h3>${esc(c.title.of(l))}</h3>'
            '<p>${esc(c.body.of(l))}</p></li>',
      )
      .join('\n');
  return '<$tag class="cards${numbered ? ' steps' : ''}">\n$li\n</$tag>';
}

/// A plain list of short lines.
String lines(Lang l, List<Msg> items) =>
    '<ul class="lines">${items.map((m) => '<li>${esc(m.of(l))}</li>').join()}</ul>';

/// A standing disclaimer or important note, shown in a bordered box.
String notice(Lang l, Msg text, {String? role}) =>
    '<p class="notice"${role == null ? '' : ' role="$role"'}>${esc(text.of(l))}</p>';

/// A small status label beside a product: open, by invitation, in development.
String chip(Lang l, Msg text, String kind) => '<span class="chip $kind">${esc(text.of(l))}</span>';

/// Two labels side by side: every app is an early preview, then how to get in.
String chips(Lang l, Msg early, Msg access, String kind) =>
    '<span class="chip-row">${chip(l, early, 'early')}${chip(l, access, kind)}</span>';

/// The rest of a product page, folded under one line: the full tour for a
/// visitor who wants it (the founder, 2026-11-29: short pages, with the
/// detail in one place). It opens without a script, and its words stay in
/// the page for search and find-in-page.
String everything(Lang l, List<String> sections) =>
    '<details class="everything">\n'
    '<summary><span class="wrap everything-row">'
    '<span class="everything-title">${esc(const Msg('See everything it does', 'Voir tout ce qu’elle fait').of(l))}</span>'
    '<span class="everything-hint">${esc(const Msg('The full tour, for when you want the detail.', 'La visite complète, quand vous voulez le détail.').of(l))}</span>'
    '</span></summary>\n'
    '${sections.join('\n')}\n'
    '</details>'; // [FR self-authored]
