// What the app draws in Mira's bubble window (Android 11+): her
// conversation alone, no places and no bar, at the bubble's small size.
// Practices and an exercise she suggests open inside the bubble. The app
// lock still covers it: it sits under the same root navigator.

import 'package:material_ui/material_ui.dart';

import 'atmosphere.dart';
import 'mira.dart';
import 'mira_screen.dart';
import 'practices_screen.dart';
import 'vault.dart';
import 'voice.dart';

class MiraBubbleView extends StatefulWidget {
  const MiraBubbleView({super.key, required this.vault});
  final Vault vault;

  @override
  State<MiraBubbleView> createState() => _MiraBubbleViewState();
}

class _MiraBubbleViewState extends State<MiraBubbleView> {
  final _stack = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    final mira = widget.vault.mira;
    if (mira.threadId == null && mira.status == MiraStatus.idle) mira.load();
  }

  @override
  Widget build(BuildContext context) {
    final vault = widget.vault;
    return SpeechScope(
      speech: vault.speech,
      child: Atmosphere(
        child: NavigatorPopHandler(
          onPopWithResult: (_) => _stack.currentState?.maybePop(),
          child: Navigator(
            key: _stack,
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => MiraScreen(
                key: const ValueKey('mira-bubble'),
                mira: vault.mira,
                vault: vault,
                speech: vault.speech,
                openPractices: () => _stack.currentState?.push(
                  MaterialPageRoute<void>(builder: (_) => PracticesScreen(vault: vault)),
                ),
                onExercise: (run) => _stack.currentState?.push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ExerciseFlowScreen(vault: vault, exercise: run.exercise, runId: run.runId),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
