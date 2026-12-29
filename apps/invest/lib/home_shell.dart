// The signed-in app: five destinations (Today, Portfolio, Check-ups, Tally,
// Your plan; docs/archive/plans/invest-native.md), the way a native app navigates. A bottom bar on phones (Material 3's NavigationBar, or the
// Cupertino tab bar on iOS), a navigation rail on wide windows. Each tab
// keeps its own stack, so the bar stays while the holder drills in, and
// back pops within the tab first.

import 'package:dutiva_access/dutiva_access.dart';
import 'package:dutiva_carry/dutiva_carry.dart';
import 'package:dutiva_design/dutiva_design.dart';
import 'package:dutiva_design/frame.dart';
import 'package:dutiva_design/places.dart';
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
  const HomeShell({super.key, required this.book, required this.places});
  final Book book;

  /// Where the holder is, in the browser's address bar and tab title.
  final Places places;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with PlacesShell<HomeShell> {
  int _tab = 0;

  @override
  Places get places => widget.places;

  @override
  List<String> get destinationPaths => const ['/', '/portfolio', '/checkups', '/tally', '/you'];

  @override
  List<PlaceLabel> get destinationLabels => [for (final m in _names) PlaceLabel((c) => c.t(m))];

  @override
  int get currentDestination => _tab;

  @override
  void showDestination(int index) => _select(index);

  @override
  String appName(BuildContext context) => context.t(S.appName);

  static const _names = [S.todayTab, S.portfolioTab, S.checkupsTab, S.tallyTab, S.youTab];
  static const _bottomNames = [S.todayNav, S.portfolioTab, S.checkupsTab, S.tallyTab, S.youTab];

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
    placeKeys[_tab].currentState?.push(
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
        final hideCounts = AccessScope.of(context).hideCounts;
        Widget badged(int i, Widget icon) => i == _tallyTab
            ? Badge(
                isLabelVisible: waiting > 0 && !hideCounts,
                label: Text('$waiting'),
                child: icon,
              )
            : icon;
        const icons = [
          LucideIcons.sun,
          LucideIcons.wallet,
          LucideIcons.clipboardCheck,
          LucideIcons.messageCircle,
          LucideIcons.compass,
        ];
        final labels = [for (final m in _names) context.t(m)];
        final bottomLabels = [for (final m in _bottomNames) context.t(m)];
        final keyed = DesktopKeys(
          onBack: () => currentStack?.maybePop(),
          onFind: () => _find(icons, labels),
          onDestination: _select,
          destinations: _tabs,
          child: pages,
        );

        if (MediaQuery.sizeOf(context).width >= wideBreakpoint) {
          final t = DutivaTokens.of(context);
          return Scaffold(
            body: SafeArea(
              right: false,
              child: Row(
                children: [
                  DutivaRail(
                    selectedIndex: _tab,
                    onSelect: _select,
                    items: [
                      for (var i = 0; i < _tabs; i++)
                        RailItem(
                          icon: icons[i],
                          label: labels[i],
                          iconWidget: badged(i, Icon(icons[i])),
                        ),
                    ],
                    leading: (extended) =>
                        RailBrand(extended: extended, name: context.t(S.appName)),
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
                  activeColor: DutivaTokens.of(context).signal,
                  backgroundColor: bottomBarColor(
                    page: DutivaTokens.of(context).floor,
                    native: DutivaTokens.of(context).panel,
                  ),
                  items: [
                    for (var i = 0; i < _tabs; i++)
                      BottomNavigationBarItem(
                        icon: badged(i, Icon(icons[i])),
                        label: bottomLabels[i],
                      ),
                  ],
                )
              : BottomBarEdge(
                  line: DutivaTokens.of(context).line,
                  child: NavigationBar(
                    selectedIndex: _tab,
                    onDestinationSelected: _select,
                    destinations: [
                      for (var i = 0; i < _tabs; i++)
                        NavigationDestination(
                          icon: badged(i, Icon(icons[i])),
                          label: bottomLabels[i],
                        ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}
