// Helm's suggestions on the device (ADR-0034), in Ops's words. The screens
// are the shared ones (`dutiva_assistant`); every rule is the core's
// (`agent.rs`, `ops_work.rs`): what Helm looks at (the member's own tasks
// past due, approvals a manager hasn't decided in a week), that a moved
// task can be taken back, and that each suggestion waits for a person.
// The server's own Helm inbox stays where it is, on Home.

import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'work.dart';
import 'workspace.dart';

export 'package:dutiva_assistant/dutiva_assistant.dart'
    show AgentCeilingEditor, AgentQuestion, AgentSettingsSection, AgentSuggestions;

/// A suggestion in Ops's words: what Helm would do, or what it did.
String opsProposalWords(Workspace w, BuildContext context, AgentProposal p, {bool done = false}) {
  String arg(int i) => i < p.args.length ? p.args[i] : '';
  return switch (p.action) {
    'ops.move_due' => context.tf(done ? OpsAgent.moveDueDone : OpsAgent.moveDue, {
      'title': arg(0),
      'from': arg(1),
      'to': arg(2),
    }),
    'ops.decide_approval' => context.tf(
      done ? OpsAgent.decideApprovalDone : OpsAgent.decideApproval,
      {'what': _approvalWords(w, context, p), 'date': arg(1)},
    ),
    _ => context.t(OpsCommon.failed),
  };
}

String _approvalWords(Workspace w, BuildContext context, AgentProposal p) {
  final a = w.approvals.where((a) => a.id == p.subject.firstOrNull).firstOrNull;
  if (a != null) return approvalTitle(context, w, a);
  final table = p.args.firstOrNull ?? '';
  return context.t(OpsTables.names[table] ?? OpsApprovals.subject);
}

Msg _opsFailure(Object e) => e is Failure ? failureWords(e) : OpsCommon.failed;

/// Helm's words for the shared screens, over [w]. Nothing Helm prepares
/// may run without asking, so there is no switch for it; a reminder
/// approved opens the approval it is about.
AssistantLook helmLook(Workspace w) => AssistantLook(
  name: OpsHelm.name,
  words: (context, p, {done = false}) => opsProposalWords(w, context, p, done: done),
  failure: _opsFailure,
  onDone: (context, p) {
    if (p.action != 'ops.decide_approval') return;
    final a = w.approvals.where((a) => a.id == p.subject.firstOrNull).firstOrNull;
    if (a != null) open(context, ApprovalScreen(workspace: w, approval: a));
  },
);
