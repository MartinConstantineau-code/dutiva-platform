// Guided practices (the web's MiraTools and ExerciseFlow): short, gentle
// exercises from the server's catalogue. The member chooses one; each step
// shows on its own, with room to write where the core says it helps; the
// end offers one optional line. Leaving keeps nothing more. A run Mira
// suggested starts the same flow once the member says yes.

import 'package:dutiva_bridge/wellness.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:material_ui/material_ui.dart';

import 'adaptive.dart';
import 'failures.dart';
import 'sections.dart';
import 'strings.dart';
import 'vault.dart';

/// True while an exercise is starting or open: a second tap (or a second
/// way in) starts nothing more.
bool _starting = false;

/// Starts [e] and opens its flow, from wherever the member chose it. A
/// failure says why; a tap while one is starting does nothing.
Future<void> startExerciseFlow(BuildContext context, Vault vault, Exercise e) async {
  if (_starting) return;
  _starting = true;
  try {
    final run = await vault.core.startExercise(e.id, byMira: false);
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ExerciseFlowScreen(vault: vault, exercise: e, runId: run),
      ),
    );
  } on Failure catch (f) {
    if (context.mounted) showFailure(context, f);
  } finally {
    _starting = false;
  }
}

class PracticesScreen extends StatefulWidget {
  const PracticesScreen({super.key, required this.vault});
  final Vault vault;

  @override
  State<PracticesScreen> createState() => _PracticesScreenState();
}

class _PracticesScreenState extends State<PracticesScreen> {
  late Future<List<Exercise>> _list = widget.vault.core.exercises();

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final fr = context.isFrench;
    return Scaffold(
      appBar: AppBar(title: Text(context.t(WellnessExercise.title))),
      body: SafeArea(
        child: FutureBuilder<List<Exercise>>(
          future: _list,
          builder: (context, snap) {
            if (snap.hasError) {
              final e = snap.error;
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(context.t(e is Failure ? failureMessage(e) : WellnessCommon.loadFailed)),
                    TextButton(
                      onPressed: () => setState(() => _list = widget.vault.core.exercises()),
                      child: Text(context.t(WellnessCommon.tryAgain)),
                    ),
                  ],
                ),
              );
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator.adaptive());
            return ListView(
              padding: const EdgeInsets.all(WellnessSpace.lg),
              children: [
                Text(context.t(WellnessExercise.hint), style: TextStyle(color: t.text2)),
                const SizedBox(height: WellnessSpace.md),
                CappedList(
                  count: snap.data!.length,
                  cap: 3,
                  toggleKey: 'practices-cap',
                  row: (i) {
                    final e = snap.data![i];
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        key: ValueKey('exercise-${e.slug}'),
                        title: Text(fr ? e.titleFr : e.titleEn),
                        subtitle: Text(fr ? e.summaryFr : e.summaryEn),
                        onTap: () => startExerciseFlow(context, widget.vault, e),
                      ),
                    );
                  },
                  showAllLabel: () => cappedShowAll(context, snap.data!.length),
                  showFewerLabel: context.t(S.showFewer),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class ExerciseFlowScreen extends StatefulWidget {
  const ExerciseFlowScreen({
    super.key,
    required this.vault,
    required this.exercise,
    required this.runId,
  });
  final Vault vault;
  final Exercise exercise;
  final String runId;

  @override
  State<ExerciseFlowScreen> createState() => _ExerciseFlowScreenState();
}

class _ExerciseFlowScreenState extends State<ExerciseFlowScreen> {
  int _at = 0;
  late final List<TextEditingController> _notes;
  final _closing = TextEditingController();

  @override
  void initState() {
    super.initState();
    _notes = List.generate(widget.exercise.stepsEn.length, (_) => TextEditingController());
  }

  @override
  void dispose() {
    for (final n in _notes) {
      n.dispose();
    }
    _closing.dispose();
    super.dispose();
  }

  /// True once Done is tapped: the run finishes once, and the flow closes once.
  bool _finishing = false;

  Future<void> _finish(List<String> steps) async {
    if (_finishing) return;
    setState(() => _finishing = true);
    final answers = [
      for (var i = 0; i < steps.length; i++) ExerciseAnswer(step: steps[i], note: _notes[i].text),
    ];
    try {
      await widget.vault.core.finishExercise(widget.runId, answers, _closing.text);
    } on Failure {
      // The web lets the member go either way; what they wrote was theirs.
    }
    Feel.commit();
    if (!mounted) return;
    // Only this flow closes, and only while it is still on top.
    final route = ModalRoute.of(context);
    if (route != null && route.isCurrent) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final fr = context.isFrench;
    final e = widget.exercise;
    final steps = fr ? e.stepsFr : e.stepsEn;
    final writing = fr ? e.writingFr : e.writingEn;
    final done = _at >= steps.length;
    return Scaffold(
      appBar: AppBar(
        title: Text(fr ? e.titleFr : e.titleEn),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.t(WellnessExercise.leave)),
          ),
        ],
      ),
      body: SafeArea(
        child: ReadingColumn(
          ListView(
            padding: const EdgeInsets.all(WellnessSpace.xl),
            children: done
                ? [
                    Text(
                      context.t(WellnessExercise.complete),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: WellnessSpace.md),
                    TextField(
                      key: const ValueKey('exercise-closing'),
                      controller: _closing,
                      decoration: InputDecoration(
                        hintText: context.t(WellnessExercise.reflectPlaceholder),
                      ),
                    ),
                    const SizedBox(height: WellnessSpace.lg),
                    Row(
                      children: [
                        TextButton(
                          onPressed: () => setState(() => _at = steps.length - 1),
                          child: Text(context.t(WellnessExercise.back)),
                        ),
                        const Spacer(),
                        FilledButton(
                          key: const ValueKey('exercise-done'),
                          onPressed: _finishing ? null : () => _finish(steps),
                          child: Text(context.t(WellnessExercise.done)),
                        ),
                      ],
                    ),
                  ]
                : [
                    LinearProgressIndicator(value: (_at + 1) / steps.length),
                    const SizedBox(height: WellnessSpace.sm),
                    Text(
                      context.tf(WellnessExercise.step, {
                        'n': '${_at + 1}',
                        'total': '${steps.length}',
                      }),
                      style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                    ),
                    const SizedBox(height: WellnessSpace.lg),
                    Text(
                      steps[_at],
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(height: 1.4),
                    ),
                    if (writing[_at]) ...[
                      const SizedBox(height: WellnessSpace.lg),
                      TextField(
                        key: ValueKey('exercise-note-$_at'),
                        controller: _notes[_at],
                        minLines: 3,
                        maxLines: null,
                        decoration: InputDecoration(
                          hintText: context.t(WellnessExercise.notePlaceholder),
                        ),
                      ),
                    ],
                    const SizedBox(height: WellnessSpace.lg),
                    Row(
                      children: [
                        if (_at > 0)
                          TextButton(
                            onPressed: () => setState(() => _at--),
                            child: Text(context.t(WellnessExercise.back)),
                          ),
                        const Spacer(),
                        FilledButton(
                          onPressed: () {
                            Feel.selection();
                            setState(() => _at++);
                          },
                          child: Text(
                            context.t(
                              _at == steps.length - 1
                                  ? WellnessExercise.last
                                  : WellnessExercise.next,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
          ),
        ),
      ),
    );
  }
}
