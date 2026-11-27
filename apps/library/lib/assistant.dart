// Library's help with tidying (ADR-0034): the first-use question, the
// suggestions on the shelf, the settings section and the log. Every rule
// is the core's (`agent.rs`): the levels, the ceilings, what is proposed,
// what may run without asking, and what can be undone. The app only asks
// and words what the core returns.

import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'core_port.dart';
import 'ui.dart';
import 'workspace.dart';

/// Fills `{assistant}` with Library's name, then the rest.
String agentWords(BuildContext context, Msg m, [Map<String, String> more = const {}]) =>
    context.tf(m, {'assistant': context.t(LibraryAgent.assistant), ...more});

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

/// What became of a decided proposal.
Msg stateWords(AgentProposal p) => switch (p.state) {
  'done' => p.decidedBy == 'rule' ? AgentText.byRule : AgentText.byYou,
  'declined' => AgentText.stateDeclined,
  'expired' => AgentText.stateExpired,
  'withdrawn' => AgentText.stateWithdrawn,
  'undone' => AgentText.stateUndone,
  _ => AgentText.stateFailed,
};

/// The first-use question (decision 9): asked once, the three levels worded
/// alike, none marked as the one to pick.
class AgentQuestion extends StatelessWidget {
  const AgentQuestion({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget choice(String level, Msg title, Msg body) => Padding(
      padding: const EdgeInsets.only(top: Space.sm),
      child: OutlinedButton(
        key: ValueKey('agent-choose-$level'),
        style: OutlinedButton.styleFrom(
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsets.all(Space.md),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.panel)),
        ),
        onPressed: () {
          Feel.commit();
          workspace.setAgentLevel(level);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.t(title), style: text.titleSmall),
            const SizedBox(height: Space.xs),
            Quiet(agentWords(context, body)),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.md),
      child: Container(
        key: const ValueKey('agent-question'),
        decoration: card(context),
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(agentWords(context, AgentText.question), style: text.titleMedium),
            ),
            const SizedBox(height: Space.xs),
            Quiet(context.t(AgentText.questionBody)),
            choice('off', AgentText.off, AgentText.offBody),
            choice('suggest', AgentText.suggest, AgentText.suggestBody),
            choice('prepare', AgentText.prepare, AgentText.prepareBody),
          ],
        ),
      ),
    );
  }
}

/// What waits for the person, on the shelf: each suggestion with Do it and
/// No, thanks. Nothing changes until one is pressed.
class AgentSuggestions extends StatelessWidget {
  const AgentSuggestions({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    final t = DutivaTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.md),
      child: Container(
        key: const ValueKey('agent-suggestions'),
        decoration: card(context),
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(LucideIcons.sparkles, size: 20, color: t.navy),
                const SizedBox(width: Space.sm),
                Semantics(
                  header: true,
                  child: Text(
                    context.t(AgentText.suggestions),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            for (final p in w.proposals) ...[
              const SizedBox(height: Space.md),
              Text(proposalWords(context, p), key: ValueKey('proposal-${p.id}')),
              const SizedBox(height: Space.sm),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: Space.sm,
                children: [
                  TextButton(
                    key: ValueKey('decline-${p.id}'),
                    onPressed: () async {
                      Feel.selection();
                      await w.decline(p.id);
                      if (context.mounted) say(context, context.t(AgentText.declined));
                    },
                    child: Text(context.t(AgentText.decline)),
                  ),
                  FilledButton.tonal(
                    key: ValueKey('approve-${p.id}'),
                    onPressed: () async {
                      Feel.commit();
                      final done = await w.approve(p.id);
                      if (!context.mounted) return;
                      if (done.state != 'done') {
                        say(context, context.t(stateWords(done)));
                      }
                    },
                    child: Text(context.t(AgentText.approve)),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The settings section: the level, tidying without asking, pause, Look
/// now and the log.
class AgentSettingsSection extends StatelessWidget {
  const AgentSettingsSection({super.key, required this.workspace});
  final Workspace workspace;

  @override
  Widget build(BuildContext context) {
    final w = workspace;
    final s = w.agent;
    if (s == null) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final level = s.level;
    final acts = s.act.contains('organize');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.lg, Space.xl, Space.lg, Space.sm),
          child: Semantics(
            header: true,
            child: Text(agentWords(context, AgentText.heading), style: text.titleMedium),
          ),
        ),
        RadioGroup<String>(
          groupValue: s.chosen ? level : null,
          onChanged: (v) {
            if (v == null) return;
            Feel.selection();
            w.setAgentLevel(v);
          },
          child: Column(
            children: [
              for (final (value, title, body) in [
                ('off', AgentText.off, AgentText.offBody),
                ('suggest', AgentText.suggest, AgentText.suggestBody),
                ('prepare', AgentText.prepare, AgentText.prepareBody),
              ])
                RadioListTile<String>.adaptive(
                  key: ValueKey('agent-level-$value'),
                  value: value,
                  title: Text(context.t(title)),
                  subtitle: Text(agentWords(context, body)),
                ),
            ],
          ),
        ),
        if (level != 'off') ...[
          SwitchListTile.adaptive(
            key: const ValueKey('agent-act'),
            secondary: const Icon(LucideIcons.wandSparkles),
            title: Text(context.t(AgentText.act)),
            subtitle: Text(
              [
                context.t(LibraryAgent.actWhat),
                agentWords(
                  context,
                  level == 'prepare' ? AgentText.actBody : AgentText.actNeedsPrepare,
                ),
              ].join('\n'),
            ),
            value: acts && level == 'prepare',
            onChanged: level == 'prepare'
                ? (v) {
                    Feel.selection();
                    w.setAgentAct(v);
                  }
                : null,
          ),
          SwitchListTile.adaptive(
            key: const ValueKey('agent-pause'),
            secondary: const Icon(LucideIcons.pause),
            title: Text(agentWords(context, AgentText.pause)),
            subtitle: Text(context.t(AgentText.pauseBody)),
            value: s.paused,
            onChanged: (v) {
              Feel.selection();
              w.setAgentPaused(v);
            },
          ),
          ListTile(
            key: const ValueKey('agent-look'),
            leading: const Icon(LucideIcons.search),
            title: Text(context.t(AgentText.lookNow)),
            onTap: () async {
              Feel.selection();
              final run = await w.agentAsk();
              if (!context.mounted) return;
              final n = w.proposals.length;
              say(
                context,
                n == 0 && run.proposed == 0
                    ? context.t(AgentText.lookedNone)
                    : context.tf(n == 1 ? AgentText.lookedOne : AgentText.lookedMany, {'n': '$n'}),
              );
            },
          ),
        ],
        ListTile(
          key: const ValueKey('agent-log'),
          leading: const Icon(LucideIcons.history),
          title: Text(agentWords(context, AgentText.log)),
          trailing: const Icon(LucideIcons.chevronRight),
          onTap: () =>
              Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => AgentLogScreen(workspace: w))),
        ),
      ],
    );
  }
}

/// What Library did (decision 5): every decided suggestion, newest first,
/// with Undo while the change can still be taken back.
class AgentLogScreen extends StatefulWidget {
  const AgentLogScreen({super.key, required this.workspace});
  final Workspace workspace;

  @override
  State<AgentLogScreen> createState() => _AgentLogScreenState();
}

class _AgentLogScreenState extends State<AgentLogScreen> {
  late Future<List<AgentProposal>> _log = widget.workspace.agentLog();

  Future<void> _undo(AgentProposal p) async {
    Feel.commit();
    try {
      await widget.workspace.undo(p.id);
      if (mounted) say(context, context.t(AgentText.undone));
    } on Failure catch (f) {
      if (!mounted) return;
      say(context, context.t(f.code == 'cannot_undo' ? AgentText.cannotUndo : failureWords(f)));
    }
    final next = widget.workspace.agentLog();
    setState(() {
      _log = next;
    });
  }

  @override
  Widget build(BuildContext context) => LibraryScreen(
    title: agentWords(context, AgentText.log),
    children: [
      FutureBuilder<List<AgentProposal>>(
        future: _log,
        builder: (context, snap) {
          final log = snap.data;
          if (log == null) return const SizedBox.shrink();
          if (log.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(Space.lg),
              child: Quiet(context.t(AgentText.logEmpty), center: true),
            );
          }
          return Column(
            children: [
              for (final p in log)
                ListTile(
                  key: ValueKey('log-${p.id}'),
                  title: Text(
                    proposalWords(context, p, done: p.state == 'done' || p.state == 'undone'),
                  ),
                  subtitle: Text(context.t(stateWords(p))),
                  trailing: p.undoable
                      ? TextButton(
                          key: ValueKey('undo-${p.id}'),
                          onPressed: () => _undo(p),
                          child: Text(context.t(AgentText.undo)),
                        )
                      : null,
                ),
            ],
          );
        },
      ),
    ],
  );
}
