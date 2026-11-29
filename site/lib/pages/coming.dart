// The three products in development: Dutiva Press (ADR-0022), Dutiva Ops
// (ADR-0023) and Dutiva Sentinel (ADR-0024). Each is being built and is not
// open yet: the pages say what it will be from its fact sheet, in the
// future tense where it is not built, with no date, no price and no
// waitlist (none exists). Claims follow each repo's docs/FACTS.md.

import '../products.dart';
import '../site.dart';
import 'parts.dart';

const _status = Msg(
  'We’re still building it, and it is not open yet. We don’t have a date to share.',
  // [FR self-authored]
  'Nous sommes encore en train de la construire, et elle n’est pas encore ouverte. Nous '
      'n’avons pas de date à annoncer.',
);

const _selfServe = Msg(
  'Once it opens, any organization will be able to sign up, get set up and invite its team '
      'on its own, without having to talk to anyone at Dutiva.',
  // [FR self-authored]
  'À son ouverture, toute organisation pourra s’inscrire, se configurer et inviter son équipe '
      'seule, sans avoir à parler à qui que ce soit chez Dutiva.',
);

String _contact(Lang l, Product p) {
  final subject = Uri.encodeComponent(p.name.of(l));
  return '<p>${esc(const Msg('If you have a question, write to ', 'Pour toute question, écrivez à ').of(l))}' // [FR self-authored]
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
  'Dutiva Presse est un bureau de planification et de suivi. Il consigne ce que vous comptez '
      'publier — il ne publie, n’envoie ni ne diffuse rien lui-même.',
);

final pressPage = Page(
  app: 'press',
  path: press.path,
  side: Side.organizations,
  serifTitles: true,
  title: const Msg(
    'Dutiva Press — a bilingual press release and media relations desk',
    // [FR self-authored]
    'Dutiva Presse — un bureau de presse bilingue : communiqués et relations médias',
  ),
  description: const Msg(
    'A bilingual press desk, in development: PR campaigns, press releases in English and '
        'French, media contacts and pitches, coverage tracking, a public newsroom, and Paige,'
        ' its assistant.',
    // [FR self-authored]
    'Un bureau de presse bilingue, en développement : campagnes de relations publiques, '
        'communiqués en français et en anglais, contacts médias, suivi des retombées, salle '
        'de presse publique et Paige, son assistante.',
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
          'Plan your campaigns, write releases in both languages, keep track of your media '
              'contacts and pitches, and follow the coverage that comes of it. Paige, the desk’s '
              'assistant, helps you write.',
          // [FR self-authored]
          'Planifiez vos campagnes, rédigez vos communiqués dans les deux langues, gardez la '
              'trace de vos contacts médias et de vos démarches, et suivez les retombées. Paige, '
              'l’assistante du bureau, vous aide à rédiger.',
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
            'Plan your campaigns and keep an editorial calendar.',
            'Planifiez vos campagnes et tenez un calendrier éditorial.',
          ), // [FR self-authored]
        ),
        Card(
          Msg('Studio', 'Studio'),
          Msg(
            'Write content, press releases and press-kit material in English and French.',
            // [FR self-authored]
            'Rédigez contenus, communiqués et éléments de dossier de presse, en français et en '
                'anglais.',
          ),
        ),
        Card(
          Msg('Media', 'Médias'), // [FR self-authored]
          Msg(
            'Keep your contacts, outlets and media lists, and the pitches you make to them.',
            'Gardez vos contacts, vos médias et vos listes, et les démarches que vous leur faites.',
          ), // [FR self-authored]
        ),
        Card(
          Msg('Signal', 'Signal'),
          Msg(
            'Track your coverage and the keywords you follow, check the answers one AI model '
                'you’ve set up gives, and get a report for the period.',
            // [FR self-authored]
            'Suivez vos retombées et les mots-clés qui vous intéressent, vérifiez les réponses '
                'que donne un modèle d’IA que vous avez configuré, et obtenez un rapport pour la '
                'période.',
          ),
        ),
        Card(
          Msg('Newsroom', 'Salle de presse'),
          Msg(
            'Each organization gets one public newsroom. A release only shows up there once '
                'someone on your team marks it as published.',
            // [FR self-authored]
            'Chaque organisation a sa salle de presse publique. Un communiqué n’y paraît qu’une '
                'fois qu’une personne de votre équipe l’a marqué comme publié.',
          ),
        ),
        Card(
          Msg('Paige', 'Paige'),
          Msg(
            'Paige writes drafts and makes suggestions. You decide what to use.',
            // [FR self-authored]
            'Paige rédige des ébauches et fait des suggestions. Vous décidez de ce que vous '
                'retenez.',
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
  'Dutiva Opérations est un outil de tenue de dossiers opérationnels et de gestion du travail — ce '
      'n’est pas un conseil comptable, juridique ni professionnel.',
);

final opsPage = Page(
  app: 'ops',
  path: ops.path,
  side: Side.organizations,
  serifTitles: true,
  title: const Msg(
    'Dutiva Ops — records and operations software for organizations',
    // [FR self-authored]
    'Dutiva Opérations — logiciel de dossiers et d’opérations pour les organisations',
  ),
  description: const Msg(
    'Operations software, in development, where an organization will keep the records it '
        'runs on: relationships, work, records, and finance and governance, with Helm, its '
        'assistant.',
    // [FR self-authored]
    'Un logiciel d’opérations, en développement, où une organisation gardera les dossiers'
        ' sur lesquels elle repose : relations, travail, documents, finances et gouvernance, '
        'avec Helm, son assistant.',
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
          'Contacts and opportunities, tasks and plans, documents and shared knowledge, '
              'entities, deals, commitments and meeting minutes. In English and French, with a '
              'history of every change.',
          // [FR self-authored]
          'Contacts et occasions, tâches et plans, documents et connaissances partagées, '
              'entités, transactions, engagements et procès-verbaux. En français et en anglais, '
              'avec l’historique de chaque changement.',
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
            'Contacts, organizations and opportunities, plus the correspondence you log. Helm '
                'can draft a message for you, but Dutiva Ops only records it. It never sends '
                'anything.',
            // [FR self-authored]
            'Contacts, organisations et occasions, ainsi que la correspondance que vous '
                'consignez. Helm peut rédiger un message pour vous, mais Dutiva Opérations ne fait que le '
                'consigner. Il n’envoie jamais rien.',
          ),
        ),
        Card(
          Msg('Work', 'Travail'), // [FR self-authored]
          Msg(
            'Keep track of tasks, plans and the work that comes around again.',
            'Suivez les tâches, les plans et le travail qui revient.',
          ), // [FR self-authored]
        ),
        Card(
          Msg('Records', 'Documents'), // [FR self-authored]
          Msg(
            'Documents and shared knowledge, with a history of every change.',
            // [FR self-authored]
            'Documents et connaissances partagées, avec l’historique de chaque changement.',
          ),
        ),
        Card(
          Msg('Entities', 'Entités'), // [FR self-authored]
          Msg(
            'Finance and governance for each entity: its parties, accounts, deals and '
                'commitments, its minute book, and its officers and shareholders.',
            // [FR self-authored]
            'Les finances et la gouvernance de chaque entité : ses parties, comptes, transactions '
                'et engagements, son registre des procès-verbaux, et ses dirigeants et '
                'actionnaires.',
          ),
        ),
        Card(
          Msg('Helm', 'Helm'),
          Msg(
            'Helm suggests next steps. You decide which ones to take.',
            'Helm suggère les prochaines étapes. Vous choisissez celles à suivre.',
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
    'Dutiva Sentinel — an asset register with scheduled security checks',
    // [FR self-authored]
    'Dutiva Sentinel — registre d’actifs et vérifications de sécurité planifiées',
  ),
  description: const Msg(
    'In development: register what your organization owns, from domains and hosts to '
        'devices, have it checked on a schedule, and see what the checks find, with Vigil, '
        'its assistant.',
    // [FR self-authored]
    'En développement : inscrivez ce que votre organisation possède, des domaines et '
        'hôtes aux appareils, faites-le vérifier selon un horaire et voyez ce que les '
        'vérifications trouvent, avec Vigil.',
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
          'Dutiva Sentinel keeps a register of what your organization owns, checks it on a '
              'schedule, and tells you what it finds.',
          // [FR self-authored]
          'Dutiva Sentinel tient un registre de ce que votre organisation possède, le vérifie '
              'selon un horaire et vous dit ce qu’il trouve.',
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
            'List your domains, hosts, services, repositories, cloud projects and devices, and '
                'prove each one is yours.',
            // [FR self-authored]
            'Inscrivez vos domaines, hôtes, services, dépôts, projets infonuagiques et appareils, '
                'et prouvez que chacun vous appartient.',
          ),
        ),
        Card(
          Msg('Watch', 'Veille'), // [FR self-authored]
          Msg(
            'A sweep every day, and checks whenever you ask, showing what changed and what '
                'needs a look.',
            // [FR self-authored]
            'Un balayage chaque jour, et des vérifications quand vous le demandez, pour voir ce '
                'qui a changé et ce qui demande votre attention.',
          ),
        ),
        Card(
          Msg('Findings', 'Constats'), // [FR self-authored]
          Msg(
            'Every finding comes with its evidence and its history, and it’s only marked '
                'resolved once a check passes.',
            // [FR self-authored]
            'Chaque constat vient avec ses preuves et son historique, et il n’est marqué résolu '
                'qu’une fois qu’une vérification réussit.',
          ),
        ),
        Card(
          Msg('Intel', 'Renseignements'), // [FR self-authored]
          Msg(
            'Public advisories from NVD, CISA KEV and GitHub, matched to the software you tell '
                'it you use, plus any scan reports you import.',
            // [FR self-authored]
            'Les avis publics de NVD, de CISA KEV et de GitHub, rapprochés des logiciels que '
                'vous dites utiliser, ainsi que les rapports d’analyse que vous importez.',
          ),
        ),
        Card(
          Msg('Standing', 'Situation'), // [FR self-authored]
          Msg(
            'Keep track of your controls against frameworks such as CyberSecure Canada, SOC 2, '
                'ISO 27001 and the CIS Controls.',
            // [FR self-authored]
            'Suivez vos mesures au regard de cadres comme CyberSécuritaire Canada, SOC 2, '
                'ISO 27001 et les contrôles CIS.',
          ),
        ),
        Card(
          Msg('Vigil', 'Vigil'),
          Msg(
            'Vigil explains what the checks found, writes drafts and suggests next steps. A '
                'person makes the decision.',
            // [FR self-authored]
            'Vigil explique ce que les vérifications ont trouvé, rédige des ébauches et suggère '
                'les prochaines étapes. Une personne prend la décision.',
          ),
        ),
      ]),
    ),
    section(
      l,
      const Msg('How it checks', 'Comment il vérifie'), // [FR self-authored]
      lines(l, const [
        Msg(
          'Every check is declared up front and only reads. An active probe, like a port scan, '
              'only runs against an asset you’ve verified, within a policy you set, and every '
              'attempt is logged.',
          // [FR self-authored]
          'Chaque vérification est déclarée d’avance et ne fait que lire. Une sonde active, '
              'comme un balayage de ports, ne vise qu’un actif que vous avez vérifié, selon une '
              'politique que vous fixez, et chaque tentative est consignée.',
        ),
        Msg(
          'A clean board means nothing detected within the checks that ran.',
          // [FR self-authored]
          'Un tableau vide signifie que rien n’a été détecté par les vérifications effectuées.',
        ),
        Msg(
          'It finds things and tells you about them. It never changes what it checks, and it '
              'doesn’t offer incident response.',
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
