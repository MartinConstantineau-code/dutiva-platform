// The five destinations (ADR-0023, decision 3): Home, Relationships, Work,
// Records and Entities; Helm joins at the top of every page in build step
// 5. A bottom bar on phones (Material 3's NavigationBar, or the Cupertino
// tab bar on iOS), a navigation rail on wide windows (AGENTS.md rule 8).
// Each tab keeps its own stack, so the bar stays while the person drills
// in. A module the member doesn't reach has no tab: absent, not greyed.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'entities.dart';
import 'home.dart';
import 'records.dart';
import 'relationships.dart';
import 'ui.dart';
import 'work.dart';
import 'workspace.dart';

/// A destination of the shell.
enum Destination { home, relationships, work, records, entities }

class Shell extends StatefulWidget {
  const Shell({super.key, required this.prefs, required this.workspace});

  final Prefs prefs;
  final Workspace workspace;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  Destination _tab = Destination.home;
  final _stacks = {for (final d in Destination.values) d: GlobalKey<NavigatorState>()};

  /// The destinations this member reaches, in the bar's order.
  List<Destination> _reached(Workspace w) => [
    Destination.home,
    if (w.reads('relationships')) Destination.relationships,
    if (w.reads('work')) Destination.work,
    if (w.reads('records')) Destination.records,
    if (w.readsEntities) Destination.entities,
  ];

  void _select(Destination d) {
    if (d == _tab) {
      // The current tab returns to its first screen, as native apps do.
      _stacks[d]!.currentState?.popUntil((r) => r.isFirst);
      return;
    }
    Feel.selection();
    setState(() => _tab = d);
  }

  Widget _first(Destination d) {
    final w = widget.workspace;
    return switch (d) {
      Destination.home => HomeScreen(workspace: w, prefs: widget.prefs),
      Destination.relationships => RelationshipsScreen(workspace: w),
      Destination.work => WorkScreen(workspace: w),
      Destination.records => RecordsScreen(workspace: w),
      Destination.entities => EntitiesScreen(workspace: w),
    };
  }

  Widget _stack(Destination d) => NavigatorPopHandler(
    key: ValueKey(d),
    enabled: d == _tab,
    onPopWithResult: (_) => _stacks[d]!.currentState?.maybePop(),
    child: Navigator(
      key: _stacks[d],
      onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => _first(d)),
    ),
  );

  static const _icons = {
    Destination.home: LucideIcons.house,
    Destination.relationships: LucideIcons.handshake,
    Destination.work: LucideIcons.listChecks,
    Destination.records: LucideIcons.folderOpen,
    Destination.entities: LucideIcons.landmark,
  };

  static const _labels = {
    Destination.home: OpsCommon.home,
    Destination.relationships: OpsCommon.relationships,
    Destination.work: OpsCommon.work,
    Destination.records: OpsCommon.records,
    Destination.entities: OpsCommon.entities,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.workspace,
    builder: (context, _) {
      final tabs = _reached(widget.workspace);
      // A destination taken away (a narrower grant) returns the member Home.
      final current = tabs.contains(_tab) ? _tab : Destination.home;
      final index = tabs.indexOf(current);
      final pages = IndexedStack(index: index, children: [for (final d in tabs) _stack(d)]);
      void onIndex(int i) => _select(tabs[i]);
      final labels = [for (final d in tabs) context.t(_labels[d]!)];
      final t = DutivaTokens.of(context);

      if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
        return Scaffold(
          body: SafeArea(
            right: false,
            child: Row(
              children: [
                NavigationRail(
                  selectedIndex: index,
                  onDestinationSelected: onIndex,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (var i = 0; i < tabs.length; i++)
                      NavigationRailDestination(
                        icon: Icon(_icons[tabs[i]]),
                        label: Text(labels[i]),
                      ),
                  ],
                ),
                VerticalDivider(width: 1, color: t.line),
                Expanded(child: pages),
              ],
            ),
          ),
        );
      }

      // A bar needs two destinations; a member who reaches one module only
      // still has Home beside it.
      return Scaffold(
        body: pages,
        bottomNavigationBar: tabs.length < 2
            ? null
            : isCupertino(context)
            ? CupertinoTabBar(
                currentIndex: index,
                onTap: onIndex,
                activeColor: t.signal,
                backgroundColor: t.panel,
                items: [
                  for (var i = 0; i < tabs.length; i++)
                    BottomNavigationBarItem(icon: Icon(_icons[tabs[i]]), label: labels[i]),
                ],
              )
            : NavigationBar(
                selectedIndex: index,
                onDestinationSelected: onIndex,
                destinations: [
                  for (var i = 0; i < tabs.length; i++)
                    NavigationDestination(icon: Icon(_icons[tabs[i]]), label: labels[i]),
                ],
              ),
      );
    },
  );
}
