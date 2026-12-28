// Library's four places: the shelf, collections, search and settings. A
// bottom bar on phones (Material 3's NavigationBar, or the Cupertino tab
// bar on Apple platforms), a navigation rail on wide windows (AGENTS.md
// rule 8). Each place keeps its own stack, so the bar stays while the
// person drills in.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/places.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'collections.dart';
import 'portable.dart';
import 'portable_screen.dart';
import 'search.dart';
import 'settings.dart';
import 'shelf_screen.dart';
import 'ui.dart';
import 'workspace.dart';

class Shell extends StatefulWidget {
  const Shell({
    super.key,
    required this.prefs,
    required this.workspace,
    required this.places,
    this.portable,
    this.web = false,
  });

  final Prefs prefs;
  final Workspace workspace;

  /// Where the person is, in the browser's address bar and tab title.
  final Places places;

  /// Process-local portable pairing setup, when this boot offers it.
  final PortablePairing? portable;
  final bool web;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with SingleTickerProviderStateMixin, PlacesShell<Shell> {
  static const _tabs = 4;
  static const _names = [
    LibraryCommon.library,
    LibraryCommon.collections,
    LibraryCommon.search,
    LibraryCommon.settings,
  ];
  int _tab = 0;
  bool _portableSetupOpened = false;
  late final _fade = AnimationController(vsync: this, duration: Motion.fast, value: 1);
  final _keys = FocusScopeNode(debugLabel: 'places');
  @override
  Places get places => widget.places;

  @override
  List<String> get destinationPaths => const ['/', '/collections', '/search', '/settings'];

  @override
  List<PlaceLabel> get destinationLabels => [for (final m in _names) PlaceLabel((c) => c.t(m))];

  @override
  int get currentDestination => _tab;

  @override
  void showDestination(int index) => _select(index);

  @override
  String appName(BuildContext context) => context.t(LibraryCommon.appName);

  /// Ctrl+K: a destination, by name.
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
    WidgetsBinding.instance.addPostFrameCallback((_) => _openPortableSetup());
  }

  /// Portable pairing is endpoint access only. Bring the person straight to
  /// its explicit key-aware registration step while that setup is incomplete.
  void _openPortableSetup() {
    final portable = widget.portable;
    final pendingRegistration =
        portable != null &&
        portable.endpoint.isNotEmpty &&
        widget.workspace.hostedEmail != null &&
        !widget.workspace.hostedActive;
    if (_portableSetupOpened ||
        portable == null ||
        !(portable.hasSetup || pendingRegistration) ||
        !mounted) {
      return;
    }
    _portableSetupOpened = true;
    placeKeys[3].currentState?.push(
      MaterialPageRoute<void>(
        builder: (_) => PortableScreen(workspace: widget.workspace, portable: portable),
      ),
    );
    if (_tab != 3) _select(3);
  }

  @override
  void dispose() {
    _fade.dispose();
    _keys.dispose();
    super.dispose();
  }

  void _select(int i) {
    if (i == _tab) {
      // The current place returns to its first screen, as native apps do.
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
        _stack(0, ShelfScreen(workspace: w, prefs: widget.prefs, web: widget.web)),
        _stack(1, CollectionsScreen(workspace: w)),
        _stack(2, SearchScreen(workspace: w)),
        _stack(
          3,
          SettingsScreen(
            workspace: w,
            prefs: widget.prefs,
            portable: widget.portable,
            web: widget.web,
          ),
        ),
      ],
    );
    // Ctrl+1 to Ctrl+4 on a device; in the browser those switch the
    // browser's tabs, so there it is Alt+1 to Alt+4.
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
      LucideIcons.libraryBig,
      LucideIcons.folders,
      LucideIcons.search,
      LucideIcons.settings,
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
                  name: context.t(LibraryCommon.appName),

                  detail: null,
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
