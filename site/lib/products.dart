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

  /// No sign-in yet: the app can be tried as it is (Library, on the
  /// device); its card says what it keeps.
  preview;

  Msg get label => switch (this) {
    Access.open => const Msg('Open to sign up', 'Inscription ouverte'), // [FR self-authored]
    Access.invite => const Msg('By invitation', 'Sur invitation'),
    Access.preview => const Msg(
      'No sign-in yet',
      'Sans connexion pour l’instant',
    ), // [FR self-authored]
  };

  /// The chip's style in site.css.
  String get kind => switch (this) {
    Access.open => 'open',
    Access.invite => 'invite',
    Access.preview => 'preview',
  };
}

/// Where a product stands, apart from how to get in ([Access]). Every app
/// is in development (the founder, 2026-11-29), and the pages are written to
/// stay true when one launches: its status shows only through this switch
/// (the chip, the eyebrow, the side pages' line and a page's "where it
/// stands"). Flip a product to [live] and those go; nothing else changes.
enum Stage {
  development,
  live;

  /// The chip; none once live.
  Msg? get label => switch (this) {
    Stage.development => const Msg('In development', 'En développement'), // [FR self-authored]
    Stage.live => null,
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
    this.stage = Stage.development,
  });

  /// No way to sign up yet (Library's on-device build).
  bool get notOpenYet => access == Access.preview;

  /// In development, or live (see [Stage]).
  final Stage stage;

  final String id;
  final Msg name;
  final Msg path;

  /// Every product has the same bilingual pricing route convention.
  Msg get pricingPath => Msg('${path.en}/pricing', '${path.fr}/tarifs');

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

  /// What the app keeps, in a line, where a reader should know before
  /// trying it.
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
  assistant: 'Ellis',
  side: Side.organizations,
  mark: 'marks/dutiva.webp',
  app: 'https://hr.dutiva.ca/app',
);

const invest = Product(
  id: 'invest',
  name: Msg.same('Dutiva Novera'),
  path: Msg('/novera', '/fr/novera'),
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
  access: Access.open,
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
  access: Access.open,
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
  access: Access.open,
  assistant: 'Vigil',
  app: 'https://sentinel.dutiva.ca/app',
  previewNote: _emptyBuild,
  side: Side.organizations,
  mark: 'marks/sentinel.webp',
);

/// What Press, Ops and Sentinel keep: since 2026-11-28 each runs on its own
/// live backend, with email sign-in (docs/wiki/Roadmap.md).
const _emptyBuild = Msg(
  'Sign in with your email. What you enter is saved to your organization’s account.',
  // [FR self-authored]
  'Connectez-vous avec votre courriel. Ce que vous saisissez est enregistré dans le compte de '
      'votre organisation.',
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
    'There’s no sign-in yet. Files stay on this device unless you choose your own storage server.',
    // [FR self-authored]
    'Pas encore de connexion. Les fichiers restent sur cet appareil, sauf si vous choisissez votre propre serveur de stockage.',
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

/// A plan or bundle not on sale yet (ADR-0033): the plans pages mark each
/// with this.
const earlyPreview = Msg('Early preview', 'Aperçu'); // [FR self-authored]

/// "For organizations · In development · Open to sign up", as a product
/// page's eyebrow says it; once live, without the middle. A page may say
/// how to get in its own way ([access]) and add to the end ([extra]).
Msg sideAndStatus(Product p, {Msg? access, List<Msg> extra = const []}) {
  final s = p.stage.label;
  List<String> parts(String Function(Msg) of) => [
    of(p.side.label),
    if (s != null) of(s),
    of(access ?? p.access.label),
    for (final m in extra) of(m),
  ];
  return Msg(parts((m) => m.en).join(' · '), parts((m) => m.fr).join(' · '));
}

/// A product's chips: its stage (while in development), then how to get in.
String productChips(Lang l, Product p) {
  final s = p.stage.label;
  return s == null
      ? '<span class="chip-row">${chip(l, p.access.label, p.access.kind)}</span>'
      : chips(l, s, p.access.label, p.access.kind);
}

/// The side pages' line about stage: said once for all of a page's apps,
/// and gone when none of them is in development.
Msg? stageLine(Iterable<Product> ps) {
  final dev = ps.where((p) => p.stage == Stage.development).length;
  if (dev == 0) return null;
  return dev == ps.length
      ? const Msg(
          'Every app here is in development, so each will change as we build it.',
          // [FR self-authored]
          'Toutes les applications ici sont en développement : chacune changera au fil de notre '
              'travail.',
        )
      : const Msg(
          'Apps marked In development will change as we build them.',
          // [FR self-authored]
          'Les applications marquées En développement changeront au fil de notre travail.',
        );
}

/// A product's name as the header and footer show it. The names are final
/// (2026-11-29, docs/brand/product-names.md): "Dutiva" and one word, the
/// word in French where it describes the product (Quebec's Charter).
Msg navLabel(Product p) => p.name;
