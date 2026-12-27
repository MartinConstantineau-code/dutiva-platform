// The site's two sides, as a bank has personal and business: the apps for
// you, and the apps for organizations. Each lists its apps, open ones first,
// and says how the two sides meet. Claims come from each product's page.

import '../money.dart';
import '../products.dart';
import '../site.dart';
import 'hr.dart';
import 'mocks.dart';
import 'parts.dart';

final youPage = Page(
  path: Side.you.path,
  side: Side.you,
  serifTitles: true,
  title: const Msg(
    'Dutiva for you — wellbeing, money, assistant, portfolio, files and careers',
    'Dutiva pour vous — mieux-être, budget, assistant, portefeuille, fichiers et carrières',
  ), // [FR self-authored]
  description: const Msg(
    'Canadian apps for people, in English and French: Dutiva Santé, Dutiva Économie, Dutiva Intelligence, Dutiva Investissement for your '
        'portfolio, Dutiva Carrières for open roles and Dutiva Archive for your own files.',
    // [FR self-authored]
    'Des applications canadiennes pour les personnes : Dutiva Santé, Dutiva Économie, '
        'Dutiva Intelligence, Dutiva Investissement, Dutiva Carrières et Dutiva Archive pour '
        'vos propres fichiers.',
  ),
  body: (l) => [
    hero(
      l: l,
      title: const Msg(
        'Apps for your wellbeing, your money, your assistant, your investments, your files and your next job.',
        'Des applications pour votre mieux-être, votre budget, votre assistant, vos placements, vos fichiers et votre prochain '
            'emploi.',
      ), // [FR self-authored]
      lead: [
        const Msg(
          'Each one works in English and French, with its own account and its own records — '
              'nothing passes from one to another unless you send it.',
          // [FR self-authored]
          'Chacune est en français et en anglais, avec son propre compte et ses propres '
              'dossiers : rien ne passe de l’une à l’autre sans que vous l’envoyiez.',
        ),
        // The stage is said once for everything on the page, just below,
        // not repeated on every card (the founder, 2026-12-23).
      ],
      aside: mockPair(l, wellnessMock, investMock),
      actions: [
        button('#apps', const Msg('See the apps', 'Voir les applications').of(l), primary: true),
        button(
          wellness.app!,
          const Msg('Sign up for Santé', 'S’inscrire à Santé').of(l),
        ), // [FR self-authored]
      ].join(),
    ),
    if (stageLine(const [...products, careers, library]) case final youLine?)
      '<div class="wrap"><p class="platform-stage fine">${esc(youLine.of(l))}</p></div>',
    section(
      l,
      const Msg('The apps', 'Les applications'), // [FR self-authored]
      appGrid(l, listedFor(Side.you)),
      id: 'apps',
    ),
    section(
      l,
      const Msg('What stays private', 'Ce qui reste privé'), // [FR self-authored]
      cards(l, const [
        Card(
          Msg('One account per app', 'Un compte par application'),
          Msg(
            'Each app has its own sign-in, and nothing you put in one is read by another.',
            // [FR self-authored]
            'Chaque application a sa propre connexion, et aucune ne lit ce que vous mettez dans '
                'une autre.',
          ),
        ),
        Card(
          Msg('If your employer offers Santé', 'Si votre employeur offre Santé'),
          Msg(
            'Your employer can offer you Dutiva Santé, but it never sees your check-ins, '
                'habits or journal entries.',
            // [FR self-authored]
            'Votre employeur peut vous offrir Dutiva Santé, mais il ne voit jamais vos '
                'bilans, vos habitudes ni vos entrées de journal.',
          ),
        ),
        Card(
          Msg('You make the decisions', 'C’est vous qui décidez'),
          Msg(
            'Mira in Santé, Intelligence and Tally in Investissement can write drafts and point things out, but '
                'what you do with them is up to you.',
            // [FR self-authored]
            'Mira dans Santé, Intelligence et Tally dans Investissement peuvent rédiger et vous signaler des '
                'choses, mais ce que vous en faites ne dépend que de vous.',
          ),
        ),
      ]),
      tint: true,
    ),
    _closing(
      l,
      const Msg(
        'Run an organization too?',
        'Vous dirigez aussi une organisation ?',
      ), // [FR self-authored]
      Side.organizations,
    ),
  ].join('\n'),
);

final organizationsPage = Page(
  path: Side.organizations.path,
  side: Side.organizations,
  serifTitles: true,
  title: const Msg(
    'Dutiva for organizations — HR, press, operations and security checks',
    'Dutiva pour les organisations — RH, presse, opérations et vérifications de sécurité',
  ), // [FR self-authored]
  description: const Msg(
    'Canadian apps for organizations, in English and French: HR compliance support for '
        'employers, and apps for press, operations and security checks.',
    // [FR self-authored]
    'Des applications canadiennes pour les organisations : la conformité RH pour les '
        'employeurs, et des applications pour la presse, les opérations et les vérifications '
        'de sécurité.',
  ),
  body: (l) {
    final from = const Msg(
      'Paid plans will start at {p} a month. They’re an early preview, so they aren’t on sale '
          'yet.',
      'Les forfaits payants commenceront à {p} par mois. C’est un aperçu : ils ne sont pas '
          'encore en vente.',
    ).of(l).replaceAll('{p}', formatMoney('24', 'CAD', french: l.french, wholeDollars: true));
    return [
      hero(
        l: l,
        title: const Msg(
          'Apps to run your organization, starting with HR.',
          'Des applications pour gérer votre organisation, à commencer par les RH.',
        ), // [FR self-authored]
        lead: [
          const Msg(
            'Dutiva makes apps for Canadian organizations, in English and French. Each one '
                'has its own sign-in for your team, so you can start with the one you need now '
                'and add others later.',
            // [FR self-authored]
            'Dutiva conçoit des applications pour les organisations canadiennes, en français '
                'et en anglais. Chacune a sa propre connexion pour votre équipe : commencez par '
                'celle dont vous avez besoin maintenant, et ajoutez les autres plus tard.',
          ),
          // The stage is said once for everything on the page, just below,
          // not repeated on every card (the founder, 2026-12-23).
        ],
        aside: mockPair(l, hrMock, pressMock),
        actions: [
          button(
            hrApp,
            const Msg('Create your HR workspace', 'Créer votre espace RH').of(l),
            primary: true,
          ), // [FR self-authored]
          button(
            hr.pricingPath.of(l),
            const Msg('See HR plans', 'Voir les forfaits RH').of(l),
          ), // [FR self-authored]
        ].join(),
      ),
      if (stageLine(const [...products, careers, library]) case final orgLine?)
        '<div class="wrap"><p class="platform-stage fine">${esc(orgLine.of(l))}</p></div>',
      section(
        l,
        const Msg('Start with HR', 'Commencez par les RH'), // [FR self-authored]
        '''<div class="feature card">
<div class="feature-head">
<img class="tile" src="{asset:${hr.mark}}" alt="" width="56" height="56">
<div>
<p class="product-area">${esc(hr.area.of(l))}</p>
<h3>${esc(navLabel(hr).of(l))}</h3>
</div>
${productChips(l, hr)}
</div>
<div class="feature-cols">
<div>
<p class="feature-lead">${esc(hr.oneLine.of(l))}</p>
${lines(l, const [Msg(
          'For employers in Ontario, Quebec and federally regulated workplaces.',
          // [FR self-authored]
          'Pour les employeurs de l’Ontario, du Québec et des milieux de travail sous '
              'réglementation fédérale.',
        ), Msg(
          'Ellis names the statute, not just the province, and drafts the next step '
              'for your review.',
          // [FR self-authored]
          'Ellis nomme la loi, pas seulement la province, et rédige la prochaine '
              'étape pour que vous la révisiez.',
        ), Msg(
          'Bilingual templates filled from your records, exported to Word or PDF and signed '
              'in the app.',
          // [FR self-authored]
          'Des modèles bilingues remplis à partir de vos dossiers, exportés en Word ou en '
              'PDF, et signés dans l’application.',
        )])}
</div>
<div>
<p class="strong">${esc(from)}</p>
<div class="actions">${button(hr.path.of(l), const Msg('See how it works', 'Voir comment ça marche').of(l), primary: true)}${button(hrApp, const Msg('Create your workspace', 'Créer votre espace de travail').of(l))}</div>
${notice(l, hrDisclaimer)}
</div>
</div>
</div>''', // [FR self-authored]
      ),
      section(
        l,
        const Msg('Add what you need', 'Ajoutez ce dont vous avez besoin'), // [FR self-authored]
        appGrid(l, [press, ops, sentinel]),
        intro: const Msg(
          'Each has its own sign-in, and any organization can get set up on its own, without '
              'having to talk to anyone.',
          // [FR self-authored]
          'Chacune a sa propre connexion, et toute organisation peut se configurer seule, sans '
              'avoir à parler à qui que ce soit.',
        ),
        tint: true,
      ),
      section(
        l,
        const Msg('For your people', 'Pour votre personnel'), // [FR self-authored]
        // Whole cards link, like every other card on the page (the
        // 2026-11-30 audit).
        '''<ul class="cards">
<li class="card product"><a href="${wellness.path.of(l)}"><h3>${esc(const Msg('Offer Dutiva Santé', 'Offrir Dutiva Santé').of(l))}</h3><p>${esc(const Msg('Give your people a private space to keep track of how they’re doing. You never see their check-ins, habits or journal entries.', 'Offrez à votre personnel un espace privé pour suivre comment il va. Vous ne voyez jamais ses bilans, ses habitudes ni ses entrées de journal.').of(l))}</p><p class="product-area">${esc(navLabel(wellness).of(l))}</p></a></li>
<li class="card product"><a href="${careers.path.of(l)}"><h3>${esc(const Msg('Hiring', 'Recrutement').of(l))}</h3><p>${esc(const Msg('Post your roles from the same workspace you use for the rest of your HR. People looking for work find them on Dutiva Carrières.', 'Publiez vos postes depuis l’espace que vous utilisez pour le reste de vos RH. Les gens qui cherchent un emploi les trouvent sur Dutiva Carrières.').of(l))}</p><p class="product-area">${esc(careers.name.of(l))}</p></a></li>
</ul>''', // [FR self-authored]
      ),
      _closing(
        l,
        const Msg('Looking for something for yourself?', 'Vous cherchez quelque chose pour vous ?'),
        Side.you,
      ), // [FR self-authored]
    ].join('\n');
  },
);

/// The end of a side: the way to the other side, and a person to write to.
String _closing(Lang l, Msg question, Side other) =>
    '''<section class="band closing">
<div class="wrap">
<h2>${esc(question.of(l))}</h2>
<p>${esc(Msg(other == Side.you ? 'Dutiva also makes apps for people. If you have a question, write to support@dutiva.ca.' : 'Dutiva also makes apps for organizations. If you have a question, write to support@dutiva.ca.', other == Side.you ? 'Dutiva conçoit aussi des applications pour les personnes. Pour toute question, écrivez à support@dutiva.ca.' : 'Dutiva conçoit aussi des applications pour les organisations. Pour toute question, écrivez à support@dutiva.ca.').of(l))}</p>
<div class="actions">${button(other.path.of(l), other.label.of(l), primary: true)}${button('mailto:support@dutiva.ca', const Msg('Write to us', 'Nous écrire').of(l))}</div>
</div>
</section>'''; // [FR self-authored]
