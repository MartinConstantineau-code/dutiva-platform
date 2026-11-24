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
import 'ui.dart';
import 'workspace.dart';

class Shell extends StatefulWidget {
  const Shell({super.key, required this.prefs, required this.workspace});

  final Prefs prefs;
  final Workspace workspace;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with SingleTickerProviderStateMixin {
  static const _tabs = 4;
  int _tab = 0;

  /// The fade into a place, as Wellness's places fade (instant with
  /// reduced motion).
  late final _fade = AnimationController(vsync: this, duration: Motion.fast, value: 1);

  /// The focus scope the keyboard shortcuts live in.
  final _keys = FocusScopeNode(debugLabel: 'places');

  @override
  void dispose() {
    _fade.dispose();
    _keys.dispose();
    super.dispose();
  }

  final _stacks = List.generate(_tabs, (_) => GlobalKey<NavigatorState>());

  @override
  void initState() {
    super.initState();
    // Opened at a posting from the web board: show it, and the apply form
    // when that is what was asked, over the board.
    final link = widget.workspace.takeLink();
    if (link != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _open(link));
    }
  }

  Future<void> _open(({String postingId, bool apply}) link) async {
    final w = widget.workspace;
    final nav = _stacks[0].currentState;
    if (nav == null) return;
    unawaited(
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => PostingScreen(workspace: w, postingId: link.postingId),
        ),
      ),
    );
    if (!link.apply) return;
    final p = await w.core.posting(link.postingId);
    if (p != null && mounted) {
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            builder: (_) => ApplyScreen(workspace: w, posting: p),
          ),
        ),
      );
    }
  }

  void _select(int i) {
    if (i == _tab) {
      // The current tab returns to its first screen, as native apps do.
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
            if (_stacks[_tab].currentState?.canPop() ?? false) return;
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
    final labels = [
      context.t(CareersCommon.jobs),
      context.t(CareersCommon.applications),
      context.t(CareersCommon.claire),
      context.t(CareersCommon.profile),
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
