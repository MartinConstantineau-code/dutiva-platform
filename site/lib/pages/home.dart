// The corporate home. The shared store is the founder's direction, not a
// claim that the current product identities or access boundaries have merged.
import 'dart:convert';

import '../site.dart';
import '../products.dart';

String _icon(String path) =>
    '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" '
    'stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round">$path</svg>';

const _doc = '<path d="M6 3h9l3 3v15H6zM15 3v4h3M9 12h6M9 16h6"/>';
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

String _portfolioRow(Lang l, Product p) =>
    '<li class="portfolio-row"><a href="${esc(p.path.of(l))}">'
    '<img src="{asset:${p.mark}}" alt="" width="48" height="48">'
    '<div><h3>${esc(p.name.of(l))}</h3><p class="portfolio-tagline">${esc(p.tagline.of(l))}</p>'
    '<p>${esc(p.oneLine.of(l))}</p>${productChips(l, p)}</div>'
    '<span aria-hidden="true" class="portfolio-arrow">→</span></a></li>';

// The completeness link: true today (the organizations page already lists
// Santé beyond the column) and durable when the rows become a featured
// subset as the suite grows (the founder, 2026-12-24).
String _portfolioGroup(Lang l, Side side) {
  final products = listedFor(side).where((p) => side == Side.you || !p.offeredByOrganizations);
  return '<div class="portfolio-group"><div class="portfolio-heading">'
      '<h3>${esc(side.label.of(l))}</h3><a href="${side.path.of(l)}">${esc(const Msg('See all', 'Tout voir').of(l))}</a>'
      '</div><ul class="portfolio-list">${products.map((p) => _portfolioRow(l, p)).join('\n')}</ul></div>';
}

String _value(Lang l, String icon, Msg heading, Msg body) =>
    '<article class="platform-value">${_icon(icon)}<div><h3>${_t(l, heading)}</h3><p>${_t(l, body)}</p></div></article>';

const _questions = [
  Card(
    Msg('What is Dutiva?', 'Qu’est-ce que Dutiva ?'),
    Msg(
      'A Canadian software company delivering practical products and services for organizations and individuals. Everything is bilingual, and privacy is part of the design from the start. AI assists in the products, and people are there when you need them.',
      'Une entreprise de logiciels du Canada, qui offre des produits et des services pratiques aux organisations et aux particuliers. Tout est bilingue, et la vie privée fait partie de la conception dès le départ. L’IA assiste dans les produits, et des personnes sont là quand vous en avez besoin.',
    ),
  ),
  Card(
    Msg('Can I use Dutiva as an individual?', 'Puis-je utiliser Dutiva à titre personnel ?'),
    Msg(
      'Yes. Santé, Investissement, Économie, Intelligence, Archive and Carrières are made for you personally — you’ll find them under For you.',
      'Oui. Santé, Investissement, Économie, Intelligence, Archive et Carrières sont conçus pour vous — vous les trouverez dans la section Pour vous.',
    ),
  ),
  Card(
    Msg('Can my employer read my Santé journal?', 'Mon employeur peut-il lire mon journal Santé ?'),
    Msg(
      'No. Even when an organization offers Santé to its people, it never sees their check-ins, habits or journal entries.',
      'Non. Même lorsqu’une organisation offre Santé à son personnel, elle ne voit jamais ses bilans, ses habitudes ni ses entrées de journal.',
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
      'Dutiva Personnel cites statutes in supported jurisdictions. Review its guidance for your situation.',
      'Dutiva Personnel cite les lois des juridictions prises en charge. Vérifiez les orientations selon votre situation.',
    ),
  ),
]; // [FR self-authored]

Page homePage(Map<String, String> assets) => Page(
  path: const Msg('/', '/fr'),
  title: const Msg(
    'Dutiva | Clarity for the decisions that matter',
    'Dutiva | La clarté pour les décisions qui comptent',
  ),
  description: const Msg(
    'Thoughtfully designed Canadian software for organizations and individuals, private by design: HR, communications, operations, security, wellbeing, budgeting, a personal assistant, careers, investing and files, in English and French.',
    'Des logiciels canadiens soigneusement conçus pour les organisations et les particuliers, privés par conception : RH, communications, opérations, sécurité, mieux-être, budget, assistant personnel, carrières, placements et fichiers.',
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
<p class="platform-audience">${_t(l, const Msg('Dutiva · Canadian software', 'Dutiva · Logiciels canadiens'))}</p>
<h1><span>${_t(l, const Msg('Clarity for the decisions', 'La clarté pour les décisions'))}</span> <span class="platform-accent">${_t(l, const Msg('that matter', 'qui comptent'))}</span></h1>
<p class="platform-lead">${_t(l, const Msg('When it matters most.', 'Quand ça compte le plus.'))}</p>
<div class="actions">${button('#products', const Msg('Begin', 'Commencer').of(l), primary: true)}${button(const Msg('/plans', '/fr/forfaits').of(l), const Msg('Plans and pricing', 'Forfaits et tarifs').of(l))}</div>
</div></section>''',
    '''<section class="band portfolio-band" id="products"><div class="wrap">
<div class="portfolio-intro"><div><p class="eyebrow">${_t(l, const Msg('The Dutiva suite', 'La suite Dutiva'))}</p>
<h2>${_t(l, const Msg('Different needs. One standard.', 'Des besoins différents. Une même exigence.'))}</h2></div>
<p>${_t(l, const Msg('Purpose-built. Distinct identities. Designed in Canada.', 'Spécialisés. Des identités distinctes. Conçus au Canada.'))}</p></div>
<div class="portfolio-grid">${_portfolioGroup(l, Side.organizations)}${_portfolioGroup(l, Side.you)}</div>
<div class="platform-store">${_icon(_store)}<div><strong>${_t(l, const Msg('The direction: one sign-in, one store.', 'La direction : une connexion, un registre.'))}</strong><p>${_t(l, const Msg('Product accounts and records remain separate. Private records stay private.', 'Les comptes et les dossiers restent propres à chaque produit. Les dossiers privés restent privés.'))}</p></div></div>
${stageLine([...products, careers, library]) == null ? '' : '<p class="platform-stage fine">${_t(l, stageLine([...products, careers, library])!)}</p>'}
</div></section>''',
    '''<section class="platform-durable"><div class="wrap">
<h2>${_t(l, const Msg('Proof, not promises', 'Des preuves, pas des promesses'))}</h2>
<div class="platform-values">
${_value(l, _doc, const Msg('Citations you can verify', 'Des références vérifiables'), const Msg('Dutiva Personnel cites applicable Canadian employment laws in its guidance.', 'Dutiva Personnel cite les lois canadiennes applicables en emploi dans ses orientations.'))}
${_value(l, _language, const Msg('English and Québec French', 'Anglais et français québécois'), const Msg('Two languages, from the start.', 'Deux langues, dès le départ.'))}
${_value(l, _device, const Msg('Your records, on your device', 'Vos dossiers, sur votre appareil'), const Msg('Local records are encrypted.', 'Les dossiers locaux sont chiffrés.'))}
</div></div></section>''',
    '''<section class="platform-personal" id="personal"><div class="wrap"><div class="platform-personal-panel">
<div><p class="platform-personal-label">${_icon(_person)}${_t(l, const Msg('Personal', 'Personnel'))}</p>
<h2>${_t(l, const Msg('Everything personal. In good order.', 'Tout ce qui compte pour vous. En bon ordre.'))}</h2>
<p>${_t(l, const Msg('Your journal, your budget, your assistant, your portfolio, your files and your career. Private to you.', 'Votre journal, votre budget, votre assistant, votre portefeuille, vos fichiers et votre carrière. Privés, et à vous seul.'))}</p>
<p class="platform-personal-apps">${[
      for (final a in const [wellness, invest, economie, intelligence, library, careers]) '<a href="${esc(a.path.of(l))}">${esc(a.name.of(l).replaceFirst('Dutiva ', ''))}</a>',
    ].join(' · ')}</p></div>
${button(Side.you.path.of(l), const Msg('Explore Personal', 'Explorer la section personnelle').of(l), primary: true)}
</div></div></section>''',
    '''<section class="platform-trust"><div class="wrap">
<h2>${_t(l, const Msg('Your records. Your control.', 'Vos données. Votre contrôle.'))}</h2>
<ul>${const [Msg('Built in Canada, designed for Canadian privacy law.', 'Conçu au Canada, pensé pour les lois canadiennes sur la vie privée.'), Msg('See where your records live, and take them with you.', 'Voyez où vos dossiers sont gardés, et emportez-les avec vous.')].map((m) => '<li>${_icon(_check)}<span>${_t(l, m)}</span></li>').join('')}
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
