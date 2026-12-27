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
    required this.tagline,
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

  /// The product's voice in a line, over its description in the home
  /// page's suite rows (the founder, 2026-12-24).
  final Msg tagline;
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

/// Dutiva Carrières, the candidate's side of the Personnel product (ADR-0026): the
/// job board for people looking for work, in its own app.
const careersApp = 'https://careers.dutiva.ca/app';

const hr = Product(
  id: 'hr',
  name: Msg.same('Dutiva Personnel'),
  path: Msg('/hr', '/fr/rh'),
  area: Msg('People and policies', 'Personnel et politiques'), // [FR self-authored]
  oneLine: Msg(
    'Grounded guidance for the people who make your organization work.',
    // [FR self-authored]
    'Des conseils fondés sur les règles, pour les gens qui font marcher votre organisation.',
  ),
  tagline: Msg(
    'Navigate the rules. Build the culture.',
    // [FR self-authored]
    'Déchiffrer les règles. Bâtir la culture.',
  ),
  access: Access.open,
  assistant: 'Ellis',
  side: Side.organizations,
  mark: 'marks/dutiva.webp',
  app: 'https://hr.dutiva.ca/app',
);

const invest = Product(
  id: 'invest',
  name: Msg.same('Dutiva Investissement'),
  path: Msg('/novera', '/fr/novera'),
  area: Msg('Your portfolio', 'Votre portefeuille'), // [FR self-authored]
  oneLine: Msg(
    'Track your investments. Understand your thesis. In plain words, always.',
    // [FR self-authored]
    'Suivez vos placements. Comprenez votre thèse. En mots simples, toujours.',
  ),
  tagline: Msg(
    'Clarity for your wealth.',
    // [FR self-authored]
    'La clarté pour votre patrimoine.',
  ),
  access: Access.invite,
  assistant: 'Tally',
  side: Side.you,
  mark: 'marks/invest.webp',
  app: 'https://invest.dutiva.ca/app',
);

const wellness = Product(
  id: 'wellness',
  name: Msg.same('Dutiva Santé'),
  path: Msg('/wellness', '/fr/mieux-etre'),
  area: Msg('Wellbeing', 'Mieux-être'), // [FR self-authored]
  oneLine: Msg(
    'Habits, journals, and check-ins. No employer access. No judgment.',
    // [FR self-authored]
    'Habitudes, journal et bilans. Aucun accès de l’employeur. Aucun jugement.',
  ),
  tagline: Msg(
    'Your private space. Your wellbeing.',
    // [FR self-authored]
    'Votre espace privé. Votre bien-être.',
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
  name: Msg.same('Dutiva Communication'),
  path: Msg('/press', '/fr/presse'),
  area: Msg('Press and communications', 'Presse et communications'), // [FR self-authored]
  oneLine: Msg(
    'Plan, publish, and listen. From the first draft to the final headline.',
    // [FR self-authored]
    'Planifier, publier, écouter. Du premier jet à la manchette finale.',
  ),
  tagline: Msg(
    'Your voice. Amplified.',
    // [FR self-authored]
    'Votre voix. Amplifiée.',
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
  name: Msg.same('Dutiva Gestion'),
  path: Msg('/ops', '/fr/ops'),
  area: Msg('Business operations', 'Opérations'), // [FR self-authored]
  oneLine: Msg(
    'Contacts, finances, governance. All in one place, so you can move with clarity.',
    // [FR self-authored]
    'Contacts, finances, gouvernance. Tout au même endroit, pour avancer avec clarté.',
  ),
  tagline: Msg(
    'The central nervous system of your organization.',
    // [FR self-authored]
    'Le système nerveux central de votre organisation.',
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
  name: Msg.same('Dutiva Contrôle'),
  path: Msg('/sentinel', '/fr/sentinel'),
  area: Msg('Security checks', 'Vérifications de sécurité'), // [FR self-authored]
  oneLine: Msg(
    'Asset registers, scheduled security checks and a record of what they find.',
    // [FR self-authored]
    'Registres d’actifs, vérifications de sécurité planifiées et suivi des constats.',
  ),
  tagline: Msg(
    'Know what you own. Protect what matters.',
    // [FR self-authored]
    'Sachez ce que vous possédez. Protégez ce qui compte.',
  ),
  access: Access.open,
  assistant: 'Vigil',
  app: 'https://sentinel.dutiva.ca/app',
  previewNote: _emptyBuild,
  side: Side.organizations,
  mark: 'marks/sentinel.webp',
);

/// What Communication, Gestion and Contrôle keep: since 2026-11-28 each runs on its own
/// live backend, with email sign-in (docs/wiki/Roadmap.md).
const _emptyBuild = Msg(
  'Sign in with your email. What you enter is saved to your organization’s account.',
  // [FR self-authored]
  'Connectez-vous avec votre courriel. Ce que vous saisissez est enregistré dans le compte de '
      'votre organisation.',
);

/// Dutiva Économie, the personal budgeting app consolidated from KindBudget.
/// It is presented before sign-in or distribution exists; its page claims only
/// what the transitional implementation already does.
const economie = Product(
  id: 'economie',
  name: Msg.same('Dutiva Économie'),
  path: Msg('/economy', '/fr/economie'),
  area: Msg('Your money', 'Votre argent'), // [FR self-authored]
  oneLine: Msg(
    'A calm budget, daily cash picture and dated plans, kept private on your device first.',
    // [FR self-authored]
    'Un budget apaisé, un portrait quotidien de votre argent et des plans datés, privés sur votre appareil d’abord.',
  ),
  tagline: Msg(
    'Money in good order. Without the noise.',
    // [FR self-authored]
    'Votre argent en bon ordre. Sans le bruit.',
  ),
  access: Access.preview,
  assistant: 'Coach',
  side: Side.you,
  mark: 'marks/economie.webp',
  previewNote: Msg(
    'There’s no public app or sign-in yet. The consolidation build keeps budgeting records encrypted on the device first; cloud transfer is separate and optional.',
    // [FR self-authored]
    'Il n’y a pas encore d’application publique ni de connexion. La version en consolidation garde les données budgétaires chiffrées sur l’appareil d’abord; le transfert infonuagique est distinct et optionnel.',
  ),
);

/// Dutiva Intelligence, the personal assistant product formed by merging the
/// Nova and standalone GenAI implementations.
const intelligence = Product(
  id: 'intelligence',
  name: Msg.same('Dutiva Intelligence'),
  path: Msg('/intelligence', '/fr/intelligence'),
  area: Msg('Your assistant', 'Votre assistant'), // [FR self-authored]
  oneLine: Msg(
    'Chat, photos, documents, memory, voice and reminders — on your device first, with cloud only as fallback.',
    // [FR self-authored]
    'Clavardage, photos, documents, mémoire, voix et rappels — sur votre appareil d’abord, l’infonuagique seulement en repli.',
  ),
  tagline: Msg(
    'Personal intelligence. Private by design.',
    // [FR self-authored]
    'Une intelligence personnelle. Privée par conception.',
  ),
  access: Access.preview,
  assistant: '',
  side: Side.you,
  mark: 'marks/intelligence.webp',
  previewNote: Msg(
    'There’s no public hosted app or sign-in yet. The merged Nova and GenAI implementation is local-first; optional cloud transfer stays off unless you turn it on.',
    // [FR self-authored]
    'Il n’y a pas encore d’application hébergée publique ni de connexion. L’implémentation fusionnée de Nova et GenAI est locale d’abord; le transfert infonuagique optionnel reste inactif tant que vous ne l’activez pas.',
  ),
);

const products = [hr, invest, wellness, economie, intelligence, press, ops, sentinel];

/// Dutiva Archive (Dutiva Archive, ADR-0028): a private vault for a person's own files. Its
/// testing build keeps real files on the device. It has no fact sheet yet,
/// so its page (pages/library.dart) claims only what is built.
const library = Product(
  id: 'library',
  name: Msg.same('Dutiva Archive'),
  path: Msg('/library', '/fr/bibliotheque'),
  area: Msg('Your files', 'Vos fichiers'), // [FR self-authored]
  oneLine: Msg(
    'Documents, books, films, music and photos, encrypted on your device.',
    // [FR self-authored]
    'Documents, livres, films, musique et photos, chiffrés sur votre appareil.',
  ),
  tagline: Msg(
    'Your files. Yours alone.',
    // [FR self-authored]
    'Vos fichiers. Rien qu’à vous.',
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

/// Dutiva Talent, listed beside the products: the candidate's side of HR
/// (ADR-0026). Its page (pages/support.dart) took over the address HR's
/// React job board had (ADR-0027, Amended 2026-11-26).
const careers = Product(
  id: 'careers',
  name: Msg.same('Dutiva Carrières'),
  path: Msg('/careers', '/fr/carrieres'),
  area: Msg('Your next job', 'Votre prochain emploi'), // [FR self-authored]
  oneLine: Msg(
    'Find roles from Canadian employers. Build your profile once. Apply everywhere.',
    // [FR self-authored]
    'Trouvez des postes chez des employeurs canadiens. Créez votre profil une fois. Postulez '
        'partout.',
  ),
  tagline: Msg(
    'Your next step. Simplified.',
    // [FR self-authored]
    'Votre prochaine étape. Simplifiée.',
  ),
  access: Access.open,
  assistant: '',
  side: Side.you,
  app: careersApp,
  // Its mark, the briefcase on the signal green the app draws
  // (tool/brand_icons.py careers), at 128 px, as Archive's is.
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

/// Whether every listed product is still in development. While it is, the
/// stage is said once a page by [stageLine] and the per-item chips carry
/// only how to get in, which genuinely differs app to app (the founder,
/// 2026-12-23: better than repeating it a million times). The day one app
/// opens, the stage chips return per item and the mixed stage line names
/// them — nothing else needs editing.
bool get allInDevelopment =>
    [...products, careers, library].every((p) => p.stage == Stage.development);

/// A product's chips: its stage where stages differ, then how to get in.
/// [extra] appends one more chip inside the row — the plans catalogue marks
/// each group's prices Early preview this way, once beside the app's name
/// instead of on every card (the founder, 2026-12-24).
String productChips(Lang l, Product p, {String? extra}) {
  final s = p.stage.label;
  final row = s == null || allInDevelopment
      ? '<span class="chip-row">${chip(l, p.access.label, p.access.kind)}'
      : '<span class="chip-row">${chip(l, s, 'early')}${chip(l, p.access.label, p.access.kind)}';
  return '$row${extra ?? ''}</span>';
}

/// The side pages' line about stage: said once for all of a page's apps,
/// and gone when none of them is in development.
Msg? stageLine(Iterable<Product> ps) {
  final dev = ps.where((p) => p.stage == Stage.development).length;
  if (dev == 0) return null;
  return dev == ps.length
      ? const Msg(
          'All apps shown here are in active development and will continue to evolve as we '
              'build them.',
          // [FR self-authored]
          'Toutes les applications présentées ici sont en développement actif et continueront '
              'd’évoluer à mesure que nous les bâtissons.',
        )
      : const Msg(
          'Apps marked In development will change as we build them.',
          // [FR self-authored]
          'Les applications marquées En développement changeront au fil de notre travail.',
        );
}

/// A product's name as the header and footer show it. The marketing names
/// are final (2026-12-24 amendment, docs/brand/product-names.md): "Dutiva"
/// and one word, the same in both languages; internal identifiers and
/// service addresses keep the earlier names until migration is approved.
Msg navLabel(Product p) => p.name;
