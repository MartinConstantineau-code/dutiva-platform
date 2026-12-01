// Sentinel's five destinations (ADR-0024, decision 3): Watch, Estate,
// Findings, Intel and Standing; Vigil joins at the top of every page in
// step 5. A bottom bar on phones (Material 3's NavigationBar, or the
// Cupertino tab bar on iOS), a navigation rail on wide windows (AGENTS.md
// rule 8). Each tab keeps its own stack, so the bar stays while the person
// drills in.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_design/door_bar.dart' show DoorMark;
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
import 'settings.dart';
import 'ui.dart';
import 'watch.dart';
import 'workspace.dart';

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
  static const _tabs = 5;
  static const _names = [
    SentinelCommon.watch,
    SentinelCommon.estate,
    SentinelCommon.findings,
    SentinelCommon.intel,
    SentinelCommon.standing,
  ];
  int _tab = 0;
  @override
  Places get places => widget.places;

  @override
  List<String> get destinationPaths => const ['/', '/estate', '/findings', '/intel', '/standing'];

  @override
  List<PlaceLabel> get destinationLabels => [for (final m in _names) PlaceLabel((c) => c.t(m))];

  @override
  int get currentDestination => _tab;

  @override
  void showDestination(int index) => _select(index);

  @override
  String appName(BuildContext context) => context.t(SentinelCommon.appName);

  /// The settings, from the rail's gear or a link.
  @override
  PlaceTarget? resolvePlace(Uri uri) {
    final w = widget.workspace;
    return uri.path == '/settings'
        ? PlaceTarget(0, [
            placeRoute(
              path: '/settings',
              label: PlaceLabel((c) => c.t(SentinelCommon.settings)),
              builder: (_) => SettingsScreen(workspace: w, prefs: widget.prefs),
            ),
          ])
        : null;
  }

  /// Ctrl+K: a destination or the settings, by name.
  Future<void> _find(List<IconData> icons, List<String> labels) => showQuickFind(
    context,
    entries: [
      for (var i = 0; i < _tabs; i++)
        QuickFindEntry(
          label: labels[i],
          detail: context.t(FrameText.findPlace),
          icon: icons[i],
          open: () => _select(i),
        ),
      QuickFindEntry(
        label: context.t(SentinelCommon.settings),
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

  void _select(int i) {
    if (i == _tab) {
      // The current tab returns to its first screen, as native apps do.
      placeKeys[i].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    Feel.selection();
    setState(() => _tab = i);
    placesChanged();
    focusCurrentPage();
  }

  Widget _stack(int i, Widget first) => NavigatorPopHandler(
    enabled: i == _tab,
    onPopWithResult: (_) => placeKeys[i].currentState?.maybePop(),
    // Only the tab on screen takes the keyboard.
    child: ExcludeFocus(excluding: i != _tab, child: placeNavigator(i, first)),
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
    final labels = [for (final m in _names) context.t(m)];
    final t = DutivaTokens.of(context);
    final keyed = DesktopKeys(
      onBack: () => currentStack?.maybePop(),
      onFind: () => _find(icons, labels),
      onDestination: _select,
      destinations: _tabs,
      child: pages,
    );

    if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
      return Scaffold(
        body: SafeArea(
          right: false,
          child: Row(
            children: [
              DutivaRail(
                selectedIndex: _tab,
                onSelect: _select,
                items: [for (var i = 0; i < _tabs; i++) RailItem(icon: icons[i], label: labels[i])],
                leading: (extended) => RailBrand(
                  extended: extended,
                  name: context.t(SentinelCommon.appName),
                  mark: DoorMark.sentinel.asset,
                  detail: widget.workspace.active?.name,
                ),
                trailing: (extended) => ListenableBuilder(
                  listenable: widget.places,
                  builder: (context, _) => RailAction(
                    key: const ValueKey('rail-settings'),
                    extended: extended,
                    icon: LucideIcons.settings,
                    label: context.t(SentinelCommon.settings),
                    selected: widget.places.uri.path == '/settings',
                    onPressed: () => goToPlace(Uri(path: '/settings')),
                  ),
                ),
              ),
              VerticalDivider(width: 1, color: t.line),
              Expanded(child: keyed),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: keyed,
      bottomNavigationBar: isCupertino(context)
          ? CupertinoTabBar(
              currentIndex: _tab,
              onTap: _select,
              activeColor: t.signal,
              backgroundColor: bottomBarColor(page: t.floor, native: t.panel),
              items: [
                for (var i = 0; i < _tabs; i++)
                  BottomNavigationBarItem(icon: Icon(icons[i]), label: labels[i]),
              ],
            )
          : BottomBarEdge(
              line: t.line,
              child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: _select,
                destinations: [
                  for (var i = 0; i < _tabs; i++)
                    NavigationDestination(icon: Icon(icons[i]), label: labels[i]),
                ],
              ),
            ),
    );
  }
}
