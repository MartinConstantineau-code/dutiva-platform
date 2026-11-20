// A pause (the web's PauseSheet): breathe, ground or soften. Pick one,
// stop whenever. Breathe is one slow minute, six breaths of four seconds
// in and six out, following a circle; box breathing is four rounds of
// four counts in, hold, out, hold — its own practice, with its own words,
// not a second speed of the same breath; ground and soften are five
// steps, one line at a time. The member's first two hard-day "what helps"
// lines show on the list, and the 9-8-8 line is always at the bottom.
// Nothing here is ever stored or counted.

import 'dart:async';

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'reach_988.dart';
import 'settings.dart';
import 'vault.dart';

/// Opens the pause sheet, at a practice when given.
Future<void> openPause(BuildContext context, Vault vault, {String? practice}) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => PauseScreen(vault: vault, practice: practice),
      ),
    );

/// The breath: in 4 s, out 6 s, six rounds (the web's BREATH).
const breathIn = Duration(seconds: 4);
const breathOut = Duration(seconds: 6);
const breathRounds = 6;

/// The box breath: in 4 s, hold 4 s, out 4 s, hold 4 s, four rounds.
const boxPhase = Duration(seconds: 4);
const boxRounds = 4;

/// Where a repeating pattern of phases is after [elapsed]: the round
/// (1-based), the phase index, or done.
(int round, int phase, bool done) patternAt(List<Duration> phases, int rounds, Duration elapsed) {
  final cycle = phases.fold(Duration.zero, (a, b) => a + b);
  if (elapsed >= cycle * rounds) return (rounds, phases.length - 1, true);
  final round = elapsed.inMilliseconds ~/ cycle.inMilliseconds;
  var within = elapsed - cycle * round;
  for (var i = 0; i < phases.length; i++) {
    if (within < phases[i]) return (round + 1, i, false);
    within -= phases[i];
  }
  return (round + 1, phases.length - 1, false);
}

/// Where a breath is after [elapsed]: the round (1-based), in or out, or
/// done.
(int round, bool breathingIn, bool done) breathAt(Duration elapsed) {
  final (round, phase, done) = patternAt([breathIn, breathOut], breathRounds, elapsed);
  return (round, phase == 0, done);
}

/// Where a box breath is after [elapsed]: the round (1-based), the phase
/// (0 in, 1 hold, 2 out, 3 hold), or done.
(int round, int phase, bool done) boxAt(Duration elapsed) =>
    patternAt(const [boxPhase, boxPhase, boxPhase, boxPhase], boxRounds, elapsed);

/// One timed breathing practice: its phases in order, repeated [rounds]
/// times, one word per phase, and the circle's size per phase — it grows
/// on the inhale, holds through the holds, and settles on the exhale.
class _BreathSpec {
  const _BreathSpec({
    required this.phases,
    required this.rounds,
    required this.words,
    required this.sizes,
    required this.count,
    required this.done,
    required this.again,
  });
  final List<Duration> phases;
  final int rounds;
  final List<Msg> words;
  final List<double> sizes;
  final Msg count;
  final Msg done;
  final Msg again;
}

const _breatheSpec = _BreathSpec(
  phases: [breathIn, breathOut],
  rounds: breathRounds,
  words: [WellnessPause.breatheIn, WellnessPause.breatheOut],
  sizes: [200, 120],
  count: WellnessPause.breatheCount,
  done: WellnessPause.breatheDone,
  again: WellnessPause.breatheAgain,
);

const _boxSpec = _BreathSpec(
  phases: [boxPhase, boxPhase, boxPhase, boxPhase],
  rounds: boxRounds,
  words: [
    WellnessPause.boxInhale,
    WellnessPause.boxHold,
    WellnessPause.boxExhale,
    WellnessPause.boxHold,
  ],
  sizes: [200, 200, 120, 120],
  count: WellnessPause.boxRound,
  done: WellnessPause.boxDone,
  again: WellnessPause.boxAgain,
);

class PauseScreen extends StatefulWidget {
  const PauseScreen({super.key, required this.vault, this.practice});
  final Vault vault;
  final String? practice;

  @override
  State<PauseScreen> createState() => _PauseScreenState();
}

class _PauseScreenState extends State<PauseScreen> {
  late String? _practice = widget.practice;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final p = _practice;
    // System back inside a practice returns to the list, as the bar's back
    // button does; from the list it leaves.
    return PopScope(
      canPop: p == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _practice = null);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: p == null
              ? IconButton(
                  tooltip: context.t(WellnessCommon.close),
                  icon: const Icon(LucideIcons.x),
                  onPressed: () => Navigator.of(context).pop(),
                )
              : IconButton(
                  tooltip: context.t(WellnessPause.back),
                  icon: const Icon(LucideIcons.arrowLeft),
                  onPressed: () => setState(() => _practice = null),
                ),
          title: Text(context.t(p == null ? WellnessPause.title : WellnessPause.titles[p]!)),
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: wellnessReadingColumn),
              child: Column(
                children: [
                  Expanded(
                    child: switch (p) {
                      null => _list(context),
                      'breathe' => const _TimedBreath(key: ValueKey('breathe'), spec: _breatheSpec),
                      'box' => const _TimedBreath(key: ValueKey('box'), spec: _boxSpec),
                      _ => _Steps(key: ValueKey(p), practice: p),
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.all(WellnessSpace.lg),
                    child: Text988(
                      context.t(WellnessPause.safety),
                      key: const ValueKey('pause-safety'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(BuildContext context) {
    final t = WellnessTokens.of(context);
    final yours = widget.vault.linesIn('s6').where((l) => l.kind == 'move').take(2).toList();
    const icons = {
      'breathe': LucideIcons.wind,
      'box': LucideIcons.timer, // paced by counts; a bare square read as an unticked box
      'ground': LucideIcons.ear,
      'soften': LucideIcons.feather,
    };
    return ListView(
      padding: const EdgeInsets.all(WellnessSpace.lg),
      children: [
        Text(context.t(WellnessPause.intro), style: TextStyle(color: t.text2, height: 1.5)),
        if (yours.isNotEmpty) ...[
          const SizedBox(height: WellnessSpace.lg),
          Container(
            padding: const EdgeInsets.all(WellnessSpace.lg),
            decoration: BoxDecoration(
              color: t.accentSoft.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(WellnessRadii.panel),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(WellnessPause.fromYourGuide),
                  style: TextStyle(color: t.text3, fontSize: WellnessTypeScale.label),
                ),
                for (final l in yours)
                  Padding(
                    padding: const EdgeInsets.only(top: WellnessSpace.xs),
                    child: Text(l.body, style: TextStyle(color: t.text, height: 1.5)),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: WellnessSpace.lg),
        for (final id in ['breathe', 'box', 'ground', 'soften'])
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              key: ValueKey('pause-$id'),
              leading: Icon(icons[id], color: t.accentStrong),
              title: Text(context.t(WellnessPause.titles[id]!)),
              subtitle: Text(context.t(WellnessPause.hints[id]!)),
              onTap: () {
                Feel.selection();
                setState(() => _practice = id);
              },
            ),
          ),
      ],
    );
  }
}

/// One timed breath: a circle that grows breathing in, holds its size
/// through the holds, and settles breathing out. Reduced motion — the
/// device's or the member's own (S5), which the root folds into the same
/// media query — keeps the words and the count, without the motion. Low
/// stimulation (S5) quiets the circle to an outline. Stoppable any time
/// with the back button or the close button; nothing here plays sound or
/// haptics beyond the tap that opened it.
class _TimedBreath extends StatefulWidget {
  const _TimedBreath({super.key, required this.spec});
  final _BreathSpec spec;

  @override
  State<_TimedBreath> createState() => _TimedBreathState();
}

class _TimedBreathState extends State<_TimedBreath> {
  /// Elapsed time, counted from the timer's own ticks — not a Stopwatch,
  /// so the phases follow fake async in tests and real time on device.
  var _elapsed = Duration.zero;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _elapsed = Duration.zero;
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      _elapsed += const Duration(milliseconds: 250);
      setState(() {});
      if (patternAt(widget.spec.phases, widget.spec.rounds, _elapsed).$3) {
        _tick?.cancel();
      }
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final spec = widget.spec;
    final (round, phase, done) = patternAt(spec.phases, spec.rounds, _elapsed);
    final still = MediaQuery.disableAnimationsOf(context);
    final quiet = PrefsScope.maybeOf(context)?.lowStimulation ?? false;
    if (done) {
      return _Centered(
        children: [
          Text(
            context.t(spec.done),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(height: 1.5),
          ),
          const SizedBox(height: WellnessSpace.lg),
          OutlinedButton(onPressed: () => setState(_start), child: Text(context.t(spec.again))),
        ],
      );
    }
    return _Centered(
      children: [
        AnimatedContainer(
          duration: still ? Duration.zero : spec.phases[phase],
          curve: Curves.easeInOut,
          width: spec.sizes[phase],
          height: spec.sizes[phase],
          decoration: quiet
              ? BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: t.accentStrong, width: 2),
                )
              : BoxDecoration(color: t.accentSoft, shape: BoxShape.circle),
        ),
        const SizedBox(height: WellnessSpace.xl),
        Text(context.t(spec.words[phase]), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: WellnessSpace.sm),
        // Hide all counts (S5): the round is counted only while the
        // member wants numbers; the words stay either way.
        if (!(PrefsScope.maybeOf(context)?.hideCounts ?? false))
          Text(
            context.tf(spec.count, {'n': '$round', 'total': '${spec.rounds}'}),
            style: TextStyle(color: t.text3),
          ),
      ],
    );
  }
}

/// Ground or soften: one line at a time, then its closing line.
class _Steps extends StatefulWidget {
  const _Steps({super.key, required this.practice});
  final String practice;

  @override
  State<_Steps> createState() => _StepsState();
}

class _StepsState extends State<_Steps> {
  int _at = 0;

  @override
  Widget build(BuildContext context) {
    final t = WellnessTokens.of(context);
    final steps = WellnessPause.steps[widget.practice]!;
    if (_at >= steps.length) {
      return _Centered(
        children: [
          Text(
            context.t(WellnessPause.done[widget.practice]!),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(height: 1.5),
          ),
          const SizedBox(height: WellnessSpace.lg),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.t(WellnessPause.finish)),
          ),
        ],
      );
    }
    return _Centered(
      children: [
        Semantics(
          label: context.tf(WellnessPause.step, {'n': '${_at + 1}', 'total': '${steps.length}'}),
          child: Text(
            context.t(steps[_at]),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(height: 1.4),
          ),
        ),
        const SizedBox(height: WellnessSpace.lg),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < steps.length; i++)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i <= _at ? t.accent : t.border,
                ),
              ),
          ],
        ),
        const SizedBox(height: WellnessSpace.xl),
        FilledButton(
          onPressed: () {
            Feel.selection();
            setState(() => _at++);
          },
          child: Text(context.t(WellnessPause.next)),
        ),
      ],
    );
  }
}

class _Centered extends StatelessWidget {
  const _Centered({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(WellnessSpace.xl),
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );
}
