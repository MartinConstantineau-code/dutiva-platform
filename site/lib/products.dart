// The Dutiva products the site presents, in the order the home page lists
// them: the three you can use today, then the three in development. Each
// product's page is in lib/pages/. What a page may claim comes from that
// product's fact sheet (AGENTS.md, Claims).

import 'site.dart';

/// Where a product stands today.
enum Access {
  /// Anyone may sign up.
  open,

  /// People are let in by invitation.
  invite,

  /// Being built; not open yet.
  inDevelopment;

  Msg get label => switch (this) {
    Access.open => const Msg('Open to sign up', 'Inscription ouverte'), // [FR self-authored]
    Access.invite => const Msg('By invitation', 'Sur invitation'),
    Access.inDevelopment => const Msg('In development', 'En développement'), // [FR self-authored]
  };

  /// The chip's style in site.css.
  String get kind => switch (this) {
    Access.open => 'open',
    Access.invite => 'invite',
    Access.inDevelopment => 'dev',
  };
}

class Product {
  const Product({
    required this.id,
    required this.name,
    required this.path,
    required this.area,
    required this.oneLine,
    required this.access,
    required this.assistant,
    this.mark,
    this.app,
  });

  final String id;
  final Msg name;
  final Msg path;

  /// What the product is about, in a word or two, for the home page.
  final Msg area;
  final Msg oneLine;
  final Access access;

  /// The assistant's name, the same in both languages.
  final String assistant;

  /// The mark's source asset (assets/...); null shows the product's
  /// initial on the shared green until its mark is drawn.
  final String? mark;

  /// The product's own app, on its own subdomain at /app (ADR-0027,
  /// decision 3). Null for a product not open yet: Press, Ops and Sentinel
  /// run testing builds at press., ops. and sentinel.dutiva.ca/app, which
  /// this site never links (ADR-0027, decision 5; ADR-0025, decision 5).
  final String? app;
}

/// Dutiva Careers, the candidate's side of the HR product (ADR-0026): the
/// job board for people looking for work, in its own app.
const careersApp = 'https://careers.dutiva.ca/app';

const hr = Product(
  id: 'hr',
  name: Msg.same('Dutiva'),
  path: Msg('/hr', '/fr/rh'),
  area: Msg('HR compliance', 'Conformité RH'),
  oneLine: Msg(
    'HR compliance support for Canadian employers.',
    'Soutien à la conformité RH pour les employeurs canadiens.',
  ),
  access: Access.open,
  assistant: 'Advisor',
  mark: 'marks/dutiva.webp',
  app: 'https://hr.dutiva.ca/app',
);

const invest = Product(
  id: 'invest',
  name: Msg.same('Dutiva Invest'),
  path: Msg('/invest', '/fr/invest'),
  area: Msg('Your portfolio', 'Votre portefeuille'), // [FR self-authored]
  oneLine: Msg(
    'Your portfolio in one place, checked every day, with Tally to help.',
    'Votre portefeuille au même endroit, vérifié chaque jour, avec Tally pour vous aider.',
  ),
  access: Access.invite,
  assistant: 'Tally',
  mark: 'marks/invest.webp',
  app: 'https://invest.dutiva.ca/app',
);

const wellness = Product(
  id: 'wellness',
  name: Msg('Dutiva Wellness', 'Dutiva Mieux-être'),
  path: Msg('/wellness', '/fr/mieux-etre'),
  area: Msg('Wellbeing', 'Mieux-être'), // [FR self-authored]
  oneLine: Msg(
    'A private space to keep track of how you’re doing.',
    'Un espace privé pour suivre comment vous allez.',
  ),
  access: Access.open,
  assistant: 'Mira',
  mark: 'marks/wellness.webp',
  app: 'https://wellness.dutiva.ca/app',
);

const press = Product(
  id: 'press',
  name: Msg.same('Dutiva Press'),
  path: Msg('/press', '/fr/presse'),
  area: Msg('Press and communications', 'Presse et communications'), // [FR self-authored]
  oneLine: Msg(
    'A press desk for your organization: campaigns, releases, media contacts and coverage.',
    // [FR self-authored]
    'Un bureau de presse pour votre organisation : campagnes, communiqués, contacts médias et retombées.',
  ),
  access: Access.inDevelopment,
  assistant: 'Paige',
);

const ops = Product(
  id: 'ops',
  name: Msg.same('Dutiva Ops'),
  path: Msg('/ops', '/fr/ops'),
  area: Msg('Business operations', 'Opérations'), // [FR self-authored]
  oneLine: Msg(
    'The records a business runs on: relationships, work, records, finance and governance.',
    // [FR self-authored]
    'Les dossiers sur lesquels repose une entreprise : relations, travail, documents, finances et gouvernance.',
  ),
  access: Access.inDevelopment,
  assistant: 'Helm',
);

const sentinel = Product(
  id: 'sentinel',
  name: Msg.same('Dutiva Sentinel'),
  path: Msg('/sentinel', '/fr/sentinel'),
  area: Msg('Security posture', 'Posture de sécurité'), // [FR self-authored]
  oneLine: Msg(
    'Keeps the register of what your organization owns, checks it on a schedule, and reports what it finds.',
    // [FR self-authored]
    'Tient le registre de ce que votre organisation possède, le vérifie selon un horaire et rapporte ce qu’il trouve.',
  ),
  access: Access.inDevelopment,
  assistant: 'Vigil',
  mark: 'marks/sentinel.webp',
);

const products = [hr, invest, wellness, press, ops, sentinel];

/// A product's name as the header and footer show it: HR's is "Dutiva",
/// the company's name, so it carries its area (Wellness's footer wording).
Msg navLabel(Product p) =>
    p == hr ? const Msg('Dutiva — HR compliance', 'Dutiva — conformité RH') : p.name;
