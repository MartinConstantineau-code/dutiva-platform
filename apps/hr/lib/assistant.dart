// The Advisor's suggestions (ADR-0034), in HR's words. The screens are the
// shared ones (`dutiva_assistant`); every rule is the core's (`agent.rs`):
// what the Advisor looks at on the device (expiring certifications,
// policies due for review, upcoming reviews, overdue tasks), and that each
// suggestion, a task the whole team sees, waits for a person.

import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'workspace.dart';

export 'package:dutiva_assistant/dutiva_assistant.dart'
    show AgentQuestion, AgentSettingsSection, AgentSuggestions;

/// A suggestion in HR's words: what the Advisor would do, or what it did.
String hrProposalWords(BuildContext context, AgentProposal p, {bool done = false}) {
  String arg(int i) => i < p.args.length ? p.args[i] : '';
  return switch (p.action) {
    'hr.renewal_task' => context.tf(done ? HrAgent.renewalDone : HrAgent.renewal, {
      'name': arg(0),
      'who': arg(1).isEmpty ? '' : ' (${arg(1)})',
      'date': arg(2),
    }),
    'hr.policy_task' => context.tf(
      done
          ? HrAgent.policyDone
          : switch (arg(1)) {
              'needs_review' => HrAgent.policyNeedsReview,
              'missing' => HrAgent.policyMissing,
              _ when arg(2).isEmpty => HrAgent.policyNever,
              _ => HrAgent.policyOverdue,
            },
      {'name': arg(0), 'date': arg(2)},
    ),
    'hr.review_task' => context.tf(done ? HrAgent.reviewDone : HrAgent.review, {
      'who': arg(0),
      'date': arg(1),
    }),
    'hr.move_due' => context.tf(done ? HrAgent.moveDueDone : HrAgent.moveDue, {
      'title': arg(0),
      'from': arg(1),
      'to': arg(2),
    }),
    'hr.onboarding' => context.tf(done ? HrAgent.onboardingDone : HrAgent.onboarding, {
      'name': arg(0),
      'date': arg(1),
      'n': arg(2),
    }),
    'hr.task' => context.tf(HrAgent.taskStep, {'title': arg(0), 'date': arg(1)}),
    'hr.advisor_plan' => context.tf(done ? HrAgent.advisorPlanDone : HrAgent.advisorPlan, {
      'n': p.args.firstOrNull ?? '',
    }),
    'hr.advisor_action' => context.tf(done ? HrAgent.advisorActionDone : HrAgent.advisorAction, {
      'summary': p.args.firstOrNull ?? '',
    }),
    _ => context.t(HrAccess.ruleGeneric),
  };
}

Msg _hrFailure(Object e) => e is Failure ? ruleMessage(e) : HrAccess.ruleGeneric;

/// HR's words for the shared screens. Nothing the Advisor prepares may run
/// without asking, so there is no switch for it.
const hrLook = AssistantLook(name: HrCommon.advisor, words: hrProposalWords, failure: _hrFailure);
