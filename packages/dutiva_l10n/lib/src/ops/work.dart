part of '../../ops.dart';

/// Tasks (`tasks`).
abstract final class OpsTasks {
  static const title = Msg('Tasks', 'Tâches'); // [FR self-authored]
  static const newOne = Msg('New task', 'Nouvelle tâche'); // [FR self-authored]
  static const empty = Msg('No tasks yet.', 'Aucune tâche pour l’instant.'); // [FR self-authored]
  static const mine = Msg('Mine', 'Les miennes'); // [FR self-authored]
  static const name = Msg('What to do', 'À faire'); // [FR self-authored]
  static const assignee = Msg('Who does it', 'Qui s’en charge'); // [FR self-authored]
  static const due = Msg('Due', 'Échéance'); // [FR self-authored]
  static const dueOn = Msg('Due {day}', 'Échéance le {day}'); // [FR self-authored]
  static const late = Msg('Late', 'En retard'); // [FR self-authored]
  static const priority = Msg('Priority', 'Priorité'); // [FR self-authored]
  static const priorities = {
    'low': Msg('Low', 'Basse'), // [FR self-authored]
    'normal': Msg('Normal', 'Normale'), // [FR self-authored]
    'high': Msg('High', 'Haute'), // [FR self-authored]
    'urgent': Msg('Urgent', 'Urgente'), // [FR self-authored]
  };
  static const status = Msg('Status', 'Statut'); // [FR self-authored]
  static const statuses = {
    'open': Msg('Open', 'Ouverte'), // [FR self-authored]
    'in_progress': Msg('In progress', 'En cours'), // [FR self-authored]
    'blocked': Msg('Blocked', 'Bloquée'), // [FR self-authored]
    'done': Msg('Done', 'Terminée'), // [FR self-authored]
    'cancelled': Msg('Cancelled', 'Annulée'), // [FR self-authored]
  };
  static const moveTo = Msg('Move it to', 'La passer à'); // [FR self-authored]
  static const finalNote = Msg(
    'Done and cancelled are final.',
    'Terminée et annulée sont définitives.',
  ); // [FR self-authored]
  static const previewNote = Msg(
    'This task is a preview from plan activation. It becomes editable once activation is accepted.',
    'Cette tâche est un aperçu de l’activation du plan. Elle devient modifiable une fois l’activation acceptée.',
  ); // [FR self-authored]
  static const repeats = Msg('Repeats every', 'Se répète tous les'); // [FR self-authored]
  static const repeatsNote = Msg(
    'Leave blank for a one-time task. The next one is created when this one is done or cancelled.',
    'Laissez vide pour une tâche unique. La suivante est créée quand celle-ci est terminée ou annulée.',
  ); // [FR self-authored]
  static const unit = Msg('Unit', 'Unité'); // [FR self-authored]
  static const units = {
    'day': Msg('Days', 'Jours'), // [FR self-authored]
    'week': Msg('Weeks', 'Semaines'), // [FR self-authored]
    'month': Msg('Months', 'Mois'), // [FR self-authored]
    'year': Msg('Years', 'Années'), // [FR self-authored]
  };

  /// The same units inside a sentence ("every 2 weeks").
  static const unitWords = {
    'day': Msg('days', 'jours'), // [FR self-authored]
    'week': Msg('weeks', 'semaines'), // [FR self-authored]
    'month': Msg('months', 'mois'), // [FR self-authored]
    'year': Msg('years', 'ans'), // [FR self-authored]
  };
  static const until = Msg('Repeats until', 'Se répète jusqu’au'); // [FR self-authored]
  static const source = Msg(
    'Created from: {what}',
    'Créée à partir de : {what}',
  ); // [FR self-authored]
  static const sources = {
    'plan_step': Msg('a plan step', 'une étape de plan'), // [FR self-authored]
    'workflow_run': Msg('a workflow run', 'une exécution de flux'), // [FR self-authored]
    'filing': Msg('a filing', 'une déclaration'), // [FR self-authored]
  };
}

/// Plans (`plans`) and their ordered steps (`plan_steps`).
abstract final class OpsPlans {
  static const title = Msg('Plans', 'Plans'); // [FR self-authored]
  static const newOne = Msg('New plan', 'Nouveau plan'); // [FR self-authored]
  static const empty = Msg('No plans yet.', 'Aucun plan pour l’instant.'); // [FR self-authored]
  static const name = Msg('What it is', 'Objet'); // [FR self-authored]
  static const status = Msg('Status', 'Statut'); // [FR self-authored]
  static const statuses = {
    'draft': Msg('Draft', 'Brouillon'), // [FR self-authored]
    'proposed': Msg('Proposed', 'Proposé'), // [FR self-authored]
    'active': Msg('Active', 'Actif'), // [FR self-authored]
    'completed': Msg('Completed', 'Terminé'), // [FR self-authored]
    'archived': Msg('Archived', 'Archivé'), // [FR self-authored]
  };
  static const steps = Msg('Steps', 'Étapes'); // [FR self-authored]
  static const noSteps = Msg('No steps yet.', 'Aucune étape pour l’instant.'); // [FR self-authored]
  static const saveFirst = Msg(
    'Save the plan, then add its steps.',
    'Enregistrez le plan, puis ajoutez ses étapes.',
  ); // [FR self-authored]
  static const newStep = Msg('New step', 'Nouvelle étape'); // [FR self-authored]
  static const step = Msg('Step', 'Étape'); // [FR self-authored]
  static const stepTitle = Msg('What to do', 'À faire'); // [FR self-authored]
  static const offset = Msg('Days after the start', 'Jours après le début'); // [FR self-authored]
  static const offsetLine = Msg('Day {n}', 'Jour {n}'); // [FR self-authored]
  static const defaultAssignee = Msg('Who does it', 'Qui s’en charge'); // [FR self-authored]
  static const moveUp = Msg('Move up', 'Monter'); // [FR self-authored]
  static const moveDown = Msg('Move down', 'Descendre'); // [FR self-authored]
  static const activate = Msg('Activate', 'Activer'); // [FR self-authored]
  static const activateAsk = Msg(
    'Start the plan on which day?',
    'Commencer le plan quel jour?',
  ); // [FR self-authored]
  static const activateBody = Msg(
    // [FR self-authored]
    'Each step becomes a task, due the set number of days after the start. Changing the plan later doesn’t change those tasks.',
    'Chaque étape devient une tâche, due le nombre de jours prévu après le début. Modifier le plan par la suite ne change pas ces tâches.',
  );
  static const activated = Msg(
    'Activated: {n} tasks made.',
    'Activé : {n} tâches créées.',
  ); // [FR self-authored]
  static const activatedOne = Msg(
    'Activated: 1 task made.',
    'Activé : 1 tâche créée.',
  ); // [FR self-authored]
  static const activatedOn = Msg('Activated {day}', 'Activé le {day}'); // [FR self-authored]
}

/// Workflows (`workflows`) and their runs, as the server wrote them.
abstract final class OpsWorkflows {
  static const title = Msg('Workflows', 'Flux de travail'); // [FR self-authored]
  static const newOne = Msg('New workflow', 'Nouveau flux de travail'); // [FR self-authored]
  static const empty = Msg(
    'No workflows yet.',
    'Aucun flux de travail pour l’instant.',
  ); // [FR self-authored]
  static const name = Msg('What it is', 'Objet'); // [FR self-authored]
  static const steps = Msg('Steps, one per line', 'Étapes, une par ligne'); // [FR self-authored]
  static const active = Msg(
    'It runs on its schedule',
    'Il s’exécute selon son horaire',
  ); // [FR self-authored]
  static const inactive = Msg('Paused', 'En pause'); // [FR self-authored]
  static const byHand = Msg('By hand only', 'À la main seulement'); // [FR self-authored]
  static const every = Msg('Every {n} {unit}', 'Tous les {n} {unit}'); // [FR self-authored]
  static const runs = Msg('Runs', 'Exécutions'); // [FR self-authored]
  static const noRuns = Msg(
    'No runs yet.',
    'Aucune exécution pour l’instant.',
  ); // [FR self-authored]
  static const runsNote = Msg(
    'The server records runs; they show here.',
    'Le serveur consigne les exécutions; elles s’affichent ici.',
  ); // [FR self-authored]
  static const runStatuses = {
    'running': Msg('Running', 'En cours'), // [FR self-authored]
    'done': Msg('Done', 'Terminée'), // [FR self-authored]
    'failed': Msg('Failed', 'Échouée'), // [FR self-authored]
  };
  static const start = Msg('Start it now', 'Le lancer maintenant'); // [FR self-authored]
  static const startNote = Msg(
    // [FR self-authored]
    'Each step becomes an open task now. This needs a connection.',
    'Chaque étape devient une tâche ouverte dès maintenant. Il faut une connexion.',
  );
  static const aboutKind = Msg(
    'About a kind of record',
    'À propos d’un type de dossier',
  ); // [FR self-authored]
  static const about = Msg('About', 'À propos de'); // [FR self-authored]
  static const started = Msg(
    'Started: its tasks are in Work.',
    'Lancé : ses tâches sont dans Travail.',
  ); // [FR self-authored]
  static const runAbout = Msg('About {title}', 'À propos de {title}'); // [FR self-authored]
}

/// Approvals (`approvals`): the one path for the whole app.
abstract final class OpsApprovals {
  static const title = Msg('Approvals', 'Approbations'); // [FR self-authored]
  static const empty = Msg(
    'No approvals requested yet.',
    'Aucune approbation demandée pour l’instant.',
  ); // [FR self-authored]
  static const ask = Msg('Ask for approval', 'Demander une approbation'); // [FR self-authored]
  static const askNote = Msg(
    'A note for the person deciding',
    'Un mot pour la personne qui décide',
  ); // [FR self-authored]
  static const asked = Msg('Approval asked for.', 'Approbation demandée.'); // [FR self-authored]
  static const subject = Msg('About', 'Objet'); // [FR self-authored]
  static const requestedBy = Msg('Asked by {who}', 'Demandée par {who}'); // [FR self-authored]
  static const decidedBy = Msg(
    'Decided by {who}, {when}',
    'Décidée par {who}, le {when}',
  ); // [FR self-authored]
  static const note = Msg('Note', 'Note'); // [FR self-authored]
  static const decisionNote = Msg(
    'A note with your decision',
    'Un mot avec votre décision',
  ); // [FR self-authored]
  static const approve = Msg('Approve', 'Approuver'); // [FR self-authored]
  static const reject = Msg('Reject', 'Refuser'); // [FR self-authored]
  static const decided = Msg('Decided.', 'Décision prise.'); // [FR self-authored]
  static const statuses = {
    'pending': Msg('Waiting', 'En attente'), // [FR self-authored]
    'approved': Msg('Approved', 'Approuvée'), // [FR self-authored]
    'rejected': Msg('Rejected', 'Refusée'), // [FR self-authored]
  };
  static const gone = Msg(
    'The record it’s about isn’t on this device.',
    'Le dossier visé n’est pas sur cet appareil.',
  ); // [FR self-authored]
}
