// The pricing pages: HR's own (/pricing), built here now instead of carried
// (ADR-0033: open Free, yearly billing, Scale and Partner), and the plans of
// every Dutiva app with the bundles (/plans). Each app's prices show only
// once lib/pricing.dart switches it on.

import '../hr_templates.dart';
import '../pricing.dart';
import '../products.dart';
import '../money.dart';
import '../site.dart';
import 'plan_abouts.dart';
import 'plan_tables.dart';

const pricingPath = Msg('/hr/pricing', '/fr/rh/tarifs');
const plansPath = Msg('/plans', '/fr/forfaits');

const _inc = Msg('Included', 'Inclus');
const _not = Msg('Not included', 'Non inclus');
const _unlimited = Msg('Unlimited', 'Illimité');
const _perMonthTh = Msg('/mo', '/mois');

String _wrapBand(String inner, {bool tint = false}) =>
    '<section class="band${tint ? ' tint' : ''}"><div class="wrap">\n$inner\n</div></section>';

/// Under every app's plans: they are shown early and can't be bought or
/// switched to yet (the founder, 2026-11-26).
const previewNote = Msg(
  'These plans and prices are what we’re planning. It’s an early preview, so you can’t buy or switch to any of them just yet.',
  'Ces forfaits et ces prix sont ceux que nous prévoyons. C’est un aperçu : vous ne pouvez pas encore acheter ces forfaits ni y passer.',
); // [FR self-authored]

// ------------------------------------------------------------- HR table --

class _Row {
  const _Row(this.th, this.cells);
  final Msg th;

  /// Free, Starter, Growth, Professional, Scale: true or false for
  /// included or not, else the words.
  final List<Object> cells;
}

class _Group {
  const _Group(this.heading, this.rows);
  final Msg heading;
  final List<_Row> rows;
}

const _all = [true, true, true, true, true];
const _paid = [false, true, true, true, true];
const _growthUp = [false, false, true, true, true];

Msg _per(String en, String fr) => Msg('$en / month', '$fr / mois');

final _groups = [
  _Group(const Msg('Access', 'Accès'), [
    const _Row(Msg('Workspace users', 'Utilisateurs de l’espace'), [
      Msg.same('1'),
      Msg.same('2'),
      Msg.same('5'),
      Msg.same('10'),
      Msg.same('25'), //
    ]),
    const _Row(Msg('Active employees', 'Employés actifs'), [
      Msg.same('5'),
      Msg.same('10'),
      Msg.same('50'),
      Msg.same('100'),
      Msg.same('250'),
    ]),
    const _Row(Msg('Active HR cases', 'Dossiers RH actifs'), [
      Msg.same('3'),
      _unlimited,
      _unlimited,
      _unlimited,
      _unlimited,
    ]),
    const _Row(Msg('Open tasks', 'Tâches ouvertes'), [
      Msg.same('10'),
      _unlimited,
      _unlimited,
      _unlimited,
      _unlimited,
    ]),
  ]),
  _Group(const Msg('Ellis (AI assistant)', 'Ellis (assistante IA)'), [
    _Row(const Msg('Ellis replies / month', 'Réponses d’Ellis / mois'), [
      _per('20', '20'),
      _per('80', '80'),
      _per('200', '200'),
      _per('400', '400'),
      _per('1,000', '1 000'),
    ]),
    const _Row(Msg('Ellis reply rollover', 'Report des réponses d’Ellis'), [
      false,
      Msg('Up to 80 for 90 days', 'Jusqu’à 80 pendant 90 jours'),
      Msg('Up to 200 for 90 days', 'Jusqu’à 200 pendant 90 jours'),
      Msg('Up to 400 for 90 days', 'Jusqu’à 400 pendant 90 jours'),
      Msg('Up to 1,000 for 90 days', 'Jusqu’à 1 000 pendant 90 jours'),
    ]),
    const _Row(Msg('Prepaid reply packs', 'Forfaits de réponses prépayés'), _paid),
    const _Row(Msg('Opt-in metered overage', 'Dépassement mesuré (sur demande)'), _paid),
    const _Row(Msg('Ellis’s memory across records', 'Mémoire d’Ellis entre dossiers'), _growthUp),
    const _Row(
      Msg(
        'Ellis on your device or your own model',
        'Ellis sur votre appareil ou votre propre modèle',
      ),
      [_unlimited, _unlimited, _unlimited, _unlimited, _unlimited],
    ), // [FR self-authored]
  ]),
  const _Group(Msg('Employees & cases', 'Employés et dossiers'), [
    _Row(Msg('Employee profiles', 'Profils d’employés'), _all),
    _Row(Msg('Employee notes', 'Notes sur les employés'), _all),
    _Row(Msg('Leave records', 'Dossiers de congé'), _all),
    _Row(Msg('Expiry tracking', 'Suivi des échéances'), _all),
    _Row(Msg('HR cases', 'Dossiers RH'), _all),
    _Row(Msg('Case notes', 'Notes de dossier'), _all),
    _Row(Msg('Tasks', 'Tâches'), _all),
    _Row(Msg('Calendar', 'Calendrier'), _all),
  ]),
  const _Group(Msg('Planning', 'Planification'), [
    _Row(Msg('Compliance findings', 'Constatations de conformité'), _all),
    _Row(Msg('Obligations', 'Obligations'), _all),
    _Row(Msg('Policy register', 'Registre des politiques'), _all),
    _Row(Msg('Policy review reminders', 'Rappels de révision des politiques'), _all),
  ]),
  _Group(const Msg('Documents', 'Documents'), [
    // By plan, from lib/hr_templates.dart (the founder, 2026-11-30).
    _Row(const Msg('Document templates', 'Modèles de documents'), [
      Msg(
        '${templatesUpTo(TemplateTier.free)} core',
        '${templatesUpTo(TemplateTier.free)} de base',
      ),
      Msg.same('${templatesUpTo(TemplateTier.starter)}'),
      Msg.same('${templatesUpTo(TemplateTier.growth)}'),
      Msg.same('${templatesUpTo(TemplateTier.professional)}'),
      Msg('All ${hrTemplates.length}', 'Les ${hrTemplates.length}'),
    ]), // [FR self-authored]
    _Row(const Msg('Saved documents', 'Documents enregistrés'), [
      const Msg('5 total', '5 au total'),
      _per('20', '20'),
      _per('100', '100'),
      _per('300', '300'),
      _per('1,000', '1 000'),
    ]),
    _Row(const Msg('Signature envelopes', 'Enveloppes de signature'), [
      const Msg('1 total', '1 au total'),
      _per('5', '5'),
      _per('25', '25'),
      _per('100', '100'),
      _per('300', '300'),
    ]),
    const _Row(Msg('PDF export', 'Export PDF'), _all),
    const _Row(Msg('Word (.docx) export', 'Export Word (.docx)'), _paid),
    const _Row(Msg('Document repository', 'Dépôt de documents'), _all),
  ]),
  const _Group(Msg('Workflows & guides', 'Flux et guides'), [
    _Row(Msg('Guided workflows', 'Flux guidés'), [
      Msg('3 selected', '3 sélectionnés'),
      Msg('All 12', 'Les 12'),
      Msg('All 12', 'Les 12'),
      Msg('All 12', 'Les 12'),
      Msg('All 12', 'Les 12'),
    ]),
    _Row(Msg('Reference guides', 'Guides de référence'), [
      Msg('All 8', 'Les 8'),
      Msg('All 8', 'Les 8'),
      Msg('All 8', 'Les 8'),
      Msg('All 8', 'Les 8'),
      Msg('All 8', 'Les 8'),
    ]),
    _Row(Msg('Links to official sources', 'Liens vers les sources officielles'), _all),
  ]),
  const _Group(Msg('Dashboard & analytics', 'Tableau de bord et analytique'), [
    _Row(Msg('Guided setup', 'Configuration guidée'), _all),
    _Row(Msg('Operational dashboard', 'Tableau de bord opérationnel'), _growthUp),
    _Row(Msg('Operational analytics', 'Analytique opérationnelle'), _growthUp),
    _Row(Msg('Compliance trends', 'Tendances de conformité'), _growthUp),
    _Row(Msg('Case aging insights', 'Analyse du vieillissement des dossiers'), _growthUp),
    _Row(Msg('Workforce insights', 'Analyse de l’effectif'), _growthUp),
  ]),
  const _Group(Msg('Workplace registers', 'Registres du milieu de travail'), [
    _Row(Msg('Communications register', 'Registre des communications'), _growthUp),
    _Row(Msg('Compensation register', 'Registre de la rémunération'), _growthUp),
    _Row(Msg('Wellbeing register', 'Registre du bien-être'), _growthUp),
  ]),
  const _Group(Msg('Support', 'Soutien'), [
    _Row(Msg('Help Centre', 'Centre d’aide'), _all),
    _Row(Msg('Support', 'Soutien'), [
      Msg('Email', 'Courriel'),
      Msg('Email', 'Courriel'),
      Msg('Email', 'Courriel'),
      Msg('Email', 'Courriel'),
      Msg('Email', 'Courriel'),
    ]),
    _Row(Msg('Support queue priority', 'Priorité dans la file de soutien'), [
      Msg('Standard', 'Standard'),
      Msg('Paid first', 'Payants d’abord'),
      Msg('Priority', 'Prioritaire'),
      Msg('Highest', 'La plus élevée'),
      Msg('Highest', 'La plus élevée'),
    ]),
    _Row(Msg('Initial reply (business days)', 'Première réponse (jours ouvrables)'), [
      Msg('2 days', '2 jours'),
      Msg('2 days', '2 jours'),
      Msg('1 day', '1 jour'),
      Msg('1 day', '1 jour'),
      Msg('1 day', '1 jour'),
    ]),
    _Row(Msg('Self-serve onboarding', 'Accueil en libre-service'), _all),
    _Row(Msg('Onboarding walkthrough on request', 'Visite d’accueil sur demande'), [
      false,
      false,
      Msg('On request', 'Sur demande'),
      true,
      true,
    ]),
    _Row(Msg('Scheduled onboarding call', 'Appel d’accueil planifié'), [
      false,
      false,
      false,
      true,
      true,
    ]),
  ]),
];

String _cell(Object c, Lang l) => switch (c) {
  true => '<span class="yes" role="img" aria-label="${esc(_inc.of(l))}"></span>',
  false => '<span class="no" role="img" aria-label="${esc(_not.of(l))}"></span>',
  final Msg m => esc(m.of(l)),
  _ => throw StateError('pricing: a cell is a bool or a Msg'),
};

String _hrTable(Lang l) {
  const caption = Msg(
    'Compare what each plan includes.',
    'Comparez ce que chaque forfait comprend.',
  );
  const features = Msg('Features', 'Fonctionnalités');
  final head = [
    '<th scope="col">${esc(features.of(l))}</th>',
    for (final p in hrLadder.plans)
      '<th scope="col">${esc(p.name.of(l))}<span class="sub">'
          '${esc(formatMoneyCad(p.monthly, l))}<span class="per">${esc(_perMonthTh.of(l))}</span>'
          '</span></th>',
  ].join();
  var n = 0;
  final body = _groups
      .map((g) {
        final rows = g.rows
            .map(
              (r) =>
                  '<tr><th scope="row">${featureWithAbout(l, 'about-hr-${n++}', r.th, aboutFor('hr', r.th))}</th>'
                  '${r.cells.map((c) => '<td>${_cell(c, l)}</td>').join()}</tr>',
            )
            .join('\n');
        // The group's words in a span stay at the left edge while the
        // plans scroll sideways on a phone (site.css, table.compare).
        return '<tbody><tr class="group"><th scope="rowgroup" colspan="6">'
            '<span>${esc(g.heading.of(l))}</span></th></tr>\n$rows\n</tbody>';
      })
      .join('\n');
  return '<div class="table-wrap" tabindex="0" role="region" aria-label="${esc(caption.of(l))}">'
      '<table class="compare hr-compare"><caption class="sr">${esc(caption.of(l))}</caption>'
      '<thead><tr>$head</tr></thead>\n$body\n</table></div>';
}

// How we count, in plain words (HR's footnotes, said again).
const _footnotes = [
  Msg(
    'Only active employees count. People you’ve let go or archived don’t.',
    'Seuls les employés actifs comptent. Les personnes parties ou archivées ne comptent pas.',
  ),
  Msg(
    'On a paid plan, Ellis replies you don’t use carry over for 90 days, up to one month’s worth. Replies from packs or overage don’t carry over.',
    'Sur un forfait payant, les réponses d’Ellis que vous n’utilisez pas restent 90 jours, jusqu’à l’équivalent d’un mois. Celles des forfaits prépayés ou du dépassement ne restent pas.',
  ),
  Msg(
    'A document counts the first time it’s saved. On Free that’s a lifetime total; paid plans start fresh each calendar month (UTC).',
    'Un document compte la première fois qu’il est enregistré. Sur le forfait gratuit, c’est un total pour toujours; les forfaits payants repartent à zéro chaque mois civil (UTC).',
  ),
  Msg(
    'A signature envelope counts the first time it’s sent, with the same rule: a lifetime total on Free, monthly on paid plans.',
    'Une enveloppe de signature compte au premier envoi, selon la même règle : un total pour toujours sur le forfait gratuit, par mois sur les forfaits payants.',
  ),
  Msg(
    'Reply times are how quickly we aim to get back to you the first time, not how quickly the problem will be solved.',
    'Les délais de réponse indiquent en combien de temps nous visons à vous répondre une première fois, pas en combien de temps le problème sera réglé.',
  ),
  Msg(
    'Templates are a starting point for you to review. A lawyer hasn’t approved them for your situation.',
    'Les modèles sont un point de départ à revoir. Aucun avocat ne les a approuvés pour votre situation.',
  ),
]; // [FR self-authored]

const _hrFaq = [
  Card(
    Msg('Is this legal advice?', 'Est-ce un avis juridique ?'),
    Msg(
      'No. Dutiva gives you general HR compliance guidance and document templates. If you’re dealing with a specific legal situation, talk to an employment lawyer.',
      'Non. Dutiva vous donne des orientations générales en conformité RH et des modèles de documents. Pour une situation juridique précise, parlez à un avocat en droit du travail.',
    ),
  ),
  Card(
    Msg('Which provinces do you cover?', 'Quelles provinces couvrez-vous ?'),
    Msg(
      'Ontario, Quebec and federally regulated workplaces. Alberta and British Columbia are next.',
      'L’Ontario, le Québec et les milieux de travail sous réglementation fédérale. L’Alberta et la Colombie-Britannique suivront.',
    ),
  ),
  Card(
    Msg('Is there a free trial?', 'Y a-t-il un essai gratuit ?'),
    Msg(
      'There’s nothing to run out. The Free plan is open to anyone and doesn’t expire. Once paid plans open, you’d move up when you need more people, more employees or more Ellis replies.',
      'Il n’y a rien qui expire. Le forfait gratuit est ouvert à tous et n’a pas de date de fin. Quand les forfaits payants ouvriront, vous passerez à l’un d’eux s’il vous faut plus de personnes, d’employés ou de réponses d’Ellis.',
    ),
  ),
  Card(
    Msg('How will billing work?', 'Comment la facturation fonctionnera-t-elle ?'),
    Msg(
      'Paid plans will be billed through Stripe, in Canadian dollars, monthly or yearly. Paying yearly costs ten times the monthly price, so you get two months free. You’ll be able to change or cancel whenever you like.',
      'Les forfaits payants seront facturés par Stripe, en dollars canadiens, au mois ou à l’année. À l’année, vous payez dix fois le prix mensuel : deux mois gratuits. Vous pourrez changer de forfait ou annuler quand vous voulez.',
    ),
  ),
  Card(
    Msg('Can I change plans later?', 'Pourrai-je changer de forfait plus tard ?'),
    Msg(
      'Yes. You’ll be able to move up, move down or cancel from your billing settings. A move down or a cancellation takes effect at the end of the period you’ve already paid for.',
      'Oui. Vous pourrez passer à un forfait supérieur ou inférieur, ou annuler, depuis vos paramètres de facturation. Un changement vers le bas ou une annulation prend effet à la fin de la période déjà payée.',
    ),
  ),
  Card(
    Msg('What about refunds?', 'Et les remboursements ?'),
    Msg(
      'It depends on your plan and how you pay. You can always cancel, and you keep access until the end of the period you’ve paid for. The Refund & Cancellation Policy has the full terms.',
      'Cela dépend de votre forfait et de votre mode de paiement. Vous pouvez toujours annuler, et vous gardez l’accès jusqu’à la fin de la période payée. La politique de remboursement et d’annulation donne les conditions complètes.',
    ),
  ),
  Card(
    Msg(
      'I’m a consultant with several clients. Do I need one plan each?',
      'Je suis conseiller et j’ai plusieurs clients. Me faut-il un forfait par client ?',
    ),
    Msg(
      'Each workspace belongs to one organization. The Partner plan is made for you: up to 10 client organizations, on one invoice.',
      'Chaque espace de travail appartient à une organisation. Le forfait Partner est fait pour vous : jusqu’à 10 organisations clientes, sur une seule facture.',
    ),
  ),
  Card(
    Msg('What if I need more Ellis replies?', 'Et s’il me faut plus de réponses d’Ellis ?'),
    Msg(
      'Every plan comes with a set number each month: 20 on Free, 80 on Starter, 200 on Growth, 400 on Professional and 1,000 on Scale. On a paid plan you can add a pack (50 for {money:CAD:5} or 200 for {money:CAD:15}), or turn on extra replies in Settings at {money:CAD:0.12} each, up to 500 a month.',
      'Chaque forfait comprend un nombre de réponses par mois : 20 sur Gratuit, 80 sur Starter, 200 sur Growth, 400 sur Professional et 1 000 sur Scale. Sur un forfait payant, vous pouvez ajouter un forfait prépayé (50 pour {money:CAD:5} ou 200 pour {money:CAD:15}), ou activer les réponses en trop dans les paramètres à {money:CAD:0.12} chacune, jusqu’à 500 par mois.',
    ),
  ),
]; // [FR self-authored]

/// HR's templates by the plan they first come with (lib/hr_templates.dart).
String _templateTiers(Lang l) {
  final cards = TemplateTier.values
      .map((tier) {
        final names = hrTemplates.where((t) => t.tier == tier).map((t) => esc(t.name.of(l)));
        final total = templatesUpTo(tier);
        final count = l.french ? '$total modèles en tout' : '$total templates in all';
        return '<li class="card"><h3>${esc(tier.heading.of(l))}</h3>'
            '<p class="fine">$count</p>'
            '<ul class="lines small">${names.map((n) => '<li>$n</li>').join()}</ul></li>';
      })
      .join('\n');
  return '<ul class="cards template-tiers">\n$cards\n</ul>'; // [FR self-authored]
}

String _faqCards(Lang l, List<Card> items) =>
    '<ul class="cards">\n${items.map((c) => '<li class="card"><h3>${esc(c.title.of(l))}</h3><p>${moneyText(c.body, l)}</p></li>').join('\n')}\n</ul>';

String _hrComparison(Lang l) =>
    '${comparisonLegend(l)}${_hrTable(l)}\n'
    '<p class="fine">${moneyText(const Msg('Partner: each client organization gets Starter’s limits, or Growth’s for {money:CAD:25} more a month, and all 50 templates.', 'Partner : chaque organisation cliente a les limites de Starter, ou celles de Growth pour {money:CAD:25} de plus par mois, et les 50 modèles.'), l)}</p>\n' // [FR self-authored]
    '<p class="fine">${esc(const Msg('Limits are per workspace. Here’s how we count:', 'Les limites s’appliquent à chaque espace de travail. Voici comment nous comptons :').of(l))}</p>\n' // [FR self-authored]
    '<ul class="lines small">${_footnotes.map((m) => '<li>${esc(m.of(l))}</li>').join()}</ul>';

List<CompareGroup> _comparisonFor(String id) => id == 'hr'
    ? [
        for (final g in _groups)
          CompareGroup(g.heading, [for (final r in g.rows) CompareRow(r.th, r.cells)]),
      ]
    : comparisonGroups(id)!;

const _differenceHeading = Msg('What changes between plans', 'Ce qui change entre les forfaits');
const _differenceIntro = Msg(
  'Only differences are listed here. The full table below includes every feature.',
  'Seules les différences sont présentées ici. Le tableau complet ci-dessous comprend toutes les fonctionnalités.',
); // [FR self-authored]

String _differences(Lang l, Ladder ladder) {
  final note = switch (ladder.product.id) {
    'hr' => const Msg(
      'Partner covers multiple client organizations; see its separate limits below.',
      'Partner couvre plusieurs organisations clientes; consultez ses limites distinctes ci-dessous.',
    ),
    'ops' => const Msg(
      'Growth and Professional have the same listed capabilities. Professional increases entity, member and reply limits.',
      'Growth et Professional ont les mêmes fonctionnalités présentées. Professional augmente les limites d’entités, de membres et de réponses.',
    ),
    'library' => const Msg(
      'All plans include the same listed features. Only synced storage capacity changes.',
      'Tous les forfaits comprennent les mêmes fonctionnalités présentées. Seule la capacité de stockage synchronisé change.',
    ),
    'careers' => const Msg(
      'Plus and the 3-month pass include the same features; their billing differs.',
      'Plus et le laissez-passer de 3 mois comprennent les mêmes fonctionnalités; leur facturation diffère.',
    ),
    _ => null,
  };
  return '<p class="fine">${esc(_differenceIntro.of(l))}</p>'
      '${planDifferences(l, ladder, _comparisonFor(ladder.product.id))}'
      '${note == null ? '' : '<p class="fine">${esc(note.of(l))}</p>'}';
} // [FR self-authored]

String _pricingHero(Lang l, Product p) => hero(
  l: l,
  eyebrow: p.name,
  title: Msg('${p.name.en} plans and pricing', 'Forfaits et tarifs de ${p.name.fr}'),
  lead: [
    p.oneLine,
    const Msg(
      'Prices are in Canadian dollars, before tax. Paying for a year gets you two months free.',
      'Les prix sont en dollars canadiens, avant taxes. Payer à l’année vous donne deux mois gratuits.',
    ),
  ],
  actions:
      button(p.path.of(l), const Msg('Explore the product', 'Découvrir le produit').of(l)) +
      button(
        plansPath.of(l),
        const Msg('Compare all products', 'Comparer tous les produits').of(l),
      ),
); // [FR self-authored]

String _pricingNotice(Lang l, Product p) =>
    '<div class="wrap">${productChips(l, p)}${notice(l, previewNote)}</div>';

/// Where to jump on a dedicated pricing page, which scrolls far (the
/// founder, 2026-12-24). The labels are short forms of the section titles
/// they land on, so the arrival reads as the same place.
String _pricingJumpNav(Lang l, Product p) {
  final items = [
    ('#differences', const Msg('What changes', 'Ce qui change')),
    ('#comparison', const Msg('What each plan includes', 'Ce que comprend chaque forfait')),
    if (p.id == 'hr') ...[
      ('#templates', const Msg('Templates', 'Modèles')),
      ('#faq', const Msg('Questions', 'Questions')),
    ],
  ];
  return '<nav class="wrap plans-jump" aria-label="${esc(const Msg('On this page', 'Sur cette page').of(l))}">'
      '${items.map((x) => '<a href="${x.$1}">${esc(x.$2.of(l))}</a>').join()}'
      '</nav>';
} // [FR self-authored]

String _hiddenPricing(Lang l, Product p) =>
    '${_pricingHero(l, p)}<div class="wrap"><p>${esc(const Msg('Its plans aren’t listed yet.', 'Ses forfaits ne sont pas encore présentés.').of(l))}</p></div>';

/// The same dedicated page template for every product. HR retains its
/// additional Partner/Scale and template information without changing limits.
Page productPricingPage(Ladder ladder) {
  final p = ladder.product;
  if (p.id == 'hr') return pricingPage;
  return Page(
    app: p.id,
    path: p.pricingPath,
    side: p.side,
    serifTitles: true,
    title: Msg(
      '${p.name.en} plans and pricing | Dutiva',
      'Forfaits et tarifs de ${p.name.fr} | Dutiva',
    ),
    description: Msg(
      'Compare every ${p.name.en} plan, feature and limit. Proposed prices in Canadian dollars.',
      'Comparez les forfaits, fonctionnalités et limites de ${p.name.fr}. Prix proposés en dollars canadiens.',
    ),
    body: (l) => !priceShown(p)
        ? _hiddenPricing(l, p)
        : [
            _pricingHero(l, p),
            _pricingNotice(l, p),
            _pricingJumpNav(l, p),
            _wrapBand(
              '${planCards(l, ladder.plans)}${ladder.extras.map((m) => '<p class="fine">${moneyText(m, l)}</p>').join()}',
            ),
            section(l, _differenceHeading, _differences(l, ladder), id: 'differences'),
            section(
              l,
              const Msg('What each plan includes', 'Ce que comprend chaque forfait'),
              comparisonLegend(l) + comparisonTable(l, ladder, _comparisonFor(p.id)),
              id: 'comparison',
            ),
          ].join('\n'),
  );
} // [FR self-authored]

final pricingPage = Page(
  app: 'hr',
  path: pricingPath,
  side: Side.organizations,
  serifTitles: true,
  title: const Msg(
    'Pricing — plans for Canadian employers | Dutiva',
    'Tarifs — forfaits pour les employeurs canadiens | Dutiva',
  ),
  description: const Msg(
    'Public CAD plans for Canadian employers — Free, Starter, Growth, Professional and Scale. '
        'Monthly or yearly billing, no setup fees, cancel anytime.',
    'Forfaits publics en CAD pour employeurs canadiens — Gratuit, Starter, Growth, Professional '
        'et Scale. Facturation mensuelle ou annuelle, sans frais d’installation, annulation en tout '
        'temps.',
  ), // [FR self-authored]
  body: (l) => !priceShown(hr)
      ? _hiddenPricing(l, hr)
      : [
          _pricingHero(l, hr),
          _pricingNotice(l, hr),
          _pricingJumpNav(l, hr),
          '<div class="wrap"><p class="fine">${esc(const Msg('No contracts and no setup fees. If you cancel, you keep your plan until the end of what you’ve paid for.', 'Pas de contrat et pas de frais d’installation. Si vous annulez, vous gardez le forfait jusqu’à la fin de la période payée.').of(l))}</p></div>',
          // No plan card has a button while every plan is an early preview
          // (the founder, 2026-11-26); the notice above says so once, and each
          // card's chip, instead of a "Not available yet" line on every card
          // (the 2026-11-30 audit).
          _wrapBand(
            '<h2 class="sr">${esc(const Msg('HR plans', 'Forfaits RH').of(l))}</h2>\n' // [FR self-authored]
            '${planCards(l, hrLadder.plans.take(4).toList())}\n'
            '${hrLadder.extras.map((m) => '<p class="fine">${moneyText(m, l)}</p>').join('\n')}',
          ),
          section(
            l,
            const Msg('More people, or more clients', 'Plus de personnes, ou plus de clients'),
            planCards(l, [hrScale, hrPartner]),
            intro: const Msg(
              'Scale is for employers with 101 to 250 active employees. Partner is for HR consultants '
                  'looking after several organizations, each in its own workspace.',
              'Scale est pour les employeurs de 101 à 250 employés actifs. Partner est pour les '
                  'conseillers RH qui s’occupent de plusieurs organisations, chacune dans son espace.',
            ), // [FR self-authored]
          ),
          '<div class="wrap">${'<ul class="chips">${const [
            Msg('No setup fees', 'Aucuns frais d’installation'),
            Msg('Cancel anytime', 'Annulation en tout temps'),
            Msg('Built in Ottawa', 'Conçu à Ottawa'), // [FR self-authored]
          ].map((m) => '<li class="chip">${esc(m.of(l))}</li>').join()}</ul>'}</div>',
          section(l, _differenceHeading, _differences(l, hrLadder), id: 'differences'),
          section(
            l,
            const Msg(
              'What each plan includes',
              'Ce que comprend chaque forfait',
            ), // [FR self-authored]
            _hrComparison(l),
            intro: const Msg(
              'On a paid plan, your support questions come straight to the people who build Dutiva.',
              'Sur un forfait payant, vos questions de soutien vont directement aux personnes qui '
                  'conçoivent Dutiva.',
            ),
            id: 'comparison',
          ),
          section(
            l,
            const Msg('Which templates each plan includes', 'Les modèles de chaque forfait'),
            _templateTiers(l),
            intro: const Msg(
              'Each plan includes everything in the plans before it. Free has the core templates; each '
                  'plan adds the ones that make sense for its size of team, and Scale and Partner have '
                  'all of them.',
              'Chaque forfait comprend tout ce que comprennent les précédents. Le forfait gratuit a les '
                  'modèles de base; chaque forfait ajoute ceux qui conviennent à la taille de son équipe, '
                  'et Scale et Partner les ont tous.',
            ), // [FR self-authored]
            tint: true,
            id: 'templates',
          ),
          section(
            l,
            const Msg('Common questions', 'Questions fréquentes'),
            _faqCards(l, _hrFaq),
            id: 'faq',
          ),
          _wrapBand(
            '<h2>${esc(const Msg('Still deciding?', 'Vous hésitez encore ?').of(l))}</h2>\n'
            '<p class="intro">${esc(const Msg('If something here doesn’t fit how you work, tell us. These plans aren’t final, and we’d rather hear it now.', 'Si quelque chose ici ne convient pas à votre façon de travailler, dites-le-nous. Ces forfaits ne sont pas définitifs, et nous préférons le savoir maintenant.').of(l))}</p>\n' // [FR self-authored]
            '<div class="actions">${button(const Msg('/contact?topic=sales', '/fr/contact?topic=sales').of(l), const Msg('Ask a question', 'Poser une question').of(l), primary: true)}</div>',
            tint: true,
          ), // [FR self-authored]
        ].join('\n'),
);

// ------------------------------------------------------------ all plans --

const _howPlansWork = [
  Card(
    Msg('Free stays free', 'Le gratuit reste gratuit'),
    Msg(
      'Every app has a free plan. It’s small, but it’s yours to keep, not a trial that runs out.',
      'Chaque application a un forfait gratuit. Il est modeste, mais il est à vous pour de bon : ce n’est pas un essai qui expire.',
    ),
  ),
  Card(
    Msg('What runs on your device is on us', 'Ce qui roule chez vous ne coûte rien'),
    Msg(
      'Anything that runs on your own device, your own model or your own storage is free and unlimited, whatever plan you’re on.',
      'Tout ce qui roule sur votre appareil, votre propre modèle ou votre propre stockage est gratuit et illimité, quel que soit votre forfait.',
    ),
  ),
  Card(
    Msg('Safety is never behind a paywall', 'La sécurité n’est jamais payante'),
    Msg(
      'Where an app offers crisis support and the 9-8-8 card, we don’t limit it, count it or charge for it.',
      'Là où une application offre du soutien en cas de crise et la carte 9-8-8, nous ne le limitons pas, ne le comptons pas et ne le facturons pas.',
    ),
  ),
  Card(
    Msg('Leaving costs nothing', 'Partir ne coûte rien'),
    Msg(
      'You’ll never pay to cancel, to take your data with you or to delete your account.',
      'Vous ne paierez jamais pour annuler, pour emporter vos données ou pour supprimer votre compte.',
    ),
  ),
]; // [FR self-authored] // [FR self-authored]

String _appPlans(Lang l, Ladder ladder, {AboutRenderer? aboutRenderer}) {
  final p = ladder.product;
  // Early preview marks prices, once beside the app's name — so only a
  // group whose prices show carries it.
  final head =
      '<span class="plan-anchor" id="plan-${p.id}"></span><h3 class="group">${esc(navLabel(p).of(l))} '
      '${productChips(l, p, extra: priceShown(p) ? chip(l, earlyPreview, 'early') : null)}</h3>';
  if (!priceShown(p)) {
    final later = p.notOpenYet
        ? const Msg(
            'Its plans will be listed here when it opens.',
            'Ses forfaits seront présentés ici à son ouverture.',
          )
        : const Msg('Its plans aren’t listed yet.', 'Ses forfaits ne sont pas encore présentés.');
    return '$head\n<p>${esc(later.of(l))}</p>'; // [FR self-authored]
  }
  final plans = p.id == 'hr' ? ladder.plans.take(4).toList() : ladder.plans;
  final table = _quickView(l, ladder, _comparisonFor(p.id), aboutRenderer: aboutRenderer);
  // The early-preview line is said once, at the top of the page, not under
  // every app (the 2026-11-30 audit).
  // Each plan's title nests under the app's heading.
  return '$head\n${planCards(l, plans, heading: 'h4')}\n'
      '${ladder.extras.map((m) => '<p class="fine">${moneyText(m, l)}</p>').join('\n')}\n$table';
}

/// An app's quick view (the founder, 2026-11-29): a card over the page with
/// the app's mark, its prices at a glance, what it does in short and its key
/// features, and the whole comparison under See all details. The browser's
/// own popover and a `<details>`: no script.
String _quickView(
  Lang l,
  Ladder ladder,
  List<CompareGroup> groups, {
  AboutRenderer? aboutRenderer,
}) {
  final p = ladder.product;
  final id = 'plans-${p.id}';
  final paid = ladder.plans.where((x) => !x.free).toList()
    ..sort((a, b) => _toCents(a.monthly).compareTo(_toCents(b.monthly)));
  final count = ladder.plans.length + (p.id == 'hr' ? 1 : 0);
  final prices = paid.isEmpty
      ? const Msg('Free', 'Gratuit').of(l)
      : (l.french
            ? 'Gratuit, ou à partir de ${formatMoneyCad(paid.first.monthly, l)} par mois · $count\u00a0forfaits'
            : 'Free, or from ${formatMoneyCad(paid.first.monthly, l)} a month · $count\u00a0plans');
  const every = Msg('On every plan', 'Sur chaque forfait');
  const some = Msg('On some plans', 'Sur certains forfaits');
  final rows = groups.expand((g) => g.rows).toList();
  final featured = p.id == 'hr'
      ? rows
            .where(
              (r) => const {
                'HR cases',
                'Document templates',
                'Links to official sources',
                'Ellis replies / month',
                'Word (.docx) export',
                'Operational analytics',
              }.contains(r.label.en),
            )
            .toList()
      : highlights(p.id).map((h) => highlightRow(p.id, h)!).toList();
  final chips = featured.map((r) {
    final all = onEveryPlan(r);
    return '<li class="${all ? 'q-all' : 'q-some'}">${esc(r.label.of(l))}'
        '<span class="sr"> (${esc((all ? every : some).of(l))})</span></li>';
  }).join();
  return '<button class="quick-open" popovertarget="$id">'
      '<span class="quick-open-title">${esc(const Msg('What each plan includes', 'Ce que comprend chaque forfait').of(l))}</span>'
      '<span class="quick-open-hint">${esc(const Msg('An overview, then every feature, plan by plan.', 'Un aperçu, puis chaque fonctionnalité, forfait par forfait.').of(l))}</span>'
      '</button>\n'
      '<p class="links"><a href="${p.pricingPath.of(l)}">${esc(const Msg('View pricing', 'Voir les tarifs').of(l))}</a></p>'
      '<div id="$id" popover class="quick" role="dialog" aria-labelledby="$id-t">\n'
      '<div class="quick-head"><img src="{asset:${p.mark}}" alt="" width="56" height="56" loading="lazy">'
      '<div><p class="quick-title" id="$id-t">${esc(navLabel(p).of(l))}</p>'
      '<p class="quick-price">${esc(prices)}</p></div></div>\n'
      '<div class="quick-panel">'
      '<p class="quick-label">${esc(const Msg('In short', 'En bref').of(l))}</p>'
      '<p>${esc(p.oneLine.of(l))}</p>'
      '<ul class="quick-chips">$chips</ul>'
      '<p class="quick-legend"><span class="q-all">${esc(every.of(l))}</span>'
      '<span class="q-some">${esc(some.of(l))}</span></p>'
      '</div>\n'
      '<details class="quick-all"><summary>${esc(const Msg('See all details', 'Voir tous les détails').of(l))}</summary>\n'
      '<h3>${esc(_differenceHeading.of(l))}</h3>${_differences(l, ladder)}'
      '<h3>${esc(const Msg('Full feature comparison', 'Comparaison complète des fonctionnalités').of(l))}</h3>'
      '${p.id == 'hr' ? planCards(l, [hrScale, hrPartner], heading: 'h4') + _hrComparison(l) : comparisonLegend(l) + comparisonTable(l, ladder, groups, aboutRenderer: aboutRenderer)}\n'
      '</details>\n'
      '<button class="about-close" popovertarget="$id">'
      '${esc(const Msg('Close', 'Fermer').of(l))}</button>\n'
      '</div>';
} // [FR self-authored]

String _cents(String amount) => amount.contains('.') ? amount : '$amount.00';

int _toCents(String a) {
  final s = _cents(a).split('.');
  return int.parse(s[0]) * 100 + int.parse(s[1].padRight(2, '0').substring(0, 2));
}

String _bundleTable(Lang l, List<Bundle> items) {
  const cols = [
    Msg('Bundle', 'Forfait groupé'),
    Msg('What it includes', 'Ce qu’il comprend'),
    Msg('Price per year', 'Prix par année'),
    Msg('Bought separately', 'Acheté séparément'),
    Msg('Saving', 'Économie'),
  ]; // [FR self-authored]
  String money(String a) => esc(formatMoneyCad(a, l));
  final rows = items
      .map((b) {
        final price = b.rule == null ? money(b.yearly!) : esc(b.rule!.of(l));
        final apart = b.separately == null ? '—' : money(b.separately!);
        final pct = b.separately == null
            ? (b.minApps == 2 ? 15 : 20)
            : ((_toCents(b.separately!) - _toCents(b.yearly!)) * 100 / _toCents(b.separately!))
                  .round();
        final saving = '$pct${l.french ? '\u00a0%' : '%'}';
        return '<tr class="bundle-row"><th scope="row">${esc(b.name.of(l))}</th>'
            '<td>${esc(b.includes.of(l))}</td>'
            '<td>$price</td><td>$apart</td><td>$saving</td></tr>';
      })
      .join('\n');
  final head = cols.map((c) => '<th scope="col">${esc(c.of(l))}</th>').join();
  return '<div class="table-wrap" tabindex="0" role="region" aria-label="${esc(cols.first.of(l))}">'
      '<table><thead><tr>$head</tr></thead>\n<tbody>$rows</tbody></table></div>';
}

final plansPage = Page(
  path: plansPath,
  serifTitles: true,
  title: const Msg(
    'Plans for every Dutiva app | Dutiva',
    'Forfaits de toutes les applications Dutiva | Dutiva',
  ),
  description: const Msg(
    'Every Dutiva app has a free plan that never runs out. What runs on your own device or model '
        'is free. Prices in CAD, before tax; yearly billing is ten times the monthly price.',
    'Chaque application Dutiva a un forfait gratuit qui n’expire jamais. Ce qui roule sur votre '
        'appareil ou votre modèle est gratuit. Prix en CAD, avant taxes; la facturation annuelle '
        'coûte dix fois le prix mensuel.',
  ), // [FR self-authored]
  body: (l) {
    final shown = shownBundles;
    final aboutRenderer = AboutRenderer();
    return [
      hero(
        l: l,
        eyebrow: const Msg('Plans', 'Forfaits'),
        title: const Msg(
          'Every Dutiva app has a free plan, and it doesn’t expire.',
          'Chaque application Dutiva a un forfait gratuit, et il n’expire pas.',
        ),
        lead: const [
          Msg(
            'Paid plans are for when you need more: more people, more storage or more assistant '
                'replies.',
            'Les forfaits payants servent quand il vous en faut plus : plus de personnes, plus de '
                'stockage ou plus de réponses de l’assistant.',
          ),
        ],
      ),
      // Said once for every app's plans below (the 2026-11-30 audit).
      '<div class="wrap">${notice(l, previewNote)}</div>',
      // The money facts, said once here instead of in the lead and on every
      // card (the founder, 2026-12-24).
      '<div class="wrap"><p class="fine">${esc(const Msg('Prices are in Canadian dollars, before tax, and paying for a year gets you two months free.', 'Les prix sont en dollars canadiens, avant taxes, et payer à l’année vous donne deux mois gratuits.').of(l))}</p></div>',
      // And the apps' stage said once for every product below, in place of
      // a chip on each group (the founder, 2026-12-23).
      if (stageLine(ladders.map((x) => x.product)) case final line?)
        '<div class="wrap"><p class="platform-stage fine">${esc(line.of(l))}</p></div>',
      '<nav class="wrap plans-jump" aria-label="${esc(const Msg('Find a product’s plans', 'Trouver les forfaits d’un produit').of(l))}">'
          '${ladders.map((x) => '<a href="#plan-${x.product.id}">${esc(navLabel(x.product).of(l))}</a>').join()}'
          '</nav>',
      // A signpost to what the long scroll would otherwise hide until its
      // end (the founder, 2026-12-24).
      if (shown.isNotEmpty)
        '<div class="wrap"><p class="fine">${esc(const Msg('Using more than one app?', 'Vous utilisez plus d’une application ?').of(l))} '
            '<a href="#bundles">${esc(const Msg('Bundles cost less', 'Les forfaits groupés coûtent moins cher').of(l))}</a>.</p></div>', // [FR self-authored]
      section(
        l,
        const Msg(
          'A few things that never change',
          'Ce qui ne change jamais',
        ), // [FR self-authored]
        cards(l, _howPlansWork),
      ),
      section(
        l,
        Side.organizations.label,
        ladders
            .where((x) => x.product.side == Side.organizations)
            .map((x) => _appPlans(l, x, aboutRenderer: aboutRenderer))
            .join('\n'),
        tint: true,
      ),
      section(
        l,
        Side.you.label,
        ladders
            .where((x) => x.product.side == Side.you)
            .map((x) => _appPlans(l, x, aboutRenderer: aboutRenderer))
            .join('\n'),
      ),
      if (shown.isNotEmpty)
        section(
          l,
          const Msg('Bundles', 'Forfaits groupés'),
          '${_bundleTable(l, shown)}\n<p class="fine">${esc(const Msg('Bundles are paid once a year. You get a separate code for each app, so every app keeps its own account and nothing is shared between them. Like the plans, bundles are an early preview: you can’t buy one yet.', 'Les forfaits groupés se paient une fois par année. Vous recevez un code distinct pour chaque application : chacune garde son propre compte et rien n’est partagé entre elles. Comme les forfaits, c’est un aperçu : vous ne pouvez pas encore en acheter un.').of(l))}</p>',
          titleSuffix: ' ${chip(l, earlyPreview, 'early')}',
          intro: const Msg(
            'If you use more than one app, a bundle costs less than paying for each.',
            'Si vous utilisez plus d’une application, un forfait groupé coûte moins cher que '
                'chacune à part.',
          ),
          tint: true,
          id: 'bundles',
        ), // [FR self-authored]
      aboutRenderer.html,
    ].join('\n');
  },
); // [FR self-authored]

/// formatMoney for a CAD amount.
String formatMoneyCad(String a, Lang l) => formatMoney(a, 'CAD', french: l.french);
