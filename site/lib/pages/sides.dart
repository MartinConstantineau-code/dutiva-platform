// The site's two sides, as a bank has personal and business: the apps for
// you, and the apps for organizations. Each lists its apps, open ones first,
// and says how the two sides meet. Claims come from each product's page.

import '../money.dart';
import '../products.dart';
import '../site.dart';
import 'hr.dart';
import 'parts.dart';

final youPage = Page(
  path: Side.you.path,
  side: Side.you,
  serifTitles: true,
  title: const Msg(
    'Dutiva for you — your wellbeing, your portfolio, your files and your next job',
    'Dutiva pour vous — mieux-être, portefeuille, fichiers et prochain emploi',
  ), // [FR self-authored]
  description: const Msg(
    'Canadian apps for people, in English and French: Dutiva Wellness, Dutiva Invest for your '
        'portfolio, Dutiva Careers for open roles, and Dutiva Library for your own files.',
    // [FR self-authored]
    'Des applications canadiennes pour les personnes : Dutiva Mieux-être, Dutiva Invest, '
        'Dutiva Carrières et Bibliothèque Dutiva pour vos propres fichiers.',
  ),
  body: (l) => [
    hero(
      l: l,
      eyebrow: Side.you.label,
      title: const Msg(
        'Apps for your wellbeing, your money, your files and your next job.',
        'Des applications pour votre mieux-être, votre argent, vos fichiers et votre prochain '
            'emploi.',
      ), // [FR self-authored]
      lead: const [
        Msg(
          'Each one is in English and French, has its own account, and keeps what you put in '
              'it to itself.',
          // [FR self-authored]
          'Chacune est en français et en anglais, a son propre compte et garde pour elle ce '
              'que vous y mettez.',
        ),
      ],
      actions: [
        button('#apps', const Msg('See the apps', 'Voir les applications').of(l), primary: true),
        button(
          wellness.app!,
          const Msg('Sign up for Wellness', 'S’inscrire à Mieux-être').of(l),
        ), // [FR self-authored]
      ].join(),
    ),
    section(
      l,
      const Msg('The apps', 'Les applications'), // [FR self-authored]
      appGrid(l, listedFor(Side.you)),
      id: 'apps',
    ),
    section(
      l,
      const Msg('Yours, and only yours', 'À vous, et à vous seul'), // [FR self-authored]
      cards(l, const [
        Card(
          Msg('One account per app', 'Un compte par application'),
          Msg(
            'Each app has its own sign-in. Nothing you put in one is read by another.',
            // [FR self-authored]
            'Chaque application a sa propre connexion. Aucune ne lit ce que vous mettez dans '
                'une autre.',
          ),
        ),
        Card(
          Msg('If your employer offers Wellness', 'Si votre employeur offre Mieux-être'),
          Msg(
            'An organization can offer you Dutiva Wellness. It never sees your check-ins, '
                'habits or journal entries.',
            // [FR self-authored]
            'Une organisation peut vous offrir Dutiva Mieux-être. Elle ne voit jamais vos '
                'bilans, vos habitudes ni vos entrées de journal.',
          ),
        ),
        Card(
          Msg('The assistant drafts. You decide.', 'L’assistant rédige. Vous décidez.'),
          Msg(
            'Mira in Wellness and Tally in Invest draft and point things out. The decisions '
                'stay yours.',
            // [FR self-authored]
            'Mira dans Mieux-être et Tally dans Invest rédigent et signalent. Les décisions '
                'vous reviennent.',
          ),
        ),
      ]),
      tint: true,
    ),
    _closing(
      l,
      const Msg(
        'Run an organization too?',
        'Vous dirigez aussi une organisation?',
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
    'Dutiva for organizations — HR compliance today, more on the way',
    'Dutiva pour les organisations — la conformité RH aujourd’hui, d’autres à venir',
  ), // [FR self-authored]
  description: const Msg(
    'Canadian apps for organizations, in English and French: HR compliance support for '
        'employers today, and a press desk, operations records and security posture in '
        'development.',
    // [FR self-authored]
    'Des applications canadiennes pour les organisations : la conformité RH pour les '
        'employeurs, et un bureau de presse, des dossiers opérationnels et la posture de '
        'sécurité en développement.',
  ),
  body: (l) {
    final from = const Msg(
      'Paid plans start at {p} a month.',
      'Les forfaits payants commencent à {p} par mois.',
    ).of(l).replaceAll('{p}', formatMoney('24', 'CAD', french: l.french));
    return [
      hero(
        l: l,
        eyebrow: Side.organizations.label,
        title: const Msg(
          'HR compliance today. Press, operations and security on the way.',
          'La conformité RH aujourd’hui. Presse, opérations et sécurité en chemin.',
        ), // [FR self-authored]
        lead: const [
          Msg(
            'Dutiva makes apps for Canadian organizations, in English and French. Each one '
                'stands on its own, with its own sign-in for your team: start with what you '
                'need today.',
            // [FR self-authored]
            'Dutiva conçoit des applications pour les organisations canadiennes, en français '
                'et en anglais. Chacune est autonome, avec sa propre connexion pour votre '
                'équipe : commencez par ce dont vous avez besoin aujourd’hui.',
          ),
        ],
        actions: [
          button(
            hrApp,
            const Msg('Create your HR workspace', 'Créer votre espace RH').of(l),
            primary: true,
          ), // [FR self-authored]
          button(
            const Msg('/pricing', '/fr/tarifs').of(l),
            const Msg('See HR plans', 'Voir les forfaits RH').of(l),
          ), // [FR self-authored]
        ].join(),
      ),
      section(
        l,
        const Msg('Open now', 'Ouverte maintenant'), // [FR self-authored]
        '''<div class="feature card">
<div class="feature-head">
<img class="tile" src="{asset:${hr.mark}}" alt="" width="56" height="56">
<div>
<p class="product-area">${esc(hr.area.of(l))}</p>
<h3>${esc(navLabel(hr).of(l))}</h3>
</div>
${chip(l, hr.access.label, hr.access.kind)}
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
          'The Advisor names the statute, not just the province, and drafts the next step '
              'for your review.',
          // [FR self-authored]
          'Le Conseiller nomme la loi, pas seulement la province, et rédige la prochaine '
              'étape pour que vous la révisiez.',
        ), Msg(
          'Bilingual templates filled from your records, exported to Word or PDF, and signed '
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
        const Msg('In development', 'En développement'), // [FR self-authored]
        appGrid(l, [press, ops, sentinel]),
        intro: const Msg(
          'These aren’t open yet, and there are no dates to share. You can try each one’s early '
              'testing build now; when they open, any organization will be able to sign up and '
              'set up without talking to anyone.',
          // [FR self-authored]
          'Elles ne sont pas encore ouvertes, et aucune date n’est fixée. Vous pouvez essayer '
              'la version d’essai de chacune dès maintenant; à leur ouverture, toute '
              'organisation pourra s’inscrire et se configurer sans parler à qui que ce soit.',
        ),
        tint: true,
      ),
      section(
        l,
        const Msg('For your people', 'Pour votre personnel'), // [FR self-authored]
        '''<ul class="cards">
<li class="card"><h3>${esc(const Msg('Offer Dutiva Wellness', 'Offrir Dutiva Mieux-être').of(l))}</h3><p>${esc(const Msg('Give your people a private space to keep track of how they’re doing. You never see their check-ins, habits or journal entries.', 'Offrez à votre personnel un espace privé pour suivre comment il va. Vous ne voyez jamais ses bilans, ses habitudes ni ses entrées de journal.').of(l))}</p><p class="more"><a href="${wellness.path.of(l)}">${esc(navLabel(wellness).of(l))}</a></p></li>
<li class="card"><h3>${esc(const Msg('Hiring, from both sides', 'Le recrutement, des deux côtés').of(l))}</h3><p>${esc(const Msg('Hire in the same workspace as the rest of your HR work. Candidates browse roles from employers hiring through Dutiva on Dutiva Careers.', 'Recrutez dans le même espace que le reste de votre travail RH. Les candidats parcourent les postes des employeurs qui recrutent avec Dutiva sur Dutiva Carrières.').of(l))}</p><p class="more"><a href="$careersApp" rel="noopener">${esc(careers.name.of(l))}</a></p></li>
</ul>''', // [FR self-authored]
      ),
      _closing(
        l,
        const Msg('Looking for something for yourself?', 'Vous cherchez quelque chose pour vous?'),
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
<p>${esc(const Msg('Dutiva has apps for both. Questions? Write to support@dutiva.ca.', 'Dutiva a des applications pour les deux. Des questions? Écrivez à support@dutiva.ca.').of(l))}</p>
<div class="actions">${button(other.path.of(l), other.label.of(l), primary: true)}${button('mailto:support@dutiva.ca', const Msg('Write to us', 'Nous écrire').of(l))}</div>
</div>
</section>'''; // [FR self-authored]
