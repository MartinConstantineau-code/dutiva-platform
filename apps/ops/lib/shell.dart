// The five destinations (ADR-0023, decision 3): Home, Relationships, Work,
// Records and Entities; Helm joins at the top of every page in build step
// 5. A bottom bar on phones (Material 3's NavigationBar, or the Cupertino
// tab bar on iOS), a navigation rail on wide windows (AGENTS.md rule 8).
// Each tab keeps its own stack, so the bar stays while the person drills
// in. A module the member doesn't reach has no tab: absent, not greyed.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dutiva_design/door_bar.dart' show DoorMark;
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/ops.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'entities.dart';
import 'home.dart';
import 'records.dart';
import 'settings.dart';
import 'relationships.dart';
import 'ui.dart';
import 'work.dart';
import 'workspace.dart';

/// A destination of the shell.
enum Destination { home, relationships, work, records, entities }

class Shell extends StatefulWidget {
  const Shell({super.key, required this.prefs, required this.workspace, required this.places});

  final Prefs prefs;
  final Workspace workspace;

  /// Where the person is, in the browser's address bar and tab title.
  final Places places;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with PlacesShell<Shell> {
  Destination _tab = Destination.home;

  @override
  Places get places => widget.places;

  /// Each destination's address, in [Destination]'s order.
  @override
  List<String> get destinationPaths => const [
    '/',
    '/relationships',
    '/work',
    '/records',
    '/entities',
  ];

  @override
  List<PlaceLabel> get destinationLabels => [
    for (final d in Destination.values) PlaceLabel((c) => c.t(_labels[d]!)),
  ];

  @override
  int get currentDestination => _tab.index;

  @override
  void showDestination(int index) => _select(Destination.values[index]);

  @override
  bool reaches(int index) => _reached(widget.workspace).contains(Destination.values[index]);

  @override
  String appName(BuildContext context) => context.t(OpsCommon.appName);

  /// The settings, from the rail's gear or a link: on Home's stack.
  @override
  PlaceTarget? resolvePlace(Uri uri) => uri.path == '/settings'
      ? PlaceTarget(0, [
          placeRoute(
            path: '/settings',
            label: PlaceLabel((c) => c.t(OpsCommon.settings)),
            builder: (_) => SettingsScreen(workspace: widget.workspace, prefs: widget.prefs),
          ),
        ])
      : null;

  /// Ctrl+K: a destination or the settings, by name.
  Future<void> _find() => showQuickFind(
    context,
    entries: [
      for (final d in _reached(widget.workspace))
        QuickFindEntry(
          label: context.t(_labels[d]!),
          detail: context.t(FrameText.findPlace),
          icon: _icons[d],
          open: () => _select(d),
        ),
      QuickFindEntry(
        label: context.t(OpsCommon.settings),
        detail: context.t(FrameText.findPlace),
        icon: LucideIcons.settings,
        open: () => goToPlace(Uri(path: '/settings')),
      ),
    ],
    text: QuickFindText(
      hint: context.t(FrameText.find),
      empty: context.t(FrameText.findEmpty),
      label: context.t(FrameText.findBox),
    ),
  );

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
      placeKeys[d.index].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    Feel.selection();
    setState(() => _tab = d);
    placesChanged();
    focusCurrentPage();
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
    onPopWithResult: (_) => placeKeys[d.index].currentState?.maybePop(),
    // Only the tab on screen takes the keyboard.
    child: ExcludeFocus(excluding: d != _tab, child: placeNavigator(d.index, _first(d))),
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
      final pages = DesktopKeys(
        onBack: () => placeKeys[current.index].currentState?.maybePop(),
        onFind: _find,
        onDestination: (i) {
          if (i < tabs.length) _select(tabs[i]);
        },
        destinations: tabs.length,
        child: IndexedStack(index: index, children: [for (final d in tabs) _stack(d)]),
      );
      void onIndex(int i) => _select(tabs[i]);
      final labels = [for (final d in tabs) context.t(_labels[d]!)];
      final t = DutivaTokens.of(context);

      if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
        return Scaffold(
          body: SafeArea(
            right: false,
            child: Row(
              children: [
                DutivaRail(
                  selectedIndex: index,
                  onSelect: onIndex,
                  items: [
                    for (var i = 0; i < tabs.length; i++)
                      RailItem(icon: _icons[tabs[i]]!, label: labels[i]),
                  ],
                  leading: (extended) => RailBrand(
                    extended: extended,
                    name: context.t(OpsCommon.appName),
                    mark: DoorMark.ops.asset,
                    detail: widget.workspace.active?.name,
                  ),
                  trailing: (extended) => ListenableBuilder(
                    listenable: widget.places,
                    builder: (context, _) => RailAction(
                      key: const ValueKey('rail-settings'),
                      extended: extended,
                      icon: LucideIcons.settings,
                      label: context.t(OpsCommon.settings),
                      selected: widget.places.uri.path == '/settings',
                      onPressed: () => goToPlace(Uri(path: '/settings')),
                    ),
                  ),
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
                backgroundColor: bottomBarColor(page: t.floor, native: t.panel),
                items: [
                  for (var i = 0; i < tabs.length; i++)
                    BottomNavigationBarItem(icon: Icon(_icons[tabs[i]]), label: labels[i]),
                ],
              )
            : BottomBarEdge(
                line: t.line,
                child: NavigationBar(
                  selectedIndex: index,
                  onDestinationSelected: onIndex,
                  destinations: [
                    for (var i = 0; i < tabs.length; i++)
                      NavigationDestination(icon: Icon(_icons[tabs[i]]), label: labels[i]),
                  ],
                ),
              ),
      );
    },
  );
}
