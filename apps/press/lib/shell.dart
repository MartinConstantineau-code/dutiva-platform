// The desk's five destinations (SURFACES.md): Desk, Plan, Studio, Media
// and Signal; Paige joins later (ADR-0022, step 5). A bottom bar on phones
// (Material 3's NavigationBar, or the Cupertino tab bar on iOS), a
// navigation rail on wide windows (AGENTS.md rule 8). Each tab keeps its
// own stack, so the bar stays while the person drills in.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/press.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'desk.dart';
import 'media.dart';
import 'plan.dart';
import 'signal.dart';
import 'studio.dart';
import 'ui.dart';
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
        _stack(0, DeskScreen(workspace: w, prefs: widget.prefs)),
        _stack(1, PlanScreen(workspace: w)),
        _stack(2, StudioScreen(workspace: w)),
        _stack(3, MediaScreen(workspace: w)),
        _stack(4, SignalScreen(workspace: w)),
      ],
    );
    const icons = [
      LucideIcons.layoutDashboard,
      LucideIcons.calendarRange,
      LucideIcons.penLine,
      LucideIcons.contact,
      LucideIcons.radio,
    ];
    final labels = [
      context.t(PressCommon.desk),
      context.t(PressCommon.plan),
      context.t(PressCommon.studio),
      context.t(PressCommon.media),
      context.t(PressCommon.signal),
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
