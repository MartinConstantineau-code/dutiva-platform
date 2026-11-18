// A pause (the web's PauseSheet): breathe, ground or soften. Pick one,
// stop whenever. Breathe is one slow minute, six breaths of four seconds
// in and six out, following a circle; ground and soften are five steps,
// one line at a time. The member's first two hard-day "what helps" lines
// show on the list, and the 9-8-8 line is always at the bottom. Nothing
// here is ever stored or counted.

import 'dart:async';

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/wellness.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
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

/// Where a breath is after [elapsed]: the round (1-based), in or out, or
/// done.
(int round, bool breathingIn, bool done) breathAt(Duration elapsed) {
  final cycle = breathIn + breathOut;
  if (elapsed >= cycle * breathRounds) return (breathRounds, false, true);
  final round = elapsed.inMilliseconds ~/ cycle.inMilliseconds;
  final within = elapsed - cycle * round;
  return (round + 1, within < breathIn, false);
}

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
    return Scaffold(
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
                    'breathe' => const _Breathe(key: ValueKey('breathe')),
                    _ => _Steps(key: ValueKey(p), practice: p),
                  },
                ),
                Padding(
                  padding: const EdgeInsets.all(WellnessSpace.lg),
                  child: Text(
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
    );
  }

  Widget _list(BuildContext context) {
    final t = WellnessTokens.of(context);
    final yours = widget.vault.linesIn('s6').where((l) => l.kind == 'move').take(2).toList();
    const icons = {
      'breathe': LucideIcons.wind,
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
        for (final id in ['breathe', 'ground', 'soften'])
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

/// One slow minute: a circle that grows breathing in and settles breathing
/// out. Reduced motion keeps the words and the count, without the motion.
class _Breathe extends StatefulWidget {
  const _Breathe({super.key});

  @override
  State<_Breathe> createState() => _BreatheState();
}

class _BreatheState extends State<_Breathe> {
  final _clock = Stopwatch();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _clock
      ..reset()
      ..start();
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      setState(() {});
      if (breathAt(_clock.elapsed).$3) {
        _tick?.cancel();
        _clock.stop();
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
    final (round, breathingIn, done) = breathAt(_clock.elapsed);
    final still = MediaQuery.disableAnimationsOf(context);
    if (done) {
      return _Centered(
        children: [
          Text(
            context.t(WellnessPause.breatheDone),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(height: 1.5),
          ),
          const SizedBox(height: WellnessSpace.lg),
          OutlinedButton(
            onPressed: () => setState(_start),
            child: Text(context.t(WellnessPause.breatheAgain)),
          ),
        ],
      );
    }
    return _Centered(
      children: [
        AnimatedContainer(
          duration: still ? Duration.zero : (breathingIn ? breathIn : breathOut),
          curve: Curves.easeInOut,
          width: breathingIn ? 200 : 120,
          height: breathingIn ? 200 : 120,
          decoration: BoxDecoration(color: t.accentSoft, shape: BoxShape.circle),
        ),
        const SizedBox(height: WellnessSpace.xl),
        Text(
          context.t(breathingIn ? WellnessPause.breatheIn : WellnessPause.breatheOut),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: WellnessSpace.sm),
        // Hide all counts (S5): the round is counted only while the
        // member wants numbers; the words stay either way.
        if (!(PrefsScope.maybeOf(context)?.hideCounts ?? false))
          Text(
            context.tf(WellnessPause.breatheCount, {'n': '$round', 'total': '$breathRounds'}),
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
