// The app's five destinations, from the prototype's bottom bar: Home,
// Advisor, People, Cases and All areas. A bottom bar on phones (Material 3's
// NavigationBar, or the Cupertino tab bar on iOS), a navigation rail on wide
// windows (AGENTS.md rule 8), with HR's mark at its top and the settings at
// its bottom. Each tab keeps its own stack, so the bar stays while the
// person drills in, and back pops within the tab first.
//
// On a computer (the desktop audit, 2026-11-30) each page has its own
// address and title (places.dart), the keyboard goes back, scrolls and finds
// (DesktopKeys), and Ctrl+K finds a place, a person, a case or a template.

import 'package:dutiva_design/door_bar.dart' show DoorMark;
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/hr.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/hr.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'advisor.dart';
import 'app.dart';
import 'core_port.dart';
import 'hr_places.dart';
import 'records.dart';
import 'screens.dart';
import 'workspace.dart';

class Shell extends StatefulWidget {
  const Shell({
    super.key,
    required this.core,
    required this.prefs,
    required this.workspace,
    required this.places,
  });

  final CorePort core;
  final Prefs prefs;
  final Workspace workspace;
  final Places places;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with PlacesShell<Shell> {
  static const _tabs = 5;
  int _tab = 0;

  @override
  Places get places => widget.places;

  @override
  List<String> get destinationPaths => hrDestinationPaths;

  @override
  List<PlaceLabel> get destinationLabels => [for (final m in hrDestinationNames) hrLabel(m)];

  @override
  int get currentDestination => _tab;

  @override
  void showDestination(int index) => _select(index);

  @override
  String appName(BuildContext context) => context.t(HrCommon.appName);

  @override
  PlaceTarget? resolvePlace(Uri uri) {
    final segments = uri.pathSegments;
    // Ellis (old Hart and Advisor addresses read the same): a conversation,
    // where it thinks, the estimates, a new conversation.
    if (segments.isNotEmpty &&
        (segments.first == 'ellis' || segments.first == 'hart' || segments.first == 'advisor')) {
      final core = widget.core;
      final models = widget.workspace.models;
      if (segments.length == 1) return const PlaceTarget(1);
      if (segments.length != 2) return null;
      return PlaceTarget(1, [
        switch (segments.last) {
          'device' => thinksRoute(core, models),
          'estimates' => estimatesRoute(core),
          'new' => conversationRoute(core, models, null, workspace: widget.workspace),
          final id => placeRoute(
            path: '$ellisPath/${Uri.encodeComponent(id)}',
            label: hrLabel(HrAdvisor.ask),
            builder: (_) => ConversationScreen(
              core: core,
              models: models,
              workspace: widget.workspace,
              threadId: id,
            ),
          ),
        },
      ]);
    }
    return hrPlace(
      uri,
      workspace: widget.workspace,
      prefs: widget.prefs,
      lang: context.isFrench ? 'fr' : 'en',
    );
  }

  void _select(int i) {
    if (i == _tab) {
      // The current tab returns to its first screen, as native apps do.
      currentStack?.popUntil((r) => r.isFirst);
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

  void _openSettings() => goToPlace(Uri(path: HrSettingsPaths.settings));

  /// Ctrl+K: a place, a person, a case or a template, by name.
  Future<void> _find() async {
    final w = widget.workspace;
    final lang = context.isFrench ? 'fr' : 'en';
    void go(String path) => goToPlace(Uri(path: path));
    final place = context.t(FrameText.findPlace);
    final entries = <QuickFindEntry>[
      for (var i = 0; i < _tabs; i++)
        QuickFindEntry(
          label: context.t(hrDestinationNames[i]),
          detail: place,
          icon: _icons[i],
          open: () => _select(i),
        ),
      for (final (area, path) in hrAreas)
        QuickFindEntry(
          label: context.t(area),
          detail: place,
          icon: LucideIcons.layoutGrid,
          open: () => go(path),
        ),
      QuickFindEntry(
        label: context.t(HrCommon.settings),
        detail: place,
        icon: LucideIcons.settings,
        open: _openSettings,
      ),
      for (final p in w.people)
        QuickFindEntry(
          label: p.name,
          detail: [context.t(HrCommon.findPerson), ?p.title].join(' · '),
          icon: LucideIcons.user,
          keywords: '${p.email ?? ''} ${p.department ?? ''}',
          open: () => go('/people/${Uri.encodeComponent(p.id)}'),
        ),
      for (final c in w.cases)
        QuickFindEntry(
          label: c.title,
          detail: context.t(HrCommon.findCase),
          icon: LucideIcons.heartHandshake,
          keywords: w.person(c.employeeId)?.name ?? '',
          open: () => go('/cases/${Uri.encodeComponent(c.id)}'),
        ),
      for (final x in w.core.templates(lang, w.headcount, false))
        QuickFindEntry(
          label: x.name,
          detail: '${context.t(HrCommon.findTemplate)} · ${x.tid}',
          icon: LucideIcons.fileText,
          keywords: '${x.tid} ${x.jurisdictions.join(' ')}',
          open: () => go('${HrSettingsPaths.library}/${Uri.encodeComponent(x.tid)}'),
        ),
    ];
    await showQuickFind(
      context,
      entries: entries,
      text: QuickFindText(
        hint: context.t(HrCommon.findHint),
        empty: context.t(FrameText.findEmpty),
        label: context.t(FrameText.findBox),
      ),
    );
  }

  static const _icons = [
    LucideIcons.house,
    LucideIcons.messageCircleQuestion,
    LucideIcons.users,
    LucideIcons.heartHandshake,
    LucideIcons.layoutGrid,
  ];

  @override
  Widget build(BuildContext context) {
    final pages = DesktopKeys(
      onBack: () => currentStack?.maybePop(),
      onFind: _find,
      onDestination: _select,
      destinations: _tabs,
      child: IndexedStack(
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
          _stack(
            1,
            AdvisorScreen(
              core: widget.core,
              models: widget.workspace.models,
              workspace: widget.workspace,
            ),
          ),
          _stack(2, PeopleScreen(workspace: widget.workspace)),
          _stack(3, CasesScreen(workspace: widget.workspace)),
          _stack(4, AreasScreen(prefs: widget.prefs, workspace: widget.workspace)),
        ],
      ),
    );
    final labels = [for (final m in hrDestinationNames) context.t(m)];
    final t = DutivaTokens.of(context);

    if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
      return Scaffold(
        body: SafeArea(
          right: false,
          child: Row(
            children: [
              ListenableBuilder(
                listenable: Listenable.merge([widget.workspace, widget.places]),
                builder: (context, _) => DutivaRail(
                  selectedIndex: _tab,
                  onSelect: _select,
                  items: [
                    for (var i = 0; i < _tabs; i++) RailItem(icon: _icons[i], label: labels[i]),
                  ],
                  leading: (extended) => RailBrand(
                    extended: extended,
                    name: context.t(HrCommon.appName),
                    mark: DoorMark.hr.asset,
                    detail: widget.workspace.active?.organizationName,
                  ),
                  trailing: (extended) => RailAction(
                    key: const ValueKey('rail-settings'),
                    extended: extended,
                    icon: LucideIcons.settings,
                    label: context.t(HrCommon.settings),
                    selected: widget.places.uri.path.startsWith(HrSettingsPaths.settings),
                    onPressed: _openSettings,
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

    return Scaffold(
      body: pages,
      bottomNavigationBar: isCupertino(context)
          ? CupertinoTabBar(
              currentIndex: _tab,
              onTap: _select,
              activeColor: t.signal,
              backgroundColor: bottomBarColor(page: t.floor, native: t.panel),
              items: [
                for (var i = 0; i < _tabs; i++)
                  BottomNavigationBarItem(icon: Icon(_icons[i]), label: labels[i]),
              ],
            )
          : BottomBarEdge(
              line: t.line,
              child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: _select,
                destinations: [
                  for (var i = 0; i < _tabs; i++)
                    NavigationDestination(icon: Icon(_icons[i]), label: labels[i]),
                ],
              ),
            ),
    );
  }
}
