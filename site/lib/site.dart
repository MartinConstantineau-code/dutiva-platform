// The site's building blocks: the two languages, a bilingual string, a page,
// the layout every page shares and the components the pages are made of.
// Pages hold only words and structure; every look comes from site.css over
// the generated tokens (ADR-0017).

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
    this.jsonLd,
  });

  /// `/hr` and `/fr/rh`; the home page is `/` and `/fr`.
  final Msg path;
  final Msg title;
  final Msg description;
  final String Function(Lang) body;

  /// Lora for titles: the calm, person-facing products (ADR-0017, Amended,
  /// point 3). Invest and Sentinel keep the system font.
  final bool serifTitles;

  /// Structured data for search engines, as a JSON string.
  final String Function(Lang)? jsonLd;
}

// ---------------------------------------------------------------- layout --

/// Shared chrome words.
class Chrome {
  static const skip = Msg('Skip to content', 'Passer au contenu');
  static const home = Msg('Dutiva home', 'Accueil Dutiva');
  static const switchTo = Msg('Français', 'English');
  static const products = Msg('Products', 'Produits');
  static const company = Msg('Company', 'Entreprise');
  static const contact = Msg('Contact', 'Contact');
  static const privacy = Msg('Privacy on this site', 'Confidentialité de ce site');
  static const primaryNav = Msg('Main', 'Principal');
  static const copyright = Msg(
    '© 2026 Dutiva Canada Inc. All rights reserved.',
    '© 2026 Dutiva Canada Inc. Tous droits réservés.',
  );
  static const built = Msg(
    'Built in Ottawa, Canada. In English and French.',
    'Conçu à Ottawa, au Canada. En français et en anglais.', // [FR self-authored]
  );
}

/// The links in the header and footer, filled in by the site (build.dart)
/// so this file does not depend on the pages. [path] is a page's path in
/// each language, or an address.
class NavLink {
  const NavLink(this.label, this.path);
  final Msg label;
  final Msg path;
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
  required List<NavLink> productLinks,
  required List<FooterGroup> footer,
  required Map<String, String> assets,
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

  final nav = productLinks
      .map((p) => '<li><a href="${p.path.of(l)}">${esc(p.label.of(l))}</a></li>')
      .join();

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
<meta name="theme-color" content="#FDF8EC" media="(prefers-color-scheme: light)">
<meta name="theme-color" content="#0F1B14" media="(prefers-color-scheme: dark)">
<link rel="icon" href="${assets['favicon.png']}" type="image/png">
<link rel="apple-touch-icon" href="${assets['apple-touch-icon.png']}">
${page.serifTitles ? '<link rel="preload" href="$font" as="font" type="font/woff2" crossorigin>\n' : ''}<link rel="stylesheet" href="$css">
${ld == null ? '' : '<script type="application/ld+json">$ld</script>\n'}</head>
<body${page.serifTitles ? ' class="serif"' : ''}>
<a class="skip" href="#main">${esc(Chrome.skip.of(l))}</a>
<header class="top">
<div class="wrap top-row">
<a class="brand" href="$homePath" aria-label="${esc(Chrome.home.of(l))}"><img src="${assets['marks/dutiva.webp']}" alt="" width="32" height="32"><span>Dutiva</span></a>
<a class="lang" href="$otherPath" hreflang="${l.other.htmlLang}" lang="${l.other.htmlLang}">${esc(Chrome.switchTo.of(l))}</a>
</div>
<nav class="wrap nav" aria-label="${esc(Chrome.primaryNav.of(l))}"><ul>$nav</ul></nav>
</header>
<main id="main">
${page.body(l)}
</main>
<footer class="foot">
<div class="wrap foot-grid">
<div>
<p class="foot-brand"><img src="${assets['marks/dutiva.webp']}" alt="" width="24" height="24"> Dutiva Canada Inc.</p>
<p>${esc(Chrome.built.of(l))}</p>
</div>
<div>
<h2>${esc(Chrome.products.of(l))}</h2>
<ul>$nav</ul>
</div>
${footer.map((g) => _footerGroup(g, l)).join('\n')}
</div>
<p class="wrap copy">${esc(Chrome.copyright.of(l))}</p>
</footer>
</body>
</html>
''';
}

String _footerGroup(FooterGroup g, Lang l) {
  final items = [
    if (g.mail) '<li><a href="mailto:support@dutiva.ca">support@dutiva.ca</a></li>',
    for (final link in g.links)
      '<li><a href="${esc(link.path.of(l))}">${esc(link.label.of(l))}</a></li>',
  ].join('\n');
  return '<div>\n<h2>${esc(g.title.of(l))}</h2>\n<ul>\n$items\n</ul>\n</div>';
}

// ------------------------------------------------------------ components --

/// A button-styled link. [primary] fills it with the shared signal green.
String button(String href, String label, {bool primary = false}) {
  final external = href.startsWith('http');
  return '<a class="btn${primary ? ' primary' : ''}" href="${esc(href)}"'
      '${external ? ' rel="noopener"' : ''}>${esc(label)}</a>';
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
}) {
  final img = mark == null
      ? ''
      : '<img class="hero-mark" src="$mark" alt="${esc(markAlt?.of(l) ?? '')}" width="64" height="64">';
  return '''<section class="hero">
<div class="wrap">
$img${eyebrow == null ? '' : '<p class="eyebrow">${esc(eyebrow.of(l))}</p>'}
<h1>${esc(title.of(l))}</h1>
${lead.map((p) => '<p class="lead">${esc(p.of(l))}</p>').join('\n')}
${actions.isEmpty ? '' : '<div class="actions">$actions</div>'}
</div>
</section>''';
}

/// A titled section of the page.
String section(Lang l, Msg title, String inner, {Msg? intro, String? id, bool tint = false}) =>
    '''<section class="band${tint ? ' tint' : ''}"${id == null ? '' : ' id="$id"'}>
<div class="wrap">
<h2>${esc(title.of(l))}</h2>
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

/// A grid of cards; [numbered] shows them as steps.
String cards(Lang l, List<Card> items, {bool numbered = false}) {
  final tag = numbered ? 'ol' : 'ul';
  final li = items
      .map(
        (c) =>
            '<li class="card"><h3>${esc(c.title.of(l))}</h3>'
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
