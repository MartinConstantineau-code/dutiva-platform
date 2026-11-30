// The home page (the ecosystem: every product, how they all work) and the
// site's own privacy notice.

import 'dart:convert';

import '../site.dart';
import 'mocks.dart';

/// One large door on the home page. The pictogram and chevron are SVG rather
/// than type, keeping the site's no-emoji rule. The two doors weigh the same
/// (the founder, 2026-11-29: equal weight to organizations and people); only
/// their pictograms' colours tell them apart.
String _homeDoor({
  required Lang l,
  required Msg label,
  required Msg line,
  required Msg to,
  required String icon,
  required String kind,
}) =>
    '''<li class="home-door $kind"><a href="${to.of(l)}">
<span class="door-icon" aria-hidden="true">$icon</span>
<span class="door-copy"><strong>${esc(label.of(l))}</strong><small>${esc(line.of(l))}</small></span>
<svg class="door-chev" viewBox="0 0 24 24" width="24" height="24" aria-hidden="true"><path d="m9 6 6 6-6 6"/></svg>
</a></li>''';

const _briefcaseIcon =
    '<svg viewBox="0 0 24 24" width="26" height="26"><rect x="4" y="8" width="16" height="11" rx="2"/><path d="M9 8V6a2 2 0 0 1 2-2h2a2 2 0 0 1 2 2v2M4 13h16"/></svg>';
const _heartIcon =
    '<svg viewBox="0 0 24 24" width="26" height="26"><path d="M12 20s-7-4.5-9-9a5 5 0 0 1 9-3 5 5 0 0 1 9 3c-2 4.5-9 9-9 9z"/></svg>';

Page homePage(Map<String, String> assets) => Page(
  path: const Msg('/', '/fr'),
  serifTitles: true,
  minimalFooter: true,
  fillViewport: true,
  title: const Msg(
    'Dutiva — Bilingual apps for work and life, made in Canada',
    // [FR self-authored]
    'Dutiva — Applications bilingues pour le travail et le quotidien, conçues au '
        'Canada',
  ),
  description: const Msg(
    'Run your organization and look after yourself: HR compliance for Canadian '
        'employers, and private apps for wellbeing, investing, your files and your next job.',
    // [FR self-authored]
    'Gérez votre organisation et prenez soin de vous : conformité RH pour les employeurs '
        'canadiens, et applications privées pour le mieux-être, les placements, vos fichiers et '
        'votre prochain emploi.',
  ),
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
    '''<section class="hero hero-home">
<div class="wrap">
<div class="home-text">
<h1><span>${esc(const Msg('Run your organization.', 'Gérez votre organisation.').of(l))}</span><span class="accent">${esc(const Msg('Look after yourself.', 'Prenez soin de vous.').of(l))}</span></h1>
<p class="lead">${esc(const Msg('Canadian apps in English and French. Pick where to start.', 'Des applications canadiennes en français et en anglais. Choisissez où commencer.').of(l))}</p>
</div>
${mockPair(l, hrMock, wellnessMock)}
<ul class="home-doors">
${_homeDoor(l: l, label: const Msg('For your organization', 'Pour votre organisation'), line: const Msg('HR compliance for federal, Ontario and Québec rules, and more to come', 'Conformité RH fédérale, ontarienne et québécoise, et plus à venir'), to: Side.organizations.path, icon: _briefcaseIcon, kind: 'org')}
${_homeDoor(l: l, label: const Msg('For you', 'Pour vous'), line: const Msg('Private apps for your health, money, career and files', 'Des applications privées pour votre santé, votre argent, votre carrière et vos fichiers'), to: Side.you.path, icon: _heartIcon, kind: 'you')}
</ul>

</div>
</section>''', // [FR self-authored]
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
