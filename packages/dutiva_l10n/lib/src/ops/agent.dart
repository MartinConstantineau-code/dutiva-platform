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
    'Reporter « {title} » du {from} au {to} ? Cette tâche est à vous et son échéance est passée.',
  );
  static const moveDueDone = Msg('Moved “{title}” to {to}', 'A reporté « {title} » au {to}');

  // `ops.decide_approval`: the approval on {what} has waited since {date}.
  static const decideApproval = Msg(
    'An approval on “{what}” has waited for a decision since {date}. Open it?',
    'Une approbation sur « {what} » attend une décision depuis le {date}. L’ouvrir ?',
  );
  static const decideApprovalDone = Msg(
    'Opened the approval on “{what}”',
    'A ouvert l’approbation sur « {what} »',
  );

  /// Under the settings: what Helm looks at.
  static const what = Msg(
    'Helm looks at your own tasks that are past due and approvals that have waited a week for a manager, on this device. A moved task can be taken back; an approval is only pointed at, and you decide it. Every suggestion waits for you.',
    'Helm regarde vos propres tâches dont l’échéance est passée et les approbations qui attendent un gestionnaire depuis une semaine, sur cet appareil. Le report d’une tâche peut être annulé. Une approbation est seulement signalée : c’est vous qui décidez. Chaque suggestion attend votre accord.',
  );
}
