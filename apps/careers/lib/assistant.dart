// Claire's suggestions (ADR-0034), in Careers' words. The screens are the
// shared ones (`dutiva_assistant`); every rule is the core's (`agent.rs`,
// `careers_more.rs`): each package the job-search agent prepared that
// waits for the candidate is one suggestion, sent by their tap, skipped
// when they say no; the log also notes their consent to applications sent
// in their name, given and withdrawn.

import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';

export 'package:dutiva_assistant/dutiva_assistant.dart'
    show AgentQuestion, AgentSettingsSection, AgentSuggestions;

/// A suggestion in Careers' words: what Claire would send, or what it did.
String careersProposalWords(BuildContext context, AgentProposal p, {bool done = false}) {
  String arg(int i) => i < p.args.length ? p.args[i] : '';
  return switch (p.action) {
    'careers.send_package' => context.tf(
      done
          ? CareersAssistant.sendPackageDone
          : arg(2).isEmpty
          ? CareersAssistant.sendPackage
          : CareersAssistant.sendPackageScored,
      {'title': arg(0), 'company': arg(1), 'score': arg(2)},
    ),
    'careers.auto_submit_consented' => context.tf(CareersAssistant.consented, {'cap': arg(0)}),
    'careers.auto_submit_withdrawn' => context.t(CareersAssistant.withdrawn),
    _ => context.t(CareersCommon.failed),
  };
}

Msg _careersFailure(Object e) => e is Failure ? failureWords(e) : CareersCommon.failed;

/// Careers' words for the shared screens. Sending never runs alone, so
/// there is no switch for it.
const careersLook = AssistantLook(
  name: CareersClaire.name,
  words: careersProposalWords,
  failure: _careersFailure,
);
