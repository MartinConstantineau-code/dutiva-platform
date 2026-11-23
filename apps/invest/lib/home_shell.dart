// The signed-in app: five destinations (Today, Portfolio, Check-ups, Tally,
// Your plan; docs/plans/invest-native.md), the way a native app navigates. A bottom bar on phones (Material 3's NavigationBar, or the
// Cupertino tab bar on iOS), a navigation rail on wide windows. Each tab
// keeps its own stack, so the bar stays while the holder drills in, and
// back pops within the tab first.

import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_l10n/dutiva_l10n.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'adaptive.dart';
import 'book.dart';
import 'carry_screens.dart';
import 'checkups_screen.dart';
import 'ledger_screen.dart';
import 'plan_screen.dart';
import 'strings.dart';
import 'tally_screen.dart';
import 'today_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.book});
  final Book book;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final _stacks = List.generate(_tabs, (_) => GlobalKey<NavigatorState>());

  static const _tabs = 5;
  static const _tallyTab = 3;

  @override
  void initState() {
    super.initState();
    CarryInbox.instance.addListener(_carried);
    // Shared before the holder was signed in: show it now.
    WidgetsBinding.instance.addPostFrameCallback((_) => _carried());
  }

  @override
  void dispose() {
    CarryInbox.instance.removeListener(_carried);
    super.dispose();
  }

  /// Text shared into the app (ADR-0002): shown in full on the current
  /// tab, inside the app lock, kept only if the holder says so.
  void _carried() {
    if (!mounted || CarryInbox.instance.waiting == null) return;
    final text = widget.book.carriedText(CarryInbox.instance.claim()!);
    if (text == null) return;
    _stacks[_tab].currentState?.push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => CarryReceiveScreen(book: widget.book, text: text),
      ),
    );
  }

  void _select(int i) {
    if (i == _tab) {
      // Tapping the current tab returns it to its first screen, as native
      // apps do.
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
    final book = widget.book;
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        final waiting = book.waiting;
        final pages = IndexedStack(
          index: _tab,
          children: [
            _stack(
              0,
              TodayScreen(
                book: book,
                openTally: () => _select(_tallyTab),
                openCheckups: () => _select(2),
                openPlan: () => _select(4),
              ),
            ),
            _stack(1, LedgerScreen(book: book)),
            _stack(2, CheckupsScreen(book: book)),
            _stack(3, TallyScreen(book: book)),
            _stack(4, PlanScreen(book: book)),
          ],
        );
        Widget badged(int i, Widget icon) => i == _tallyTab
            ? Badge(isLabelVisible: waiting > 0, label: Text('$waiting'), child: icon)
            : icon;
        const icons = [
          LucideIcons.sun,
          LucideIcons.wallet,
          LucideIcons.clipboardCheck,
          LucideIcons.messageCircle,
          LucideIcons.compass,
        ];
        final labels = [
          context.t(S.todayTab),
          context.t(S.portfolioTab),
          context.t(S.checkupsTab),
          context.t(S.tallyTab),
          context.t(S.youTab),
        ];

        if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
          final t = DutivaTokens.of(context);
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
                        NavigationRailDestination(
                          icon: badged(i, Icon(icons[i])),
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

        return Scaffold(
          body: pages,
          bottomNavigationBar: isCupertino(context)
              ? CupertinoTabBar(
                  currentIndex: _tab,
                  onTap: _select,
                  activeColor: DutivaTokens.of(context).signal,
                  backgroundColor: DutivaTokens.of(context).panel,
                  items: [
                    for (var i = 0; i < _tabs; i++)
                      BottomNavigationBarItem(icon: badged(i, Icon(icons[i])), label: labels[i]),
                  ],
                )
              : NavigationBar(
                  selectedIndex: _tab,
                  onDestinationSelected: _select,
                  destinations: [
                    for (var i = 0; i < _tabs; i++)
                      NavigationDestination(icon: badged(i, Icon(icons[i])), label: labels[i]),
                  ],
                ),
        );
      },
    );
  }
}
