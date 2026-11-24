// The home page (the ecosystem: every product, how they all work) and the
// site's own privacy notice.

import 'dart:convert';

import '../products.dart';
import '../site.dart';

String _productGrid(Lang l, Map<String, String> assets) {
  final items = products
      .map((p) {
        final mark = p.mark == null
            ? '<span class="mono" aria-hidden="true">${esc(p.name.en.split(' ').last[0])}</span>'
            : '<img src="${assets[p.mark]}" alt="" width="48" height="48">';
        return '''<li class="card product">
<a href="${p.path.of(l)}">
$mark
<span class="product-area">${esc(p.area.of(l))}</span>
<h3>${esc(p.name.of(l))}</h3>
<p>${esc(p.oneLine.of(l))}</p>
${chip(l, p.access.label, p.access.kind)}
</a>
</li>''';
      })
      .join('\n');
  return '<ul class="cards products">\n$items\n</ul>';
}

Page homePage(Map<String, String> assets) => Page(
  path: const Msg('/', '/fr'),
  serifTitles: true,
  title: const Msg(
    'Dutiva — bilingual software, built in Canada',
    'Dutiva — des logiciels bilingues conçus au Canada', // [FR self-authored]
  ),
  description: const Msg(
    'Dutiva Canada Inc. makes bilingual apps: HR compliance support for Canadian employers, '
        'a portfolio check-up, a private space to keep track of how you’re doing, and tools '
        'for press, operations and security posture.',
    // [FR self-authored]
    'Dutiva Canada Inc. conçoit des applications bilingues : soutien à la conformité RH pour '
        'les employeurs canadiens, suivi de portefeuille, espace privé pour suivre comment '
        'vous allez, et outils pour la presse, les opérations et la posture de sécurité.',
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
    hero(
      l: l,
      eyebrow: const Msg('Dutiva Canada Inc. · Ottawa', 'Dutiva Canada Inc. · Ottawa'),
      title: const Msg(
        'Software for work, money and wellbeing, in English and French.',
        // [FR self-authored]
        'Des logiciels pour le travail, l’argent et le mieux-être, en français et en anglais.',
      ),
      lead: const [
        Msg(
          'Three apps you can use today, and three more in development. '
              'Each one keeps its own account and its own data.',
          // [FR self-authored]
          'Trois applications à utiliser dès aujourd’hui, et trois autres en développement. '
              'Chacune garde son propre compte et ses propres données.',
        ),
      ],
      actions: button(
        '#apps',
        const Msg('See the apps', 'Voir les applications').of(l),
        primary: true,
      ), // [FR self-authored]
    ),
    section(
      l,
      const Msg('The apps', 'Les applications'), // [FR self-authored]
      '${_productGrid(l, assets)}\n'
      '<p class="links">${esc(const Msg('Looking for work? ', 'Vous cherchez un emploi? ').of(l))}' // [FR self-authored]
      '<a href="$careersApp" rel="noopener">${esc(const Msg('Dutiva Careers: open roles from Canadian employers', 'Dutiva Carrières : postes ouverts d’employeurs canadiens').of(l))}</a></p>', // [FR self-authored]
      id: 'apps',
    ),
    section(
      l,
      const Msg('How every Dutiva app works', 'Comment fonctionne chaque application Dutiva'),
      cards(l, const [
        Card(
          Msg('English and French, all the way through', 'En français et en anglais, partout'),
          Msg(
            'Every screen and every message comes in both languages, with the same care in each.',
            // [FR self-authored]
            'Chaque écran et chaque message existe dans les deux langues, avec le même soin.',
          ),
        ),
        Card(
          Msg('One account per app', 'Un compte par application'),
          Msg(
            'Each app has its own sign-in and keeps its own data. One app never reads another’s.',
            // [FR self-authored]
            'Chaque application a sa propre connexion et garde ses propres données. '
                'Aucune ne lit celles d’une autre.',
          ),
        ),
        Card(
          Msg('The assistant drafts. You decide.', 'L’assistant rédige. Vous décidez.'),
          Msg(
            'Each app has an assistant: the Advisor, Tally, Mira, Paige, Helm and Vigil. '
                'They draft and propose. The decisions stay yours.',
            // [FR self-authored]
            'Chaque application a son assistant : le Conseiller, Tally, Mira, Paige, Helm et '
                'Vigil. Ils rédigent et proposent. Les décisions vous reviennent.',
          ),
        ),
      ]),
      tint: true,
    ),
    section(
      l,
      const Msg('About this site', 'À propos de ce site'), // [FR self-authored]
      '<p>${esc(const Msg(
        'This site sets no cookies, runs no trackers and asks you for nothing. '
            'Each app has its own privacy notice, linked from its page.',
        // [FR self-authored]
        'Ce site ne dépose aucun témoin, n’utilise aucun traceur et ne vous demande rien. '
            'Chaque application a son propre avis de confidentialité, accessible depuis sa page.',
      ).of(l))}</p>'
      '<p><a href="${privacyPage.path.of(l)}">${esc(Chrome.privacy.of(l))}</a></p>',
    ),
  ].join('\n'),
);

final privacyPage = Page(
  path: const Msg('/privacy', '/fr/confidentialite'),
  title: const Msg(
    'Privacy on this site — Dutiva',
    'Confidentialité de ce site — Dutiva', // [FR self-authored]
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
        Msg(
          'No cookies and no browser storage.',
          'Aucun témoin et aucun stockage dans le navigateur.',
        ), // [FR self-authored]
        Msg(
          'No analytics, no advertising and no third-party scripts or fonts.',
          // [FR self-authored]
          'Aucune analytique, aucune publicité, aucun script ni police de tiers.',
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
      Chrome.contact,
      '<p>${esc(const Msg('Questions about privacy? Write to ', 'Des questions sur la confidentialité ? Écrivez à ').of(l))}' // [FR self-authored]
      '<a href="mailto:support@dutiva.ca">support@dutiva.ca</a>.</p>',
    ),
  ].join('\n'),
);
