// Library's four places: the shelf, collections, search and settings. A
// bottom bar on phones (Material 3's NavigationBar, or the Cupertino tab
// bar on Apple platforms), a navigation rail on wide windows (AGENTS.md
// rule 8). Each place keeps its own stack, so the bar stays while the
// person drills in.

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:dutiva_l10n/library.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'collections.dart';
import 'search.dart';
import 'settings.dart';
import 'shelf_screen.dart';
import 'ui.dart';
import 'workspace.dart';

class Shell extends StatefulWidget {
  const Shell({super.key, required this.prefs, required this.workspace, this.web = false});

  final Prefs prefs;
  final Workspace workspace;
  final bool web;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with SingleTickerProviderStateMixin {
  static const _tabs = 4;
  int _tab = 0;
  late final _fade = AnimationController(vsync: this, duration: Motion.fast, value: 1);
  final _keys = FocusScopeNode(debugLabel: 'places');
  final _stacks = List.generate(_tabs, (_) => GlobalKey<NavigatorState>());

  @override
  void dispose() {
    _fade.dispose();
    _keys.dispose();
    super.dispose();
  }

  void _select(int i) {
    if (i == _tab) {
      // The current place returns to its first screen, as native apps do.
      _stacks[i].currentState?.popUntil((r) => r.isFirst);
      return;
    }
    Feel.selection();
    setState(() => _tab = i);
    if (!MediaQuery.disableAnimationsOf(context)) _fade.forward(from: 0);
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
    final stack = IndexedStack(
      index: _tab,
      children: [
        _stack(0, ShelfScreen(workspace: w, prefs: widget.prefs, web: widget.web)),
        _stack(1, CollectionsScreen(workspace: w)),
        _stack(2, SearchScreen(workspace: w)),
        _stack(3, SettingsScreen(workspace: w, prefs: widget.prefs, web: widget.web)),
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
            if (_stacks[_tab].currentState?.canPop() ?? false) return;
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
    final labels = [
      context.t(LibraryCommon.library),
      context.t(LibraryCommon.collections),
      context.t(LibraryCommon.search),
      context.t(LibraryCommon.settings),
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
