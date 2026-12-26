// The four pages HR's React build used to serve on dutiva.ca, rebuilt here
// in the site's own design (ADR-0027, Amended 2026-11-26): contact, service
// status, the jurisdiction tool and Dutiva Carrières. Like every page here
// they hold no form, set no cookie and run no script of their own: contact
// is an address, status is what the team reports, and the tool is two
// questions answered by following links. Their words are ported from HR's
// React pages (src/i18n/messages/marketing.ts, the jurisdiction tool's
// page and src/pages/careers/) unless marked otherwise.

import '../products.dart';
import '../site.dart';
import 'mocks.dart';
import 'bands.dart' show helpCards;
import 'changes.dart' show longDay;
import 'hr.dart' show hrApp, hrDisclaimer;
import 'parts.dart';

const _helpPath = Chrome.helpPath;

String _mail(String address) => '<a href="mailto:$address">$address</a>';

/// A card whose body may hold links: [inner] is already HTML.
String _card(Lang l, Msg title, String inner) =>
    '<li class="card"><h3>${esc(title.of(l))}</h3>$inner</li>';

String _p(Lang l, Msg text, [String after = '']) => '<p>${esc(text.of(l))}$after</p>';

// --------------------------------------------------------------- contact --

final contactPage = Page(
  path: const Msg('/contact', '/fr/contact'),
  serifTitles: true,
  title: const Msg('Contact | Dutiva', 'Nous joindre | Dutiva'), // [FR self-authored]
  description: const Msg(
    'Write to Dutiva support: no account needed, a written reply in English or French. '
        'Privacy, security and accessibility requests each have their own address.',
    // [FR self-authored]
    'Écrivez au soutien de Dutiva : aucun compte requis, une réponse écrite en français ou en '
        'anglais. Confidentialité, sécurité et accessibilité ont chacune leur adresse.',
  ),
  body: (l) => [
    hero(
      l: l,
      eyebrow: const Msg('Contact', 'Contact'),
      title: const Msg('Contact Dutiva support', 'Joindre le soutien de Dutiva'),
      lead: const [
        Msg(
          'Write to us — no account needed. We reply in writing. Check your app’s help first; '
              'most questions are answered there.',
          // [FR self-authored] (HR's contact intro, without the form)
          'Écrivez-nous — aucun compte requis. Nous répondons par écrit. Consultez d’abord l’aide '
              'de votre application : la plupart des questions y trouvent réponse.',
        ),
      ],
      actions: [
        button(
          'mailto:support@dutiva.ca',
          const Msg('Write to support@dutiva.ca', 'Écrire à support@dutiva.ca').of(l),
          primary: true,
        ),
        button(
          _helpPath.of(l),
          const Msg('Help with each app', 'Aide pour chaque application').of(l),
        ), // [FR self-authored]
      ].join(),
    ),
    '<div class="wrap">${notice(l, const Msg('Please don’t send confidential workplace records, medical information or investigation evidence by email. If we need more, we’ll tell you how to send it securely.', 'N’envoyez pas de dossiers de travail confidentiels, de renseignements médicaux ni d’éléments d’enquête par courriel. S’il nous faut plus, nous vous dirons comment les transmettre de façon sécurisée.'))}</div>', // [FR self-authored]
    section(
      l,
      const Msg('Who to write to', 'À qui écrire'), // [FR self-authored]
      '<ul class="cards">\n${[
        _card(l, const Msg('Questions and support', 'Questions et soutien'), _p(l, const Msg('Product questions, suggestions and anything else: ', 'Questions sur les produits, suggestions et tout le reste : '), _mail('support@dutiva.ca'))), // [FR self-authored]
        _card(l, const Msg('Account or billing', 'Compte ou facturation'), _p(l, const Msg('Locked out or have a billing question? Those need a signed-in account: sign in and use the in-app form, or write to ', 'Accès bloqué ou question de facturation ? Il faut un compte connecté : connectez-vous et utilisez le formulaire dans l’application, ou écrivez à '), '${_mail('support@dutiva.ca')}.')), // [FR self-authored]
        _card(l, const Msg('Privacy requests', 'Demandes de confidentialité'), _p(l, const Msg('To see, correct or delete your information: ', 'Pour consulter, corriger ou supprimer vos renseignements : '), '${_mail('privacy@dutiva.ca')}. <a href="${const Msg('/help/making-a-privacy-request', '/fr/aide/faire-une-demande-de-confidentialite').of(l)}">${esc(const Msg('How a privacy request works', 'Comment fonctionne une demande').of(l))}</a>')), // [FR self-authored]
        _card(l, const Msg('Security concerns', 'Préoccupations de sécurité'), _p(l, const Msg('Found a vulnerability or something that looks wrong: ', 'Une vulnérabilité ou quelque chose d’anormal : '), '${_mail('security@dutiva.ca')}. <a href="${Chrome.securityPath.of(l)}">${esc(Chrome.security.of(l))}</a>')), // [FR self-authored]
        _card(l, const Msg('Accessibility feedback', 'Commentaires sur l’accessibilité'), _p(l, const Msg('A barrier in any Dutiva app or on this site: ', 'Un obstacle dans une application Dutiva ou sur ce site : '), '${_mail('accessibility@dutiva.ca')}.')), // [FR self-authored]
        _card(l, const Msg('Sales or onboarding', 'Ventes ou intégration'), _p(l, const Msg('Questions before you sign up, or help getting your organization started: ', 'Des questions avant de vous inscrire, ou de l’aide pour démarrer : '), '${_mail('sales@dutiva.ca')}.')), // [FR self-authored]
      ].join('\n')}\n</ul>',
      intro: const Msg(
        'We reply in English or French, in the language you write in.',
        // [FR self-authored]
        'Nous répondons en français ou en anglais, dans la langue de votre message.',
      ),
    ),
    section(
      l,
      const Msg('What to include', 'Quoi inclure'), // [FR self-authored]
      lines(l, const [
        Msg(
          'Which app you use, and what you were trying to do.',
          'L’application que vous utilisez et ce que vous tentiez de faire.',
        ), // [FR self-authored]
        Msg(
          'How much it affects you, and whether it’s time-sensitive.',
          'Dans quelle mesure cela vous touche, et si c’est urgent.',
        ), // [FR self-authored]
        Msg(
          'If you’d prefer a scheduled call, say so: we review each request.',
          'Si vous préférez un appel planifié, dites-le : nous examinons chaque demande.',
        ), // [FR self-authored]
      ]),
      intro: const Msg(
        'A few lines help us answer the first time.',
        'Quelques lignes nous aident à répondre du premier coup.',
      ), // [FR self-authored]
    ),
  ].join('\n'),
);

// ------------------------------------------------------------------ help --

/// Help with every app, the header's "Help": each app's own help, and
/// where to write when it isn't enough. HR's Help Centre stays at /help.
final helpHubPage = Page(
  path: Chrome.helpPath,
  serifTitles: true,
  title: const Msg(
    'Help with every Dutiva app | Dutiva',
    'Aide pour chaque application Dutiva | Dutiva',
  ), // [FR self-authored]
  description: const Msg(
    'Where to get help with each Dutiva app — Personnel, Santé, Investissement, Carrières, '
        'Archive, Communication, Gestion and Contrôle — and how to reach a person when you need one.',
    'Où trouver de l’aide pour chaque application Dutiva — Personnel, Santé, Investissement, '
        'Carrières, Archive, Communication, Gestion et Contrôle — et comment joindre une personne.',
  ), // [FR self-authored]
  body: (l) => [
    hero(
      l: l,
      eyebrow: const Msg('Help', 'Aide'),
      title: const Msg('Help with every Dutiva app', 'De l’aide pour chaque application Dutiva'),
      lead: const [
        Msg(
          'Each app has its own help and its own account. Find yours below; if it doesn’t answer '
              'your question, write to us.',
          'Chaque application a sa propre aide et son propre compte. Trouvez la vôtre ci-dessous; '
              'si elle ne répond pas à votre question, écrivez-nous.',
        ),
      ],
      actions: [
        button(
          'mailto:support@dutiva.ca',
          const Msg('Write to support@dutiva.ca', 'Écrire à support@dutiva.ca').of(l),
          primary: true,
        ),
        button(
          const Msg('/contact', '/fr/contact').of(l),
          const Msg('Other ways to reach us', 'Autres façons de nous joindre').of(l),
        ),
      ].join(),
    ),
    section(l, const Msg('Find your app', 'Trouvez votre application'), helpCards(l)),
  ].join('\n'),
); // [FR self-authored] (the page's words)

// ---------------------------------------------------------------- status --

/// The team's own report, by hand: this page checks nothing itself. Update
/// [statusAsOf] with every change.
const statusAsOf = '2026-11-26';

const _services = [
  Msg('Platform', 'Plateforme'),
  Msg('Ellis (AI assistant)', 'Ellis (assistante IA)'),
  Msg('HR documents', 'Documents RH'),
  Msg('Support', 'Soutien'),
];

const _operational = Msg('Operational', 'Opérationnel');

final statusPage = Page(
  app: 'hr',
  path: const Msg('/status', '/fr/etat'),
  serifTitles: true,
  title: const Msg('Service status | Dutiva', 'État des services | Dutiva'),
  description: const Msg(
    'The current status of Dutiva’s HR services, self-reported by our team: the platform, '
        'Ellis, HR documents and support.',
    // [FR self-authored]
    'L’état actuel des services RH de Dutiva, déclaré par notre équipe : la plateforme, '
        'Ellis (assistante IA), les documents RH et le soutien.',
  ),
  body: (l) {
    final rows = _services
        .map(
          (s) =>
              '<li><span>${esc(s.of(l))}</span>'
              '<span class="status ok">${esc(_operational.of(l))}</span></li>',
        )
        .join('\n');
    final asOf = Msg(
      'Last updated by our team on ${longDay(statusAsOf, Lang.en)}.',
      'Mis à jour par notre équipe le ${longDay(statusAsOf, Lang.fr)}.', // [FR self-authored]
    );
    return [
      hero(
        l: l,
        eyebrow: const Msg('Status', 'État'),
        title: const Msg('Service status', 'État des services'),
        lead: const [
          Msg(
            'The current status of Dutiva’s services. Self-reported by our team. For help with a '
                'specific issue, contact support.',
            'L’état actuel des services de Dutiva, déclaré par notre équipe. Pour de l’aide sur '
                'un problème précis, communiquez avec le soutien.',
          ),
        ],
      ),
      '''<section class="band"><div class="wrap narrow">
<div class="card status-board">
<p class="status-all"><span class="status ok">${esc(const Msg('All systems operational', 'Tous les systèmes sont opérationnels').of(l))}</span></p>
<ul class="status-list">
$rows
</ul>
<p class="fine">${esc(asOf.of(l))}</p>
</div>
<p class="fine">${esc(const Msg('This page doesn’t check our services itself: we update it by hand when something changes. It covers Dutiva Personnel; Communication, Gestion, Contrôle and Archive aren’t covered yet.', 'Cette page ne vérifie pas elle-même nos services : nous la mettons à jour à la main lorsque quelque chose change. Elle couvre Dutiva Personnel; Communication, Gestion, Contrôle et Archive n’y figurent pas encore.').of(l))}</p>
<div class="actions">${button(const Msg('/contact', '/fr/contact').of(l), const Msg('Contact Dutiva support', 'Joindre le soutien de Dutiva').of(l))}</div>
</div></section>''', // [FR self-authored] (the note and the date)
    ].join('\n');
  },
);

// ---------------------------------------------------- jurisdiction tool --

class _Result {
  const _Result(this.id, this.statute, this.why, this.source, this.url);
  final String id;
  final Msg statute;
  final Msg why;
  final Msg source;
  final Msg url;
}

const _provincial = Msg(
  'Employers that are not federally regulated are governed by the employment standards of the '
      'province where the employee primarily works.',
  'Les employeurs qui ne sont pas sous réglementation fédérale sont régis par les normes d’emploi '
      'de la province où l’employé travaille principalement.',
);

final _results = [
  const _Result(
    'federal',
    Msg(
      'Canada Labour Code, Part III (Standard Hours, Wages, Vacations and Holidays)',
      'Code canadien du travail, partie III (heures normales de travail, salaires, congés et '
          'jours fériés)',
    ),
    Msg(
      'Federally regulated undertakings are governed by the Canada Labour Code, not by '
          'provincial employment standards. The federal jurisdiction applies regardless of the '
          'province where the employee works.',
      'Les entreprises sous réglementation fédérale sont régies par le Code canadien du travail, '
          'et non par les normes d’emploi provinciales. La compétence fédérale s’applique quelle '
          'que soit la province où l’employé travaille.',
    ),
    Msg(
      'Canada Labour Code (Part III) — Justice Canada',
      'Code canadien du travail (partie III) — Justice Canada',
    ),
    Msg(
      'https://laws-lois.justice.gc.ca/eng/acts/L-2/index.html',
      'https://laws-lois.justice.gc.ca/fra/lois/L-2/index.html',
    ),
  ),
  _Result(
    'ontario',
    const Msg(
      'Employment Standards Act, 2000 (Ontario)',
      'Loi de 2000 sur les normes d’emploi (Ontario)',
    ),
    Msg(
      '${_provincial.en} For Ontario, that is the ESA.',
      '${_provincial.fr} Pour l’Ontario, il s’agit de la Loi de 2000 sur les normes d’emploi.',
    ),
    const Msg(
      'Employment Standards Act, 2000 — Ontario.ca',
      'Loi de 2000 sur les normes d’emploi — Ontario.ca',
    ),
    // S.O. 2000, c. 41 (HR's page linked 00e14, another statute).
    const Msg(
      'https://www.ontario.ca/laws/statute/00e41',
      'https://www.ontario.ca/fr/lois/loi/00e41',
    ),
  ),
  _Result(
    'quebec',
    const Msg('Act respecting labour standards (Quebec)', 'Loi sur les normes du travail (Québec)'),
    Msg(
      '${_provincial.en} For Quebec, that is the Act respecting labour standards (LNT).',
      '${_provincial.fr} Pour le Québec, il s’agit de la Loi sur les normes du travail (LNT).',
    ),
    const Msg(
      'Act respecting labour standards — LégisQuébec',
      'Loi sur les normes du travail — LégisQuébec',
    ),
    const Msg(
      'https://www.legisquebec.gouv.qc.ca/en/document/cs/N-1.1',
      'https://www.legisquebec.gouv.qc.ca/fr/document/lc/N-1.1',
    ),
  ),
];

String _step(Lang l, String id, int n, Msg prompt, List<(Msg, String)> answers) {
  final of = const Msg('Question {n} of 2', 'Question {n} sur 2').of(l).replaceAll('{n}', '$n');
  final links = answers
      .map((a) => '<li><a class="btn" href="#${a.$2}">${esc(a.$1.of(l))}</a></li>')
      .join();
  return '<li class="card tool-step" id="$id"><p class="kicker">${esc(of)}</p>'
      '<p class="tool-prompt">${esc(prompt.of(l))}</p><ul class="tool-answers">$links</ul></li>';
}

String _again(Lang l) =>
    '<p><a class="back" href="#q1">${esc(const Msg('Start over', 'Recommencer').of(l))}</a></p>';

String _result(Lang l, _Result r) {
  String row(Msg term, String value) => '<div><dt>${esc(term.of(l))}</dt><dd>$value</dd></div>';
  return '<section class="card tool-result" id="${r.id}" aria-labelledby="${r.id}-h">'
      '<h2 id="${r.id}-h">${esc(const Msg('Likely applicable jurisdiction', 'Compétence probablement applicable').of(l))}</h2>'
      '<dl class="facts">'
      '${row(const Msg('Applicable statute', 'Loi applicable'), esc(r.statute.of(l)))}'
      '${row(const Msg('Why', 'Pourquoi'), esc(r.why.of(l)))}'
      '${row(const Msg('Official source', 'Source officielle'), '<a href="${esc(r.url.of(l))}" rel="noopener">${esc(r.source.of(l))}</a>')}'
      '</dl>${_again(l)}</section>';
}

final jurisdictionPage = Page(
  app: 'hr',
  path: const Msg('/tools/jurisdiction-check', '/fr/outils/verification-juridiction'),
  side: Side.organizations,
  serifTitles: true,
  title: const Msg(
    'Which employment standards jurisdiction applies? — Free tool | Dutiva',
    'Quelle compétence en matière de normes d’emploi s’applique ? — Outil gratuit | Dutiva',
  ),
  description: const Msg(
    'Two questions to find whether Ontario (ESA), Quebec (LNT) or federal (Canada Labour Code) '
        'employment standards likely apply, with a link to the official text.',
    // [FR self-authored]
    'Deux questions pour savoir si les normes d’emploi de l’Ontario (LNE), du Québec (LNT) ou '
        'du fédéral (Code canadien du travail) s’appliquent probablement, avec le texte officiel.',
  ),
  body: (l) => [
    hero(
      l: l,
      eyebrow: const Msg('Free tool', 'Outil gratuit'),
      title: const Msg(
        'Which employment standards jurisdiction applies to your employee?',
        'Quelle compétence en matière de normes d’emploi s’applique à votre employé ?',
      ),
      lead: const [
        // HR's intro said "three questions"; its third (the workplace language
        // in Quebec) changed no answer, so it is left out.
        Msg(
          'Answer two questions to find whether Ontario (ESA), Quebec (LNT), or federal (Canada '
              'Labour Code) employment standards likely apply. This tool names the statute and '
              'links to the official text — it does not state notice periods, thresholds, or '
              'deadlines, because those vary by fact pattern and go stale.',
          'Répondez à deux questions pour déterminer si les normes d’emploi de l’Ontario (LNE), '
              'du Québec (LNT) ou du fédéral (Code canadien du travail) s’appliquent probablement. '
              'Cet outil nomme la loi et renvoie au texte officiel — il n’indique pas les préavis, '
              'les seuils ni les échéances, car ils varient selon les faits et se périment.',
        ),
      ],
    ),
    '''<section class="band"><div class="wrap narrow tool">
<ol class="tool-steps">
${_step(l, 'q1', 1, const Msg('Is the employer a federally regulated undertaking — such as a bank, airline, railway, telecom, interprovincial or international trucking company, radio/TV broadcaster or Crown corporation?', 'L’employeur est-il une entreprise sous réglementation fédérale — par exemple une banque, une compagnie aérienne, une entreprise ferroviaire, une entreprise de télécommunications, une entreprise de camionnage interprovincial ou international, un radiodiffuseur ou une société d’État ?'), [(const Msg('Yes, federally regulated', 'Oui, réglementation fédérale'), 'federal'), (const Msg('No, or not sure', 'Non, ou pas certain'), 'q2')])}
${_step(l, 'q2', 2, const Msg('In which province does the employee primarily work?', 'Dans quelle province l’employé travaille-t-il principalement ?'), [(const Msg('Ontario', 'Ontario'), 'ontario'), (const Msg('Quebec', 'Québec'), 'quebec'), (const Msg('Another province or territory', 'Une autre province ou un territoire'), 'other')])}
</ol>
${_results.map((r) => _result(l, r)).join('\n')}
<section class="card tool-result" id="other" aria-labelledby="other-h">
<h2 id="other-h">${esc(const Msg('Outside Dutiva’s current scope', 'Hors du champ actuel de Dutiva').of(l))}</h2>
<p>${esc(const Msg('Dutiva currently supports Ontario, Quebec and federally regulated workplaces. For other provinces or territories, consult the employment standards of the province where the employee primarily works.', 'Dutiva prend actuellement en charge l’Ontario, le Québec et les milieux de travail sous réglementation fédérale. Pour les autres provinces ou territoires, consultez les normes d’emploi de la province où l’employé travaille principalement.').of(l))}</p>
${_again(l)}
</section>
</div></section>''',
    '<div class="wrap narrow">${notice(l, hrDisclaimer)}</div>',
    section(
      l,
      const Msg('Take it further with Dutiva', 'Allez plus loin avec Dutiva'),
      '<div class="actions">${button(hr.pricingPath.of(l), const Msg('See plans', 'Voir les forfaits').of(l), primary: true)}</div>',
      intro: const Msg(
        'Once you know which law applies, Dutiva can help with the rest: templates for your '
            'jurisdiction, filled from your records, tasks and a calendar for your HR work, and '
            'Ellis for your questions. You review everything, and none of it is legal '
            'advice.',
        'Une fois la loi applicable connue, Dutiva peut vous aider pour la suite : des modèles '
            'propres à votre compétence, remplis à partir de vos dossiers, des tâches et un '
            'calendrier pour votre travail RH, et Ellis pour vos questions. Vous révisez '
            'tout, et rien de cela n’est un avis juridique.',
      ),
      tint: true,
    ),
  ].join('\n'),
);

// --------------------------------------------------------------- careers --

final careersPage = Page(
  app: 'careers',
  path: careers.path,
  side: Side.you,
  serifTitles: true,
  title: const Msg(
    'Dutiva Carrières — job openings from Canadian employers',
    // [FR self-authored]
    'Dutiva Carrières — offres d’emploi d’employeurs canadiens',
  ),
  description: const Msg(
    'Find jobs with Canadian employers hiring through Dutiva. Create a free candidate '
        'profile once and apply, in English or French.',
    // [FR self-authored]
    'Trouvez un emploi chez des employeurs canadiens qui recrutent avec Dutiva. Créez un '
        'profil candidat gratuit une fois et postulez, en français ou en anglais.',
  ),
  body: (l) => [
    hero(
      l: l,
      aside: mockSvg(l, careersMock),
      eyebrow: sideAndStatus(careers),
      title: const Msg(
        'Find the next chapter of your career',
        'Trouvez le prochain chapitre de votre carrière',
      ),
      lead: const [
        Msg(
          'Browse open positions from Canadian employers hiring through Dutiva.',
          'Parcourez les postes ouverts des employeurs canadiens qui recrutent avec Dutiva.',
        ),
      ],
      actions: [
        button(
          careersApp,
          const Msg('Browse open roles', 'Parcourir les postes ouverts').of(l),
          primary: true,
        ),
        button(
          '#hiring',
          const Msg('Hiring? Post a role', 'Vous embauchez ? Publiez une offre').of(l),
        ),
        productPlansLink(l, careers),
      ].join(),
    ),
    section(
      l,
      const Msg('How it works', 'Comment ça marche'),
      cards(l, numbered: true, const [
        Card(
          Msg('Browse', 'Parcourez'), // [FR self-authored]
          Msg(
            'Browse every open role from employers hiring through Dutiva — no account needed to '
                'look.',
            'Parcourez chaque poste ouvert des employeurs qui recrutent avec Dutiva — aucun compte '
                'requis pour consulter.',
          ),
        ),
        Card(
          Msg('Create a profile', 'Créez un profil'), // [FR self-authored]
          Msg(
            'Create a free candidate profile once; reuse it for every application.',
            'Créez un profil candidat gratuit une fois; réutilisez-le pour chaque candidature.',
          ),
        ),
        Card(
          Msg('Apply', 'Postulez'), // [FR self-authored]
          Msg(
            'Optional AI tools can tailor your resume, draft a cover letter and help you prep '
                'for interviews.',
            'Des outils IA optionnels peuvent adapter votre CV, rédiger une lettre de présentation '
                'et vous aider à préparer vos entrevues.',
          ),
        ),
      ]),
      intro: const Msg(
        'Dutiva Carrières is the public job board for employers hiring through Dutiva — candidates '
            'see the same active postings the hiring team publishes.',
        'Dutiva Carrières est le tableau public d’offres d’emploi des employeurs qui recrutent '
            'avec Dutiva — les candidats voient les mêmes offres actives que l’équipe de '
            'recrutement publie.',
      ),
    ),
    section(
      l,
      const Msg('Hiring?', 'Vous embauchez ?'),
      '<div class="actions">${button(hr.path.of(l), const Msg('Post a role with Dutiva', 'Publier une offre avec Dutiva').of(l))}'
      '${button(hrApp, const Msg('Sign in to your workspace', 'Se connecter à votre espace').of(l))}</div>', // [FR self-authored]
      intro: const Msg(
        'Employers post roles from Dutiva’s HR workspace, where the rest of their hiring lives.',
        'Les employeurs publient leurs offres depuis l’espace RH de Dutiva, où se trouve le reste '
            'de leur recrutement.', // [FR self-authored]
      ),
      id: 'hiring',
      tint: true,
    ),
    moreFrom(l, careers),
  ].join('\n'),
);
