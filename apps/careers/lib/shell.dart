// Careers' four destinations (ADR-0026): the board, the candidate's
// applications, Claire, and their profile (with the agent, the AI tools and
// settings under it). A bottom bar on phones (Material 3's NavigationBar, or
// the Cupertino tab bar on iOS), a navigation rail on wide windows (AGENTS.md
// rule 8). Each tab keeps its own stack, so the bar stays while the person
// drills in.

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/careers.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'applications.dart';
import 'board.dart';
import 'claire.dart';
import 'profile.dart';
import 'settings.dart';
import 'ui.dart';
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

class _ShellState extends State<Shell> with SingleTickerProviderStateMixin, PlacesShell<Shell> {
  static const _tabs = 4;
  static const _names = [
    CareersCommon.jobs,
    CareersCommon.applications,
    CareersCommon.claire,
    CareersCommon.profile,
  ];
  int _tab = 0;

  /// The fade into a place, as Wellness's places fade (instant with
  /// reduced motion).
  late final _fade = AnimationController(vsync: this, duration: Motion.fast, value: 1);
  int _seenLinkVersion = 0;

  /// The focus scope the keyboard shortcuts live in.
  final _keys = FocusScopeNode(debugLabel: 'places');

  @override
  void dispose() {
    widget.workspace.removeListener(_incomingLink);
    _fade.dispose();
    _keys.dispose();
    super.dispose();
  }

  @override
  Places get places => widget.places;

  @override
  List<String> get destinationPaths => const ['/', '/applications', '/claire', '/profile'];

  @override
  List<PlaceLabel> get destinationLabels => [for (final m in _names) PlaceLabel((c) => c.t(m))];

  @override
  int get currentDestination => _tab;

  @override
  void showDestination(int index) => _select(index);

  @override
  String appName(BuildContext context) => context.t(CareersCommon.appName);

  /// The settings, from the rail's gear or a link.
  @override
  PlaceTarget? resolvePlace(Uri uri) {
    final w = widget.workspace;
    return uri.path == '/settings'
        ? PlaceTarget(3, [
            placeRoute(
              path: '/settings',
              label: PlaceLabel((c) => c.t(CareersCommon.settings)),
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
        label: context.t(CareersCommon.settings),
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

  @override
  void initState() {
    super.initState();
    // Opened at a posting from the web board: show it, and the apply form
    // when that is what was asked, over the board.
    _seenLinkVersion = widget.workspace.linkVersion;
    widget.workspace.addListener(_incomingLink);
    final link = widget.workspace.takeLink();
    if (link != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(link));
    }
  }

  void _incomingLink() {
    final w = widget.workspace;
    if (w.linkVersion == _seenLinkVersion) return;
    _seenLinkVersion = w.linkVersion;
    final link = w.takeLink();
    if (link != null && mounted) unawaited(_open(link));
  }

  Future<void> _open(({String postingId, bool apply}) link) async {
    final w = widget.workspace;
    final nav = placeKeys[0].currentState;
    if (nav == null) return;
    unawaited(
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => PostingScreen(workspace: w, postingId: link.postingId),
        ),
      ),
    );
    if (!link.apply) return;
    var p = await w.core.posting(link.postingId);
    if (p == null) {
      if (!w.syncing) unawaited(w.sync());
      final waited = Stopwatch()..start();
      while (w.syncing && waited.elapsed < const Duration(seconds: 8)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      p = await w.core.posting(link.postingId);
    }
    final posting = p;
    if (posting != null && mounted) {
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => ApplyScreen(workspace: w, posting: posting),
          ),
        ),
      );
    }
  }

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
    if (!MediaQuery.disableAnimationsOf(context)) _fade.forward(from: 0);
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
    final stack = IndexedStack(
      index: _tab,
      children: [
        _stack(
          0,
          BoardScreen(
            workspace: w,
            prefs: widget.prefs,
            onClaire: () => _select(2),
            onProfile: () => _select(3),
          ),
        ),
        _stack(1, ApplicationsScreen(workspace: w, onBrowse: () => _select(0))),
        _stack(2, ClaireScreen(workspace: w)),
        _stack(3, ProfileScreen(workspace: w, prefs: widget.prefs)),
      ],
    );
    // Ctrl+1 to Ctrl+4 on a device; in the browser those keys switch the
    // browser's tabs, so there it is Alt+1 to Alt+4. Back on another place's
    // first screen returns to the board, as apps with a bottom bar do.
    final pages = CallbackShortcuts(
      bindings: {
        for (var i = 0; i < _tabs; i++) ...{
          SingleActivator(
            LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
            control: true,
          ): () =>
              _select(i),
          if (kIsWeb)
            SingleActivator(
              LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i),
              alt: true,
            ): () =>
                _select(i),
        },
      },
      child: FocusScope(
        node: _keys,
        autofocus: true,
        child: PopScope(
          canPop: _tab == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop || _tab == 0) return;
            if (placeKeys[_tab].currentState?.canPop() ?? false) return;
            _select(0);
          },
          child: FadeTransition(opacity: _fade, child: stack),
        ),
      ),
    );
    const icons = [
      LucideIcons.briefcase,
      LucideIcons.send,
      LucideIcons.messageCircle,
      LucideIcons.userRound,
    ];
    final labels = [for (final m in _names) context.t(m)];
    final t = DutivaTokens.of(context);
    // The place's own digit keys stay (above); these add Escape, Home and
    // End, Page Up and Down, and Ctrl+K.
    final keyed = DesktopKeys(
      onBack: () => currentStack?.maybePop(),
      onFind: () => _find(icons, labels),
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
                  name: context.t(CareersCommon.appName),

                  detail: null,
                ),
                trailing: (extended) => ListenableBuilder(
                  listenable: widget.places,
                  builder: (context, _) => RailAction(
                    key: const ValueKey('rail-settings'),
                    extended: extended,
                    icon: LucideIcons.settings,
                    label: context.t(CareersCommon.settings),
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
