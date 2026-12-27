// What every non-HR app's plans include, in the same comparison-table shape
// as HR's pricing page. The rows are plan commitments for the early-preview
// prices (ADR-0033), grounded in each product's own pages, ADRs and wiki;
// they are not a claim that a product not yet open is open.

import '../pricing.dart';
import '../site.dart';
import 'plan_abouts.dart';

class CompareRow {
  const CompareRow(this.label, this.cells);
  final Msg label;
  final List<Object> cells;
}

class CompareGroup {
  const CompareGroup(this.heading, this.rows);
  final Msg heading;
  final List<CompareRow> rows;
}

const _yes2 = [true, true];
const _yes3 = [true, true, true];
const _yes4 = [true, true, true, true];
const _paid3 = [false, true, true, true];
const _growth4 = [false, false, true, true];
const _pro4 = [false, false, false, true];

/// The same cell on every one of a ladder's [n] plans.
List<Object> _every(int n, Object cell) => List<Object>.filled(n, cell);

Msg _month(Object n) => n is num ? Msg('$n / month', '$n / mois') : n as Msg;
Msg _day(Object n) => n is num ? Msg('$n / day', '$n / jour') : n as Msg;

const _unlimited = Msg('Unlimited', 'Illimité');
const _weekly = Msg('Weekly', 'Hebdomadaire');
const _daily = Msg('Daily', 'Quotidienne');
const _twiceDaily = Msg('Twice daily', 'Deux fois par jour');
const _neverMetered = Msg('Never metered', 'Jamais comptées'); // [FR self-authored]

// ------------------------------------------------- rows every app shares --

/// What runs on the device or the person's own model is free and unlimited
/// on every plan (ADR-0033, decision 1).
CompareRow _local(String who, int n) => CompareRow(
  Msg('$who on your device or your own model', '$who sur votre appareil ou votre propre modèle'),
  _every(n, _unlimited),
); // [FR self-authored]

/// Safety is never counted or sold (ADR-0033, decision 1): a crisis message
/// reaches no model, and the 9-8-8 card shows on every plan (each app's wiki).
CompareRow _crisis(int n) => CompareRow(
  const Msg('Crisis reply and the 9-8-8 card', 'Réponse de crise et carte 9-8-8'),
  _every(n, _neverMetered),
); // [FR self-authored]

/// How far the assistant may go for everyone, set by owners and admins (each
/// business app's agent ceiling, ADR-0034).
CompareRow _ceiling(String who, int n) => CompareRow(
  Msg(
    'Choose how far $who may go for your team',
    'Choisissez jusqu’où $who peut aller pour votre équipe',
  ),
  _every(n, true),
); // [FR self-authored]

/// Every app's help: written, in English or French (the support page).
CompareRow _help(int n) => CompareRow(
  const Msg('Written help in English or French', 'Aide écrite en français ou en anglais'),
  _every(n, true),
); // [FR self-authored]

const _helpHeading = Msg('Help', 'Aide'); // [FR self-authored]

List<CompareGroup>? comparisonGroups(String product) => switch (product) {
  'press' => _press,
  'ops' => _ops,
  'sentinel' => _sentinel,
  'wellness' => _wellness,
  'invest' => _invest,
  'economie' => _economie,
  'intelligence' => _intelligence,
  'library' => _library,
  'careers' => _careers,
  _ => null,
};

String comparisonTable(
  Lang l,
  Ladder ladder,
  List<CompareGroup> groups, {
  AboutRenderer? aboutRenderer,
}) {
  const caption = Msg(
    'Compare what each plan includes.',
    'Comparez ce que chaque forfait comprend.',
  );
  final width = ladder.plans.length + 1;
  final head = [
    '<th scope="col">${esc(const Msg('Features', 'Fonctionnalités').of(l))}</th>',
    for (final p in ladder.plans) '<th scope="col">${esc(p.name.of(l))}</th>',
  ].join();
  String cell(Object c) => switch (c) {
    true => '<td class="yi" aria-label="${esc(const Msg('Yes', 'Oui').of(l))}"></td>',
    false => '<td class="ni" aria-label="${esc(const Msg('No', 'Non').of(l))}"></td>',
    final Msg m => '<td>${esc(m.of(l))}</td>',
    _ => throw StateError('plan table: a cell is a bool or a Msg'),
  };
  var n = 0;
  final body = groups
      .map((g) {
        final rows = g.rows
            .map((r) {
              if (r.cells.length != ladder.plans.length) {
                throw StateError('plan table: ${r.label.en} has the wrong number of cells');
              }
              final about = aboutFor(ladder.product.id, r.label);
              final th = aboutRenderer == null
                  ? featureWithAbout(l, 'about-${ladder.product.id}-${n++}', r.label, about)
                  : aboutRenderer.feature(l, r.label, about);
              n++;
              return '<tr><th scope="row">$th</th>'
                  '${r.cells.map(cell).join()}</tr>';
            })
            .join('\n');
        return '<tbody><tr class="group"><th scope="rowgroup" colspan="$width">'
            '<span>${esc(g.heading.of(l))}</span></th></tr>\n$rows\n</tbody>';
      })
      .join('\n');
  return '<div class="table-wrap" tabindex="0" role="region" aria-label="${esc(caption.of(l))}">'
      '<table class="compare"><caption class="sr">${esc(caption.of(l))}</caption>'
      '<thead><tr>$head</tr></thead>\n$body\n</table></div>';
} // [FR self-authored]

/// Compare semantic bilingual values, not Msg object identity. Nothing is
/// inferred or added to a plan; this is a projection of the full matrix.
Object _valueKey(Object cell) => cell is Msg ? (cell.en, cell.fr) : cell;

bool variesByPlan(CompareRow row) => row.cells.map(_valueKey).toSet().length > 1;

String planDifferences(Lang l, Ladder ladder, List<CompareGroup> groups) {
  final rows = groups.expand((g) => g.rows).where(variesByPlan);
  if (rows.isEmpty) {
    return '<p>${esc(const Msg('These plans have the same listed features.', 'Ces forfaits ont les mêmes fonctionnalités présentées.').of(l))}</p>';
  }
  const caption = Msg('What changes between plans', 'Ce qui change entre les forfaits');
  String cell(Object c) => switch (c) {
    true => esc(const Msg('Included', 'Inclus').of(l)),
    false => esc(const Msg('Not included', 'Non inclus').of(l)),
    final Msg m => esc(m.of(l)),
    _ => throw StateError('Unexpected comparison cell'),
  };
  return '<div class="table-wrap" tabindex="0" role="region" aria-label="${esc(caption.of(l))}">'
      '<table class="compare plan-differences${ladder.product.id == 'hr' ? ' hr-compare' : ''}">'
      '<caption class="sr">${esc(caption.of(l))}</caption><thead><tr>'
      '<th scope="col">${esc(const Msg('Features and limits', 'Fonctionnalités et limites').of(l))}</th>'
      '${ladder.plans.map((p) => '<th scope="col">${esc(p.name.of(l))}</th>').join()}'
      '</tr></thead><tbody>'
      '${rows.map((r) => '<tr class="difference-row"><th scope="row">${esc(r.label.of(l))}</th>${r.cells.map((c) => '<td>${cell(c)}</td>').join()}</tr>').join()}'
      '</tbody></table></div>';
} // [FR self-authored]

String comparisonLegend(Lang l) =>
    '<p class="fine comparison-legend"><span class="yes" aria-hidden="true"></span> '
    '${esc(const Msg('Included', 'Inclus').of(l))} '
    '<span class="no" aria-hidden="true"></span> ${esc(const Msg('Not included', 'Non inclus').of(l))}</p>';

// --------------------------------------------------------------- Communication --

final _press = [
  const CompareGroup(Msg('The desk', 'Le bureau'), [
    CompareRow(Msg('Campaigns and editorial calendar', 'Campagnes et calendrier éditorial'), _yes4),
    CompareRow(
      Msg('Content drafting and scheduling', 'Rédaction et planification de contenu'),
      _yes4,
    ),
    CompareRow(Msg('Bilingual releases', 'Communiqués bilingues'), _yes4),
    CompareRow(Msg('Media outlets, contacts and lists', 'Médias, contacts et listes'), _yes4),
    CompareRow(
      Msg('Pitches handed to your own mail', 'Propositions remises à votre propre courriel'),
      _yes4,
    ),
    CompareRow(Msg('Press kit assets', 'Éléments du dossier de presse'), _yes4),
    CompareRow(Msg('Interview and crisis briefs', 'Notes d’entrevue et de crise'), _yes4),
    CompareRow(
      Msg(
        'Human approval before publishing or sending',
        'Approbation humaine avant publication ou envoi',
      ),
      _yes4,
    ),
  ]),
  CompareGroup(const Msg('Limits', 'Limites'), [
    const CompareRow(Msg('Members', 'Membres'), [
      Msg.same('1'),
      Msg.same('3'),
      Msg.same('8'),
      Msg.same('20'),
    ]),
    const CompareRow(Msg('Active campaigns', 'Campagnes actives'), [
      Msg.same('1'),
      Msg.same('5'),
      _unlimited,
      _unlimited,
    ]),
    CompareRow(const Msg('Paige server replies', 'Réponses serveur de Paige'), [
      _month(25),
      _month(100),
      _month(300),
      _month(800),
    ]),
  ]),
  const CompareGroup(Msg('Signal and newsroom', 'Signal et salle de presse'), [
    CompareRow(Msg('Public newsroom', 'Salle de presse publique'), _yes4),
    CompareRow(Msg('Coverage log and feeds', 'Journal de couverture et fils'), _yes4),
    CompareRow(
      Msg(
        'Search keywords and AI answers you track',
        'Mots-clés de recherche et réponses d’IA suivis',
      ),
      _yes4,
    ),
    CompareRow(Msg('Coverage sweep', 'Veille'), [_weekly, _daily, _daily, _twiceDaily]),
    CompareRow(
      Msg('Period reports and review roles', 'Rapports de période et rôles de révision'),
      _growth4,
    ),
    CompareRow(Msg('Newsroom on your own domain', 'Salle de presse sur votre domaine'), _pro4),
  ]),
  CompareGroup(const Msg('Paige and control', 'Paige et contrôle'), [
    _local('Paige', 4),
    const CompareRow(
      Msg('Drafts and proposals you review first', 'Brouillons et propositions à réviser d’abord'),
      _yes4,
    ),
    _ceiling('Paige', 4),
    _crisis(4),
    const CompareRow(
      Msg('Export and deletion when you leave', 'Export et suppression à votre départ'),
      _yes4,
    ),
  ]),
  CompareGroup(_helpHeading, [_help(4)]),
]; // [FR self-authored]

// ----------------------------------------------------------------- Gestion --

final _ops = [
  const CompareGroup(Msg('Records and work', 'Documents et travail'), [
    CompareRow(
      Msg('Minutes, resolutions and registers', 'Procès-verbaux, résolutions et registres'),
      _yes4,
    ),
    CompareRow(
      Msg('Entity registry and ownership tree', 'Registre des entités et arbre de détention'),
      _yes4,
    ),
    CompareRow(
      Msg('Accounts, deals and capital calls', 'Comptes, transactions et appels de capital'),
      _yes4,
    ),
    CompareRow(
      Msg('Filings coming due, marked when filed', 'Dépôts à venir, marqués une fois faits'),
      _yes4,
    ),
    CompareRow(Msg('Commitments and recurring tasks', 'Engagements et tâches récurrentes'), _yes4),
    CompareRow(Msg('Relationships and work records', 'Relations et dossiers de travail'), _yes4),
    CompareRow(
      Msg(
        'Documents with versions and a knowledge base',
        'Documents versionnés et base de connaissances',
      ),
      _yes4,
    ),
    CompareRow(
      Msg('Drafts handed to your own mail', 'Brouillons remis à votre propre courriel'),
      _yes4,
    ),
    CompareRow(Msg('Workflow runs and approvals', 'Exécutions de flux et approbations'), _paid3),
    CompareRow(
      Msg(
        'Human confirmation before consequential acts',
        'Confirmation humaine avant les actes importants',
      ),
      _yes4,
    ),
  ]),
  CompareGroup(const Msg('Limits', 'Limites'), [
    const CompareRow(Msg('Entities', 'Entités'), [
      Msg.same('1'),
      Msg.same('1'),
      Msg.same('5'),
      Msg.same('20'),
    ]),
    const CompareRow(Msg('Members', 'Membres'), [
      Msg.same('2'),
      Msg.same('5'),
      Msg.same('15'),
      Msg.same('40'),
    ]),
    CompareRow(const Msg('Helm server replies', 'Réponses serveur de Helm'), [
      _month(25),
      _month(100),
      _month(300),
      _month(800),
    ]),
    const CompareRow(Msg('Extra entity add-on', 'Ajout d’une entité'), _growth4),
  ]),
  CompareGroup(const Msg('Roles and control', 'Rôles et contrôle'), [
    const CompareRow(
      Msg('Owner, admin and member roles', 'Rôles de propriétaire, administrateur et membre'),
      _yes4,
    ),
    const CompareRow(
      Msg('Consultant roles with granted modules', 'Rôles de consultant avec modules accordés'),
      _growth4,
    ),
    const CompareRow(Msg('The audit trail', 'La piste d’audit'), _yes4),
    _local('Helm', 4),
    _ceiling('Helm', 4),
    _crisis(4),
    const CompareRow(
      Msg('Export and deletion when you leave', 'Export et suppression à votre départ'),
      _yes4,
    ),
  ]),
  CompareGroup(_helpHeading, [_help(4)]),
]; // [FR self-authored]

// ------------------------------------------------------------- Contrôle --

final _sentinel = [
  const CompareGroup(Msg('Estate and findings', 'Parc et constats'), [
    CompareRow(Msg('Verified assets', 'Actifs vérifiés'), [
      Msg.same('3'),
      Msg.same('15'),
      Msg.same('50'),
      Msg.same('150'),
    ]),
    CompareRow(
      Msg(
        'Passive DNS, certificate and header checks',
        'Vérifications passives des DNS, certificats et en-têtes',
      ),
      _yes4,
    ),
    CompareRow(
      Msg('Findings, triage and review queue', 'Constats, triage et file de révision'),
      _yes4,
    ),
    CompareRow(
      Msg('Posture mark and its last 30 readings', 'Note de posture et ses 30 dernières lectures'),
      _yes4,
    ),
    CompareRow(
      Msg(
        'Threat intel tied to your findings',
        'Renseignements sur les menaces liés à vos constats',
      ),
      _yes4,
    ),
    CompareRow(
      Msg(
        'Accepted risks, with a reason and an end date',
        'Risques acceptés, avec une raison et une échéance',
      ),
      _yes4,
    ),
    CompareRow(
      Msg('Import a scan you ran yourself (nmap)', 'Importer un balayage fait par vous (nmap)'),
      _yes4,
    ),
    CompareRow(
      Msg(
        'Verification required before active probes',
        'Vérification requise avant les sondes actives',
      ),
      _yes4,
    ),
    CompareRow(
      Msg(
        'Read-only checks, never remediation',
        'Vérifications en lecture seule, jamais de correction',
      ),
      _yes4,
    ),
  ]),
  const CompareGroup(Msg('Watching', 'Veille'), [
    CompareRow(Msg('Sweep frequency', 'Fréquence du balayage'), [
      _weekly,
      _daily,
      _daily,
      _twiceDaily,
    ]),
    CompareRow(
      Msg('Port scans on proven addresses', 'Balayage de ports sur les adresses prouvées'),
      _paid3,
    ),
    CompareRow(Msg('Matched advisories', 'Avis de sécurité correspondants'), _paid3),
    CompareRow(
      Msg(
        'Compliance ledger, attestations and exports',
        'Registre de conformité, attestations et exports',
      ),
      _growth4,
    ),
    CompareRow(Msg('10-asset add-on', 'Ajout de 10 actifs'), _paid3),
  ]),
  CompareGroup(const Msg('Vigil and control', 'Vigil et contrôle'), [
    CompareRow(const Msg('Vigil server replies', 'Réponses serveur de Vigil'), [
      _month(25),
      _month(100),
      _month(300),
      _month(800),
    ]),
    _local('Vigil', 4),
    _ceiling('Vigil', 4),
    _crisis(4),
    const CompareRow(
      Msg('Every probe and refusal logged', 'Chaque sonde et chaque refus consignés'),
      _yes4,
    ),
    const CompareRow(
      Msg('Export and deletion when you leave', 'Export et suppression à votre départ'),
      _yes4,
    ),
  ]),
  CompareGroup(_helpHeading, [_help(4)]),
]; // [FR self-authored]

// ------------------------------------------------------------- Santé --

final _wellness = [
  const CompareGroup(Msg('Your private record', 'Votre dossier privé'), [
    CompareRow(Msg('Check-ins, habits and journal', 'Bilans, habitudes et journal'), _yes2),
    CompareRow(Msg('Exercises, pauses and paths', 'Exercices, pauses et parcours'), _yes2),
    CompareRow(
      Msg('Trends and patterns, not verdicts', 'Tendances et motifs, pas de verdicts'),
      _yes2,
    ),
    CompareRow(Msg('A private face and handle', 'Un visage privé et un pseudonyme'), _yes2),
    CompareRow(Msg('Export and deletion', 'Export et suppression'), _yes2),
  ]),
  const CompareGroup(Msg('Community and safety', 'Communauté et sécurité'), [
    CompareRow(Msg('Home, Talk, Story and You', 'Accueil, Parler, Histoire et Vous'), _yes2),
    CompareRow(Msg('Moderated community', 'Communauté modérée'), _yes2),
    CompareRow(Msg('Crisis check and the 9-8-8 card', 'Vérification de crise et carte 9-8-8'), [
      _neverMetered,
      _neverMetered,
    ]),
  ]),
  CompareGroup(const Msg('Mira', 'Mira'), [
    _local('Mira', 2),
    CompareRow(const Msg('Mira server turns', 'Échanges serveur avec Mira'), [_day(10), _day(60)]),
    const CompareRow(Msg('Deep knowledge', 'Connaissances approfondies'), [false, true]),
    const CompareRow(
      Msg('Encrypted backup across your devices', 'Sauvegarde chiffrée sur vos appareils'),
      [false, true],
    ),
  ]),
  CompareGroup(_helpHeading, [_help(2)]),
]; // [FR self-authored]

// --------------------------------------------------------------- Invest --

final _invest = [
  const CompareGroup(Msg('Portfolio and plan', 'Portefeuille et plan'), [
    CompareRow(Msg('Unlimited holdings and accounts', 'Placements et comptes illimités'), _yes2),
    CompareRow(
      Msg(
        'TFSA, RRSP, FHSA, LIRA and non-registered accounts',
        'Comptes CELI, REER, CELIAPP, CRI et non enregistrés',
      ),
      _yes2,
    ),
    CompareRow(
      Msg('Portfolio ledger, cash and positions', 'Grand livre, liquidités et positions'),
      _yes2,
    ),
    CompareRow(Msg('Investment Charter and goals', 'Charte de placement et objectifs'), _yes2),
    CompareRow(Msg('Check-ups against your reasons', 'Bilans selon vos raisons'), _yes2),
    CompareRow(
      Msg(
        'Business checks: deal-breakers and early warnings',
        'Vérifications d’entreprise : critères éliminatoires et signes avant-coureurs',
      ),
      _yes2,
    ),
    CompareRow(
      Msg(
        'A money check-in, with amounts hidden on hard days',
        'Un bilan d’argent, avec les montants masqués les jours difficiles',
      ),
      _yes2,
    ),
    CompareRow(
      Msg(
        'Draft orders you review; nothing executes itself',
        'Ordres provisoires à réviser; rien ne s’exécute seul',
      ),
      _yes2,
    ),
    CompareRow(Msg('Export and deletion', 'Export et suppression'), _yes2),
  ]),
  const CompareGroup(Msg('Market context', 'Contexte du marché'), [
    CompareRow(Msg('Watchlist', 'Liste de surveillance'), _yes2),
    CompareRow(Msg('Full daily headlines', 'Toutes les manchettes du jour'), [false, true]),
    CompareRow(Msg('Active alerts', 'Alertes actives'), [false, Msg.same('50')]),
  ]),
  CompareGroup(const Msg('Tally', 'Tally'), [
    _local('Tally', 2),
    CompareRow(const Msg('Tally server turns', 'Échanges serveur avec Tally'), [
      _day(10),
      _day(40),
    ]),
    const CompareRow(
      Msg(
        'Explanations in plain language, not advice',
        'Explications en langage simple, pas des conseils',
      ),
      _yes2,
    ),
    _crisis(2),
  ]),
  CompareGroup(_helpHeading, [_help(2)]),
]; // [FR self-authored]

// -------------------------------------------------------------- Économie --

final _economie = [
  const CompareGroup(Msg('Your budget', 'Votre budget'), [
    CompareRow(
      Msg(
        'Daily budget estimate and one next action',
        'Estimation budgétaire quotidienne et une prochaine action',
      ),
      _yes2,
    ),
    CompareRow(
      Msg(
        'Spending, income, refunds and categories',
        'Dépenses, revenus, remboursements et catégories',
      ),
      _yes2,
    ),
    CompareRow(
      Msg('Savings, debts and contribution tracking', 'Épargne, dettes et suivi des contributions'),
      _yes2,
    ),
    CompareRow(
      Msg(
        'Dated forecasts and plan-ahead scenarios',
        'Prévisions datées et scénarios de planification',
      ),
      _yes2,
    ),
    CompareRow(
      Msg(
        'Registered-account contribution records',
        'Registres de contributions aux comptes enregistrés',
      ),
      _yes2,
    ),
    CompareRow(Msg('Export your records', 'Exporter vos données'), _yes2),
  ]),
  CompareGroup(const Msg('Coach and privacy', 'Coach et vie privée'), [
    CompareRow(
      Msg(
        'Coach on your device or your own model',
        'Coach sur votre appareil ou votre propre modèle',
      ),
      [_unlimited, _unlimited],
    ),
    CompareRow(const Msg('Coach server turns', 'Échanges serveur avec Coach'), [
      Msg('10 / day', '10 / jour'),
      Msg('40 / day', '40 / jour'),
    ]),
    CompareRow(
      Msg(
        'Spending notes and simple receipts read on your device first',
        'Notes de dépenses et reçus simples lus sur votre appareil d’abord',
      ),
      _yes2,
    ),
    CompareRow(
      Msg('Encrypted local backup and restore', 'Sauvegarde et restauration locales chiffrées'),
      _yes2,
    ),
    CompareRow(
      Msg(
        'Managed encrypted backup across your devices',
        'Sauvegarde chiffrée gérée sur vos appareils',
      ),
      [false, true],
    ),
    CompareRow(
      Msg('Export and deletion when you leave', 'Export et suppression à votre départ'),
      _yes2,
    ),
  ]),
  CompareGroup(_helpHeading, [_help(2)]),
]; // [FR self-authored]

// ----------------------------------------------------------- Intelligence --

final _intelligence = [
  const CompareGroup(Msg('Your assistant', 'Votre assistant'), [
    CompareRow(
      Msg(
        'Text chat on your device or your own model',
        'Clavardage texte sur votre appareil ou votre propre modèle',
      ),
      [_unlimited, _unlimited],
    ),
    CompareRow(
      Msg(
        'Photo understanding on your device first',
        'Compréhension des photos sur votre appareil d’abord',
      ),
      _yes2,
    ),
    CompareRow(
      Msg(
        'Documents and notes searched for context',
        'Documents et notes consultés pour le contexte',
      ),
      _yes2,
    ),
    CompareRow(
      Msg('Memory you review and control', 'Une mémoire que vous révisez et contrôlez'),
      _yes2,
    ),
    CompareRow(Msg('Voice input and spoken replies', 'Saisie vocale et réponses parlées'), _yes2),
    CompareRow(Msg('Reminders and routines', 'Rappels et routines'), _yes2),
  ]),
  CompareGroup(const Msg('Cloud and sync', 'Infonuagique et synchronisation'), [
    CompareRow(const Msg('Intelligence server turns', 'Échanges serveur avec Intelligence'), [
      Msg('10 / day', '10 / jour'),
      Msg('60 / day', '60 / jour'),
    ]),
    CompareRow(
      Msg(
        'Cloud fallback when local inference cannot answer',
        'Repli infonuagique quand l’inférence locale ne peut pas répondre',
      ),
      _yes2,
    ),
    CompareRow(
      Msg('Cloud sync off by default', 'Synchronisation infonuagique inactive par défaut'),
      _yes2,
    ),
    CompareRow(Msg('Sync across your devices', 'Synchronisation entre vos appareils'), [
      false,
      true,
    ]),
  ]),
  const CompareGroup(Msg('Control', 'Contrôle'), [
    CompareRow(
      Msg('Encrypted local backup and restore', 'Sauvegarde et restauration locales chiffrées'),
      _yes2,
    ),
    CompareRow(
      Msg('Export and deletion when you leave', 'Export et suppression à votre départ'),
      _yes2,
    ),
  ]),
  CompareGroup(_helpHeading, [_help(2)]),
]; // [FR self-authored]

// -------------------------------------------------------------- Archive --

final _library = [
  CompareGroup(const Msg('Your shelf', 'Votre tablette'), [
    const CompareRow(
      Msg('Documents, books, photos, audio and video', 'Documents, livres, photos, audio et vidéo'),
      _yes4,
    ),
    const CompareRow(
      Msg(
        'Open and play them in the app, where you left off',
        'Ouvrez-les et lisez-les dans l’application, là où vous étiez',
      ),
      _yes4,
    ),
    const CompareRow(Msg('Collections, tags and notes', 'Collections, étiquettes et notes'), _yes4),
    const CompareRow(
      Msg('Search, including the words inside files', 'Recherche, y compris le texte des fichiers'),
      _yes4,
    ),
    const CompareRow(Msg('Offline access on the device', 'Accès hors ligne sur l’appareil'), _yes4),
    CompareRow(
      const Msg(
        'Items on your device or own storage',
        'Éléments sur votre appareil ou votre propre stockage',
      ),
      _every(4, _unlimited),
    ),
    const CompareRow(
      Msg('A way back after deletion', 'Un retour possible après suppression'),
      _yes4,
    ),
  ]),
  CompareGroup(const Msg('Sync', 'Synchronisation'), [
    const CompareRow(
      Msg('End-to-end encrypted sync', 'Synchronisation chiffrée de bout en bout'),
      _yes4,
    ),
    const CompareRow(Msg('Synced storage', 'Stockage synchronisé'), [
      Msg('5 GB', '5 Go'),
      Msg('200 GB', '200 Go'),
      Msg('500 GB', '500 Go'),
      Msg('1 TB', '1 To'),
    ]),
    const CompareRow(
      Msg(
        'Over the limit: uploads pause, nothing deleted',
        'Au-delà de la limite : les envois s’arrêtent, rien n’est supprimé',
      ),
      _yes4,
    ),
  ]),
  CompareGroup(_helpHeading, [_help(4)]),
]; // [FR self-authored]

// -------------------------------------------------------------- Carrières --

final _careers = [
  const CompareGroup(Msg('Your search', 'Votre recherche'), [
    CompareRow(Msg('Profile and résumé', 'Profil et CV'), _yes3),
    CompareRow(Msg('Résumé read on your device', 'CV lu sur votre appareil'), _yes3),
    CompareRow(
      Msg(
        'The public job board, with search and filters',
        'Le tableau public d’offres d’emploi, avec recherche et filtres',
      ),
      _yes3,
    ),
    CompareRow(Msg('Applying and application tracking', 'Candidatures et suivi'), _yes3),
    CompareRow(Msg('Withdraw an application', 'Retirer une candidature'), _yes3),
    CompareRow(Msg('Export and deletion', 'Export et suppression'), _yes3),
  ]),
  CompareGroup(const Msg('Claire and the tools', 'Claire et les outils'), [
    _local('Claire', 3),
    CompareRow(const Msg('Claire server replies', 'Réponses serveur de Claire'), [
      _month(20),
      _month(300),
      _month(300),
    ]),
    CompareRow(const Msg('AI tool uses', 'Utilisations des outils IA'), [
      _month(10),
      _month(150),
      _month(150),
    ]),
    const CompareRow(
      Msg(
        'Tailor a résumé, draft a cover letter, score a match and prepare for an interview',
        'Adapter un CV, rédiger une lettre, évaluer une correspondance et préparer une entrevue',
      ),
      _yes3,
    ),
    _crisis(3),
  ]),
  const CompareGroup(Msg('The job-search agent', 'L’agent de recherche d’emploi'), [
    CompareRow(
      Msg('Prepared packages you send or skip', 'Ensembles préparés à envoyer ou à laisser'),
      [false, true, true],
    ),
    CompareRow(Msg('Jobs reviewed each night', 'Emplois passés en revue chaque nuit'), [
      false,
      Msg.same('30'),
      Msg.same('30'),
    ]),
    CompareRow(
      Msg(
        'Approve each one, or let it apply for you',
        'Approuver chacune, ou le laisser postuler pour vous',
      ),
      [false, true, true],
    ),
    CompareRow(
      Msg(
        'Your consent before anything is sent in your name',
        'Votre consentement avant tout envoi en votre nom',
      ),
      _yes3,
    ),
  ]),
  CompareGroup(const Msg('Billing and help', 'Facturation et aide'), [
    const CompareRow(Msg('How it’s billed', 'Mode de facturation'), [
      Msg('Free', 'Gratuit'),
      Msg('Monthly or yearly', 'Au mois ou à l’année'),
      Msg('Once, ending after 3 months', 'Une fois, se termine après 3 mois'),
    ]),
    _help(3),
  ]),
]; // [FR self-authored]

// ----------------------------------------------------------- highlights --

/// A key feature shown as a chip on an app's quick view: a short name, and
/// the comparison row it stands for, which says whether every plan has it.
class Highlight {
  const Highlight(this.chip, this.row);
  final Msg chip;

  /// The row's English label in [comparisonGroups].
  final String row;
}

/// The comparison row a highlight stands for.
CompareRow? highlightRow(String product, Highlight h) {
  for (final g in comparisonGroups(product) ?? const <CompareGroup>[]) {
    for (final r in g.rows) {
      if (r.label.en == h.row) return r;
    }
  }
  return null;
}

/// Whether every plan has a row's feature: no cell says "not included".
bool onEveryPlan(CompareRow r) => !r.cells.contains(false);

List<Highlight> highlights(String product) => switch (product) {
  'press' => const [
    Highlight(Msg('Public newsroom', 'Salle de presse publique'), 'Public newsroom'),
    Highlight(Msg('Bilingual releases', 'Communiqués bilingues'), 'Bilingual releases'),
    Highlight(
      Msg('Pitches from your mail', 'Propositions de votre courriel'),
      'Pitches handed to your own mail',
    ),
    Highlight(Msg('Coverage tracking', 'Suivi de la couverture'), 'Coverage log and feeds'),
    Highlight(Msg('Period reports', 'Rapports de période'), 'Period reports and review roles'),
    Highlight(Msg('Your own domain', 'Votre propre domaine'), 'Newsroom on your own domain'),
  ],
  'ops' => const [
    Highlight(
      Msg('Governance records', 'Registres de gouvernance'),
      'Minutes, resolutions and registers',
    ),
    Highlight(Msg('Ownership tree', 'Arbre de détention'), 'Entity registry and ownership tree'),
    Highlight(Msg('Filings due', 'Dépôts à venir'), 'Filings coming due, marked when filed'),
    Highlight(Msg('Pipeline', 'Suivi des relations'), 'Relationships and work records'),
    Highlight(Msg('Workflows', 'Flux'), 'Workflow runs and approvals'),
    Highlight(
      Msg('Consultant access', 'Accès consultant'),
      'Consultant roles with granted modules',
    ),
  ],
  'sentinel' => const [
    Highlight(
      Msg('Passive checks', 'Vérifications passives'),
      'Passive DNS, certificate and header checks',
    ),
    Highlight(
      Msg('Findings and triage', 'Constats et triage'),
      'Findings, triage and review queue',
    ),
    Highlight(
      Msg('Threat intel', 'Renseignements sur les menaces'),
      'Threat intel tied to your findings',
    ),
    Highlight(Msg('Port scans', 'Balayage de ports'), 'Port scans on proven addresses'),
    Highlight(Msg('Matched advisories', 'Avis correspondants'), 'Matched advisories'),
    Highlight(
      Msg('Compliance ledger', 'Registre de conformité'),
      'Compliance ledger, attestations and exports',
    ),
  ],
  'wellness' => const [
    Highlight(Msg('Daily check-in', 'Bilan quotidien'), 'Check-ins, habits and journal'),
    Highlight(Msg('Practices and pauses', 'Pratiques et pauses'), 'Exercises, pauses and paths'),
    Highlight(Msg('Moderated community', 'Communauté modérée'), 'Moderated community'),
    Highlight(Msg('9-8-8 always there', '9-8-8 toujours là'), 'Crisis check and the 9-8-8 card'),
    Highlight(Msg('Deep knowledge', 'Connaissances approfondies'), 'Deep knowledge'),
    Highlight(
      Msg('Encrypted backup', 'Sauvegarde chiffrée'),
      'Encrypted backup across your devices',
    ),
  ],
  'invest' => const [
    Highlight(Msg('Investment Charter', 'Charte de placement'), 'Investment Charter and goals'),
    Highlight(Msg('Check-ups', 'Bilans'), 'Check-ups against your reasons'),
    Highlight(
      Msg('Business checks', 'Vérifications d’entreprise'),
      'Business checks: deal-breakers and early warnings',
    ),
    Highlight(
      Msg('Money check-in', 'Bilan d’argent'),
      'A money check-in, with amounts hidden on hard days',
    ),
    Highlight(Msg('Daily headlines', 'Manchettes du jour'), 'Full daily headlines'),
    Highlight(Msg('Alerts', 'Alertes'), 'Active alerts'),
  ],
  'economie' => const [
    Highlight(Msg('Daily budget', 'Budget quotidien'), 'Daily budget estimate and one next action'),
    Highlight(Msg('Dated plans', 'Plans datés'), 'Dated forecasts and plan-ahead scenarios'),
    Highlight(
      Msg('Goals and debts', 'Objectifs et dettes'),
      'Savings, debts and contribution tracking',
    ),
    Highlight(
      Msg('On-device receipts', 'Reçus sur l’appareil'),
      'Spending notes and simple receipts read on your device first',
    ),
    Highlight(Msg('Coach server turns', 'Échanges serveur avec Coach'), 'Coach server turns'),
    Highlight(
      Msg('Encrypted backup', 'Sauvegarde chiffrée'),
      'Managed encrypted backup across your devices',
    ),
  ],
  'intelligence' => const [
    Highlight(
      Msg('On-device chat', 'Clavardage sur l’appareil'),
      'Text chat on your device or your own model',
    ),
    Highlight(
      Msg('Photo understanding', 'Compréhension des photos'),
      'Photo understanding on your device first',
    ),
    Highlight(
      Msg('Documents as context', 'Documents en contexte'),
      'Documents and notes searched for context',
    ),
    Highlight(Msg('Voice', 'Voix'), 'Voice input and spoken replies'),
    Highlight(Msg('Server turns', 'Échanges serveur'), 'Intelligence server turns'),
    Highlight(Msg('Sync', 'Synchronisation'), 'Sync across your devices'),
  ],
  'library' => const [
    Highlight(Msg('Any file', 'Tout fichier'), 'Documents, books, photos, audio and video'),
    Highlight(
      Msg('Search inside files', 'Recherche dans les fichiers'),
      'Search, including the words inside files',
    ),
    Highlight(Msg('Encrypted sync', 'Synchronisation chiffrée'), 'End-to-end encrypted sync'),
    Highlight(
      Msg('Unlimited on your device', 'Illimité sur votre appareil'),
      'Items on your device or own storage',
    ),
    Highlight(Msg('Recently deleted', 'Supprimés récemment'), 'A way back after deletion'),
    Highlight(
      Msg('Nothing deleted if you go over', 'Rien de supprimé au-delà'),
      'Over the limit: uploads pause, nothing deleted',
    ),
  ],
  'careers' => const [
    Highlight(Msg('Job board', 'Offres d’emploi'), 'The public job board, with search and filters'),
    Highlight(
      Msg('Applying and tracking', 'Candidatures et suivi'),
      'Applying and application tracking',
    ),
    Highlight(
      Msg('Résumé read on your device', 'CV lu sur votre appareil'),
      'Résumé read on your device',
    ),
    Highlight(
      Msg('AI tools', 'Outils IA'),
      'Tailor a résumé, draft a cover letter, score a match and prepare for an interview',
    ),
    Highlight(
      Msg('Job-search agent', 'Agent de recherche d’emploi'),
      'Prepared packages you send or skip',
    ),
    Highlight(
      Msg('Applies for you, if you say so', 'Postule pour vous, si vous le voulez'),
      'Approve each one, or let it apply for you',
    ),
  ],
  _ => const [],
}; // [FR self-authored]
