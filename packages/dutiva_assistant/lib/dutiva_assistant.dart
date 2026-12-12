// How much an assistant may do (ADR-0034), drawn the same in every app:
// the first-use question, the suggestions, the settings section and the
// log. Every rule is the core's (`agent.rs`): the levels, the ceilings,
// what is proposed, what may run without asking, and what can be undone.
// An app only gives its workspace (`AssistantHost`) and its words
// (`AssistantLook`).

export 'ceiling.dart';
export 'conversation.dart';

import 'package:dutiva_bridge/dutiva_bridge.dart'
    show AgentProposal, AgentRun, AgentSettings, AgentStep, Failure;
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// What an app's workspace offers the screens: the person's choices, what
/// waits for them, and the calls. Each call reads the core again after.
abstract interface class AssistantHost {
  /// The person's choices; null until read.
  AgentSettings? get agent;

  /// What waits for the person, oldest first.
  List<AgentProposal> get proposals;

  Future<void> setAgentLevel(String level);
  Future<void> setAgentPaused(bool paused);

  /// Lets [AssistantLook.actKind] run without asking.
  Future<void> setAgentAct(bool on);

  /// "Look now": suggestions only, never acting on its own.
  Future<AgentRun> agentAsk();
  Future<AgentProposal> approve(String id);
  Future<void> decline(String id);

  /// "Later": out of sight for a few days, then back.
  Future<void> later(String id);

  /// "Fewer like this": declines it and stops its kind on this device.
  Future<void> mute(String id);

  /// Suggests a kind (an action) again.
  Future<void> unmute(String action);

  /// The weekly look's day, 1 (Monday) to 7, or none.
  Future<void> setWeekly(int? day);
  Future<AgentProposal> undo(String id);

  /// What became of each decided suggestion, newest first.
  Future<List<AgentProposal>> agentLog();
}

/// An app's words for its assistant.
class AssistantLook {
  const AssistantLook({
    required this.name,
    required this.words,
    required this.failure,
    this.questionBody,
    this.actKind,
    this.actWhat,
    this.onDone,
  });

  /// The assistant's name (`{assistant}`), or the app's where it has none.
  final Msg name;

  /// A proposal in the app's words: what it would do, or, [done], what it
  /// did.
  final String Function(BuildContext context, AgentProposal p, {bool done}) words;

  /// A failure in the app's words.
  final Msg Function(Object error) failure;

  /// Where this app keeps the choice, when its settings live under another
  /// name; null uses the shared words.
  final Msg? questionBody;

  /// The one kind the settings switch lets run without asking; null where
  /// nothing this assistant does may (every proposal waits for a person).
  final String? actKind;

  /// What that switch covers, in a line.
  final Msg? actWhat;

  /// After a suggestion the person approved is done: where the app goes
  /// next (a reminder opens what it is about). Nothing when null.
  final void Function(BuildContext context, AgentProposal done)? onDone;

  /// Fills `{assistant}`, then the rest.
  String fill(BuildContext context, Msg m, [Map<String, String> more = const {}]) =>
      context.tf(m, {'assistant': context.t(name), ...more});
}

/// What became of a decided proposal.
Msg agentStateWords(AgentProposal p) => switch (p.state) {
  'done' => p.decidedBy == 'rule' ? AgentText.byRule : AgentText.byYou,
  'declined' => AgentText.stateDeclined,
  'expired' => AgentText.stateExpired,
  'withdrawn' => AgentText.stateWithdrawn,
  'undone' => AgentText.stateUndone,
  _ => AgentText.stateFailed,
};

void _say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// The colours: the shared tokens where the app's theme carries them, the
/// theme's own scheme otherwise (Wellness has its own palette).
({Color panel, Color line, Color text2, Color accent}) _colors(BuildContext context) {
  final t = Theme.of(context).extension<DutivaTokens>();
  if (t != null) return (panel: t.panel, line: t.line, text2: t.text2, accent: t.navy);
  final s = Theme.of(context).colorScheme;
  return (
    panel: s.surfaceContainerLow,
    line: s.outlineVariant,
    text2: s.onSurfaceVariant,
    accent: s.primary,
  );
}

BoxDecoration _card(BuildContext context) {
  final c = _colors(context);
  return BoxDecoration(
    color: c.panel,
    borderRadius: BorderRadius.circular(Radii.panel),
    border: Border.all(color: c.line),
  );
}

Widget _quiet(BuildContext context, String text, {bool center = false}) => Text(
  text,
  textAlign: center ? TextAlign.center : null,
  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: _colors(context).text2),
);

/// How many days "Later" sets a suggestion aside (the core's `LATER_DAYS`).
const agentLaterDays = 3;

/// A kind asked for fewer of, as the suggestion it was said on.
AgentProposal _mutedAsProposal(AgentStep m) => AgentProposal(
  id: m.action,
  kind: '',
  action: m.action,
  subject: const [],
  args: m.args,
  sources: const [],
  state: 'declined',
  createdAt: '',
  expiresAt: '',
  undoable: false,
  origin: 'look',
  steps: const [],
);

/// A grouped suggestion's [step], as a suggestion of its own, for the
/// app's words.
AgentProposal agentStepAsProposal(AgentProposal p, AgentStep step) => AgentProposal(
  id: p.id,
  kind: p.kind,
  action: step.action,
  subject: p.subject,
  args: step.args,
  sources: p.sources,
  state: p.state,
  decidedBy: p.decidedBy,
  error: p.error,
  createdAt: p.createdAt,
  expiresAt: p.expiresAt,
  decidedAt: p.decidedAt,
  undoable: p.undoable,
  origin: p.origin,
  laterUntil: p.laterUntil,
  steps: const [],
);

String _today() {
  final d = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

String _day(String at) => at.length >= 10 ? at.substring(0, 10) : at;

/// "Why this?": how the suggestion was made, from what, why it waits, and
/// when it goes away. All from the suggestion itself.
Future<void> _why(BuildContext context, AssistantHost host, AssistantLook look, AgentProposal p) {
  HapticFeedback.selectionClick();
  final lines = [
    look.fill(context, switch (p.origin) {
      'asked' => AgentText.whyAsked,
      'weekly' => AgentText.whyWeekly,
      'chat' => AgentText.whyChat,
      _ => AgentText.whyLook,
    }),
    if (p.sources.isNotEmpty)
      context.tf(p.sources.length == 1 ? AgentText.whyFromOne : AgentText.whyFromMany, {
        'date': _day(p.createdAt),
        'n': '${p.sources.length}',
      }),
    if (p.steps.isNotEmpty) context.tf(AgentText.whySteps, {'n': '${p.steps.length}'}),
    context.t(AgentText.whyKinds[p.kind] ?? AgentText.whyWaits),
    context.tf(AgentText.whyExpires, {'date': _day(p.expiresAt)}),
  ];
  return showModalBottomSheet<void>(
    context: context,
    sheetAnimationStyle: motionStyle(context),
    showDragHandle: true,
    // Larger type, a small screen: it scrolls rather than cuts off.
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        key: ValueKey('why-sheet-${p.id}'),
        padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(c.t(AgentText.why), style: Theme.of(c).textTheme.titleMedium),
            ),
            const SizedBox(height: Space.sm),
            Text(look.words(c, p)),
            for (final l in lines) ...[const SizedBox(height: Space.sm), _quiet(c, l)],
            const SizedBox(height: Space.md),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: ValueKey('mute-${p.id}'),
                onPressed: () async {
                  HapticFeedback.selectionClick();
                  Navigator.of(c).pop();
                  try {
                    await host.mute(p.id);
                    if (context.mounted) _say(context, context.t(AgentText.muted));
                  } on Object catch (e) {
                    if (context.mounted) _say(context, context.t(look.failure(e)));
                  }
                },
                child: Text(c.t(AgentText.mute)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The first-use question (decision 9): asked once, the three levels worded
/// alike, none marked as the one to pick.
class AgentQuestion extends StatefulWidget {
  const AgentQuestion({super.key, required this.host, required this.look});
  final AssistantHost host;
  final AssistantLook look;

  @override
  State<AgentQuestion> createState() => _AgentQuestionState();
}

class _AgentQuestionState extends State<AgentQuestion> {
  bool _busy = false;

  Future<void> _choose(String level) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.host.setAgentLevel(level);
    } on Object catch (e) {
      if (mounted) _say(context, context.t(widget.look.failure(e)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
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
        onPressed: _busy
            ? null
            : () {
                HapticFeedback.mediumImpact();
                _choose(level);
              },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.t(title), style: text.titleSmall),
            const SizedBox(height: Space.xs),
            _quiet(context, look.fill(context, body)),
          ],
        ),
      ),
    );
    return Container(
      key: const ValueKey('agent-question'),
      decoration: _card(context),
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(look.fill(context, AgentText.question), style: text.titleMedium),
          ),
          const SizedBox(height: Space.xs),
          _quiet(
            context,
            look.questionBody == null
                ? context.t(AgentText.questionBody)
                : look.fill(context, look.questionBody!),
          ),
          choice('off', AgentText.off, AgentText.offBody),
          choice('suggest', AgentText.suggest, AgentText.suggestBody),
          choice('prepare', AgentText.prepare, AgentText.prepareBody),
        ],
      ),
    );
  }
}

/// What waits for the person: each suggestion with Do it and No, thanks.
/// Nothing changes until one is pressed.
class AgentSuggestions extends StatefulWidget {
  const AgentSuggestions({super.key, required this.host, required this.look});
  final AssistantHost host;
  final AssistantLook look;

  @override
  State<AgentSuggestions> createState() => _AgentSuggestionsState();
}

class _AgentSuggestionsState extends State<AgentSuggestions> {
  final _pending = <String>{};

  bool _busyFor(String id) => _pending.any((key) => key.endsWith(':$id'));

  Future<void> _run(String action, String id, Future<void> Function() run) async {
    final key = '$action:$id';
    if (!_pending.add(key)) return;
    setState(() {});
    try {
      await run();
    } on Object catch (e) {
      if (mounted) _say(context, context.t(widget.look.failure(e)));
    } finally {
      _pending.remove(key);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    final look = widget.look;
    final accent = _colors(context).accent;
    return Container(
      key: const ValueKey('agent-suggestions'),
      decoration: _card(context),
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.sparkles, size: 20, color: accent),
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
          if (host.agent case final s?
              when s.weeklyLast != null &&
                  s.weeklyLast == _today() &&
                  host.proposals.any((p) => p.origin == 'weekly')) ...[
            const SizedBox(height: Space.xs),
            _quiet(context, context.tf(AgentText.weeklyToday, {'n': '${s.weeklyFound}'})),
          ],
          for (final p in host.proposals) ...[
            const SizedBox(height: Space.md),
            Text(look.words(context, p), key: ValueKey('proposal-${p.id}')),
            // A grouped suggestion: each step, done together.
            for (final (i, step) in p.steps.indexed)
              Padding(
                key: ValueKey('step-${p.id}-$i'),
                padding: const EdgeInsetsDirectional.only(start: Space.md, top: Space.xs),
                child: _quiet(context, '• ${look.words(context, agentStepAsProposal(p, step))}'),
              ),
            const SizedBox(height: Space.sm),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: Space.sm,
              children: [
                TextButton(
                  key: ValueKey('why-${p.id}'),
                  onPressed: () => _why(context, host, look, p),
                  child: Text(context.t(AgentText.why)),
                ),
                TextButton(
                  key: ValueKey('later-${p.id}'),
                  onPressed: _busyFor(p.id)
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          _run('later', p.id, () async {
                            await host.later(p.id);
                            if (mounted) {
                              _say(
                                this.context,
                                this.context.tf(AgentText.laterSaid, {'n': '$agentLaterDays'}),
                              );
                            }
                          });
                        },
                  child: Text(context.t(AgentText.later)),
                ),
                TextButton(
                  key: ValueKey('decline-${p.id}'),
                  onPressed: _busyFor(p.id)
                      ? null
                      : () {
                          HapticFeedback.selectionClick();
                          _run('decline', p.id, () async {
                            await host.decline(p.id);
                            if (mounted) {
                              _say(this.context, look.fill(this.context, AgentText.declined));
                            }
                          });
                        },
                  child: Text(context.t(AgentText.decline)),
                ),
                FilledButton.tonal(
                  key: ValueKey('approve-${p.id}'),
                  onPressed: _busyFor(p.id)
                      ? null
                      : () {
                          HapticFeedback.mediumImpact();
                          _run('approve', p.id, () async {
                            final done = await host.approve(p.id);
                            if (!mounted) return;
                            if (done.state != 'done') {
                              _say(this.context, this.context.t(agentStateWords(done)));
                            } else {
                              look.onDone?.call(this.context, done);
                            }
                          });
                        },
                  child: Text(context.t(AgentText.approve)),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// The settings section: the level, doing it without asking (where the
/// assistant has a kind that may), pause, Look now and the log.
class AgentSettingsSection extends StatefulWidget {
  const AgentSettingsSection({
    super.key,
    required this.host,
    required this.look,
    this.logScreen,
    this.heading = true,
    this.about,
  });
  final AssistantHost host;
  final AssistantLook look;

  /// Whether the section draws its own heading (false inside an app's
  /// titled card).
  final bool heading;

  /// A line on what this assistant looks at, under the levels.
  final Msg? about;

  /// How the app frames a pushed screen; a plain one where null.
  final Widget Function(BuildContext context, String title, Widget body)? logScreen;

  @override
  State<AgentSettingsSection> createState() => _AgentSettingsSectionState();
}

class _AgentSettingsSectionState extends State<AgentSettingsSection> {
  final _pending = <String>{};

  Future<void> _run(String key, Future<void> Function() run) async {
    if (!_pending.add(key)) return;
    setState(() {});
    try {
      await run();
    } on Object catch (e) {
      if (mounted) _say(context, context.t(widget.look.failure(e)));
    } finally {
      _pending.remove(key);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    final look = widget.look;
    final logScreen = widget.logScreen;
    final heading = widget.heading;
    final about = widget.about;
    final s = host.agent;
    if (s == null) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final level = s.level;
    final kind = look.actKind;
    // A kind the organization keeps from acting: the switch stays shown,
    // off and still, with the reason.
    final orgStops = kind != null && s.orgCaps.any((c) => c.kind == kind && c.level != 'act');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (heading)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.lg, Space.xl, Space.lg, Space.sm),
            child: Semantics(
              header: true,
              child: Text(look.fill(context, AgentText.heading), style: text.titleMedium),
            ),
          ),
        if (about != null)
          Padding(
            padding: EdgeInsets.fromLTRB(
              heading ? Space.lg : 0,
              0,
              heading ? Space.lg : 0,
              Space.sm,
            ),
            child: _quiet(context, context.t(about)),
          ),
        // The same line in every app: one assistant, each app its own.
        Padding(
          key: const ValueKey('agent-one-dutiva'),
          padding: EdgeInsets.fromLTRB(heading ? Space.lg : 0, 0, heading ? Space.lg : 0, Space.sm),
          child: _quiet(context, look.fill(context, AgentText.oneDutiva)),
        ),
        // The organization's ceiling, where it lowers anything: said once,
        // plainly, under what this assistant looks at.
        if (s.orgCaps.isNotEmpty)
          Padding(
            key: const ValueKey('agent-org-caps'),
            padding: EdgeInsets.fromLTRB(
              heading ? Space.lg : 0,
              0,
              heading ? Space.lg : 0,
              Space.sm,
            ),
            child: _quiet(
              context,
              look.fill(context, AgentText.orgLimits, {
                'limits': [for (final c in s.orgCaps) context.t(AgentText.cap(c.kind, c.level))]
                    .join(context.isFrench ? ' ; ' : '; '),
              }),
            ),
          ),
        // The level in force is always marked; before a choice, said so.
        if (!s.chosen)
          Padding(
            key: const ValueKey('agent-not-chosen'),
            padding: EdgeInsets.fromLTRB(
              heading ? Space.lg : 0,
              0,
              heading ? Space.lg : 0,
              Space.sm,
            ),
            child: _quiet(context, look.fill(context, AgentText.notChosen)),
          ),
        RadioGroup<String>(
          groupValue: level,
          onChanged: (v) {
            if (v == null || _pending.isNotEmpty) return;
            HapticFeedback.selectionClick();
            _run('level', () => host.setAgentLevel(v));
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
                  subtitle: Text(look.fill(context, body)),
                ),
            ],
          ),
        ),
        if (level != 'off') ...[
          if (kind != null)
            SwitchListTile.adaptive(
              key: const ValueKey('agent-act'),
              secondary: const Icon(LucideIcons.wandSparkles),
              title: Text(context.t(AgentText.act)),
              subtitle: Text(
                [
                  if (look.actWhat != null) context.t(look.actWhat!),
                  if (orgStops)
                    context.t(AgentText.orgActLimited)
                  else
                    look.fill(
                      context,
                      level == 'prepare' ? AgentText.actBody : AgentText.actNeedsPrepare,
                    ),
                ].join('\n'),
              ),
              value: s.act.contains(kind) && level == 'prepare' && !orgStops,
              onChanged: level == 'prepare' && !orgStops && !_pending.contains('act')
                  ? (v) {
                      HapticFeedback.selectionClick();
                      _run('act', () => host.setAgentAct(v));
                    }
                  : null,
            ),
          SwitchListTile.adaptive(
            key: const ValueKey('agent-pause'),
            secondary: const Icon(LucideIcons.pause),
            title: Text(look.fill(context, AgentText.pause)),
            subtitle: Text(context.t(AgentText.pauseBody)),
            value: s.paused,
            onChanged: _pending.contains('pause')
                ? null
                : (v) {
                    HapticFeedback.selectionClick();
                    _run('pause', () => host.setAgentPaused(v));
                  },
          ),
          ListTile(
            key: const ValueKey('agent-look'),
            leading: const Icon(LucideIcons.search),
            title: Text(context.t(AgentText.lookNow)),
            enabled: !_pending.contains('look'),
            trailing: _pending.contains('look') ? const CircularProgressIndicator.adaptive() : null,
            onTap: _pending.contains('look')
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    _run('look', () async {
                      final run = await host.agentAsk();
                      if (!mounted) return;
                      final n = host.proposals.length;
                      _say(
                        this.context,
                        n == 0 && run.proposed == 0
                            ? this.context.t(AgentText.lookedNone)
                            : this.context.tf(n == 1 ? AgentText.lookedOne : AgentText.lookedMany, {
                                'n': '$n',
                              }),
                      );
                    });
                  },
          ),
        ],
        if (level != 'off')
          ListTile(
            key: const ValueKey('agent-weekly'),
            leading: const Icon(LucideIcons.calendarClock),
            title: Text(context.t(AgentText.weekly)),
            subtitle: Text(
              [
                look.fill(context, AgentText.weeklyBody),
                if (s.weeklyLast case final last?)
                  context.tf(AgentText.weeklyLast, {'date': last, 'n': '${s.weeklyFound}'}),
              ].join('\n'),
            ),
            trailing: DropdownButton<int>(
              key: const ValueKey('agent-weekly-day'),
              value: s.weeklyDay ?? 0,
              underline: const SizedBox.shrink(),
              items: [
                DropdownMenuItem(value: 0, child: Text(context.t(AgentText.weeklyOff))),
                for (var d = 1; d <= 7; d++)
                  DropdownMenuItem(value: d, child: Text(context.t(AgentText.days[d - 1]))),
              ],
              onChanged: _pending.contains('weekly')
                  ? null
                  : (d) {
                      HapticFeedback.selectionClick();
                      _run('weekly', () => host.setWeekly(d == null || d == 0 ? null : d));
                    },
            ),
          ),
        if (s.muted.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(
              heading ? Space.lg : Space.md,
              Space.md,
              heading ? Space.lg : Space.md,
              0,
            ),
            child: Text(context.t(AgentText.mutedTitle), style: text.titleSmall),
          ),
          for (final m in s.muted)
            ListTile(
              key: ValueKey('muted-${m.action}'),
              title: Text(look.words(context, _mutedAsProposal(m))),
              trailing: TextButton(
                key: ValueKey('unmute-${m.action}'),
                onPressed: _pending.contains('unmute-${m.action}')
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        _run('unmute-${m.action}', () => host.unmute(m.action));
                      },
                child: Text(context.t(AgentText.unmute)),
              ),
            ),
        ],
        ListTile(
          key: const ValueKey('agent-log'),
          leading: const Icon(LucideIcons.history),
          title: Text(look.fill(context, AgentText.log)),
          trailing: const Icon(LucideIcons.chevronRight),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => AgentLogScreen(host: host, look: look, frame: logScreen),
            ),
          ),
        ),
      ],
    );
  }
}

/// What the assistant did (decision 5): every decided suggestion, newest
/// first, with Undo while the change can still be taken back.
class AgentLogScreen extends StatefulWidget {
  const AgentLogScreen({super.key, required this.host, required this.look, this.frame});
  final AssistantHost host;
  final AssistantLook look;
  final Widget Function(BuildContext context, String title, Widget body)? frame;

  @override
  State<AgentLogScreen> createState() => _AgentLogScreenState();
}

class _AgentLogScreenState extends State<AgentLogScreen> {
  late Future<List<AgentProposal>> _log = widget.host.agentLog();
  final _undoing = <String>{};

  void _refresh() {
    final next = widget.host.agentLog();
    setState(() {
      _log = next;
    });
  }

  Future<void> _undo(AgentProposal p) async {
    if (!_undoing.add(p.id)) return;
    setState(() {});
    HapticFeedback.mediumImpact();
    try {
      await widget.host.undo(p.id);
      if (mounted) _say(context, context.t(AgentText.undone));
    } on Failure catch (f) {
      if (!mounted) return;
      _say(
        context,
        context.t(f.code == 'cannot_undo' ? AgentText.cannotUndo : widget.look.failure(f)),
      );
    } on Object catch (e) {
      if (mounted) _say(context, context.t(widget.look.failure(e)));
    }
    _undoing.remove(p.id);
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final body = FutureBuilder<List<AgentProposal>>(
      future: _log,
      builder: (context, snap) {
        if (snap.hasError) {
          final error = snap.error;
          return Padding(
            padding: const EdgeInsets.all(Space.lg),
            child: Column(
              children: [
                _quiet(
                  context,
                  error == null ? context.t(AgentText.stateFailed) : context.t(look.failure(error)),
                  center: true,
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
                  onPressed: _refresh,
                  icon: const Icon(LucideIcons.rotateCw),
                ),
              ],
            ),
          );
        }
        final log = snap.data;
        if (log == null) {
          return const Padding(
            padding: EdgeInsets.all(Space.xxl),
            child: Center(child: CircularProgressIndicator.adaptive()),
          );
        }
        if (log.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(Space.lg),
            child: _quiet(context, context.t(AgentText.logEmpty), center: true),
          );
        }
        return Column(
          children: [
            for (final p in log)
              ListTile(
                key: ValueKey('log-${p.id}'),
                title: Text(look.words(context, p, done: p.state == 'done' || p.state == 'undone')),
                subtitle: Text(context.t(agentStateWords(p))),
                trailing: p.undoable
                    ? TextButton(
                        key: ValueKey('undo-${p.id}'),
                        onPressed: _undoing.contains(p.id) ? null : () => _undo(p),
                        child: Text(context.t(AgentText.undo)),
                      )
                    : null,
              ),
          ],
        );
      },
    );
    final title = look.fill(context, AgentText.log);
    final frame = widget.frame;
    if (frame != null) return frame(context, title, body);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: readingColumn),
            child: ListView(padding: const EdgeInsets.all(Space.lg), children: [body]),
          ),
        ),
      ),
    );
  }
}
