part of '../../hr.dart';

/// Analytics (ADR-0020). Ported from the web's `analytics.ts` unless marked
/// [FR self-authored]. A figure is a working signal from the organization's
/// own records, never a certification.
abstract final class HrStats {
  static const liveNote = Msg(
    'From your workspace records.',
    'À partir des dossiers de votre espace de travail.',
  );
  static const emptyTitle = Msg('Nothing to report yet', 'Rien à rapporter pour l’instant');
  static const emptyBody = Msg(
    'Analytics builds itself from your real workspace — add employees, cases, tasks, findings, or policies and the numbers appear here.',
    'La page Analytique se construit à partir de votre espace de travail réel — ajoutez des employés, des dossiers, des tâches, des constats ou des politiques et les chiffres apparaîtront ici.',
  );
  static const notAllowed = Msg(
    // [FR self-authored]
    'Analytics isn’t one of the areas your role opens.',
    'L’analytique ne fait pas partie des sections que votre rôle ouvre.',
  );

  static const scoreTitle = Msg('Compliance score', 'Score de conformité');
  static const scoreDelta = Msg('{delta} vs {month}', '{delta} c. {month}');
  static const scoreDeltaFlat = Msg('No change vs {month}', 'Aucun changement c. {month}');
  static const scoreEmpty = Msg('No score data yet.', 'Aucune donnée de score pour l’instant.');
  static const scoreFirstPoint = Msg(
    'Score history starts here — this month is your first data point.',
    'L’historique du score commence ici — ce mois-ci est votre premier point de données.',
  );
  static const scoreCapped = Msg(
    'Held at {ceiling} while a critical finding is open. Resolve or dismiss it to lift the limit.',
    'Maintenu à {ceiling} tant qu’un constat critique est ouvert. Réglez-le ou rejetez-le pour lever la limite.',
  );
  static const month = Msg('Month', 'Mois');

  static const attentionTitle = Msg('Needs attention', 'Attention requise');
  static const attentionSub = Msg(
    'Overdue and upcoming compliance items.',
    'Éléments de conformité en retard et à venir.',
  );
  static const overdue = Msg('Overdue', 'En retard');
  static const dueToday = Msg('Due today', 'Échéance aujourd’hui');
  static const dueTomorrow = Msg('Due tomorrow', 'Échéance demain');
  static const dueDays = Msg('Due in {n} days', 'Échéance dans {n} jours');
  static const dueDate = Msg('Due {date}', 'Échéance {date}');
  static const taskKind = Msg('Compliance task', 'Tâche de conformité');
  static const moreAttention = Msg(
    // [FR self-authored]
    'And {n} more.',
    'Et {n} de plus.',
  );
  static const attentionEmpty = Msg(
    'Nothing needs attention right now.',
    'Rien ne requiert votre attention pour le moment.',
  );

  static const headcountTitle = Msg('Headcount by jurisdiction', 'Effectif par compétence');
  static const headcountOne = Msg('1 employee total', '1 employé au total');
  static const headcountMany = Msg('{n} employees total', '{n} employés au total');
  static const headcountFootnote = Msg(
    'Federal = federally regulated roles under the Canada Labour Code.',
    'Fédéral = postes sous réglementation fédérale régis par le Code canadien du travail.',
  );
  static const headcountEmpty = Msg('No employees yet.', 'Aucun employé pour l’instant.');

  static const casesTitle = Msg('Open cases', 'Dossiers ouverts');
  static const casesOpen = Msg('Open now', 'Ouverts actuellement');
  static const casesAverage = Msg('Avg. age (days)', 'Âge moyen (jours)');
  static const casesOldest = Msg('Oldest (days)', 'Le plus ancien (jours)');
  static const dayOne = Msg('1 day', '1 jour');
  static const days = Msg('{n} days', '{n} jours');
  static const casesEmpty = Msg('No open cases.', 'Aucun dossier ouvert.');

  static const certsTitle = Msg('Certifications and expiries', 'Certifications et échéances');
  static const certsSub = Msg('Expiring within 90 days', 'Expirant d’ici 90 jours');
  static const certsEmpty = Msg(
    'Nothing expires within 90 days.',
    'Aucune expiration d’ici 90 jours.',
  );
  static const docsTitle = Msg('Document expiries', 'Expirations de documents');
  static const docsSub = Msg(
    'Work permits, visas and dated employee documents',
    'Permis de travail, visas et documents datés des employés',
  );
  static const docsEmpty = Msg(
    'No employee documents expire within 90 days.',
    'Aucun document d’employé n’expire d’ici 90 jours.',
  );
  static const noExpiries = Msg(
    // [FR self-authored]
    'None recorded yet. Add one from a person’s page, under Certifications and expiries.',
    'Aucune inscrite pour l’instant. Ajoutez-en une depuis la page d’une personne, sous Certifications et échéances.',
  );
  static const bucketExpired = Msg('Expired', 'Échéance dépassée');
  static const bucket30 = Msg('≤ 30 days', '≤ 30 jours');
  static const bucket60 = Msg('31–60 days', '31–60 jours');
  static const bucket90 = Msg('61–90 days', '61–90 jours');

  static const milestonesTitle = Msg('Service milestones due', 'Jalons de service à venir');
  static const milestonesSub = Msg('Due within 30 days', 'Échus d’ici 30 jours');
  static const endsToday = Msg('Ends today', 'Se termine aujourd’hui');
  static const dayLeft = Msg('1 day left', '1 jour restant');
  static const daysLeft = Msg('{n} days left', '{n} jours restants');
  static const noReviewTask = Msg('No review tasks yet', 'Aucune tâche d’évaluation créée');
  static const milestonesEmpty = Msg(
    'No service milestones fall in the next 30 days.',
    'Aucun jalon de service n’arrive d’ici 30 jours.',
  );
  static const noProbationDates = Msg(
    // [FR self-authored]
    'No probation end dates yet. Add one on a person’s page.',
    'Aucune date de fin de probation pour l’instant. Ajoutez-en une sur la page d’une personne.',
  );

  static const leaveTitle = Msg('Leave overview', 'Aperçu des congés');
  static const leaveSub = Msg(
    'On leave now and returning within 14 days (status only, never the reason)',
    'En congé actuellement et de retour d’ici 14 jours (statut seulement, jamais le motif)',
  );
  static const returning = Msg('Returning within 14 days', 'De retour d’ici 14 jours');
  static const onLeaveNow = Msg('On leave now', 'En congé actuellement');
  static const protectedLeave = Msg('Protected', 'Protégé');
  static const returns = Msg('Returns {date}', 'Retour le {date}');
  static const leaveEmpty = Msg(
    'No one is on leave right now.',
    'Personne n’est en congé actuellement.',
  );

  static const trendTitle = Msg('Headcount & turnover', 'Effectif et roulement');
  static const trendSub = Msg(
    'Six-month headcount and rolling turnover',
    'Effectif sur six mois et roulement glissant',
  );
  static const headcount = Msg('Headcount', 'Effectif');
  static const turnover = Msg('Turnover (rolling 12 months)', 'Roulement (12 mois glissants)');
  static const turnoverDelta = Msg('{delta} pts vs {month}', '{delta} pts c. {month}');
  static const trendFirstPoint = Msg(
    'Headcount history starts here — this month is your first data point.',
    'L’historique de l’effectif commence ici — ce mois-ci est votre premier point de données.',
  );
  static const noTurnover = Msg(
    // [FR self-authored]
    'Turnover needs a termination date on someone who left.',
    'Le roulement demande une date de départ pour une personne qui est partie.',
  );
}
