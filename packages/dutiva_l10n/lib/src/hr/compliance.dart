part of '../../hr.dart';

/// Tasks, policies, compliance and notifications (ADR-0020). All
/// [FR self-authored] unless marked ported. The HR fact sheet governs:
/// "compliance-oriented", never "compliant"; a score is a working signal,
/// never a certification.
abstract final class HrCompliance {
  static const tasks = Msg('Tasks', 'Tâches');
  static const tasksTitle = Msg('What to do next', 'Ce qu’il reste à faire');
  static const tasksEmpty = Msg(
    'No tasks yet. Tasks you add, and the ones your policies and documents make, show up here.',
    'Aucune tâche pour l’instant. Les tâches que vous ajoutez, et celles que créent vos politiques et documents, paraissent ici.',
  );
  static const addTask = Msg('Add a task', 'Ajouter une tâche');
  static const taskTitle = Msg('What needs doing', 'Ce qu’il faut faire');
  static const description = Msg('Details', 'Détails');
  static const category = Msg('Category', 'Catégorie');
  static const priority = Msg('Priority', 'Priorité');
  static const due = Msg('Due', 'Échéance');
  static const markDone = Msg('Mark done', 'Marquer comme fait');
  static const reopen = Msg('Reopen', 'Rouvrir');
  static const overdue = Msg('Overdue', 'En retard');
  static const madeBy = Msg('Made by Dutiva HR', 'Créée par Dutiva RH');

  static const catGeneral = Msg('General', 'Général');
  static const catDocument = Msg('Document', 'Document');
  static const catOnboarding = Msg('Onboarding', 'Intégration');
  static const catPolicy = Msg('Policy', 'Politique');
  static const catLawUpdate = Msg('Law change', 'Changement de loi');
  static const catRenewal = Msg('Renewal', 'Renouvellement');
  static const catSignature = Msg('Signature', 'Signature');
  static const catReview = Msg('Review', 'Révision');

  static const low = Msg('Low', 'Basse');
  static const medium = Msg('Medium', 'Moyenne');
  static const high = Msg('High', 'Haute');
  static const critical = Msg('Critical', 'Critique');
  static const info = Msg('Information', 'Information');

  static const statusOpen = Msg('Open', 'Ouverte');
  static const statusInProgress = Msg('In progress', 'En cours');
  static const statusBlocked = Msg('Blocked', 'Bloquée');
  static const statusCompleted = Msg('Done', 'Faite');
  static const statusCancelled = Msg('Cancelled', 'Annulée');

  static const policiesTitle = Msg('Your policies', 'Vos politiques');
  static const policiesEmpty = Msg(
    'No policies yet. Add the ones your organization has, and mark what needs a review.',
    'Aucune politique pour l’instant. Ajoutez celles de votre organisation et indiquez celles à réviser.',
  );
  static const addPolicy = Msg('Add a policy', 'Ajouter une politique');
  static const policyName = Msg('Policy name', 'Nom de la politique');
  static const upToDate = Msg('Up to date', 'À jour');
  static const needsReview = Msg('Needs a review', 'À réviser');
  static const missing = Msg('Missing', 'Manquante');
  static const lastReviewed = Msg('Last reviewed', 'Dernière révision');

  static const complianceTitle = Msg('Where things stand', 'Où en sont les choses');
  static const score = Msg('HR compliance score', 'Score de conformité RH');
  static const scoreNone = Msg(
    'No score yet. Add policies, tasks, findings or obligations to start one.',
    'Pas encore de score. Ajoutez des politiques, des tâches, des constats ou des obligations pour en obtenir un.',
  );
  static const scoreNote = Msg(
    'A working signal from your own records, not a certification or legal advice.',
    'Un signal de travail tiré de vos propres dossiers, pas une certification ni un avis juridique.',
  );
  static const scoreCapped = Msg(
    'Held at {ceiling} while a critical finding is open.',
    'Maintenu à {ceiling} tant qu’un constat critique est ouvert.',
  );
  static const compPolicies = Msg('Policies up to date', 'Politiques à jour');
  static const compTasks = Msg('Compliance tasks done', 'Tâches de conformité faites');
  static const compFindings = Msg(
    'Findings closed, by severity',
    'Constats fermés, selon la gravité',
  );
  static const compObligations = Msg('Obligations with evidence', 'Obligations documentées');
  static const compNone = Msg('Nothing yet', 'Rien encore');
  static const history = Msg('By month', 'Par mois');

  static const findings = Msg('Findings', 'Constats');
  static const findingsEmpty = Msg('No findings.', 'Aucun constat.');
  static const addFinding = Msg('Add a finding', 'Ajouter un constat');
  static const findingTitle = Msg('What was found', 'Ce qui a été constaté');
  static const recommendation = Msg('What to do about it', 'Ce qu’il faut faire');
  static const severity = Msg('Severity', 'Gravité');
  static const fAccepted = Msg('Accepted', 'Accepté');
  static const fResolved = Msg('Resolved', 'Réglé');
  static const fDismissed = Msg('Dismissed', 'Écarté');

  static const obligations = Msg('Obligations', 'Obligations');
  static const obligationsEmpty = Msg('No obligations.', 'Aucune obligation.');
  static const addObligation = Msg('Add an obligation', 'Ajouter une obligation');
  static const obligationTitle = Msg('What’s owed', 'Ce qui est dû');
  static const area = Msg('Area', 'Domaine');
  static const recurrence = Msg('How often', 'Fréquence');
  static const owner = Msg('Who owns it', 'Responsable');
  static const evidence = Msg('Evidence', 'Preuve');
  static const oOk = Msg('Evidenced', 'Documentée');
  static const oInProgress = Msg('In progress', 'En cours');
  static const oNeedsEvidence = Msg('Needs evidence', 'Preuve à fournir');

  static const notifications = Msg('Notifications', 'Notifications');
  static const notificationsEmpty = Msg('Nothing new.', 'Rien de nouveau.');
  static const markAllRead = Msg('Mark all read', 'Tout marquer comme lu');
  static const unread = Msg('{n} unread', '{n} non lue');
  static const unreadOther = Msg('{n} unread', '{n} non lues');
  static const readNeedsNetwork = Msg(
    'Marking read needs a connection.',
    'Marquer comme lu demande une connexion.',
  );

  static const dueSoon = Msg('{n} task due this week', '{n} tâche due cette semaine');
  static const dueSoonOther = Msg('{n} tasks due this week', '{n} tâches dues cette semaine');
  static const overdueCount = Msg('{n} task overdue', '{n} tâche en retard');
  static const overdueCountOther = Msg('{n} tasks overdue', '{n} tâches en retard');
}
