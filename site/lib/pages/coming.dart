// The three products in development: Dutiva Press (ADR-0022), Dutiva Ops
// (ADR-0023) and Dutiva Sentinel (ADR-0024). Each is being built and is not
// open yet: the pages say what it will be from its fact sheet, in the
// future tense where it is not built, with no date, no price and no
// waitlist (none exists). Claims follow each repo's docs/FACTS.md.

import '../products.dart';
import '../site.dart';
import 'parts.dart';

const _status = Msg(
  'It is being built and is not open yet. There is no date to share.',
  // [FR self-authored]
  'L’application est en cours de construction et n’est pas encore ouverte. Aucune date '
      'n’est fixée.',
);

const _selfServe = Msg(
  'When it opens, any organization will be able to sign up, set up and invite its team '
      'without talking to anyone at Dutiva.',
  // [FR self-authored]
  'À son ouverture, toute organisation pourra s’inscrire, se configurer et inviter son équipe '
      'sans parler à qui que ce soit chez Dutiva.',
);

String _contact(Lang l, Product p) {
  final subject = Uri.encodeComponent(p.name.of(l));
  return '<p>${esc(const Msg('Questions? Write to ', 'Des questions ? Écrivez à ').of(l))}' // [FR self-authored]
      '<a href="mailto:support@dutiva.ca?subject=$subject">support@dutiva.ca</a>.</p>';
}

String _statusBlock(Lang l, Product p, Msg disclaimer) => section(
  l,
  const Msg('Where it stands', 'Où en est le projet'), // [FR self-authored]
  '${lines(l, [_status, p.previewNote!, _selfServe])}'
  '<div class="actions">${_tryButton(l, p, primary: false)}</div>'
  '${notice(l, disclaimer)}${_contact(l, p)}',
);

/// The way into the product's early testing build (the founder, 2026-11-25).
String _tryButton(Lang l, Product p, {bool primary = true}) => button(
  p.app!,
  const Msg('Try the testing build', 'Essayer la version d’essai').of(l), // [FR self-authored]
  primary: primary,
);

String _hero(Lang l, Product p, Msg title, List<Msg> lead) => hero(
  l: l,
  eyebrow: sideAndStatus(p),
  title: title,
  lead: lead,
  actions:
      _tryButton(l, p) +
      button(
        'mailto:support@dutiva.ca?subject=${Uri.encodeComponent(p.name.of(l))}',
        const Msg('Write to us', 'Nous écrire').of(l), // [FR self-authored]
      ),
);

// ------------------------------------------------------------------ Press --

/// Press's standing disclaimer (FACTS.md), near every call to action.
const pressDisclaimer = Msg(
  'Dutiva Press is a planning and tracking desk. It records what you intend to publish — it '
      'never posts, sends, or publishes anything on its own.',
  'Dutiva Press est un bureau de planification et de suivi. Il consigne ce que vous comptez '
      'publier — il ne publie, n’envoie ni ne diffuse rien lui-même.',
);

final pressPage = Page(
  app: 'press',
  path: press.path,
  side: Side.organizations,
  serifTitles: true,
  title: const Msg(
    'Dutiva Press — a press desk for your organization (in development)',
    'Dutiva Press — un bureau de presse pour votre organisation (en développement)', // [FR self-authored]
  ),
  description: const Msg(
    'A self-serve press desk: campaigns, an English and French release studio, media contacts '
        'and pitches, coverage tracking, a public newsroom, and Paige, its assistant. In '
        'development.',
    // [FR self-authored]
    'Un bureau de presse en libre-service : campagnes, studio de communiqués en français et en '
        'anglais, contacts médias et démarches, suivi des retombées, salle de presse publique, '
        'et Paige, son assistante. En développement.',
  ),
  body: (l) => [
    _hero(
      l,
      press,
      const Msg(
        'A press desk for your organization, in English and French.',
        'Un bureau de presse pour votre organisation, en français et en anglais.', // [FR self-authored]
      ),
      const [
        Msg(
          'Plan campaigns, write releases in both languages, keep your media contacts and pitches, '
              'and track the coverage that follows. Paige, the desk’s assistant, drafts alongside '
              'you.',
          // [FR self-authored]
          'Planifiez vos campagnes, rédigez vos communiqués dans les deux langues, gardez vos '
              'contacts médias et vos démarches, et suivez les retombées. Paige, l’assistante du '
              'bureau, rédige avec vous.',
        ),
      ],
    ),
    '<div class="wrap">${notice(l, pressDisclaimer)}</div>',
    section(
      l,
      const Msg('What will be on the desk', 'Ce que contiendra le bureau'), // [FR self-authored]
      cards(l, const [
        Card(
          Msg('Plan', 'Plan'),
          Msg(
            'Campaigns and the editorial calendar.',
            'Les campagnes et le calendrier éditorial.',
          ), // [FR self-authored]
        ),
        Card(
          Msg('Studio', 'Studio'),
          Msg(
            'Content, press releases and press-kit assets, in English and French.',
            // [FR self-authored]
            'Contenus, communiqués et éléments de dossier de presse, en français et en anglais.',
          ),
        ),
        Card(
          Msg('Media', 'Médias'), // [FR self-authored]
          Msg(
            'Contacts, outlets, lists and pitches.',
            'Contacts, médias, listes et démarches.',
          ), // [FR self-authored]
        ),
        Card(
          Msg('Signal', 'Signal'),
          Msg(
            'Coverage and keywords you track, checks of what one configured AI model answers, '
                'and a report for the period.',
            // [FR self-authored]
            'Les retombées et les mots-clés que vous suivez, des vérifications de ce que répond '
                'un modèle d’IA configuré, et un rapport pour la période.',
          ),
        ),
        Card(
          Msg('Newsroom', 'Salle de presse'),
          Msg(
            'One public newsroom per organization. A release appears there only when a person '
                'marks it published.',
            // [FR self-authored]
            'Une salle de presse publique par organisation. Un communiqué n’y paraît que '
                'lorsqu’une personne le marque comme publié.',
          ),
        ),
        Card(
          Msg('Paige', 'Paige'),
          Msg(
            'Paige drafts and suggests. The decisions stay with you.',
            // [FR self-authored]
            'Paige rédige et suggère. Les décisions vous reviennent.',
          ),
        ),
      ]),
    ),
    _statusBlock(l, press, pressDisclaimer),
    moreFrom(l, press),
  ].join('\n'),
);

// -------------------------------------------------------------------- Ops --

/// Ops's required framing (FACTS.md).
const opsDisclaimer = Msg(
  'Dutiva Ops is operational record-keeping and workflow tooling — not accounting, legal, or '
      'professional advice.',
  // [FR self-authored]
  'Dutiva Ops est un outil de tenue de dossiers opérationnels et de gestion du travail — ce '
      'n’est pas un conseil comptable, juridique ni professionnel.',
);

final opsPage = Page(
  app: 'ops',
  path: ops.path,
  side: Side.organizations,
  serifTitles: true,
  title: const Msg(
    'Dutiva Ops — the records a business runs on (in development)',
    'Dutiva Ops — les dossiers sur lesquels repose une entreprise (en développement)', // [FR self-authored]
  ),
  description: const Msg(
    'A self-serve app where an organization keeps the records it runs on: relationships, '
        'work, records, and finance and governance, with Helm, its assistant. In development.',
    // [FR self-authored]
    'Une application en libre-service où une organisation garde les dossiers sur lesquels '
        'elle repose : relations, travail, documents, finances et gouvernance, avec Helm, son '
        'assistant. En développement.',
  ),
  body: (l) => [
    _hero(
      l,
      ops,
      const Msg(
        'The records your business runs on, in one place.',
        'Les dossiers sur lesquels repose votre entreprise, au même endroit.', // [FR self-authored]
      ),
      const [
        Msg(
          'Contacts and opportunities, tasks and plans, documents and knowledge, entities, deals, '
              'commitments and governance minutes. Bilingual, with a history of every change.',
          // [FR self-authored]
          'Contacts et occasions, tâches et plans, documents et connaissances, entités, '
              'transactions, engagements et procès-verbaux. Bilingue, avec l’historique de chaque '
              'changement.',
        ),
      ],
    ),
    '<div class="wrap">${notice(l, opsDisclaimer)}</div>',
    section(
      l,
      const Msg('What it will hold', 'Ce que l’application contiendra'), // [FR self-authored]
      cards(l, const [
        Card(
          Msg('Relationships', 'Relations'), // [FR self-authored]
          Msg(
            'Contacts, organizations and opportunities, and the correspondence you log. Helm '
                'can draft a message; Dutiva Ops records it and never sends it.',
            // [FR self-authored]
            'Contacts, organisations et occasions, et la correspondance que vous consignez. Helm '
                'peut rédiger un message; Dutiva Ops le consigne et ne l’envoie jamais.',
          ),
        ),
        Card(
          Msg('Work', 'Travail'), // [FR self-authored]
          Msg(
            'Tasks, plans and recurring work.',
            'Tâches, plans et travail récurrent.',
          ), // [FR self-authored]
        ),
        Card(
          Msg('Records', 'Documents'), // [FR self-authored]
          Msg(
            'Documents and knowledge, with a history of every change.',
            // [FR self-authored]
            'Documents et connaissances, avec l’historique de chaque changement.',
          ),
        ),
        Card(
          Msg('Entities', 'Entités'), // [FR self-authored]
          Msg(
            'Where finance and governance meet: each entity’s parties, accounts, deals and '
                'commitments, its minute book, officers and shareholders.',
            // [FR self-authored]
            'Là où finances et gouvernance se rejoignent : les parties, comptes, transactions et '
                'engagements de chaque entité, son registre des procès-verbaux, ses dirigeants '
                'et ses actionnaires.',
          ),
        ),
        Card(
          Msg('Helm', 'Helm'),
          Msg(
            'Helm proposes the heading. You steer.',
            'Helm propose le cap. Vous tenez la barre.',
          ), // [FR self-authored]
        ),
      ]),
    ),
    _statusBlock(l, ops, opsDisclaimer),
    moreFrom(l, ops),
  ].join('\n'),
);

// --------------------------------------------------------------- Sentinel --

/// Sentinel's required framing (FACTS.md).
const sentinelDisclaimer = Msg(
  'Dutiva Sentinel is informational and educational tooling — it detects and reports; it does '
      'not guarantee security, and Dutiva is not a managed security provider.',
  // [FR self-authored]
  'Dutiva Sentinel est un outil d’information et d’éducation — il détecte et rapporte; il ne '
      'garantit pas la sécurité, et Dutiva n’est pas un fournisseur de services de sécurité '
      'gérés.',
);

final sentinelPage = Page(
  app: 'sentinel',
  path: sentinel.path,
  side: Side.organizations,
  title: const Msg(
    'Dutiva Sentinel — a security posture tool for your organization (in development)',
    // [FR self-authored]
    'Dutiva Sentinel — la posture de sécurité de votre organisation (en développement)',
  ),
  description: const Msg(
    'A self-serve security posture tool: register what your organization owns, check it on a '
        'schedule, and see what the checks find, with Vigil, its assistant. In development.',
    // [FR self-authored]
    'Un outil de posture de sécurité en libre-service : inscrivez ce que votre organisation '
        'possède, vérifiez-le selon un horaire et voyez ce que les vérifications trouvent, avec '
        'Vigil, son assistant. En développement.',
  ),
  body: (l) => [
    _hero(
      l,
      sentinel,
      const Msg(
        'Know what your organization owns, and what the checks find.',
        // [FR self-authored]
        'Sachez ce que votre organisation possède, et ce que les vérifications trouvent.',
      ),
      const [
        Msg(
          'Dutiva Sentinel keeps the register of what your organization owns, checks it on a '
              'schedule, and reports what it finds.',
          // [FR self-authored]
          'Dutiva Sentinel tient le registre de ce que votre organisation possède, le vérifie '
              'selon un horaire et rapporte ce qu’il trouve.',
        ),
      ],
    ),
    '<div class="wrap">${notice(l, sentinelDisclaimer)}</div>',
    section(
      l,
      const Msg('What it will do', 'Ce que l’outil fera'), // [FR self-authored]
      cards(l, const [
        Card(
          Msg('Estate', 'Parc'), // [FR self-authored]
          Msg(
            'Register your domains, hosts, services, repositories, cloud projects and devices, '
                'and prove that you own them.',
            // [FR self-authored]
            'Inscrivez vos domaines, hôtes, services, dépôts, projets infonuagiques et appareils, '
                'et prouvez qu’ils vous appartiennent.',
          ),
        ),
        Card(
          Msg('Watch', 'Veille'), // [FR self-authored]
          Msg(
            'A daily sweep and checks on request: what changed, and what needs a look.',
            // [FR self-authored]
            'Un balayage quotidien et des vérifications sur demande : ce qui a changé, et ce qui '
                'demande votre attention.',
          ),
        ),
        Card(
          Msg('Findings', 'Constats'), // [FR self-authored]
          Msg(
            'Each finding with its evidence and its history. A finding is marked resolved only '
                'when a check passes.',
            // [FR self-authored]
            'Chaque constat avec ses preuves et son historique. Un constat n’est marqué résolu '
                'que lorsqu’une vérification réussit.',
          ),
        ),
        Card(
          Msg('Intel', 'Renseignements'), // [FR self-authored]
          Msg(
            'Public advisories from NVD, CISA KEV and GitHub, matched to the stack you declare, '
                'and the scan reports you import.',
            // [FR self-authored]
            'Les avis publics de NVD, de CISA KEV et de GitHub, rapprochés de la pile que vous '
                'déclarez, et les rapports d’analyse que vous importez.',
          ),
        ),
        Card(
          Msg('Standing', 'Situation'), // [FR self-authored]
          Msg(
            'A ledger of your controls against frameworks such as CyberSecure Canada, SOC 2, '
                'ISO 27001 and the CIS Controls.',
            // [FR self-authored]
            'Un registre de vos mesures au regard de cadres comme CyberSécuritaire Canada, '
                'SOC 2, ISO 27001 et les contrôles CIS.',
          ),
        ),
        Card(
          Msg('Vigil', 'Vigil'),
          Msg(
            'Vigil explains, drafts and proposes. A person decides.',
            // [FR self-authored]
            'Vigil explique, rédige et propose. Une personne décide.',
          ),
        ),
      ]),
    ),
    section(
      l,
      const Msg('How it checks', 'Comment il vérifie'), // [FR self-authored]
      lines(l, const [
        Msg(
          'Checks are declared and read-only. An active probe, such as a port scan, runs only '
              'against an asset you have verified, inside a policy you set, and every attempt is '
              'recorded.',
          // [FR self-authored]
          'Les vérifications sont déclarées et en lecture seule. Une sonde active, comme un '
              'balayage de ports, ne vise qu’un actif que vous avez vérifié, selon une politique '
              'que vous fixez, et chaque tentative est consignée.',
        ),
        Msg(
          'A clean board means nothing detected within the checks that ran.',
          // [FR self-authored]
          'Un tableau vide signifie que rien n’a été détecté par les vérifications effectuées.',
        ),
        Msg(
          'It detects and reports. It never changes what it checks, and it offers no incident '
              'response.',
          // [FR self-authored]
          'L’outil détecte et rapporte. Il ne modifie jamais ce qu’il vérifie et n’offre aucune '
              'intervention en cas d’incident.',
        ),
      ]),
    ),
    _statusBlock(l, sentinel, sentinelDisclaimer),
    moreFrom(l, sentinel),
  ].join('\n'),
);
