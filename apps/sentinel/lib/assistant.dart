// Vigil's suggestions (ADR-0034), in Sentinel's words. The screens are the
// shared ones (`dutiva_assistant`); every rule is the core's (`agent.rs`,
// `sentinel_book.rs`): what Vigil looks at on the device (risk acceptances
// and attestations about to lapse, findings untouched for a week, the
// review queue), that acknowledging a finding or accepting a risk again is
// suggested only when asked, and that each suggestion waits for a person.

import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';

export 'package:dutiva_assistant/dutiva_assistant.dart'
    show AgentCeilingEditor, AgentQuestion, AgentSettingsSection, AgentSuggestions;

/// A suggestion in Sentinel's words: what Vigil would do, or what it did.
String sentinelProposalWords(BuildContext context, AgentProposal p, {bool done = false}) {
  String arg(int i) => i < p.args.length ? p.args[i] : '';
  String title() => inLang(context, arg(0), arg(1));
  return switch (p.action) {
    'sentinel.renew_risk' => context.tf(
      done ? SentinelAgent.renewRiskDone : SentinelAgent.renewRisk,
      {'title': title(), 'date': arg(2)},
    ),
    'sentinel.renew_attestation' => context.tf(
      done ? SentinelAgent.renewAttestationDone : SentinelAgent.renewAttestation,
      {
        'claim': context.t(SentinelStanding.claims[arg(0)] ?? Msg(arg(0), arg(0))),
        'what': arg(1),
        'date': arg(2),
      },
    ),
    'sentinel.acknowledge' => context.tf(
      done ? SentinelAgent.acknowledgeDone : SentinelAgent.acknowledge,
      {
        'title': title(),
        'severity': context.t(SentinelFindings.severities[arg(2)] ?? Msg(arg(2), arg(2))),
        'days': arg(3),
      },
    ),
    'sentinel.server_suggestion' => context.tf(
      done ? SentinelAgent.serverDone : SentinelAgent.server,
      {'title': title()},
    ),
    _ => context.t(SentinelCommon.failed),
  };
}

Msg _sentinelFailure(Object e) => e is Failure ? failureWords(e) : SentinelCommon.failed;

/// Sentinel's words for the shared screens. Nothing Vigil prepares may run
/// without asking, so there is no switch for it.
const sentinelLook = AssistantLook(
  name: SentinelVigil.name,
  words: sentinelProposalWords,
  failure: _sentinelFailure,
);
