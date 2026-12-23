// The corporate home. The shared store is the founder's direction, not a
// claim that the current product identities or access boundaries have merged.
import 'dart:convert';

import '../site.dart';
import '../products.dart';

String _icon(String path) =>
    '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
    'stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">$path</svg>';

const _doc = '<path d="M6 3h9l3 3v15H6zM15 3v4h3M9 12h6M9 16h6"/>';
const _press = '<path d="m4 10 12-5v14L4 14zM4 10H2v4h2M6 15l2 6h3l-2-5M19 8l3-2M19 16l3 2"/>';
const _core =
    '<rect x="3" y="4" width="18" height="16" rx="2"/><path d="M3 9h18M10 9v11M13 13h5M13 16h5M6 13h1M6 16h1"/>';
const _shield = '<path d="m12 3 8 3v6c0 5-3.7 7.7-8 9-4.3-1.3-8-4-8-9V6zM8.5 12l2.4 2.4 4.6-4.6"/>';
const _heart =
    '<path d="M12 20S3 14.7 3 8.8C3 5.5 7.2 3 10 6l2 2 2-2c2.8-3 7-.5 7 2.8C21 14.7 12 20 12 20z"/>';
const _career =
    '<rect x="3" y="7" width="18" height="13" rx="2"/><path d="M8 7V4h8v3M3 12h18M10 12v3h4v-3"/>';
const _store =
    '<ellipse cx="12" cy="5" rx="8" ry="3"/><path d="M4 5v7c0 1.7 3.6 3 8 3s8-1.3 8-3V5M4 12v7c0 1.7 3.6 3 8 3s8-1.3 8-3v-7"/>';
const _language =
    '<path d="M3 5h12M9 3v2M5 5c0 6 4 9 8 11M13 5c0 6-4 9-8 11M14 21l4-10 4 10M16 17h4"/>';
const _device =
    '<rect x="3" y="3" width="18" height="14" rx="2"/><path d="M8 21h8M12 17v4M8 10l3 3 5-5"/>';
const _person = '<circle cx="12" cy="8" r="4"/><path d="M4 21c0-5 4-8 8-8s8 3 8 8"/>';
const _check = '<path d="m5 12 4 4L19 6"/>';
const _arrow = '<path d="M4 12h15m-6-6 6 6-6 6"/>';

String _t(Lang l, Msg text) => esc(text.of(l));

class _View {
  const _View(this.product, this.name, this.copy, this.icon);
  final Product product;
  final Msg name;
  final Msg copy;
  final String icon;
}

const _views = [
  _View(
    hr,
    Msg('HR', 'RH'),
    Msg(
      'Draft employment documents with ESA, LNT and CLC citations.',
      'Rédigez des documents d’emploi avec références à la LNE, LNT et CCT.',
    ),
    _doc,
  ),
  _View(
    press,
    Msg('Press', 'Presse'),
    Msg(
      'Plan campaigns, draft releases and track coverage.',
      'Planifiez vos campagnes, rédigez vos communiqués et suivez les retombées.',
    ),
    _press,
  ),
  _View(
    ops,
    Msg('Ops', 'Opérations'),
    Msg(
      'Keep contacts, finances and governance records together.',
      'Réunissez vos contacts, finances et dossiers de gouvernance.',
    ),
    _core,
  ),
  _View(
    sentinel,
    Msg.same('Sentinel'),
    Msg(
      'Register assets, schedule checks and document findings.',
      'Inventoriez vos actifs, planifiez les contrôles et consignez les résultats.',
    ),
    _shield,
  ),
  _View(
    wellness,
    Msg('Wellness', 'Mieux-être'),
    Msg(
      'Private wellbeing journals. No employer access.',
      'Journaux de mieux-être privés. Aucun accès pour les employeurs.',
    ),
    _heart,
  ),
  _View(
    careers,
    Msg('Careers', 'Carrières'),
    Msg('Publish roles. Find work. Apply.', 'Publiez des postes. Trouvez un emploi. Postulez.'),
    _career,
  ),
]; // [FR self-authored]

String _viewCard(Lang l, _View v) =>
    '<li><a class="platform-card" href="${esc(v.product.path.of(l))}">'
    '<span class="platform-icon">${_icon(v.icon)}</span><span class="platform-arrow">${_icon(_arrow)}</span>'
    '<h3>${_t(l, v.name)}</h3><p>${_t(l, v.copy)}</p></a></li>';

String _value(Lang l, String icon, Msg heading, Msg body) =>
    '<article class="platform-value">${_icon(icon)}<div><h3>${_t(l, heading)}</h3><p>${_t(l, body)}</p></div></article>';

const _questions = [
  Card(
    Msg('What is Dutiva?', 'Qu’est-ce que Dutiva ?'),
    Msg(
      'A Canadian software company, making tools for organizations and for individuals. Everything is bilingual, and privacy is part of the design from the start.',
      'Une entreprise de logiciels du Canada, qui conçoit des outils pour les organisations et les particuliers. Tout est bilingue, et la vie privée fait partie de la conception dès le départ.',
    ),
  ),
  Card(
    Msg('Can I use Dutiva as an individual?', 'Puis-je utiliser Dutiva à titre personnel ?'),
    Msg(
      'Yes. Wellness, Novera, Library and Careers are made for you personally — you’ll find them in the Personal section.',
      'Oui. Mieux-être, Novera, Bibliothèque et Carrières sont conçus pour vous — vous les trouverez dans la section personnelle.',
    ),
  ),
  Card(
    Msg(
      'Can my employer read my Wellness journal?',
      'Mon employeur peut-il lire mon journal de mieux-être ?',
    ),
    Msg(
      'No. Even when an organization offers Wellness to its people, it never sees their check-ins, habits or journal entries.',
      'Non. Même lorsqu’une organisation offre Mieux-être à son personnel, elle ne voit jamais ses bilans, ses habitudes ni ses entrées de journal.',
    ),
  ),
  Card(
    Msg('What does it cost?', 'Combien coûte Dutiva ?'),
    Msg(
      'Every app has a free plan that never expires. The paid plans are shown as an early preview — nothing is on sale yet.',
      'Chaque application a un forfait gratuit qui n’expire jamais. Les forfaits payants sont présentés en aperçu — rien n’est encore en vente.',
    ),
  ),
  Card(
    Msg('How does HR compliance guidance work?', 'Comment fonctionne l’aide à la conformité RH ?'),
    Msg(
      'HR cites statutes in supported jurisdictions. Review its guidance for your situation.',
      'RH cite les lois des juridictions prises en charge. Vérifiez les orientations selon votre situation.',
    ),
  ),
]; // [FR self-authored]

Page homePage(Map<String, String> assets) => Page(
  path: const Msg('/', '/fr'),
  title: const Msg(
    'Dutiva | Everything that matters, in good order',
    'Dutiva | L’essentiel, en bon ordre',
  ),
  description: const Msg(
    'Thoughtfully designed tools for organizations and individuals, built in Canada with privacy at their core: HR, communications, operations, security, wellbeing, careers, an investment journal and personal files, in English and French.',
    'Des outils soigneusement conçus pour les organisations et les particuliers, bâtis au Canada, la vie privée au cœur de leur conception : RH, communications, opérations, sécurité, mieux-être, carrières, placements et fichiers personnels.',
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
    '''<section class="platform-hero"><div class="wrap">
<h1><span>${_t(l, const Msg('Everything that matters,', 'L’essentiel,'))}</span> <span class="platform-accent">${_t(l, const Msg('in good order.', 'en bon ordre.'))}</span></h1>
<p class="platform-lead">${_t(l, const Msg('Thoughtfully designed tools for organizations and individuals. Built in Canada, with privacy at their core.', 'Des outils soigneusement conçus pour les organisations et les particuliers. Bâtis au Canada, la vie privée au cœur de leur conception.'))}</p>
<div class="actions">${button('#products', const Msg('Explore the products', 'Découvrir les produits').of(l), primary: true)}${button(const Msg('/plans', '/fr/forfaits').of(l), const Msg('Plans and pricing', 'Forfaits et tarifs').of(l))}</div>
</div></section>''',
    '''<section class="platform-views" id="products"><div class="wrap">
<h2>${_t(l, const Msg('What Dutiva makes', 'Ce que Dutiva conçoit'))}</h2>
<ul class="platform-grid">${_views.map((v) => _viewCard(l, v)).join('\n')}</ul>
<div class="platform-store">${_icon(_store)}<div><strong>${_t(l, const Msg('One sign-in. One store. Our goal.', 'Une connexion. Un registre. Notre objectif.'))}</strong><p>${_t(l, const Msg('Access remains scoped by product. Private records remain private.', 'Les accès restent propres à chaque produit. Les dossiers privés restent privés.'))}</p></div></div>
${stageLine(_views.map((v) => v.product)) == null ? '' : '<p class="platform-stage fine">${_t(l, stageLine(_views.map((v) => v.product))!)}</p>'}
</div></section>''',
    '''<section class="platform-durable"><div class="wrap">
<h2>${_t(l, const Msg('Proof, not promises', 'Des preuves, pas des promesses'))}</h2>
<div class="platform-values">
${_value(l, _doc, const Msg('Citations you can verify', 'Des références vérifiables'), const Msg('HR guidance cites applicable Canadian employment laws.', 'Les orientations RH citent les lois canadiennes applicables en emploi.'))}
${_value(l, _language, const Msg('English and Québec French', 'Anglais et français québécois'), const Msg('Two languages, considered from the start.', 'Deux langues, pensées dès le départ.'))}
${_value(l, _device, const Msg('Your records, on your device', 'Vos dossiers, sur votre appareil'), const Msg('Local records are encrypted. Sync options vary by product.', 'Les dossiers locaux sont chiffrés. Les options de synchronisation varient selon le produit.'))}
</div></div></section>''',
    '''<section class="platform-personal" id="personal"><div class="wrap"><div class="platform-personal-panel">
<div><p class="platform-personal-label">${_icon(_person)}${_t(l, const Msg('Personal', 'Personnel'))}</p>
<h2>${_t(l, const Msg('Everything personal, in good order too.', 'Tout ce qui compte pour vous, en bon ordre aussi.'))}</h2>
<p>${_t(l, const Msg('Your journal, your portfolio, your files and your career. Private to you.', 'Votre journal, votre portefeuille, vos fichiers et votre carrière. Privés, et à vous seul.'))}</p>
<p class="platform-personal-apps">${[
      for (final a in const [wellness, invest, library, careers]) '<a href="${esc(a.path.of(l))}">${esc(a.name.of(l).replaceFirst('Dutiva ', ''))}</a>',
    ].join(' · ')}</p></div>
${button(Side.you.path.of(l), const Msg('Explore Personal', 'Explorer la section personnelle').of(l), primary: true)}
</div></div></section>''',
    '''<section class="platform-trust"><div class="wrap">
<h2>${_t(l, const Msg('Your records. Your control.', 'Vos données. Votre contrôle.'))}</h2>
<ul>${const [Msg('Built in Canada, with Canadian privacy requirements in mind.', 'Conçu au Canada, en tenant compte des exigences canadiennes en matière de vie privée.'), Msg('Your local records are encrypted.', 'Vos dossiers locaux sont chiffrés.'), Msg('Review each product’s storage and export options.', 'Consultez les options de stockage et d’exportation de chaque produit.')].map((m) => '<li>${_icon(_check)}<span>${_t(l, m)}</span></li>').join('')}
<li><a href="${Chrome.securityPath.of(l)}">${_t(l, Chrome.security)} ${_icon(_arrow)}</a></li></ul>
</div></section>''',
    '''<section class="platform-faq" id="platform-faq"><div class="wrap">
<h2>${_t(l, const Msg('Frequently asked questions', 'Questions fréquentes'))}</h2>
<div class="platform-questions">${_questions.map((q) => '<details><summary>${_t(l, q.title)}</summary><p>${_t(l, q.body)}</p></details>').join('\n')}</div>
</div></section>''',
  ].join('\n'),
); // [FR self-authored]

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
