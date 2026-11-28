// Paige's suggestions on the device (ADR-0034), in Press's words. The
// screens are the shared ones (`dutiva_assistant`); every rule is the
// core's (`agent.rs`, `press_desk.rs`): what Paige looks at (follow-ups
// planned, campaigns past their end and still open, the review queue),
// that nothing is sent or published, and that each suggestion waits for a
// person.

import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'media.dart';
import 'ui.dart';
import 'workspace.dart';

export 'package:dutiva_assistant/dutiva_assistant.dart'
    show AgentCeilingEditor, AgentQuestion, AgentSettingsSection, AgentSuggestions;

/// A suggestion in Press's words: what Paige would do, or what it did.
String pressProposalWords(BuildContext context, AgentProposal p, {bool done = false}) {
  String arg(int i) => i < p.args.length ? p.args[i] : '';
  String inLang() => context.isFrench && arg(1).isNotEmpty ? arg(1) : arg(0);
  String day(String s) => s.length >= 10 ? s.substring(0, 10) : s;
  return switch (p.action) {
    'press.follow_up' => context.tf(done ? PressAgent.followUpDone : PressAgent.followUp, {
      'subject': inLang(),
      'date': day(arg(2)),
    }),
    'press.follow_ups' => context.tf(done ? PressAgent.followUpsDone : PressAgent.followUps, {
      'campaign': arg(0),
      'n': arg(1),
    }),
    'press.close_campaign' => context.tf(
      done ? PressAgent.closeCampaignDone : PressAgent.closeCampaign,
      {'name': arg(0), 'date': day(arg(1))},
    ),
    'press.server_suggestion' => context.tf(done ? PressAgent.serverDone : PressAgent.server, {
      'title': inLang(),
    }),
    _ => context.t(PressCommon.failed),
  };
}

Msg _pressFailure(Object e) => e is Failure ? failureWords(e) : PressCommon.failed;

/// Paige's words for the shared screens, over [w]. The review queue's
/// memories (`organize`) may be kept without asking, with the switch; the
/// rest waits. A follow-up approved opens its pitch.
AssistantLook paigeLook(Workspace w) => AssistantLook(
  name: PressPaige.name,
  words: pressProposalWords,
  failure: _pressFailure,
  actKind: 'organize',
  actWhat: PressAgent.actWhat,
  onDone: (context, p) {
    if (p.action != 'press.follow_up') return;
    final pitch = w.pitches.where((x) => x.id == p.subject.firstOrNull).firstOrNull;
    if (pitch != null) open(context, PitchForm(workspace: w, pitch: pitch));
  },
);
