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

  /// Not open yet, but an early testing build can be tried (the founder,
  /// 2026-11-25, amending ADR-0027 decision 5 for the site): its card says
  /// what the build keeps.
  preview,

  /// Being built; not open yet.
  inDevelopment;

  Msg get label => switch (this) {
    Access.open => const Msg('Open to sign up', 'Inscription ouverte'), // [FR self-authored]
    Access.invite => const Msg('By invitation', 'Sur invitation'),
    Access.preview => const Msg('Early build', 'Version préliminaire'), // [FR self-authored]
    Access.inDevelopment => const Msg('In development', 'En développement'), // [FR self-authored]
  };

  /// The chip's style in site.css.
  String get kind => switch (this) {
    Access.open => 'open',
    Access.invite => 'invite',
    Access.preview => 'preview',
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
    required this.side,
    required this.mark,
    this.app,
    this.offeredByOrganizations = false,
    this.previewNote,
  });

  /// Not open yet: in development or an early preview.
  bool get notOpenYet => access == Access.preview || access == Access.inDevelopment;

  final String id;
  final Msg name;
  final Msg path;

  /// What the product is about, in a word or two, for the home page.
  final Msg area;
  final Msg oneLine;
  final Access access;

  /// The assistant's name, the same in both languages; empty for none.
  final String assistant;

  /// The side of the site the product is listed on.
  final Side side;

  /// A person's app that an organization can also offer its people
  /// (Wellness): listed for organizations too.
  final bool offeredByOrganizations;

  /// For an early preview: what its testing build keeps, in a line.
  final Msg? previewNote;

  /// The mark's source asset (assets/...), drawn by tool/brand_icons.py
  /// for every product (HR's is the company's maple leaf).
  final String mark;

  /// The product's own app, on its own subdomain at /app (ADR-0027,
  /// decision 3). For an early preview, its testing build there.
  final String? app;
}

/// Dutiva Careers, the candidate's side of the HR product (ADR-0026): the
/// job board for people looking for work, in its own app.
const careersApp = 'https://careers.dutiva.ca/app';

const hr = Product(
  id: 'hr',
  name: Msg('Dutiva HR', 'Dutiva RH'),
  path: Msg('/hr', '/fr/rh'),
  area: Msg('People and policies', 'Personnel et politiques'), // [FR self-authored]
  oneLine: Msg(
    'Ask an HR question, get grounded guidance, and leave with a document ready for review.',
    'Posez une question RH, obtenez des conseils ancrés dans les lois applicables et repartez '
        'avec un document prêt à réviser.',
  ),
  access: Access.open,
  assistant: 'Advisor',
  side: Side.organizations,
  mark: 'marks/dutiva.webp',
  app: 'https://hr.dutiva.ca/app',
);

const invest = Product(
  id: 'invest',
  name: Msg('Dutiva Invest', 'Dutiva Placements'),
  path: Msg('/invest', '/fr/invest'),
  area: Msg('Your portfolio', 'Votre portefeuille'), // [FR self-authored]
  oneLine: Msg(
    'Write down why you own each investment, and see in plain words whether that reason '
        'still holds.',
    'Notez pourquoi vous détenez chaque placement, et voyez en mots simples si cette raison '
        'tient toujours.',
  ),
  access: Access.invite,
  assistant: 'Tally',
  side: Side.you,
  mark: 'marks/invest.webp',
  app: 'https://invest.dutiva.ca/app',
);

const wellness = Product(
  id: 'wellness',
  name: Msg('Dutiva Wellness', 'Dutiva Mieux-être'),
  path: Msg('/wellness', '/fr/mieux-etre'),
  area: Msg('Wellbeing', 'Mieux-être'), // [FR self-authored]
  oneLine: Msg(
    'Check in each day, keep up your habits and write in a private journal, with Mira keeping '
        'track alongside you.',
    // [FR self-authored]
    'Faites le point chaque jour, gardez vos habitudes et écrivez dans un journal privé, avec '
        'Mira qui fait le suivi avec vous.',
  ),
  access: Access.open,
  assistant: 'Mira',
  side: Side.you,
  offeredByOrganizations: true,
  mark: 'marks/wellness.webp',
  app: 'https://wellness.dutiva.ca/app',
);

const press = Product(
  id: 'press',
  name: Msg('Dutiva Press', 'Dutiva Presse'),
  path: Msg('/press', '/fr/presse'),
  area: Msg('Press and communications', 'Presse et communications'), // [FR self-authored]
  oneLine: Msg(
    'A press desk where you plan campaigns, write releases in English and French, keep your '
        'media contacts and track your coverage.',
    // [FR self-authored]
    'Un bureau de presse où planifier vos campagnes, rédiger vos communiqués en français et en '
        'anglais, garder vos contacts médias et suivre vos retombées.',
  ),
  access: Access.preview,
  assistant: 'Paige',
  mark: 'marks/press.webp',
  app: 'https://press.dutiva.ca/app',
  previewNote: _emptyBuild,
  side: Side.organizations,
);

const ops = Product(
  id: 'ops',
  name: Msg('Dutiva Ops', 'Dutiva Opérations'),
  path: Msg('/ops', '/fr/ops'),
  area: Msg('Business operations', 'Opérations'), // [FR self-authored]
  oneLine: Msg(
    'One place for the records your organization runs on: contacts, work, documents, finance '
        'and governance.',
    // [FR self-authored]
    'Un seul endroit pour les dossiers sur lesquels repose votre organisation : contacts, '
        'travail, documents, finances et gouvernance.',
  ),
  access: Access.preview,
  assistant: 'Helm',
  mark: 'marks/ops.webp',
  app: 'https://ops.dutiva.ca/app',
  previewNote: _emptyBuild,
  side: Side.organizations,
);

const sentinel = Product(
  id: 'sentinel',
  name: Msg.same('Dutiva Sentinel'),
  path: Msg('/sentinel', '/fr/sentinel'),
  area: Msg('Security checks', 'Vérifications de sécurité'), // [FR self-authored]
  oneLine: Msg(
    'Keep a register of what your organization owns, have it checked on a schedule, and read '
        'what the checks find.',
    // [FR self-authored]
    'Tenez un registre de ce que votre organisation possède, faites-le vérifier selon un '
        'horaire et lisez ce que les vérifications trouvent.',
  ),
  access: Access.preview,
  assistant: 'Vigil',
  app: 'https://sentinel.dutiva.ca/app',
  previewNote: _emptyBuild,
  side: Side.organizations,
  mark: 'marks/sentinel.webp',
);

/// What Press, Ops and Sentinel's early builds keep: since 2026-11-28 each
/// runs on its own live backend, with email sign-in (docs/wiki/Roadmap.md).
const _emptyBuild = Msg(
  'An early build: sign in with your email to try it. What you enter is saved to your '
      'organization’s account.',
  // [FR self-authored]
  'Une version préliminaire : connectez-vous avec votre courriel pour l’essayer. Ce que vous '
      'saisissez est enregistré dans le compte de votre organisation.',
);

const products = [hr, invest, wellness, press, ops, sentinel];

/// Dutiva Library (Dutiva Bibliothèque, ADR-0028): a private vault for a person's own files. Its
/// testing build keeps real files on the device. It has no fact sheet yet,
/// so its page (pages/library.dart) claims only what is built.
const library = Product(
  id: 'library',
  name: Msg('Dutiva Library', 'Dutiva Bibliothèque'),
  path: Msg('/library', '/fr/bibliotheque'),
  area: Msg('Your files', 'Vos fichiers'), // [FR self-authored]
  oneLine: Msg(
    'A private place for your own documents, books, films, music and photos, encrypted on '
        'your device.',
    // [FR self-authored]
    'Un endroit privé pour vos propres documents, livres, films, musique et photos, chiffrés '
        'sur votre appareil.',
  ),
  access: Access.preview,
  assistant: '',
  side: Side.you,
  mark: 'marks/library.webp',
  app: 'https://library.dutiva.ca/app',
  previewNote: Msg(
    'An early build: there’s no sign-in yet, and your files stay on this device.',
    // [FR self-authored]
    'Une version préliminaire : pas encore de connexion, et vos fichiers restent sur cet '
        'appareil.',
  ),
);

/// Dutiva Careers, listed beside the products: the candidate's side of HR
/// (ADR-0026). Its page (pages/support.dart) took over the address HR's
/// React job board had (ADR-0027, Amended 2026-11-26).
const careers = Product(
  id: 'careers',
  name: Msg('Dutiva Careers', 'Dutiva Carrières'),
  path: Msg('/careers', '/fr/carrieres'),
  area: Msg('Your next job', 'Votre prochain emploi'), // [FR self-authored]
  oneLine: Msg(
    'Open roles from Canadian employers hiring through Dutiva. Build your profile once and '
        'apply.',
    // [FR self-authored]
    'Des postes ouverts d’employeurs canadiens qui recrutent avec Dutiva. Créez votre profil '
        'une fois et postulez.',
  ),
  access: Access.open,
  assistant: '',
  side: Side.you,
  app: careersApp,
  // Its mark, the briefcase on the signal green the app draws
  // (tool/brand_icons.py careers), at 128 px, as Library's is.
  mark: 'marks/careers.webp',
);

/// What each side lists, in order: what is open first.
List<Product> listedFor(Side side) => [
  for (final p in [...products, careers, library])
    if (p.side == side) p,
  if (side == Side.organizations) wellness,
]..sort((a, b) => a.access.index.compareTo(b.access.index));

/// Every Dutiva app is new (the founder, 2026-11-25): each carries this
/// beside how to get in.
const earlyPreview = Msg('Early preview', 'Aperçu'); // [FR self-authored]

/// "For organizations · Early preview · Open to sign up", as a product
/// page's eyebrow says it.
Msg sideAndStatus(Product p) => Msg(
  '${p.side.label.en} · ${earlyPreview.en} · ${p.access.label.en}',
  '${p.side.label.fr} · ${earlyPreview.fr} · ${p.access.label.fr}',
);

/// A product's name as the header and footer show it. The names are final
/// (2026-11-29, docs/brand/product-names.md): "Dutiva" and one word, the
/// word in French where it describes the product (Quebec's Charter).
Msg navLabel(Product p) => p.name;
