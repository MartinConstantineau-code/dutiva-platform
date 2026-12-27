// Every Dutiva app's plans and the bundles across them, in one place, with
// the switches that decide which prices the site shows (ADR-0033). The
// prices follow the pricing proposal of 2026-11-26: CAD, before tax, a free
// plan that never expires, and yearly billing at ten times the monthly price.
//
// A product's prices appear on the site only once its id is in
// [pricesLive]. Until then its pages and the plans page say its plans are not
// listed yet, and the tests hold that no price of it appears anywhere.
//
// Since 2026-11-26 every app's prices and the bundles are on (the founder,
// amending ADR-0033), each marked Early preview wherever a plan or bundle
// is shown. They appear on the plans page and HR's pricing only: a product
// page that is not open yet still states no price (AGENTS.md rule 1).

import 'money.dart';
import 'products.dart';
import 'site.dart';

/// The products whose prices are public: every app, as an early preview
/// (the founder, 2026-11-26, amending ADR-0033). None is on sale yet: no
/// page offers a way to buy or switch to a plan.
const pricesLive = {
  'hr',
  'press',
  'ops',
  'sentinel',
  'wellness',
  'invest',
  'economie',
  'intelligence',
  'library',
  'careers',
};

/// The bundles, shown as an early preview (the founder, 2026-11-26). They
/// can be bought only once the pass service exists (ADR-0033, decision 6);
/// the plans page offers no way to buy one.
const bundlesLive = true;

/// Set by `tool/build.dart --preview` only: shows every price and bundle, to
/// review the whole menu before switching anything on. Never set when
/// building public/.
bool showAllPrices = false;

/// Whether [p]'s prices are shown.
bool priceShown(Product p) => showAllPrices || pricesLive.contains(p.id);

/// Whether the bundles are shown.
bool get bundlesShown => showAllPrices || bundlesLive;

// ----------------------------------------------------------------- money --

/// Ten times an exact decimal amount: a plan's yearly price.
String times10(String amount) {
  final parts = amount.split('.');
  final cents =
      int.parse(parts[0]) * 100 +
      (parts.length > 1 ? int.parse(parts[1].padRight(2, '0').substring(0, 2)) : 0);
  final t = cents * 10;
  return '${t ~/ 100}.${(t % 100).toString().padLeft(2, '0')}';
}

final _money = RegExp(r'\{money:([A-Z]{3}):(\d+(?:\.\d+)?)\}');

/// A string with `{money:CAD:15}` tokens, in the visitor's language, the
/// amounts through formatMoney, escaped for HTML.
String moneyText(Msg m, Lang l) =>
    esc(m.of(l)).replaceAllMapped(_money, (x) => formatMoney(x[2]!, x[1]!, french: l.french));

// ----------------------------------------------------------------- plans --

/// One plan of one app.
class Plan {
  const Plan({
    required this.name,
    required this.monthly,
    required this.forWhom,
    required this.features,
    this.popular = false,
    this.once,
  });

  final Msg name;

  /// The monthly price in CAD, as an exact decimal; `0` for free.
  final String monthly;
  final Msg forWhom;
  final List<Msg> features;

  /// The plan most people pick, outlined on the page: only where sales show
  /// it (HR's Growth), never on an app not yet sold.
  final bool popular;

  /// A one-time price instead of a subscription (Careers' 3-month pass):
  /// what it covers, shown after the amount. It has no yearly price.
  final Msg? once;

  bool get free => monthly == '0';
  String get yearly => times10(monthly);
}

/// An app's plans, cheapest first.
class Ladder {
  const Ladder(this.product, this.plans, {this.extras = const []});
  final Product product;
  final List<Plan> plans;

  /// Add-ons and footnotes under the plans, with `{money:…}` tokens.
  final List<Msg> extras;
}

const _perMonth = Msg('/mo', '/mois');

/// A plan's price as a card shows it: the amount, then "/mo", then the
/// yearly price on its own line.
String priceHtml(Plan p, Lang l) {
  final amount = esc(formatMoney(p.monthly, 'CAD', french: l.french));
  if (p.once != null) {
    return '<p class="price">$amount<span class="per"> ${esc(p.once!.of(l))}</span></p>';
  }
  final monthly = '<p class="price">$amount<span class="per">${esc(_perMonth.of(l))}</span></p>';
  if (p.free) return monthly;
  // The two-months-free arithmetic is said once a page, in the quiet money
  // line above the cards (the founder, 2026-12-24); the card carries only
  // what differs — the price itself.
  final year = const Msg(
    'or {y} a year',
    'ou {y} par année',
  ).of(l).replaceAll('{y}', formatMoney(p.yearly, 'CAD', french: l.french));
  return '$monthly\n<p class="fine">${esc(year)}</p>';
} // [FR self-authored]

/// The plan cards of one ladder. [action] is each plan's button, or none.
String planCards(Lang l, List<Plan> plans, {String Function(Plan)? action, String heading = 'h3'}) {
  final items = plans
      .map((p) {
        return [
          '<li class="card plan${p.popular ? ' popular' : ''}">',
          // The early preview is said once at the group or page head, never
          // per card (the founder, 2026-12-24); Most popular stays — it
          // marks one card among the rest.
          if (p.popular) '<p class="chip-row">${chip(l, _popular, 'open')}</p>',
          '<$heading>${esc(p.name.of(l))}</$heading>',
          priceHtml(p, l),
          '<p>${esc(p.forWhom.of(l))}</p>',
          '<ul class="lines">${p.features.map((f) => '<li>${moneyText(f, l)}</li>').join()}</ul>',
          if (action != null) action(p),
          '</li>',
        ].join('\n');
      })
      .join('\n');
  return '<ul class="cards plans">\n$items\n</ul>';
}

const _popular = Msg('Most popular', 'Le plus populaire');

// -------------------------------------------------------------------- HR --
// HR's plan words are ported from its pricing page (content/hr/pricing.json,
// from the HR repo's config/plans.ts); Scale and Partner are new (ADR-0033).

const hrFree = Plan(
  name: Msg('Free', 'Gratuit'),
  monthly: '0',
  forWhom: Msg(
    'To try Dutiva out, or for a very small employer.',
    'Pour essayer Dutiva, ou pour un très petit employeur.',
  ),
  features: [
    Msg('1 user, 5 active employees', '1 utilisateur, 5 employés actifs'),
    // The template counts follow lib/hr_templates.dart (the founder,
    // 2026-11-30); the tests hold them equal.
    Msg('10 core templates', '10 modèles de base'), // [FR self-authored]
    Msg('20 Ellis replies / month', '20 réponses d’Ellis / mois'),
    Msg('Help Centre and email (2 business days)', 'Centre d’aide et courriel (2 jours ouvrables)'),
    Msg('Open to everyone, with no time limit', 'Ouvert à tous, sans limite de durée'),
  ], // [FR self-authored] (the last line)
);

const hrStarter = Plan(
  name: Msg('Starter', 'Starter'),
  monthly: '24',
  forWhom: Msg(
    'For an owner who handles HR themselves.',
    'Pour le propriétaire qui s’occupe lui-même des RH.',
  ),
  features: [
    Msg('2 users, 10 active employees', '2 utilisateurs, 10 employés actifs'),
    Msg(
      '24 templates, for teams up to 10',
      '24 modèles, pour les équipes de 10 personnes ou moins',
    ), // [FR self-authored]
    Msg('80 Ellis replies / month', '80 réponses d’Ellis / mois'),
    Msg('Email support — paid tickets first', 'Soutien par courriel — billets payants en premier'),
  ],
);

const hrGrowth = Plan(
  name: Msg('Growth', 'Growth'),
  monthly: '49',
  popular: true,
  forWhom: Msg(
    'For a growing business that wants HR done the same way every time, once more than one manager touches HR.',
    'Pour une entreprise en croissance qui veut faire les RH de la même façon chaque fois, dès que plus d’un gestionnaire y touche.',
  ), // [FR self-authored]
  features: [
    Msg('5 users, 50 active employees', '5 utilisateurs, 50 employés actifs'),
    Msg(
      '40 templates, for teams up to 50',
      '40 modèles, pour les équipes de 50 personnes ou moins',
    ), // [FR self-authored]
    Msg('200 Ellis replies / month', '200 réponses d’Ellis / mois'),
    Msg('Operational dashboard and analytics', 'Tableau de bord opérationnel et analytique'),
  ],
);

const hrProfessional = Plan(
  name: Msg('Professional', 'Professional'),
  monthly: '99',
  forWhom: Msg(
    'For an established business with several managers and more going on in HR.',
    'Pour une entreprise établie avec plusieurs gestionnaires et plus d’activité RH.',
  ),
  features: [
    Msg('10 users, 100 active employees', '10 utilisateurs, 100 employés actifs'),
    Msg(
      '47 templates, for teams up to 100',
      '47 modèles, pour les équipes de 100 personnes ou moins',
    ), // [FR self-authored]
    Msg('400 Ellis replies / month', '400 réponses d’Ellis / mois'),
    Msg('Scheduled onboarding call', 'Appel d’accueil planifié'),
  ],
);

const hrScale = Plan(
  name: Msg('Scale', 'Scale'),
  monthly: '199',
  forWhom: Msg(
    'For an employer with 101 to 250 active employees.',
    'Pour un employeur de 101 à 250 employés actifs.',
  ), // [FR self-authored]
  features: [
    Msg('25 users, 250 active employees', '25 utilisateurs, 250 employés actifs'),
    Msg('All 50 templates', 'Les 50 modèles'), // [FR self-authored]
    Msg('1,000 Ellis replies / month', '1 000 réponses d’Ellis / mois'),
    Msg('Everything in Professional', 'Tout ce que comprend Professional'),
  ], // [FR self-authored]
);

const hrPartner = Plan(
  name: Msg('Partner', 'Partner'),
  monthly: '199',
  forWhom: Msg(
    'For an HR consultant with several clients.',
    'Pour un conseiller RH qui a plusieurs clients.',
  ), // [FR self-authored]
  features: [
    Msg(
      'Up to 10 client organizations, each at Starter limits',
      'Jusqu’à 10 organisations clientes, chacune aux limites de Starter',
    ),
    Msg(
      'All 50 templates for every client',
      'Les 50 modèles pour chaque client',
    ), // [FR self-authored]
    Msg(
      '{money:CAD:15} a month ({money:CAD:150} a year) for each extra client',
      '{money:CAD:15} par mois ({money:CAD:150} par année) par client de plus',
    ),
    Msg(
      'Any client raised to Growth for {money:CAD:25} more a month ({money:CAD:250} a year)',
      'Tout client passé à Growth pour {money:CAD:25} de plus par mois ({money:CAD:250} par année)',
    ),
    Msg('One invoice for every client', 'Une seule facture pour tous les clients'),
  ], // [FR self-authored]
);

const hrLadder = Ladder(
  hr,
  [hrFree, hrStarter, hrGrowth, hrProfessional, hrScale],
  extras: [
    Msg(
      'Need more Ellis replies? Add 50 for {money:CAD:5}, or 200 for {money:CAD:15}.',
      'Besoin de plus de réponses d’Ellis ? Ajoutez-en 50 pour {money:CAD:5}, ou 200 pour {money:CAD:15}.',
    ), // [FR self-authored]
  ],
);

// ------------------------------------------------------ the other apps --
// Proposed prices (ADR-0033); each is shown only once its app is switched on.

const pressLadder = Ladder(press, [
  Plan(
    name: Msg('Free', 'Gratuit'),
    monthly: '0',
    forWhom: Msg(
      'To try it out, or for the occasional campaign.',
      'Pour l’essayer, ou pour la campagne occasionnelle.',
    ), // [FR self-authored]
    features: [
      Msg('1 member, 1 active campaign', '1 membre, 1 campagne active'),
      Msg('25 Paige replies / month', '25 réponses de Paige / mois'),
      Msg(
        'A public newsroom, weekly coverage sweep',
        'Une salle de presse publique, veille hebdomadaire',
      ),
    ],
  ),
  Plan(
    name: Msg('Starter', 'Starter'),
    monthly: '19',
    forWhom: Msg(
      'For one person running communications.',
      'Pour une personne responsable des communications.',
    ),
    features: [
      Msg('3 members, 5 active campaigns', '3 membres, 5 campagnes actives'),
      Msg('100 Paige replies / month', '100 réponses de Paige / mois'),
      Msg('Daily coverage sweep', 'Veille quotidienne'),
    ],
  ),
  Plan(
    name: Msg('Growth', 'Growth'),
    monthly: '39',
    forWhom: Msg(
      'For a small communications team with a review step.',
      'Pour une petite équipe de communication avec une étape de révision.',
    ), // [FR self-authored]
    features: [
      Msg('8 members, unlimited campaigns', '8 membres, campagnes illimitées'),
      Msg('300 Paige replies / month', '300 réponses de Paige / mois'),
      Msg('Period reports and review roles', 'Rapports de période et rôles de révision'),
    ],
  ),
  Plan(
    name: Msg('Professional', 'Professional'),
    monthly: '89',
    forWhom: Msg('For a busy desk or an agency.', 'Pour un bureau occupé ou une agence.'),
    features: [
      Msg('20 members, unlimited campaigns', '20 membres, campagnes illimitées'),
      Msg('800 Paige replies / month', '800 réponses de Paige / mois'),
      Msg(
        'Newsroom on your own domain, twice-daily sweep',
        'Salle de presse sur votre domaine, veille deux fois par jour',
      ),
    ],
  ),
]); // [FR self-authored]

const opsLadder = Ladder(
  ops,
  [
    Plan(
      name: Msg('Free', 'Gratuit'),
      monthly: '0',
      forWhom: Msg(
        'To try it out, or for a very small operation.',
        'Pour l’essayer, ou pour une très petite entreprise.',
      ), // [FR self-authored]
      features: [
        Msg('1 entity, 2 members', '1 entité, 2 membres'),
        Msg('25 Helm replies / month', '25 réponses de Helm / mois'),
      ],
    ),
    Plan(
      name: Msg('Starter', 'Starter'),
      monthly: '19',
      forWhom: Msg(
        'For a small business with a team to coordinate.',
        'Pour une petite entreprise avec une équipe à coordonner.',
      ), // [FR self-authored]
      features: [
        Msg('1 entity, 5 members', '1 entité, 5 membres'),
        Msg('100 Helm replies / month', '100 réponses de Helm / mois'),
        Msg('Workflow runs and approvals', 'Exécutions de flux et approbations'),
      ],
    ),
    Plan(
      name: Msg('Growth', 'Growth'),
      monthly: '49',
      forWhom: Msg(
        'For a holding company and its subsidiaries.',
        'Pour une société de portefeuille et ses filiales.',
      ),
      features: [
        Msg('5 entities, 15 members', '5 entités, 15 membres'),
        Msg('300 Helm replies / month', '300 réponses de Helm / mois'),
        Msg('Consultant roles with granted modules', 'Rôles de consultant avec modules accordés'),
      ],
    ),
    Plan(
      name: Msg('Professional', 'Professional'),
      monthly: '99',
      forWhom: Msg(
        'For a larger group of companies.',
        'Pour un groupe de sociétés plus important.',
      ), // [FR self-authored]
      features: [
        Msg('20 entities, 40 members', '20 entités, 40 membres'),
        Msg('800 Helm replies / month', '800 réponses de Helm / mois'),
        Msg('Everything in Growth', 'Tout ce que comprend Growth'),
      ],
    ),
  ],
  extras: [
    Msg(
      'Extra entity on Growth or Professional: {money:CAD:5} a month, or {money:CAD:50} a year.',
      'Entité de plus sur Growth ou Professional : {money:CAD:5} par mois, ou {money:CAD:50} par année.',
    ),
  ],
); // [FR self-authored]

const sentinelLadder = Ladder(
  sentinel,
  [
    Plan(
      name: Msg('Free', 'Gratuit'),
      monthly: '0',
      forWhom: Msg(
        'To try it out, or when a weekly check is enough.',
        'Pour l’essayer, ou quand une vérification hebdomadaire suffit.',
      ), // [FR self-authored]
      features: [
        Msg('3 verified assets', '3 actifs vérifiés'),
        Msg(
          'Weekly passive checks: DNS, certificates, headers',
          'Vérifications passives hebdomadaires : DNS, certificats, en-têtes',
        ),
        Msg('25 Vigil replies / month', '25 réponses de Vigil / mois'),
      ],
    ),
    Plan(
      name: Msg('Starter', 'Starter'),
      monthly: '29',
      forWhom: Msg(
        'For a small business that lives online.',
        'Pour une petite entreprise qui vit en ligne.',
      ), // [FR self-authored]
      features: [
        Msg('15 verified assets', '15 actifs vérifiés'),
        Msg('100 Vigil replies / month', '100 réponses de Vigil / mois'),
        Msg(
          'Daily sweep, port scans on proven addresses',
          'Balayage quotidien, balayage de ports sur les adresses prouvées',
        ),
        Msg('Matched advisories', 'Avis de sécurité correspondants'),
      ],
    ),
    Plan(
      name: Msg('Growth', 'Growth'),
      monthly: '69',
      forWhom: Msg(
        'For a growing estate with a compliance need.',
        'Pour un parc en croissance avec des besoins de conformité.',
      ),
      features: [
        Msg('50 verified assets', '50 actifs vérifiés'),
        Msg(
          'Compliance ledger, attestations and exports',
          'Registre de conformité, attestations et exports',
        ),
        Msg('300 Vigil replies / month', '300 réponses de Vigil / mois'),
      ],
    ),
    Plan(
      name: Msg('Professional', 'Professional'),
      monthly: '149',
      forWhom: Msg(
        'For a large, fast-moving estate.',
        'Pour un grand parc qui évolue vite.',
      ), // [FR self-authored]
      features: [
        Msg('150 verified assets', '150 actifs vérifiés'),
        Msg('Twice-daily sweep', 'Balayage deux fois par jour'),
        Msg('800 Vigil replies / month', '800 réponses de Vigil / mois'),
      ],
    ),
  ],
  extras: [
    Msg(
      '10 more assets on any paid plan: {money:CAD:15} a month, or {money:CAD:150} a year.',
      '10 actifs de plus sur tout forfait payant : {money:CAD:15} par mois, ou {money:CAD:150} par année.',
    ),
    Msg(
      'A clean board means nothing detected within the checks that ran.',
      'Un tableau sans alerte signifie que rien n’a été détecté par les vérifications effectuées.',
    ),
  ],
); // [FR self-authored]

const wellnessLadder = Ladder(wellness, [
  Plan(
    name: Msg('Free', 'Gratuit'),
    monthly: '0',
    forWhom: Msg(
      'Everything on your device, and Mira every day.',
      'Tout sur votre appareil, et Mira chaque jour.',
    ),
    features: [
      Msg('Check-ins, habits, journal and exercises', 'Bilans, habitudes, journal et exercices'),
      Msg(
        'Mira on your device or your own model, unlimited',
        'Mira sur votre appareil ou votre propre modèle, sans limite',
      ),
      Msg('10 of Mira’s server turns a day', '10 échanges serveur avec Mira par jour'),
    ],
  ),
  Plan(
    name: Msg('Plus', 'Plus'),
    monthly: '7.99',
    forWhom: Msg('For more of Mira, on every device.', 'Pour plus de Mira, sur chaque appareil.'),
    features: [
      Msg(
        'Up to 60 of Mira’s server turns a day',
        'Jusqu’à 60 échanges serveur avec Mira par jour',
      ),
      Msg('Deep knowledge', 'Connaissances approfondies'),
      Msg('Encrypted backup across your devices', 'Sauvegarde chiffrée sur vos appareils'),
    ],
  ),
]); // [FR self-authored]

const investLadder = Ladder(invest, [
  Plan(
    name: Msg('Free', 'Gratuit'),
    monthly: '0',
    forWhom: Msg('Your whole portfolio and your plan.', 'Tout votre portefeuille et votre plan.'),
    features: [
      Msg('Unlimited holdings and accounts', 'Placements et comptes illimités'),
      Msg(
        'Tally on your device or your own model, unlimited',
        'Tally sur votre appareil ou votre propre modèle, sans limite',
      ),
      Msg('10 of Tally’s server turns a day', '10 échanges serveur avec Tally par jour'),
    ],
  ),
  Plan(
    name: Msg('Plus', 'Plus'),
    monthly: '7.99',
    forWhom: Msg(
      'For more of Tally and the daily headlines.',
      'Pour plus de Tally et les manchettes du jour.',
    ),
    features: [
      Msg(
        'Up to 40 of Tally’s server turns a day',
        'Jusqu’à 40 échanges serveur avec Tally par jour',
      ),
      Msg('The full daily headlines', 'Toutes les manchettes du jour'),
      Msg('50 active alerts', '50 alertes actives'),
    ],
  ),
]); // [FR self-authored]

const economieLadder = Ladder(economie, [
  Plan(
    name: Msg('Free', 'Gratuit'),
    monthly: '0',
    forWhom: Msg(
      'For a calm daily budget and your first plans.',
      'Pour un budget quotidien apaisé et vos premiers plans.',
    ), // [FR self-authored]
    features: [
      Msg(
        'Today, Activity, Goals, Insights and Plan ahead',
        'Aujourd’hui, Activité, Objectifs, Perspectives et Planifier',
      ),
      Msg(
        'Coach on your device or your own model, unlimited',
        'Coach sur votre appareil ou votre propre modèle, sans limite',
      ),
      Msg('10 Coach server turns a day', '10 échanges serveur avec Coach par jour'),
      Msg('Encrypted local backup and restore', 'Sauvegarde et restauration locales chiffrées'),
    ],
  ),
  Plan(
    name: Msg('Plus', 'Plus'),
    monthly: '5.99',
    forWhom: Msg(
      'For more coaching and managed backup across your devices.',
      'Pour plus d’accompagnement et une sauvegarde gérée sur vos appareils.',
    ), // [FR self-authored]
    features: [
      Msg('Everything in Free', 'Tout ce que comprend Gratuit'),
      Msg('40 Coach server turns a day', '40 échanges serveur avec Coach par jour'),
      Msg(
        'Managed encrypted backup across your devices',
        'Sauvegarde chiffrée gérée sur vos appareils',
      ),
    ],
  ),
]); // [FR self-authored]

const intelligenceLadder = Ladder(intelligence, [
  Plan(
    name: Msg('Free', 'Gratuit'),
    monthly: '0',
    forWhom: Msg(
      'For a private assistant on your own device.',
      'Pour un assistant privé sur votre propre appareil.',
    ), // [FR self-authored]
    features: [
      Msg(
        'Chat, photos, documents, memory and voice on your device or your own model, unlimited',
        'Clavardage, photos, documents, mémoire et voix sur votre appareil ou votre propre modèle, sans limite',
      ),
      Msg('10 Intelligence server turns a day', '10 échanges serveur avec Intelligence par jour'),
      Msg('Encrypted local backup and restore', 'Sauvegarde et restauration locales chiffrées'),
    ],
  ),
  Plan(
    name: Msg('Plus', 'Plus'),
    monthly: '9.99',
    forWhom: Msg(
      'For more cloud fallback and sync across your devices.',
      'Pour plus de repli infonuagique et la synchronisation entre vos appareils.',
    ), // [FR self-authored]
    features: [
      Msg('Everything in Free', 'Tout ce que comprend Gratuit'),
      Msg('60 Intelligence server turns a day', '60 échanges serveur avec Intelligence par jour'),
      Msg('Sync across your devices', 'Synchronisation entre vos appareils'),
    ],
  ),
]); // [FR self-authored]

const libraryLadder = Ladder(
  library,
  [
    Plan(
      name: Msg('Free', 'Gratuit'),
      monthly: '0',
      forWhom: Msg(
        'For the documents you need everywhere.',
        'Pour les documents dont vous avez besoin partout.',
      ), // [FR self-authored]
      features: [
        Msg('5 GB synced', '5 Go synchronisés'), // [FR self-authored]
        Msg(
          'Items on your device or your own storage, unlimited',
          'Éléments sur votre appareil ou votre propre stockage, sans limite',
        ),
      ],
    ),
    Plan(
      name: Msg('200 GB', '200 Go'),
      monthly: '4.99',
      forWhom: Msg('For documents and photos.', 'Pour les documents et les photos.'),
      features: [
        Msg('200 GB synced, end-to-end encrypted', '200 Go synchronisés, chiffrés de bout en bout'),
      ],
    ),
    Plan(
      name: Msg('500 GB', '500 Go'),
      monthly: '8.99',
      forWhom: Msg(
        'For a family’s photos and some films.',
        'Pour les photos d’une famille et quelques films.',
      ),
      features: [
        Msg('500 GB synced, end-to-end encrypted', '500 Go synchronisés, chiffrés de bout en bout'),
      ],
    ),
    Plan(
      name: Msg('1 TB', '1 To'),
      monthly: '15.99',
      forWhom: Msg('For a film collection.', 'Pour une collection de films.'),
      features: [
        Msg('1 TB synced, end-to-end encrypted', '1 To synchronisé, chiffré de bout en bout'),
      ],
    ),
  ],
  extras: [
    Msg(
      'If you go over, nothing gets deleted. New uploads just pause, and you can still open everything you’ve kept.',
      'Si vous dépassez, rien n’est supprimé. Les nouveaux envois s’arrêtent, et vous pouvez toujours ouvrir tout ce que vous avez gardé.',
    ),
  ],
); // [FR self-authored]

const careersLadder = Ladder(careers, [
  Plan(
    name: Msg('Free', 'Gratuit'),
    monthly: '0',
    forWhom: Msg('Applying is always free.', 'Postuler est toujours gratuit.'),
    features: [
      Msg('Profile, résumé, applying and tracking', 'Profil, CV, candidatures et suivi'),
      Msg(
        '20 Claire replies and 10 AI tool uses / month',
        '20 réponses de Claire et 10 utilisations des outils IA / mois',
      ),
      Msg(
        'Claire on your device or your own model, unlimited',
        'Claire sur votre appareil ou votre propre modèle, sans limite',
      ),
    ],
  ),
  Plan(
    name: Msg('Plus', 'Plus'),
    monthly: '9.99',
    forWhom: Msg('For an active search.', 'Pour une recherche active.'),
    features: [
      Msg(
        '300 Claire replies and 150 AI tool uses / month',
        '300 réponses de Claire et 150 utilisations des outils IA / mois',
      ),
      Msg(
        'The job-search agent, 30 jobs a night',
        'L’agent de recherche d’emploi, 30 emplois par nuit',
      ),
    ],
  ),
  Plan(
    name: Msg('3-month pass', 'Laissez-passer de 3 mois'),
    monthly: '24.99',
    once: Msg('once, for 3 months, no renewal', 'une fois, pour 3 mois, sans renouvellement'),
    forWhom: Msg(
      'Everything in Plus, ending on its own.',
      'Tout ce que comprend Plus, qui prend fin de lui-même.',
    ),
    features: [Msg('Nothing to cancel once you’re hired', 'Rien à annuler une fois embauché')],
  ),
]); // [FR self-authored]

/// Every app's plans, business apps first, as the plans page lists them.
const ladders = [
  hrLadder,
  pressLadder,
  opsLadder,
  sentinelLadder,
  wellnessLadder,
  investLadder,
  economieLadder,
  intelligenceLadder,
  libraryLadder,
  careersLadder,
];

// --------------------------------------------------------------- bundles --

/// A bundle: yearly only, one code per app (ADR-0033, decision 6), so no two
/// products' accounts are ever linked (ADR-0002).
class Bundle {
  const Bundle({
    required this.name,
    required this.includes,
    required this.needs,
    this.yearly,
    this.separately,
    this.rule,
    this.minApps = 0,
  });

  final Msg name;
  final Msg includes;

  /// Every app it covers must have its prices shown.
  final List<Product> needs;

  /// The yearly price in CAD, or null for a percentage rule.
  final String? yearly;

  /// What the same plans cost bought one by one, yearly.
  final String? separately;

  /// A rule instead of a price ("their yearly prices, less 15%").
  final Msg? rule;

  /// For a rule: how many apps on one side must show their prices.
  final int minApps;
}

const _business = [hr, press, ops, sentinel];
const _personal = [wellness, invest, library, careers];

const bundles = [
  Bundle(
    name: Msg('Any 2 apps', 'Deux applications au choix'),
    includes: Msg(
      'Two paid plans from the same side: for you, or for organizations. Any monthly plan counts, Personnel Scale and Partner too; the Carrières 3-month pass doesn’t.',
      'Deux forfaits payants du même côté : pour vous, ou pour les organisations. Tout forfait mensuel compte, y compris Scale et Partner de Personnel; le laissez-passer de 3 mois de Carrières, non.',
    ),
    needs: [],
    minApps: 2,
    rule: Msg('Their yearly prices, less 15%', 'Leurs prix annuels, moins 15 %'),
  ),
  Bundle(
    name: Msg('Any 3 apps', 'Trois applications au choix'),
    includes: Msg(
      'Three paid plans from the same side, on the same terms as Any 2 apps.',
      'Trois forfaits payants du même côté, aux mêmes conditions que Deux applications au choix.',
    ),
    needs: [],
    minApps: 3,
    rule: Msg('Their yearly prices, less 20%', 'Leurs prix annuels, moins 20 %'),
  ),
  Bundle(
    name: Msg('Personal Pass', 'Laissez-passer personnel'),
    includes: Msg(
      'Santé Plus, Investissement Plus, Archive 200 GB and Carrières Plus.',
      'Santé Plus, Investissement Plus, Archive 200 Go et Carrières Plus.',
    ),
    needs: _personal,
    yearly: '219',
    separately: '309.60',
  ),
  Bundle(
    name: Msg('Business Suite Starter', 'Suite Affaires Starter'),
    includes: Msg(
      'Personnel, Communication, Gestion and Contrôle, all at Starter.',
      'Personnel, Communication, Gestion et Contrôle, tous à Starter.',
    ),
    needs: _business,
    yearly: '690',
    separately: '910',
  ),
  Bundle(
    name: Msg('Business Suite Growth', 'Suite Affaires Growth'),
    includes: Msg('All four at Growth.', 'Les quatre à Growth.'),
    needs: _business,
    yearly: '1490',
    separately: '2060',
  ),
  Bundle(
    name: Msg('Business Suite Professional', 'Suite Affaires Professional'),
    includes: Msg('All four at Professional.', 'Les quatre à Professional.'),
    needs: _business,
    yearly: '2990',
    separately: '4360',
  ),
  Bundle(
    name: Msg('Dutiva Complete', 'Dutiva Complet'),
    includes: Msg(
      'Business Suite Growth for the organization, and a Personal Pass for its owner.',
      'La Suite Affaires Growth pour l’organisation, et un laissez-passer personnel pour son '
          'propriétaire.',
    ),
    needs: [..._business, ..._personal],
    yearly: '1590',
    separately: '2369.60',
  ),
]; // [FR self-authored]

/// The bundles that can be shown: switched on, and every app they cover
/// showing its prices. A percentage rule needs [Bundle.minApps] apps on one
/// side.
List<Bundle> get shownBundles {
  if (!bundlesShown) return const [];
  bool side(List<Product> s, int n) => s.where(priceShown).length >= n;
  return [
    for (final b in bundles)
      if (b.needs.isEmpty
          ? side(_business, b.minApps) || side(_personal, b.minApps)
          : b.needs.every(priceShown))
        b,
  ];
}
