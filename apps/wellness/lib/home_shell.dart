// The signed-in app: Today, Mira, the community and You, the way a native
// app navigates. A
// bottom bar on phones (the Cupertino tab bar on iOS), a rail on wide
// windows. Each tab keeps its own stack, so back pops within the tab
// first. The ambient light sits behind both.

import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'atmosphere.dart';
import 'carry_screens.dart';
import 'community_screen.dart';
import 'mira.dart';
import 'mira_screen.dart';
import 'practices_screen.dart';
import 'strings.dart';
import 'today_screen.dart';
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

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final _stacks = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  /// Mira's tab, opened from anywhere (the web's drawer).
  static const _miraTab = 1;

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

  void _openMira() {
    if (_tab != _miraTab) setState(() => _tab = _miraTab);
    _arrive(_miraTab);
  }

  /// Mira's conversation loads the first time her tab opens, as the web's
  /// drawer does on open.
  void _arrive(int i) {
    final mira = widget.vault.mira;
    if (i == _miraTab && mira.threadId == null && mira.status == MiraStatus.idle) {
      mira.load();
    }
  }

  void _select(int i) {
    if (i == _tab) {
      _stacks[i].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    Feel.selection();
    setState(() => _tab = i);
    _arrive(i);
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
    // Back on another tab's first screen returns to Today, as Android apps
    // with a bottom bar do; Back on Today leaves the app.
    return SpeechScope(
      speech: vault.speech,
      child: PopScope(
        canPop: _tab == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _tab != 0) _select(0);
        },
        child: ListenableBuilder(
          listenable: vault,
          builder: (context, _) {
            final t = WellnessTokens.of(context);
            final pages = Atmosphere(
              child: IndexedStack(
                index: _tab,
                children: [
                  _stack(0, TodayScreen(vault: vault, now: widget.now)),
                  _stack(
                    1,
                    MiraScreen(
                      mira: vault.mira,
                      vault: vault,
                      speech: vault.speech,
                      openPractices: () => _stacks[1].currentState?.push(
                        MaterialPageRoute<void>(builder: (_) => PracticesScreen(vault: vault)),
                      ),
                      onExercise: (run) => _stacks[1].currentState?.push(
                        MaterialPageRoute<void>(
                          builder: (_) => ExerciseFlowScreen(
                            vault: vault,
                            exercise: run.exercise,
                            runId: run.runId,
                          ),
                        ),
                      ),
                    ),
                  ),
                  _stack(2, CommunityScreen(vault: vault)),
                  _stack(3, YouScreen(vault: vault)),
                ],
              ),
            );
            Widget youIcon(IconData icon) => Badge(
              isLabelVisible: vault.waiting > 0,
              backgroundColor: t.clay,
              label: Text('${vault.waiting}'),
              child: Icon(icon),
            );
            final labels = [
              context.t(WellnessCommon.today),
              context.t(WellnessCommon.mira),
              context.t(WellnessCommunity.brand),
              context.t(WellnessCommon.you),
            ];
            const todayIcon = Icon(LucideIcons.sunrise);
            const miraIcon = Icon(LucideIcons.sparkles);
            const communityIcon = Icon(LucideIcons.users);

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
                          NavigationRailDestination(icon: todayIcon, label: Text(labels[0])),
                          NavigationRailDestination(icon: miraIcon, label: Text(labels[1])),
                          NavigationRailDestination(icon: communityIcon, label: Text(labels[2])),
                          NavigationRailDestination(
                            icon: youIcon(LucideIcons.user),
                            label: Text(labels[3]),
                          ),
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
                        BottomNavigationBarItem(icon: todayIcon, label: labels[0]),
                        BottomNavigationBarItem(icon: miraIcon, label: labels[1]),
                        BottomNavigationBarItem(icon: communityIcon, label: labels[2]),
                        BottomNavigationBarItem(icon: youIcon(LucideIcons.user), label: labels[3]),
                      ],
                    )
                  : NavigationBar(
                      selectedIndex: _tab,
                      onDestinationSelected: _select,
                      destinations: [
                        NavigationDestination(icon: todayIcon, label: labels[0]),
                        NavigationDestination(icon: miraIcon, label: labels[1]),
                        NavigationDestination(icon: communityIcon, label: labels[2]),
                        NavigationDestination(icon: youIcon(LucideIcons.user), label: labels[3]),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}
