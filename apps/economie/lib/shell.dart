// Économie's exact four destinations, restored from KindBudget's shape:
// Today, Activity, Goals and Coach. A bottom bar on phones (Material 3's
// NavigationBar, or the Cupertino tab bar on iOS), a navigation rail on
// wide windows. Each destination keeps its own stack.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dutiva_design/economie.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/economie.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'activity.dart';
import 'app.dart';
import 'previews.dart';
import 'settings.dart';
import 'today.dart';
import 'ui.dart';
import 'workspace.dart';

class Shell extends StatefulWidget {
  const Shell({
    super.key,
    required this.prefs,
    required this.workspace,
    required this.places,
    required this.aiSurfaceEnabled,
  });

  final Prefs prefs;
  final Workspace workspace;
  final Places places;
  final bool aiSurfaceEnabled;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with PlacesShell<Shell> {
  static const _tabs = 4;
  static const _names = [
    EconomieCommon.today,
    EconomieCommon.activity,
    EconomieCommon.goals,
    EconomieCommon.coach,
  ];
  static const _icons = [
    LucideIcons.house,
    LucideIcons.list,
    LucideIcons.target,
    LucideIcons.messageCircle,
  ];

  int _tab = 0;

  @override
  Places get places => widget.places;

  @override
  List<String> get destinationPaths => const ['/', '/activity', '/goals', '/coach'];

  @override
  List<PlaceLabel> get destinationLabels => [
    for (final name in _names) PlaceLabel((c) => c.t(name)),
  ];

  @override
  int get currentDestination => _tab;

  @override
  void showDestination(int index) => _select(index);

  @override
  String appName(BuildContext context) => context.t(EconomieCommon.appName);

  @override
  PlaceTarget? resolvePlace(Uri uri) => uri.path == '/settings'
      ? PlaceTarget(0, [
          placeRoute<void>(
            path: '/settings',
            label: PlaceLabel((context) => context.t(EconomieCommon.settings)),
            builder: (_) => SettingsScreen(
              prefs: widget.prefs,
              workspace: widget.workspace,
              aiSurfaceEnabled: widget.aiSurfaceEnabled,
            ),
          ),
        ])
      : null;

  Future<void> _find(List<String> labels) => showQuickFind(
    context,
    entries: [
      for (var i = 0; i < _tabs; i++)
        QuickFindEntry(
          label: labels[i],
          detail: context.t(FrameText.findPlace),
          icon: _icons[i],
          open: () => _select(i),
        ),
      QuickFindEntry(
        label: context.t(EconomieCommon.settings),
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

  void _select(int index) {
    if (index == _tab) {
      placeKeys[index].currentState?.popUntil((route) => route.isFirst);
      return;
    }
    Feel.selection();
    setState(() => _tab = index);
    placesChanged();
    focusCurrentPage();
  }

  Widget _stack(int index, WidgetBuilder buildFirst) {
    final listeningFirst = ListenableBuilder(
      listenable: widget.workspace,
      builder: (context, _) => buildFirst(context),
    );
    return NavigatorPopHandler(
      enabled: index == _tab,
      onPopWithResult: (_) => placeKeys[index].currentState?.maybePop(),
      child: ExcludeFocus(excluding: index != _tab, child: placeNavigator(index, listeningFirst)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final workspace = widget.workspace;
    final pages = IndexedStack(
      index: _tab,
      children: [
        _stack(
          0,
          (_) => TodayScreen(
            workspace: workspace,
            prefs: widget.prefs,
            aiSurfaceEnabled: widget.aiSurfaceEnabled,
          ),
        ),
        _stack(
          1,
          (_) => ActivityScreen(workspace: workspace, aiSurfaceEnabled: widget.aiSurfaceEnabled),
        ),
        _stack(2, (_) => const PreviewScreen(kind: PreviewKind.goals)),
        _stack(3, (_) => const PreviewScreen(kind: PreviewKind.coach)),
      ],
    );
    final labels = [for (final name in _names) context.t(name)];
    final tokens = EconomieTokens.of(context);
    final keyed = DesktopKeys(
      onBack: () => currentStack?.maybePop(),
      onFind: () => _find(labels),
      onDestination: _select,
      destinations: _tabs,
      child: pages,
    );

    if (isWideWindow(context)) {
      return Scaffold(
        body: SafeArea(
          right: false,
          child: Row(
            children: [
              DutivaRail(
                selectedIndex: _tab,
                onSelect: _select,
                items: [
                  for (var i = 0; i < _tabs; i++) RailItem(icon: _icons[i], label: labels[i]),
                ],
                leading: (extended) =>
                    RailBrand(extended: extended, name: context.t(EconomieCommon.appName)),
              ),
              VerticalDivider(width: 1, color: tokens.line),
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
              activeColor: tokens.signal,
              backgroundColor: bottomBarColor(page: tokens.floor, native: tokens.panel),
              items: [
                for (var i = 0; i < _tabs; i++)
                  BottomNavigationBarItem(icon: Icon(_icons[i]), label: labels[i]),
              ],
            )
          : BottomBarEdge(
              line: tokens.line,
              child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: _select,
                destinations: [
                  for (var i = 0; i < _tabs; i++)
                    NavigationDestination(
                      key: ValueKey('nav-$i'),
                      icon: Icon(_icons[i]),
                      label: labels[i],
                    ),
                ],
              ),
            ),
    );
  }
}
