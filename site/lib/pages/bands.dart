// Each app's own corner of the site, shown above the footer on that app's
// pages: its mark and name, then the doors and documents it actually has,
// and nothing it doesn't. The footer below stays the company's: every app,
// the company and where each app's policies live. A page names its app in
// `Page.app`; the site's own pages (home, the two sides, contact, plans,
// security, privacy) name none and show no band.

import '../products.dart';
import '../site.dart';

class _Link {
  const _Link(this.label, this.to, {this.primary = false});
  final Msg label;
  final Msg to;
  final bool primary;
}

class _Band {
  const _Band(this.product, this.links, {this.note});
  final Product product;
  final List<_Link> links;

  /// A line under the links: what a testing build keeps, a crisis line.
  final Msg? note;
}

const _invest = 'https://invest.dutiva.ca';

final _bands = {
  'hr': const _Band(hr, [
    _Link(
      Msg('Open the app', 'Ouvrir l’application'),
      Msg.same('https://hr.dutiva.ca/app'),
      primary: true,
    ), // [FR self-authored]
    _Link(Msg('Help Centre', 'Centre d’aide'), Msg('/help', '/fr/aide')),
    _Link(Msg('Guides', 'Guides'), Msg('/guides', '/fr/guides')),
    _Link(Msg('Templates', 'Modèles'), Msg('/templates', '/fr/modeles')),
    _Link(Msg('Blog', 'Blogue'), Msg('/blog', '/fr/blogue')),
    _Link(
      Msg('Jurisdiction check', 'Vérification de la compétence'),
      Msg('/tools/jurisdiction-check', '/fr/outils/verification-juridiction'),
    ),
    _Link(Msg('FAQ', 'FAQ'), Msg('/faq', '/fr/faq')),
    _Link(
      Msg('Known limitations', 'Limites connues'),
      Msg('/known-limitations', '/fr/limites-connues'),
    ),
    _Link(
      Msg('Changelog', 'Journal des modifications'),
      Msg('/changelog', '/fr/journal-des-modifications'),
    ),
    _Link(Msg('Service status', 'État des services'), Msg('/status', '/fr/etat')),
    _Link(Msg('Policies', 'Politiques'), Msg('/legal', '/fr/juridique')), // [FR self-authored]
  ]),
  'invest': const _Band(invest, [
    _Link(
      Msg('Ask for an invite', 'Demander une invitation'),
      Msg.same('$_invest/'),
      primary: true,
    ),
    _Link(Msg('Sign in', 'Se connecter'), Msg.same('https://invest.dutiva.ca/app')),
    _Link(Msg('Privacy', 'Confidentialité'), Msg.same('$_invest/legal/privacy')),
    _Link(Msg('Terms', 'Conditions'), Msg.same('$_invest/legal/terms')),
    _Link(Msg('Risk', 'Risques'), Msg.same('$_invest/legal/risk')),
  ]),
  'wellness': _Band(
    wellness,
    const [
      _Link(
        Msg('Sign up', 'S’inscrire'),
        Msg.same('https://wellness.dutiva.ca/app'),
        primary: true,
      ),
      _Link(Msg('Members sign in', 'Espace membres'), Msg.same('https://wellness.dutiva.ca/app')),
      _Link(
        Msg('Privacy notice', 'Avis de confidentialité'), // [FR self-authored]
        Msg('https://wellness.dutiva.ca/privacy', 'https://wellness.dutiva.ca/fr/confidentialite'),
      ),
    ],
    note: const Msg(
      'In crisis or thinking about suicide? Call or text 9-8-8 (Canada, 24/7) — or 911 if you’re '
          'in immediate danger.',
      'En crise ou si vous pensez au suicide ? Appelez ou textez le 9-8-8 (Canada, 24/7) — ou le '
          '911 en cas de danger immédiat.',
    ),
  ),
  'economie': _Band(economie, [
    _Link(
      const Msg('Write to us', 'Nous écrire'), // [FR self-authored]
      Msg.same('mailto:support@dutiva.ca?subject=${Uri.encodeComponent(economie.name.en)}'),
    ),
  ], note: economie.previewNote),
  'intelligence': _Band(intelligence, [
    _Link(
      const Msg('Write to us', 'Nous écrire'), // [FR self-authored]
      Msg.same('mailto:support@dutiva.ca?subject=${Uri.encodeComponent(intelligence.name.en)}'),
    ),
  ], note: intelligence.previewNote),
  'careers': const _Band(careers, [
    _Link(
      Msg('Browse open roles', 'Parcourir les postes ouverts'),
      Msg.same(careersApp),
      primary: true,
    ),
    _Link(Msg('Hiring? Post a role', 'Vous embauchez ? Publiez une offre'), Msg('/hr', '/fr/rh')),
  ]),
  for (final p in [press, ops, sentinel])
    p.id: _Band(p, [
      _Link(
        const Msg('Open the app', 'Ouvrir l’application'),
        Msg.same(p.app!),
        primary: true,
      ), // [FR self-authored]
      _Link(
        const Msg('Write to us', 'Nous écrire'), // [FR self-authored]
        Msg.same('mailto:support@dutiva.ca?subject=${Uri.encodeComponent(p.name.en)}'),
      ),
    ], note: p.previewNote),
};

/// The band for [app] (a product's id), or nothing.
String appBand(String? app, Lang l) {
  final b = _bands[app];
  if (b == null) return '';
  final p = b.product;
  final name = p == hr ? navLabel(p) : p.name;
  final mark =
      '<img${p == hr ? ' class="tile"' : ''} src="{asset:${p.mark}}" alt="" width="32" height="32">';
  // Every app's band also points to how its data is looked after.
  final links =
      [
        ...b.links,
        _Link(const Msg('Pricing', 'Tarifs'), p.pricingPath),
        const _Link(Chrome.security, Chrome.securityPath),
      ].map((x) {
        final href = x.to.of(l);
        final external = href.startsWith('http');
        return '<li><a${x.primary ? ' class="btn primary"' : ''} href="${esc(href)}"'
            '${external ? ' rel="noopener"' : ''}>${esc(x.label.of(l))}</a></li>';
      }).join();
  return '''<section class="app-band" aria-label="${esc(name.of(l))}">
<div class="wrap">
<p class="app-band-head"><a href="${esc(p.path.of(l))}">$mark<span>${esc(name.of(l))}</span></a></p>
<ul class="app-band-links">$links</ul>
${b.note == null ? '' : '<p class="fine">${esc(b.note!.of(l))}</p>'}
</div>
</section>''';
}

// ------------------------------------------------------------ help hub --

/// Where to get help with each app, for the site's Help page: only what
/// each app actually has.
final _help = <Product, (List<_Link>, Msg?)>{
  hr: (
    const [
      _Link(Msg('Help Centre', 'Centre d’aide'), Msg('/help', '/fr/aide')),
      _Link(Msg('FAQ', 'FAQ'), Msg('/faq', '/fr/faq')),
      _Link(
        Msg('Known limitations', 'Limites connues'),
        Msg('/known-limitations', '/fr/limites-connues'),
      ),
      _Link(Msg('Service status', 'État des services'), Msg('/status', '/fr/etat')),
    ],
    null,
  ),
  wellness: (
    const [
      _Link(
        Msg('Privacy notice', 'Avis de confidentialité'), // [FR self-authored]
        Msg('https://wellness.dutiva.ca/privacy', 'https://wellness.dutiva.ca/fr/confidentialite'),
      ),
      _Link(
        Msg('Write to support@dutiva.ca', 'Écrire à support@dutiva.ca'),
        Msg.same('mailto:support@dutiva.ca?subject=Dutiva%20Sant%C3%A9'),
      ),
    ],
    (_bands['wellness']!).note,
  ),
  careers: (
    const [
      _Link(Msg('Browse open roles', 'Parcourir les postes ouverts'), Msg.same(careersApp)),
      _Link(
        Msg('Write to support@dutiva.ca', 'Écrire à support@dutiva.ca'),
        Msg.same('mailto:support@dutiva.ca?subject=Dutiva%20Careers'),
      ),
    ],
    null,
  ),
  invest: (
    const [
      _Link(
        Msg('Write to support@dutiva.ca', 'Écrire à support@dutiva.ca'),
        Msg.same('mailto:support@dutiva.ca?subject=Dutiva%20Invest'),
      ),
      _Link(Msg('Privacy', 'Confidentialité'), Msg.same('$_invest/legal/privacy')),
      _Link(Msg('Terms', 'Conditions'), Msg.same('$_invest/legal/terms')),
      _Link(Msg('Risk', 'Risques'), Msg.same('$_invest/legal/risk')),
    ],
    null,
  ),
  for (final p in [economie, intelligence])
    p: (
      [
        _Link(
          const Msg('Write to support@dutiva.ca', 'Écrire à support@dutiva.ca'),
          Msg.same('mailto:support@dutiva.ca?subject=${Uri.encodeComponent(p.name.en)}'),
        ),
      ],
      p.previewNote,
    ),
  for (final p in [library, press, ops, sentinel])
    p: (
      [
        _Link(
          const Msg('Open the app', 'Ouvrir l’application'),
          Msg.same(p.app!),
        ), // [FR self-authored]
        _Link(
          const Msg('Write to support@dutiva.ca', 'Écrire à support@dutiva.ca'),
          Msg.same('mailto:support@dutiva.ca?subject=${Uri.encodeComponent(p.name.en)}'),
        ),
      ],
      p.previewNote,
    ),
};

/// One card per app on the Help page, in the order each side lists them.
String helpCards(Lang l) {
  final order = [
    ...listedFor(Side.you),
    ...listedFor(Side.organizations),
  ].where((p) => !(p.offeredByOrganizations && p.side == Side.organizations));
  final seen = <Product>{};
  final cards = [
    for (final p in order)
      if (seen.add(p) && _help.containsKey(p)) _helpCard(p, l),
  ];
  return '<ul class="cards help-cards">\n${cards.join('\n')}\n</ul>';
}

String _helpCard(Product p, Lang l) {
  final (links, note) = _help[p]!;
  final name = p == hr ? navLabel(p) : p.name;
  final items = links.map((x) {
    final href = x.to.of(l);
    return '<li><a href="${esc(href)}"${href.startsWith('http') ? ' rel="noopener"' : ''}>'
        '${esc(x.label.of(l))}</a></li>';
  }).join();
  return '<li class="card"><p class="app-band-head"><a href="${esc(p.path.of(l))}">'
      '<img${p == hr ? ' class="tile"' : ''} src="{asset:${p.mark}}" alt="" width="32" height="32">'
      '<span>${esc(name.of(l))}</span></a></p>'
      '<ul class="lines">$items</ul>'
      '${note == null ? '' : '<p class="fine">${esc(note.of(l))}</p>'}</li>';
}
