// What every non-HR app's plans include, in the same comparison-table shape
// as HR's pricing page. The rows are plan commitments for the early-preview
// prices (ADR-0033), grounded in each product's own pages, ADRs and wiki;
// they are not a claim that a product not yet open is open.

import '../pricing.dart';
import '../site.dart';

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

Msg _month(Object n) => n is num ? Msg('$n / month', '$n / mois') : n as Msg;
Msg _day(Object n) => n is num ? Msg('$n / day', '$n / jour') : n as Msg;

const _unlimited = Msg('Unlimited', 'Illimité');
const _weekly = Msg('Weekly', 'Hebdomadaire');
const _daily = Msg('Daily', 'Quotidienne');
const _twiceDaily = Msg('Twice daily', 'Deux fois par jour');

List<CompareGroup>? comparisonGroups(String product) => switch (product) {
  'press' => _press,
  'ops' => _ops,
  'sentinel' => _sentinel,
  'wellness' => _wellness,
  'invest' => _invest,
  'library' => _library,
  'careers' => _careers,
  _ => null,
};

String comparisonTable(Lang l, Ladder ladder, List<CompareGroup> groups) {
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
    true =>
      '<span class="yes" role="img" aria-label="${esc(const Msg('Included', 'Inclus').of(l))}"></span>',
    false =>
      '<span class="no" role="img" aria-label="${esc(const Msg('Not included', 'Non inclus').of(l))}"></span>',
    final Msg m => esc(m.of(l)),
    _ => throw StateError('plan table: a cell is a bool or a Msg'),
  };
  final body = groups
      .map((g) {
        final rows = g.rows
            .map((r) {
              if (r.cells.length != ladder.plans.length) {
                throw StateError('plan table: ${r.label.en} has the wrong number of cells');
              }
              return '<tr><th scope="row">${esc(r.label.of(l))}</th>'
                  '${r.cells.map((c) => '<td>${cell(c)}</td>').join()}</tr>';
            })
            .join('\n');
        return '<tbody><tr class="group"><th scope="rowgroup" colspan="$width">'
            '${esc(g.heading.of(l))}</th></tr>\n$rows\n</tbody>';
      })
      .join('\n');
  return '<div class="table-wrap" tabindex="0" role="region" aria-label="${esc(caption.of(l))}">'
      '<table class="compare"><caption class="sr">${esc(caption.of(l))}</caption>'
      '<thead><tr>$head</tr></thead>\n$body\n</table></div>';
}

// --------------------------------------------------------------- Press --

final _press = [
  CompareGroup(const Msg('The desk', 'Le bureau'), [
    const CompareRow(
      Msg('Campaigns and editorial calendar', 'Campagnes et calendrier éditorial'),
      _yes4,
    ),
    const CompareRow(
      Msg('Content drafting and scheduling', 'Rédaction et planification de contenu'),
      _yes4,
    ),
    const CompareRow(Msg('Bilingual releases', 'Communiqués bilingues'), _yes4),
    const CompareRow(Msg('Media outlets, contacts and lists', 'Médias, contacts et listes'), _yes4),
    const CompareRow(
      Msg('Pitches handed to your own mail', 'Propositions remises à votre propre courriel'),
      _yes4,
    ),
    const CompareRow(Msg('Press kit assets', 'Éléments du dossier de presse'), _yes4),
    const CompareRow(Msg('Interview and crisis briefs', 'Notes d’entrevue et de crise'), _yes4),
    const CompareRow(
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
    CompareRow(const Msg('Active campaigns', 'Campagnes actives'), [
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
  CompareGroup(const Msg('Signal and newsroom', 'Signal et salle de presse'), [
    const CompareRow(Msg('Public newsroom', 'Salle de presse publique'), _yes4),
    const CompareRow(
      Msg('Coverage feeds and tracked prompts', 'Fils de couverture et invites suivies'),
      _yes4,
    ),
    const CompareRow(Msg('Coverage sweep', 'Veille'), [_weekly, _daily, _daily, _twiceDaily]),
    const CompareRow(
      Msg('Period reports and review roles', 'Rapports de période et rôles de révision'),
      _growth4,
    ),
    const CompareRow(
      Msg('Newsroom on your own domain', 'Salle de presse sur votre domaine'),
      _pro4,
    ),
  ]),
  CompareGroup(const Msg('Paige and control', 'Paige et contrôle'), [
    const CompareRow(
      Msg(
        'Paige on your device or your own model',
        'Paige sur votre appareil ou votre propre modèle',
      ),
      [
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
      ],
    ),
    const CompareRow(
      Msg('Drafts and proposals you review first', 'Brouillons et propositions à réviser d’abord'),
      _yes4,
    ),
    const CompareRow(
      Msg('Export and deletion when you leave', 'Export et suppression à votre départ'),
      _yes4,
    ),
  ]),
];

// ----------------------------------------------------------------- Ops --

final _ops = [
  CompareGroup(const Msg('Records and work', 'Documents et travail'), [
    const CompareRow(
      Msg('Minutes, resolutions and registers', 'Procès-verbaux, résolutions et registres'),
      _yes4,
    ),
    const CompareRow(
      Msg('Commitments and recurring tasks', 'Engagements et tâches récurrentes'),
      _yes4,
    ),
    const CompareRow(
      Msg('Relationships and work records', 'Relations et dossiers de travail'),
      _yes4,
    ),
    const CompareRow(
      Msg('Workflow runs and approvals', 'Exécutions de flux et approbations'),
      _paid3,
    ),
    const CompareRow(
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
    const CompareRow(
      Msg(
        'Helm on your device or your own model',
        'Helm sur votre appareil ou votre propre modèle',
      ),
      [
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
      ],
    ),
    const CompareRow(
      Msg('Export and deletion when you leave', 'Export et suppression à votre départ'),
      _yes4,
    ),
  ]),
];

// ------------------------------------------------------------- Sentinel --

final _sentinel = [
  CompareGroup(const Msg('Estate and findings', 'Parc et constats'), [
    const CompareRow(Msg('Verified assets', 'Actifs vérifiés'), [
      Msg.same('3'),
      Msg.same('15'),
      Msg.same('50'),
      Msg.same('150'),
    ]),
    const CompareRow(
      Msg(
        'Passive DNS, certificate and header checks',
        'Vérifications passives des DNS, certificats et en-têtes',
      ),
      _yes4,
    ),
    const CompareRow(
      Msg('Findings, triage and review queue', 'Constats, triage et file de révision'),
      _yes4,
    ),
    const CompareRow(
      Msg(
        'Verification required before active probes',
        'Vérification requise avant les sondes actives',
      ),
      _yes4,
    ),
    const CompareRow(
      Msg(
        'Read-only checks, never remediation',
        'Vérifications en lecture seule, jamais de correction',
      ),
      _yes4,
    ),
  ]),
  CompareGroup(const Msg('Watching', 'Veille'), [
    const CompareRow(Msg('Sweep frequency', 'Fréquence du balayage'), [
      _weekly,
      _daily,
      _daily,
      _twiceDaily,
    ]),
    const CompareRow(
      Msg('Port scans on proven addresses', 'Balayage de ports sur les adresses prouvées'),
      _paid3,
    ),
    const CompareRow(Msg('Matched advisories', 'Avis de sécurité correspondants'), _paid3),
    const CompareRow(
      Msg(
        'Compliance ledger, attestations and exports',
        'Registre de conformité, attestations et exports',
      ),
      _growth4,
    ),
    const CompareRow(
      Msg('10-asset add-on on a paid plan', 'Ajout de 10 actifs sur un forfait payant'),
      _paid3,
    ),
  ]),
  CompareGroup(const Msg('Vigil and control', 'Vigil et contrôle'), [
    CompareRow(const Msg('Vigil server replies', 'Réponses serveur de Vigil'), [
      _month(25),
      _month(100),
      _month(300),
      _month(800),
    ]),
    const CompareRow(
      Msg(
        'Vigil on your device or your own model',
        'Vigil sur votre appareil ou votre propre modèle',
      ),
      [
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
      ],
    ),
    const CompareRow(
      Msg('Every probe and refusal audited', 'Chaque sonde et refus consigné'),
      _yes4,
    ),
    const CompareRow(
      Msg(
        'No security guarantee or false comfort',
        'Aucune garantie de sécurité ni faux réconfort',
      ),
      _yes4,
    ),
  ]),
];

// ------------------------------------------------------------- Wellness --

final _wellness = [
  CompareGroup(const Msg('Your private record', 'Votre dossier privé'), [
    const CompareRow(Msg('Check-ins, habits and journal', 'Bilans, habitudes et journal'), _yes2),
    const CompareRow(Msg('Exercises and reflections', 'Exercices et réflexions'), _yes2),
    const CompareRow(
      Msg('Trends and patterns, not verdicts', 'Tendances et motifs, pas de verdicts'),
      _yes2,
    ),
    const CompareRow(Msg('A private face and handle', 'Un visage privé et un pseudonyme'), _yes2),
    const CompareRow(Msg('Export and deletion', 'Export et suppression'), _yes2),
  ]),
  CompareGroup(const Msg('Community and safety', 'Communauté et sécurité'), [
    const CompareRow(Msg('Home, Talk, Story and You', 'Accueil, Parler, Histoire et Vous'), _yes2),
    const CompareRow(Msg('Moderated community', 'Communauté modérée'), _yes2),
    const CompareRow(
      Msg('Crisis check and the 9-8-8 card', 'Vérification de crise et carte 9-8-8'),
      [Msg('Never metered', 'Jamais comptée'), Msg('Never metered', 'Jamais comptée')],
    ),
  ]),
  CompareGroup(const Msg('Mira', 'Mira'), [
    const CompareRow(
      Msg(
        'Mira on your device or your own model',
        'Mira sur votre appareil ou votre propre modèle',
      ),
      [Msg('Unlimited', 'Illimité'), Msg('Unlimited', 'Illimité')],
    ),
    CompareRow(const Msg('Mira server turns', 'Échanges serveur avec Mira'), [_day(10), _day(60)]),
    const CompareRow(Msg('Deep knowledge', 'Connaissances approfondies'), [false, true]),
    const CompareRow(
      Msg('Encrypted backup across your devices', 'Sauvegarde chiffrée sur vos appareils'),
      [false, true],
    ),
  ]),
];

// --------------------------------------------------------------- Invest --

final _invest = [
  CompareGroup(const Msg('Portfolio and plan', 'Portefeuille et plan'), [
    const CompareRow(
      Msg('Unlimited holdings and accounts', 'Placements et comptes illimités'),
      _yes2,
    ),
    const CompareRow(
      Msg(
        'TFSA, RRSP, FHSA, LIRA and non-registered accounts',
        'Comptes CELI, REER, CELIAPP, RRI et non enregistrés',
      ),
      _yes2,
    ),
    const CompareRow(
      Msg('Portfolio ledger, cash and positions', 'Grand livre, liquidités et positions'),
      _yes2,
    ),
    const CompareRow(
      Msg('Investment Charter and goals', 'Charte de placement et objectifs'),
      _yes2,
    ),
    const CompareRow(Msg('Check-ups against your reasons', 'Bilans selon vos raisons'), _yes2),
    const CompareRow(
      Msg(
        'Draft orders you review; nothing executes itself',
        'Ordres provisoires à réviser; rien ne s’exécute seul',
      ),
      _yes2,
    ),
    const CompareRow(Msg('Export and deletion', 'Export et suppression'), _yes2),
  ]),
  CompareGroup(const Msg('Market context', 'Contexte du marché'), [
    const CompareRow(Msg('Watchlist', 'Liste de surveillance'), _yes2),
    const CompareRow(Msg('Full daily headlines', 'Toutes les manchettes du jour'), [false, true]),
    const CompareRow(Msg('Active alerts', 'Alertes actives'), [false, Msg.same('50')]),
  ]),
  CompareGroup(const Msg('Tally', 'Tally'), [
    const CompareRow(
      Msg(
        'Tally on your device or your own model',
        'Tally sur votre appareil ou votre propre modèle',
      ),
      [Msg('Unlimited', 'Illimité'), Msg('Unlimited', 'Illimité')],
    ),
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
  ]),
];

// -------------------------------------------------------------- Library --

final _library = [
  CompareGroup(const Msg('Your shelf', 'Votre tablette'), [
    const CompareRow(
      Msg('Documents, photos, audio and video', 'Documents, photos, audio et vidéo'),
      _yes4,
    ),
    const CompareRow(
      Msg('Open and play them in the app', 'Ouvrez-les et lisez-les dans l’application'),
      _yes4,
    ),
    const CompareRow(Msg('Search what you kept', 'Recherchez ce que vous avez gardé'), _yes4),
    const CompareRow(Msg('Offline access on the device', 'Accès hors ligne sur l’appareil'), _yes4),
    const CompareRow(
      Msg(
        'Items on your device or own storage',
        'Éléments sur votre appareil ou votre propre stockage',
      ),
      [
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
        Msg('Unlimited', 'Illimité'),
      ],
    ),
    const CompareRow(
      Msg('A way back after deletion', 'Un retour possible après suppression'),
      _yes4,
    ),
  ]),
  CompareGroup(const Msg('Synced storage', 'Stockage synchronisé'), [
    const CompareRow(
      Msg('End-to-end encrypted sync', 'Synchronisation chiffrée de bout en bout'),
      _yes4,
    ),
    const CompareRow(Msg('Synced storage', 'Stockage synchronisé'), [
      Msg.same('5 GB'),
      Msg.same('200 GB'),
      Msg.same('500 GB'),
      Msg.same('1 TB'),
    ]),
    const CompareRow(
      Msg(
        'Over the limit: uploads pause, nothing deleted',
        'Au-delà de la limite : les envois s’arrêtent, rien n’est supprimé',
      ),
      _yes4,
    ),
  ]),
];

// -------------------------------------------------------------- Careers --

final _careers = [
  CompareGroup(const Msg('Your search', 'Votre recherche'), [
    const CompareRow(Msg('Profile and résumé', 'Profil et CV'), _yes3),
    const CompareRow(Msg('Résumé read on your device', 'CV lu sur votre appareil'), _yes3),
    const CompareRow(Msg('Applying and application tracking', 'Candidatures et suivi'), _yes3),
    const CompareRow(Msg('The public job board', 'La plateforme d’emplois publique'), _yes3),
    const CompareRow(Msg('Withdraw an application', 'Retirer une candidature'), _yes3),
    const CompareRow(Msg('Export and deletion', 'Export et suppression'), _yes3),
  ]),
  CompareGroup(const Msg('Claire and the tools', 'Claire et les outils'), [
    const CompareRow(
      Msg(
        'Claire on your device or your own model',
        'Claire sur votre appareil ou votre propre modèle',
      ),
      [Msg('Unlimited', 'Illimité'), Msg('Unlimited', 'Illimité'), Msg('Unlimited', 'Illimité')],
    ),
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
  ]),
  CompareGroup(const Msg('The job-search agent', 'L’agent de recherche d’emploi'), [
    const CompareRow(
      Msg('Prepared packages you send or skip', 'Ensembles préparés à envoyer ou à laisser'),
      [false, true, true],
    ),
    const CompareRow(Msg('Jobs reviewed each night', 'Emplois passés en revue chaque nuit'), [
      false,
      Msg.same('30'),
      Msg.same('30'),
    ]),
    const CompareRow(
      Msg(
        'Your consent before anything is sent in your name',
        'Votre consentement avant tout envoi en votre nom',
      ),
      _yes3,
    ),
  ]),
];
