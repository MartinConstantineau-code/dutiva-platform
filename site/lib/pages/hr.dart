// Dutiva, the HR product (Dutiva Web; ADR-0019, ADR-0020). Claims follow the
// HR repo's docs/CANONICAL_FACTS.md; ported strings come from its
// src/i18n/messages/landing/ and common.ts.

import '../money.dart';
import '../products.dart';
import '../site.dart';
import 'parts.dart';

/// HR's web app: sign in, then create or join the organization (ADR-0020),
/// at hr.dutiva.ca/app (ADR-0027).
final hrApp = hr.app!;

/// HR's legal hub, carried onto this site (hr_pages.dart, ADR-0027).
const hrLegal = Msg('/legal', '/fr/juridique');

/// The Careers band: HR's own words for its job board (src/seo/routes.ts,
/// `careers`), pointing at the Careers app (ADR-0026).
String careersBand(Lang l) => section(
  l,
  const Msg('Dutiva Careers', 'Dutiva Carrières'),
  '<p>${esc(const Msg('Browse open roles from Canadian employers hiring through Dutiva. Create a candidate profile and apply with optional AI-assisted resume and interview tools.', 'Parcourez les postes ouverts d’employeurs canadiens via Dutiva. Créez un profil et postulez avec des outils IA optionnels pour le CV et l’entretien.').of(l))}</p>'
  '<div class="actions">${button(careersApp, const Msg('Browse open roles', 'Parcourir les postes ouverts').of(l))}</div>', // [FR self-authored]
  intro: const Msg(
    'The other side of hiring: where people looking for work find you.',
    'L’autre côté du recrutement : là où les gens qui cherchent un emploi vous trouvent.',
  ), // [FR self-authored]
  id: 'careers',
);

/// HR's standing disclaimer (common.ts `disclaimer`), never retyped.
const hrDisclaimer = Msg(
  'Dutiva provides practical HR workflow support and compliance-oriented guidance. '
      'It does not provide legal advice.',
  'Dutiva offre un soutien pratique aux flux de travail RH et des conseils axés sur la '
      'conformité. Il ne fournit pas de conseils juridiques.',
);

class _Plan {
  const _Plan(this.name, this.cad, this.forWhom, this.features);
  final Msg name;

  /// Monthly price in CAD, as an exact decimal.
  final String cad;
  final Msg forWhom;
  final List<Msg> features;
}

const _plans = [
  _Plan(
    Msg('Free', 'Gratuit'),
    '0',
    Msg(
      'For evaluation and very small employers.',
      'Pour l’évaluation et les très petits employeurs.',
    ),
    [
      Msg('1 user, 5 active employees', '1 utilisateur, 5 employés actifs'),
      Msg('20 Advisor replies / month', '20 réponses du Conseiller / mois'),
      Msg(
        'Help Centre and email (2 business days)',
        'Centre d’aide et courriel (2 jours ouvrables)',
      ),
      Msg(
        'Waitlist — limited capacity once a seat opens. Free access lasts 3 months. '
            'It may be extended after that.',
        'Liste d’attente — capacité limitée dès qu’une place se libère. L’accès gratuit '
            'dure 3 mois. Il pourrait être prolongé par la suite.',
      ),
    ],
  ),
  _Plan(
    Msg('Starter', 'Starter'),
    '24',
    Msg(
      'For an owner-managed microbusiness.',
      'Pour une microentreprise gérée par le propriétaire.',
    ),
    [
      Msg('2 users, 10 active employees', '2 utilisateurs, 10 employés actifs'),
      Msg('80 Advisor replies / month', '80 réponses du Conseiller / mois'),
      Msg(
        'Email support — paid tickets first',
        'Soutien par courriel — billets payants en premier',
      ),
    ],
  ),
  _Plan(
    Msg('Growth', 'Growth'),
    '49',
    Msg(
      'For a growing small business that needs repeatable HR processes.',
      'Pour une PME en croissance qui a besoin de processus RH répétables.',
    ),
    [
      Msg('5 users, 50 active employees', '5 utilisateurs, 50 employés actifs'),
      Msg('200 Advisor replies / month', '200 réponses du Conseiller / mois'),
      Msg('Operational dashboard and analytics', 'Tableau de bord opérationnel et analytique'),
    ],
  ),
  _Plan(
    Msg('Professional', 'Professional'),
    '99',
    Msg(
      'For an established SMB with multiple managers or more complex HR activity.',
      'Pour une PME établie avec plusieurs gestionnaires ou une activité RH plus complexe.',
    ),
    [
      Msg('10 users, 100 active employees', '10 utilisateurs, 100 employés actifs'),
      Msg('400 Advisor replies / month', '400 réponses du Conseiller / mois'),
      Msg('Scheduled onboarding call', 'Appel d’accueil planifié'),
    ],
  ),
];

String _plansHtml(Lang l) {
  const perMonth = Msg('/mo', '/mois');
  final items = _plans
      .map((p) {
        final price =
            '${esc(formatMoney(p.cad, 'CAD', french: l.french))}'
            '<span class="per">${esc(perMonth.of(l))}</span>';
        return '''<li class="card plan">
<h3>${esc(p.name.of(l))}</h3>
<p class="price">$price</p>
<p>${esc(p.forWhom.of(l))}</p>
${lines(l, p.features)}
</li>''';
      })
      .join('\n');
  final packs =
      const Msg(
            'Extra Advisor replies: 50 for {a}, or 200 for {b}.',
            'Réponses supplémentaires du Conseiller : 50 pour {a}, ou 200 pour {b}.',
          ) // [FR self-authored]
          .of(l)
          .replaceAll('{a}', formatMoney('5', 'CAD', french: l.french))
          .replaceAll('{b}', formatMoney('15', 'CAD', french: l.french));
  return '<ul class="cards plans">\n$items\n</ul>\n<p class="fine">${esc(packs)}</p>';
}

final hrPage = Page(
  path: hr.path,
  side: Side.organizations,
  serifTitles: true,
  title: const Msg(
    'Dutiva — HR compliance support for Canadian employers',
    'Dutiva — Soutien à la conformité RH pour les employeurs canadiens',
  ),
  description: const Msg(
    'HR compliance software for employers in Ontario, Quebec and federally regulated '
        'workplaces: jurisdiction-specific guidance and review-ready documents, in English '
        'and French. Dutiva does not provide legal advice.',
    // [FR self-authored]
    'Conformité RH pour les employeurs de l’Ontario, du Québec et des milieux sous '
        'réglementation fédérale : des conseils propres à chaque juridiction et des documents '
        'prêts à réviser. Dutiva ne fournit pas de conseils juridiques.',
  ),
  body: (l) {
    final from = const Msg(
      'Paid plans start at {p} a month.',
      'Les forfaits payants commencent à {p} par mois.',
    ).of(l).replaceAll('{p}', formatMoney('24', 'CAD', french: l.french));
    return [
      hero(
        l: l,
        mark: null,
        eyebrow: sideAndStatus(hr),
        title: const Msg(
          'HR answers for Canadian employers, and the documents to go with them.',
          // [FR self-authored]
          'Des réponses RH pour les employeurs canadiens, et les documents qui vont avec.',
        ),
        lead: [
          const Msg(
            'Ask an HR question, get grounded guidance, and leave with a document ready for '
                'review. In English and French, with a person to talk to when you need one.',
            // [FR self-authored] (the second sentence: HR's "human support on demand")
            'Posez une question RH, obtenez des conseils ancrés dans les lois applicables et '
                'repartez avec un document prêt à réviser. En français et en anglais, avec une '
                'personne à qui parler au besoin.',
          ),
          Msg(from, from),
        ],
        actions: [
          button(
            hrApp,
            const Msg('Create your workspace', 'Créer votre espace de travail').of(l),
            primary: true,
          ),
          button(hrApp, const Msg('Sign in', 'Se connecter').of(l)),
          button('#plans', const Msg('See plans', 'Voir les forfaits').of(l)),
        ].join(),
      ),
      '<div class="wrap">${notice(l, hrDisclaimer)}</div>',
      section(
        l,
        const Msg('How it works', 'Comment ça marche'), // [FR self-authored]
        cards(numbered: true, l, const [
          Card(
            Msg('Ask', 'Demandez'),
            Msg(
              'Put your question in plain words. The Advisor names the statute, not just the '
                  'province.',
              // [FR self-authored]
              'Posez votre question en mots simples. Le Conseiller nomme la loi, pas seulement '
                  'la province.',
            ),
          ),
          Card(
            Msg('Draft', 'Rédigez'),
            Msg(
              'Pick a bilingual template. It fills from your records, ready for your review.',
              // [FR self-authored]
              'Choisissez un modèle bilingue. Il se remplit à partir de vos dossiers, prêt à '
                  'réviser.',
            ),
          ),
          Card(
            Msg('Keep the record', 'Gardez la trace'),
            Msg(
              'Export it to Word or PDF, sign it in the app, and keep it with the person’s file.',
              // [FR self-authored]
              'Exportez-le en Word ou en PDF, signez-le dans l’application et gardez-le au '
                  'dossier de la personne.',
            ),
          ),
        ]),
      ),
      section(
        l,
        const Msg('Who it’s for', 'Pour qui'),
        lines(l, const [
          Msg(
            'Employers in Ontario (Employment Standards Act, 2000), Quebec (Act respecting '
                'labour standards) and federally regulated workplaces (Canada Labour Code, '
                'Part III).',
            // [FR self-authored]
            'Les employeurs de l’Ontario (Loi de 2000 sur les normes d’emploi), du Québec '
                '(Loi sur les normes du travail) et des milieux de travail sous réglementation '
                'fédérale (Code canadien du travail, partie III).',
          ),
          Msg(
            'Not for US employers. Not a payroll processor. Not an enterprise HRIS replacement.',
            'Pas pour les employeurs américains. Pas un processeur de paie. Pas un '
                'remplacement de SIRH d’entreprise.',
          ),
        ]),
      ),
      section(
        l,
        const Msg('Everything in the workspace', 'Tout ce que contient l’espace de travail'),
        cards(l, const [
          Card(
            Msg('AI Advisor', 'Conseiller IA'),
            Msg(
              'Ask an HR question. The Advisor names the statute, not just the province, and '
                  'can draft the next step for your review.',
              // [FR self-authored]
              'Posez une question RH. Le Conseiller nomme la loi, pas seulement la province, '
                  'et peut rédiger la prochaine étape pour que vous la révisiez.',
            ),
          ),
          Card(
            Msg('Documents', 'Documents'),
            Msg(
              'Bilingual templates filled from your records, exported to Word or PDF, and '
                  'signed in the app.',
              // [FR self-authored]
              'Des modèles bilingues remplis à partir de vos dossiers, exportés en Word ou en '
                  'PDF, et signés dans l’application.',
            ),
          ),
          Card(
            Msg('People & Case Files', 'Personnel et dossiers'),
            Msg(
              'Each person’s record and each case, kept in one place.',
              // [FR self-authored]
              'Le dossier de chaque personne et chaque cas, au même endroit.',
            ),
          ),
          Card(
            Msg('Policies and compliance', 'Politiques et conformité'), // [FR self-authored]
            Msg(
              'Keep your policies together and see a compliance score for your organization.',
              // [FR self-authored]
              'Gardez vos politiques ensemble et voyez un score de conformité pour votre '
                  'organisation.',
            ),
          ),
          Card(
            Msg('Workflows', 'Processus'),
            Msg(
              'Guided, step-by-step workflows for recurring HR processes.',
              // [FR self-authored]
              'Des processus guidés, étape par étape, pour les démarches RH récurrentes.',
            ),
          ),
          Card(
            Msg('Message log', 'Journal des messages'),
            Msg(
              'A record of what was said to whom, and when. Dutiva does not send messages for '
                  'you.',
              // [FR self-authored]
              'Une trace de ce qui a été dit, à qui et quand. Dutiva n’envoie pas de messages '
                  'à votre place.',
            ),
          ),
          Card(
            Msg('Wellbeing', 'Bien-être'),
            Msg(
              'A wellbeing register that holds no information about individuals.',
              // [FR self-authored]
              'Un registre du bien-être qui ne contient aucune information sur les personnes.',
            ),
          ),
          Card(
            Msg('Hiring', 'Recrutement'),
            Msg(
              'Hiring in the same workspace as the rest of your HR work.',
              // [FR self-authored]
              'Le recrutement dans le même espace que le reste de votre travail RH.',
            ),
          ),
        ]),
        intro: const Msg(
          'Also: tasks and calendar, knowledge and law changes, compensation and analytics.',
          // [FR self-authored]
          'Aussi : tâches et calendrier, connaissances et changements législatifs, '
              'rémunération et analytique.',
        ),
        tint: true,
      ),
      section(
        l,
        const Msg(
          'Plans that grow with your HR work',
          'Des forfaits qui suivent vos RH', // [FR self-authored]
        ),
        _plansHtml(l),
        intro: const Msg(
          'No long-term contracts. No setup fees. Cancel anytime. Prices in CAD.',
          'Aucun contrat à long terme. Aucuns frais d’installation. Annulez à tout moment. '
              'Prix en CAD.',
        ),
        id: 'plans',
      ),
      careersBand(l),
      section(
        l,
        const Msg('Good to know', 'Bon à savoir'), // [FR self-authored]
        '${notice(l, hrDisclaimer)}'
        '<p><a href="${hrLegal.of(l)}">${esc(const Msg('Legal policies, privacy and terms', 'Politiques juridiques, confidentialité et conditions').of(l))}</a>' // [FR self-authored]
        ' · <a href="${const Msg('/pricing', '/fr/tarifs').of(l)}">${esc(const Msg('Full pricing and plan comparison', 'Tarifs complets et comparaison des forfaits').of(l))}</a>' // [FR self-authored]
        ' · <a href="${const Msg('/help', '/fr/aide').of(l)}">${esc(const Msg('Help Centre', 'Centre d’aide').of(l))}</a>'
        ' · <a href="mailto:support@dutiva.ca">support@dutiva.ca</a></p>',
      ),
      moreFrom(l, hr),
    ].join('\n');
  },
);
