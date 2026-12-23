// The home page (the ecosystem: every product, how they all work) and the
// site's own privacy notice.

import 'dart:convert';

import '../site.dart';
import '../products.dart';
import 'mocks.dart';

/// The parent-brand portfolio uses product-specific paths and status from
/// products.dart, not a second catalogue.
String _portfolioRow(Lang l, Product p) =>
    '''<li class="portfolio-row"><a href="${esc(p.path.of(l))}">
<img src="{asset:${p.mark}}" alt="" width="48" height="48">
<div><h3>${esc(p.name.of(l))}</h3><p>${esc(p.oneLine.of(l))}</p>${productChips(l, p)}</div>
<span aria-hidden="true" class="portfolio-arrow">→</span>
</a></li>''';

String _portfolioGroup(Lang l, Side side) {
  final products = listedFor(side).where((p) => side == Side.you || !p.offeredByOrganizations);
  return '''<div class="portfolio-group"><div class="portfolio-heading">
<h3>${esc(side.label.of(l))}</h3><a href="${side.path.of(l)}">${esc(const Msg('Explore', 'Découvrir').of(l))}</a>
</div><ul class="portfolio-list">${products.map((p) => _portfolioRow(l, p)).join('\n')}</ul></div>''';
}

Page homePage(Map<String, String> assets) => Page(
  path: const Msg('/', '/fr'),
  title: const Msg(
    'Dutiva — Clarity for the decisions that matter',
    'Dutiva — Y voir clair dans les décisions importantes',
  ), // [FR self-authored]
  description: const Msg(
    'Dutiva builds distinct Canadian software products for people and organizations. Explore HR, communications, operations, security, wellbeing, investments, careers and files.',
    'Dutiva conçoit des logiciels canadiens distincts pour les personnes et les organisations : RH, communications, opérations, sécurité, mieux-être, placements, carrières et fichiers.',
  ), // [FR self-authored]
  jsonLd: (l) => jsonEncode({
    '@context': 'https://schema.org',
    '@type': 'Organization',
    'name': 'Dutiva Canada Inc.',
    'url': origin,
    'logo': '$origin${assets['marks/dutiva.webp']}',
    'email': 'support@dutiva.ca',
    'address': {'@type': 'PostalAddress', 'addressLocality': 'Ottawa', 'addressCountry': 'CA'},
  }),
  body: (l) => [
    '''<section class="hero hero-split editorial-home"><div class="wrap"><div class="hero-grid">
<div class="hero-text">
<p class="eyebrow">${esc(const Msg('Dutiva · Canadian technology', 'Dutiva · Technologie canadienne').of(l))}</p>
<h1>${esc(const Msg('Clarity for the decisions that matter', 'Y voir clair dans les décisions importantes').of(l))}</h1>
<p class="lead">${esc(const Msg('Thoughtfully built software for people and organizations. Independent products, one commitment to clear, informed decisions.', 'Des logiciels conçus pour les personnes et les organisations. Des produits indépendants, un engagement envers les décisions éclairées.').of(l))}</p>
<div class="actions">${button('#products', const Msg('Explore our products', 'Découvrir nos produits').of(l), primary: true)}${button(hr.path.of(l), const Msg('Discover Dutiva HR', 'Découvrir Dutiva RH').of(l))}</div>
</div><div class="featured-preview">
<a class="showcase-label" href="${hr.path.of(l)}">${esc(const Msg('Featured product', 'Produit en vedette').of(l))} · <strong>${esc(hr.name.of(l))}</strong></a>
${mockSvg(l, hrMock)}
</div></div></div></section>''',
    '''<section class="band portfolio-band" id="products"><div class="wrap">
<div class="portfolio-intro"><div><p class="eyebrow">${esc(const Msg('The Dutiva ecosystem', 'L’écosystème Dutiva').of(l))}</p>
<h2>${esc(const Msg('Different needs. One standard.', 'Des besoins différents. Une même exigence.').of(l))}</h2></div>
<p>${esc(const Msg('Purpose-built products with distinct identities, designed in Canada.', 'Des produits spécialisés aux identités distinctes, conçus au Canada.').of(l))}</p></div>
<div class="portfolio-grid">${_portfolioGroup(l, Side.organizations)}${_portfolioGroup(l, Side.you)}</div>
</div></section>''',
    section(
      l,
      const Msg(
        'Technology should make life more understandable',
        'La technologie devrait rendre la vie plus compréhensible',
      ),
      cards(l, const [
            Card(
              Msg('Designed for real needs', 'Conçu pour des besoins réels'),
              Msg('A distinct tool for each purpose.', 'Un outil distinct pour chaque usage.'),
            ),
            Card(
              Msg('Separate product boundaries', 'Des limites de produits distinctes'),
              Msg(
                'Each product has its own scope and access.',
                'Chaque produit a sa propre portée et ses propres accès.',
              ),
            ),
            Card(
              Msg('English and Québec French', 'Anglais et français québécois'),
              Msg(
                'Two languages, considered from the start.',
                'Deux langues, prises en compte dès le départ.',
              ),
            ),
          ]) +
          '<div class="actions">${button(Chrome.aboutPath.of(l), const Msg('About Dutiva', 'À propos de Dutiva').of(l))}</div>',
      tint: true,
    ), // [FR self-authored]
  ].join('\n'),
);

final privacyPage = Page(
  path: const Msg('/privacy', '/fr/confidentialite'),
  title: const Msg(
    'Privacy on this site | Dutiva',
    'Confidentialité de ce site | Dutiva', // [FR self-authored]
  ),
  description: const Msg(
    'What dutiva.ca’s product pages collect: nothing. No forms, cookies or trackers.',
    // [FR self-authored]
    'Ce que les pages produits de dutiva.ca recueillent : rien. Aucun formulaire, témoin ni traceur.',
  ),
  body: (l) => [
    hero(
      l: l,
      title: Chrome.privacy,
      lead: const [
        Msg(
          'This notice covers the pages that present Dutiva’s apps. '
              'Each app has its own privacy notice, linked from its page.',
          // [FR self-authored]
          'Cet avis couvre les pages qui présentent les applications Dutiva. '
              'Chaque application a son propre avis de confidentialité, accessible depuis sa page.',
        ),
      ],
    ),
    section(
      l,
      const Msg('What this site collects', 'Ce que ce site recueille'), // [FR self-authored]
      lines(l, const [
        Msg(
          'No forms: the site asks you for nothing.',
          'Aucun formulaire : le site ne vous demande rien.',
        ), // [FR self-authored]
        Msg('No cookies.', 'Aucun témoin.'), // [FR self-authored]
        Msg(
          'One setting in your browser: if you choose light or dark, that choice is kept in '
              'your browser’s storage and never sent to us. Clearing your browser data removes it.',
          // [FR self-authored]
          'Un seul réglage dans votre navigateur : si vous choisissez le thème clair ou sombre, '
              'ce choix est gardé dans le stockage de votre navigateur et ne nous est jamais '
              'envoyé. Effacer les données de votre navigateur le supprime.',
        ),
        Msg(
          'No analytics, no advertising and no third-party scripts or fonts. The one script, '
              'served from this site, only switches the theme and lets the Escape key close the '
              'menu.',
          // [FR self-authored]
          'Aucune analytique, aucune publicité, aucun script ni police de tiers. Le seul '
              'script, servi par ce site, ne fait que changer le thème et permettre de fermer le '
              'menu avec la touche Échap.',
        ),
        Msg(
          'Like any web server, our hosting provider may keep standard request logs, such as '
              'the address that asked and the page it asked for, to deliver and protect the site.',
          // [FR self-authored]
          'Comme tout serveur web, notre hébergeur peut conserver des journaux de requêtes '
              'courants, comme l’adresse qui a demandé et la page demandée, pour servir et '
              'protéger le site.',
        ),
      ]),
    ),
    section(
      l,
      const Msg('In the apps', 'Dans les applications'), // [FR self-authored]
      '<p>${esc(const Msg('How the apps themselves look after what you keep in them: ', 'Comment les applications elles-mêmes prennent soin de ce que vous y gardez : ').of(l))}' // [FR self-authored]
      '<a href="${Chrome.securityPath.of(l)}">${esc(Chrome.security.of(l))}</a>.</p>',
    ),
    section(
      l,
      Chrome.contact,
      '<p>${esc(const Msg('Questions about privacy? Write to ', 'Des questions sur la confidentialité ? Écrivez à ').of(l))}' // [FR self-authored]
      '<a href="mailto:support@dutiva.ca">support@dutiva.ca</a>.</p>',
    ),
  ].join('\n'),
);
