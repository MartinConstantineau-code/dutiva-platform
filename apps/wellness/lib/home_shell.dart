// The signed-in app, in its four places (ADR-0007;
// docs/specs/wellness-four-places.md): Home, Talk, Story and You, the same
// on every surface. A bottom bar on phones (the Cupertino tab bar on iOS),
// a rail on wide windows, labels always shown and no badges. Each place
// keeps its own stack, so back pops within the place first; Mira opens in
// Talk's, or in Talk's second pane on a desktop-wide window. Switching places fades over the fast motion token (instant with
// reduced motion); Ctrl+1 to Ctrl+4 switch on a keyboard. The ambient light
// sits behind all four.

import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'atmosphere.dart';
import 'carry_screens.dart';
import 'home_screen.dart';
import 'mira.dart';
import 'mira_screen.dart';
import 'practices_screen.dart';
import 'story_screen.dart';
import 'strings.dart';
import 'talk_screen.dart';
import 'vault.dart';
import 'voice.dart';
import 'you_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.vault, this.now});
  final Vault vault;

  /// The clock, for tests.
  final DateTime Function()? now;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with SingleTickerProviderStateMixin {
  int _tab = 0;

  /// The focus scope for Ctrl+1 to Ctrl+4. Hiding a place drops its focus
  /// to the nearest scope; this one keeps that inside the shortcuts.
  final _keys = FocusScopeNode(debugLabel: 'places');

  /// The fade into a place.
  late final _fade = AnimationController(vsync: this, duration: WellnessMotion.fast, value: 1);
  final _stacks = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  /// Talk, where Mira opens from anywhere (her conversation, pushed on
  /// Talk's stack above the inbox).
  static const _talk = 1;
  static const _miraRoute = 'mira';

  /// The conversation open in Talk's second pane (null: Mira).
  final _talkPane = TalkPane(null);

  @override
  void initState() {
    super.initState();
    widget.vault.mira.openRequests.addListener(_openMira);
    CarryInbox.instance.addListener(_carried);
    // Shared before the member was signed in: show it now.
    WidgetsBinding.instance.addPostFrameCallback((_) => _carried());
  }

  @override
  void dispose() {
    widget.vault.mira.openRequests.removeListener(_openMira);
    CarryInbox.instance.removeListener(_carried);
    _fade.dispose();
    _keys.dispose();
    _talkPane.dispose();
    super.dispose();
  }

  /// Text shared into the app (ADR-0002): shown in full on the current
  /// tab, inside the app lock, kept only if the member says so.
  void _carried() {
    if (!mounted || CarryInbox.instance.waiting == null) return;
    final text = widget.vault.carriedText(CarryInbox.instance.claim()!);
    if (text == null) return;
    _stacks[_tab].currentState?.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CarryReceiveScreen(vault: widget.vault, text: text),
      ),
    );
  }

  /// Mira, from anywhere: Talk, with her conversation on top (beside the
  /// inbox on a desktop-wide window). Her conversation loads the first
  /// time it opens, as the web's drawer did.
  void _openMira() {
    if (_tab != _talk) _show(_talk);
    if (MediaQuery.sizeOf(context).width >= wellnessTwoPanes) {
      _stacks[_talk].currentState?.popUntil((r) => r.isFirst);
      _talkPane.value = null;
      final mira = widget.vault.mira;
      if (mira.threadId == null && mira.status == MiraStatus.idle) mira.load();
      return;
    }
    final stack = _stacks[_talk].currentState;
    if (stack == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openMira());
      return;
    }
    String? top;
    stack.popUntil((r) {
      top = r.settings.name;
      return true;
    });
    if (top != _miraRoute) {
      stack.popUntil((r) => r.isFirst);
      stack.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: _miraRoute),
          builder: (_) => _mira(),
        ),
      );
    }
    final mira = widget.vault.mira;
    if (mira.threadId == null && mira.status == MiraStatus.idle) mira.load();
  }

  Widget _mira() {
    final vault = widget.vault;
    final stack = _stacks[_talk];
    return MiraScreen(
      mira: vault.mira,
      vault: vault,
      speech: vault.speech,
      openPractices: () => stack.currentState?.push(
        MaterialPageRoute<void>(builder: (_) => PracticesScreen(vault: vault)),
      ),
      onExercise: (run) => stack.currentState?.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              ExerciseFlowScreen(vault: vault, exercise: run.exercise, runId: run.runId),
        ),
      ),
    );
  }

  void _show(int i) {
    setState(() => _tab = i);
    if (MediaQuery.disableAnimationsOf(context)) return;
    _fade.forward(from: 0);
  }

  void _select(int i) {
    if (i == _tab) {
      _stacks[i].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    Feel.selection();
    _show(i);
  }

  Widget _stack(int i, Widget first) => NavigatorPopHandler(
    enabled: i == _tab,
    onPopWithResult: (_) => _stacks[i].currentState?.maybePop(),
    child: Navigator(
      key: _stacks[i],
      onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => first),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final vault = widget.vault;
    // Back on another place's first screen returns Home, as Android apps
    // with a bottom bar do; Back on Home leaves the app.
    return SpeechScope(
      speech: vault.speech,
      child: CallbackShortcuts(
        bindings: {
          for (var i = 0; i < 4; i++)
            SingleActivator(
              LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
              control: true,
            ): () =>
                _select(i),
        },
        // A focus scope inside the shortcuts, so they work before any field
        // is touched and after a place hides the one that was.
        child: FocusScope(
          node: _keys,
          autofocus: true,
          child: PopScope(
            canPop: _tab == 0,
            // A page open in the place goes back first (its stack's own
            // handler pops it); only at a place's root does Back go Home.
            onPopInvokedWithResult: (didPop, _) {
              if (didPop || _tab == 0) return;
              if (_stacks[_tab].currentState?.canPop() ?? false) return;
              _select(0);
            },
            child: ListenableBuilder(
              listenable: vault,
              builder: (context, _) {
                final t = WellnessTokens.of(context);
                final pages = Atmosphere(
                  child: FadeTransition(
                    opacity: _fade,
                    child: IndexedStack(
                      index: _tab,
                      children: [
                        _stack(0, HomeScreen(vault: vault, now: widget.now)),
                        _stack(1, TalkScreen(vault: vault, pane: _talkPane, mira: _mira)),
                        _stack(2, StoryScreen(vault: vault, now: widget.now)),
                        _stack(3, YouScreen(vault: vault)),
                      ],
                    ),
                  ),
                );
                final labels = [
                  context.t(S.placeHome),
                  context.t(S.placeTalk),
                  context.t(S.placeStory),
                  context.t(WellnessCommon.you),
                ];
                const icons = [
                  Icon(LucideIcons.house),
                  Icon(LucideIcons.messagesSquare),
                  Icon(LucideIcons.bookOpen),
                  Icon(LucideIcons.circleUser),
                ];

                if (MediaQuery.sizeOf(context).width >= wellnessWideBreakpoint) {
                  return Scaffold(
                    body: SafeArea(
                      right: false,
                      child: Row(
                        children: [
                          NavigationRail(
                            selectedIndex: _tab,
                            onDestinationSelected: _select,
                            labelType: NavigationRailLabelType.all,
                            destinations: [
                              for (var i = 0; i < 4; i++)
                                NavigationRailDestination(icon: icons[i], label: Text(labels[i])),
                            ],
                          ),
                          VerticalDivider(width: 1, color: t.border),
                          Expanded(child: pages),
                        ],
                      ),
                    ),
                  );
                }

                return Scaffold(
                  body: pages,
                  bottomNavigationBar: isCupertino(context)
                      ? CupertinoTabBar(
                          currentIndex: _tab,
                          onTap: _select,
                          activeColor: t.accentStrong,
                          backgroundColor: t.surface,
                          items: [
                            for (var i = 0; i < 4; i++)
                              BottomNavigationBarItem(icon: icons[i], label: labels[i]),
                          ],
                        )
                      : NavigationBar(
                          selectedIndex: _tab,
                          onDestinationSelected: _select,
                          destinations: [
                            for (var i = 0; i < 4; i++)
                              NavigationDestination(icon: icons[i], label: labels[i]),
                          ],
                        ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
