// The signed-in app: two destinations, Portfolio and You, the way a native
// app navigates. A bottom bar on phones (Material 3's NavigationBar, or the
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
import 'ledger_screen.dart';
import 'strings.dart';
import 'you_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.book});
  final Book book;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  final _stacks = [GlobalKey<NavigatorState>(), GlobalKey<NavigatorState>()];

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
        final waiting = book.memoryDrafts.length + book.memoriesDue.length;
        final pages = IndexedStack(
          index: _tab,
          children: [
            _stack(0, LedgerScreen(book: book)),
            _stack(1, YouScreen(book: book)),
          ],
        );
        Widget youIcon(IconData icon) =>
            Badge(isLabelVisible: waiting > 0, label: Text('$waiting'), child: Icon(icon));
        final labels = [context.t(S.portfolioTab), context.t(S.youTab)];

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
                      NavigationRailDestination(
                        icon: const Icon(LucideIcons.wallet),
                        label: Text(labels[0]),
                      ),
                      NavigationRailDestination(
                        icon: youIcon(LucideIcons.user),
                        label: Text(labels[1]),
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
                    BottomNavigationBarItem(icon: const Icon(LucideIcons.wallet), label: labels[0]),
                    BottomNavigationBarItem(icon: youIcon(LucideIcons.user), label: labels[1]),
                  ],
                )
              : NavigationBar(
                  selectedIndex: _tab,
                  onDestinationSelected: _select,
                  destinations: [
                    NavigationDestination(icon: const Icon(LucideIcons.wallet), label: labels[0]),
                    NavigationDestination(icon: youIcon(LucideIcons.user), label: labels[1]),
                  ],
                ),
        );
      },
    );
  }
}
