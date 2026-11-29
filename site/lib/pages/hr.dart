// Dutiva, the HR product (Dutiva Web; ADR-0019, ADR-0020). Claims follow the
// HR repo's docs/CANONICAL_FACTS.md; ported strings come from its
// src/i18n/messages/landing/ and common.ts.

import '../money.dart';
import '../pricing.dart';
import '../products.dart';
import '../site.dart';
import 'mocks.dart';
import 'pricing.dart';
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
    'Where people looking for work find the roles you post.',
    'Là où les gens qui cherchent un emploi trouvent les postes que vous publiez.',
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

String _plansHtml(Lang l) =>
    '<p class="fine">${esc(previewNote.of(l))}</p>\n'
    '${planCards(l, hrLadder.plans.take(4).toList())}\n'
    '${hrLadder.extras.map((m) => '<p class="fine">${moneyText(m, l)}</p>').join('\n')}\n'
    '<p class="links"><a href="${pricingPath.of(l)}">'
    '${esc(const Msg('See every plan, including Scale and Partner', 'Voir tous les forfaits, dont Scale et Partner').of(l))}' // [FR self-authored]
    '</a></p>';

final hrPage = Page(
  app: 'hr',
  path: hr.path,
  side: Side.organizations,
  serifTitles: true,
  title: const Msg(
    'HR compliance software for Canadian employers | Dutiva',
    // [FR self-authored]
    'Logiciel de conformité RH pour employeurs canadiens | Dutiva',
  ),
  description: const Msg(
    'HR compliance software for employers in Ontario, Quebec and federally regulated '
        'workplaces: jurisdiction-specific guidance and review-ready documents, in English '
        'and French. Dutiva does not provide legal advice.',
    // [FR self-authored]
    'Logiciel de conformité RH pour les employeurs de l’Ontario, du Québec et de '
        'compétence fédérale : des conseils propres à chaque juridiction et des documents '
        'prêts à réviser. Dutiva ne fournit pas de conseils juridiques.',
  ),
  body: (l) {
    final from = const Msg(
      'Paid plans will start at {p} a month. They’re an early preview, so they aren’t on sale '
          'yet.',
      'Les forfaits payants commenceront à {p} par mois. C’est un aperçu : ils ne sont pas '
          'encore en vente.', // [FR self-authored]
    ).of(l).replaceAll('{p}', formatMoney('24', 'CAD', french: l.french, wholeDollars: true));
    return [
      hero(
        l: l,
        aside: mockSvg(l, hrMock),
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
          button(
            const Msg('/pricing', '/fr/tarifs').of(l),
            const Msg('See plans', 'Voir les forfaits').of(l),
          ),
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
              'Ask in your own words. The Advisor tells you which statute applies, not just '
                  'which province.',
              // [FR self-authored]
              'Demandez dans vos propres mots. Le Conseiller vous dit quelle loi s’applique, pas '
                  'seulement quelle province.',
            ),
          ),
          Card(
            Msg('Draft', 'Rédigez'),
            Msg(
              'Pick a bilingual template. It fills itself in from your records, ready for you to '
                  'review.',
              // [FR self-authored]
              'Choisissez un modèle bilingue. Il se remplit à partir de vos dossiers, prêt pour '
                  'votre révision.',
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
      everything(l, [
        section(
          l,
          const Msg(
            'Plans',
            'Forfaits', // [FR self-authored]
          ),
          _plansHtml(l),
          intro: const Msg(
            'No long-term contracts. No setup fees. Cancel anytime. Prices in CAD.',
            'Aucun contrat à long terme. Aucuns frais d’installation. Annulez à tout moment. '
                'Prix en CAD.',
          ),
          id: 'plans',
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
          const Msg('What’s in the workspace', 'Ce que contient l’espace de travail'),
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
                'Keep each person’s record and each case file in one place.',
                // [FR self-authored]
                'Gardez au même endroit le dossier de chaque personne et chaque cas.',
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
                'Step-by-step guides for the HR tasks that keep coming back.',
                // [FR self-authored]
                'Des guides étape par étape pour les démarches RH qui reviennent.',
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
                'A wellbeing register for your organization. It holds nothing about any one person.',
                // [FR self-authored]
                'Un registre du bien-être pour votre organisation. Il ne contient rien sur une '
                    'personne en particulier.',
              ),
            ),
            Card(
              Msg('Hiring', 'Recrutement'),
              Msg(
                'Hire from the same workspace you use for the rest of your HR.',
                // [FR self-authored]
                'Recrutez depuis l’espace que vous utilisez pour le reste de vos RH.',
              ),
            ),
          ]),
          intro: const Msg(
            'Besides what’s below, there are tasks and a calendar, a knowledge base, updates on law '
                'changes, and pages for compensation and analytics.',
            // [FR self-authored]
            'En plus de ce qui suit, vous y trouverez des tâches et un calendrier, une base de '
                'connaissances, les changements législatifs, et des pages pour la rémunération et '
                'l’analytique.',
          ),
          tint: true,
        ),
        careersBand(l),
        section(
          l,
          const Msg('Good to know', 'Bon à savoir'), // [FR self-authored]
          // The disclaimer stands under the hero; here, what the band below
          // the page leaves out: the full legal hub, pricing and the comparisons.
          '<ul class="link-row">${[
            (hrLegal, const Msg('Legal policies, privacy and terms', 'Politiques juridiques, confidentialité et conditions')), // [FR self-authored]
            (const Msg('/pricing', '/fr/tarifs'), const Msg('Full pricing and plan comparison', 'Tarifs complets et comparaison des forfaits')), // [FR self-authored]
            (const Msg('/vs/hrdownloads', '/fr/vs/hrdownloads'), const Msg('Dutiva vs Citation Canada', 'Dutiva face à Citation Canada')),
            (const Msg('/vs/sixfifty', '/fr/vs/sixfifty'), const Msg('Dutiva vs SixFifty', 'Dutiva face à SixFifty')),
          ].map((e) => '<li><a href="${e.$1.of(l)}">${esc(e.$2.of(l))}</a></li>').join()}'
          '</ul>',
        ),
      ]),
      moreFrom(l, hr),
    ].join('\n');
  },
);
