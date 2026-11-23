// Sentinel's five destinations (ADR-0024, decision 3): Watch, Estate,
// Findings, Intel and Standing; Vigil joins at the top of every page in
// step 5. A bottom bar on phones (Material 3's NavigationBar, or the
// Cupertino tab bar on iOS), a navigation rail on wide windows (AGENTS.md
// rule 8). Each tab keeps its own stack, so the bar stays while the person
// drills in.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/sentinel.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'estate.dart';
import 'findings.dart';
import 'intel.dart';
import 'standing.dart';
import 'ui.dart';
import 'watch.dart';
import 'workspace.dart';

class Shell extends StatefulWidget {
  const Shell({super.key, required this.prefs, required this.workspace});

  final Prefs prefs;
  final Workspace workspace;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  static const _tabs = 5;
  int _tab = 0;
  final _stacks = List.generate(_tabs, (_) => GlobalKey<NavigatorState>());

  void _select(int i) {
    if (i == _tab) {
      // The current tab returns to its first screen, as native apps do.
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
    final w = widget.workspace;
    final pages = IndexedStack(
      index: _tab,
      children: [
        _stack(0, WatchScreen(workspace: w, prefs: widget.prefs)),
        _stack(1, EstateScreen(workspace: w)),
        _stack(2, FindingsScreen(workspace: w)),
        _stack(3, IntelScreen(workspace: w)),
        _stack(4, StandingScreen(workspace: w)),
      ],
    );
    const icons = [
      LucideIcons.radar,
      LucideIcons.server,
      LucideIcons.listChecks,
      LucideIcons.shieldAlert,
      LucideIcons.chartLine,
    ];
    final labels = [
      context.t(SentinelCommon.watch),
      context.t(SentinelCommon.estate),
      context.t(SentinelCommon.findings),
      context.t(SentinelCommon.intel),
      context.t(SentinelCommon.standing),
    ];
    final t = DutivaTokens.of(context);

    if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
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
                  for (var i = 0; i < _tabs; i++)
                    NavigationRailDestination(icon: Icon(icons[i]), label: Text(labels[i])),
                ],
              ),
              VerticalDivider(width: 1, color: t.line),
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
              activeColor: t.signal,
              backgroundColor: t.panel,
              items: [
                for (var i = 0; i < _tabs; i++)
                  BottomNavigationBarItem(icon: Icon(icons[i]), label: labels[i]),
              ],
            )
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: _select,
              destinations: [
                for (var i = 0; i < _tabs; i++)
                  NavigationDestination(icon: Icon(icons[i]), label: labels[i]),
              ],
            ),
    );
  }
}
