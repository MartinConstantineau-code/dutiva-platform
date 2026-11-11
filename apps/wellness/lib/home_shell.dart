// The signed-in app: Today and You, the way a native app navigates. A
// bottom bar on phones (the Cupertino tab bar on iOS), a rail on wide
// windows. Each tab keeps its own stack, so back pops within the tab
// first. The ambient light sits behind both.

import 'package:dutiva_design/wellness.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'atmosphere.dart';
import 'strings.dart';
import 'today_screen.dart';
import 'vault.dart';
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
  final _stacks = [GlobalKey<NavigatorState>(), GlobalKey<NavigatorState>()];

  void _select(int i) {
    if (i == _tab) {
      _stacks[i].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    Feel.selection();
    setState(() => _tab = i);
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
    return ListenableBuilder(
      listenable: vault,
      builder: (context, _) {
        final t = WellnessTokens.of(context);
        final pages = Atmosphere(
          child: IndexedStack(
            index: _tab,
            children: [
              _stack(0, TodayScreen(vault: vault, now: widget.now)),
              _stack(1, YouScreen(vault: vault)),
            ],
          ),
        );
        Widget youIcon(IconData icon) => Badge(
          isLabelVisible: vault.waiting > 0,
          backgroundColor: t.clay,
          label: Text('${vault.waiting}'),
          child: Icon(icon),
        );
        final labels = [context.t(WellnessCommon.today), context.t(WellnessCommon.you)];
        const todayIcon = Icon(LucideIcons.sunrise);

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
                      NavigationRailDestination(
                        icon: youIcon(LucideIcons.user),
                        label: Text(labels[1]),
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
                    BottomNavigationBarItem(icon: youIcon(LucideIcons.user), label: labels[1]),
                  ],
                )
              : NavigationBar(
                  selectedIndex: _tab,
                  onDestinationSelected: _select,
                  destinations: [
                    NavigationDestination(icon: todayIcon, label: labels[0]),
                    NavigationDestination(icon: youIcon(LucideIcons.user), label: labels[1]),
                  ],
                ),
        );
      },
    );
  }
}
