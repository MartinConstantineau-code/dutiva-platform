// Library's help with tidying (ADR-0034), in Library's words. The screens
// are the shared ones (`dutiva_assistant`); every rule is the core's
// (`agent.rs`). Library has no assistant of its own, so `{assistant}` is
// the app, and only tidying (`organize`) may run without asking.

import 'package:dutiva_assistant/dutiva_assistant.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

export 'package:dutiva_assistant/dutiva_assistant.dart'
    show AgentQuestion, AgentSettingsSection, AgentSuggestions;

/// A proposal in Library's words: what it would do, or what it did.
String proposalWords(BuildContext context, AgentProposal p, {bool done = false}) {
  String arg(int i) => i < p.args.length ? p.args[i] : '';
  return switch (p.action) {
    'shelf.trash_duplicate' => context.tf(
      done ? LibraryAgent.trashDuplicateDone : LibraryAgent.trashDuplicate,
      {'copy': arg(0), 'keep': arg(1)},
    ),
    'shelf.collect_author' => context.tf(
      done ? LibraryAgent.collectAuthorDone : LibraryAgent.collectAuthor,
      {'author': arg(0), 'n': arg(1)},
    ),
    _ => context.t(LibraryCommon.failed),
  };
}

/// Library's words for the shared screens.
const libraryLook = AssistantLook(
  name: LibraryAgent.assistant,
  words: proposalWords,
  failure: failureWords,
  actKind: Workspace.agentActKind,
  actWhat: LibraryAgent.actWhat,
);

/// The shared log, in Library's pushed-screen frame.
Widget libraryLogFrame(BuildContext context, String title, Widget body) =>
    LibraryScreen(title: title, children: [body]);

/// A shared card, in the shelf's margins.
class ShelfAssistant extends StatelessWidget {
  const ShelfAssistant({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.md), child: child);
}
