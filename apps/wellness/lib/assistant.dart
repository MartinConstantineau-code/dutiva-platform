// Mira's suggestions (ADR-0034), in Wellness's words. The screens are the
// shared ones (`dutiva_assistant`); every rule is the core's (`agent.rs`,
// `journal.rs`): what Mira offers from the member's week on the device
// (the Sunday letter, a low-battery version of a habit, a gentler time for
// the reminder), each finished by the member, nothing ever sent.

import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_bridge/wellness.dart' show AgentProposal, AgentRun, AgentSettings, Failure;
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';

import 'failures.dart';
import 'habits_card.dart' show editHabitSmallVersion;
import 'reminders_card.dart';
import 'vault.dart';

export 'package:dutiva_assistant/dutiva_assistant.dart'
    show AgentQuestion, AgentSettingsSection, AgentSuggestions;

/// The vault, as the shared screens reach it (a memory's `decline` is
/// already the vault's own, so Mira's live under other names there).
class MiraHost implements AssistantHost {
  const MiraHost(this.vault);
  final Vault vault;

  @override
  AgentSettings? get agent => vault.agent;
  @override
  List<AgentProposal> get proposals => vault.proposals;
  @override
  Future<void> setAgentLevel(String level) => vault.setAgentLevel(level);
  @override
  Future<void> setAgentPaused(bool paused) => vault.setAgentPaused(paused);

  /// Mira's offers are each finished by the member, so nothing runs alone
  /// and the switch is never shown.
  @override
  Future<void> setAgentAct(bool on) async {}
  @override
  Future<AgentRun> agentAsk() => vault.agentAsk();
  @override
  Future<AgentProposal> approve(String id) => vault.agentApprove(id);
  @override
  Future<void> decline(String id) => vault.agentDecline(id);
  @override
  Future<void> later(String id) => vault.agentLater(id);
  @override
  Future<void> mute(String id) => vault.agentMute(id);
  @override
  Future<void> unmute(String action) => vault.agentUnmute(action);
  @override
  Future<void> setWeekly(int? day) => vault.agentSetWeekly(day);
  @override
  Future<AgentProposal> undo(String id) => vault.agentUndo(id);
  @override
  Future<List<AgentProposal>> agentLog() => vault.agentLog();
}

/// A suggestion in Wellness's words: what Mira offers, or what she did.
String wellnessProposalWords(BuildContext context, AgentProposal p, {bool done = false}) {
  String arg(int i) => i < p.args.length ? p.args[i] : '';
  return switch (p.action) {
    'wellness.letter' => context.t(done ? WellnessAgent.letterDone : WellnessAgent.letter),
    'wellness.small_version' => context.tf(
      done ? WellnessAgent.smallVersionDone : WellnessAgent.smallVersion,
      {'name': arg(0)},
    ),
    'wellness.move_reminder' => context.tf(
      done ? WellnessAgent.moveReminderDone : WellnessAgent.moveReminder,
      {'time': arg(0)},
    ),
    'chat.keep_memory' => context.tf(
      done ? WellnessAgent.keepMemoryDone : WellnessAgent.keepMemory,
      {'value': arg(0)},
    ),
    _ => '',
  };
}

/// Wellness's words for the shared screens, and where an approved offer
/// opens: the letter written, the habit's low-battery version, the
/// reminders.
AssistantLook wellnessLook(Vault vault) => AssistantLook(
  name: WellnessCommon.mira,
  words: wellnessProposalWords,
  failure: (e) => e is Failure ? failureMessage(e) : WellnessCommon.mira,
  onDone: (context, p) {
    switch (p.action) {
      case 'wellness.letter':
        vault.loadLetter(context.isFrench ? 'fr' : 'en', on: true);
      case 'wellness.small_version':
        final id = p.subject.isEmpty ? '' : p.subject.first;
        final h = vault.habits.where((h) => h.id == id).firstOrNull;
        if (h != null) editHabitSmallVersion(context, vault, h);
      case 'wellness.move_reminder':
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (c) => Scaffold(
              appBar: AppBar(title: Text(c.t(WellnessAgent.moveReminderDone))),
              body: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [RemindersCard(core: vault.core, nativePush: vault.nativePush)],
                ),
              ),
            ),
          ),
        );
    }
  },
);
