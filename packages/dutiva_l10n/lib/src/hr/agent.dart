part of '../../hr.dart';

/// The Advisor's suggestions (ADR-0034): what it prepares from the
/// organization's records on the device, in HR's words. Every one is a task
/// or a due date the whole team sees, so none runs without a person's
/// approval. The levels, the suggestions card and the log are the shared
/// `AgentText`; `{assistant}` is the Advisor. [FR self-authored]
abstract final class HrAgent {
  // `hr.renewal_task`: {name} expires {date}; {who} is the person, if any.
  static const renewal = Msg(
    'Add a task to renew {name}{who}? It expires {date}.',
    'Ajouter une tâche pour renouveler {name}{who} ? Échéance : {date}.',
  );
  static const renewalDone = Msg(
    'Added a task to renew {name}{who}',
    'A ajouté une tâche pour renouveler {name}{who}',
  );

  // `hr.policy_task`: the policy {name}, and why it is due.
  static const policyNeedsReview = Msg(
    'Add a task to review the {name} policy? It’s marked as needing review.',
    'Ajouter une tâche pour réviser la politique {name} ? Elle est marquée « à réviser ».',
  );
  static const policyMissing = Msg(
    'Add a task to write the {name} policy? It’s marked as missing.',
    'Ajouter une tâche pour rédiger la politique {name} ? Elle est marquée « manquante ».',
  );
  static const policyOverdue = Msg(
    'Add a task to review the {name} policy? It was last reviewed {date}.',
    'Ajouter une tâche pour réviser la politique {name} ? Dernière révision : {date}.',
  );
  static const policyNever = Msg(
    'Add a task to review the {name} policy? It has no review date.',
    'Ajouter une tâche pour réviser la politique {name} ? Elle n’a aucune date de révision.',
  );
  static const policyDone = Msg(
    'Added a task to review the {name} policy',
    'A ajouté une tâche pour réviser la politique {name}',
  );

  // `hr.review_task`: {who}'s next review is {date}.
  static const review = Msg(
    'Add a task for {who}’s performance review? It’s due {date}.',
    'Ajouter une tâche pour l’évaluation du rendement de {who} ? Prévue le {date}.',
  );
  static const reviewDone = Msg(
    'Added a task for {who}’s performance review',
    'A ajouté une tâche pour l’évaluation du rendement de {who}',
  );

  // `hr.move_due`: the task {title} was due {from}; the new date is {to}.
  static const moveDue = Msg(
    'Move “{title}” to {to}? It was due {from}.',
    'Reporter « {title} » au {to} ? L’échéance était le {from}.',
  );
  static const moveDueDone = Msg(
    'Moved “{title}” from {from} to {to}',
    'A reporté « {title} » du {from} au {to}',
  );

  // `hr.advisor_action`: a change the Advisor proposed in a conversation,
  // {summary} in its own words, waiting here too.
  static const advisorAction = Msg(
    'From a conversation with the Advisor: {summary}',
    'D’une conversation avec le Conseiller : {summary}',
  );
  static const advisorActionDone = Msg(
    'Done, from a conversation with the Advisor: {summary}',
    'Fait, d’une conversation avec le Conseiller : {summary}',
  );

  // `hr.advisor_plan`: one answer's {n} allowed writes, approved once;
  // each step is `hr.advisor_action`, its {summary} in the Advisor's words.
  static const advisorPlan = Msg(
    'From a conversation with the Advisor: run these {n} changes together?',
    'D’une conversation avec le Conseiller : faire ces {n} changements ensemble ?',
  );
  static const advisorPlanDone = Msg(
    'Ran {n} changes from a conversation with the Advisor',
    'A fait {n} changements d’une conversation avec le Conseiller',
  );

  // `hr.onboarding`: {name} starts {date}; {n} tasks, approved together,
  // each a `hr.task` step: {title}, due {date}.
  static const onboarding = Msg(
    'Set up {name}’s first weeks? They start {date}. {n} tasks your team will see:',
    'Préparer les premières semaines de {name} ? Cette personne commence le {date}. {n} tâches que votre équipe verra :',
  );
  static const onboardingDone = Msg(
    'Set up {name}’s first weeks ({n} tasks)',
    'A préparé les premières semaines de {name} ({n} tâches)',
  );
  static const taskStep = Msg('{title}, due {date}', '{title}, pour le {date}');

  // The organization's ceiling (admins): how far every member's Advisor
  // may go, kind by kind, on the organization's screen.
  static const orgTitle = Msg(
    'How far the Advisor may go here',
    'Jusqu’où le Conseiller peut aller ici',
  );
  static const orgNote = Msg(
    'For everyone in this organization. Each person still chooses their own level, and the lower of the two holds.',
    'Pour tout le monde dans cette organisation. Chaque personne choisit toujours son propre niveau, et le plus bas des deux s’applique.',
  );
  static const capEach = Msg('As each person chooses', 'Selon le choix de chaque personne');

  /// Under the settings: what the Advisor looks at, and that every
  /// suggestion waits.
  static const what = Msg(
    'The Advisor looks at expiring certifications, policies due for review, upcoming performance reviews and overdue tasks, on this device. Every suggestion is a task your team will see, so each one waits for you.',
    'Le Conseiller regarde les certifications qui expirent, les politiques à réviser, les évaluations du rendement à venir et les tâches en retard, sur cet appareil. Chaque suggestion est une tâche que votre équipe verra : chacune attend votre accord.',
  );
}
