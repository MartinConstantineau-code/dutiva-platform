// Dutiva Économie, consolidated from the KindBudget import. Claims are
// limited to what the transitional implementation does: encrypted local
// budgeting records, activity/goals/insights/forecast screens, on-device
// simple extraction first, and optional cloud assistance/sync. It does not
// connect to a bank, move money, give tax or investment advice, or file taxes.

import '../products.dart';
import '../site.dart';
import 'mocks.dart';
import 'parts.dart';

const economieBoundary = Msg(
  'Dutiva Économie is a personal budgeting and planning aid. It does not connect to your bank, '
      'move money, provide tax or investment advice, or prepare a tax return.',
  // [FR self-authored]
  'Dutiva Économie est une aide personnelle au budget et à la planification. Elle ne se branche '
      'pas à votre banque, ne déplace pas d’argent, n’offre ni conseil fiscal ni conseil en '
      'placement et ne prépare pas de déclaration fiscale.',
);

String _contact(Lang l) {
  final subject = Uri.encodeComponent(economie.name.of(l));
  return '<p>${esc(const Msg('If you have a question, write to ', 'Pour toute question, écrivez à ').of(l))}'
      '<a href="mailto:support@dutiva.ca?subject=$subject">support@dutiva.ca</a>.</p>';
}

final economiePage = Page(
  app: 'economie',
  path: economie.path,
  side: Side.you,
  title: const Msg(
    'Dutiva Économie — private budgeting and planning',
    // [FR self-authored]
    'Dutiva Économie — budget et planification privés',
  ),
  description: const Msg(
    'A calm daily budget, activity and goals, dated plans and private coaching — encrypted on '
        'your device first, with cloud assistance only as fallback. No sign-in yet.',
    // [FR self-authored]
    'Un budget quotidien apaisé, activité et objectifs, plans datés et accompagnement privé — '
        'chiffré sur votre appareil d’abord, l’aide infonuagique seulement en repli. Pas encore '
        'de connexion.',
  ),
  body: (l) => [
    hero(
      l: l,
      aside: mockSvg(l, economieMock),
      eyebrow: sideAndStatus(economie),
      title: const Msg(
        'Money in good order. Without the noise.',
        // [FR self-authored]
        'Votre argent en bon ordre. Sans le bruit.',
      ),
      lead: const [
        Msg(
          'Dutiva Économie brings your spending, income, savings, debts and dated plans into '
              'one calm daily picture. Your budgeting record is encrypted on the device first; '
              'cloud assistance is fallback, not the default.',
          // [FR self-authored]
          'Dutiva Économie réunit vos dépenses, revenus, épargne, dettes et plans datés dans '
              'un portrait quotidien apaisé. Votre dossier budgétaire est chiffré sur l’appareil '
              'd’abord; l’aide infonuagique est un repli, pas le comportement par défaut.',
        ),
      ],
      actions:
          productPlansLink(l, economie) +
          button(
            'mailto:support@dutiva.ca?subject=${Uri.encodeComponent(economie.name.of(l))}',
            const Msg('Write to us', 'Nous écrire').of(l), // [FR self-authored]
          ),
    ),
    '<div class="wrap">${notice(l, economieBoundary)}</div>',
    section(
      l,
      const Msg('What it does', 'Ce que ça fait'),
      cards(l, const [
        Card(
          Msg('A daily money picture', 'Un portrait quotidien'), // [FR self-authored]
          Msg(
            'Today gathers what matters now: spending room, upcoming bills, goals and one useful '
                'next action. Activity and Insights keep the record easy to scan.',
            // [FR self-authored]
            'Aujourd’hui réunit ce qui compte maintenant : marge de dépense, factures à venir, '
                'objectifs et une prochaine action utile. Activité et Perspectives gardent le '
                'suivi facile à parcourir.',
          ),
        ),
        Card(
          Msg('Notes, receipts and plans', 'Notes, reçus et plans'), // [FR self-authored]
          Msg(
            'Record spending or income in plain language, capture simple receipts, and test dated '
                'what-if scenarios before you decide.',
            // [FR self-authored]
            'Consignez dépenses et revenus en langage courant, capturez des reçus simples et '
                'testez des scénarios hypothétiques datés avant de décider.',
          ),
        ),
        Card(
          Msg('Private coaching', 'Accompagnement privé'), // [FR self-authored]
          Msg(
            'Coach first uses a capable on-device path or your own model when available. Dutiva '
                'cloud assistance is a fallback for replies and harder interpretations.',
            // [FR self-authored]
            'Coach utilise d’abord une voie capable sur l’appareil ou votre propre modèle lorsque '
                'possible. L’aide infonuagique de Dutiva est un repli pour les réponses et les '
                'interprétations difficiles.',
          ),
        ),
        Card(
          Msg('Encrypted and portable', 'Chiffré et portable'), // [FR self-authored]
          Msg(
            'The local record is encrypted, backups are protected by your chosen passphrase, and '
                'you can export or delete what you entered.',
            // [FR self-authored]
            'Le dossier local est chiffré, les sauvegardes sont protégées par la phrase secrète '
                'que vous choisissez, et vous pouvez exporter ou supprimer ce que vous avez saisi.',
          ),
        ),
      ]),
    ),
    section(
      l,
      const Msg('How to start', 'Comment commencer'),
      cards(l, const [
        Card(
          Msg('Set the frame', 'Établir le cadre'), // [FR self-authored]
          Msg(
            'Tell it how you budget — weekly, monthly or your own way — and choose the categories '
                'and goals that matter.',
            // [FR self-authored]
            'Indiquez votre façon de budgéter — à la semaine, au mois ou autrement — puis '
                'choisissez les catégories et objectifs importants.',
          ),
        ),
        Card(
          Msg('Record as you go', 'Consigner au fil du temps'), // [FR self-authored]
          Msg(
            'Add entries in plain language or from simple receipts. The app keeps the arithmetic '
                'and categories visible.',
            // [FR self-authored]
            'Ajoutez des entrées en langage courant ou à partir de reçus simples. L’application '
                'garde les calculs et les catégories visibles.',
          ),
        ),
        Card(
          Msg('Plan before deciding', 'Planifier avant de décider'), // [FR self-authored]
          Msg(
            'Use dated forecasts for the next days or weeks, then keep or discard the scenario. '
                'Nothing becomes a transaction.',
            // [FR self-authored]
            'Utilisez les prévisions datées pour les prochains jours ou semaines, puis conservez '
                'ou écartez le scénario. Rien ne devient une opération.',
          ),
        ),
      ], numbered: true),
    ),
    section(
      l,
      const Msg('Where it stands', 'Où ça en est'),
      lines(l, [
        economie.previewNote!,
        Msg(
          'Dutiva Économie is in development and has no public sign-in or distribution yet.',
          // [FR self-authored]
          'Dutiva Économie est en développement et n’a pas encore de connexion ni de diffusion publiques.',
        ),
        Msg(
          'The consolidation build stores budgeting records encrypted on the device first. Cloud '
              'sync, where used, is separate and optional.',
          // [FR self-authored]
          'La version en consolidation conserve les données budgétaires chiffrées sur l’appareil '
              'd’abord. La synchronisation infonuagique, lorsqu’elle est utilisée, est distincte '
              'et optionnelle.',
        ),
      ]),
    ),
    everything(l, [
      section(
        l,
        const Msg('The detail', 'Le détail'),
        cards(l, const [
          Card(
            Msg(
              'Budgets that fit your rhythm',
              'Des budgets selon votre rythme',
            ), // [FR self-authored]
            Msg(
              'Weekly, monthly and custom frames can sit side by side, with currency-aware '
                  'amounts in English and French.',
              // [FR self-authored]
              'Des cadres hebdomadaires, mensuels et personnalisés peuvent coexister, avec des '
                  'montants adaptés à la devise en français et en anglais.',
            ),
          ),
          Card(
            Msg(
              'Registered-account records',
              'Registres de comptes enregistrés',
            ), // [FR self-authored]
            Msg(
              'Keep contribution records for Canadian registered accounts you track yourself. '
                  'They are records, not tax calculations or filings.',
              // [FR self-authored]
              'Gardez des registres de contributions pour les comptes enregistrés canadiens que '
                  'vous suivez vous-même. Ce sont des registres, pas des calculs ni des déclarations fiscales.',
            ),
          ),
          Card(
            Msg('A backup you control', 'Une sauvegarde que vous contrôlez'), // [FR self-authored]
            Msg(
              'Choose a passphrase for a portable encrypted backup. Restore validates what it '
                  'imports before writing it back.',
              // [FR self-authored]
              'Choisissez une phrase secrète pour une sauvegarde chiffrée portable. La restauration '
                  'valide ce qu’elle importe avant de l’écrire.',
            ),
          ),
          Card(
            Msg(
              'Cloud only when needed',
              'L’infonuagique seulement au besoin',
            ), // [FR self-authored]
            Msg(
              'Server coaching and sync are not required for the local record. Extraction and '
                  'review stay local first whenever the device can do them.',
              // [FR self-authored]
              'L’accompagnement serveur et la synchronisation ne sont pas nécessaires au dossier '
                  'local. L’extraction et la révision restent locales d’abord lorsque l’appareil peut les faire.',
            ),
          ),
        ]),
        tint: true,
      ),
    ]),
    moreFrom(l, economie),
    '<div class="wrap">${_contact(l)}</div>',
  ].join('\n'),
);
