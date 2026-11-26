// The pricing pages: HR's own (/pricing), built here now instead of carried
// (ADR-0033: open Free, yearly billing, Scale and Partner), and the plans of
// every Dutiva app with the bundles (/plans). Each app's prices show only
// once lib/pricing.dart switches it on.

import '../pricing.dart';
import '../products.dart';
import '../money.dart';
import '../site.dart';

const pricingPath = Msg('/pricing', '/fr/tarifs');
const plansPath = Msg('/plans', '/fr/forfaits');

const _inc = Msg('Included', 'Inclus');
const _not = Msg('Not included', 'Non inclus');
const _unlimited = Msg('Unlimited', 'Illimité');
const _perMonthTh = Msg('/mo', '/mois');

String _wrapBand(String inner, {bool tint = false}) =>
    '<section class="band${tint ? ' tint' : ''}"><div class="wrap">\n$inner\n</div></section>';

/// Where a plan's button goes once it is on sale: for now every plan is an
/// early preview (the founder, 2026-11-26), so the card says so instead.
String _hrAction(Lang l, Plan p) => '<p class="fine">${esc(_notYet.of(l))}</p>';

const _notYet = Msg('Not available yet', 'Pas encore offert'); // [FR self-authored]

/// Under every app's plans: they are shown early and can't be bought or
/// switched to yet (the founder, 2026-11-26).
const previewNote = Msg(
  'Early preview: these plans aren’t on sale yet, and none can be bought or switched to.',
  'Aperçu : ces forfaits ne sont pas encore en vente, et aucun ne peut être acheté ni choisi.',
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
      Msg.same('1'), Msg.same('2'), Msg.same('5'), Msg.same('10'), Msg.same('25'), //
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
  _Group(const Msg('AI Advisor', 'Conseiller IA'), [
    _Row(const Msg('Advisor replies / month', 'Réponses du Conseiller / mois'), [
      _per('20', '20'),
      _per('80', '80'),
      _per('200', '200'),
      _per('400', '400'),
      _per('1,000', '1 000'),
    ]),
    const _Row(Msg('Advisor reply rollover', 'Report des réponses du Conseiller'), [
      false,
      Msg('Up to 80 for 90 days', 'Jusqu’à 80 pendant 90 jours'),
      Msg('Up to 200 for 90 days', 'Jusqu’à 200 pendant 90 jours'),
      Msg('Up to 400 for 90 days', 'Jusqu’à 400 pendant 90 jours'),
      Msg('Up to 1,000 for 90 days', 'Jusqu’à 1 000 pendant 90 jours'),
    ]),
    const _Row(Msg('Prepaid reply packs', 'Forfaits de réponses prépayés'), _paid),
    const _Row(Msg('Opt-in metered overage', 'Dépassement mesuré (sur demande)'), _paid),
    const _Row(
      Msg('Cross-record Advisor memory', 'Mémoire du Conseiller entre dossiers'),
      _growthUp,
    ),
    const _Row(
      Msg(
        'Advisor on your device or your own model',
        'Conseiller sur votre appareil ou votre propre modèle',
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
    const _Row(Msg('Document templates', 'Modèles de documents'), [
      Msg('All 50', 'Les 50'), Msg('All 50', 'Les 50'), Msg('All 50', 'Les 50'), //
      Msg('All 50', 'Les 50'), Msg('All 50', 'Les 50'),
    ]),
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
    _Row(Msg('Case aging insights', 'Insights sur le vieillissement des dossiers'), _growthUp),
    _Row(Msg('Workforce insights', 'Insights sur l’effectif'), _growthUp),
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
  final body = _groups
      .map((g) {
        final rows = g.rows
            .map(
              (r) =>
                  '<tr><th scope="row">${esc(r.th.of(l))}</th>'
                  '${r.cells.map((c) => '<td>${_cell(c, l)}</td>').join()}</tr>',
            )
            .join('\n');
        return '<tbody><tr class="group"><th scope="rowgroup" colspan="6">'
            '${esc(g.heading.of(l))}</th></tr>\n$rows\n</tbody>';
      })
      .join('\n');
  return '<div class="table-wrap" tabindex="0" role="region" aria-label="${esc(caption.of(l))}">'
      '<table><caption class="sr">${esc(caption.of(l))}</caption>'
      '<thead><tr>$head</tr></thead>\n$body\n</table></div>';
}

const _footnotes = [
  Msg(
    'Active employees only — terminated or archived profiles do not count.',
    'Employés actifs seulement — les profils résiliés ou archivés ne comptent pas.',
  ),
  Msg(
    'Unused included Advisor replies on paid plans may roll over for 90 days, up to one month of '
        'your current plan. Pack and overage replies do not roll over.',
    'Les réponses du Conseiller incluses et inutilisées sur les forfaits payants peuvent être '
        'reportées 90 jours, jusqu’à un mois de votre forfait actuel. Les réponses des forfaits '
        'prépayés et du dépassement ne se reportent pas.',
  ),
  Msg(
    'A document counts on first save to the repository. Free is a lifetime total; paid plans '
        'reset each calendar month (UTC).',
    'Un document compte à la première sauvegarde dans le dépôt. Le forfait gratuit est un total '
        'cumulatif ; les forfaits payants se réinitialisent chaque mois civil (UTC).',
  ), // [FR self-authored] (Free's total)
  Msg(
    'A signature envelope counts on first send. Free is a lifetime total; paid plans reset each '
        'calendar month (UTC).',
    'Une enveloppe de signature compte au premier envoi. Le forfait gratuit est un total '
        'cumulatif ; les forfaits payants se réinitialisent chaque mois civil (UTC).',
  ), // [FR self-authored] (Free's total)
  Msg(
    'Initial reply times are targets for a first response, not promises that the issue will be '
        'resolved in that window.',
    'Les délais de première réponse sont des cibles pour un premier avis, pas des promesses que '
        'le dossier sera résolu dans ce délai.',
  ),
  Msg(
    'Document templates are for review before use. They are not lawyer-approved for your '
        'situation.',
    'Les modèles de documents sont à revoir avant usage. Ils ne sont pas approuvés par un avocat '
        'pour votre situation.',
  ),
];

const _hrFaq = [
  Card(
    Msg('Is this legal advice?', 'Est-ce un avis juridique ?'),
    Msg(
      'No. Dutiva provides general HR compliance guidance and document templates. For specific '
          'legal situations, consult an employment lawyer.',
      'Non. Dutiva fournit des orientations générales en conformité RH et des modèles de '
          'documents. Pour une situation juridique précise, consultez un avocat en droit du '
          'travail.',
    ),
  ),
  Card(
    Msg('Which jurisdictions are covered?', 'Quelles juridictions sont couvertes ?'),
    Msg(
      'Ontario, Quebec, and Federal, with Alberta and British Columbia coming soon.',
      'Ontario, Québec et fédéral, avec l’Alberta et la Colombie-Britannique à venir.',
    ),
  ),
  Card(
    Msg('Is there a free trial?', 'Y a-t-il un essai gratuit ?'),
    Msg(
      'There’s no trial to run out: the Free plan is open to everyone and has no time limit. Pick '
          'a paid plan when you need more users, employees or Advisor replies.',
      'Il n’y a pas d’essai qui expire : le forfait gratuit est ouvert à tous, sans limite de '
          'durée. Choisissez un forfait payant quand il vous faut plus d’utilisateurs, d’employés '
          'ou de réponses du Conseiller.',
    ),
  ), // [FR self-authored]
  Card(
    Msg('How does billing work?', 'Comment fonctionne la facturation ?'),
    Msg(
      'Paid plans are billed securely through Stripe in Canadian dollars, monthly or yearly. '
          'Yearly billing costs ten times the monthly price: two months free. Manage or cancel '
          'your subscription anytime.',
      'Les forfaits payants sont facturés en toute sécurité via Stripe en dollars canadiens, '
          'mensuellement ou annuellement. La facturation annuelle coûte dix fois le prix mensuel : '
          'deux mois gratuits. Gérez ou annulez votre abonnement à tout moment.',
    ),
  ), // [FR self-authored]
  Card(
    Msg('Can I change plans later?', 'Puis-je changer de forfait plus tard ?'),
    Msg(
      'Yes. Upgrade, downgrade, or cancel anytime from your billing settings. Downgrades and '
          'cancellations take effect at the end of your current billing period.',
      'Oui. Passez à un forfait supérieur ou inférieur, ou annulez à tout moment depuis vos '
          'paramètres de facturation. Les rétrogradations et les annulations prennent effet à la '
          'fin de votre période de facturation en cours.',
    ),
  ),
  Card(
    Msg('What is your refund policy?', 'Quelle est votre politique de remboursement ?'),
    Msg(
      'Refund eligibility depends on your plan and billing period. You can cancel anytime — your '
          'access continues until the end of your billing period. See our Refund & Cancellation '
          'Policy for the full, current terms.',
      'L’admissibilité au remboursement dépend de votre forfait et de votre période de '
          'facturation. Vous pouvez annuler à tout moment — votre accès se poursuit jusqu’à la fin '
          'de votre période de facturation. Consultez notre politique de remboursement et '
          'd’annulation pour les conditions complètes et à jour.',
    ),
  ),
  Card(
    Msg(
      'Can I use one subscription for multiple clients?',
      'Puis-je utiliser un abonnement pour plusieurs clients ?',
    ),
    Msg(
      'Each workspace is for one organization. HR consultants managing several clients can use '
          'the Partner plan: up to 10 client organizations on one invoice.',
      'Chaque espace de travail est destiné à une organisation. Les conseillers RH qui gèrent '
          'plusieurs clients peuvent utiliser le forfait Partner : jusqu’à 10 organisations '
          'clientes sur une seule facture.',
    ),
  ), // [FR self-authored]
  Card(
    Msg(
      'Are extra Advisor replies part of a paid plan?',
      'Les réponses supplémentaires du Conseiller font-elles partie d’un forfait payant ?',
    ),
    Msg(
      'Each plan includes Advisor replies each month (Free 20, Starter 80, Growth 200, '
          'Professional 400, Scale 1,000). On paid plans you can buy prepaid packs (50 for '
          '{money:CAD:5}, 200 for {money:CAD:15}) and, in Settings, opt in to bill extra replies '
          'at {money:CAD:0.12} each (cap 500/month).',
      'Chaque forfait inclut des réponses du Conseiller chaque mois (Gratuit 20, Starter 80, '
          'Growth 200, Professional 400, Scale 1 000). Sur les forfaits payants, vous pouvez '
          'acheter des forfaits prépayés (50 pour {money:CAD:5}, 200 pour {money:CAD:15}) et, dans '
          'les paramètres, activer la facturation des réponses en trop à {money:CAD:0.12} chacune '
          '(plafond 500/mois).',
    ),
  ), // [FR self-authored] (Scale)
];

String _faqCards(Lang l, List<Card> items) =>
    '<ul class="cards">\n${items.map((c) => '<li class="card"><h3>${esc(c.title.of(l))}</h3><p>${moneyText(c.body, l)}</p></li>').join('\n')}\n</ul>';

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
  body: (l) => [
    hero(
      l: l,
      eyebrow: const Msg('Pricing', 'Tarifs'),
      title: const Msg(
        'Pick a plan that fits today. Upgrade when your HR work grows.',
        'Choisissez un forfait qui convient aujourd’hui. Évoluez quand vos RH grandissent.',
      ),
      lead: const [
        Msg(
          'No long-term contracts and no setup fees. Cancel anytime — your plan stays active '
              'until the end of your billing period. Prices in CAD.',
          'Aucun contrat à long terme ni frais d’installation. Annulez à tout moment — votre '
              'forfait reste actif jusqu’à la fin de votre période de facturation. Prix en CAD.',
        ),
      ],
      actions: button(
        plansPath.of(l),
        const Msg('Every Dutiva app’s plans', 'Les forfaits de chaque application Dutiva').of(l),
      ), // [FR self-authored]
    ),
    '<div class="wrap">${notice(l, previewNote)}</div>',
    _wrapBand(
      '${planCards(l, hrLadder.plans.take(4).toList(), action: (p) => _hrAction(l, p))}\n'
      '${hrLadder.extras.map((m) => '<p class="fine">${moneyText(m, l)}</p>').join('\n')}',
    ),
    section(
      l,
      const Msg('More people, or more clients', 'Plus de personnes, ou plus de clients'),
      planCards(l, [hrScale, hrPartner], action: (p) => _hrAction(l, p)),
      intro: const Msg(
        'Scale is for 101 to 250 active employees. Partner is for HR consultants who serve several '
            'organizations, each in its own workspace.',
        'Scale s’adresse aux employeurs de 101 à 250 employés actifs. Partner s’adresse aux '
            'conseillers RH qui servent plusieurs organisations, chacune dans son propre espace.',
      ), // [FR self-authored]
    ),
    '<div class="wrap">${'<ul class="chips">${const [
      Msg('Secure Stripe checkout', 'Paiement Stripe sécurisé'),
      Msg('No setup fees', 'Aucuns frais d’installation'),
      Msg('Cancel anytime', 'Annulation en tout temps'),
      Msg('Yearly: two months free', 'Annuel : deux mois gratuits'), // [FR self-authored]
      Msg('Privacy-first, built in Canada', 'Confidentialité d’abord, conçu au Canada'),
    ].map((m) => '<li class="chip">${esc(m.of(l))}</li>').join()}</ul>'}</div>',
    section(
      l,
      const Msg('Compare what each plan includes.', 'Comparez ce que chaque forfait comprend.'),
      '${_hrTable(l)}\n'
      '<p class="fine">${esc(const Msg('Limits apply to your active workspace. Footnotes explain how employees, documents, signatures, and Advisor rollover are counted. Initial-reply times are targets, not resolution promises.', 'Les limites s’appliquent à votre espace de travail actif. Les notes de bas de page expliquent le décompte des employés, documents, signatures et reports du Conseiller. Les délais de première réponse sont des cibles, pas des promesses de résolution.').of(l))}</p>\n'
      '<ul class="lines small">${_footnotes.map((m) => '<li>${esc(m.of(l))}</li>').join()}</ul>',
      intro: const Msg(
        'Paid plans include founder-led support. Billed securely through Stripe.',
        'Les forfaits payants comprennent un soutien mené par le fondateur. Facturés en toute '
            'sécurité via Stripe.',
      ),
    ),
    section(l, const Msg('Common questions', 'Questions fréquentes'), _faqCards(l, _hrFaq)),
    _wrapBand(
      '<h2>${esc(const Msg('Still deciding?', 'Vous hésitez encore ?').of(l))}</h2>\n'
      '<p class="intro">${esc(const Msg('These plans are an early preview. Questions before they open? Ask us.', 'Ces forfaits sont un aperçu. Des questions avant leur ouverture ? Écrivez-nous.').of(l))}</p>\n' // [FR self-authored]
      '<div class="actions">${button(const Msg('/contact?topic=sales', '/fr/contact?topic=sales').of(l), const Msg('Ask a question', 'Poser une question').of(l), primary: true)}</div>',
      tint: true,
    ), // [FR self-authored]
  ].join('\n'),
);

// ------------------------------------------------------------ all plans --

const _howPlansWork = [
  Card(
    Msg('Free never runs out', 'Le gratuit n’expire jamais'),
    Msg(
      'Every app has a free plan. It is small, but it is a plan, not a trial.',
      'Chaque application a un forfait gratuit. Il est modeste, mais c’est un forfait, pas un '
          'essai.',
    ),
  ),
  Card(
    Msg('Your device, your model, your storage', 'Votre appareil, votre modèle, votre stockage'),
    Msg(
      'What runs on your device, on your own model or in your own storage is free and unlimited, '
          'on every plan.',
      'Ce qui roule sur votre appareil, sur votre propre modèle ou dans votre propre stockage est '
          'gratuit et illimité, sur chaque forfait.',
    ),
  ),
  Card(
    Msg('Safety is never paid for', 'La sécurité n’est jamais payante'),
    Msg(
      'Where an app offers crisis support and the 9-8-8 card, they are never limited, counted or '
          'sold.',
      'Là où une application offre du soutien en cas de crise et la carte 9-8-8, ils ne sont '
          'jamais limités, comptés ni vendus.',
    ),
  ),
  Card(
    Msg('Leaving is never an extra', 'Partir n’est jamais un supplément'),
    Msg(
      'No plan charges you to cancel, to take your data with you or to delete your account.',
      'Aucun forfait ne vous facture pour annuler, emporter vos données ou supprimer votre '
          'compte.',
    ),
  ),
]; // [FR self-authored]

String _appPlans(Lang l, Ladder ladder) {
  final p = ladder.product;
  final head =
      '<h3 class="group">${esc(navLabel(p).of(l))} '
      '${chips(l, earlyPreview, p.access.label, p.access.kind)}</h3>';
  if (!priceShown(p)) {
    final later = p.notOpenYet
        ? const Msg(
            'Its plans will be listed here when it opens.',
            'Ses forfaits seront présentés ici à son ouverture.',
          )
        : const Msg('Its plans aren’t listed yet.', 'Ses forfaits ne sont pas encore présentés.');
    return '$head\n<p>${esc(later.of(l))}</p>'; // [FR self-authored]
  }
  final more = p.id == 'hr'
      ? '<p class="links"><a href="${pricingPath.of(l)}">${esc(const Msg('Compare every HR plan, Scale and Partner', 'Comparer chaque forfait RH, Scale et Partner').of(l))}</a></p>'
      : ''; // [FR self-authored]
  final plans = p.id == 'hr' ? ladder.plans.take(4).toList() : ladder.plans;
  final notYet = '<p class="fine">${esc(previewNote.of(l))}</p>\n';
  return '$head\n$notYet${planCards(l, plans)}\n'
      '${ladder.extras.map((m) => '<p class="fine">${moneyText(m, l)}</p>').join('\n')}\n$more';
}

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
        return '<tr><th scope="row">${esc(b.name.of(l))} ${chip(l, earlyPreview, 'early')}</th>'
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
    return [
      hero(
        l: l,
        eyebrow: const Msg('Plans', 'Forfaits'),
        title: const Msg(
          'Every app has a free plan that never runs out.',
          'Chaque application a un forfait gratuit qui n’expire jamais.',
        ),
        lead: const [
          Msg(
            'Paid plans add room: more people, more storage, more of the assistant on our servers. '
                'Prices in CAD, before tax. Yearly billing is ten times the monthly price, so two '
                'months are free.',
            'Les forfaits payants ajoutent de l’espace : plus de personnes, plus de stockage, plus '
                'de l’assistant sur nos serveurs. Prix en CAD, avant taxes. La facturation annuelle '
                'coûte dix fois le prix mensuel : deux mois sont gratuits.',
          ),
        ],
      ),
      section(
        l,
        const Msg('How every plan works', 'Comment fonctionnent tous les forfaits'),
        cards(l, _howPlansWork),
      ),
      section(
        l,
        Side.organizations.label,
        ladders
            .where((x) => x.product.side == Side.organizations)
            .map((x) => _appPlans(l, x))
            .join('\n'),
        tint: true,
      ),
      section(
        l,
        Side.you.label,
        ladders.where((x) => x.product.side == Side.you).map((x) => _appPlans(l, x)).join('\n'),
      ),
      if (shown.isNotEmpty)
        section(
          l,
          const Msg('Bundles', 'Forfaits groupés'),
          '${_bundleTable(l, shown)}\n<p class="fine">${esc(const Msg('Bundles are billed yearly. You receive one code per app, so each app keeps its own account and nothing is shared between them. Bundles are an early preview: they can’t be bought yet.', 'Les forfaits groupés sont facturés annuellement. Vous recevez un code par application : chacune garde son propre compte et rien n’est partagé entre elles. Les forfaits groupés sont un aperçu : ils ne peuvent pas encore être achetés.').of(l))}</p>',
          intro: const Msg(
            'Pick apps and save, or take a whole side at once.',
            'Choisissez des applications et économisez, ou prenez tout un côté d’un coup.',
          ),
          tint: true,
        ), // [FR self-authored]
    ].join('\n');
  },
); // [FR self-authored]

/// formatMoney for a CAD amount.
String formatMoneyCad(String a, Lang l) => formatMoney(a, 'CAD', french: l.french);
