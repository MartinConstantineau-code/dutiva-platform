// The app's five destinations, from the prototype's bottom bar: Home,
// Advisor, People, Cases and All areas. A bottom bar on phones (Material 3's
// NavigationBar, or the Cupertino tab bar on iOS), a navigation rail on wide
// windows (AGENTS.md rule 8). Each tab keeps its own stack, so the bar stays
// while the person drills in, and back pops within the tab first.

import 'package:dutiva_design/hr.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'advisor.dart';
import 'app.dart';
import 'core_port.dart';
import 'records.dart';
import 'screens.dart';
import 'workspace.dart';

class Shell extends StatefulWidget {
  const Shell({super.key, required this.core, required this.prefs, required this.workspace});

  final CorePort core;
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
    final pages = IndexedStack(
      index: _tab,
      children: [
        _stack(
          0,
          HomeScreen(
            workspace: widget.workspace,
            openAdvisor: () => _select(1),
            openPeople: () => _select(2),
            openCases: () => _select(3),
          ),
        ),
        _stack(1, AdvisorScreen(core: widget.core, models: widget.workspace.models)),
        _stack(2, PeopleScreen(workspace: widget.workspace)),
        _stack(3, CasesScreen(workspace: widget.workspace)),
        _stack(4, AreasScreen(prefs: widget.prefs, workspace: widget.workspace)),
      ],
    );
    const icons = [
      LucideIcons.house,
      LucideIcons.messageCircleQuestion,
      LucideIcons.users,
      LucideIcons.heartHandshake,
      LucideIcons.layoutGrid,
    ];
    final labels = [
      context.t(HrCommon.home),
      context.t(HrCommon.advisor),
      context.t(HrCommon.people),
      context.t(HrCommon.cases),
      context.t(HrCommon.allAreasTab),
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
