part of '../../ops.dart';

/// Helm's suggestions (ADR-0034): what Helm prepares from the
/// organization's records on the device, in Ops's words. A task moved is
/// the member's own and can be taken back; an approval is only pointed
/// at, never decided. The levels, the suggestions card and the log are the
/// shared `AgentText`; `{assistant}` is Helm. [FR self-authored]
abstract final class OpsAgent {
  // `ops.move_due`: the member's task {title}, past due {from}, to {to}.
  static const moveDue = Msg(
    'Move “{title}” from {from} to {to}? It’s yours and past due.',
    'Reporter « {title} » du {from} au {to}? Cette tâche est à vous et son échéance est passée.',
  );
  static const moveDueDone = Msg('Moved “{title}” to {to}', '« {title} » reporté au {to}');

  // `ops.decide_approval`: the approval on {what} has waited since {date}.
  static const decideApproval = Msg(
    'An approval on “{what}” has waited for a decision since {date}. Open it?',
    'Une approbation sur « {what} » attend une décision depuis le {date}. L’ouvrir?',
  );
  static const decideApprovalDone = Msg(
    'Opened the approval on “{what}”',
    'Approbation sur « {what} » ouverte',
  );

  // The organization's ceiling (admins): how far every member's Helm
  // may go, kind by kind, on the organization's screen.
  static const orgTitle = Msg('How far Helm may go here', 'Jusqu’où Helm peut aller ici');
  static const orgNote = Msg(
    'For everyone in this organization. Each person still chooses their own level, and the stricter of the two applies.',
    'Pour tout le monde dans cette organisation. Chaque personne choisit toujours son propre niveau, et le plus strict des deux s’applique.',
  );
  static const capEach = Msg('As each person chooses', 'Selon le choix de chaque personne');

  /// Under the settings: what Helm looks at.
  static const what = Msg(
    'Helm looks at your own tasks that are past due and approvals that have waited a week for a manager, on this device. You can take back a moved task; for an approval, Helm only points you to it, and you decide. Every suggestion waits for you.',
    'Helm regarde vos propres tâches dont l’échéance est passée et les approbations qui attendent un gestionnaire depuis une semaine, sur cet appareil. Le report d’une tâche peut être annulé. Une approbation est seulement signalée : c’est vous qui décidez. Chaque suggestion attend votre accord.',
  );
}
